import 'dart:collection';

typedef LedgerQuery =
    Future<List<Map<String, dynamic>>> Function(
      String kind,
      Map<String, Object?> args,
    );
typedef LedgerImpact =
    Future<int> Function(
      List<int> refs, {
      required int expectedRevision,
      bool includingExactDuplicates,
    });
typedef LedgerRemove =
    Future<void> Function(
      List<int> refs, {
      required int expectedRevision,
      bool includingExactDuplicates,
    });

/// A presentation threshold, not a new way to measure time. Session.activeUntil
/// already uses a 120 s renewed observation window. Short gaps join the display
/// group, but never contribute even one millisecond to its recorded duration.
const displaySessionGapMs = 120000;

class ReadingSessionSummary {
  const ReadingSessionSummary(
    this.id,
    this.day,
    this.start,
    this.end,
    this.ms,
    this.offset,
    this.rows,
  );
  final String id, day;
  final int start, end, ms;
  final int? offset;
  final List<Map> rows;
  int get count => rows.length;
  Iterable<String> get keys => rows.map((e) => e['k'] as String);
}

class _SessionFold {
  var _items = <Map>[];
  final List<ReadingSessionSummary> result = [];
  final String? wanted;
  String? _book, _day;
  int? _offset;
  int _start = 0, _end = 0, _ms = 0;
  _SessionFold(this.wanted);
  void flush() {
    if (_book != null && (wanted == null || wanted == _book)) {
      result.add(
        ReadingSessionSummary(
          _book!,
          _day!,
          _start,
          _end,
          _ms,
          _offset,
          List.unmodifiable(_items),
        ),
      );
    }
    _items = [];
    _ms = 0;
    _book = null;
  }

  void add(Map row) {
    final b = row['id'] as String,
        d = row['day'] as String,
        t = row['t'] as int,
        n = row['ms'] as int,
        off = row['tzOffsetMs'] as int?;
    if (_book != b ||
        _day != d ||
        _offset != off ||
        t - _end > displaySessionGapMs) {
      flush();
      _book = b;
      _day = d;
      _offset = off;
      _start = t;
      _end = t;
    }
    if (t + n > _end) _end = t + n;
    _ms += n;
    if (wanted == null || wanted == b) _items.add(row);
  }
}

/// For tests and import audits. Input must ALREADY be the validated, deduped
/// recorded-day sequence, sorted by (absolute t, stable SQLite rid). No visit
/// or wall-clock duration heuristics. Distinct overlaps retain both real ms.
List<ReadingSessionSummary> foldReadingSessions(
  Iterable<Map> rows, {
  String? id,
}) {
  final fold = _SessionFold(id);
  for (final row in rows) {
    fold.add(row);
  }
  fold.flush();
  return List.unmodifiable(fold.result);
}

class ReadingPeriodSummary {
  ReadingPeriodSummary(
    this.ms,
    this.days,
    this.volumes,
    this.hours,
    this.finished,
    this.annotations,
  ) : ranking = List.unmodifiable(volumes.keys);
  final int ms, finished, annotations;
  final Map<String, int> days, volumes;
  final List<int> hours;
  final List<String> ranking;
}

class _StatsMeta {
  final finishGroups = <List<String>>[];
  final markDays = <String>[];
  final yearly = <int, int>{};
  final active = <String>{};
  String? first;
  void remember(String d) {
    if (first == null || d.compareTo(first!) < 0) first = d;
  }

  _StatsMeta(Map books, String? scope) {
    final entries = scope == null
        ? books.entries
        : [MapEntry(scope, books[scope])];
    for (final entry in entries) {
      final m = entry.value;
      if (m is! Map) continue;
      if (m['done'] == null && m['hidden'] != true)
        active.add(entry.key as String);
      final f = m['finishes'];
      if (f is List) {
        final dates = f.whereType<String>().toList()..sort();
        if (dates.isNotEmpty) {
          finishGroups.add(dates);
          remember(dates.first);
          final years = <int>{};
          for (final day in dates) {
            if (day.length >= 4) {
              final y = int.tryParse(day.substring(0, 4));
              if (y != null) years.add(y);
            }
          }
          for (final y in years) {
            yearly[y] = (yearly[y] ?? 0) + 1;
          }
        }
      }
      final marks = m['marks'];
      if (marks is List)
        for (final m in marks) {
          if (m is Map && m['day'] is String) markDays.add(m['day'] as String);
        }
    }
    markDays.sort();
    if (markDays.isNotEmpty) remember(markDays.first);
  }
  int finished(String l, String h) {
    var n = 0;
    for (final dates in finishGroups) {
      final i = _lower(dates, l);
      if (i < dates.length && dates[i].compareTo(h) < 0) n++;
    }
    return n;
  }

  int annotations(String l, String h) =>
      _lower(markDays, h) - _lower(markDays, l);
}

