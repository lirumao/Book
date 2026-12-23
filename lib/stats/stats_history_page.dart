part of '../main.dart';

// These routes hold their own filters, pagination and scroll state. A calendar
// tap does not mutate the period or scroll controller of its parent.
Future<ReadingScope> _historyScope(
  ReadingStatsProjection projection,
  String? id,
) async {
  final rev = await historyRevision();
  return projection.loadScope(
    id,
    rev,
    books: books,
    today: dateKey(DateTime.now()),
    metaRevision: _readingDataRevision,
  );
}

Future<int?> _archiveRevision() async {
  try {
    return await historyRevision();
  } catch (_) {
    return null;
  }
}

Future<void> _showStatsHistory(
  BuildContext c, {
  required ReadingStatsProjection projection,
  String? id,
  required VoidCallback changed,
}) async {
  final old = await _archiveRevision();
  if (!c.mounted) return;
  await push<void>(c, _ReadingHistoryPage(projection: projection, bookId: id));
  if (!c.mounted) return;
  final next = await _archiveRevision();
  if (c.mounted && (next == null || next != old)) changed();
}

Future<void> _showStatsDay(
  BuildContext c, {
  required ReadingStatsProjection projection,
  String? id,
  required String date,
  required VoidCallback changed,
}) async {
  final old = await _archiveRevision();
  if (!c.mounted) return;
  await push<void>(
    c,
    _ReadingDayPage(projection: projection, bookId: id, date: date),
  );
  if (!c.mounted) return;
  // Also covers device Back/swipe after a mutation, without overriding the
  // platform's interactive back gesture. Reads compact revisioned snapshots.
  final next = await _archiveRevision();
  if (!c.mounted) return;
  if (next == null || next != old) changed();
}

Future<void> _showStatsRank(
  BuildContext c, {
  required ReadingStatsProjection projection,
  required DateTime at,
  required int period,
  required _OpenStatsRecord? openRecord,
  VoidCallback? changed,
  bool overview = false,
}) async {
  final old = await _archiveRevision();
  if (!c.mounted) return;
  await push<void>(
    c,
    _ReadingRankPage(
      projection: projection,
      period: period,
      at: at,
      openRecord: openRecord,
      overview: overview,
    ),
  );
  if (!c.mounted) return;
  final next = await _archiveRevision();
  if (c.mounted && (next == null || next != old)) changed?.call();
}

CupertinoNavigationBar _archiveBar(String title) =>
    CupertinoNavigationBar(transitionBetweenRoutes: false, middle: Text(title));

Widget _archiveButton(String text, VoidCallback? onTap, {Key? key}) =>
    CupertinoButton(
      key: key,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      minimumSize: const Size(44, 44),
      onPressed: onTap,
      child: Text(
        text,
        textAlign: TextAlign.start,
        style: const TextStyle(fontSize: 15),
      ),
    );

Widget _archiveInfo(BuildContext c, String text) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 12),
  child: Text(text, style: _statsCaption(c, size: 14)),
);

String _historyTitle(String id) => (books[id]?['title'] as String?) ?? '未命名图书';
String _historyDayLabel(String date) {
  final d = DateTime.parse(date);
  return '${d.year}年${d.month}月${d.day}日';
}

DateTime _historyFirstDate(ReadingScope? s) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  DateTime earliest = today;
  if (s != null && s.dates.isNotEmpty) {
    final d = DateTime.parse(s.dates.first);
    earliest = d.isAfter(today) ? today : d;
  }
  // Keep a small browsing window even for a young archive, and let empty
  // historical days inside the range remain selectable.
  final year = min(earliest.year, today.year - 2);
  return DateTime(max(1, year));
}

List<_ArchiveBook> _historyBookOptions() {
  final ids = books.keys.whereType<String>().toList()
    ..sort((a, b) {
      final compare = _historyTitle(a).compareTo(_historyTitle(b));
      return compare == 0 ? a.compareTo(b) : compare;
    });
  return [
    for (final id in ids)
      (
        id: id,
        label: _historyTitle(id),
        searchKey: '${_historyTitle(id)} ${books[id]['author'] ?? ''}'.toLowerCase(),
      ),
  ];
}

