part of '../main.dart';

DateTime _civilAdd(DateTime d, int days) =>
    DateTime(d.year, d.month, d.day + days);
int _civilDistance(DateTime start, DateTime end) => DateTime.utc(
  end.year,
  end.month,
  end.day,
).difference(DateTime.utc(start.year, start.month, start.day)).inDays;
String duration(int ms) =>
    _durationParts(max(0, ms)).map((p) => '${p.$1} ${p.$2}').join(' ');
int total(Iterable rows) => rows.fold<int>(0, (n, e) => n + (e['ms'] as int));
String clock(int ms, [int? offset]) {
  final d = DateTime.fromMillisecondsSinceEpoch(
    ms + (offset ?? 0),
    isUtc: offset != null,
  );
  return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

DateTime _statsStart(int p, DateTime d) => switch (p) {
  0 => DateTime(d.year, d.month, d.day),
  1 => _civilAdd(d, 1 - d.weekday),
  2 => DateTime(d.year, d.month),
  3 => DateTime(d.year),
  _ => DateTime(1),
};
DateTime _statsEnd(int p, DateTime d) => switch (p) {
  0 => _civilAdd(d, 1),
  1 => _civilAdd(_statsStart(p, d), 7),
  2 => DateTime(d.year, d.month + 1),
  3 => DateTime(d.year + 1),
  _ => DateTime(9999, 12, 31),
};
String _statsPeriodLabel(int p, DateTime d) {
  if (p == 4) return '全部时间';
  if (p == 3) return '${d.year} 年';
  if (p == 2) return '${d.year} 年 ${d.month} 月';
  if (p == 0) return '${d.year} 年 ${d.month} 月 ${d.day} 日';
  final a = _statsStart(1, d), b = _civilAdd(a, 6);
  return a.year == b.year
      ? '${a.year} 年 ${a.month} 月 ${a.day} 日 – ${a.month == b.month ? '' : '${b.month} 月 '}${b.day} 日'
      : '${a.year} 年 ${a.month} 月 ${a.day} 日 – ${b.year} 年 ${b.month} 月 ${b.day} 日';
}

String _statsWeekday(DateTime d) => '星期${'一二三四五六日'[d.weekday - 1]}';

// Overview date headings avoid a form-like year for the current year, while
// cross-year ranges always spell out both years.
String _overviewDateLabel(int period, DateTime at, DateTime today) {
  if (period == 0) {
    final year = at.year == today.year ? '' : '${at.year}年';
    return '$year${at.month}月${at.day}日';
  }
  if (period == 1) {
    final a = _statsStart(1, at), b = _civilAdd(a, 6);
    final withYear = a.year != today.year || b.year != a.year;
    final head = withYear ? '${a.year}年${a.month}月${a.day}日' : '${a.month}月${a.day}日';
    final tail = withYear && b.year != a.year
        ? '${b.year}年${b.month}月${b.day}日'
        : a.month == b.month
        ? '${b.day}日'
        : '${b.month}月${b.day}日';
    return '$head \u2014 $tail';
  }
  if (period == 2) return '${at.year}年${at.month}月';
  if (period == 3) return '${at.year}年';
  if (period == 4) return '全部时间';
  return _statsPeriodLabel(period, at);
}

bool _statsBookHasMeta(String id) => books[id] is Map;
String _statsBookDisplayTitle(String id) {
  final m = books[id];
  if (m is! Map) return '已移除的书籍';
  final t = m['title'];
  return t is String && t.trim().isNotEmpty ? t : '未命名图书';
}

String _statsBookAuthor(String id) {
  final m = books[id];
  if (m is! Map) return '';
  final a = m['author'];
  return a is String ? a.trim() : '';
}

// Reuse the shelf cover renderer, including its spine gradient and shadow.
// Missing or malformed metadata keeps the collection placeholder instead of
// fabricating a cover from unrelated fields.
Widget _statsBookCover(BuildContext c, String id) {
  final m = books[id];
  final show =
      m is Map &&
      m['title'] is String &&
      (m['author'] == null || m['author'] is String);
  if (show) return ExcludeSemantics(child: cover(id, hero: false));
  return ExcludeSemantics(
    child: AspectRatio(
      aspectRatio: 2 / 3,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(3),
          color: _favoritesCanvas.resolveFrom(c),
        ),
        child: Center(
          child: Icon(
            CupertinoIcons.book,
            size: 21,
            color: LeafColors.muted.resolveFrom(c),
          ),
        ),
      ),
    ),
  );
}

