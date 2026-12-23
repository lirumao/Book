part of 'main.dart';

const _layoutIndexVersion = 1;
const _maxLayoutBytes = 24 * 1024 * 1024;
const _pieceBytes = 36;

enum _ExactLayoutState {
  unscheduled,
  queued,
  encoding,
  saved,
  cached,
  tooLarge,
  cancelled,
  failed,
}

enum _ExactLayoutEncodeStatus { encoded, tooLarge, cancelled, ineligible }

enum ExactLayoutLoadStatus { valid, missing, corrupt }

class _ParsedExactLayout {
  const _ParsedExactLayout(
    this.status, {
    this.bytes,
    this.starts,
    this.offsets,
    this.contentBottoms,
    this.base = 0,
  });

  final ExactLayoutLoadStatus status;
  final TransferableTypedData? bytes;
  final TransferableTypedData? starts;
  final TransferableTypedData? offsets;
  final TransferableTypedData? contentBottoms;
  final int base;
}

Uint32List _buildBlockBounds(Book book) {
  final blocks = book.blocks;
  final bounds = Uint32List(blocks.length * 2);
  for (var i = 0; i < blocks.length; i++) {
    final item = blocks[i];
    bounds[i << 1] = item.start;
    bounds[(i << 1) + 1] = item.start + item.text.length;
  }
  return bounds;
}

({
  Uint32List starts,
  Int32List offsets,
  Float64List contentBottoms,
  int base,
})?
_parseExactLayoutBytes(Uint8List bytes, int length, Uint32List blockBounds) {
  if (bytes.length < 20 || bytes.length > _maxLayoutBytes) return null;
  final data = ByteData.sublistView(bytes);
  final count = data.getUint32(4);
  if (data.getUint32(0) != _layoutIndexVersion ||
      data.getUint32(8) != length ||
      count == 0 ||
      count > (bytes.length - 12) ~/ 8) {
    return null;
  }
  final base = 12 + count * 8;
  if ((bytes.length - base) % _pieceBytes != 0) return null;
  final pieceCount = (bytes.length - base) ~/ _pieceBytes;
  final starts = Uint32List(count);
  final offsets = Int32List(count + 1)..[count] = pieceCount;
  var previousStart = 0, previousPiece = -1;
  for (var i = 0; i < count; i++) {
    final start = data.getUint32(12 + 8 * i);
    final piece = data.getUint32(16 + 8 * i);
    if ((i == 0 && (start != 0 || piece != 0)) ||
        start < previousStart ||
        start > length ||
        piece <= previousPiece ||
        piece >= pieceCount) {
      return null;
    }
    starts[i] = previousStart = start;
    offsets[i] = previousPiece = piece;
  }
  final blockCount = blockBounds.length >> 1;
  final contentBottoms = Float64List(count);
  // Check record bounds and page correspondence before making any index
  // visible. Do not construct any Piece or TextPainter in this scan.
  for (var i = 0; i < count; i++) {
    final end = i + 1 == count ? length + 1 : starts[i + 1];
    var bottom = 46.0;
    for (var k = offsets[i]; k < offsets[i + 1]; k++) {
      final at = base + k * _pieceBytes;
      final block = data.getUint32(at);
      if (block >= blockCount) return null;
      final blockStart = blockBounds[block << 1];
      final blockEnd = blockBounds[(block << 1) + 1];
      final a = data.getUint32(at + 4), b = data.getUint32(at + 8);
      if (a < starts[i] ||
          a < blockStart ||
          b < a ||
          b > end ||
          b > blockEnd) {
        return null;
      }
      final top = data.getFloat64(at + 12);
      final skip = data.getFloat64(at + 20);
      final height = data.getFloat64(at + 28);
      if (!top.isFinite ||
          top < 0 ||
          !skip.isFinite ||
          skip < 0 ||
          !height.isFinite ||
          height < 0) {
        return null;
      }
      final edge = top + height;
      if (edge > bottom) bottom = edge;
    }
    contentBottoms[i] = bottom;
  }
  return (
    starts: starts,
    offsets: offsets,
    contentBottoms: contentBottoms,
    base: base,
  );
}

