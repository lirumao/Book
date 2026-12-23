part of 'main.dart';

String? perfCacheHome;
String perfTypographyRevision = 'default';
const _cacheLimit = 128 * 1024 * 1024;
final _cacheWrites = <String>{};
Future<void> _cacheWriteTail = Future<void>.value();
@visibleForTesting
Future<void> get debugCacheWriteIdle => _cacheWriteTail;

class _LocalBookStat {
  const _LocalBookStat(this.size, this.revision);
  final int size;
  final String? revision;
}

String _formatFileRevision(String id, FileStat f) =>
    '$id:${f.size}:${f.modified.microsecondsSinceEpoch}:${f.changed.microsecondsSinceEpoch}';

/// A cache key is bound to the immutable content-addressed file and the
/// observed file identity, never a visible title or a mutable reading offset.
String? _fileRevision(String path, String id) {
  try {
    final f = File(path).statSync();
    if (f.type != FileSystemEntityType.file) return null;
    return _formatFileRevision(id, f);
  } on FileSystemException {
    return null;
  }
}

Future<_LocalBookStat?> _statLocalBookAsync(String id) async {
  try {
    final f = await local(id).stat();
    if (f.type != FileSystemEntityType.file) return null;
    final rev = perfCacheHome != null && _cacheId.hasMatch(id)
        ? _formatFileRevision(id, f)
        : null;
    return _LocalBookStat(f.size, rev);
  } on FileSystemException {
    return null;
  }
}

Future<String?> _sourceRevisionAsync(String id) async {
  if (perfCacheHome == null || !_cacheId.hasMatch(id)) return null;
  try {
    final f = await local(id).stat();
    if (f.type != FileSystemEntityType.file) return null;
    return _formatFileRevision(id, f);
  } on FileSystemException {
    return null;
  }
}

String? _sourceRevision(String id) =>
    perfCacheHome == null || !_cacheId.hasMatch(id)
    ? null
    : _fileRevision(local(id).path, id);

void _discardBookIndexes(String id) {
  _sectionStore.invalidate((key) => key.$1 == id);
  if (perfCacheHome == null || !_cacheId.hasMatch(id)) return;
  try {
    for (final f in Directory(
      '$perfCacheHome/leaf-performance',
    ).listSync(followLinks: false).whereType<File>()) {
      if (f.uri.pathSegments.last.startsWith('$id-') &&
          f.path.endsWith('.cache')) {
        try {
          f.deleteSync();
        } on FileSystemException {}
      }
    }
  } on FileSystemException {}
}

DateTime? _lastCacheTrimAt;
int _bytesWrittenSinceTrim = 0;

bool _consumeCacheTrimNeed(int byteLength) {
  _bytesWrittenSinceTrim += byteLength;
  final now = DateTime.now();
  if (_lastCacheTrimAt == null ||
      _bytesWrittenSinceTrim >= 4 * 1024 * 1024 ||
      now.difference(_lastCacheTrimAt!) >= const Duration(seconds: 10)) {
    _lastCacheTrimAt = now;
    _bytesWrittenSinceTrim = 0;
    return true;
  }
  return false;
}

bool _storeCurrent(
  String path,
  Uint8List data,
  String id,
  String original,
  String rev, {
  bool trim = true,
}) {
  if (_fileRevision(original, id) != rev) return false;
  PerformanceCacheEnvelope.store(path, data);
  if (_fileRevision(original, id) != rev) {
    try {
      File(path).deleteSync();
    } on FileSystemException {}
    return false;
  }
  if (trim) PerformanceCacheEnvelope.trim(path);
  return true;
}

final _cacheId = RegExp(r'^[a-f0-9]{64}$');

String? _performancePath(String id, String kind, String settings) {
  final source = _sourceRevision(id);
  if (source == null) return null;
  return _performancePathForSource(id, kind, settings, source);
}

String _performancePathForSource(
  String id,
  String kind,
  String settings,
  String source,
) {
  final key = sha256.convert(utf8.encode('$kind:$source:$settings'));
  return '$perfCacheHome/leaf-performance/$id-$kind-$key.cache';
}