class _StatsView {
  final int period;
  final DateTime anchor, firstBar;
  final bool byYear;
  final ReadingScope scope;
  final ReadingPeriodSummary part;
  final List<int> bars;
  const _StatsView(
    this.period,
    this.anchor,
    this.scope,
    this.part,
    this.firstBar,
    this.bars,
    this.byYear,
  );
  static Future<_StatsView> read(int p, DateTime a, ReadingScope s) async {
    final start = _statsStart(p, a), end = _statsEnd(p, a);
    final row = await s.summary(
      p == 4 ? '0000-01-01' : dateKey(start),
      p == 4 ? '9999-99-99' : dateKey(end),
    );
    DateTime first = start;
    bool yearly = false;
    int length = switch (p) {
      0 => 24,
      1 => 7,
      2 => _civilDistance(start, end),
      3 => 12,
      _ => 0,
    };
    if (p == 4 && row.days.isNotEmpty) {
      final from = DateTime.parse(s.dates.first),
          to = DateTime.parse(s.dates.last);
      final n = (to.year - from.year) * 12 + to.month - from.month + 1;
      yearly = n > 24;
      first = yearly ? DateTime(from.year) : DateTime(from.year, from.month);
      length = yearly ? to.year - from.year + 1 : n;
    }
    final values = p == 0
        ? List<int>.of(row.hours)
        : List<int>.filled(length, 0);
    if (p != 0) {
      for (final entry in row.days.entries) {
        final d = DateTime.parse(entry.key);
        final i = switch (p) {
          1 => d.weekday - 1,
          2 => d.day - 1,
          3 => d.month - 1,
          _ =>
            yearly
                ? d.year - first.year
                : (d.year - first.year) * 12 + d.month - first.month,
        };
        if (i >= 0 && i < values.length) values[i] += entry.value;
      }
    }
    return _StatsView(p, a, s, row, first, values, yearly);
  }
}

class Stats extends StatefulWidget {
  final String? id;
  final bool embedded;
  final _OpenStatsRecord? openRecord;
  const Stats(
    this.id, {
    super.key,
    this.openRecord,
    this.embedded = false,
  });
  @override
  State<Stats> createState() => _Stats();
}

class _Stats extends State<Stats> with WidgetsBindingObserver {
  final _statsScroll = ScrollController();
  final _projection = ReadingStatsProjection(
    query: historyQuery,
    impact: historyDeleteImpact,
    remove: deleteHistoryRefs,
  );
  late int period;
  DateTime at = DateTime.now();
  final _last = <int, DateTime>{};
  final fileKey = GlobalKey();
  Future<ReadingScope>? _scopeFuture;
  Future<_StatsView>? _viewFuture;
  Object? _scopeKey, _viewKey;
  _StatsView? _lastOverview, _lastArchive;
  int _localRefresh = 0;
  Timer? _midnight;
  bool _exporting = false;
  bool get _isOverview => widget.embedded && widget.id == null;
  int get _defaultPeriod => _isOverview ? 4 : (widget.id == null ? 2 : 4);
  bool _matchesPeriod(_StatsView? view) =>
      view != null &&
      view.period == period &&
      dateKey(view.anchor) == dateKey(at);

  @override
  void initState() {
    super.initState();
    period = _defaultPeriod;
    WidgetsBinding.instance.addObserver(this);
    _anchorClock();
  }

