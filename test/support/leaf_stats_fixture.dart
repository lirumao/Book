import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leaf/main.dart' as app;

Finder keyOf(String name) => find.byKey(ValueKey(name));
String keyDay(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
Future<void> revealKey(WidgetTester t, String name) async {
  final f = keyOf(name), sc = find.byType(Scrollable).first;
  if (f.evaluate().isEmpty) {
    await t.scrollUntilVisible(f, 280, scrollable: sc, maxScrolls: 180);
  }
  await t.ensureVisible(f.first);
  await t.pumpAndSettle();
}

Future<void> tapKey(WidgetTester t, String name) async {
  await revealKey(t, name);
  await t.tap(keyOf(name).first);
  await t.pumpAndSettle();
}

class StatsFixture {
  static const history = MethodChannel('leaf/history.v1');
  static const generation = 'haaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  final now = DateTime.now();
  DateTime get today => DateTime(now.year, now.month, now.day);
  final rows = <Map<String, dynamic>>[];
  final books = <String, dynamic>{};
  final queries = <String>[];
  final deleteModes = <bool>[];
  late final Directory tmp;
  int revision = 1;
  bool failNextDelete = false;
  bool emptyHours = false;
  bool failHistorySlices = false;
  Map? saved;
  String id(int n) => n.toRadixString(16).padLeft(64, '0');

  void book(int n) {
    books.putIfAbsent(
      id(n),
      () => <String, dynamic>{
        'id': id(n),
        'title': '测试书$n',
        'author': '测试',
        'type': 'txt',
        'length': 16000,
        'offset': 32,
        'artCover': 0,
        'marks': [],
        'bookmarks': [],
        'finishes': [],
        'progress': .2,
      },
    );
  }

  void add(int n, DateTime date, int ms, {String? visit}) {
    book(n);
    final rid = rows.length + 1;
    rows.add({
      'rid': rid,
      'k': 'event-$rid',
      'id': id(n),
      'day': keyDay(date),
      't': date.millisecondsSinceEpoch,
      'ms': ms,
      'hour': date.hour,
      'tzOffsetMs': date.timeZoneOffset.inMilliseconds,
      'a': 0,
      'b': 21,
      'visit': visit ?? 'v$rid',
      'segment': 'p$rid',
    });
  }

  void seed({int days = 35, int count = 4}) {
    for (int i = days - 1; i > 0; i--) {
      add(1, DateTime(now.year, now.month, now.day - i, 12), 60001);
    }
    for (int n = 1; n <= count; n++) {
      add(n, DateTime(now.year, now.month, now.day, 8, n), 6000 * n);
    }
  }

  void attach() {
    tmp = Directory.systemTemp.createTempSync('leaf-stats-widget-');
    app.root = tmp.path;
    app.db = {
      'version': 1,
      'historyStore': generation,
      'books': books,
      'events': [],
      'settings': <String, dynamic>{},
    };
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(history, _native);
    m.setMockMethodCallHandler(app.bridge, (c) async {
      if (c.method == 'save') {
        saved = Map.of(c.arguments as Map);
        return true;
      }
      if (c.method == 'soundPlay' || c.method == 'soundSilence') return null;
      throw StateError('Unexpected leaf bridge call ${c.method}');
    });
    addTearDown(() {
      m.setMockMethodCallHandler(history, null);
      m.setMockMethodCallHandler(app.bridge, null);
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
  }

  Future<Object?> _native(MethodCall c) async {
    final a = Map.from(c.arguments as Map);
    if (a['generation'] != generation) throw StateError('wrong generation');
    switch (c.method) {
      case 'revision':
        return revision;
      case 'impact':
      case 'delete':
        if (a['rev'] != revision) throw PlatformException(code: 'stale');
        final ids = (a['refs'] as List).cast<int>().toSet();
        final matches = rows.where((r) => ids.contains(r['rid'])).length;
        if (c.method == 'impact') return matches;
        if (failNextDelete) {
          failNextDelete = false;
          throw PlatformException(code: 'test_rollback');
        }
        deleteModes.add(a['allCopies'] == true);
        rows.removeWhere((r) => ids.contains(r['rid']));
        return ++revision;
      case 'query':
        final p = Map.from(a['args'] as Map), kind = a['kind'] as String;
        queries.add(kind);
        if (p['rev'] != null && p['rev'] != revision)
          throw PlatformException(code: 'stale');
        final rowsHere = rows.where((r) {
          final d = r['day'] as String;
          return (p['id'] == null || p['id'] == r['id']) &&
              (p['day'] == null || p['day'] == d) &&
              (p['low'] == null || d.compareTo(p['low'] as String) >= 0) &&
              (p['high'] == null || d.compareTo(p['high'] as String) < 0) &&
              (p['before'] == null || d.compareTo(p['before'] as String) < 0);
        }).toList();
        Map<K, int> sums<K>(String field) {
          final result = <K, int>{};
          for (final r in rowsHere) {
            final k = r[field] as K;
            result[k] = (result[k] ?? 0) + (r['ms'] as int);
          }
          return result;
        }
        switch (kind) {
          case 'scopeDays':
            final days = sums<String>('day'), keys = days.keys.toList()..sort();
            return [
              for (final d in keys)
                {
                  'day': d,
                  'ms': days[d],
                  'books': rowsHere
                      .where((r) => r['day'] == d)
                      .map((r) => r['id'])
                      .toSet()
                      .length,
                },
            ];
          case 'scopeBookIds':
            return [
              for (final i
                  in (rowsHere.map((r) => r['id'] as String).toSet().toList()
                    ..sort()))
                {'id': i},
            ];
          case 'questionable':
            return [
              {'count': 0},
            ];
          case 'ledgerCoverage':
            return [
              {'covered': rowsHere.isEmpty ? 0 : 21},
            ];
          case 'ledgerHours':
            if (emptyHours) return [];
            return [
              for (final e in sums<int>('hour').entries)
                {'hour': e.key, 'ms': e.value},
            ];
          case 'scopedRank':
            final values = sums<String>('id').entries.toList()
              ..sort((x, y) {
                final v = y.value.compareTo(x.value);
                return v == 0 ? x.key.compareTo(y.key) : v;
              });
            return [
              for (final e in values) {'id': e.key, 'ms': e.value},
            ];
          case 'archiveDates':
            final dates =
                rowsHere.map((r) => r['day'] as String).toSet().toList()
                  ..sort((x, y) => y.compareTo(x));
            return [
              for (final d in dates.take(p['limit'] as int)) {'day': d},
            ];
          case 'historySlices':
            if (failHistorySlices) {
              throw PlatformException(code: 'test_failure');
            }
            final list =
                rowsHere.where((r) {
                  final t = r['t'] as int, cursor = p['afterT'] as int?;
                  return cursor == null ||
                      t > cursor ||
                      (t == cursor &&
                          (r['rid'] as int) > (p['afterRid'] as int));
                }).toList()..sort((x, y) {
                  final d = (x['t'] as int).compareTo(y['t'] as int);
                  return d == 0
                      ? (x['rid'] as int).compareTo(y['rid'] as int)
                      : d;
                });
            return list.take(p['limit'] as int).toList();
          default:
            throw StateError('Unknown query $kind');
        }
      default:
        throw StateError('Unknown history method ${c.method}');
    }
  }
}

String? _loadedEvidenceFont;
Future<void> showStats(
  WidgetTester t,
  StatsFixture f, {
  double width = 390,
  double height = 844,
  double scale = 1,
  Brightness brightness = Brightness.light,
  String? bookId,
  bool embedded = true,
  bool canPop = false,
  bool gridOverlay = false,
}) async {
  final evidenceFont = Platform.environment['LEAF_STATS_SCREENSHOT_FONT'];
  if (evidenceFont != null && evidenceFont != _loadedEvidenceFont) {
    await t.runAsync(() async {
      final bytes = File(evidenceFont).readAsBytesSync();
      for (final name in [
        'LeafNotoSansSC',
        'CupertinoSystemText',
        'CupertinoSystemDisplay',
        'serif',
      ]) {
        final loader = FontLoader(name)
          ..addFont(Future.value(ByteData.sublistView(bytes)));
        await loader.load();
      }
      final icons = FontLoader('packages/cupertino_icons/CupertinoIcons')
        ..addFont(
          rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
        );
      await icons.load();
    });
    _loadedEvidenceFont = evidenceFont;
  }
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, height);
  addTearDown(() {
    t.view.resetDevicePixelRatio();
    t.view.resetPhysicalSize();
  });
  await t.pumpWidget(
    CupertinoApp(
      theme: CupertinoThemeData(
        brightness: brightness,
        textTheme: evidenceFont == null
            ? null
            : const CupertinoTextThemeData(
                textStyle: TextStyle(
                  fontFamily: 'LeafNotoSansSC',
                  fontSize: 17,
                ),
              ),
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: true,
          textScaler: TextScaler.linear(scale),
        ),
        child: RepaintBoundary(
          key: const ValueKey('qa-stats-screen'),
          child: gridOverlay
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    child!,
                    const IgnorePointer(
                      child: CustomPaint(painter: _ArchiveGuidePainter()),
                    ),
                  ],
                )
              : child!,
        ),
      ),
      home: canPop
          ? Navigator(
              onGenerateInitialRoutes: (_, __) => [
                CupertinoPageRoute<void>(
                  builder: (_) => const CupertinoPageScaffold(
                    backgroundColor: CupertinoColors.white,
                    child: SizedBox.expand(),
                  ),
                ),
                CupertinoPageRoute<void>(
                  builder: (_) => app.Stats(bookId, embedded: embedded),
                ),
              ],
            )
          : app.Stats(bookId, embedded: embedded),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> disposeStats(WidgetTester t) async {
  await t.pumpWidget(const SizedBox.shrink());
  await t.pumpAndSettle();
}

/// Development-only guides for archive evidence: 4dp horizontal rhythm and
/// the 20dp page gutter used by the editorial archive layout.
class _ArchiveGuidePainter extends CustomPainter {
  const _ArchiveGuidePainter();

  @override
  void paint(Canvas canvas, Size size) {
    const gutter = 20.0;
    final soft = Paint()
      ..color = const Color(0x12E91E63)
      ..strokeWidth = .5;
    final medium = Paint()
      ..color = const Color(0x42E91E63)
      ..strokeWidth = .6;
    final strong = Paint()
      ..color = const Color(0xA6E91E63)
      ..strokeWidth = .7;
    for (double y = 0; y <= size.height; y += 4) {
      final paint = y.round() % 24 == 0 ? medium : soft;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
    for (final x in [gutter, size.width - gutter]) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), strong);
    }
  }

  @override
  bool shouldRepaint(_ArchiveGuidePainter oldDelegate) => false;
}