String _historyDayFilterLabel(DateTime day) =>
    '${day.year}年${day.month}月${day.day}日';

class _ReadingHistoryPage extends StatefulWidget {
  const _ReadingHistoryPage({required this.projection, this.bookId});
  final ReadingStatsProjection projection;
  final String? bookId;
  @override
  State<_ReadingHistoryPage> createState() => _ReadingHistoryPageState();
}

class _ReadingHistoryPageState extends State<_ReadingHistoryPage> {
  final _scroll = ScrollController();
  final _dates = <String>[];
  final _breakdowns = <String, Map<String, int>?>{};
  ReadingScope? _scope;
  String? _book;
  _HistoryTimeMode _mode = _HistoryTimeMode.all;
  _YearMonth _start = (year: 2000, month: 1);
  _YearMonth _end = (year: 2000, month: 1);
  DateTime? _day;
  bool _busy = false, _more = true, _failed = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _book = widget.bookId;
    final now = DateTime.now();
    final first = _historyFirstDate(null);
    _start = (year: first.year, month: 1);
    _end = (year: now.year, month: now.month);
    _scroll.addListener(_onScroll);
    _load(reset: true);
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients || _busy || !_more || _failed) return;
    final p = _scroll.position;
    if (p.maxScrollExtent - p.pixels <= 360) _load();
  }

  String _ymd(int year, int month, int day) =>
      '${year.toString().padLeft(4, '0')}-'
      '${month.toString().padLeft(2, '0')}-'
      '${day.toString().padLeft(2, '0')}';

  // Left-closed/right-open natural bounds. The stored day aggregates are
  // already split per calendar day by the native projection, so a session
  // crossing a filter boundary contributes only its in-range days.
  ({String low, String high})? get _rangeBounds {
    if (_day != null) {
      return (
        low: dateKey(_day!),
        high: dateKey(_civilAdd(_day!, 1)),
      );
    }
    switch (_mode) {
      case _HistoryTimeMode.all:
        return null;
      case _HistoryTimeMode.year:
        return (
          low: _ymd(_start.year, 1, 1),
          high: _ymd(_end.year + 1, 1, 1),
        );
      case _HistoryTimeMode.month:
        final endYear = _end.month == 12 ? _end.year + 1 : _end.year;
        final endMonth = _end.month == 12 ? 1 : _end.month + 1;
        return (
          low: _ymd(_start.year, _start.month, 1),
          high: _ymd(endYear, endMonth, 1),
        );
    }
  }

  Future<Map<String, int>> _dayBreakdown(ReadingScope s, String date) async {
    final totals = <String, int>{};
    for (final session in await s.sessions(date)) {
      totals[session.id] = (totals[session.id] ?? 0) + session.ms;
    }
    return totals;
  }

  Future<Map<String, int>?> _safeBreakdown(
    ReadingScope s,
    String date,
  ) async {
    try {
      return await _dayBreakdown(s, date);
    } catch (_) {
      return null;
    }
  }

  Future<void> _load({bool reset = false, bool preserve = false}) async {
    if (!reset && (_busy || !_more)) return;
    final tag = ++_generation;
    final keep = preserve ? max(30, _dates.length) : 30;
    final range = _rangeBounds;
    String? before = reset || _dates.isEmpty ? null : _dates.last;
    final id = _book;
    if (reset && !preserve && _scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _busy = true;
      _failed = false;
      if (reset && !preserve) {
        _dates.clear();
        _breakdowns.clear();
        _scope = null;
      }
    });
    try {
      final s = !reset && _scope != null
          ? _scope!
          : await _historyScope(widget.projection, id);
      final found = <String>[];
      bool more = true;
      while (found.length < keep && more) {
        final limit = min(30, keep - found.length);
        // limit <= 30: peek via one exact exclusive-cursor query to avoid a
        // phantom extra page when there are exactly 30, 60, ... dates.
        final batch = await s.datePage(
          low: range?.low,
          high: range?.high,
          before: before,
          limit: limit,
        );
        if (!mounted || tag != _generation) return;
        found.addAll(batch);
        more = batch.length == limit;
        if (batch.isNotEmpty) before = batch.last;
      }
      if (more)
        more = (await s.datePage(
          low: range?.low,
          high: range?.high,
          before: before,
          limit: 1,
        )).isNotEmpty;
      if (!mounted || tag != _generation) return;
      final need = reset
          ? found
          : found.where((d) => !_breakdowns.containsKey(d)).toList();
      final values = await Future.wait(need.map((d) => _safeBreakdown(s, d)));
      if (!mounted || tag != _generation) return;
      final fresh = <String, Map<String, int>?>{
        for (var i = 0; i < need.length; i++) need[i]: values[i],
      };
      setState(() {
        _scope = s;
        if (reset) {
          _dates.clear();
          _breakdowns.clear();
        }
        _dates.addAll(found);
        _breakdowns.addAll(fresh);
        _busy = false;
        _more = more;
      });
    } catch (_) {
      if (mounted && tag == _generation)
        setState(() {
          _busy = false;
          _failed = true;
        });
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now(), today = _statsDateOnly(now);
    final first = _historyFirstDate(_scope);
    DateTime initial;
    if (_day != null) {
      initial = _day!;
    } else if (_mode != _HistoryTimeMode.all) {
      final y = _end.year;
      final m = _end.month;
      initial = _statsMonthDay(y, m, min(today.day, DateTime(y, m + 1, 0).day));
    } else {
      initial = today;
    }
    initial = _statsBoundDate(initial, first, today);
    final d = await _pickStatsDate(
      context,
      initial: initial,
      first: first,
      last: today,
      precision: 0,
      recordDays: _scope?.days,
    );
    if (!mounted || d == null) return;
    _day = _statsDateOnly(d);
    _mode = _HistoryTimeMode.month;
    _start = (year: _day!.year, month: _day!.month);
    _end = _start;
    await _load(reset: true);
  }

  Future<void> _openFilter() async {
    final result = await _bookPanel<_HistoryFilterValue>(
      context: context,
      builder: (_) => _HistoryFilterSheet(
        bookId: widget.bookId,
        initial: (
          mode: _mode,
          start: _start,
          end: _end,
          day: _day,
          book: _book,
        ),
        firstYear: _historyFirstDate(_scope).year,
      ),
    );
    if (!mounted || result == null) return;
    _mode = result.mode;
    _start = result.start;
    _end = result.end;
    _day = result.day;
    _book = result.book;
    await _load(reset: true);
  }

  Future<void> _openDay(String day) async {
    final old = _scope?.revision;
    await push<void>(
      context,
      _ReadingDayPage(projection: widget.projection, date: day, bookId: _book),
    );
    if (!mounted) return;
    try {
      if (old != await historyRevision() && mounted)
        await _load(reset: true, preserve: true);
    } catch (_) {
      if (mounted) await _load(reset: true, preserve: true);
    }
  }

  Widget _actionButton(
    BuildContext c, {
    required Key key,
    required String label,
    required VoidCallback onPressed,
    IconData? glyph,
    Widget? mark,
  }) => CupertinoButton(
    key: key,
    minimumSize: const Size.square(LeafSpacing.target),
    padding: EdgeInsets.zero,
    pressedOpacity: LeafMotion.pressOpacity,
    onPressed: onPressed,
    child:
        mark ??
        LeafIcon.fromData(
          glyph!,
          size: 22,
          semanticLabel: label,
          color: LeafColors.brand.resolveFrom(c),
        ),
  );

  Widget _header(BuildContext c) {
    final brand = LeafColors.brand.resolveFrom(c);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2, left: 10, right: 10),
          child: Row(
            children: [
              _actionButton(
                c,
                key: const ValueKey('stats-history-back'),
                label: '返回',
                glyph: CupertinoIcons.chevron_left,
                onPressed: () => Navigator.maybePop(context),
              ),
              const Spacer(),
              _actionButton(
                c,
                key: const ValueKey('stats-history-calendar'),
                label: '按日期定位',
                mark: LeafCalendarDaysIcon(
                  size: 22.5,
                  color: brand,
                  semanticLabel: '按日期定位',
                ),
                onPressed: _pickDate,
              ),
              _actionButton(
                c,
                key: const ValueKey('stats-history-filter'),
                label: '筛选',
                glyph: CupertinoIcons.slider_horizontal_3,
                onPressed: _openFilter,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            LeafSpacing.gutter,
            4,
            LeafSpacing.gutter,
            0,
          ),
          child: Semantics(
            header: true,
            child: Text(
              '阅读历史',
              key: const ValueKey('stats-history-title'),
              style: LeafTypography.heading.copyWith(
                color: LeafColors.foreground.resolveFrom(c),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _monthHeader(BuildContext c, String ym, {required bool first}) {
    final year = int.parse(ym.substring(0, 4));
    final month = int.parse(ym.substring(5, 7));
    return Padding(
      key: ValueKey('stats-history-month-$ym'),
      padding: EdgeInsets.only(
        left: LeafSpacing.gutter,
        right: LeafSpacing.gutter,
        top: first ? 18 : 36,
        bottom: 8,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Semantics(
            header: true,
            child: Text(
              '$month月',
              style: TextStyle(
                color: LeafColors.foreground.resolveFrom(c),
                fontSize: 22,
                height: 1.2,
                fontWeight: FontWeight.w600,
                fontFeatures: LeafTypography.numbers,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '$year年',
            style: TextStyle(
              color: LeafColors.muted.resolveFrom(c),
              fontSize: 13,
              height: 1.3,
              fontWeight: FontWeight.w400,
              fontFeatures: LeafTypography.numbers,
            ),
          ),
        ],
      ),
    );
  }

  Widget _dayBooks(
    BuildContext c,
    String date,
    Map<String, int>? totals,
    int count,
  ) {
    if (totals == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 2, bottom: 6),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _load(reset: true, preserve: true),
          child: Text(
            '无法读取当日书目，点此重试',
            style: _statsCaption(c, size: 13),
          ),
        ),
      );
    }
    final entries = totals.entries.toList()
      ..sort((a, b) {
        final cmp = b.value.compareTo(a.value);
        return cmp == 0 ? a.key.compareTo(b.key) : cmp;
      });
    if (entries.isEmpty) {
      if (count <= 0) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text('暂无书目信息', style: _statsCaption(c, size: 13)),
      );
    }
    final showDuration = entries.length > 1;
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Column(
        children: [
          for (var i = 0; i < entries.length; i++) ...[
            if (i > 0) const SizedBox(height: 14),
            _HistoryBookRow(
              id: entries[i].key,
              ms: entries[i].value,
              showDuration: showDuration,
            ),
          ],
        ],
      ),
    );
  }

  Widget _dayEntry(BuildContext c, String date) {
    final s = _scope;
    if (s == null) return const SizedBox.shrink();
    final d = DateTime.parse(date);
    final ms = s.days[date] ?? 0;
    final count = s.dayBookCount(date);
    final foreground = LeafColors.foreground.resolveFrom(c);
    final muted = LeafColors.muted.resolveFrom(c);
    final scale = MediaQuery.textScalerOf(c);
    final dayColumn = max(scale.scale(34) * 1.26, scale.scale(12) * 3.2);
    const gap = 18.0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: LeafSpacing.gutter),
      child: Column(
        key: ValueKey('stats-history-entry-$date'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            label:
                '${d.month}月${d.day}日，${_statsWeekday(d)}，${_readingDetail(ms)}，$count 本书，查看当日记录',
            onTap: () => _openDay(date),
            child: ExcludeSemantics(
              child: GestureDetector(
                key: ValueKey('stats-history-date-$date'),
                behavior: HitTestBehavior.opaque,
                onTap: () => _openDay(date),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: dayColumn,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${d.day}',
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                color: foreground,
                                fontSize: 34,
                                height: 1.05,
                                fontWeight: FontWeight.w500,
                                fontFeatures: LeafTypography.numbers,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _statsWeekday(d),
                              style: TextStyle(
                                color: muted,
                                fontSize: 12,
                                height: 1.3,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: gap),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: SizedBox(
                            width: double.infinity,
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 10,
                              runSpacing: 2,
                              children: [
                                Text(
                                  _statsDuration(ms),
                                  style: TextStyle(
                                    color: foreground,
                                    fontSize: 16,
                                    height: 1.35,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: LeafTypography.numbers,
                                  ),
                                ),
                                Text(
                                  '$count 本书',
                                  style: _statsCaption(c, size: 13),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.only(left: dayColumn + gap),
            child: _dayBooks(c, date, _breakdowns[date], count),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  Widget _footer(BuildContext c) {
    if (_busy)
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Center(child: CupertinoActivityIndicator()),
      );
    if (_failed)
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: CupertinoButton(
            key: const ValueKey('stats-history-retry'),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            minimumSize: const Size(44, 44),
            onPressed: () =>
                _load(reset: _dates.isEmpty, preserve: _dates.isNotEmpty),
            child: const Text('加载失败，重试'),
          ),
        ),
      );
    if (_dates.isEmpty)
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          LeafSpacing.gutter,
          44,
          LeafSpacing.gutter,
          24,
        ),
        child: Text('没有符合条件的阅读记录', style: _statsCaption(c, size: 14)),
      );
    if (_more)
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: CupertinoButton(
            key: const ValueKey('stats-history-more'),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            minimumSize: const Size(44, 44),
            onPressed: _load,
            child: Text('加载更早记录', style: _statsCaption(c, size: 13)),
          ),
        ),
      );
    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext c) {
    final entries = <(bool, String)>[];
    String? month;
    for (final date in _dates) {
      final key = date.substring(0, 7);
      if (key != month) {
        entries.add((true, key));
        month = key;
      }
      entries.add((false, date));
    }
    return CupertinoPageScaffold(
      key: const ValueKey('stats-history-page'),
      backgroundColor: LeafColors.appSurface.resolveFrom(c),
      child: SafeArea(
        bottom: false,
        child: ListView.builder(
          key: const ValueKey('stats-history-scroll'),
          controller: _scroll,
          padding: EdgeInsets.only(
            bottom: 28 + MediaQuery.viewPaddingOf(c).bottom,
          ),
          itemCount: entries.length + 2,
          itemBuilder: (context, i) {
            if (i == 0) return _header(c);
            if (i <= entries.length) {
              final (isMonth, value) = entries[i - 1];
              return isMonth
                  ? _monthHeader(c, value, first: i == 1)
                  : _dayEntry(c, value);
            }
            return _footer(c);
          },
        ),
      ),
    );
  }
}

class _HistoryBookRow extends StatelessWidget {
  const _HistoryBookRow({
    required this.id,
    required this.ms,
    this.showDuration = true,
  });
  final String id;
  final int ms;
  final bool showDuration;

  @override
  Widget build(BuildContext c) {
    final exists = _statsBookHasMeta(id);
    final title = _statsBookDisplayTitle(id);
    final author = _statsBookAuthor(id);
    final foreground = LeafColors.foreground.resolveFrom(c);
    final muted = LeafColors.muted.resolveFrom(c);
    final timed = showDuration && ms > 0;
    return Semantics(
      label:
          '$title${author.isEmpty ? '' : '，$author'}${timed ? '，${_readingDetail(ms)}' : ''}',
      child: ExcludeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 50, child: _statsBookCover(c, id)),
            const SizedBox(width: 14),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: exists ? foreground : muted,
                        fontSize: 16,
                        height: 1.35,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (author.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        author,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: muted,
                          fontSize: 13,
                          height: 1.35,
                        ),
                      ),
                    ],
                    if (timed) ...[
                      const SizedBox(height: 4),
                      Text(
                        _statsDuration(ms),
                        style: _statsCaption(c, size: 12),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