_ParsedExactLayout _loadExactLayoutWorker(
  (String, int, TransferableTypedData) args,
) {
  final (path, length, transferredBounds) = args;
  final (status, data) = PerformanceCacheEnvelope.openWithStatus(
    path,
    _maxLayoutBytes,
  );
  if (status == _CacheOpenStatus.missing || data == null) {
    return _ParsedExactLayout(
      status == _CacheOpenStatus.corrupt
          ? ExactLayoutLoadStatus.corrupt
          : ExactLayoutLoadStatus.missing,
    );
  }
  final blockBounds = transferredBounds.materialize().asUint32List();
  final parsed = _parseExactLayoutBytes(data, length, blockBounds);
  if (parsed == null) {
    return const _ParsedExactLayout(ExactLayoutLoadStatus.corrupt);
  }
  return _ParsedExactLayout(
    ExactLayoutLoadStatus.valid,
    bytes: TransferableTypedData.fromList([data]),
    starts: TransferableTypedData.fromList([parsed.starts]),
    offsets: TransferableTypedData.fromList([parsed.offsets]),
    contentBottoms: TransferableTypedData.fromList([parsed.contentBottoms]),
    base: parsed.base,
  );
}

bool _hasValidExactLayoutOnDisk((String, int, int) args) {
  final (path, expectedLength, expectedCount) = args;
  final data = PerformanceCacheEnvelope.open(path, _maxLayoutBytes);
  if (data == null || data.length < 20) return false;
  final view = ByteData.sublistView(data);
  if (view.getUint32(0) != _layoutIndexVersion ||
      view.getUint32(4) != expectedCount ||
      view.getUint32(8) != expectedLength) {
    return false;
  }
  final base = 12 + expectedCount * 8;
  return base <= data.length && (data.length - base) % _pieceBytes == 0;
}

/// Page geometry is independent of cached text pixels and marks. Keep
/// Float64 page offsets exactly, and allocate Piece objects only for pages
/// the reader actually touches.
class ExactLayoutIndex {
  static Uint8List? encode(Layout l) {
    Uint8List? result;
    for (final _ in _encodeSteps(l, (bytes) => result = bytes)) {}
    return result;
  }

  static Future<Uint8List?> encodeInSlices(
    Layout l, {
    bool Function()? alive,
  }) async {
    final (_, bytes) = await _encodeInSlicesWithStatus(l, alive: alive);
    return bytes;
  }

  static Future<(_ExactLayoutEncodeStatus, Uint8List?)>
  _encodeInSlicesWithStatus(Layout l, {bool Function()? alive}) async {
    Uint8List? result;
    var tooLarge = false;
    var ineligible = false;
    final timer = Stopwatch()..start();
    for (final _ in _encodeSteps(
      l,
      (bytes) => result = bytes,
      onTooLarge: () => tooLarge = true,
      onIneligible: () => ineligible = true,
    )) {
      if (alive?.call() == false) {
        return (_ExactLayoutEncodeStatus.cancelled, null);
      }
      if (timer.elapsedMicroseconds >= 3200) {
        await Future<void>.delayed(Duration.zero);
        if (alive?.call() == false) {
          return (_ExactLayoutEncodeStatus.cancelled, null);
        }
        timer.reset();
      }
    }
    if (result != null) return (_ExactLayoutEncodeStatus.encoded, result);
    if (tooLarge) return (_ExactLayoutEncodeStatus.tooLarge, null);
    if (ineligible) return (_ExactLayoutEncodeStatus.ineligible, null);
    return (_ExactLayoutEncodeStatus.cancelled, null);
  }

