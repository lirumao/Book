part of '../main.dart';

// ---------------------------------------------------------------------------

class _ArchiveBody extends StatefulWidget {
  const _ArchiveBody({
    super.key,
    required this.host,
    required this.view,
    required this.earliest,
    required this.today,
  });
  final _Stats host;
  final _StatsView view;
  final DateTime earliest, today;

  @override
  State<_ArchiveBody> createState() => _ArchiveBodyState();
}

class _ArchiveBodyState extends State<_ArchiveBody> {
  DateTime? _selectedDate;
  int? _selectedHour, _selectedMonth;

  @override
  void initState() {
    super.initState();
    _resetSelection();
  }

  @override
  void didUpdateWidget(_ArchiveBody old) {
    super.didUpdateWidget(old);
    final now = widget.view, before = old.view;
    if (now.period != before.period ||
        dateKey(now.anchor) != dateKey(before.anchor)) {
      _resetSelection();
    }
  }

  void _resetSelection() {
    final v = widget.view;
    _selectedDate = null;
    _selectedHour = null;
    _selectedMonth = null;
    switch (v.period) {
      case 0:
        final hours = v.part.hours;
        var hour = -1;
        for (var i = 23; i >= 0; i--) {
          if (i < hours.length && hours[i] > 0) {
            hour = i;
            break;
          }
        }
        if (hour < 0) {
          hour = dateKey(v.anchor) == dateKey(widget.today)
              ? DateTime.now().hour.clamp(0, 23)
              : 0;
        }
        _selectedHour = hour;
      case 1 || 2:
        final anchor = _statsDateOnly(v.anchor);
        _selectedDate = anchor.isAfter(widget.today) ? widget.today : anchor;
      case 3:
        _selectedMonth = v.anchor.month.clamp(1, 12);
      default:
        break;
    }
  }

  void _select(VoidCallback change) {
    if (!MediaQuery.disableAnimationsOf(context)) {
      leafHaptics.play(LeafHapticIntent.optionToggle);
    }
    setState(change);
  }

  Future<void> _openDayRecord(DateTime date) async {
    final host = widget.host;
    await _showStatsDay(
      context,
      projection: host._projection,
      id: host.widget.id,
      date: dateKey(date),
      changed: host._refresh,
    );
  }

