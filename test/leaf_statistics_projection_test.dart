import 'package:flutter_test/flutter_test.dart';
import 'package:leaf/reading_rows.dart';
import 'package:leaf/reading_stats_projection.dart';

Map<String, dynamic> sample(
  int rid,
  String id,
  int t,
  int ms, {
  String day = '2024-02-29',
  int? offset = 0,
  int hour = 12,
  String? visit,
}) => {
  'rid': rid,
  'k': 'k$rid',
  'id': id,
  't': t,
  'ms': ms,
  'day': day,
  'tzOffsetMs': offset,
  'hour': hour,
  'a': 0,
  'b': 10,
  if (visit != null) 'visit': visit,
};

void main() {
  test('既有口径：无记录/重复/冲突/异常/旧 visit/重叠真实 ms', () {
    final books = {'a': <String, dynamic>{}, 'b': <String, dynamic>{}};
    final q = sample(1, 'a', 1000, 5000);
    final conflict = sample(2, 'a', 3000, 5000);
    final raw = [
      q,
      Map.of(q),
      conflict,
      {...conflict, 'ms': 1},
      {...q, 'k': 'bad', 'hour': 33},
      sample(3, 'a', 2000, 3000),
      sample(4, 'c', 1000, 1000),
    ];
    final valid = readingRows(raw, books);
    expect(valid.questionable, 5);
    final accepted = foldReadingSessions(valid.rows);
    expect(accepted.single.ms, 8000);
    expect(accepted.single.end - accepted.single.start, 5000);
    expect(accepted.single.keys, ['k1', 'k3']);
    expect(foldReadingSessions(const []), isEmpty);
    expect(foldReadingSessions([q]).single.count, 1);
  });
  test('两分钟是显示阈值、不算中断；换书、回到原书、UTC 偏移均断开', () {
    final rows = [
      sample(1, 'a', 0, 5000),
      sample(2, 'a', 125000, 6000, hour: 13, visit: 'different'),
      sample(3, 'a', 251001, 3000),
      sample(4, 'b', 255000, 2000),
      sample(5, 'a', 259000, 7000),
      sample(6, 'a', 267000, 5000, offset: 3600000),
      sample(7, 'a', 273000, 5000, offset: null),
    ];
    final sessions = foldReadingSessions(rows);
    expect(sessions.map((x) => x.ms), [11000, 3000, 2000, 7000, 5000, 5000]);
    expect(foldReadingSessions(rows, id: 'a').length, 5);
    expect(
      sessions.fold<int>(0, (a, s) => a + s.ms),
      rows.fold<int>(0, (a, s) => a + (s['ms'] as int)),
    );
  });
  test('跨民事日期、月、年、闰日，按存储 day 分；跨普通小时不断开', () {
    final rows = [
      sample(1, 'a', 0, 5000, day: '2023-12-31', hour: 23),
      sample(2, 'a', 5000, 7000, day: '2024-01-01', hour: 0),
      sample(3, 'a', 12000, 5000, day: '2024-02-29', hour: 1),
      sample(4, 'a', 17000, 6000, day: '2024-02-29', hour: 2),
      sample(5, 'a', 23000, 5000, day: '2024-03-01', hour: 0),
    ];
    expect(foldReadingSessions(rows).map((x) => x.ms), [
      5000,
      7000,
      11000,
      5000,
    ]);
    expect(
      calendarStreaks(['2024-02-28', '2024-02-29', '2024-03-01'], '2024-03-02'),
      (current: 0, longest: 3),
    );
    expect(
      calendarStreaks([
        '2024-03-09',
        '2024-03-10',
        '2024-03-11',
        '2028-04-04',
      ], '2024-03-11'),
      (current: 3, longest: 3),
    );
    expect(calendarStreaks([], '2024-03-11'), (current: 0, longest: 0));
  });
  test('10000 短记录；夏令时折返同一小时产生两个会话', () {
    final rows = List.generate(
      10000,
      (i) => sample(
        i + 1,
        'a',
        i * 5000,
        5000,
        day: '2024-11-03',
        offset: i < 5000 ? -14400000 : -18000000,
        hour: 1,
      ),
    );
    final s = foldReadingSessions(rows);
    expect(s.length, 2);
    expect(s.map((x) => x.count), [5000, 5000]);
    expect(s.map((x) => x.ms), [25000000, 25000000]);
  });
  test('查询绑定版本/只读/缓存/会话游标/删除参数；元数据变化刷新', () async {
    final source = [
      for (var i = 0; i < 258; i++) sample(i + 1, 'a', i * 6000, 5000),
    ];
    var nQuery = 0, removed = <int>[], current = 42;
    bool fail = false;
    final wholeFlags = <bool>[];
    final calls = <String>[];
    Future<List<Map<String, dynamic>>> query(
      String op,
      Map<String, Object?> a,
    ) async {
      nQuery++;
      calls.add(op);
      if (a['rev'] != current) throw StateError('stale');
      switch (op) {
        case 'scopeDays':
          return [
            {'day': '2024-02-29', 'ms': 1290000, 'books': 1},
          ];
        case 'scopeBookIds':
          return [
            {'id': 'a'},
          ];
        case 'questionable':
          return [
            {'count': 0},
          ];
        case 'ledgerCoverage':
          return [
            {'covered': 10},
          ];
        case 'scopedRank':
          return [
            {'id': 'a', 'ms': 1290000},
          ];
        case 'ledgerHours':
          return [
            {'hour': 12, 'ms': 1290000},
          ];
        case 'historySlices':
          return source
              .skipWhile((row) => row['rid'] <= (a['afterRid'] ?? 0))
              .take(a['limit'] as int)
              .toList();
        case 'archiveDates':
          return [
            {'day': '2024-02-29'},
          ];
        default:
          throw UnsupportedError(op);
      }
    }

    final proj = ReadingStatsProjection(
      query: query,
      impact:
          (
            refs, {
            required expectedRevision,
            bool includingExactDuplicates = false,
          }) async {
            wholeFlags.add(includingExactDuplicates);
            if (expectedRevision != current) throw StateError('stale');
            return refs.length;
          },
      remove:
          (
            refs, {
            required expectedRevision,
            bool includingExactDuplicates = false,
          }) async {
            wholeFlags.add(includingExactDuplicates);
            if (expectedRevision != current || fail) throw StateError('failed');
            removed = refs;
            current++;
          },
    );
    final books = {
      'a': {
        'length': 10,
        'marks': [
          {'day': '2000-01-01'},
        ],
        'finishes': ['2024-01-01', '2024-03-01'],
      },
    };
    final scope = await proj.loadScope(
      'a',
      42,
      books: books,
      today: '2024-02-29',
    );
    final before = nQuery;
    expect(
      await proj.loadScope('a', 42, books: books, today: '2024-02-29'),
      same(scope),
    );
    expect(nQuery, before);
    expect(scope.earliestKey, '2000-01-01');
    expect(scope.coverage, 10);
    expect(scope.activeBooks, 1);
    expect(scope.annualFinished(2024), 1);
    final summary = await scope.summary('2024-02-29', '2024-03-01');
    expect(summary.hours[12], 1290000);
    expect(summary.ms, 1290000);
    expect(summary.annotations, 0);
    expect(await scope.summary('2024-02-29', '2024-03-01'), same(summary));
    final sessions = await scope.sessions('2024-02-29');
    expect(sessions.single.count, 258);
    expect(calls.where((c) => c == 'historySlices').length, 2);
    expect(sessions.single.ms, 1290000);
    expect(await physicalDeleteCount(scope, sessions.single.rows), 258);
    fail = true;
    await expectLater(
      deleteSessionRows(scope, sessions.single.rows),
      throwsStateError,
    );
    expect(removed, isEmpty);
    fail = false;
    await deleteSessionRows(
      scope,
      sessions.single.rows,
      includingExactDuplicates: true,
    );
    expect(wholeFlags.last, isTrue);
    expect(removed, source.map((r) => r['rid']));
    expect(current, 43);
    await expectLater(
      deleteSessionRows(scope, sessions.single.rows),
      throwsStateError,
    );
    await expectLater(scope.datePage(before: '2024-01-01'), throwsStateError);
  });
}
