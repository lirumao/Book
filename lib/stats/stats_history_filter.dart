part of '../main.dart';

// Reading-history filter: one editorial sheet with a time range and a book
// range. Years, months and books are cyclic scrubbers over finite real
// items; the sheet owns only draft state and queries the database once,
// when the user confirms.

typedef _YearMonth = ({int year, int month});

enum _HistoryTimeMode { all, year, month }

enum _HistoryEndpoint { start, end }

typedef _HistoryFilterValue = ({
  _HistoryTimeMode mode,
  _YearMonth start,
  _YearMonth end,
  DateTime? day,
  String? book,
});

int _historyMonthKey(_YearMonth value) =>
    value.year * 12 + value.month - 1;

bool _historyRangeValid(_HistoryTimeMode mode, _YearMonth start, _YearMonth end) =>
    switch (mode) {
      _HistoryTimeMode.all => true,
      _HistoryTimeMode.year => start.year <= end.year,
      _HistoryTimeMode.month => _historyMonthKey(start) <= _historyMonthKey(end),
    };

String _historyEndpointLabel(_YearMonth value, _HistoryTimeMode mode) =>
    switch (mode) {
      _HistoryTimeMode.year => '${value.year}年',
      _ => '${value.year}.${value.month.toString().padLeft(2, '0')}',
    };

int _historyMod(int value, int length) =>
    ((value % length) + length) % length;

/// Sheet tokens. Light values follow the confirmed editorial design; dark
/// values reuse the reader's existing dark surfaces and cobalt so the sheet
/// never forces a white ground in dark mode.
abstract final class _HistoryFilterTokens {
  static const surface = CupertinoDynamicColor.withBrightness(
    color: Color(0xffffffff),
    darkColor: bookDarkSheet,
  );
  static const textPrimary = CupertinoDynamicColor.withBrightness(
    color: Color(0xff191b20),
    darkColor: bookDarkText,
  );
  static const textSecondary = CupertinoDynamicColor.withBrightness(
    color: Color(0xff6e737c),
    darkColor: Color(0xff9da0a9),
  );
  static const textTertiary = CupertinoDynamicColor.withBrightness(
    color: Color(0xff90959d),
    darkColor: Color(0xff7e828c),
  );
  static const textMuted = CupertinoDynamicColor.withBrightness(
    color: Color(0xff969ba3),
    darkColor: Color(0xff7e828c),
  );
  static const accentText = CupertinoDynamicColor.withBrightness(
    color: Color(0xff2855ac),
    darkColor: _statsDarkCobalt,
  );
  static const accentFill = CupertinoDynamicColor.withBrightness(
    color: Color(0xff2855ac),
    darkColor: Color(0xff3d61b5),
  );
  static const scrubberInactive = CupertinoDynamicColor.withBrightness(
    color: Color(0xffe0e4ea),
    darkColor: Color(0xff2e3038),
  );
  static const segmentedBackground = CupertinoDynamicColor.withBrightness(
    color: Color(0xfff2f3f5),
    darkColor: Color(0xff2a2a2e),
  );
  static const segmentedActive = CupertinoDynamicColor.withBrightness(
    color: Color(0xffffffff),
    darkColor: Color(0xff4a4a50),
  );
  static const segmentedTextActive = CupertinoDynamicColor.withBrightness(
    color: Color(0xff25282e),
    darkColor: bookDarkText,
  );
  static const segmentedTextInactive = CupertinoDynamicColor.withBrightness(
    color: Color(0xff8a8e95),
    darkColor: Color(0xff8b8e94),
  );
  static const searchBackground = CupertinoDynamicColor.withBrightness(
    color: Color(0xfff4f5f7),
    darkColor: Color(0xff24252a),
  );
  static const iconSecondary = CupertinoDynamicColor.withBrightness(
    color: Color(0xff737b85),
    darkColor: Color(0xff9da0a9),
  );
  static const error = CupertinoDynamicColor.withBrightness(
    color: Color(0xffb34c42),
    darkColor: Color(0xffe08a80),
  );

  static const sheetRadius = 28.0;
  static const buttonRadius = 13.0;
  static const searchRadius = 10.0;
  static const segmentedRadius = 20.0;
  static const segmentedItemRadius = 18.0;
  static const scrubberRadius = 4.8;
  static const buttonHeight = 51.0;
  static const scrubberHeight = 54.0;
  static const disabledOpacity = .4;

  static const titleSize = 23.0;
  static const dateSize = 25.0;
  static const bookSize = 21.0;
  static const sectionSize = 14.0;
  static const buttonSize = 15.0;
  static const actionSize = 13.0;
  static const captionSize = 12.0;
}

