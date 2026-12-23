part of '../main.dart';

// stats archive surface, line, track and cobalt values so light and dark
// appearance stay in one place.
const _pickerSelection = CupertinoDynamicColor.withBrightness(
  color: _statsLightCobalt,
  darkColor: Color(0xff3d61b5),
);
const _pickerSheetRadius = 28.0;
const _pickerWeekdays = ['一', '二', '三', '四', '五', '六', '日'];

Color _pickerAccent(BuildContext c) => _statsCobalt(c);
Color _pickerFill(BuildContext c) => _pickerSelection.resolveFrom(c);
Color _pickerLine(BuildContext c) => _archiveLine(c);
Color _pickerSurface(BuildContext c) => LeafColors.surface.resolveFrom(c);

ShapeDecoration _pickerSheetSurface(BuildContext c) => ShapeDecoration(
  color: _pickerSurface(c),
  shape: const RoundedSuperellipseBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(_pickerSheetRadius)),
  ),
);

String _pickerWeekdayLabel(DateTime d) => '星期${_pickerWeekdays[d.weekday - 1]}';
String _pickerFullDate(DateTime d) =>
    '${d.year}年${d.month}月${d.day}日 · ${_pickerWeekdayLabel(d)}';
String _pickerMonthLabel(DateTime d) => '${d.year}年${d.month}月';

Duration _pickerMotion(BuildContext c) =>
    MediaQuery.disableAnimationsOf(c) ? Duration.zero : const Duration(milliseconds: 180);

void _pickerHaptic(BuildContext c) {
  if (!MediaQuery.disableAnimationsOf(c)) {
    leafHaptics.play(LeafHapticIntent.sliderTick);
  }
}

Widget _pickerDivider(BuildContext c) => SizedBox(
  height: .7,
  width: double.infinity,
  child: ColoredBox(color: _pickerLine(c)),
);

class _SheetHandle extends StatelessWidget {
  const _SheetHandle();
  @override
  Widget build(BuildContext c) => Padding(
    padding: const EdgeInsets.only(top: 10, bottom: 8),
    child: Center(
      child: Container(
        width: 34,
        height: 4,
        decoration: BoxDecoration(
          color: _ArchiveTokens.disabled.resolveFrom(c),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    ),
  );
}

Widget _pickerTextAction(
  BuildContext c, {
  required Key key,
  required String label,
  required VoidCallback? onTap,
  bool accent = false,
}) => CupertinoButton(
  key: key,
  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
  minimumSize: const Size(44, 44),
  pressedOpacity: LeafMotion.pressOpacity,
  onPressed: onTap,
  child: Text(
    label,
    maxLines: 1,
    softWrap: false,
    style: TextStyle(
      color: accent
          ? _pickerAccent(c)
          : LeafColors.muted.resolveFrom(c),
      fontSize: 16,
      height: 1.2,
      fontWeight: accent ? FontWeight.w600 : FontWeight.w400,
    ),
  ),
);

Widget _pickerBackButton(
  BuildContext c, {
  required Key key,
  required VoidCallback onTap,
}) => CupertinoButton(
  key: key,
  padding: EdgeInsets.zero,
  minimumSize: const Size.square(44),
  pressedOpacity: LeafMotion.pressOpacity,
  onPressed: onTap,
  child: Icon(
    CupertinoIcons.chevron_left,
    size: 23,
    color: _pickerAccent(c),
    semanticLabel: '返回',
  ),
);

class _SheetHeader extends StatelessWidget {
  const _SheetHeader({
    required this.title,
    this.titleKey,
    this.leading,
    this.trailing,
    this.showDivider = false,
  });
  final String title;
  final Key? titleKey;
  final Widget? leading, trailing;
  final bool showDivider;

  @override
  Widget build(BuildContext c) {
    final scaler = MediaQuery.textScalerOf(c);
    final height = max(48.0, scaler.scale(17.5) * 1.25 + 12);
    return Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(
        height: height,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              if (leading != null) leading!,
              Expanded(
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      title,
                      key: titleKey,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: _ArchiveTokens.text.resolveFrom(c),
                        fontSize: 17.5,
                        height: 1.2,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
        ),
      ),
      if (showDivider) _pickerDivider(c),
    ],
  );
  }
}