  static Iterable<void> _encodeSteps(
    Layout l,
    void Function(Uint8List) emit, {
    VoidCallback? onTooLarge,
    VoidCallback? onIneligible,
    int maxBytes = _maxLayoutBytes,
  }) sync* {
    if (!l.complete ||
        l.windowed ||
        l._foliosOnly ||
        l.book.pdf > 0 ||
        l.pages is _IndexedPages) {
      onIneligible?.call();
      return;
    }
    final count = l.pages.length;
    final headerBytes = 12 + count * 8;
    if (headerBytes > maxBytes) {
      onTooLarge?.call();
      return;
    }
    final maxPieces = (maxBytes - headerBytes) ~/ _pieceBytes;
    var pieces = 0;
    for (var i = 0; i < count; i++) {
      pieces += l.pages[i].length;
      if (pieces > maxPieces) {
        onTooLarge?.call();
        return;
      }
      if ((i & 255) == 255) yield null;
    }
    final bytes = headerBytes + pieces * _pieceBytes;
    final data = ByteData(bytes)
      ..setUint32(0, _layoutIndexVersion)
      ..setUint32(4, count)
      ..setUint32(8, l.book.length);
    final blocks = Map<Block, int>.identity();
    for (var i = 0; i < l.book.blocks.length; i++) {
      blocks[l.book.blocks[i]] = i;
      if ((i & 255) == 255) yield null;
    }
    var offset = headerBytes, pieceNo = 0;
    for (var i = 0; i < count; i++) {
      data.setUint32(12 + i * 8, l.starts[i]);
      data.setUint32(16 + i * 8, pieceNo);
      for (final p in l.pages[i]) {
        data
          ..setUint32(offset, blocks[p.block]!)
          ..setUint32(offset + 4, p.a)
          ..setUint32(offset + 8, p.b)
          ..setFloat64(offset + 12, p.top)
          ..setFloat64(offset + 20, p.skip)
          ..setFloat64(offset + 28, p.height);
        pieceNo++;
        offset += _pieceBytes;
        if ((pieceNo & 255) == 0) yield null;
      }
    }
    emit(data.buffer.asUint8List());
  }

  static bool install(Layout l, Uint8List bytes) {
    if (l.complete ||
        l.windowed ||
        l._foliosOnly ||
        l._cursor != null ||
        bytes.length < 20 ||
        bytes.length > _maxLayoutBytes) {
      return false;
    }
    final parsed = _parseExactLayoutBytes(
      bytes,
      l.book.length,
      _buildBlockBounds(l.book),
    );
    if (parsed == null) return false;
    l.starts = parsed.starts;
    l.pages = _IndexedPages(
      l.book,
      ByteData.sublistView(bytes),
      parsed.offsets,
      parsed.base,
      contentBottoms: parsed.contentBottoms,
    );
    l.complete = true;
    l._exactLayoutState = _ExactLayoutState.cached;
    return true;
  }

  static Future<ExactLayoutLoadStatus> loadFromDisk(
    Layout l,
    String path,
    bool Function() alive,
  ) async {
    if (l.complete || l.windowed || l._foliosOnly || l._cursor != null) {
      return ExactLayoutLoadStatus.missing;
    }
    if (!await File(path).exists()) {
      return ExactLayoutLoadStatus.missing;
    }
    if (!alive()) return ExactLayoutLoadStatus.missing;
    final bounds = _buildBlockBounds(l.book);
    final result = await compute(
      _loadExactLayoutWorker,
      (path, l.book.length, TransferableTypedData.fromList([bounds])),
    );
    if (result.status != ExactLayoutLoadStatus.valid) return result.status;
    if (!alive() ||
        l.complete ||
        l.windowed ||
        l._foliosOnly ||
        l._cursor != null) {
      return ExactLayoutLoadStatus.missing;
    }
    final bytes = result.bytes!.materialize().asUint8List();
    final starts = result.starts!.materialize().asUint32List();
    final offsets = result.offsets!.materialize().asInt32List();
    final contentBottoms = result.contentBottoms!.materialize().asFloat64List();
    l.starts = starts;
    l.pages = _IndexedPages(
      l.book,
      ByteData.sublistView(bytes),
      offsets,
      result.base,
      contentBottoms: contentBottoms,
    );
    l.complete = true;
    l._exactLayoutState = _ExactLayoutState.cached;
    return ExactLayoutLoadStatus.valid;
  }
}