abstract final class _HistoryScrubberMotion {
  static const dragActivation = 3.0;
  static const velocitySmoothing = .45;
  static const inertiaProjectionMs = 130;
  static const maxInertiaSteps = 5.0;
  static const snapBaseMs = 200;
  static const snapExtraMs = 180;
  static const snapPerStepMs = 30;
  static const endpointTransitionMs = 150;
  static const searchTransitionMs = 180;
  static const hapticMinIntervalMs = 35;
}

/// A finite cyclic rail. Dragging moves a fractional position directly;
/// releasing projects inertia and snaps to the nearest index. Only the
/// visible ticks are painted, so cost tracks viewport width, not item count.
class _HistoryCyclicScrubber extends StatefulWidget {
  const _HistoryCyclicScrubber({
    super.key,
    required this.itemCount,
    required this.index,
    required this.pitch,
    required this.onChanged,
    required this.semanticLabel,
    required this.valueLabel,
    required this.activeColor,
    required this.inactiveColor,
  });

  final int itemCount;
  final int index;
  final double pitch;
  final ValueChanged<int> onChanged;
  final String semanticLabel;
  final String Function(int index) valueLabel;
  final Color activeColor, inactiveColor;

  @override
  State<_HistoryCyclicScrubber> createState() => _HistoryCyclicScrubberState();
}