/// One reusable month grid. Unselected months are text only; the selected
/// month is the cobalt pill. Every cell shares the same full touch target.
class _PickerMonthGrid extends StatelessWidget {
  const _PickerMonthGrid({
    required this.selectedMonth,
    required this.enabled,
    required this.onSelected,
    required this.keyPrefix,
  });
  final int? selectedMonth;
  final bool Function(int month) enabled;
  final ValueChanged<int> onSelected;
  final String keyPrefix;

  @override
  Widget build(BuildContext c) {
    final scaler = MediaQuery.textScalerOf(c);
    final fg = _ArchiveTokens.text.resolveFrom(c);
    final muted = LeafColors.muted.resolveFrom(c);
    final accent = _pickerAccent(c);
    final cellHeight = max(46.0, scaler.scale(15) * 1.25 + 16);
    final pillHeight = max(36.0, scaler.scale(15) * 1.25 + 12);
    final largeType = scaler.scale(15) > 24;
    final pillPadding = largeType ? 4.0 : 16.0;
    final pillMinWidth = largeType ? 48.0 : 64.0;
    final duration = _pickerMotion(c);
    Widget cell(int month) {
      final active = enabled(month);
      final selected = selectedMonth == month;
      final color = selected
          ? accent
          : active
          ? fg
          : muted.withValues(alpha: .35);
      void choose() {
        if (!active) return;
        _pickerHaptic(c);
        onSelected(month);
      }

      return Expanded(
        child: Semantics(
          key: ValueKey('$keyPrefix-$month'),
          button: active,
          enabled: active,
          selected: selected,
          label: '$month月${selected ? '，已选中' : ''}',
          onTap: active ? choose : null,
          child: ExcludeSemantics(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: active ? choose : null,
              child: SizedBox(
                height: cellHeight,
                child: Center(
                  child: AnimatedContainer(
                    duration: duration,
                    curve: Curves.easeOut,
                    constraints: BoxConstraints(
                      minWidth: pillMinWidth,
                      minHeight: pillHeight,
                    ),
                    padding: EdgeInsets.symmetric(
                      horizontal: pillPadding,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: CupertinoColors.transparent,
                      borderRadius: BorderRadius.circular(pillHeight / 2),
                    ),
                    alignment: Alignment.center,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '$month月',
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          color: color,
                          fontSize: 15,
                          height: 1.2,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                          fontFeatures: LeafTypography.numbers,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var row = 0; row < 3; row++)
          Row(
            children: [
              for (var col = 0; col < 4; col++) cell(row * 4 + col + 1),
            ],
          ),
      ],
    );
  }
}

/// Reusable year wheel with optional month grid. Used directly by the stats
/// date pickers and embedded inside the history filter sheet without stacking
/// another modal route.
class _YearMonthSelector extends StatefulWidget {
  const _YearMonthSelector({
    required this.monthMode,
    required this.title,
    required this.initialYear,
    required this.initialMonth,
    required this.firstDate,
    required this.lastDate,
    required this.onBack,
    required this.onConfirm,
    required this.backKey,
    required this.confirmKey,
  });
  final bool monthMode;
  final String title;
  final int initialYear, initialMonth;
  final DateTime firstDate, lastDate;
  final VoidCallback onBack;
  final void Function(int year, int month) onConfirm;
  final Key backKey, confirmKey;

  @override
  State<_YearMonthSelector> createState() => _YearMonthSelectorState();
}

class _YearMonthSelectorState extends State<_YearMonthSelector> {
  late final List<int> _years;
  late int _year, _month;
  late final FixedExtentScrollController _wheel;

  int _minMonth(int year) =>
      year <= widget.firstDate.year ? widget.firstDate.month : 1;
  int _maxMonth(int year) =>
      year >= widget.lastDate.year ? widget.lastDate.month : 12;
  int _clampMonth(int year, int month) =>
      month.clamp(_minMonth(year), _maxMonth(year));

  @override
  void initState() {
    super.initState();
    final low = widget.firstDate.year, high = widget.lastDate.year;
    _years = [for (var y = low; y <= high; y++) y];
    if (_years.isEmpty) _years.add(high);
    _year = widget.initialYear.clamp(_years.first, _years.last);
    _month = _clampMonth(_year, widget.initialMonth);
    _wheel = FixedExtentScrollController(initialItem: _years.indexOf(_year));
  }

  @override
  void dispose() {
    _wheel.dispose();
    super.dispose();
  }

  void _selectYear(int index) {
    final year = _years[index.clamp(0, _years.length - 1)];
    if (year == _year) return;
    _pickerHaptic(context);
    setState(() {
      _year = year;
      _month = _clampMonth(year, _month);
    });
  }

  Widget _wheelView(BuildContext c) {
    final accent = _pickerAccent(c);
    final muted = LeafColors.muted.resolveFrom(c);
    final track = _ArchiveTokens.track.resolveFrom(c);
    final itemExtent = max(
      48.0,
      MediaQuery.textScalerOf(c).scale(23) * 1.25 + 8,
    );
    final selectedStyle = TextStyle(
      color: accent,
      fontSize: 23,
      height: 1.15,
      fontWeight: FontWeight.w600,
      fontFeatures: LeafTypography.numbers,
    );
    final idleStyle = TextStyle(
      color: muted.withValues(alpha: .72),
      fontSize: 17,
      height: 1.15,
      fontWeight: FontWeight.w400,
      fontFeatures: LeafTypography.numbers,
    );
    return SizedBox(
      height: itemExtent * 2.6,
      child: Stack(
        alignment: Alignment.center,
        children: [
          IgnorePointer(
            child: Container(
              key: const ValueKey('stats-year-wheel-band'),
              height: itemExtent,
              decoration: BoxDecoration(
                color: track,
                borderRadius: BorderRadius.circular(11),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Icon(
                    CupertinoIcons.chevron_down,
                    size: 15,
                    color: muted.withValues(alpha: .72),
                  ),
                  Icon(
                    CupertinoIcons.chevron_down,
                    size: 15,
                    color: muted.withValues(alpha: .72),
                  ),
                ],
              ),
            ),
          ),
          Positioned.fill(
            child: CupertinoPicker.builder(
              key: const ValueKey('stats-year-wheel'),
              scrollController: _wheel,
              itemExtent: itemExtent,
              diameterRatio: .8,
              useMagnifier: false,
              selectionOverlay: const SizedBox.shrink(),
              childCount: _years.length,
              onSelectedItemChanged: _selectYear,
              itemBuilder: (c, i) {
                final y = _years[i];
                final selected = y == _year;
                return Center(
                  child: Text(
                    '$y',
                    key: ValueKey('stats-year-wheel-item-$y'),
                    style: selected ? selectedStyle : idleStyle,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext c) {
    final muted = LeafColors.muted.resolveFrom(c);
    final showMonth = widget.monthMode;
    bool monthEnabled(int month) =>
        month >= _minMonth(_year) && month <= _maxMonth(_year);
    Widget monthSection() => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: _pickerDivider(c),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 2),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '月份',
              style: TextStyle(color: muted, fontSize: 12.5, height: 1.3),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: _PickerMonthGrid(
            selectedMonth: _month,
            enabled: monthEnabled,
            keyPrefix: 'stats-year-month-picker-month',
            onSelected: (month) => setState(() {
              if (!monthEnabled(month)) return;
              _month = month;
            }),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: _pickerDivider(c),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Center(
            child: Text(
              '$_year年$_month月',
              key: const ValueKey('stats-year-month-summary'),
              style: TextStyle(
                color: _pickerAccent(c),
                fontSize: 14.5,
                height: 1.3,
                fontWeight: FontWeight.w500,
                fontFeatures: LeafTypography.numbers,
              ),
            ),
          ),
        ),
      ],
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SheetHeader(
          title: widget.title,
          titleKey: const ValueKey('stats-year-month-title'),
          leading: _pickerBackButton(c, key: widget.backKey, onTap: widget.onBack),
          trailing: _pickerTextAction(
            c,
            key: widget.confirmKey,
            label: '确定',
            accent: true,
            onTap: () => widget.onConfirm(_year, _month),
          ),
          showDivider: true,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '年份',
              style: TextStyle(color: muted, fontSize: 12.5, height: 1.3),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: _wheelView(c),
        ),
        if (showMonth)
          Flexible(
            child: SingleChildScrollView(
              primary: false,
              child: monthSection(),
            ),
          )
        else
          const SizedBox(height: 18),
      ],
    );
  }
}

Future<DateTime?> _pickStatsDate(
  BuildContext c, {
  required DateTime initial,
  required DateTime first,
  required DateTime last,
  required int precision,
  Map<String, int>? recordDays,
}) {
  if (precision < 0 || precision > 2)
    throw ArgumentError.value(precision, 'precision');
  final hi = _statsDateOnly(last), lo = _statsDateOnly(first);
  final low = lo.isAfter(hi) ? hi : lo;
  return _bookPanel<DateTime>(
    context: c,
    builder: (_) => _StatsDatePickerSheet(
      initial: _statsBoundDate(_statsDateOnly(initial), low, hi),
      first: low,
      last: hi,
      precision: precision,
      recordDays: recordDays,
    ),
  );
}

class _StatsDatePickerSheet extends StatefulWidget {
  const _StatsDatePickerSheet({
    required this.initial,
    required this.first,
    required this.last,
    required this.precision,
    this.recordDays,
  });
  final DateTime initial, first, last;
  final int precision;
  final Map<String, int>? recordDays;

  @override
  State<_StatsDatePickerSheet> createState() => _StatsDatePickerSheetState();
}

class _StatsDatePickerSheetState extends State<_StatsDatePickerSheet> {
  late DateTime _selected;
  late DateTime _cursorMonth;
  bool _yearMonthView = false;

  @override
  void initState() {
    super.initState();
    _selected = widget.initial;
    _cursorMonth = DateTime(_selected.year, _selected.month);
    _yearMonthView = widget.precision != 0;
  }

  DateTime get _today => _statsDateOnly(DateTime.now());
  DateTime get _firstMonth => DateTime(widget.first.year, widget.first.month);
  DateTime get _lastMonth => DateTime(widget.last.year, widget.last.month);

  void _chooseDate(DateTime d) {
    if (d.isBefore(widget.first) || d.isAfter(widget.last)) return;
    _pickerHaptic(context);
    setState(() {
      _selected = _statsDateOnly(d);
      if (_selected.year != _cursorMonth.year ||
          _selected.month != _cursorMonth.month) {
        _cursorMonth = DateTime(_selected.year, _selected.month);
      }
    });
  }

  void _moveMonth(int delta) {
    final next = DateTime(_cursorMonth.year, _cursorMonth.month + delta);
    if (next.isBefore(_firstMonth) || next.isAfter(_lastMonth)) return;
    _pickerHaptic(context);
    setState(() => _cursorMonth = next);
  }

  void _backToToday() {
    final bound = _statsBoundDate(_today, widget.first, widget.last);
    _chooseDate(bound);
  }

  void _applyYearMonth(int year, int month) {
    final lastDay = DateTime(year, month + 1, 0).day;
    final day = min(_selected.day, lastDay);
    final next = _statsBoundDate(DateTime(year, month, day), widget.first, widget.last);
    setState(() {
      _selected = _statsDateOnly(next);
      _cursorMonth = DateTime(next.year, next.month);
      _yearMonthView = false;
    });
  }

  void _finishDirect(int year, int month) {
    final lastDay = DateTime(year, month + 1, 0).day;
    final day = min(widget.initial.day, lastDay);
    final value = _statsBoundDate(
      DateTime(year, month, day),
      widget.first,
      widget.last,
    );
    Navigator.of(context).pop(_statsDateOnly(value));
  }

  Widget _calendarView(BuildContext c) {
    final scaler = MediaQuery.textScalerOf(c);
    final fg = _ArchiveTokens.text.resolveFrom(c);
    final muted = LeafColors.muted.resolveFrom(c);
    final accent = _pickerAccent(c);
    final disabled = CupertinoColors.inactiveGray.resolveFrom(c);
    final today = _today;
    final todayKey = dateKey(today);
    final selectedKey = dateKey(_selected);
    final year = _cursorMonth.year, month = _cursorMonth.month;
    final firstDay = DateTime(year, month);
    final offset = firstDay.weekday - 1;
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final rows = (offset + daysInMonth + 6) ~/ 7;
    final gridWidth = max(0.0, MediaQuery.sizeOf(c).width - 24);
    final cellWidth = gridWidth / 7;
    final diameter = min(
      max(38.0, scaler.scale(16) * 1.35 + 10),
      max(32.0, cellWidth - 6),
    );
    final rowHeight = max(44.0, diameter + 6);
    final canPrev = !DateTime(year, month - 1).isBefore(_firstMonth);
    final canNext = !DateTime(year, month + 1).isAfter(_lastMonth);

    Widget arrow({
      required Key key,
      required IconData icon,
      required bool enabled,
      required String label,
      required VoidCallback onTap,
    }) => CupertinoButton(
      key: key,
      padding: EdgeInsets.zero,
      minimumSize: const Size.square(44),
      pressedOpacity: LeafMotion.pressOpacity,
      onPressed: enabled ? onTap : null,
      child: Icon(
        icon,
        size: 21,
        color: enabled ? accent : disabled.withValues(alpha: .55),
        semanticLabel: label,
      ),
    );

    Widget dayCell(DateTime d) {
      final k = dateKey(d);
      final inMonth = d.year == year && d.month == month;
      final future = d.isAfter(widget.last);
      final before = d.isBefore(widget.first);
      final enabled = !future && !before;
      final selected = k == selectedKey;
      final isToday = k == todayKey;
      final hasRecord = (widget.recordDays?[k] ?? 0) > 0;
      final Color color;
      if (selected) {
        color = CupertinoColors.white;
      } else if (!enabled) {
        color = disabled.withValues(alpha: future ? .62 : .38);
      } else if (!inMonth) {
        color = muted.withValues(alpha: .52);
      } else if (isToday) {
        color = accent;
      } else {
        color = fg;
      }
      final weekday = _pickerWeekdayLabel(d);
      final label =
          '${d.year}年${d.month}月${d.day}日，$weekday'
          '${isToday ? '，今天' : ''}'
          '${future ? '，未来日期不可选择' : ''}'
          '${hasRecord ? '，有阅读记录' : ''}';
      return Expanded(
        child: Semantics(
          key: ValueKey('stats-date-day-$k'),
          button: enabled,
          enabled: enabled,
          selected: selected,
          label: label,
          onTap: enabled ? () => _chooseDate(d) : null,
          child: ExcludeSemantics(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: enabled ? () => _chooseDate(d) : null,
              child: SizedBox(
                height: rowHeight,
                child: Center(
                  child: SizedBox(
                    width: diameter,
                    height: diameter,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        if (selected)
                          Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _pickerFill(c),
                            ),
                          )
                        else if (isToday)
                          Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: accent.withValues(alpha: .75),
                                width: 1,
                              ),
                            ),
                          ),
                        Padding(
                          padding: EdgeInsets.only(bottom: hasRecord ? 3 : 0),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${d.day}',
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                color: color,
                                fontSize: 16,
                                height: 1.1,
                                fontWeight: selected || isToday
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                fontFeatures: LeafTypography.numbers,
                              ),
                            ),
                          ),
                        ),
                        if (hasRecord)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: selected ? 4 : 2,
                            child: Center(
                              child: Container(
                                key: ValueKey('stats-date-record-$k'),
                                width: 3.5,
                                height: 3.5,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: selected ? CupertinoColors.white : accent,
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
          ),
        ),
      );
    }

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
          child: Row(
            children: [
              Expanded(
                child: CupertinoButton(
                  key: const ValueKey('stats-date-month-toggle'),
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(44, 44),
                  pressedOpacity: LeafMotion.pressOpacity,
                  onPressed: () => setState(() => _yearMonthView = true),
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          _pickerMonthLabel(_cursorMonth),
                          key: const ValueKey('stats-date-month-title'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: fg,
                            fontSize: 23,
                            height: 1.15,
                            fontWeight: FontWeight.w600,
                            fontFeatures: LeafTypography.numbers,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        CupertinoIcons.chevron_down,
                        size: 16,
                        color: muted,
                      ),
                    ],
                  ),
                ),
              ),
              arrow(
                key: const ValueKey('stats-date-prev-month'),
                icon: CupertinoIcons.chevron_left,
                enabled: canPrev,
                label: '上一个月',
                onTap: () => _moveMonth(-1),
              ),
              const SizedBox(width: 4),
              arrow(
                key: const ValueKey('stats-date-next-month'),
                icon: CupertinoIcons.chevron_right,
                enabled: canNext,
                label: '下一个月',
                onTap: () => _moveMonth(1),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              for (var i = 0; i < _pickerWeekdays.length; i++)
                Expanded(
                  child: Center(
                    child: Text(
                      _pickerWeekdays[i],
                      key: ValueKey('stats-date-weekday-$i'),
                      style: TextStyle(
                        color: muted,
                        fontSize: 13,
                        height: 1.3,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: _pickerDivider(c),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(
            children: [
              for (var row = 0; row < rows; row++)
                Row(
                  children: [
                    for (var col = 0; col < 7; col++)
                      dayCell(DateTime(year, month, 1 - offset + row * 7 + col)),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: _pickerDivider(c),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 4, 16, 4),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 2,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Text(
                    '有阅读记录',
                    style: TextStyle(color: muted, fontSize: 12.5, height: 1.3),
                  ),
                ],
              ),
              CupertinoButton(
                key: const ValueKey('stats-date-today'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                minimumSize: const Size(44, 44),
                pressedOpacity: LeafMotion.pressOpacity,
                onPressed: _backToToday,
                child: Text(
                  '回到今天',
                  style: TextStyle(
                    color: accent,
                    fontSize: 13.5,
                    height: 1.2,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 2, 24, 14),
          child: Container(
            key: const ValueKey('stats-date-info-box'),
            constraints: const BoxConstraints(minHeight: 40),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: _ArchiveTokens.track.resolveFrom(c),
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Text(
              _pickerFullDate(_selected),
              key: const ValueKey('stats-date-info'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: accent,
                fontSize: 13.5,
                height: 1.3,
                fontWeight: FontWeight.w500,
                fontFeatures: LeafTypography.numbers,
              ),
            ),
          ),
        ),
      ],
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SheetHeader(
          title: '选择日期',
          titleKey: const ValueKey('stats-date-title'),
          leading: _pickerTextAction(
            c,
            key: const ValueKey('stats-date-cancel'),
            label: '取消',
            onTap: () => Navigator.of(c).pop(),
          ),
          trailing: _pickerTextAction(
            c,
            key: const ValueKey('stats-date-confirm'),
            label: '确定',
            accent: true,
            onTap: () => Navigator.of(c).pop(_selected),
          ),
          showDivider: true,
        ),
        Flexible(
          child: SingleChildScrollView(
            primary: false,
            child: content,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext c) {
    final mq = MediaQuery.of(c);
    final maxHeight = mq.size.height - mq.viewPadding.top - 12;
    final Widget content;
    if (widget.precision == 0 && !_yearMonthView) {
      content = _calendarView(c);
    } else if (widget.precision == 0) {
      content = _YearMonthSelector(
        monthMode: true,
        title: '选择年月',
        initialYear: _cursorMonth.year,
        initialMonth: _cursorMonth.month,
        firstDate: widget.first,
        lastDate: widget.last,
        backKey: const ValueKey('stats-year-month-back'),
        confirmKey: const ValueKey('stats-year-month-confirm'),
        onBack: () => setState(() => _yearMonthView = false),
        onConfirm: _applyYearMonth,
      );
    } else {
      content = _YearMonthSelector(
        monthMode: widget.precision == 1,
        title: widget.precision == 2 ? '选择年份' : '选择年月',
        initialYear: _selected.year,
        initialMonth: widget.precision == 2 ? _selected.month : _cursorMonth.month,
        firstDate: widget.first,
        lastDate: widget.last,
        backKey: const ValueKey('stats-year-month-back'),
        confirmKey: const ValueKey('stats-year-month-confirm'),
        onBack: () => Navigator.of(c).pop(),
        onConfirm: _finishDirect,
      );
    }
    final duration = _pickerMotion(c);
    return DecoratedBox(
      decoration: _pickerSheetSurface(c),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _SheetHandle(),
              Flexible(
                child: widget.precision == 0
                    ? AnimatedSwitcher(
                        duration: duration,
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween(
                              begin: const Offset(.04, 0),
                              end: Offset.zero,
                            ).animate(animation),
                            child: child,
                          ),
                        ),
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.topCenter,
                          children: [
                            ...previous,
                            if (current != null) current,
                          ],
                        ),
                        child: KeyedSubtree(
                          key: ValueKey(_yearMonthView ? 'year-month' : 'calendar'),
                          child: content,
                        ),
                      )
                    : content,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

