part of '../main.dart';

// values reuse the existing dark surfaces and preserve the same hierarchy.
abstract final class _DayTokens {
  static const bg = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFFFFFFF),
    darkColor: bookDarkSurface,
  );
  static const text = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF141414),
    darkColor: bookDarkText,
  );
  static const secondary = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF666C72),
    darkColor: Color(0xFFA9ADB5),
  );
  static const muted = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF70767C),
    darkColor: Color(0xFF9A9EA6),
  );
  static const accentSoft = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFA5BBD6),
    darkColor: Color(0xFF54729C),
  );
  static const accentLight = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFB6C9E1),
    darkColor: Color(0xFF33465F),
  );
  static const accentMedium = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF8BA6C9),
    darkColor: Color(0xFF4E6B93),
  );
  static const track = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFEFF1F3),
    darkColor: Color(0xFF26272C),
  );
  static const dot = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFB9BEC3),
    darkColor: Color(0xFF5C6068),
  );
  static const chevron = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF9DA3AA),
    darkColor: Color(0xFF6F737B),
  );
}

// The hero duration always exposes minutes and padded seconds, including an
// empty day (0 分 00 秒), and adds hours once the total reaches an hour.
List<(String, String)> _dayHeroUnits(int ms) {
  final total = max(0, ms) ~/ 1000;
  final hours = total ~/ 3600;
  final minutes = total % 3600 ~/ 60;
  final seconds = total % 60;
  return [
    if (hours > 0) ('$hours', '小时'),
    ('$minutes', '分'),
    (seconds.toString().padLeft(2, '0'), '秒'),
  ];
}

String _dayHeroLabel(int ms) =>
    _dayHeroUnits(ms).map((u) => '${u.$1} ${u.$2}').join(' ');

// Compact day labels keep seconds for totals over an hour and never show
// milliseconds outside the expanded exact rows.
String _dayDurationText(int ms) => _formatParts([
  for (final part in _durationParts(ms, exact: true))
    if (part.$2 != '毫秒') part,
]);

int? _dayHourOf(int stamp, int? offset) {
  final d = DateTime.fromMillisecondsSinceEpoch(
    stamp + (offset ?? 0),
    isUtc: offset != null,
  );
  return d.hour >= 0 && d.hour < 24 ? d.hour : null;
}

class _ReadingDayPage extends StatefulWidget {
  const _ReadingDayPage({
    required this.projection,
    required this.date,
    this.bookId,
  });
  final ReadingStatsProjection projection;
  final String date;
  final String? bookId;
  @override
  State<_ReadingDayPage> createState() => _ReadingDayPageState();
}

typedef _DayBook = ({
  String id,
  int ms,
  List<ReadingSessionSummary> sessions,
});
typedef _LoadedDay = ({
  ReadingScope scope,
  int totalMs,
  int sessionCount,
  List<_DayBook> books,
  List<int> hours,
  bool hourFallback,
});

class _ReadingDayPageState extends State<_ReadingDayPage> {
  late Future<_LoadedDay> _pending;
  final _expandedBooks = <String>{};

  @override
  void initState() {
    super.initState();
    _pending = _read();
  }

  Future<_LoadedDay> _read() async {
    final s = await _historyScope(widget.projection, widget.bookId);
    final sessions = await s.sessions(widget.date);
    final grouped = <String, List<ReadingSessionSummary>>{};
    var totalMs = 0;
    for (final r in sessions) {
      (grouped[r.id] ??= <ReadingSessionSummary>[]).add(r);
      totalMs += max(0, r.ms);
    }
    final books = <_DayBook>[];
    for (final entry in grouped.entries) {
      final list = entry.value
        ..sort((a, b) {
          final byStart = b.start.compareTo(a.start);
          if (byStart != 0) return byStart;
          final byEnd = b.end.compareTo(a.end);
          if (byEnd != 0) return byEnd;
          return b.ms.compareTo(a.ms);
        });
      final bookMs = list.fold<int>(0, (sum, r) => sum + max(0, r.ms));
      books.add((id: entry.key, ms: bookMs, sessions: list));
    }
    books.sort((a, b) {
      final byMs = b.ms.compareTo(a.ms);
      return byMs == 0 ? a.id.compareTo(b.id) : byMs;
    });
    var hours = List<int>.filled(24, 0);
    var fallback = false;
    try {
      final real = await s.hours(widget.date);
      for (var i = 0; i < 24 && i < real.length; i++) {
        hours[i] = max(0, real[i]);
      }
      final sum = hours.fold<int>(0, (sum, v) => sum + v);
      if (sum <= 0 && totalMs > 0) fallback = true;
    } catch (_) {
      if (totalMs > 0) fallback = true;
    }
    if (fallback) {
      // Group by session start hour only when real hourly bins are unavailable.
      // Never split a session uniformly across hours or invent a distribution.
      hours = List<int>.filled(24, 0);
      for (final r in sessions) {
        final hour = _dayHourOf(r.start, r.offset);
        if (hour != null) hours[hour] += max(0, r.ms);
      }
    }
    return (
      scope: s,
      totalMs: totalMs,
      sessionCount: sessions.length,
      books: List<_DayBook>.unmodifiable(books),
      hours: List<int>.unmodifiable(hours),
      hourFallback: fallback,
    );
  }