class _HistoryCyclicScrubberState extends State<_HistoryCyclicScrubber>
    with SingleTickerProviderStateMixin {
  double _position = 0;
  bool _dragging = false;
  bool _moved = false;
  double _startX = 0;
  double _startPosition = 0;
  double _velocity = 0; // steps per second, smoothed
  Duration _lastStamp = Duration.zero;
  bool _lastStampFromSource = false;
  final _clock = Stopwatch()..start();
  int _lastHapticMs = -1 << 30;
  AnimationController? _snap;

  int get _current {
    if (widget.itemCount <= 0) return -1;
    return _historyMod(_position.round(), widget.itemCount);
  }

  // Pointer events carry the frame clock; the stopwatch is only a fallback
  // for events without a source timestamp (e.g. drag cancel).
  Duration _stampOf(Duration? source) {
    _lastStampFromSource = source != null;
    return source ?? _clock.elapsed;
  }

  Duration get _nowStamp => _clock.elapsed;

  @override
  void initState() {
    super.initState();
    _position = widget.index.clamp(0, max(0, widget.itemCount - 1)).toDouble();
  }

  @override
  void didUpdateWidget(covariant _HistoryCyclicScrubber oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.itemCount <= 0) {
      _position = 0;
      return;
    }
    // External sync (endpoint switch, search pick, reset): jump so the rail
    // immediately reflects the owner state. Changes echoed back from this
    // scrubber's own onChanged already match the current index.
    if (!_dragging && widget.index != _current) {
      _snap?.stop();
      _position = widget.index
          .clamp(0, widget.itemCount - 1)
          .toDouble();
    } else if (_snap == null && widget.itemCount != oldWidget.itemCount) {
      _position = _historyMod(
        _position.round(),
        widget.itemCount,
      ).toDouble();
    }
  }

  @override
  void dispose() {
    _snap?.dispose();
    super.dispose();
  }

  void _emit({bool feedback = true}) {
    final count = widget.itemCount;
    if (count <= 0) return;
    final next = _historyMod(_position.round(), count);
    if (next == widget.index) return;
    widget.onChanged(next);
    if (feedback && mounted) {
      final nowMs = _nowStamp.inMilliseconds;
      if (nowMs - _lastHapticMs >= _HistoryScrubberMotion.hapticMinIntervalMs) {
        _lastHapticMs = nowMs;
        _pickerHaptic(context);
      }
    }
  }

  void _normalize() {
    final count = widget.itemCount;
    _position = count <= 0
        ? 0
        : _historyMod(_position.round(), count).toDouble();
  }

  void _snapTo(int target) {
    if (widget.itemCount <= 1) {
      setState(() => _position = target.toDouble());
      return;
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() {
        _position = target.toDouble();
        _emit();
        _normalize();
      });
      return;
    }
    _snap?.dispose();
    final from = _position;
    final extra = min(
      _HistoryScrubberMotion.snapExtraMs,
      (target - from).abs() * _HistoryScrubberMotion.snapPerStepMs,
    );
    final controller = AnimationController(
      vsync: this,
      duration: Duration(
        milliseconds: _HistoryScrubberMotion.snapBaseMs + extra.round(),
      ),
    );
    final animation = Tween<double>(begin: from, end: target.toDouble())
        .animate(CurvedAnimation(parent: controller, curve: Curves.easeOutCubic));
    _snap = controller;
    animation.addListener(() {
      if (!mounted) return;
      setState(() => _position = animation.value);
      _emit();
    });
    controller.addStatusListener((status) {
      if (status != AnimationStatus.completed || !mounted) return;
      setState(() {
        _position = target.toDouble();
        _emit(feedback: false);
        _normalize();
      });
      controller.dispose();
      if (identical(_snap, controller)) _snap = null;
    });
    controller.forward();
  }

  // Raw pointer tracking (instead of a drag recognizer) keeps the 3px
  // activation threshold and full displacement: a recognizer would consume
  // the touch slop before reporting the drag. Vertical-dominant moves are
  // left to the surrounding scroll view (touch-action: pan-y semantics).
  int? _pointer;
  Offset _downPosition = Offset.zero;
  Offset _lastPosition = Offset.zero;

  void _onPointerDown(PointerDownEvent event) {
    if (widget.itemCount <= 1 || _pointer != null) return;
    _snap?.stop();
    _snap?.dispose();
    _snap = null;
    _pointer = event.pointer;
    _dragging = true;
    _moved = false;
    _downPosition = event.position;
    _lastPosition = event.position;
    _startX = event.position.dx;
    _startPosition = _position;
    _velocity = 0;
    _lastStamp = _stampOf(event.timeStamp);
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_dragging || event.pointer != _pointer || widget.itemCount <= 1) {
      return;
    }
    final total = event.position - _downPosition;
    final stamp = _stampOf(event.timeStamp);
    if (!_moved) {
      _lastPosition = event.position;
      _lastStamp = stamp;
      if (total.dx.abs() <= _HistoryScrubberMotion.dragActivation ||
          total.dx.abs() <= total.dy.abs()) {
        return;
      }
      _moved = true;
    } else {
      final dtMs = max(1, (stamp - _lastStamp).inMilliseconds);
      final instant =
          -(event.position.dx - _lastPosition.dx) /
          widget.pitch /
          (dtMs / 1000);
      _velocity = _velocity * (1 - _HistoryScrubberMotion.velocitySmoothing) +
          instant * _HistoryScrubberMotion.velocitySmoothing;
      _lastPosition = event.position;
      _lastStamp = stamp;
    }
    final displacement = event.position.dx - _startX;
    setState(() => _position = _startPosition - displacement / widget.pitch);
    _emit();
  }

  void _finishDrag({bool cancelled = false, Duration? endStamp}) {
    if (!_dragging) return;
    _dragging = false;
    _pointer = null;
    final ageMs = endStamp == null || !_lastStampFromSource
        ? 0
        : (endStamp - _lastStamp).inMilliseconds;
    final fresh = !cancelled && ageMs >= 0 && ageMs < 100;
    final velocity = fresh ? _velocity : 0.0;
    final inertia = (!cancelled && _moved)
        ? (velocity * _HistoryScrubberMotion.inertiaProjectionMs / 1000)
            .clamp(
              -_HistoryScrubberMotion.maxInertiaSteps,
              _HistoryScrubberMotion.maxInertiaSteps,
            )
        : 0.0;
    _snapTo((_position + inertia).round());
  }

  void _onPointerUp(PointerUpEvent event) {
    if (event.pointer != _pointer) return;
    _finishDrag(endStamp: event.timeStamp);
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (event.pointer != _pointer) return;
    _finishDrag(cancelled: true);
  }

  void _step(int direction) {
    if (widget.itemCount <= 1) return;
    _snapTo(_position.round() + direction);
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.itemCount;
    final current = _current;
    final enabled = count > 1;
    final rail = Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: enabled ? _onPointerDown : null,
      onPointerMove: enabled ? _onPointerMove : null,
      onPointerUp: enabled ? _onPointerUp : null,
      onPointerCancel: enabled ? _onPointerCancel : null,
      child: CustomPaint(
        size: Size.infinite,
        painter: _HistoryScrubberPainter(
          position: _position,
          itemCount: count,
          pitch: widget.pitch,
          activeColor: widget.activeColor,
          inactiveColor: widget.inactiveColor,
        ),
      ),
    );
    return Semantics(
      container: true,
      label: widget.semanticLabel,
      value: current < 0 ? null : widget.valueLabel(current),
      increasedValue: current < 0
          ? null
          : widget.valueLabel(_historyMod(current + 1, count)),
      decreasedValue: current < 0
          ? null
          : widget.valueLabel(_historyMod(current - 1, count)),
      enabled: enabled,
      onIncrease: enabled ? () => _step(1) : null,
      onDecrease: enabled ? () => _step(-1) : null,
      child: ExcludeSemantics(child: rail),
    );
  }
}