  @override
  void didUpdateWidget(Stats old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id || old.embedded != widget.embedded) {
      _last.clear();
      _lastOverview = null;
      _lastArchive = null;
      period = _defaultPeriod;
      at = DateTime.now();
      _invalidate();
    }
  }

  void _invalidate() {
    _scopeKey = null;
    _viewKey = null;
    _localRefresh++;
  }

  void _setState(VoidCallback fn) => setState(fn);

  void _refresh() {
    if (mounted) setState(_invalidate);
  }

  void _anchorClock() {
    _midnight?.cancel();
    final n = DateTime.now();
    _midnight = Timer(
      DateTime(n.year, n.month, n.day + 1).difference(n) +
          const Duration(milliseconds: 50),
      () {
        if (!mounted) return;
        _refresh();
        _anchorClock();
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
      _anchorClock();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _midnight?.cancel();
    _statsScroll.dispose();
    super.dispose();
  }

  void _backToPeriod() {
    if (!_statsScroll.hasClients || _statsScroll.offset <= 0) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _statsScroll.jumpTo(0);
    } else {
      _statsScroll.animateTo(
        0,
        duration: const Duration(milliseconds: 230),
        curve: Curves.easeOutCubic,
      );
    }
  }

  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  void _go(int p, DateTime date, {bool top = false}) {
    final day = DateTime(date.year, date.month, date.day);
    setState(() {
      _last[period] = at;
      period = p;
      at = day.isAfter(_today) ? _today : day;
      _last[p] = at;
    });
    if (top)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _backToPeriod();
      });
  }

  void day(String d) => _go(0, DateTime.parse(d), top: true);
  DateTime _offsetPeriod(int n) => switch (period) {
    0 => _civilAdd(at, n),
    1 => _civilAdd(at, 7 * n),
    2 => _statsMonthDay(at.year, at.month + n, at.day),
    _ => DateTime(at.year + n),
  };
  // Civil period overlap, not simply "day at midnight < earliest", keeps
  // the first week available when its first logged date falls on Wednesday.
  bool _canShift(int n, DateTime earliest) {
    if (period == 4) return false;
    final target = _offsetPeriod(n);
    return !_statsStart(period, target).isAfter(_today) &&
        _statsEnd(period, target).isAfter(earliest);
  }

  void shift(int n, DateTime earliest) {
    if (_canShift(n, earliest)) _go(period, _offsetPeriod(n));
  }

  Future<void> _pick(DateTime earliest, {Map<String, int>? recordDays}) async {
    if (period == 4) return;
    final init = at.isBefore(earliest) ? earliest : at;
    final chosen = await _pickStatsDate(
      context,
      initial: init,
      first: earliest,
      last: _today,
      precision: period == 3
          ? 2
          : period == 2
          ? 1
          : 0,
      recordDays: recordDays,
    );
    if (mounted && chosen != null) _go(period, chosen);
  }

  Future<_StatsView> _load(DateTime now) {
    final today = dateKey(now), id = widget.id, meta = _readingDataRevision;
    final sk = (id, meta, _localRefresh, today);
    if (_scopeKey != sk) {
      _scopeKey = sk;
      _scopeFuture = () async {
        final rev = await historyRevision();
        return _projection.loadScope(
          id,
          rev,
          books: books,
          today: today,
          metaRevision: meta,
        );
      }();
      _viewKey = null;
    }
    final vk = (sk, period, dateKey(at));
    if (vk != _viewKey) {
      _viewKey = vk;
      final p = period, d = at;
      _viewFuture = _scopeFuture!.then((s) => _StatsView.read(p, d, s));
    }
    return _viewFuture!;
  }

  @override
  Widget build(BuildContext c) {
    if (_isOverview) return _buildOverview(c);
    if (widget.id != null) return _buildStatsArchive(this, c);
    return _buildLegacy(c);
  }
}