  @override
  Widget build(BuildContext c) {
    final host = widget.host;
    final v = widget.view;
    final id = host.widget.id!;
    final meta = books[id];
    final reduce = MediaQuery.disableAnimationsOf(c);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ArchiveBookHeader(id: id, scope: v.scope),
        const SizedBox(height: 16),
        _ArchivePeriodControl(
          period: host.period,
          onChanged: (p) => host._go(p, host._last[p] ?? host.at),
        ),
        const SizedBox(height: 4),
        _ArchiveDuration(ms: v.part.ms),
        const SizedBox(height: 16),
        _rangeHeader(c, v),
        const SizedBox(height: 6),
        AnimatedSwitcher(
          duration: reduce ? Duration.zero : const Duration(milliseconds: 150),
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeIn,
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.topCenter,
            children: [...previous, if (current != null) current],
          ),
          child: KeyedSubtree(
            key: ValueKey(('archive-matrix', v.period, dateKey(v.anchor))),
            child: _matrixSection(c, v),
          ),
        ),
        const SizedBox(height: 16),
        const _ArchiveDivider(),
        const SizedBox(height: 16),
        _ArchiveProgressSection(meta: meta is Map ? meta : null),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _rangeHeader(BuildContext c, _StatsView v) {
    final scope = v.scope;
    final primary = _archivePrimaryText.resolveFrom(c);
    final secondary = _archiveSecondaryText.resolveFrom(c);
    final String title;
    final String status;
    switch (v.period) {
      case 0:
        final a = _statsDateOnly(v.anchor);
        title = '${a.year}年${a.month}月${a.day}日';
        status = _archiveWeekdayLabelOf(a);
      case 1:
        final start = _archiveWeekStart(v.anchor);
        title = _archiveWeekLabel(v.anchor, widget.today);
        final active = _archiveActiveDaysInRange(
          scope.days,
          start,
          _civilAdd(start, 6),
        );
        status = '$active天有阅读';
      case 2:
        title = '${v.anchor.year}年${v.anchor.month}月';
        final active = _archiveMonthSummary(
          scope.days,
          v.anchor.year,
          v.anchor.month,
        ).$1;
        status = '$active天有阅读';
      case 3:
        title = '${v.anchor.year}年';
        status = '${_archiveActiveDaysInYear(scope.dates, v.anchor.year)}天有阅读';
      default:
        final first = scope.earliestKey;
        title = first == null
            ? '尚无阅读记录'
            : '${_archiveDotDate(DateTime.parse(first))} 至今';
        final active = scope.days.values.where((ms) => ms > 0).length;
        status = '$active天有阅读';
    }
    final titleStyle = TextStyle(
      color: primary,
      fontSize: v.period == 4 ? 15 : 18,
      height: 1.3,
      fontWeight: v.period == 4 ? FontWeight.w500 : FontWeight.w600,
      fontFeatures: LeafTypography.numbers,
    );
    final text = Text(
      title,
      key: const ValueKey('stats-date-range'),
      style: titleStyle,
    );
    final clickable = v.period != 4;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: clickable
              ? CupertinoButton(
                  key: const ValueKey('stats-calendar-picker'),
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(44, 44),
                  alignment: Alignment.centerLeft,
                  pressedOpacity: LeafMotion.pressOpacity,
                  onPressed: () => widget.host._pick(
                    widget.earliest,
                    recordDays: v.scope.days,
                  ),
                  child: text,
                )
              : ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Align(alignment: Alignment.centerLeft, child: text),
                ),
        ),
        const SizedBox(width: 8),
        Text(
          status,
          key: ValueKey(
            v.period == 0
                ? 'stats-archive-weekday-heading'
                : 'stats-archive-active-days',
          ),
          style: TextStyle(
            color: secondary,
            fontSize: 13,
            height: 1.3,
            fontWeight: FontWeight.w400,
            fontFeatures: LeafTypography.numbers,
          ),
        ),
      ],
    );
  }

  Widget _matrixSection(BuildContext c, _StatsView v) {
    switch (v.period) {
      case 0:
        return _daySection(c, v);
      case 1:
        return _weekSection(c, v);
      case 2:
        return _monthSection(c, v);
      case 3:
        return _yearSection(c, v);
      default:
        return _allSection(c, v);
    }
  }

  List<_ArchiveVectorLabel> _weekdayLabels(BuildContext c) {
    final color = _archiveWeekdayLabel.resolveFrom(c);
    return [
      for (final (i, label) in '一二三四五六日'.split('').indexed)
        _ArchiveVectorLabel(
          label: label,
          position: Offset(23 + i * 45.6, 7.5),
          fontSize: 10.5,
          color: color,
        ),
    ];
  }

  Widget _daySection(BuildContext c, _StatsView v) {
    final hours = List<int>.generate(
      24,
      (i) => i < v.part.hours.length ? v.part.hours[i] : 0,
    );
    final selected = _selectedHour ?? 0;
    final accent = _archiveAccentOf(c);
    final secondary = _archiveSecondaryText.resolveFrom(c);
    final tiles = <_ArchiveTile>[];
    final targets = <_ArchiveHitTarget>[];
    for (var hour = 0; hour < 24; hour++) {
      final column = hour % 12, row = hour ~/ 12;
      final ms = hours[hour];
      final hasReading = ms > 0;
      final chosen = hour == selected;
      final x = 3 + column * 26.4, y = 2 + row * 34.0;
      final hh = hour.toString().padLeft(2, '0');
      final next = (hour + 1).toString().padLeft(2, '0');
      tiles.add(
        _ArchiveTile(
          rect: Rect.fromLTWH(x, y, 22, 29),
          hitRect: Rect.fromLTWH(x, y, 26.4, 34),
          label: hh,
          background: _archiveReadingCellColor(c, ms),
          foreground: chosen || hasReading ? accent : secondary,
          radius: 4.5,
          fontSize: 10.5,
          fontWeight: chosen
              ? FontWeight.w600
              : hasReading
              ? FontWeight.w500
              : FontWeight.w400,
        ),
      );
      targets.add(
        _ArchiveHitTarget(
          id: hh,
          label:
              '$hh:00 至 $next:00，${hasReading ? _archiveDurationCompact(ms) : '无阅读记录'}',
          enabled: true,
          selected: chosen,
          onTap: () => _select(() => _selectedHour = hour),
        ),
      );
    }
    final ms = hours[selected];
    final start = selected.toString().padLeft(2, '0');
    final end = (selected + 1).toString().padLeft(2, '0');
    final anchor = _statsDateOnly(v.anchor);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ArchiveTimeMatrix(
          tiles: List.unmodifiable(tiles),
          labels: const [],
          viewportHeight: 67,
          targets: List.unmodifiable(targets),
          keyPrefix: 'stats-archive-hour',
          paintKey: const ValueKey('stats-archive-matrix'),
        ),
        const SizedBox(height: 4),
        _ArchiveRecordRow(
          label: '$start:00 — $end:00',
          secondary: null,
          duration: _archiveDurationCompact(ms),
          semanticLabel: '$start:00 至 $end:00，${_archiveDurationCompact(ms)}',
          onTap: () => _openDayRecord(anchor),
        ),
      ],
    );
  }

  Widget _weekSection(BuildContext c, _StatsView v) {
    final days = v.scope.days;
    final monday = _archiveWeekStart(v.anchor);
    final today = widget.today;
    final selected =
        _selectedDate ??
        (_statsDateOnly(v.anchor).isAfter(today)
            ? today
            : _statsDateOnly(v.anchor));
    final accent = _archiveAccentOf(c);
    final dateText = _archiveDateText.resolveFrom(c);
    final futureCell = _archiveFutureCell.resolveFrom(c);
    final futureText = _archiveFutureText.resolveFrom(c);
    final tiles = <_ArchiveTile>[];
    final targets = <_ArchiveHitTarget>[];
    for (var i = 0; i < 7; i++) {
      final date = _civilAdd(monday, i);
      final key = dateKey(date);
      final ms = days[key] ?? 0;
      final future = date.isAfter(today);
      final hasReading = ms > 0;
      final chosen = !future && key == dateKey(selected);
      final centerX = 23 + i * 45.6;
      tiles.add(
        _ArchiveTile(
          rect: Rect.fromLTWH(centerX - 17, 24, 34, 34),
          hitRect: Rect.fromLTWH(centerX - 22.8, 16, 45.6, 48),
          label: '${date.day}',
          background: future ? futureCell : _archiveReadingCellColor(c, ms),
          foreground: future
              ? futureText
              : chosen || hasReading
              ? accent
              : dateText,
          radius: 5.5,
          fontSize: 13,
          fontWeight: future
              ? FontWeight.w400
              : chosen
              ? FontWeight.w600
              : hasReading
              ? FontWeight.w500
              : FontWeight.w400,
        ),
      );
      final state = future
          ? '未来日期不可选择'
          : hasReading
          ? '有阅读记录，${_archiveDurationCompact(ms)}'
          : '无阅读记录';
      targets.add(
        _ArchiveHitTarget(
          id: key,
          label: '$key，${_archiveWeekdayLabelOf(date)}，$state',
          enabled: !future,
          selected: chosen,
          onTap: () => _select(() => _selectedDate = date),
        ),
      );
    }
    final selectedMs = days[dateKey(selected)] ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ArchiveTimeMatrix(
          tiles: List.unmodifiable(tiles),
          labels: _weekdayLabels(c),
          viewportHeight: 64,
          targets: List.unmodifiable(targets),
          keyPrefix: 'stats-archive-day',
          paintKey: const ValueKey('stats-archive-matrix'),
        ),
        const SizedBox(height: 4),
        _ArchiveRecordRow(
          label: _archiveDayLabel(selected, today),
          secondary: _archiveWeekdayLabelOf(selected),
          duration: _archiveDurationCompact(selectedMs),
          semanticLabel:
              '${selected.year}年${selected.month}月${selected.day}日，${_archiveWeekdayLabelOf(selected)}，${_archiveDurationCompact(selectedMs)}',
          onTap: () => _openDayRecord(selected),
        ),
      ],
    );
  }

  Widget _monthSection(BuildContext c, _StatsView v) {
    final days = v.scope.days;
    final year = v.anchor.year, month = v.anchor.month;
    final today = widget.today;
    final selected =
        _selectedDate ??
        (_statsDateOnly(v.anchor).isAfter(today)
            ? today
            : _statsDateOnly(v.anchor));
    final accent = _archiveAccentOf(c);
    final dateText = _archiveDateText.resolveFrom(c);
    final futureCell = _archiveFutureCell.resolveFrom(c);
    final futureText = _archiveFutureText.resolveFrom(c);
    final firstDay = DateTime(year, month, 1);
    final leading = firstDay.weekday - 1;
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final rowCount = ((leading + daysInMonth) / 7).ceil();
    final viewportHeight = 19.0 + (rowCount - 1) * 38.0 + 34.0 + 2.0;
    final tiles = <_ArchiveTile>[];
    final targets = <_ArchiveHitTarget>[];
    for (var day = 1; day <= daysInMonth; day++) {
      final index = leading + day - 1;
      final column = index % 7, row = index ~/ 7;
      final date = DateTime(year, month, day);
      final key = dateKey(date);
      final ms = days[key] ?? 0;
      final future = date.isAfter(today);
      final hasReading = ms > 0;
      final chosen = !future && key == dateKey(selected);
      final centerX = 23 + column * 45.6;
      final y = 19 + row * 38.0;
      tiles.add(
        _ArchiveTile(
          rect: Rect.fromLTWH(centerX - 17, y, 34, 34),
          hitRect: Rect.fromLTWH(centerX - 22.8, y, 45.6, 38),
          label: '$day',
          background: future ? futureCell : _archiveReadingCellColor(c, ms),
          foreground: future
              ? futureText
              : chosen || hasReading
              ? accent
              : dateText,
          radius: 5.5,
          fontSize: 13,
          fontWeight: future
              ? FontWeight.w400
              : chosen
              ? FontWeight.w600
              : hasReading
              ? FontWeight.w500
              : FontWeight.w400,
        ),
      );
      final state = future
          ? '未来日期不可选择'
          : hasReading
          ? '有阅读记录，${_archiveDurationCompact(ms)}'
          : '无阅读记录';
      targets.add(
        _ArchiveHitTarget(
          id: key,
          label: '$key，${_archiveWeekdayLabelOf(date)}，$state',
          enabled: !future,
          selected: chosen,
          onTap: () => _select(() => _selectedDate = date),
        ),
      );
    }
    final selectedMs = days[dateKey(selected)] ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ArchiveTimeMatrix(
          tiles: List.unmodifiable(tiles),
          labels: _weekdayLabels(c),
          viewportHeight: viewportHeight,
          targets: List.unmodifiable(targets),
          keyPrefix: 'stats-archive-day',
          paintKey: const ValueKey('stats-archive-matrix'),
        ),
        const SizedBox(height: 4),
        _ArchiveRecordRow(
          label: _archiveDayLabel(selected, today),
          secondary: _archiveWeekdayLabelOf(selected),
          duration: _archiveDurationCompact(selectedMs),
          semanticLabel:
              '${selected.year}年${selected.month}月${selected.day}日，${_archiveWeekdayLabelOf(selected)}，${_archiveDurationCompact(selectedMs)}',
          onTap: () => _openDayRecord(selected),
        ),
      ],
    );
  }

  Widget _yearSection(BuildContext c, _StatsView v) {
    final days = v.scope.days;
    final year = v.anchor.year;
    final today = widget.today;
    final selected = _selectedMonth ?? v.anchor.month.clamp(1, 12);
    final accent = _archiveAccentOf(c);
    final inactive = _archiveMicroCell.resolveFrom(c);
    final activeDays = Set<String>.unmodifiable(
      days.keys.where((k) => (days[k] ?? 0) > 0),
    );
    final scaler = MediaQuery.textScalerOf(c);
    final labelSize = scaler.scale(13);
    final (selectedActive, selectedMs) = _archiveMonthSummary(
      days,
      year,
      selected,
    );
    return Column(
      key: const ValueKey('stats-archive-year-grid'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (c, box) {
            final columns = box.maxWidth < 260 || labelSize > 22 ? 2 : 4;
            const gap = 12.0;
            final width = (box.maxWidth - gap * (columns - 1)) / columns;
            final paintHeight = width * 51 / 65;
            final labelHeight = labelSize * 1.3;
            final totalHeight = paintHeight + 6 + labelHeight + 4;
            return GridView.builder(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 12,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: gap,
                mainAxisSpacing: 12,
                childAspectRatio: width / totalHeight,
              ),
              itemBuilder: (c, index) {
                final month = index + 1;
                final future =
                    year > today.year ||
                    (year == today.year && month > today.month);
                final (active, ms) = future
                    ? (0, 0)
                    : _archiveMonthSummary(days, year, month);
                final chosen = month == selected;
                final state = future
                    ? '未来月份'
                    : active > 0
                    ? '阅读 $active 天，${_archiveDurationCompact(ms)}'
                    : '无阅读记录';
                void choose() {
                  if (future) return;
                  _select(() => _selectedMonth = month);
                }

                return Semantics(
                  key: ValueKey('stats-archive-year-month-$year-$month'),
                  container: true,
                  button: !future,
                  enabled: !future,
                  selected: chosen,
                  label: '$year年$month月，$state',
                  onTap: future ? null : choose,
                  child: ExcludeSemantics(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onTap: future ? null : choose,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          AspectRatio(
                            aspectRatio: 65 / 51,
                            child: CustomPaint(
                              painter: _ArchiveMiniMonthPainter(
                                year: year,
                                month: month,
                                inactiveColor: inactive,
                                accentColor: accent,
                                activeDays: activeDays,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '$month月',
                            maxLines: 1,
                            softWrap: false,
                            style: TextStyle(
                              color: chosen
                                  ? accent
                                  : future
                                  ? _archiveFutureText.resolveFrom(c)
                                  : _archiveSecondaryText.resolveFrom(c),
                              fontSize: 13,
                              height: 1.3,
                              fontWeight: chosen
                                  ? FontWeight.w500
                                  : FontWeight.w400,
                              fontFeatures: LeafTypography.numbers,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
        const SizedBox(height: 8),
        _ArchiveRecordRow(
          label: '$selected月',
          secondary: selectedActive > 0 ? '阅读$selectedActive天' : '无阅读记录',
          duration: _archiveDurationCompact(selectedMs),
          semanticLabel:
              '$year年$selected月，${selectedActive > 0 ? '阅读$selectedActive天' : '无阅读记录'}，${_archiveDurationCompact(selectedMs)}',
          onTap: () {
            final day = _archivePreferredDayForMonth(
              year,
              selected,
              days,
              today,
            );
            widget.host._go(2, day, top: true);
          },
        ),
      ],
    );
  }

  Widget _allSection(BuildContext c, _StatsView v) {
    final days = v.scope.days;
    final today = widget.today;
    final accent = _archiveAccentOf(c);
    final primary = _archivePrimaryText.resolveFrom(c);
    final inactiveCell = _archiveAllCell.resolveFrom(c);
    final inactiveLabel = _archiveAllLabelInactive.resolveFrom(c);
    final activeCell = _archiveReadingMedium.resolveFrom(c);
    final byYear = <int, Map<int, int>>{};
    for (final entry in days.entries) {
      if (entry.value <= 0) continue;
      final d = DateTime.parse(entry.key);
      final months = byYear.putIfAbsent(d.year, () => <int, int>{});
      months[d.month] = (months[d.month] ?? 0) + entry.value;
    }
    final years = byYear.keys.toList()..sort((a, b) => b.compareTo(a));
    if (years.isEmpty) {
      return SizedBox(
        height: 76,
        child: Center(
          child: Text(
            '暂无阅读记录',
            key: const ValueKey('stats-archive-empty'),
            style: TextStyle(
              color: _archiveSecondaryText.resolveFrom(c),
              fontSize: 13,
              height: 1.35,
            ),
          ),
        ),
      );
    }
    return Column(
      key: const ValueKey('stats-archive-all-groups'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var gi = 0; gi < years.length; gi++) ...[
          if (gi > 0) const SizedBox(height: 18),
          _allYearGroup(
            c,
            v,
            years[gi],
            byYear[years[gi]]!,
            today,
            accent,
            primary,
            inactiveCell,
            inactiveLabel,
            activeCell,
          ),
        ],
      ],
    );
  }

  Widget _allYearGroup(
    BuildContext c,
    _StatsView v,
    int year,
    Map<int, int> months,
    DateTime today,
    Color accent,
    Color primary,
    Color inactiveCell,
    Color inactiveLabel,
    Color activeCell,
  ) {
    final days = v.scope.days;
    var total = 0, activeDays = 0;
    for (final ms in months.values) {
      total += ms;
    }
    final prefix = '${year.toString().padLeft(4, '0')}-';
    activeDays = v.scope.dates.where((d) => d.startsWith(prefix)).length;
    var preferredMonth = today.month.clamp(1, 12);
    if (year != today.year) {
      preferredMonth = months.keys.fold<int>(1, max);
    }
    void openYear() =>
        widget.host._go(3, DateTime(year, preferredMonth), top: true);

    final tiles = <_ArchiveTile>[];
    final labels = <_ArchiveVectorLabel>[];
    final targets = <_ArchiveHitTarget>[];
    for (var m = 1; m <= 12; m++) {
      final index = m - 1;
      final ms = months[m] ?? 0;
      final active = ms > 0;
      final cellX = 3 + index * 26.4;
      final (activeCount, _) = active
          ? _archiveMonthSummary(days, year, m)
          : (0, 0);
      tiles.add(
        _ArchiveTile(
          rect: Rect.fromLTWH(cellX, 2, 22, 25),
          hitRect: Rect.fromLTWH(cellX, 0, 26.4, 46),
          label: null,
          background: active ? activeCell : inactiveCell,
          foreground: accent,
          radius: 4,
          fontSize: 9.5,
          fontWeight: FontWeight.w400,
          markRect: active ? Rect.fromLTWH(cellX + 7, 9, 8, 11) : null,
          markColor: active ? accent : null,
          markRadius: 2,
        ),
      );
      labels.add(
        _ArchiveVectorLabel(
          label: '$m',
          position: Offset(cellX + 11, 34.5),
          fontSize: 9.5,
          color: active ? accent : inactiveLabel,
        ),
      );
      targets.add(
        _ArchiveHitTarget(
          id: '$m',
          label: active
              ? '$year年$m月，阅读$activeCount天，${_archiveDurationCompact(ms)}，查看月视图'
              : '$year年$m月，无阅读记录',
          enabled: active,
          selected: false,
          onTap: active
              ? () {
                  final day = _archivePreferredDayForMonth(
                    year,
                    m,
                    days,
                    today,
                  );
                  widget.host._go(2, day, top: true);
                }
              : null,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          key: ValueKey('stats-archive-all-year-$year'),
          container: true,
          button: true,
          label:
              '$year年，阅读$activeDays天，${_archiveDurationCompact(total)}，查看年视图',
          onTap: openYear,
          child: ExcludeSemantics(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: openYear,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Text(
                        '$year',
                        style: TextStyle(
                          color: primary,
                          fontSize: 24,
                          height: 1.2,
                          fontWeight: FontWeight.w600,
                          fontFeatures: LeafTypography.numbers,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _archiveDurationCompact(total),
                      style: TextStyle(
                        color: primary,
                        fontSize: 13,
                        height: 1.3,
                        fontWeight: FontWeight.w500,
                        fontFeatures: LeafTypography.numbers,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        _ArchiveTimeMatrix(
          tiles: List.unmodifiable(tiles),
          labels: List.unmodifiable(labels),
          viewportHeight: 46,
          targets: List.unmodifiable(targets),
          keyPrefix: 'stats-archive-all-month-$year',
          paintKey: ValueKey('stats-archive-all-months-$year'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// More sheet (low-frequency actions: navigation, history, collections, export)
// ---------------------------------------------------------------------------

Future<void> _exportArchiveYear(_Stats host, _StatsView view) async {
  if (host._exporting) return;
  final int year;
  if (view.period == 4) {
    final dates = view.scope.dates;
    year = dates.isEmpty
        ? host._today.year
        : int.tryParse(dates.last.substring(0, 4)) ?? host._today.year;
  } else {
    year = view.anchor.year;
  }
  try {
    final yearView = view.period == 3
        ? view
        : await _StatsView.read(3, DateTime(year), view.scope);
    if (host.mounted) await host.share(yearView);
  } catch (_) {
    if (host.mounted) await message(host.context, '无法读取阅读档案');
  }
}

Future<void> _showArchiveMenu(
  BuildContext c,
  _Stats host,
  _StatsView view,
  DateTime earliest,
) async {
  final period = view.period;
  final canPrev = period != 4 && host._canShift(-1, earliest);
  final canNext = period != 4 && host._canShift(1, earliest);
  final canToday = period != 4 && dateKey(view.anchor) != dateKey(host._today);
  final choice = await _bookPanel<String>(
    context: c,
    builder: (ctx) => CupertinoActionSheet(
      title: const Text('阅读档案'),
      actions: [
        if (canPrev)
          CupertinoActionSheetAction(
            key: const ValueKey('stats-archive-action-prev'),
            onPressed: () => Navigator.pop(ctx, 'prev'),
            child: const Text('上一期'),
          ),
        if (canNext)
          CupertinoActionSheetAction(
            key: const ValueKey('stats-archive-action-next'),
            onPressed: () => Navigator.pop(ctx, 'next'),
            child: const Text('下一期'),
          ),
        if (canToday)
          CupertinoActionSheetAction(
            key: const ValueKey('stats-archive-action-today'),
            onPressed: () => Navigator.pop(ctx, 'today'),
            child: const Text('回到今天'),
          ),
        CupertinoActionSheetAction(
          key: const ValueKey('stats-archive-action-history'),
          onPressed: () => Navigator.pop(ctx, 'history'),
          child: const Text('阅读历史'),
        ),
        CupertinoActionSheetAction(
          key: const ValueKey('stats-archive-action-records'),
          onPressed: () => Navigator.pop(ctx, 'records'),
          child: const Text('阅读收藏'),
        ),
        CupertinoActionSheetAction(
          key: const ValueKey('stats-archive-action-export'),
          onPressed: () => Navigator.pop(ctx, 'export'),
          child: const Text('导出年度阅读档案'),
        ),
      ],
      cancelButton: CupertinoActionSheetAction(
        onPressed: () => Navigator.pop(ctx),
        child: const Text('取消'),
      ),
    ),
  );
  if (!c.mounted || choice == null) return;
  switch (choice) {
    case 'prev':
      host.shift(-1, earliest);
    case 'next':
      host.shift(1, earliest);
    case 'today':
      host._go(period, host._today, top: true);
    case 'history':
      await _showStatsHistory(
        c,
        projection: host._projection,
        id: host.widget.id,
        changed: host._refresh,
      );
    case 'records':
      await push(
        c,
        _StatsRecords(
          initialBook: host.widget.id,
          openRecord: host.widget.openRecord,
        ),
      );
    case 'export':
      await _exportArchiveYear(host, view);
  }
}

Widget _buildStatsArchive(_Stats host, BuildContext context) {
  final now = host._today;
  final reduce = MediaQuery.disableAnimationsOf(context);
  final canPop = Navigator.of(context).canPop();
  return CupertinoPageScaffold(
    key: const ValueKey('stats-archive-page'),
    backgroundColor: _ArchiveTokens.bg.resolveFrom(context),
    child: SafeArea(
      bottom: false,
      child: FutureBuilder<_StatsView>(
        future: host._load(now),
        builder: (c, snap) {
          final done = snap.connectionState == ConnectionState.done;
          final failed = done && snap.hasError;
          final data = snap.data;
          final matching = data != null && host._matchesPeriod(data);
          if (matching) host._lastArchive = data;
          final view = matching ? data : host._lastArchive;
          final loading = !done && !failed;
          final earliest = host._earliest(view?.scope, now);
          return Column(
            children: [
              _ArchiveBack(
                onBack: canPop ? () => Navigator.of(context).maybePop() : null,
                onMore: view == null || failed
                    ? null
                    : () => _showArchiveMenu(c, host, view, earliest),
              ),
              Expanded(
                child: ListView(
                  key: const ValueKey('stats-archive-scroll'),
                  controller: host._statsScroll,
                  padding: EdgeInsets.fromLTRB(
                    _ArchiveTokens.gutter,
                    8,
                    _ArchiveTokens.gutter,
                    32 + MediaQuery.viewPaddingOf(c).bottom,
                  ),
                  children: [
                    if (failed)
                      SizedBox(
                        height: 320,
                        child: Center(
                          child: CupertinoButton(
                            key: const ValueKey('stats-archive-retry'),
                            onPressed: host._refresh,
                            child: const Text('无法读取阅读档案，点此重试'),
                          ),
                        ),
                      )
                    else if (view == null)
                      const SizedBox(
                        height: 300,
                        child: Center(child: CupertinoActivityIndicator()),
                      )
                    else
                      AnimatedOpacity(
                        opacity: loading ? .38 : 1,
                        duration: reduce
                            ? Duration.zero
                            : const Duration(milliseconds: 150),
                        curve: Curves.easeOut,
                        child: IgnorePointer(
                          ignoring: loading,
                          child: _ArchiveBody(
                            key: ValueKey((
                              'archive-body',
                              view.period,
                              dateKey(view.anchor),
                              host.widget.id,
                            )),
                            host: host,
                            view: view,
                            earliest: earliest,
                            today: now,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