class _HistoryScrubberPainter extends CustomPainter {
  const _HistoryScrubberPainter({
    required this.position,
    required this.itemCount,
    required this.pitch,
    required this.activeColor,
    required this.inactiveColor,
  });

  final double position, pitch;
  final int itemCount;
  final Color activeColor, inactiveColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (itemCount <= 0 || size.isEmpty) return;
    final scale = size.height / _HistoryFilterTokens.scrubberHeight;
    final center = size.width / 2;
    // Only the tick under the center is selected; the same item reappearing
    // after a full cycle stays inactive.
    final nearest = position.round();
    final first = (position - center / pitch).floor() - 1;
    final last = (position + center / pitch).ceil() + 1;
    final paint = Paint()..isAntiAlias = true;
    final radius = Radius.circular(_HistoryFilterTokens.scrubberRadius * scale);
    for (var i = first; i <= last; i++) {
      final x = center + (i - position) * pitch;
      if (x < -pitch || x > size.width + pitch) continue;
      final distance = (i - position).abs();
      final emphasis = max(0.0, 1 - distance);
      final tickHeight =
          (38 + 12 * emphasis - 5 * min(1.0, distance / 5)) * scale;
      final selected = i == nearest;
      final fade = ((center - (x - center).abs()) / (pitch * 1.5))
          .clamp(0.0, 1.0)
          .toDouble();
      if (!selected && fade <= 0) continue;
      paint.color = selected
          ? activeColor
          : inactiveColor.withValues(alpha: selected ? 1 : fade);
      final rect = Rect.fromLTWH(
        x - (pitch - 5) / 2,
        (size.height - tickHeight) / 2,
        pitch - 5,
        tickHeight,
      );
      canvas.drawRRect(RRect.fromRectAndRadius(rect, radius), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _HistoryScrubberPainter oldDelegate) =>
      oldDelegate.position != position ||
      oldDelegate.itemCount != itemCount ||
      oldDelegate.pitch != pitch ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.inactiveColor != inactiveColor;
}

class _HistoryFilterSheet extends StatefulWidget {
  const _HistoryFilterSheet({
    required this.bookId,
    required this.initial,
    required this.firstYear,
  });

  final String? bookId;
  final _HistoryFilterValue initial;
  final int firstYear;

  @override
  State<_HistoryFilterSheet> createState() => _HistoryFilterSheetState();
}

class _HistoryFilterSheetState extends State<_HistoryFilterSheet> {
  late _HistoryTimeMode _mode;
  late _YearMonth _start, _end;
  late bool _editingEnd;
  late String? _book;
  late DateTime? _day;
  late final List<_ArchiveBook> _available;
  int _bookIndex = 0; // index into [全部图书, ..._available], cached on change
  late final List<int> _years;
  late final int _nowYear, _nowMonth;
  bool _searchOpen = false;
  String _needle = '';
  final _query = TextEditingController();
  final _matchesScroll = ScrollController();

  _YearMonth get _editing => _editingEnd ? _end : _start;

  bool get _rangeValid => _historyRangeValid(_mode, _start, _end);

  bool get _canApply => _day != null || _rangeValid;

  int get _monthCountForEditingYear =>
      _editing.year == _nowYear ? _nowMonth : 12;

  @override
  void initState() {
    super.initState();
    _mode = widget.initial.mode;
    _start = widget.initial.start;
    _end = widget.initial.end;
    _day = widget.initial.day;
    _editingEnd = false;
    _book = widget.initial.book ?? widget.bookId;
    final now = DateTime.now();
    _nowYear = now.year;
    _nowMonth = now.month;
    final firstYear = min(max(1, widget.firstYear), _nowYear);
    _years = [for (var y = firstYear; y <= _nowYear; y++) y];
    final options = _historyBookOptions();
    if (_book != null && !options.any((b) => b.id == _book)) {
      final title = _historyTitle(_book!);
      options.insert(
        0,
        (id: _book!, label: title, searchKey: title.toLowerCase()),
      );
    }
    _available = options;
    _bookIndex = _indexOfBook(_book);
  }

  int _indexOfBook(String? id) {
    if (id == null) return 0;
    final found = _available.indexWhere((b) => b.id == id);
    return found < 0 ? 0 : found + 1;
  }

