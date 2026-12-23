part of 'main.dart';

const _historyChannel = MethodChannel('leaf/history.v1');
final _dirtyHistory = <String, RowData>{};
Future<void>? _historyWriting;
final historyChanges = ValueNotifier<int>(0);
String? _historyError;
String get _historyId => db['historyStore'] as String;

void _setHistoryFailure(String? reason) {
  final previous = _historyError;
  _historyError = reason;
  if (reason != null || failure.value == previous) failure.value = reason;
}

String _newHistoryId() {
  final random = Random.secure();
  return 'h${List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
}

Future<T?> _historyCall<T>(
  String method,
  String gen, [
  Map<String, Object?> extra = const {},
]) => _historyChannel.invokeMethod<T>(method, {'generation': gen, ...extra});

/// Same per-row acceptance as the existing Dart projection. SQL handles exact-duplicate
/// and conflicting-signature groups across batches. Unusable raw JSON remains exportable.
Map<String, Object?> _historyWire(dynamic value, Map catalog, int ordinal) {
  final out = <String, Object?>{'payload': jsonEncode(value)};
  if (readingRows([value], catalog).rows.isEmpty) return out;
  final r = value as Map;
  final v = r['visit'];
  final Object? sigVisit;
  if (v is List || v is Map) {
    // Their Dart Map/List equality is by identity, not JSON content.
    sigVisit = ['object', ordinal];
  } else if (v is double && v.isFinite && v == v.truncateToDouble()) {
    sigVisit = v.toInt();
  } else {
    sigVisit = v;
  }
  out['sig'] = jsonEncode([
    r['id'],
    r['day'],
    r['hour'],
    r['t'],
    r['ms'],
    r['a'],
    r['b'],
    r['tzOffsetMs'],
    sigVisit,
  ]);
  out['row'] = <String, Object?>{
    for (final key in [
      'k',
      'id',
      'day',
      'hour',
      't',
      'ms',
      'a',
      'b',
      'tzOffsetMs',
    ])
      key: r[key],
    'visit': v is String ? v : null,
    'segment': r['segment'] is String ? r['segment'] : null,
  };
  return out;
}

Future<String> _stageHistoryGeneration(Map snapshot) async {
  final gen = _newHistoryId();
  await _historyCall<void>('create', gen);
  final rows = snapshot['events'] as List, catalog = snapshot['books'] as Map;
  for (int i = 0; i < rows.length; i += 192) {
    final batch = <Map<String, Object?>>[
      for (int n = i; n < min(i + 192, rows.length); n++)
        _historyWire(rows[n], catalog, n),
    ];
    await _historyCall<void>('ingest', gen, {'batch': batch});
  }
  await _historyCall<int>('seal', gen);
  return gen;
}

RowData _compactHistory(RowData state, String gen) =>
    Map<String, dynamic>.of(state)
      ..['events'] = <dynamic>[]
      ..['historyStore'] = gen;

int _historyMaintenanceEpoch = 0;
Future<void>? _historyPruning;

Future<void> _pauseHistoryMaintenance() async {
  _historyMaintenanceEpoch++;
  final active = _historyPruning;
  if (active != null) {
    try {
      await active;
    } catch (_) {}
  }
}

void _scheduleDeferredHistoryPrune() {
  if (_historyPruning != null) return;
  final expectedGen = db['historyStore'];
  if (expectedGen is! String) return;
  final epoch = _historyMaintenanceEpoch;
  late final Future<void> task;
  task = _runDeferredHistoryPrune(epoch, expectedGen).whenComplete(() {
    if (identical(_historyPruning, task)) _historyPruning = null;
  });
  _historyPruning = task;
  unawaited(task);
}

Future<void> _runDeferredHistoryPrune(int epoch, String expectedGen) async {
  if (epoch != _historyMaintenanceEpoch || db['historyStore'] != expectedGen) {
    return;
  }
  String? previous;
  var safeToPrune = true;
  final recovery = local('before-restore');
  try {
    final stat = await recovery.stat();
    if (stat.type == FileSystemEntityType.file) {
      // This file, not a second pointer, is the authoritative rollback root.
      // Unknown or large files disable optional GC instead of risking data loss.
      if (stat.size <= 1024 * 1024) {
        final raw = await recovery.readAsString();
        if (epoch != _historyMaintenanceEpoch ||
            db['historyStore'] != expectedGen) {
          return;
        }
        final value = await Isolate.run(() => jsonDecode(raw));
        if (value is! Map ||
            value['version'] != 1 ||
            value['events'] is! List) {
          safeToPrune = false;
        } else if (value.containsKey('historyStore')) {
          final gen = value['historyStore'];
          if (gen is String && RegExp(r'^h[0-9a-f]{32}$').hasMatch(gen)) {
            previous = gen;
          } else {
            safeToPrune = false;
          }
        }
      } else {
        safeToPrune = false;
      }
    }
  } catch (_) {
    safeToPrune = false;
  }
  if (!safeToPrune ||
      epoch != _historyMaintenanceEpoch ||
      db['historyStore'] != expectedGen) {
    return;
  }
  try {
    await _historyCall<void>('prune', expectedGen, {'previous': previous});
  } catch (_) {
    /* Never fail opening a valid archive when cleanup is unavailable. */
  }
}