enum _CacheOpenStatus { ok, missing, corrupt }

class PerformanceCacheEnvelope {
  static const digestBytes = 32;

  static (_CacheOpenStatus, Uint8List?) openWithStatus(String path, int max) {
    try {
      final f = File(path);
      final stat = f.statSync();
      if (stat.type == FileSystemEntityType.notFound) {
        return (_CacheOpenStatus.missing, null);
      }
      if (stat.type != FileSystemEntityType.file) {
        return (_CacheOpenStatus.corrupt, null);
      }
      final size = stat.size;
      if (size <= digestBytes || size > max + digestBytes) {
        return (_CacheOpenStatus.corrupt, null);
      }
      final bytes = f.readAsBytesSync();
      if (bytes.length != size) return (_CacheOpenStatus.corrupt, null);
      final data = Uint8List.sublistView(bytes, digestBytes);
      final hash = sha256.convert(data).bytes;
      for (var i = 0; i < digestBytes; i++) {
        if (hash[i] != bytes[i]) return (_CacheOpenStatus.corrupt, null);
      }
      try {
        f.setLastModifiedSync(DateTime.now());
      } on FileSystemException {}
      return (_CacheOpenStatus.ok, data);
    } on FileSystemException {
      return (_CacheOpenStatus.missing, null);
    }
  }

  static Uint8List? open(String path, int max) => openWithStatus(path, max).$2;

  static void store(String path, Uint8List bytes) {
    final f = File(path);
    f.parent.createSync(recursive: true);
    final temp = File('$path.tmp-${DateTime.now().microsecondsSinceEpoch}');
    try {
      final output = temp.openSync(mode: FileMode.write);
      try {
        output.writeFromSync(sha256.convert(bytes).bytes);
        output.writeFromSync(bytes);
        output.flushSync();
      } finally {
        output.closeSync();
      }
      temp.renameSync(f.path);
    } finally {
      if (temp.existsSync()) temp.deleteSync();
    }
  }

  static void trim(String path) {
    final dir = File(path).parent;
    final files = <(File, FileStat)>[];
    var size = 0;
    for (final f in dir.listSync(followLinks: false).whereType<File>()) {
      final stat = f.statSync();
      if (f.path.endsWith('.cache')) {
        files.add((f, stat));
        size += stat.size;
      } else if (f.path.contains('.cache.tmp-') &&
          DateTime.now().difference(stat.modified) >
              const Duration(hours: 24)) {
        try {
          f.deleteSync();
        } on FileSystemException {}
      }
    }
    files.sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
    for (
      var i = 0;
      i < files.length && (size > _cacheLimit || files.length - i > 24);
      i++
    ) {
      try {
        files[i].$1.deleteSync();
        size -= files[i].$2.size;
      } on FileSystemException {}
    }
  }
}

final _delayedCachePaths = <String>{};

Future<void> _serializeCacheWork(String path, Future<void> Function() work) {
  if (!_cacheWrites.add(path)) return Future<void>.value();
  final next = _cacheWriteTail.then((_) => work()).catchError((Object _) {});
  _cacheWriteTail = next.whenComplete(() => _cacheWrites.remove(path));
  return _cacheWriteTail;
}

Book? _snapshotFromDisk(String path) {
  try {
    final data = PerformanceCacheEnvelope.open(path, 72 * 1024 * 1024);
    return data == null ? null : EpubSnapshot.decode(data);
  } catch (_) {
    return null; // A cache corrupt or found incompatible never blocks reading.
  }
}