  @override
  void dispose() {
    _query.dispose();
    _matchesScroll.dispose();
    super.dispose();
  }

  void _touchTime() {
    _day = null;
  }

  void _assignEditing(_YearMonth value) {
    if (_editingEnd) {
      _end = value;
    } else {
      _start = value;
    }
  }

  void _setEditingYear(int year) {
    setState(() {
      _touchTime();
      var month = _editing.month;
      if (year == _nowYear && month > _nowMonth) month = _nowMonth;
      _assignEditing((year: year, month: month));
    });
  }

  void _setEditingMonth(int month) {
    setState(() {
      _touchTime();
      _assignEditing((year: _editing.year, month: month));
    });
  }

  void _resetDraft() {
    setState(() {
      _mode = _HistoryTimeMode.all;
      _editingEnd = false;
      _day = null;
      _book = null;
      _bookIndex = 0;
      _searchOpen = false;
      _needle = '';
      _query.clear();
    });
  }

  void _apply(BuildContext c) {
    if (!_canApply) return;
    Navigator.of(c).pop<_HistoryFilterValue>((
      mode: _mode,
      start: _start,
      end: _end,
      day: _day,
      book: _book,
    ));
  }

  List<_ArchiveBook> _matches() => _needle.isEmpty
      ? _available
      : [
          for (final book in _available)
            if (book.searchKey.contains(_needle)) book,
        ];

  void _chooseBook(String id) {
    setState(() {
      _book = id;
      _bookIndex = _indexOfBook(id);
      _searchOpen = false;
      _needle = '';
      _query.clear();
    });
    _pickerHaptic(context);
  }

  String get _summaryText {
    final day = _day;
    if (day != null) return _historyDayFilterLabel(day);
    if (!_rangeValid) return '结束时间不能早于起始时间';
    return switch (_mode) {
      _HistoryTimeMode.all => '',
      _HistoryTimeMode.year => '共 ${_end.year - _start.year + 1} 年',
      _HistoryTimeMode.month =>
        '共 ${_historyMonthKey(_end) - _historyMonthKey(_start) + 1} 个月',
    };
  }