  void _reload() {
    if (mounted)
      setState(() {
        _pending = _read();
      });
  }

  Future<void> _openRaw(
    ReadingScope scope,
    ReadingSessionSummary session,
  ) async {
    final removed = await push<bool>(
      context,
      _ReadingSessionPage(scope: scope, session: session),
    );
    if (!mounted) return;
    if (removed == true) {
      _reload();
      return;
    }
    final latest = await _archiveRevision();
    if (mounted && (latest == null || latest != scope.revision)) _reload();
  }

  Future<void> _openBook(ReadingScope scope, String id) async {
    if (books[id] is! Map) return;
    await push<void>(context, Stats(id));
    if (!mounted) return;
    final latest = await _archiveRevision();
    if (mounted && (latest == null || latest != scope.revision)) _reload();
  }

  void _toggleBook(String id) {
    setState(() {
      if (!_expandedBooks.remove(id)) _expandedBooks.add(id);
    });
  }

  @override
  Widget build(BuildContext c) => CupertinoPageScaffold(
    key: const ValueKey('stats-day-page'),
    backgroundColor: _DayTokens.bg.resolveFrom(c),
    child: SafeArea(
      bottom: false,
      child: Column(
        children: [
          _DayNavigationBar(onBack: () => Navigator.maybePop(context)),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: FutureBuilder<_LoadedDay>(
                  future: _pending,
                  builder: (c, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done)
                      return const Center(child: CupertinoActivityIndicator());
                    if (snapshot.hasError || !snapshot.hasData)
                      return Center(
                        child: _archiveButton(
                          '无法读取，重试',
                          _reload,
                          key: const ValueKey('stats-day-retry'),
                        ),
                      );
                    return _content(c, snapshot.data!);
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _content(BuildContext c, _LoadedDay info) {
    final compact = MediaQuery.sizeOf(c).width <= 350;
    final horizontal = compact ? 18.0 : 24.0;
    final date = DateTime.parse(widget.date);
    final dateText =
        '${date.year.toString().padLeft(4, '0')}.'
        '${date.month.toString().padLeft(2, '0')}.'
        '${date.day.toString().padLeft(2, '0')}';
    final textColor = _DayTokens.text.resolveFrom(c);
    final muted = _DayTokens.muted.resolveFrom(c);
    final secondary = _DayTokens.secondary.resolveFrom(c);
    final bottom = MediaQuery.viewPaddingOf(c).bottom;
    final reduce = MediaQuery.disableAnimationsOf(c);
    return ListView(
      key: const ValueKey('stats-day-scroll'),
      padding: EdgeInsets.fromLTRB(horizontal, 30, horizontal, 40 + bottom),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: 12,
          runSpacing: 4,
          children: [
            Text(
              dateText,
              key: const ValueKey('stats-day-date'),
              style: TextStyle(
                color: textColor,
                fontSize: 24,
                height: 1.25,
                fontWeight: FontWeight.w600,
                letterSpacing: -.5,
                fontFeatures: LeafTypography.numbers,
              ),
            ),
            Text(
              _archiveWeekdayLabelOf(date),
              key: const ValueKey('stats-day-weekday'),
              style: TextStyle(
                color: muted,
                fontSize: 14,
                height: 1.4,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
        const SizedBox(height: 26),
        Text(
          '累计阅读时长',
          style: TextStyle(
            color: muted,
            fontSize: 14,
            height: 1.5,
            fontWeight: FontWeight.w400,
          ),
        ),
        const SizedBox(height: 8),
        _DayTotal(ms: info.totalMs, compact: compact),
        const SizedBox(height: 12),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 4,
          children: [
            Text(
              '${info.books.length} 本书',
              key: const ValueKey('stats-day-book-count'),
              style: TextStyle(
                color: secondary,
                fontSize: 14,
                height: 1.4,
                fontWeight: FontWeight.w400,
                fontFeatures: LeafTypography.numbers,
              ),
            ),
            Container(
              width: 3,
              height: 3,
              decoration: BoxDecoration(
                color: _DayTokens.dot.resolveFrom(c),
                shape: BoxShape.circle,
              ),
            ),
            Text(
              '${info.sessionCount} 次阅读',
              key: const ValueKey('stats-day-session-count'),
              style: TextStyle(
                color: secondary,
                fontSize: 14,
                height: 1.4,
                fontWeight: FontWeight.w400,
                fontFeatures: LeafTypography.numbers,
              ),
            ),
          ],
        ),
        const SizedBox(height: 28),
        _hourSection(c, info, compact: compact),
        const SizedBox(height: 26),
        const _ArchiveDivider(),
        const SizedBox(height: 24),
        _booksSection(c, info, compact: compact, reduce: reduce),
      ],
    );
  }

  Widget _hourSection(BuildContext c, _LoadedDay info, {required bool compact}) {
    final gap = compact ? 3.0 : 4.0;
    final muted = _DayTokens.muted.resolveFrom(c);
    final values = info.hours;
    final maximum = values.fold<int>(0, (highest, v) => v > highest ? v : highest);
    final colors = <Color>[
      _DayTokens.track.resolveFrom(c),
      _DayTokens.accentLight.resolveFrom(c),
      _DayTokens.accentMedium.resolveFrom(c),
      _archiveAccentOf(c),
    ];
    final cells = <Widget>[];
    final summary = <String>[];
    for (var hour = 0; hour < 24; hour++) {
      final ms = hour < values.length ? values[hour] : 0;
      var level = 0;
      if (ms > 0 && maximum > 0) {
        final ratio = ms / maximum;
        level = ratio >= .75 ? 3 : ratio >= .25 ? 2 : 1;
      }
      if (hour > 0) cells.add(SizedBox(width: gap));
      cells.add(
        Expanded(
          child: Container(
            key: ValueKey('stats-day-hour-$hour'),
            height: 28,
            decoration: BoxDecoration(
              color: colors[level],
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ),
      );
      if (ms > 0) {
        final label = hour.toString().padLeft(2, '0');
        summary.add('$label:00，${_dayDurationText(ms)}');
      }
    }
    final accessible = summary.isEmpty
        ? '暂无阅读时段'
        : '${info.hourFallback ? '按开始小时归类' : '按小时阅读时长'}：'
              '${summary.join('；')}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Text(
              '阅读时段',
              style: TextStyle(
                color: muted,
                fontSize: 14,
                height: 1.5,
                fontWeight: FontWeight.w400,
              ),
            ),
            Text(
              '00:00 — 24:00',
              style: TextStyle(
                color: muted,
                fontSize: 12,
                height: 1.4,
                fontWeight: FontWeight.w400,
                fontFeatures: LeafTypography.numbers,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Semantics(
          key: const ValueKey('stats-day-hour-grid'),
          container: true,
          label: accessible,
          child: ExcludeSemantics(child: Row(children: cells)),
        ),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 6,
          runSpacing: 2,
          children: [
            for (final label in const [
              '00:00',
              '06:00',
              '12:00',
              '18:00',
              '24:00',
            ])
              Text(
                label,
                style: TextStyle(
                  color: muted,
                  fontSize: 10,
                  height: 1.3,
                  fontWeight: FontWeight.w400,
                  fontFeatures: LeafTypography.numbers,
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _booksSection(
    BuildContext c,
    _LoadedDay info, {
    required bool compact,
    required bool reduce,
  }) {
    final secondary = _DayTokens.secondary.resolveFrom(c);
    final muted = _DayTokens.muted.resolveFrom(c);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '阅读书籍 · ${info.books.length}',
          key: const ValueKey('stats-day-books-heading'),
          style: TextStyle(
            color: muted,
            fontSize: 14,
            height: 1.5,
            fontWeight: FontWeight.w400,
          ),
        ),
        if (info.books.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Text(
              '当天还没有阅读记录',
              key: const ValueKey('stats-day-empty'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: secondary,
                fontSize: 14,
                height: 1.6,
                fontWeight: FontWeight.w400,
              ),
            ),
          )
        else
          for (var i = 0; i < info.books.length; i++) ...[
            if (i > 0) ...[
              const SizedBox(height: 30),
              const _ArchiveDivider(),
              const SizedBox(height: 24),
            ],
            _bookGroup(
              c,
              info,
              info.books[i],
              compact: compact,
              reduce: reduce,
            ),
          ],
      ],
    );
  }

  Widget _bookGroup(
    BuildContext c,
    _LoadedDay info,
    _DayBook book, {
    required bool compact,
    required bool reduce,
  }) {
    final expanded = _expandedBooks.contains(book.id);
    final maximum = book.sessions.fold<int>(
      0,
      (highest, s) => s.ms > highest ? max(0, s.ms) : highest,
    );
    final textColor = _DayTokens.text.resolveFrom(c);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 14),
        _bookRow(
          c,
          book,
          onOpen: _statsBookHasMeta(book.id)
              ? () => _openBook(info.scope, book.id)
              : null,
        ),
        const SizedBox(height: 22),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                '阅读记录',
                style: TextStyle(
                  color: textColor,
                  fontSize: 18,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            _detailToggle(c, book.id, expanded: expanded),
          ],
        ),
        const SizedBox(height: 2),
        _recordList(
          c,
          info.scope,
          book,
          maximum: maximum,
          expanded: expanded,
          compact: compact,
          reduce: reduce,
        ),
      ],
    );
  }

  Widget _bookRow(
    BuildContext c,
    _DayBook book, {
    required VoidCallback? onOpen,
  }) {
    final title = _statsBookDisplayTitle(book.id);
    final author = _statsBookAuthor(book.id);
    final textColor = _DayTokens.text.resolveFrom(c);
    final muted = _DayTokens.muted.resolveFrom(c);
    final accent = _archiveAccentOf(c);
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(width: 48, height: 70, child: _statsBookCover(c, book.id)),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                key: ValueKey('stats-day-book-title-${book.id}'),
                style: TextStyle(
                  color: textColor,
                  fontSize: 16,
                  height: 1.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (author.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  author,
                  key: ValueKey('stats-day-book-author-${book.id}'),
                  style: TextStyle(
                    color: muted,
                    fontSize: 13,
                    height: 1.4,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
              const SizedBox(height: 5),
              Text(
                _dayDurationText(book.ms),
                key: ValueKey('stats-day-book-duration-${book.id}'),
                style: TextStyle(
                  color: accent,
                  fontSize: 13,
                  height: 1.35,
                  fontWeight: FontWeight.w400,
                  fontFeatures: LeafTypography.numbers,
                ),
              ),
            ],
          ),
        ),
        if (onOpen != null) ...[
          const SizedBox(width: 8),
          Icon(
            CupertinoIcons.chevron_right,
            size: 16,
            color: _DayTokens.chevron.resolveFrom(c),
          ),
        ],
      ],
    );
    if (onOpen == null) {
      return KeyedSubtree(
        key: ValueKey('stats-day-book-${book.id}'),
        child: row,
      );
    }
    return Semantics(
      button: true,
      label: '查看$title的阅读档案',
      onTap: onOpen,
      child: ExcludeSemantics(
        child: CupertinoButton(
          key: ValueKey('stats-day-book-${book.id}'),
          padding: EdgeInsets.zero,
          minimumSize: const Size(0, 48),
          alignment: Alignment.centerLeft,
          pressedOpacity: LeafMotion.pressOpacity,
          onPressed: onOpen,
          child: row,
        ),
      ),
    );
  }

  Widget _detailToggle(
    BuildContext c,
    String id, {
    required bool expanded,
  }) {
    final color = _DayTokens.secondary.resolveFrom(c);
    final reduce = MediaQuery.disableAnimationsOf(c);
    void toggle() => _toggleBook(id);
    return Semantics(
      button: true,
      label: expanded ? '收起阅读记录明细' : '展开阅读记录明细',
      onTap: toggle,
      child: ExcludeSemantics(
        child: CupertinoButton(
          key: ValueKey('stats-day-toggle-$id'),
          padding: const EdgeInsets.only(left: 12),
          minimumSize: const Size(56, 48),
          alignment: Alignment.centerRight,
          pressedOpacity: LeafMotion.pressOpacity,
          onPressed: toggle,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                expanded ? '收起' : '明细',
                style: TextStyle(
                  color: color,
                  fontSize: 12.5,
                  height: 1.3,
                  fontWeight: FontWeight.w400,
                ),
              ),
              const SizedBox(width: 4),
              AnimatedRotation(
                turns: expanded ? .5 : 0,
                duration: reduce
                    ? Duration.zero
                    : const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                child: SizedBox(
                  width: 13,
                  height: 13,
                  child: CustomPaint(painter: _DayChevronPainter(color)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _recordList(
    BuildContext c,
    ReadingScope scope,
    _DayBook book, {
    required int maximum,
    required bool expanded,
    required bool compact,
    required bool reduce,
  }) {
    return LayoutBuilder(
      builder: (c, constraints) {
        final gap = compact ? 8.0 : 12.0;
        final baseTime = compact ? 46.0 : 52.0;
        final baseDuration = compact ? 82.0 : 88.0;
        final font = compact ? 13.0 : 14.0;
        final scaledFont = MediaQuery.textScalerOf(c).scale(font);
        var timeWidth = max(baseTime, scaledFont * 2.9);
        var durationWidth = max(baseDuration, scaledFont * 6.0);
        const minBar = 36.0;
        final room = max(0.0, constraints.maxWidth - gap * 2 - minBar);
        if (timeWidth + durationWidth > room && room > 0) {
          final factor = room / (timeWidth + durationWidth);
          timeWidth = max(baseTime, timeWidth * factor);
          durationWidth = max(baseDuration, durationWidth * factor);
          if (timeWidth + durationWidth > room) {
            timeWidth = baseTime;
            durationWidth = baseDuration;
          }
        }
        return Column(
          key: ValueKey('stats-day-records-${book.id}'),
          children: [
            for (final r in book.sessions)
              _DayRecordItem(
                session: r,
                maximum: maximum,
                expanded: expanded,
                onTap: () => _openRaw(scope, r),
                timeWidth: timeWidth,
                durationWidth: durationWidth,
                gap: gap,
                fontSize: font,
                reduceMotion: reduce,
              ),
          ],
        );
      },
    );
  }
}

class _DayNavigationBar extends StatelessWidget {
  const _DayNavigationBar({required this.onBack});
  final VoidCallback onBack;

  @override
  Widget build(BuildContext c) {
    final accent = _archiveAccentOf(c);
    final text = _DayTokens.text.resolveFrom(c);
    return SizedBox(
      height: 56,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Center(
                child: Semantics(
                  header: true,
                  child: Text(
                    '当日阅读',
                    key: const ValueKey('stats-day-title'),
                    style: TextStyle(
                      color: text,
                      fontSize: 18,
                      height: 1.4,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: CupertinoButton(
                    key: const ValueKey('stats-day-back'),
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(48, 48),
                    pressedOpacity: LeafMotion.pressOpacity,
                    onPressed: onBack,
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Center(
                        child: LeafIcon.fromData(
                          CupertinoIcons.back,
                          size: 25,
                          color: accent,
                          semanticLabel: '返回',
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DayTotal extends StatelessWidget {
  const _DayTotal({required this.ms, required this.compact});
  final int ms;
  final bool compact;

  @override
  Widget build(BuildContext c) {
    final groups = _dayHeroUnits(ms);
    final numberStyle = TextStyle(
      color: _DayTokens.text.resolveFrom(c),
      fontSize: compact ? 54 : 64,
      height: 1.12,
      fontWeight: FontWeight.w500,
      letterSpacing: -2,
      fontFeatures: LeafTypography.numbers,
    );
    final unitStyle = TextStyle(
      color: _DayTokens.muted.resolveFrom(c),
      fontSize: compact ? 17 : 18,
      height: 1,
      fontWeight: FontWeight.w400,
      letterSpacing: 0,
      fontFeatures: LeafTypography.numbers,
    );
    final spans = <InlineSpan>[];
    for (var i = 0; i < groups.length; i++) {
      final (number, unit) = groups[i];
      if (i > 0) spans.add(TextSpan(text: ' ', style: numberStyle));
      spans.add(TextSpan(text: number, style: numberStyle));
      spans.add(TextSpan(text: '\u00A0$unit', style: unitStyle));
    }
    return Semantics(
      key: const ValueKey('stats-day-total'),
      container: true,
      liveRegion: true,
      label: '累计阅读时长，${_dayHeroLabel(ms)}',
      child: ExcludeSemantics(
        child: Text.rich(
          TextSpan(children: spans),
          key: const ValueKey('stats-day-total-text'),
          softWrap: true,
        ),
      ),
    );
  }
}

class _DayChevronPainter extends CustomPainter {
  const _DayChevronPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final scale = min(size.width / 16, size.height / 16);
    final dx = (size.width - 16 * scale) / 2;
    final dy = (size.height - 16 * scale) / 2;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 * scale
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path()
      ..moveTo(dx + 3 * scale, dy + 6 * scale)
      ..lineTo(dx + 8 * scale, dy + 11 * scale)
      ..lineTo(dx + 13 * scale, dy + 6 * scale);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_DayChevronPainter old) => old.color != color;
}

class _DayRecordItem extends StatelessWidget {
  const _DayRecordItem({
    required this.session,
    required this.maximum,
    required this.expanded,
    required this.onTap,
    required this.timeWidth,
    required this.durationWidth,
    required this.gap,
    required this.fontSize,
    required this.reduceMotion,
  });
  final ReadingSessionSummary session;
  final int maximum;
  final bool expanded;
  final VoidCallback onTap;
  final double timeWidth, durationWidth, gap, fontSize;
  final bool reduceMotion;

  @override
  Widget build(BuildContext c) {
    final s = session;
    final keyName = s.rows.first['k'];
    final ms = max(0, s.ms);
    final ratio = maximum > 0 ? (ms / maximum).clamp(0.0, 1.0).toDouble() : 0.0;
    final longest = ms > 0 && ms == maximum;
    final textColor = _DayTokens.text.resolveFrom(c);
    final muted = _DayTokens.muted.resolveFrom(c);
    final barColor = longest
        ? _archiveAccentOf(c)
        : _DayTokens.accentSoft.resolveFrom(c);
    final numberStyle = TextStyle(
      color: textColor,
      fontSize: fontSize,
      height: 1.4,
      fontWeight: FontWeight.w400,
      fontFeatures: LeafTypography.numbers,
    );
    final extraStyle = TextStyle(
      color: muted,
      fontSize: 12,
      height: 1.5,
      fontWeight: FontWeight.w400,
      fontFeatures: LeafTypography.numbers,
    );
    final clock = _historyClock(s.start, s.offset);
    final row = Row(
      children: [
        SizedBox(
          width: timeWidth,
          child: Text(
            clock,
            key: ValueKey('stats-day-time-$keyName'),
            style: numberStyle,
          ),
        ),
        SizedBox(width: gap),
        Expanded(
          child: SizedBox(
            height: 8,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: ColoredBox(
                color: _DayTokens.track.resolveFrom(c),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    key: ValueKey('stats-day-bar-$keyName'),
                    widthFactor: ratio,
                    heightFactor: 1,
                    child: DecoratedBox(
                      key: ValueKey('stats-day-bar-fill-$keyName'),
                      decoration: BoxDecoration(
                        color: barColor,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        SizedBox(width: gap),
        SizedBox(
          width: durationWidth,
          child: Text(
            _dayDurationText(ms),
            key: ValueKey('stats-day-duration-$keyName'),
            textAlign: TextAlign.right,
            style: numberStyle,
          ),
        ),
      ],
    );
    final extra = Padding(
      padding: const EdgeInsets.only(top: 7, bottom: 10),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 12,
        runSpacing: 4,
        children: [
          Text(
            _historySpan(s.start, s.end, s.offset),
            key: ValueKey('stats-day-span-$keyName'),
            style: extraStyle,
          ),
          Text(
            _readingDetail(ms),
            key: ValueKey('stats-day-exact-$keyName'),
            style: extraStyle,
          ),
        ],
      ),
    );
    final details = reduceMotion
        ? (expanded ? extra : const SizedBox.shrink())
        : AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: expanded ? extra : const SizedBox.shrink(),
          );
    return Column(
      key: ValueKey('stats-day-item-$keyName'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          label: '$clock，${_dayDurationText(ms)}，查看这次阅读',
          onTap: onTap,
          child: ExcludeSemantics(
            child: CupertinoButton(
              key: ValueKey('stats-session-$keyName'),
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, 40),
              alignment: Alignment.centerLeft,
              pressedOpacity: LeafMotion.pressOpacity,
              onPressed: onTap,
              child: row,
            ),
          ),
        ),
        details,
      ],
    );
  }
}