void _scheduleEpubSnapshot(String path, Book book, String id, String source) {
  // Do not retain an unbounded queue of full-book models, and keep the
  // debounce wait outside the shared serialized write queue so ready cache
  // tasks (folios, layout index, section snapshots) are not blocked.
  if (_cacheWrites.length + _delayedCachePaths.length >= 2 ||
      _cacheWrites.contains(path) ||
      !_delayedCachePaths.add(path)) {
    return;
  }
  unawaited(
    Future<void>.delayed(const Duration(milliseconds: 450)).then((_) async {
      _delayedCachePaths.remove(path);
      if (_cacheWrites.length >= 2 || _cacheWrites.contains(path)) return;
      if (await _sourceRevisionAsync(id) != source) return;
      await _serializeCacheWork(path, () async {
        if (await _sourceRevisionAsync(id) != source) return;
        final shouldTrim = _consumeCacheTrimNeed(book.length);
        await compute((args) {
          if (_fileRevision(args.$4, args.$3) != args.$5) return;
          _storeCurrent(
            args.$1,
            EpubSnapshot.encode(args.$2),
            args.$3,
            args.$4,
            args.$5,
            trim: args.$6,
          );
        }, (path, book, id, local(id).path, source, shouldTrim));
      });
    }),
  );
}

// A Section snapshot is a disposable, checksum-wrapped derivative of the
// content-addressed EPUB, never a source of globally persisted UTF-16 offsets.
final _sectionStore = SectionStore<(String, String, String?), Book>(
  // Parsed text + approximate metadata weight, not an exact heap measurement.
  weight: (book) =>
      book.length + 64 * book.blocks.length + 64 * book.links.length,
  cacheable: (key) => key.$3 != null,
);

Future<Book?> _loadEpubSection(
  String id,
  String title,
  String sectionPath, {
  String? source,
}) async {
  final revision = source ?? await _sourceRevisionAsync(id);
  final key = (id, sectionPath, revision);
  return _sectionStore.load(
    key,
    () => _loadEpubSectionOnce(id, title, sectionPath, revision),
  );
}

Future<Book?> _loadEpubSectionOnce(
  String id,
  String title,
  String sectionPath,
  String? revision,
) async {
  try {
    final snapshot = revision == null
        ? null
        : _performancePathForSource(
            id,
            'section-$epubSnapshotVersion-1',
            sectionPath,
            revision,
          );
    if (snapshot != null && await File(snapshot).exists()) {
      final cached = await compute(_snapshotFromDisk, snapshot);
      if (cached?.targets[(sectionPath, '')]?.position == 0 &&
          await _sourceRevisionAsync(id) == revision) {
        return cached;
      }
    }
    final staged = await bridge.invokeMapMethod<String, dynamic>(
      'epubChapter',
      {'id': id, 'path': sectionPath},
    );
    if (staged == null) return null;
    final folder = staged['folder'] as String;
    try {
      final index = Map<String, int>.from(staged['entries'] as Map);
      final spine = List<String>.from(staged['spine'] as List? ?? const []);
      final section = await compute(
        (p) => epubFromFiles(p.$1, p.$2, p.$3, sectionPath: p.$4),
        (title, folder, index, sectionPath),
      );
      if (section.targets[(sectionPath, '')]?.position != 0 ||
          revision != await _sourceRevisionAsync(id))
        return null;
      if (section.authoredNavigation.isEmpty && spine.length > 1) {
        section.authoredNavigation = [
          for (var i = 0; i < spine.length && i < maxChapterEntries; i++)
            ChapterEntry(
              spine[i] == sectionPath && section.toc.isNotEmpty
                  ? section.toc.first.$2
                  : '第 ${i + 1} 节',
              0,
              spine[i] == sectionPath ? 0 : null,
              href: spine[i],
              fragment: '',
            ),
        ];
      }
      if (snapshot != null && revision != null && _cacheWrites.length < 2) {
        final original = local(id).path;
        unawaited(
          _serializeCacheWork(snapshot, () async {
            await compute((p) {
              if (_fileRevision(p.$4, p.$3) != p.$5) return;
              _storeCurrent(p.$1, EpubSnapshot.encode(p.$2), p.$3, p.$4, p.$5);
            }, (snapshot, section, id, original, revision));
          }),
        );
      }
      return section;
    } finally {
      unawaited(
        Directory(
          folder,
        ).delete(recursive: true).then<void>((_) {}, onError: (Object _) {}),
      );
    }
  } on Exception {
    return null; // Full model remains the authoritative fallback.
  }
}