class _IndexedPages extends ListBase<List<Piece>> {
  _IndexedPages(
    this.book,
    this.bytes,
    this.offsets,
    this.base, {
    Float64List? contentBottoms,
  }) : _contentBottoms = contentBottoms;
  final Book book;
  final ByteData bytes;
  final Int32List offsets;
  final int base;
  final Float64List? _contentBottoms;
  final _active = <int, List<Piece>>{};

  @override
  int get length => offsets.length - 1;
  @override
  set length(int value) => throw UnsupportedError('sealed page index');
  @override
  void operator []=(int index, List<Piece> value) =>
      throw UnsupportedError('sealed page index');

  @override
  List<Piece> operator [](int index) {
    RangeError.checkValidIndex(index, this);
    return _active.putIfAbsent(
      index,
      () => [
        for (var n = offsets[index]; n < offsets[index + 1]; n++)
          _piece(base + n * _pieceBytes),
      ],
    );
  }

  Piece _piece(int at) => Piece(
    book.blocks[bytes.getUint32(at)],
    bytes.getFloat64(at + 12),
    bytes.getFloat64(at + 20),
    bytes.getFloat64(at + 28),
    bytes.getUint32(at + 4),
    bytes.getUint32(at + 8),
  );

  double contentBottom(int i) {
    final precomputed = _contentBottoms;
    if (precomputed != null) return precomputed[i];
    var bottom = 46.0;
    for (var n = offsets[i]; n < offsets[i + 1]; n++) {
      final at = base + n * _pieceBytes;
      bottom = max(
        bottom,
        bytes.getFloat64(at + 12) + bytes.getFloat64(at + 28),
      );
    }
    return bottom;
  }

  void freePage(int index, void Function(Piece) releasePainter) {
    for (final p in _active.remove(index) ?? const <Piece>[]) {
      releasePainter(p);
    }
  }
}

String _layoutGeometryKey(Layout layout, {String? section}) {
  if (section == null) {
    return layout._cachedGeometryKey ??= jsonEncode([
      epubLayoutModelRevision,
      perfTypographyRevision,
      layout.size.width,
      layout.size.height,
      for (final k in const [
        'size',
        'height',
        'letter',
        'word',
        'margin',
        'indent',
        'bold',
        'font',
        'sans',
      ])
        layout.style[k],
    ]);
  }
  final cached = layout._cachedSectionGeometryKey;
  if (cached != null && cached.$1 == section) return cached.$2;
  final encoded = jsonEncode([
    epubLayoutModelRevision,
    section,
    perfTypographyRevision,
    layout.size.width,
    layout.size.height,
    for (final k in const [
      'size',
      'height',
      'letter',
      'word',
      'margin',
      'indent',
      'bold',
      'font',
      'sans',
    ])
      layout.style[k],
  ]);
  layout._cachedSectionGeometryKey = (section, encoded);
  return encoded;
}

String _layoutPathForSource(
  String id,
  Layout layout,
  String source, {
  String? section,
}) => _performancePathForSource(
  id,
  section == null
      ? 'pages-$_layoutIndexVersion'
      : 'section-pages-$_layoutIndexVersion',
  _layoutGeometryKey(layout, section: section),
  source,
);

// An independent, durable folio table for windows and books whose full
// geometry exceeds the geometry-cache budget. One uint32 per exact page.
const _maxFolioBytes = 4 * 1024 * 1024;

List<int>? _decodeFolioStarts(Uint8List? bytes, int length) {
  if (bytes == null ||
      bytes.length < 8 ||
      bytes.length % 4 != 0 ||
      bytes.length > _maxFolioBytes)
    return null;
  final data = ByteData.sublistView(bytes);
  if (data.getUint32(0) != length || data.getUint32(4) != 0) return null;
  final count = bytes.length ~/ 4 - 1;
  final starts = Uint32List(count);
  for (var i = 0; i < count; i++) {
    final offset = data.getUint32(4 + i * 4);
    if (offset > length || (i > 0 && offset < starts[i - 1])) return null;
    starts[i] = offset;
  }
  return starts;
}

