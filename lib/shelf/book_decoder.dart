part of '../main.dart';

Future<Uint8List?> readBookResource(String id, String path) async {
  return bridge.invokeMethod<Uint8List>('epubResource', {
    'id': id,
    'path': path,
  });
}

const _maxCachedBookLength = 2200000;
final _opened = <String, Book>{};
final _opening = <String, Future<Book>>{};

bool _isBookInOpenedCache(Book b) {
  for (final cached in _opened.values) {
    if (identical(cached, b)) return true;
  }
  return false;
}

void _evictBookDependentCaches(Book evicted) {
  if (_parkedReaderLayout != null &&
      identical(_parkedReaderLayout!.book, evicted)) {
    _parkedReaderLayout!.discardMeasuredPainters();
    _parkedReaderLayout = null;
  }
  final hot = _hotFolioTable;
  if (hot != null) {
    final target = hot.$1.target;
    if (target == null || identical(target, evicted)) {
      _hotFolioTable = null;
    }
  }
}

void _removeOpenedBook(String id) {
  final removed = _opened.remove(id);
  if (removed != null) _evictBookDependentCaches(removed);
}

@visibleForTesting
Book debugRememberBookForTest(String id, Book b) => _rememberBook(id, b);

void releaseGlobalReadCaches() {
  _sectionStore.invalidate((_) => true);
  _epubHeads.clear();
  _opened.clear();
  _parkedReaderLayout?.discardMeasuredPainters();
  _parkedReaderLayout = null;
  _hotFolioTable = null;
}

Future<Book> loadBook(
  String id,
  String title,
  String type, {
  bool needCover = false,
  _LocalBookStat? sourceStat,
  bool snapshotKnownMissing = false,
}) {
  final cached = _opened.remove(id);
  if (cached != null && !needCover) {
    _opened[id] = cached;
    return Future.value(cached);
  }
  if (needCover) {
    return _decodeBook(
      id,
      title,
      type,
      true,
      sourceStat: sourceStat,
      snapshotKnownMissing: snapshotKnownMissing,
    ).then((b) => _rememberBook(id, b));
  }
  return _opening.putIfAbsent(id, () async {
    try {
      return _rememberBook(
        id,
        await _decodeBook(
          id,
          title,
          type,
          false,
          sourceStat: sourceStat,
          snapshotKnownMissing: snapshotKnownMissing,
        ),
      );
    } finally {
      _opening.remove(id);
    }
  });
}

Book _rememberBook(String id, Book b) {
  _pruneDeadHotFolios();
  // Original files and notes remain the source of truth. Large text and
  // decoded covers are not retained in an unbounded in-memory cache.
  if (b.length > _maxCachedBookLength) return b;
  final previous = _opened.remove(id);
  if (previous != null && !identical(previous, b)) {
    _evictBookDependentCaches(previous);
  }
  _opened[id] = b;
  while (_opened.length > 2 ||
      _opened.values.fold<int>(0, (n, b) => n + b.length) > 3000000) {
    final removed = _opened.remove(_opened.keys.first);
    if (removed != null) _evictBookDependentCaches(removed);
  }
  return b;
}

Future<Book> _decodeBook(
  String id,
  String title,
  String type,
  bool needCover, {
  _LocalBookStat? sourceStat,
  bool snapshotKnownMissing = false,
}) async {
  if (type == 'pdf') {
    final n = await bridge.invokeMethod<int>('pdf', {'id': id, 'page': -1});
    if (n == null || n == 0) throw const FormatException('PDF 无可读页面');
    return Book(title)
      ..pdf = n
      ..length = n;
  }
  if (type == 'epub') {
    final source = sourceStat != null
        ? sourceStat.revision
        : await _sourceRevisionAsync(id);
    final snapshotPath = source == null
        ? null
        : _performancePathForSource(
            id,
            'model-$epubSnapshotVersion',
            '',
            source,
          );
    final cached =
        snapshotPath == null ||
            snapshotKnownMissing ||
            !await File(snapshotPath).exists()
        ? null
        : await compute(_snapshotFromDisk, snapshotPath);
    late final Book book;
    if (cached != null && source == await _sourceRevisionAsync(id)) {
      book = cached;
    } else {
      final staged = (await bridge.invokeMapMethod<String, dynamic>(
        'epubTextFiles',
        id,
      ))!;
      final folder = staged['folder'] as String;
      try {
        final index = Map<String, int>.from(staged['entries'] as Map);
        book = await compute(
          (args) => epubFromFiles(args.$1, args.$2, args.$3),
          (title, folder, index),
        );
      } finally {
        try {
          await Directory(folder).delete(recursive: true);
        } on FileSystemException {
          // Android prunes stale scratch after abnormal shutdown.
        }
      }
      if (snapshotPath != null && source != null) {
        _scheduleEpubSnapshot(snapshotPath, book, id, source);
      }
    }
    if (needCover && book.cover == null && book.coverPath != null) {
      try {
        final cover = await readBookResource(id, book.coverPath!);
        if (cover != null && cover.lengthInBytes <= 4 * 1024 * 1024)
          book.cover = cover;
      } on PlatformException {
        // A missing or oversized cover is not a failure to read the book.
      }
    }
    return book;
  }
  final file = local(id);
  final meta = books[id];
  final encoding = meta?['txtEncoding'] as String?;
  final fileLength = sourceStat?.size ?? await file.length();
  if (fileLength > _txtLimit) {
    if (encoding != 'utf-8') {
      throw const FormatException('超过 5 MB 的 TXT 仅支持 UTF-8，请转换后重新导入');
    }
    return compute(openLargeUtf8TxtWorker, (title, file.path));
  }
  if (encoding == 'utf-8')
    return compute(_openUtf8TxtWorker, (title, file.path));
  final decoded = await _decodeTxt(
    await file.readAsBytes(),
    requested: encoding,
    preserveLegacy: meta != null && encoding == null,
  );
  return _parseTxt(title, decoded.text);
}