int _lower(List<String> keys, String text) {
  var lo = 0, hi = keys.length;
  while (lo < hi) {
    final mid = (hi + lo) >> 1;
    if (keys[mid].compareTo(text) < 0) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo;
}

bool _nextCivil(String a, String b) {
  final start = DateTime.parse('${a}T00:00:00Z'),
      end = DateTime.parse('${b}T00:00:00Z');
  return end.difference(start).inDays == 1;
}

({int current, int longest}) calendarStreaks(
  Iterable<String> sortedDays,
  String today,
) {
  String? last;
  var run = 0, longest = 0;
  for (final d in sortedDays) {
    if (d.compareTo(today) > 0) break;
    run = last != null && _nextCivil(last, d) ? run + 1 : 1;
    if (run > longest) longest = run;
    last = d;
  }
  return (current: last == today ? run : 0, longest: longest);
}

class ReadingStatsProjection {
  ReadingStatsProjection({
    required this.query,
    required this.impact,
    required this.remove,
  });
  final LedgerQuery query;
  final LedgerImpact impact;
  final LedgerRemove remove;
  (String?, int, int, String)? _key;
  Future<ReadingScope>? _last;
  Future<ReadingScope> loadScope(
    String? id,
    int revision, {
    required Map books,
    required String today,
    int metaRevision = 0,
  }) {
    final key = (id, revision, metaRevision, today);
    if (key == _key && _last != null) return _last!;
    _key = key;
    final f = _load(id, revision, books, today).onError<Object>((e, st) {
      if (_key == key) {
        _key = null;
        _last = null;
      }
      Error.throwWithStackTrace(e, st);
    });
    _last = f;
    return f;
  }

  Future<ReadingScope> _load(
    String? id,
    int rev,
    Map books,
    String today,
  ) async {
    final args = <String, Object?>{'rev': rev, 'id': id};
    final meta = _StatsMeta(books, id);
    final results = await Future.wait([
      query('scopeDays', args),
      query('scopeBookIds', args),
      query('questionable', args),
      if (id != null)
        query('ledgerCoverage', {...args, 'length': books[id]?['length'] ?? 0}),
    ]);
    final days = <String, int>{}, counts = <String, int>{};
    for (final row in results[0]) {
      days[row['day'] as String] = row['ms'] as int;
      counts[row['day'] as String] = row['books'] as int;
    }
    final n = results[1].where((row) => meta.active.contains(row['id'])).length;
    return ReadingScope._(
      this,
      id,
      rev,
      meta,
      days,
      counts,
      n,
      results[2].single['count'] as int,
      id == null ? 0 : results[3].single['covered'] as int,
      today,
    );
  }
}

class ReadingScope {
  ReadingScope._(
    this._p,
    this.id,
    this.revision,
    this._meta,
    Map<String, int> dayMs,
    this._counts,
    this.activeBooks,
    this.questionable,
    this.coverage,
    this._today,
  ) : days = Map.unmodifiable(dayMs),
      dates = List.unmodifiable(dayMs.keys),
      ms = dayMs.values.fold(0, (s, v) => s + v),
      _streak = calendarStreaks(dayMs.keys, _today);
  final ReadingStatsProjection _p;
  final _StatsMeta _meta;
  final String? id;
  final int revision, ms, activeBooks, questionable, coverage;
  final Map<String, int> days, _counts;
  final List<String> dates;
  final String _today;
  final ({int current, int longest}) _streak;
  final _periods =
      LinkedHashMap<(String, String), Future<ReadingPeriodSummary>>();
  String? get earliestKey {
    final candidates = [
      if (dates.isNotEmpty) dates.first,
      if (_meta.first != null) _meta.first!,
    ]..sort();
    if (candidates.isEmpty) return null;
    return candidates.first.compareTo(_today) > 0 ? _today : candidates.first;
  }

  int annualFinished(int year) => _meta.yearly[year] ?? 0;
  int dayBookCount(String date) => _counts[date] ?? 0;
  int dayMillis(String date) => days[date] ?? 0;
  ({int current, int longest}) streaks(String today) =>
      today == _today ? _streak : calendarStreaks(dates, today);
  Map<String, Object?> get _args => {'rev': revision, 'id': id};
  Future<List<int>> hours(String day) async {
    final bins = List<int>.filled(24, 0);
    for (final row in await _p.query('ledgerHours', {..._args, 'day': day})) {
      bins[row['hour'] as int] = row['ms'] as int;
    }
    return List.unmodifiable(bins);
  }

  Future<ReadingPeriodSummary> summary(String low, String high) {
    final k = (low, high), old = _periods.remove((low, high));
    if (old != null) {
      _periods[k] = old;
      return old;
    }
    if (_periods.length >= 4) _periods.remove(_periods.keys.first);
    final f = _summary(low, high);
    _periods[k] = f;
    // Never poison the retry path with a previously failed Future.
    f.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {
        if (identical(_periods[k], f)) _periods.remove(k);
      },
    );
    return f;
  }

  Future<ReadingPeriodSummary> _summary(String low, String high) async {
    final rank = await _p.query('scopedRank', {
      ..._args,
      'low': low,
      'high': high,
    });
    final selected = <String, int>{}, vol = <String, int>{};
    var sum = 0;
    for (final row in rank) {
      vol[row['id'] as String] = row['ms'] as int;
      sum += row['ms'] as int;
    }
    final stop = _lower(dates, high);
    for (var i = _lower(dates, low); i < stop; i++) {
      final d = dates[i];
      selected[d] = days[d]!;
    }
    // Chronological limits for all-time can be sentinels; parse only ISO dates.
    final single =
        low.length == 10 && high.length == 10 && _nextCivil(low, high);
    final bins = single ? await hours(low) : List<int>.filled(24, 0);
    return ReadingPeriodSummary(
      sum,
      Map.unmodifiable(selected),
      Map.unmodifiable(vol),
      List.unmodifiable(bins),
      _meta.finished(low, high),
      _meta.annotations(low, high),
    );
  }

  Future<List<String>> datePage({
    String? prefix,
    String? low,
    String? high,
    String? before,
    int limit = 30,
    bool Function(String day)? where,
  }) async {
    if (limit < 1 || limit > 50) throw RangeError.range(limit, 1, 50);
    if (prefix != null &&
        !RegExp(
          r'^(?:\d{4}|\d{4}-(?:0[1-9]|1[0-2])|\d{4}-\d{2}-\d{2})$',
        ).hasMatch(prefix)) {
      throw ArgumentError.value(prefix, 'prefix');
    }
    // Explicit bounds use the native left-closed/right-open day range:
    // low is inclusive (`day >= low`), high is exclusive (`day < high`).
    final boundPattern = RegExp(r'^\d{4,}-\d{2}-\d{2}$');
    if (low != null && !boundPattern.hasMatch(low)) {
      throw ArgumentError.value(low, 'low');
    }
    if (high != null && !boundPattern.hasMatch(high)) {
      throw ArgumentError.value(high, 'high');
    }
    final effectiveLow = low ?? prefix;
    final effectiveHigh = high ?? (prefix == null ? null : '$prefix:');
    if (where == null) {
      final result = await _p.query('archiveDates', {
        ..._args,
        'low': effectiveLow,
        'high': effectiveHigh,
        'before': before,
        'limit': limit,
      });
      return List.unmodifiable(result.map((r) => r['day'] as String));
    }
    // Month-only filters use no year prefix. Scan past non-matching days in
    // pages so the native query stays a simple ordered range scan.
    final result = <String>[];
    String? cursor = before;
    const pageSize = 50;
    while (result.length < limit) {
      final page = await _p.query('archiveDates', {
        ..._args,
        'low': effectiveLow,
        'high': effectiveHigh,
        'before': cursor,
        'limit': pageSize,
      });
      if (page.isEmpty) break;
      for (final row in page) {
        final day = row['day'] as String;
        if (where(day)) result.add(day);
        if (result.length >= limit) break;
      }
      cursor = page.last['day'] as String;
      if (page.length < pageSize) break;
    }
    return List.unmodifiable(result);
  }

  Future<List<ReadingSessionSummary>> sessions(String date) async {
    final fold = _SessionFold(id);
    int? t, rid;
    while (true) {
      final page = await _p.query('historySlices', {
        'rev': revision,
        'day': date,
        'afterT': t,
        'afterRid': rid,
        'limit': 256,
      });
      for (final r in page) {
        fold.add(r);
      }
      if (page.length < 256) break;
      final last = page.last;
      final nextT = last['t'] as int, nextRid = last['rid'] as int;
      if (t != null && (nextT < t || (nextT == t && nextRid <= rid!)))
        throw StateError('阅读记录游标未前进');
      t = nextT;
      rid = nextRid;
    }
    fold.flush();
    return List.unmodifiable(fold.result);
  }
}

List<int> _rowRefs(Iterable<Map> targets) {
  final ids = <int>{};
  for (final r in targets) {
    final id = r['rid'];
    if (id is! int || id <= 0) throw StateError('过期的阅读记录');
    ids.add(id);
  }
  if (ids.isEmpty) throw StateError('未选择阅读记录');
  return ids.toList(growable: false);
}

Future<int> physicalDeleteCount(
  ReadingScope scope,
  Iterable<Map> targets, {
  bool includingExactDuplicates = false,
}) => scope._p.impact(
  _rowRefs(targets),
  expectedRevision: scope.revision,
  includingExactDuplicates: includingExactDuplicates,
);
Future<void> deleteSessionRows(
  ReadingScope scope,
  Iterable<Map> targets, {
  bool includingExactDuplicates = false,
}) => scope._p.remove(
  _rowRefs(targets),
  expectedRevision: scope.revision,
  includingExactDuplicates: includingExactDuplicates,
);