void _scheduleFolioStarts(String id, Layout l, {String? source}) {
  if (!l.complete ||
      l.windowed ||
      l._folioWriteQueued ||
      l.book.pdf > 0 ||
      l.starts.isEmpty ||
      l.book.length > 0xffffffff ||
      (l.starts.length + 1) * 4 > _maxFolioBytes ||
      _cacheWrites.length >= 2)
    return;
  final rev = source ?? _sourceRevision(id);
  if (rev == null) return;
  final path = _performancePathForSource(
    id,
    'folios-1',
    _layoutGeometryKey(l),
    rev,
  );
  if (_cacheWrites.contains(path)) return;
  l._folioWriteQueued = true;
  final original = local(id).path;
  final shouldTrim = _consumeCacheTrimNeed(4 + 4 * l.starts.length);
  unawaited(
    _serializeCacheWork(path, () async {
      await compute((args) {
        // A mere file existence check permanently prevents repairing a
        // damaged folio cache. Verify the derivative in the worker instead.
        if (_decodeFolioStarts(
              PerformanceCacheEnvelope.open(args.$1, _maxFolioBytes),
              args.$3,
            ) !=
            null)
          return;
        final data = ByteData(4 + 4 * args.$4.length)..setUint32(0, args.$3);
        for (var i = 0; i < args.$4.length; i++) {
          data.setUint32(4 + i * 4, args.$4[i]);
        }
        _storeCurrent(
          args.$1,
          data.buffer.asUint8List(),
          args.$2,
          args.$5,
          args.$6,
          trim: args.$7,
        );
      }, (path, id, l.book.length, l.starts, original, rev, shouldTrim));
    }),
  );
}

bool _canScheduleExactLayout(Layout l) {
  if (!l.complete ||
      l.windowed ||
      l._foliosOnly ||
      l.book.pdf != 0 ||
      l.pages is _IndexedPages) {
    return false;
  }
  switch (l._exactLayoutState) {
    case _ExactLayoutState.queued:
    case _ExactLayoutState.encoding:
    case _ExactLayoutState.saved:
    case _ExactLayoutState.cached:
    case _ExactLayoutState.tooLarge:
      return false;
    case _ExactLayoutState.failed:
      if (l._exactLayoutFailures >= 3) return false;
      final retryAfter = l._exactLayoutRetryAfter;
      if (retryAfter != null && DateTime.now().isBefore(retryAfter)) {
        return false;
      }
      return true;
    case _ExactLayoutState.unscheduled:
    case _ExactLayoutState.cancelled:
      return true;
  }
}

@visibleForTesting
void debugScheduleExactLayoutForTest(
  String id,
  Layout l,
  bool Function() alive, {
  String? section,
}) => _scheduleExactLayout(id, l, alive, section: section);

void _scheduleExactLayout(
  String id,
  Layout l,
  bool Function() alive, {
  String? section,
  String? source,
  bool alreadyQueued = false,
}) {
  if (alreadyQueued) {
    if (l._exactLayoutState != _ExactLayoutState.queued ||
        !l.complete ||
        l.windowed ||
        l._foliosOnly ||
        l.book.pdf != 0 ||
        l.pages is _IndexedPages) {
      return;
    }
  } else if (!_canScheduleExactLayout(l)) {
    return;
  }
  if (_cacheWrites.length >= 2) {
    if (alreadyQueued && l._exactLayoutState == _ExactLayoutState.queued) {
      l._exactLayoutState = _ExactLayoutState.unscheduled;
    }
    return;
  }
  l._exactLayoutState = _ExactLayoutState.queued;
  unawaited(
    _runScheduledExactLayout(id, l, alive, section: section, source: source),
  );
}

