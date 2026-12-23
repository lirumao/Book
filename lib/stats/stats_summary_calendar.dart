part of '../main.dart';

class _EditorialSummary extends StatefulWidget {
  final int? elapsed;
  final bool overview;
  const _EditorialSummary({
    super.key,
    required this.elapsed,
    this.overview = false,
  });
  @override
  State<_EditorialSummary> createState() => _EditorialSummaryState();
}

class _EditorialSummaryState extends State<_EditorialSummary>
    with SingleTickerProviderStateMixin {
  late final AnimationController _offset = AnimationController.unbounded(
    vsync: this,
  );
  bool _quiet = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _quiet = MediaQuery.disableAnimationsOf(context);
    if (_quiet) {
      _offset.stop();
      _offset.value = 0;
    }
  }

  @override
  void didUpdateWidget(_EditorialSummary old) {
    super.didUpdateWidget(old);
    if (!_quiet && widget.elapsed != old.elapsed) {
      // Kick the velocity, not the rendered position. Mid-flight changes
      // retain position continuity and are damped without overshooting text.
      _offset.animateWith(
        SpringSimulation(
          const SpringDescription(mass: 1, stiffness: 205, damping: 29),
          _offset.value,
          0,
          _offset.isAnimating ? _offset.velocity : 70,
        ),
      );
    }
  }

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final empty = widget.overview ? '暂无计时时长' : '暂无阅读时长记录';
    final display = widget.elapsed == null
        ? empty
        : _readingDetail(widget.elapsed!);
    if (widget.overview && widget.elapsed == null) {
      return Padding(
        key: const ValueKey('stats-period-summary'),
        padding: const EdgeInsets.only(top: 10, bottom: 12),
        child: Semantics(
          key: const ValueKey('stats-period-total'),
          label: display,
          liveRegion: true,
          child: ExcludeSemantics(
            child: Text(
              display,
              style: TextStyle(
                color: LeafColors.muted.resolveFrom(c),
                fontSize: 16,
                height: 1.4,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
        ),
      );
    }
    return Padding(
      key: const ValueKey('stats-period-summary'),
      padding: const EdgeInsets.only(top: 4),
      child: Semantics(
        key: const ValueKey('stats-period-total'),
        label: display,
        liveRegion: true,
        child: ExcludeSemantics(
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: _offset,
              builder: (_, child) => Transform.translate(
                offset: Offset(0, _offset.value),
                child: child,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight:
                      MediaQuery.textScalerOf(
                        c,
                      ).scale(widget.overview ? 60 : 52) *
                      1.14,
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: widget.elapsed == null
                      ? Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            display,
                            style: _statsCaption(c, size: 18),
                          ),
                        )
                      : widget.overview
                      ? _OverviewNumber(widget.elapsed!)
                      : _StatsQuantity(
                          _durationParts(widget.elapsed!),
                          size: 52,
                          unitSize: 16,
                          space: 12,
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OverviewNumber extends StatelessWidget {
  const _OverviewNumber(this.ms);
  final int ms;
  @override
  Widget build(BuildContext c) {
    final groups = _durationParts(ms);
    final foreground = LeafColors.foreground.resolveFrom(c);
    final muted = LeafColors.muted.resolveFrom(c);
    final unitStyle = TextStyle(
      fontSize: 15,
      height: 1.08,
      fontWeight: FontWeight.w400,
      color: muted,
      fontFeatures: LeafTypography.numbers,
    );
    final numberStyle = TextStyle(
      fontSize: 60,
      height: 1.08,
      letterSpacing: -2.0,
      fontWeight: FontWeight.w600,
      color: foreground,
      fontFeatures: LeafTypography.numbers,
    );
    final spans = <InlineSpan>[];
    for (var i = 0; i < groups.length; i++) {
      final (n, u) = groups[i];
      if (i > 0) spans.add(TextSpan(text: ' ', style: numberStyle));
      spans.add(TextSpan(text: '$n', style: numberStyle));
      spans.add(TextSpan(text: ' $u', style: unitStyle));
    }
    return Text.rich(
      TextSpan(children: spans),
      key: const ValueKey('stats-overview-total'),
      softWrap: true,
    );
  }
}

class _EditorialRank extends StatelessWidget {
  final String id;
  final int millis, peak, rank;
  final VoidCallback onOpen;
  const _EditorialRank({
    super.key,
    required this.id,
    required this.millis,
    required this.peak,
    required this.rank,
    required this.onOpen,
  });
  @override
  Widget build(BuildContext c) {
    final title = books[id]?['title'] as String? ?? '已移除的书籍';
    final ratio = peak <= 0 ? 0.0 : (millis / peak).clamp(0.0, 1.0);
    final value = _statsDuration(millis);
    final textScale = MediaQuery.textScalerOf(c);
    Widget bookTitle() => Text(
      title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w500,
        height: 1.35,
        color: CupertinoColors.label.resolveFrom(c),
      ),
    );
    Widget time() => Text(value, style: _statsCaption(c, size: 14));
    return Semantics(
      button: true,
      label:
          '第 $rank 名，$title，${_readingDetail(millis)}，时长为榜首的 ${(ratio * 100).round()}%，查看阅读记录',
      onTap: onOpen,
      child: CupertinoButton(
        padding: const EdgeInsets.symmetric(vertical: 8),
        alignment: Alignment.centerLeft,
        onPressed: onOpen,
        child: ExcludeSemantics(
          child: Row(
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 24),
                child: Text(
                  '$rank',
                  maxLines: 1,
                  style: _statsCaption(c, size: 13),
                ),
              ),
              const SizedBox(width: 4),
              SizedBox(
                width: 40,
                height: 60,
                child: books.containsKey(id)
                    ? cover(id, hero: false)
                    : const SizedBox.shrink(),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: LayoutBuilder(
                  builder: (_, box) {
                    final tp = TextPainter(
                      text: TextSpan(
                        text: value,
                        style: _statsCaption(c, size: 14),
                      ),
                      textDirection: Directionality.of(c),
                      textScaler: textScale,
                    )..layout();
                    final stackValues =
                        tp.width + 16 + textScale.scale(52) > box.maxWidth;
                    tp.dispose();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (stackValues) ...[
                          bookTitle(),
                          const SizedBox(height: 4),
                          time(),
                        ] else
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Expanded(child: bookTitle()),
                              const SizedBox(width: 12),
                              time(),
                            ],
                          ),
                        const SizedBox(height: 8),
                        LayoutBuilder(
                          builder: (_, b) => Align(
                            alignment: Alignment.centerLeft,
                            child: SizedBox(
                              width: b.maxWidth * ratio,
                              height: 2,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: _statsCobalt(c).withValues(alpha: .62),
                                  borderRadius: BorderRadius.circular(1),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

int _statsHeatLevel(int ms) => ms <= 0
    ? 0
    : ms < 60000
    ? 1
    : ms < 900000
    ? 2
    : ms < 3600000
    ? 3
    : 4;
const _statsHeatLight = LeafPrimitiveColors.statsHeatLight;
const _statsHeatDark = LeafPrimitiveColors.statsHeatDark;

class _EditorialCalendar extends StatefulWidget {
  const _EditorialCalendar({
    super.key,
    required this.period,
    required this.start,
    required this.reference,
    required this.earliest,
    required this.dayMillis,
    required this.onDay,
    required this.onHistory,
    this.calendarIdentity,
  });
  final int period;
  final DateTime start, reference, earliest;
  final int Function(DateTime) dayMillis;
  final Object? calendarIdentity;
  final ValueChanged<String> onDay;
  final VoidCallback onHistory;
  @override
  State<_EditorialCalendar> createState() => _EditorialCalendarState();
}

class _EditorialCalendarState extends State<_EditorialCalendar> {
  DateTime? cursor, selected;
  bool browsingMonth = false;
  Object? _cacheScope;
  (int, String, String, int)? _cacheKey;
  List<(int, int)> _months = const [];
  List<(int, int)> _yearData(int year, DateTime low, DateTime high) {
    final source = widget.calendarIdentity ?? widget.dayMillis;
    final key = (year, dateKey(low), dateKey(high), _readingDataRevision);
    if (_cacheKey == key && identical(source, _cacheScope)) return _months;
    _cacheKey = key;
    _cacheScope = source;
    return _months = [
      for (int m = 1; m <= 12; m++)
        (() {
          int active = 0, ms = 0;
          final end = DateTime(year, m + 1, 0).day;
          for (int j = 1; j <= end; j++) {
            final date = DateTime(year, m, j);
            if (date.isBefore(low) || date.isAfter(high)) continue;
            final amount = widget.dayMillis(date);
            if (amount > 0) {
              active++;
              ms += amount;
            }
          }
          return (active, ms);
        })(),
    ];
  }

  DateTime get today => _statsDateOnly(DateTime.now());
  DateTime get first {
    // Include earlier empty days of the oldest visible ISO week/month.
    final e = widget.earliest;
    final start = DateTime(e.year, e.month);
    return _statsBoundDate(
      _civilAdd(start, 1 - start.weekday),
      DateTime(1),
      today,
    );
  }

  DateTime get focus =>
      _statsBoundDate(cursor ?? _statsDateOnly(widget.reference), first, today);
  bool get yearly => !browsingMonth && widget.period >= 3;
  bool get weekly => !browsingMonth && widget.period <= 1;
  @override
  void didUpdateWidget(_EditorialCalendar old) {
    super.didUpdateWidget(old);
    if (old.period != widget.period ||
        dateKey(old.reference) != dateKey(widget.reference)) {
      cursor = null;
      selected = null;
      browsingMonth = false;
    }
  }

  DateTime shift(int sign) {
    final f = focus;
    if (yearly) return _statsMonthDay(f.year + sign, f.month, f.day);
    return _statsMonthDay(f.year, f.month + sign, f.day);
  }

  bool canShift(int sign) {
    final f = focus, d = shift(sign);
    if (yearly) return d.year >= first.year && d.year <= today.year;
    return !(DateTime(d.year, d.month + 1, 0).isBefore(first) ||
        DateTime(d.year, d.month).isAfter(today) ||
        (f.year == d.year && f.month == d.month));
  }

  void move(int sign) {
    if (!canShift(sign)) return;
    final next = _statsBoundDate(shift(sign), first, today);
    setState(() {
      cursor = next;
      if (!yearly) browsingMonth = true;
    });
  }

  Future<void> pick() async {
    final result = await _pickStatsDate(
      context,
      initial: focus,
      first: first,
      last: today,
      precision: yearly ? 2 : 1,
    );
    if (result != null && mounted) {
      setState(() {
        cursor = result;
        if (!yearly) browsingMonth = true;
      });
    }
  }

  Widget stepBtn(
    String k,
    String hint,
    IconData glyph,
    bool enabled,
    VoidCallback onPressed,
  ) => Semantics(
    label: hint,
    button: true,
    enabled: enabled,
    excludeSemantics: true,
    onTap: enabled ? onPressed : null,
    child: CupertinoButton(
      key: ValueKey(k),
      padding: EdgeInsets.zero,
      onPressed: enabled ? onPressed : null,
      child: Icon(
        glyph,
        size: 17,
        color: enabled
            ? _statsCobalt(context)
            : CupertinoColors.inactiveGray.resolveFrom(context),
      ),
    ),
  );
  @override
  Widget build(BuildContext c) {
    final dark = CupertinoTheme.brightnessOf(c) == Brightness.dark;
    final colors = dark ? _statsHeatDark : _statsHeatLight,
        cobalt = _statsCobalt(c);
    final text = CupertinoColors.label.resolveFrom(c),
        muted = LeafColors.muted.resolveFrom(c);
    final f = focus,
        lo = first,
        hi = today,
        sel = selected == null ? '' : dateKey(selected!);
    final current = dateKey(hi);
    Widget dayCell(DateTime? d) {
      if (d == null) return const SizedBox.shrink();
      final k = dateKey(d),
          future = d.isAfter(hi),
          enabled = !future && !d.isBefore(lo);
      final ms = enabled ? widget.dayMillis(d) : 0,
          lv = _statsHeatLevel(ms),
          chosen = k == sel,
          isToday = k == current;
      final ink = lv == 0
          ? text
          : (colors[lv].computeLuminance() > .179
                ? const Color(0xff090a0c)
                : CupertinoColors.white);
      void open() {
        if (!enabled) return;
        setState(() => selected = d);
        widget.onDay(k);
      }

      return Semantics(
        key: ValueKey('stats-calendar-day-$k'),
        container: true,
        button: enabled,
        enabled: enabled,
        selected: chosen,
        label:
            '$k${isToday ? '，今天' : ''}，${future
                ? '未来日期'
                : !enabled
                ? '记录范围之前'
                : ms == 0
                ? '没有阅读记录'
                : _readingDetail(ms)}',
        onTap: enabled ? open : null,
        child: ExcludeSemantics(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: enabled ? open : null,
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors[lv],
                borderRadius: BorderRadius.circular(6),
                border: chosen ? Border.all(color: cobalt, width: 1.6) : null,
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Align(
                    alignment: Alignment.center,
                    child: Text(
                      '${d.day}',
                      softWrap: false,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.15,
                        color: enabled ? ink : muted.withValues(alpha: .50),
                        fontWeight: isToday ? FontWeight.w600 : FontWeight.w400,
                        fontFeatures: LeafTypography.numbers,
                        decoration: isToday ? TextDecoration.underline : null,
                        decorationThickness: 1.6,
                        decorationColor: ink,
                      ),
                    ),
                  ),
                  if (lv > 0)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 2,
                      child: Center(
                        child: Container(
                          width: 2.5,
                          height: 2.5,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: ink,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Widget grid(DateTime begin, bool week) {
      final firstSlot = week
          ? _civilAdd(begin, 1 - begin.weekday)
          : DateTime(begin.year, begin.month);
      final off = week ? 0 : firstSlot.weekday - 1,
          count = week ? 7 : DateTime(begin.year, begin.month + 1, 0).day;
      final rowH = max(44.0, MediaQuery.textScalerOf(c).scale(14) * 1.35 + 16);
      return LayoutBuilder(
        builder: (c, box) {
          final minW =
              max(34.0, MediaQuery.textScalerOf(c).scale(14) * 1.5 + 8) * 7;
          Widget body(double width) => SizedBox(
            width: width,
            child: Column(
              children: [
                Row(
                  children: [
                    for (final s in '一二三四五六日'.split(''))
                      Expanded(
                        child: Center(
                          child: Text.rich(
                            TextSpan(text: s, semanticsLabel: '星期$s'),
                            style: _statsCaption(c, size: 12),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                for (int r = 0; r < (off + count + 6) ~/ 7; r++)
                  SizedBox(
                    height: rowH,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (int col = 0; col < 7; col++)
                          Expanded(
                            child: dayCell(
                              r * 7 + col < off || r * 7 + col >= off + count
                                  ? null
                                  : _civilAdd(firstSlot, r * 7 + col - off),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          );
          return box.maxWidth >= minW
              ? body(box.maxWidth)
              : SingleChildScrollView(
                  primary: false,
                  scrollDirection: Axis.horizontal,
                  child: body(minW),
                );
        },
      );
    }

    Widget overview() => LayoutBuilder(
      builder: (c, box) {
        final columns = MediaQuery.textScalerOf(c).scale(14) > 23 ? 2 : 3;
        final gap = 12.0,
            width = (box.maxWidth - gap * (columns - 1)) / columns - .01;
        final months = _yearData(f.year, lo, hi);
        return Wrap(
          spacing: gap,
          runSpacing: 4,
          children: [
            for (int i = 1; i <= 12; i++)
              Builder(
                builder: (_) {
                  final d = DateTime(f.year, i),
                      end = DateTime(f.year, i + 1, 0);
                  final ok = !d.isAfter(hi) && !end.isBefore(lo);
                  final (active, ms) = months[i - 1];
                  void show() {
                    setState(() {
                      cursor = _statsBoundDate(d, lo, hi);
                      browsingMonth = true;
                    });
                  }

                  return SizedBox(
                    width: width,
                    child: Semantics(
                      button: true,
                      enabled: ok,
                      label:
                          '${f.year} 年 $i 月，阅读 $active 天，${_readingDetail(ms)}',
                      onTap: ok ? show : null,
                      child: ExcludeSemantics(
                        child: CupertinoButton(
                          key: ValueKey('stats-calendar-month-${f.year}-$i'),
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          onPressed: ok ? show : null,
                          alignment: Alignment.centerLeft,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '$i 月',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                  color: ok
                                      ? text
                                      : muted.withValues(alpha: .5),
                                  fontFeatures: LeafTypography.numbers,
                                ),
                              ),
                              if (ok)
                                Text('$active 天', style: _statsCaption(c))
                              else
                                Text('—', style: _statsCaption(c)),
                              const SizedBox(height: 4),
                              SizedBox(
                                width: width,
                                height: 2,
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: FractionallySizedBox(
                                    widthFactor: active / end.day,
                                    child: ColoredBox(
                                      color: cobalt,
                                      child: const SizedBox.expand(),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        );
      },
    );
    final caption = yearly ? _statsDateCaption(f, 2) : _statsDateCaption(f, 1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 16,
          children: [
            Semantics(
              header: true,
              child: Text('阅读日历', style: _statsSectionStyle(c)),
            ),
            CupertinoButton(
              key: const ValueKey('stats-calendar-history'),
              padding: EdgeInsets.zero,
              onPressed: widget.onHistory,
              child: Text(
                '历史记录 ›',
                style: TextStyle(
                  color: cobalt,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
        Row(
          children: [
            stepBtn(
              'stats-calendar-prev',
              yearly ? '上一年' : '上月',
              CupertinoIcons.chevron_left,
              canShift(-1),
              () => move(-1),
            ),
            Expanded(
              child: CupertinoButton(
                key: const ValueKey('stats-calendar-picker'),
                padding: EdgeInsets.zero,
                onPressed: pick,
                child: Text(
                  caption,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    color: text,
                    fontFeatures: LeafTypography.numbers,
                  ),
                ),
              ),
            ),
            stepBtn(
              'stats-calendar-next',
              yearly ? '下一年' : '下月',
              CupertinoIcons.chevron_right,
              canShift(1),
              () => move(1),
            ),
          ],
        ),
        Wrap(
          spacing: 12,
          alignment: WrapAlignment.end,
          children: [
            if (browsingMonth && widget.period >= 3)
              CupertinoButton(
                padding: EdgeInsets.zero,
                key: const ValueKey('stats-calendar-year-view'),
                onPressed: () => setState(() => browsingMonth = false),
                child: Text('全年', style: _statsCaption(c)),
              ),
            CupertinoButton(
              padding: EdgeInsets.zero,
              key: const ValueKey('stats-calendar-today'),
              onPressed: () {
                setState(() {
                  cursor = hi;
                  selected = hi;
                  browsingMonth = true;
                });
              },
              child: Text('今天', style: TextStyle(color: cobalt, fontSize: 14)),
            ),
          ],
        ),
        if (yearly)
          overview()
        else ...[
          grid(f, weekly),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            children: [
              for (final (i, s) in const [
                (1, '不足 1 分'),
                (2, '1–14 分'),
                (3, '15–59 分'),
                (4, '60 分及以上'),
              ])
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ExcludeSemantics(
                      child: Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          color: colors[i],
                          borderRadius: BorderRadius.circular(2),
                          border: Border.all(
                            color: muted.withValues(alpha: .35),
                            width: .5,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(s, style: _statsCaption(c, size: 12)),
                  ],
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// A quiet year-at-a-glance grid: one rounded cell per day, arranged in
/// Monday-first weeks. Days without reading stay close to the page surface;
/// recorded days step through the same cobalt family as the bar chart.
class _YearHeatmap extends StatelessWidget {
  const _YearHeatmap({super.key, required this.year, required this.days});
  final int year;
  final Map<String, int> days;

  @override
  Widget build(BuildContext context) {
    final dark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
    final empty = dark ? const Color(0xff23252d) : const Color(0xffeef0f4);
    final levels = dark
        ? const [
            Color(0xff223252),
            Color(0xff304c80),
            Color(0xff4e72ba),
            Color(0xff83a2ff),
          ]
        : const [
            Color(0xffd7e2ff),
            Color(0xffa8c0f4),
            Color(0xff5f84d9),
            Color(0xff2451c6),
          ];
    final muted = LeafColors.muted.resolveFrom(context);
    final scaler = MediaQuery.textScalerOf(context);
    final fontFamily = DefaultTextStyle.of(context).style.fontFamily;
    final activeDays = days.values.where((v) => v > 0).length;
    final jan1 = DateTime.utc(year, 1, 1);
    final daysInYear = DateTime.utc(
      year + 1,
      1,
      1,
    ).difference(jan1).inDays;
    final firstOffset = jan1.weekday - 1;
    final weeks = ((firstOffset + daysInYear - 1) ~/ 7) + 1;
    final now = DateTime.now();
    final today = DateTime.utc(now.year, now.month, now.day);
    final weekdayFont = scaler.scale(9);
    final weekdayWidth = weekdayFont + 5;
    const gap = 1.6;
    final legendStyle = TextStyle(
      color: muted.withValues(alpha: .9),
      fontSize: 10.5,
      height: 1.1,
    );

    return Semantics(
      container: true,
      label: '$year年每日阅读图，$activeDays 天有阅读',
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, box) {
            final available = max(1.0, box.maxWidth - weekdayWidth);
            final cell = min(
              6.0,
              max(1.0, (available - (weeks - 1) * gap) / weeks),
            );
            final step = cell + gap;
            final fitMonthFont = (4 * step - 1.5) / 2.25;
            final monthFont = scaler.scale(1) <= 1.25
                ? min(scaler.scale(9.0), max(7.0, fitMonthFont))
                : scaler.scale(9.0);
            final top = monthFont * 1.6;
            final height = top + 7 * cell + 6 * gap;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: height,
                  child: CustomPaint(
                    painter: _YearHeatmapPainter(
                      year: year,
                      days: days,
                      jan1: jan1,
                      firstOffset: firstOffset,
                      daysInYear: daysInYear,
                      today: today,
                      dark: dark,
                      empty: empty,
                      levels: levels,
                      muted: muted,
                      fontFamily: fontFamily,
                      cell: cell,
                      gap: gap,
                      left: weekdayWidth,
                      top: top,
                      monthFont: monthFont,
                      weekdayFont: weekdayFont,
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text('少', style: legendStyle),
                    const SizedBox(width: 6),
                    for (final color in levels) ...[
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(1.6),
                        ),
                        child: const SizedBox.square(dimension: 7.5),
                      ),
                      const SizedBox(width: 3),
                    ],
                    const SizedBox(width: 1),
                    Text('多', style: legendStyle),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _YearHeatmapPainter extends CustomPainter {
  const _YearHeatmapPainter({
    required this.year,
    required this.days,
    required this.jan1,
    required this.firstOffset,
    required this.daysInYear,
    required this.today,
    required this.dark,
    required this.empty,
    required this.levels,
    required this.muted,
    required this.fontFamily,
    required this.cell,
    required this.gap,
    required this.left,
    required this.top,
    required this.monthFont,
    required this.weekdayFont,
  });

  final int year, firstOffset, daysInYear;
  final Map<String, int> days;
  final DateTime jan1, today;
  final bool dark;
  final Color empty, muted;
  final List<Color> levels;
  final String? fontFamily;
  final double cell, gap, left, top, monthFont, weekdayFont;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular((cell * .26).clamp(.55, 1.25));
    final paint = Paint();
    final futureEmpty = empty.withValues(alpha: dark ? .42 : .58);
    final yearText = year.toString().padLeft(4, '0');
    for (var d = 0; d < daysInYear; d++) {
      final date = DateTime.utc(year, 1, 1 + d);
      final slot = firstOffset + d;
      final col = slot ~/ 7, row = slot % 7;
      final key =
          '$yearText-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
      final ms = days[key] ?? 0;
      paint.color = ms > 0
          ? levels[(_statsHeatLevel(ms) - 1).clamp(0, levels.length - 1)]
          : date.isAfter(today)
          ? futureEmpty
          : empty;
      final x = left + col * (cell + gap);
      final y = top + row * (cell + gap);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, y, cell, cell), radius),
        paint,
      );
    }

    final monthStyle = TextStyle(
      color: muted,
      fontFamily: fontFamily,
      fontSize: monthFont,
      height: 1,
      fontWeight: FontWeight.w400,
      fontFeatures: LeafTypography.numbers,
    );
    var lastRight = double.negativeInfinity;
    for (var m = 1; m <= 12; m++) {
      final first = DateTime.utc(year, m, 1);
      final slot = firstOffset + first.difference(jan1).inDays;
      final col = slot ~/ 7;
      var x = left + col * (cell + gap);
      final label = TextPainter(
        text: TextSpan(text: '$m月', style: monthStyle),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      if (x + label.width > size.width) {
        x = max(left, size.width - label.width);
      }
      if (x < lastRight + 1.2) {
        label.dispose();
        continue;
      }
      label.paint(canvas, Offset(x, 0));
      lastRight = x + label.width;
      label.dispose();
    }

    final weekdayStyle = TextStyle(
      color: muted.withValues(alpha: .85),
      fontFamily: fontFamily,
      fontSize: weekdayFont,
      height: 1,
      fontWeight: FontWeight.w400,
    );
    for (final row in const [0, 2, 4]) {
      final label = TextPainter(
        text: TextSpan(text: '一三五'[row ~/ 2], style: weekdayStyle),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final x = max(0.0, left - 4 - label.width);
      final y = top + row * (cell + gap) + (cell - label.height) / 2;
      label.paint(canvas, Offset(x, y));
      label.dispose();
    }
  }

  @override
  bool shouldRepaint(_YearHeatmapPainter old) =>
      old.year != year ||
      old.firstOffset != firstOffset ||
      old.daysInYear != daysInYear ||
      !identical(old.days, days) ||
      old.today != today ||
      old.dark != dark ||
      old.empty != empty ||
      old.muted != muted ||
      old.levels != levels ||
      old.fontFamily != fontFamily ||
      old.cell != cell ||
      old.gap != gap ||
      old.left != left ||
      old.top != top ||
      old.monthFont != monthFont ||
      old.weekdayFont != weekdayFont;
}