  Widget _endpoint(BuildContext c, _HistoryEndpoint endpoint) {
    final isStart = endpoint == _HistoryEndpoint.start;
    final isActive = isStart ? !_editingEnd : _editingEnd;
    final value = isStart ? _start : _end;
    final label = isStart ? '起始时间' : '结束时间';
    final formatted = _historyEndpointLabel(value, _mode);
    final accent = _HistoryFilterTokens.accentText.resolveFrom(c);
    final primary = _HistoryFilterTokens.textPrimary.resolveFrom(c);
    final muted = _HistoryFilterTokens.textMuted.resolveFrom(c);
    final duration = MediaQuery.disableAnimationsOf(c)
        ? Duration.zero
        : const Duration(
            milliseconds: _HistoryScrubberMotion.endpointTransitionMs,
          );
    return Semantics(
      key: ValueKey(isStart ? 'stats-history-filter-start' : 'stats-history-filter-end'),
      button: true,
      selected: isActive,
      label: '$label，$formatted',
      onTap: () {
        if (isActive) return;
        _pickerHaptic(c);
        setState(() => _editingEnd = !isStart);
      },
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (isActive) return;
            _pickerHaptic(c);
            setState(() => _editingEnd = !isStart);
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedDefaultTextStyle(
                duration: duration,
                style: TextStyle(
                  color: isActive ? accent : muted,
                  fontSize: _HistoryFilterTokens.captionSize,
                  height: 1.2,
                ),
                child: Text(label),
              ),
              const SizedBox(height: 9),
              AnimatedDefaultTextStyle(
                duration: duration,
                style: TextStyle(
                  color: isActive ? accent : primary,
                  fontSize: _HistoryFilterTokens.dateSize,
                  height: 1.1,
                  fontWeight: FontWeight.w400,
                  letterSpacing: -.7,
                  fontFeatures: LeafTypography.numbers,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    formatted,
                    key: ValueKey(
                      isStart
                          ? 'stats-history-filter-start-value'
                          : 'stats-history-filter-end-value',
                    ),
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _modeSwitch(BuildContext c) {
    final options = <(_HistoryTimeMode, String)>[
      (_HistoryTimeMode.all, '不限'),
      (_HistoryTimeMode.year, '年'),
      (_HistoryTimeMode.month, '月'),
    ];
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: _HistoryFilterTokens.segmentedBackground.resolveFrom(c),
        borderRadius: BorderRadius.circular(
          _HistoryFilterTokens.segmentedRadius,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (mode, label) in options)
            Builder(
              builder: (c) {
                final selected = _mode == mode;
                final duration = _pickerMotion(c);
                return Semantics(
                  key: ValueKey(
                    'stats-history-filter-mode-${mode.name}',
                  ),
                  button: true,
                  selected: selected,
                  label: label,
                  onTap: () {
                    if (selected) return;
                    _pickerHaptic(c);
                    setState(() {
                      _touchTime();
                      _mode = mode;
                    });
                  },
                  child: ExcludeSemantics(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (selected) return;
                        _pickerHaptic(c);
                        setState(() {
                          _touchTime();
                          _mode = mode;
                        });
                      },
                      child: AnimatedContainer(
                        duration: duration,
                        curve: Curves.easeOut,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: selected
                              ? _HistoryFilterTokens.segmentedActive.resolveFrom(c)
                              : CupertinoColors.transparent,
                          borderRadius: BorderRadius.circular(
                            _HistoryFilterTokens.segmentedItemRadius,
                          ),
                        ),
                        child: Text(
                          label,
                          maxLines: 1,
                          style: TextStyle(
                            color: selected
                                ? _HistoryFilterTokens.segmentedTextActive
                                      .resolveFrom(c)
                                : _HistoryFilterTokens.segmentedTextInactive
                                      .resolveFrom(c),
                            fontSize: _HistoryFilterTokens.captionSize,
                            height: 1.2,
                            fontWeight: selected
                                ? FontWeight.w500
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _rollerLabel(BuildContext c, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        color: _HistoryFilterTokens.textTertiary.resolveFrom(c),
        fontSize: _HistoryFilterTokens.captionSize,
        height: 1.2,
      ),
    ),
  );

  Widget _yearRail(BuildContext c) {
    final index = _years.indexOf(_editing.year).clamp(0, _years.length - 1);
    return _HistoryCyclicScrubber(
      key: const ValueKey('stats-history-filter-year-rail'),
      itemCount: _years.length,
      index: index,
      pitch: 22,
      semanticLabel: '滑动选择年份',
      valueLabel: (i) => '${_years[i]}年',
      activeColor: _HistoryFilterTokens.accentText.resolveFrom(c),
      inactiveColor: _HistoryFilterTokens.scrubberInactive.resolveFrom(c),
      onChanged: (i) => _setEditingYear(_years[i]),
    );
  }

  Widget _monthRail(BuildContext c) {
    final count = _monthCountForEditingYear;
    final index = (_editing.month - 1).clamp(0, count - 1);
    return _HistoryCyclicScrubber(
      key: const ValueKey('stats-history-filter-month-rail'),
      itemCount: count,
      index: index,
      pitch: 22,
      semanticLabel: '滑动选择月份',
      valueLabel: (i) => '${i + 1}月',
      activeColor: _HistoryFilterTokens.accentText.resolveFrom(c),
      inactiveColor: _HistoryFilterTokens.scrubberInactive.resolveFrom(c),
      onChanged: (i) => _setEditingMonth(i + 1),
    );
  }

  Widget _bookRail(BuildContext c) {
    return _HistoryCyclicScrubber(
      key: const ValueKey('stats-history-filter-book-rail'),
      itemCount: _available.length + 1,
      index: _bookIndex,
      pitch: 26,
      semanticLabel: '滑动选择图书',
      valueLabel: (i) => i == 0 ? '全部图书' : _available[i - 1].label,
      activeColor: _HistoryFilterTokens.accentText.resolveFrom(c),
      inactiveColor: _HistoryFilterTokens.scrubberInactive.resolveFrom(c),
      onChanged: (i) => setState(() {
        _bookIndex = i;
        _book = i == 0 ? null : _available[i - 1].id;
      }),
    );
  }

  Widget _searchPanel(BuildContext c) {
    // Matching is only needed while the panel is expanded; during rail
    // scrubbing the closed branch must stay allocation-free.
    final results = _searchOpen ? _matches() : const <_ArchiveBook>[];
    final duration = MediaQuery.disableAnimationsOf(c)
        ? Duration.zero
        : const Duration(
            milliseconds: _HistoryScrubberMotion.searchTransitionMs,
          );
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      child: _searchOpen
          ? KeyedSubtree(
              key: const ValueKey('stats-history-filter-search-panel'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  CupertinoSearchTextField(
                    key: const ValueKey('stats-history-filter-search-input'),
                    controller: _query,
                    backgroundColor: _HistoryFilterTokens.searchBackground
                        .resolveFrom(c),
                    borderRadius: BorderRadius.circular(
                      _HistoryFilterTokens.searchRadius,
                    ),
                    placeholder: '搜索书名或作者',
                    placeholderStyle: TextStyle(
                      color: _HistoryFilterTokens.textSecondary.resolveFrom(c),
                      fontSize: _HistoryFilterTokens.sectionSize,
                      height: 1.3,
                    ),
                    style: TextStyle(
                      color: _HistoryFilterTokens.textPrimary.resolveFrom(c),
                      fontSize: _HistoryFilterTokens.sectionSize,
                      height: 1.3,
                    ),
                    onChanged: (value) {
                      final needle = value.trim().toLowerCase();
                      if (needle == _needle) return;
                      if (_matchesScroll.hasClients) {
                        _matchesScroll.jumpTo(0);
                      }
                      setState(() => _needle = needle);
                    },
                  ),
                  if (results.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      child: Text(
                        '没有匹配的图书',
                        key: const ValueKey('stats-history-filter-search-empty'),
                        style: TextStyle(
                          color: _HistoryFilterTokens.textSecondary
                              .resolveFrom(c),
                          fontSize: _HistoryFilterTokens.sectionSize,
                          height: 1.3,
                        ),
                      ),
                    )
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 150),
                      child: ListView.builder(
                        key: const ValueKey('stats-history-filter-matches'),
                        controller: _matchesScroll,
                        primary: false,
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        itemCount: results.length,
                        itemBuilder: (c, i) {
                          final book = results[i];
                          return Semantics(
                            key: ValueKey(
                              'stats-history-filter-match-${book.id}',
                            ),
                            button: true,
                            label: book.label,
                            onTap: () => _chooseBook(book.id),
                            child: ExcludeSemantics(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => _chooseBook(book.id),
                                child: Container(
                                  constraints: const BoxConstraints(
                                    minHeight: 44,
                                  ),
                                  alignment: Alignment.centerLeft,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 3,
                                    vertical: 11,
                                  ),
                                  child: Text(
                                    book.label,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: _HistoryFilterTokens.textPrimary
                                          .resolveFrom(c),
                                      fontSize:
                                          _HistoryFilterTokens.sectionSize,
                                      height: 1.3,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            )
          : const SizedBox.shrink(key: ValueKey('stats-history-filter-search-closed')),
    );
  }

  Widget _buildHeader(BuildContext c) {
    final primary = _HistoryFilterTokens.textPrimary.resolveFrom(c);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                '筛选记录',
                key: const ValueKey('stats-history-filter-title'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: primary,
                  fontSize: _HistoryFilterTokens.titleSize,
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -.8,
                ),
              ),
            ),
            CupertinoButton(
              key: const ValueKey('stats-history-filter-reset'),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(44, 44),
              pressedOpacity: LeafMotion.pressOpacity,
              onPressed: _resetDraft,
              child: Text(
                '重置',
                style: TextStyle(
                  color: _HistoryFilterTokens.textTertiary.resolveFrom(c),
                  fontSize: _HistoryFilterTokens.actionSize,
                  height: 1.2,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _content(BuildContext c) {
    final primary = _HistoryFilterTokens.textPrimary.resolveFrom(c);
    final secondary = _HistoryFilterTokens.textSecondary.resolveFrom(c);
    final bookLabel = _book == null ? '全部图书' : _historyTitle(_book!);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 30),
            Row(
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '时间范围',
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        color: secondary,
                        fontSize: _HistoryFilterTokens.sectionSize,
                        height: 1.3,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  flex: 2,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: _modeSwitch(c),
                    ),
                  ),
                ),
              ],
            ),
            if (_mode != _HistoryTimeMode.all) ...[
              const SizedBox(height: 18),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _endpoint(c, _HistoryEndpoint.start),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: _endpoint(c, _HistoryEndpoint.end)),
                ],
              ),
              const SizedBox(height: 19),
              if (_mode == _HistoryTimeMode.month)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _rollerLabel(c, '年份'),
                          SizedBox(
                            height: _HistoryFilterTokens.scrubberHeight,
                            child: _yearRail(c),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 20),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _rollerLabel(c, '月份'),
                          SizedBox(
                            height: _HistoryFilterTokens.scrubberHeight,
                            child: _monthRail(c),
                          ),
                        ],
                      ),
                    ),
                  ],
                )
              else
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _rollerLabel(c, '年份'),
                    SizedBox(
                      height: _HistoryFilterTokens.scrubberHeight,
                      child: _yearRail(c),
                    ),
                  ],
                ),
              const SizedBox(height: 9),
              Semantics(
                liveRegion: true,
                child: Text(
                  _summaryText,
                  key: ValueKey(
                    _rangeValid || _day != null
                        ? 'stats-history-filter-summary'
                        : 'stats-history-filter-error',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: (_rangeValid || _day != null)
                        ? _HistoryFilterTokens.textTertiary.resolveFrom(c)
                        : _HistoryFilterTokens.error.resolveFrom(c),
                    fontSize: _HistoryFilterTokens.captionSize,
                    height: 1.3,
                    fontFeatures: LeafTypography.numbers,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 30),
            Row(
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '图书范围',
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        color: secondary,
                        fontSize: _HistoryFilterTokens.sectionSize,
                        height: 1.3,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                if (_book != null)
                  CupertinoButton(
                    key: const ValueKey('stats-history-filter-clear-book'),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(44, 44),
                    pressedOpacity: LeafMotion.pressOpacity,
                    onPressed: () => setState(() {
                      _book = null;
                      _bookIndex = 0;
                    }),
                    child: Text(
                      '不限图书',
                      style: TextStyle(
                        color: _HistoryFilterTokens.accentText.resolveFrom(c),
                        fontSize: _HistoryFilterTokens.captionSize,
                        height: 1.2,
                      ),
                    ),
                  ),
                CupertinoButton(
                  key: const ValueKey('stats-history-filter-search'),
                  padding: EdgeInsets.zero,
                  minimumSize: const Size.square(44),
                  pressedOpacity: LeafMotion.pressOpacity,
                  onPressed: () => setState(() {
                    _searchOpen = !_searchOpen;
                    if (!_searchOpen) {
                      _needle = '';
                      _query.clear();
                    }
                  }),
                  child: Icon(
                    _searchOpen
                        ? CupertinoIcons.xmark
                        : CupertinoIcons.search,
                    size: 21,
                    color: _HistoryFilterTokens.iconSecondary.resolveFrom(c),
                    semanticLabel: _searchOpen ? '关闭搜索' : '搜索图书',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 30),
              child: Text(
                bookLabel,
                key: const ValueKey('stats-history-filter-book-name'),
                style: TextStyle(
                  color: primary,
                  fontSize: _HistoryFilterTokens.bookSize,
                  height: 1.45,
                  fontWeight: FontWeight.w500,
                  letterSpacing: -.5,
                ),
              ),
            ),
            const SizedBox(height: 14),
            _searchPanel(c),
            SizedBox(
              height: _HistoryFilterTokens.scrubberHeight,
              child: _bookRail(c),
            ),
            const SizedBox(height: 27),
            CupertinoButton(
              key: const ValueKey('stats-history-filter-apply'),
              padding: EdgeInsets.zero,
              minimumSize: const Size.fromHeight(
                _HistoryFilterTokens.buttonHeight,
              ),
              pressedOpacity: LeafMotion.pressOpacity,
              onPressed: _canApply ? () => _apply(c) : null,
              child: Opacity(
                opacity: _canApply ? 1 : _HistoryFilterTokens.disabledOpacity,
                child: Container(
                  height: _HistoryFilterTokens.buttonHeight,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _HistoryFilterTokens.accentFill.resolveFrom(c),
                    borderRadius: BorderRadius.circular(
                      _HistoryFilterTokens.buttonRadius,
                    ),
                  ),
                  child: const Text(
                    '查看阅读记录',
                    style: TextStyle(
                      color: CupertinoColors.white,
                      fontSize: _HistoryFilterTokens.buttonSize,
                      height: 1.2,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext c) {
    final mq = MediaQuery.of(c);
    final maxHeight =
        mq.size.height - mq.viewPadding.top - mq.viewInsets.bottom - 12;
    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: _HistoryFilterTokens.surface.resolveFrom(c),
          shape: const RoundedSuperellipseBorder(
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(_HistoryFilterTokens.sheetRadius),
            ),
          ),
        ),
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const _SheetHandle(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 7, 22, 0),
                  child: _buildHeader(c),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    primary: false,
                    padding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
                    child: _content(c),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _historyClock(int stamp, int? offset, {bool seconds = false}) {
  final d = DateTime.fromMillisecondsSinceEpoch(
    stamp + (offset ?? 0),
    isUtc: offset != null,
  );
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.hour)}:${two(d.minute)}${seconds ? ':${two(d.second)}' : ''}';
}

String _historySpan(int start, int end, int? offset) {
  final seconds = end - start < 60000;
  return '${_historyClock(start, offset, seconds: seconds)}–${_historyClock(end, offset, seconds: seconds)}';
}

// Daily reading page tokens. Light values follow the daily page design; dark