Future<void> _runScheduledExactLayout(
  String id,
  Layout l,
  bool Function() alive, {
  String? section,
  String? source,
}) async {
  try {
    final rev = source ?? await _sourceRevisionAsync(id);
    if (rev == null || !alive()) {
      if (l._exactLayoutState == _ExactLayoutState.queued) {
        l._exactLayoutState = alive()
            ? _ExactLayoutState.unscheduled
            : _ExactLayoutState.cancelled;
      }
      return;
    }
    final path = _layoutPathForSource(id, l, rev, section: section);
    if (_cacheWrites.length >= 2 || _cacheWrites.contains(path)) {
      if (l._exactLayoutState == _ExactLayoutState.queued) {
        l._exactLayoutState = _ExactLayoutState.unscheduled;
      }
      return;
    }
    // Layout is now immutable apart from page-local painters. Serialize numeric
    // recipes only, after the reader no longer needs UI geometry work.
    await _serializeCacheWork(path, () async {
      if (!alive()) {
        l._exactLayoutState = _ExactLayoutState.cancelled;
        return;
      }
      if (!l._exactLayoutDiskCheckedMissing && await File(path).exists()) {
        final valid = await compute(
          _hasValidExactLayoutOnDisk,
          (path, l.book.length, l.pages.length),
        );
        if (valid) {
          l._exactLayoutState = _ExactLayoutState.cached;
          return;
        }
      }
      if (!alive()) {
        l._exactLayoutState = _ExactLayoutState.cancelled;
        return;
      }
      l._exactLayoutState = _ExactLayoutState.encoding;
      l.debugExactLayoutEncodeCount++;
      final (status, bytes) = await ExactLayoutIndex._encodeInSlicesWithStatus(
        l,
        alive: alive,
      );
      switch (status) {
        case _ExactLayoutEncodeStatus.tooLarge:
          l._exactLayoutState = _ExactLayoutState.tooLarge;
          return;
        case _ExactLayoutEncodeStatus.cancelled:
          l._exactLayoutState = _ExactLayoutState.cancelled;
          return;
        case _ExactLayoutEncodeStatus.ineligible:
          l._exactLayoutState = _ExactLayoutState.cached;
          return;
        case _ExactLayoutEncodeStatus.encoded:
          if (bytes == null) {
            l._exactLayoutState = _ExactLayoutState.failed;
            return;
          }
          try {
            final shouldTrim = _consumeCacheTrimNeed(bytes.length);
            final stored = await compute((args) {
              return _storeCurrent(
                args.$1,
                args.$2,
                args.$3,
                args.$4,
                args.$5,
                trim: args.$6,
              );
            }, (path, bytes, id, local(id).path, rev, shouldTrim));
            if (stored) {
              l._exactLayoutState = _ExactLayoutState.saved;
              l._exactLayoutFailures = 0;
              l._exactLayoutRetryAfter = null;
            } else {
              l._exactLayoutFailures++;
              l._exactLayoutRetryAfter = DateTime.now().add(
                const Duration(seconds: 5),
              );
              l._exactLayoutState = _ExactLayoutState.failed;
            }
          } catch (_) {
            l._exactLayoutFailures++;
            l._exactLayoutRetryAfter = DateTime.now().add(
              const Duration(seconds: 5),
            );
            l._exactLayoutState = _ExactLayoutState.failed;
          }
      }
    });
  } catch (_) {
    if (l._exactLayoutState == _ExactLayoutState.queued ||
        l._exactLayoutState == _ExactLayoutState.encoding) {
      l._exactLayoutFailures++;
      l._exactLayoutRetryAfter = DateTime.now().add(const Duration(seconds: 5));
      l._exactLayoutState = _ExactLayoutState.failed;
    }
  }
}

/// Durable exact prefix terminating at an unprocessed paragraph boundary.
/// It contains the exact open page y and occupancy, not display geometry.
class FolioCheckpoint {
  static const _headerBytes = 32;
  static const _version = 2;
  final int length, block, nextOffset;
  final double y;
  final bool hasContent;
  final List<int> starts;

  FolioCheckpoint._(
    this.length,
    this.block,
    this.nextOffset,
    this.y,
    this.hasContent,
    List<int> starts,
  ) : starts = List<int>.unmodifiable(starts);
  FolioCheckpoint._owned(
    this.length,
    this.block,
    this.nextOffset,
    this.y,
    this.hasContent,
    Uint32List starts,
  ) : starts = UnmodifiableListView<int>(starts);

  bool validFor(Book book) {
    if (book.pdf != 0 ||
        book.length != length ||
        block <= 0 ||
        block >= book.blocks.length ||
        starts.length <= 1 ||
        !y.isFinite ||
        y < 46 ||
        y > 100000000)
      return false;
    final boundary = book.blocks[block].start;
    if (nextOffset != boundary) return false;
    if (hasContent) return starts.last < boundary;
    return starts.last == boundary && y == 46;
  }