Future<void> _openHistory({bool deferPrune = true}) async {
  final stored = db['historyStore'];
  if (stored == null) {
    final gen = await _stageHistoryGeneration(db);
    final compact = _compactHistory(db, gen);
    // Commit data first, then atomically publish its identity with its book metadata.
    // On restart before rename, the older JSON is still the entire source of truth.
    atomic(local('state'), utf8.encode(jsonEncode(compact)));
    db = compact;
  } else {
    if (stored is! String || (db['events'] as List).isNotEmpty) {
      throw const FormatException('阅读档案指向异常，未覆盖原数据');
    }
    await _historyCall<int>(
      'revision',
      stored,
    ); // missing/unsealed database is an error
  }
  if (!deferPrune) {
    await _runDeferredHistoryPrune(_historyMaintenanceEpoch, _historyId);
  }
}

void _noteHistoryChanges(Iterable<RowData> changes) {
  for (final row in changes) {
    _dirtyHistory[row['k'] as String] = Map<String, dynamic>.of(row);
  }
  unawaited(_tryHistoryFlush());
}

Future<void> _tryHistoryFlush() async {
  try {
    await flushHistory();
  } catch (_) {
    /* Dirty snapshots are retained; explicit reads retry. */
  }
}

Future<void> flushHistory() {
  final existing = _historyWriting;
  if (existing != null) return existing;
  if (_dirtyHistory.isEmpty) return Future.value();
  late final Future<void> active;
  active = _flushHistoryImpl().whenComplete(() {
    if (identical(_historyWriting, active)) _historyWriting = null;
  });
  _historyWriting = active;
  return active;
}

Future<void> _flushHistoryImpl() async {
  try {
    while (_dirtyHistory.isNotEmpty) {
      final sent = Map<String, RowData>.fromEntries(
        _dirtyHistory.entries.take(192),
      );
      await _historyCall<int>('pulse', _historyId, {
        'batch': [for (final r in sent.values) _historyWire(r, books, 0)],
      });
      for (final e in sent.entries) {
        if (identical(_dirtyHistory[e.key], e.value))
          _dirtyHistory.remove(e.key);
      }
      _readingDataRevision++;
      historyChanges.value++;
    }
    _setHistoryFailure(null);
  } catch (_) {
    _setHistoryFailure('阅读时长尚未保存，请检查存储空间后重试');
    rethrow;
  }
}

Future<int> historyRevision() async {
  await flushHistory();
  return (await _historyCall<int>('revision', _historyId))!;
}

Future<List<Map<String, dynamic>>> historyQuery(
  String kind,
  Map<String, Object?> args,
) async {
  await flushHistory();
  final items = await _historyCall<List<dynamic>>('query', _historyId, {
    'kind': kind,
    'args': args,
  });
  return (items ?? const [])
      .map((e) => Map<String, dynamic>.from(e as Map))
      .toList(growable: false);
}

Future<int> historyDeleteImpact(
  List<int> refs, {
  required int expectedRevision,
  bool includingExactDuplicates = false,
}) async {
  await flushHistory();
  return (await _historyCall<int>('impact', _historyId, {
    'refs': refs,
    'allCopies': includingExactDuplicates,
    'rev': expectedRevision,
  }))!;
}

Future<void> deleteHistoryRefs(
  List<int> refs, {
  required int expectedRevision,
  bool includingExactDuplicates = false,
}) async {
  await flushHistory();
  await _historyCall<int>('delete', _historyId, {
    'refs': refs,
    'allCopies': includingExactDuplicates,
    'rev': expectedRevision,
  });
  _readingDataRevision++;
  historyChanges.value++;
}

Future<Uint8List> _legacyHistoryMetadata() async {
  await flushHistory();
  final meta = Map<String, dynamic>.of(db)
    ..remove('events')
    ..remove('historyStore');
  final header = jsonEncode(meta);
  final prefix = '${header.substring(0, header.length - 1)},"events":[';
  return (await _historyCall<Uint8List>('export', _historyId, {
    'prefix': prefix,
  }))!;
}