  Uint8List? encode() {
    final size = _headerBytes + 4 * starts.length;
    if (size > _maxFolioBytes || length > 0xffffffff) return null;
    final data = ByteData(size)
      ..setUint32(0, _version)
      ..setUint32(4, length)
      ..setUint32(8, block)
      ..setUint32(12, starts.length)
      ..setFloat64(16, y)
      ..setUint32(24, hasContent ? 1 : 0)
      ..setUint32(28, nextOffset);
    for (var i = 0; i < starts.length; i++) {
      data.setUint32(_headerBytes + i * 4, starts[i]);
    }
    return data.buffer.asUint8List();
  }

  static FolioCheckpoint? decode(Uint8List? bytes, int expectedLength) {
    if (bytes == null ||
        bytes.length < _headerBytes + 8 ||
        bytes.length > _maxFolioBytes ||
        (bytes.length - _headerBytes) % 4 != 0)
      return null;
    final data = ByteData.sublistView(bytes);
    final count = data.getUint32(12), block = data.getUint32(8);
    final y = data.getFloat64(16), content = data.getUint32(24);
    final nextOffset = data.getUint32(28);
    if (data.getUint32(0) != _version ||
        data.getUint32(4) != expectedLength ||
        block == 0 ||
        count != (bytes.length - _headerBytes) ~/ 4 ||
        data.getUint32(_headerBytes) != 0 ||
        !y.isFinite ||
        y < 46 ||
        y > 100000000 ||
        content > 1 ||
        nextOffset > expectedLength)
      return null;
    final starts = Uint32List(count);
    for (var i = 0; i < count; i++) {
      final offset = data.getUint32(_headerBytes + i * 4);
      if (offset > expectedLength || (i > 0 && offset < starts[i - 1]))
        return null;
      starts[i] = offset;
    }
    return FolioCheckpoint._owned(
      expectedLength,
      block,
      nextOffset,
      y,
      content == 1,
      starts,
    );
  }
}

String _folioCheckpointPath(String id, Layout layout, String source) =>
    _performancePathForSource(
      id,
      'folio-checkpoint-2',
      _layoutGeometryKey(layout),
      source,
    );

/// Derivatives only, best effort. Retain the longest prefix if routes race.
bool _scheduleFolioCheckpoint(String id, Layout l, String path, String rev) {
  if (l.complete ||
      l.windowed ||
      l.book.pdf != 0 ||
      l.folioCheckpointLength <= 1 ||
      FolioCheckpoint._headerBytes + 4 * l.folioCheckpointLength >
          _maxFolioBytes ||
      _cacheWrites.length >= 2 ||
      _cacheWrites.contains(path))
    return false;
  // Revision and path were resolved by the background warm-up, not at exit.
  // Snapshot only the sealed prefix after yielding, in bounded chunks.
  final count = l.folioCheckpointLength, block = l._checkpointBlock;
  final y = l._checkpointY, hasContent = l._checkpointHasContent;
  final original = local(id).path;
  unawaited(
    _serializeCacheWork(path, () async {
      await Future<void>.delayed(Duration.zero);
      final starts = Uint32List(count);
      for (var i = 0; i < count; i++) {
        starts[i] = l.starts[i];
        if ((i & 2047) == 2047) await Future<void>.delayed(Duration.zero);
      }
      final checkpoint = FolioCheckpoint._owned(
        l.book.length,
        block,
        l.book.blocks[block].start,
        y,
        hasContent,
        starts,
      );
      await compute((args) {
        final old = FolioCheckpoint.decode(
          PerformanceCacheEnvelope.open(args.$1, _maxFolioBytes),
          args.$4.length,
        );
        if (old != null && old.block >= args.$4.block) return;
        final bytes = args.$4.encode();
        if (bytes != null)
          _storeCurrent(args.$1, bytes, args.$2, args.$3, args.$5);
      }, (path, id, original, checkpoint, rev));
    }),
  );
  return true;
}
