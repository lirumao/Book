part of '../main.dart';

// Axis units follow measured milliseconds. With empty buckets there is no mark;
// a 1ms interval is never enlarged into a fictitious minimum bar.
int _editorialAxisTop(List<int> bars) {
  final peak = bars.fold<int>(0, max);
  if (peak == 0) return 0;
  final u = (peak >= 7200000)
      ? 3600000
      : (peak >= 120000)
      ? 60000
      : (peak >= 2000)
      ? 1000
      : 1;
  final raw = (peak + 2 * u - 1) ~/ (2 * u);
  var magnitude = 1;
  while (magnitude * 10 <= raw) {
    magnitude *= 10;
  }
  final step = const [
    1,
    2,
    3,
    4,
    5,
    6,
    8,
    10,
  ].firstWhere((v) => v * magnitude >= raw);
  return 2 * step * magnitude * u;
}

String _editorialScaleLabel(double ms, int unit, String suffix) {
  if (ms <= 0) return '0';
  final v = ms / unit;
  final rounded = v.round();
  return '${(v - rounded).abs() < .001 ? rounded : v.toStringAsFixed(1)}$suffix';
}

(int, String) _editorialUnit(List<int> bars) {
  final peak = bars.fold<int>(0, max);
  return peak >= 7200000
      ? (3600000, '时')
      : peak >= 120000
      ? (60000, '分')
      : peak >= 2000
      ? (1000, '秒')
      : (1, '毫秒');
}

// Analytical critical damping. Updating a target preserves both position and
// physical velocity; a quick second change doesn't restart the motion at rest.
class _InkSpring {
  const _InkSpring(this.start, this.v0, this.end);
  final double start, v0, end;
  static const seconds = .36;
  static const omega = 35.0;
  double at(double progress) {
    if (progress >= 1) return end;
    final t = progress * seconds, x = start - end;
    return end + (x + (v0 + omega * x) * t) * exp(-omega * t);
  }

  double velocity(double progress) {
    if (progress >= 1) return 0;
    final t = progress * seconds, x = start - end;
    return (v0 - omega * (v0 + omega * x) * t) * exp(-omega * t);
  }

  _InkSpring retarget(double progress, double value) =>
      _InkSpring(at(progress), velocity(progress), value);
}

const _inkDuration = Duration(milliseconds: 360);

class _EditorialHistogram extends StatefulWidget {
  const _EditorialHistogram({
    super.key,
    required this.period,
    required this.start,
    required this.bars,
    required this.open,
    this.allByYear = false,
    this.overview = false,
    this.statusFor,
    this.canSelect,
    this.onDayRecord,
  });
  final int period;
  final bool allByYear;
  final DateTime start;
  final List<int> bars;
  final ValueChanged<int>? open;
  final bool overview;
  final String Function(int? selected)? statusFor;
  final bool Function(int index)? canSelect;
  final ValueChanged<int>? onDayRecord;
  @override
  State<_EditorialHistogram> createState() => _EditorialHistogramState();
}

class _EditorialHistogramState extends State<_EditorialHistogram> {
  int? _selection, _before, _pointer;
  bool _dragging = false;
  (int, int, int, int, bool) identity(_EditorialHistogram w) =>
      (w.period, w.start.year, w.start.month, w.start.day, w.allByYear);
  @override
  void didUpdateWidget(_EditorialHistogram old) {
    super.didUpdateWidget(old);
    if (identity(old) != identity(widget) ||
        old.bars.length != widget.bars.length) {
      _selection = _before = _pointer = null;
      _dragging = false;
    }
  }

  bool enabled(int i) => widget.canSelect?.call(i) ?? true;

  void select(int? i, {bool tick = false}) {
    if (i != null && !enabled(i)) return;
    if (i == _selection) return;
    setState(() => _selection = i);
    if (tick && i != null && !MediaQuery.disableAnimationsOf(context)) {
      leafHaptics.play(LeafHapticIntent.sliderTick);
    }
  }

  void finish(int id, {bool cancel = false}) {
    if (id != _pointer) return;
    if (cancel && _dragging) select(_before);
    if (!cancel &&
        _dragging &&
        _before != _selection &&
        !MediaQuery.disableAnimationsOf(context)) {
      leafHaptics.play(LeafHapticIntent.sliderTick);
    }
    _before = _pointer = null;
    _dragging = false;
  }

  String name(int i) => switch (widget.period) {
    1 || 2 => dateKey(_civilAdd(widget.start, i)),
    3 => '${widget.start.year} 年 ${i + 1} 月',
    4 =>
      widget.allByYear
          ? '${widget.start.year + i} 年'
          : _statsDateCaption(
              DateTime(widget.start.year, widget.start.month + i),
              1,
            ),
    _ => '${dateKey(widget.start)}  $i–${i + 1} 时',
  };
  String info(int i) =>
      '${name(i)}  ·  ${widget.bars[i] == 0 ? (widget.overview ? "无时长记录" : "暂无记录") : _readingDetail(widget.bars[i])}';
  String semanticsLabel(int i, bool selectable) {
    if (widget.overview && !selectable) {
      final unit = widget.period == 0
          ? '小时'
          : widget.period == 3
          ? '月份'
          : '日期';
      return '${name(i)}，未来$unit';
    }
    return info(i);
  }

  @override
  Widget build(BuildContext c) {
    if (widget.bars.isEmpty) return const SizedBox.shrink();
    final n = widget.bars.length;
    final enabled = [for (var i = 0; i < n; i++) this.enabled(i)];
    final selected =
        _selection != null &&
            _selection! >= 0 &&
            _selection! < n &&
            enabled[_selection!]
        ? _selection
        : null;
    final reduce = MediaQuery.disableAnimationsOf(c);
    final ink = _statsCobalt(c), muted = LeafColors.muted.resolveFrom(c);
    final line = CupertinoColors.label.resolveFrom(c).withValues(alpha: .10);
    final scale = MediaQuery.textScalerOf(c).scale(11);
    final height = 126.0 + min(22.0, max(0.0, scale - 11));
    final foot = scale * 1.5 + 9.0, head = scale * .7 + 2.0;
    final selectedDate = selected == null
        ? null
        : switch (widget.period) {
            1 || 2 => _civilAdd(widget.start, selected),
            3 => DateTime(widget.start.year, selected + 1),
            4 =>
              widget.allByYear
                  ? DateTime(widget.start.year + selected)
                  : DateTime(widget.start.year, widget.start.month + selected),
            _ => null,
          };
    final drill =
        selectedDate != null &&
        !selectedDate.isAfter(_statsDateOnly(DateTime.now()));
    final plot = LayoutBuilder(
      builder: (c, box) {
        final gap = min(box.maxWidth * .27, max(43.0, scale * 4.0 + 5.0));
        final plotWidth = max(1.0, box.maxWidth - gap);
        int point(double dx) => (dx / plotWidth * n).floor().clamp(0, n - 1);
        final canvas = _EditorialPlot(
          key: ValueKey((
            widget.period,
            n,
            widget.allByYear,
            widget.period == 4 ? widget.start.year : 0,
            widget.period == 4 ? widget.start.month : 0,
            widget.overview,
          )),
          start: widget.start,
          allByYear: widget.allByYear,
          period: widget.period,
          bars: widget.bars,
          selected: selected,
          ink: ink,
          barColor: null,
          baseline: null,
          enabled: widget.overview ? enabled : null,
          overview: widget.overview,
          muted: muted,
          line: line,
          gap: gap,
          head: head,
          foot: foot,
          font: scale,
          reduce: reduce,
        );
        return SizedBox(
          height: head + height + foot,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Only ink and axes change coordinate systems. The single live hit
              // map and semantics are bound to the destination independently.
              ExcludeSemantics(
                child: RepaintBoundary(
                  key: const ValueKey('stats-editorial-plot-paint'),
                  child: _PlotStage(
                    plot: canvas,
                    immediate: reduce || selected != null,
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: gap,
                top: 0,
                bottom: foot,
                child: Listener(
                  onPointerDown: (e) => _pointer ??= e.pointer,
                  onPointerUp: (e) => finish(e.pointer),
                  onPointerCancel: (e) => finish(e.pointer, cancel: true),
                  child: GestureDetector(
                    key: const ValueKey('stats-histogram-hit-zone'),
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTapUp: (e) {
                      final i = point(e.localPosition.dx);
                      if (!enabled[i]) return;
                      select(_selection == i ? null : i, tick: true);
                    },
                    onHorizontalDragStart: (e) {
                      if (_pointer == null) return;
                      final i = point(e.localPosition.dx);
                      if (!enabled[i]) return;
                      _dragging = true;
                      _before = _selection;
                      select(i);
                    },
                    onHorizontalDragUpdate: (e) {
                      if (_dragging) select(point(e.localPosition.dx));
                    },
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < n; i++)
                          Expanded(
                            child: Semantics(
                              container: true,
                              button: enabled[i],
                              enabled: enabled[i],
                              label: semanticsLabel(i, enabled[i]),
                              selected: enabled[i] && i == selected,
                              onTap: enabled[i]
                                  ? () => select(
                                      _selection == i ? null : i,
                                      tick: true,
                                    )
                                  : null,
                              child: const SizedBox.expand(),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
    if (widget.overview) {
      final slotHeight = max(
        44.0,
        max(
          MediaQuery.textScalerOf(c).scale(13) * 1.5 + 8,
          MediaQuery.textScalerOf(c).scale(14) * 1.5 + 8,
        ),
      );
      final status =
          widget.statusFor?.call(selected) ??
          (selected == null ? '' : info(selected));
      final action = selected != null && widget.onDayRecord != null;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: slotHeight,
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: SingleChildScrollView(
                      primary: false,
                      scrollDirection: Axis.horizontal,
                      child: Text(
                        status,
                        key: const ValueKey('stats-overview-status'),
                        maxLines: 1,
                        softWrap: false,
                        style: _statsCaption(c, size: 13),
                      ),
                    ),
                  ),
                ),
                if (action)
                  CupertinoButton(
                    key: const ValueKey('stats-day-record'),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    minimumSize: const Size(44, 44),
                    onPressed: () => widget.onDayRecord!(selected),
                    child: Text(
                      '当天记录',
                      maxLines: 1,
                      style: TextStyle(
                        color: ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        height: 1.3,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          plot,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        plot,
        // Reserve one caption row in all selection states. A long exact value
        // can be panned at natural size without pushing the sections below it.
        SizedBox(
          height: max(44.0, MediaQuery.textScalerOf(c).scale(14) * 1.6 + 4),
          child: selected == null
              ? null
              : Semantics(
                  key: const ValueKey('stats-histogram-selection'),
                  liveRegion: true,
                  child: Row(
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          primary: false,
                          scrollDirection: Axis.horizontal,
                          child: Text(
                            info(selected),
                            maxLines: 1,
                            softWrap: false,
                            style: _statsCaption(c, size: 14),
                          ),
                        ),
                      ),
                      if (drill && widget.open != null)
                        KeyedSubtree(
                          key: const ValueKey('stats-histogram-drill'),
                          child: icon(
                            CupertinoIcons.chevron_right,
                            '查看明细',
                            () => widget.open?.call(selected),
                            size: 16,
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

// Different bucket meanings cannot be interpolated (e.g. hour -> month).
// Lift the ink, exchange the scale, and re-ink. At most one plot is resident.
// Rapid changes while lifting replace the pending target rather than queueing.
class _PlotStage extends StatefulWidget {
  const _PlotStage({required this.plot, required this.immediate});
  final _EditorialPlot plot;
  final bool immediate;
  @override
  State<_PlotStage> createState() => _PlotStageState();
}

class _PlotStageState extends State<_PlotStage>
    with SingleTickerProviderStateMixin {
  late _EditorialPlot shown = widget.plot;
  late final AnimationController fade = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 135),
    reverseDuration: const Duration(milliseconds: 72),
  )..addStatusListener(swap);
  late final opacity = fade.drive(CurveTween(curve: Curves.easeInOut));
  void swap(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && mounted) {
      setState(() => shown = widget.plot);
      fade.forward();
    }
  }

  @override
  void didUpdateWidget(_PlotStage old) {
    super.didUpdateWidget(old);
    if (widget.immediate) {
      shown = widget.plot;
      fade.value = 1;
    } else if (shown.key == widget.plot.key) {
      shown = widget.plot;
      if (fade.status == AnimationStatus.reverse) fade.forward();
    } else if (fade.status != AnimationStatus.reverse) {
      fade.reverse();
    }
  }

  @override
  void dispose() {
    fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) =>
      FadeTransition(opacity: opacity, child: shown);
}

class _EditorialPlot extends StatefulWidget {
  const _EditorialPlot({
    super.key,
    required this.period,
    required this.bars,
    required this.selected,
    required this.start,
    required this.allByYear,
    required this.ink,
    required this.muted,
    required this.line,
    required this.gap,
    required this.head,
    required this.foot,
    required this.font,
    required this.reduce,
    this.barColor,
    this.baseline,
    this.enabled,
    this.overview = false,
  });
  final int period;
  final DateTime start;
  final bool allByYear;
  final List<int> bars;
  final int? selected;
  final Color ink, muted, line;
  final Color? barColor, baseline;
  final List<bool>? enabled;
  final bool overview;
  final double gap, head, foot, font;
  final bool reduce;
  @override
  State<_EditorialPlot> createState() => _EditorialPlotState();
}

class _EditorialPlotState extends State<_EditorialPlot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progress = AnimationController(
    vsync: this,
    duration: _inkDuration,
    value: 1,
  );
  late List<_InkSpring> _springs;
  final _labels = <(String, double, Color, String?), TextPainter>{};
  late (int, String) unit;
  List<double> target() => [
    ...widget.bars.map((v) => v.toDouble()),
    _editorialAxisTop(widget.bars).toDouble(),
  ];
  @override
  void initState() {
    super.initState();
    unit = _editorialUnit(widget.bars);
    _springs = [for (final v in target()) _InkSpring(v, 0, v)];
  }

  @override
  void didUpdateWidget(_EditorialPlot old) {
    super.didUpdateWidget(old);
    if (!listEquals(old.bars, widget.bars)) {
      unit = _editorialUnit(widget.bars);
      final values = target(), p = _progress.value;
      _springs = [
        for (var i = 0; i < values.length; i++)
          i < _springs.length
              ? _springs[i].retarget(p, values[i])
              : _InkSpring(values[i], 0, values[i]),
      ];
      if (widget.reduce || widget.selected != null) {
        _progress.value = 1;
      } else {
        _progress.forward(from: 0);
      }
    } else if (widget.reduce || widget.selected != null) {
      _progress.value = 1;
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    for (final p in _labels.values) {
      p.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => CustomPaint(
    painter: _EditorialPlotPainter(
      widget,
      _springs,
      _progress,
      unit,
      _labels,
      DefaultTextStyle.of(c).style.fontFamily,
    ),
    child: const SizedBox.expand(),
  );
}

class _EditorialPlotPainter extends CustomPainter {
  _EditorialPlotPainter(
    this.spec,
    this.springs,
    this.progress,
    this.unit,
    this.cache,
    this.fontFamily,
  ) : super(repaint: progress);
  final _EditorialPlot spec;
  final List<_InkSpring> springs;
  final AnimationController progress;
  final (int, String) unit;
  final Map<(String, double, Color, String?), TextPainter> cache;
  final String? fontFamily;
  final _guide = Paint()..strokeWidth = .65;
  final _body = Paint();
  final _focus = Paint()..strokeWidth = .9;
  TextPainter text(String s) {
    final key = (s, spec.font, spec.muted, fontFamily);
    final found = cache[key];
    if (found != null) return found;
    if (cache.length >= 64) {
      cache.remove(cache.keys.first)?.dispose();
    }
    return cache[key] = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          color: spec.muted,
          fontFamily: fontFamily,
          fontSize: spec.font,
          fontFeatures: LeafTypography.numbers,
          height: 1.15,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final width = max(1.0, size.width - spec.gap),
        top = spec.head,
        bottom = size.height - spec.foot;
    final dp = progress.value, h = bottom - top;
    final n = spec.bars.length, cell = width / n;
    final scale = springs.last.at(dp);
    final guide = _guide;
    for (var i = 0; i < 3; i++) {
      final y = bottom - (i / 2) * h;
      guide.color = i == 0 && spec.baseline != null
          ? spec.baseline!
          : spec.line;
      canvas.drawLine(Offset(0, y), Offset(width, y), guide);
      if (scale == 0 && i > 0) continue;
      final label = text(_editorialScaleLabel(scale * i / 2, unit.$1, unit.$2));
      // Very long axis values never overlap the plot or leave the viewport.
      final fit = min(1.0, (spec.gap - 5) / max(1.0, label.width));
      canvas.save();
      canvas.translate(
        size.width - label.width * fit,
        y - label.height * fit / 2,
      );
      canvas.scale(fit);
      label.paint(canvas, Offset.zero);
      canvas.restore();
    }
    final w = min(
      18.0,
      cell *
          (n <= 7
              ? 0.57
              : n <= 12
              ? 0.60
              : 0.68),
    );
    final body = _body;
    if (spec.selected case final int selected) {
      final x = (selected + .5) * cell;
      _focus
        ..color = spec.ink.withValues(alpha: spec.overview ? .5 : .26)
        ..strokeWidth = spec.overview ? 1.0 : .9;
      if (spec.overview) {
        for (double y = top; y < bottom; y += 5) {
          canvas.drawLine(Offset(x, y), Offset(x, min(y + 2, bottom)), _focus);
        }
      } else {
        canvas.drawLine(Offset(x, top), Offset(x, bottom), _focus);
      }
    }
    for (var i = 0; i < n; i++) {
      if (spec.overview &&
          spec.enabled != null &&
          (i >= spec.enabled!.length || !spec.enabled![i])) {
        continue;
      }
      final value = springs[i].at(dp);
      if (scale <= 0 || value <= 0) continue;
      final fraction = (value / scale).clamp(0.0, 1.0);
      final barH = h * fraction;
      final l = (i + .5) * cell - w / 2;
      final r = Radius.circular(min(2.2, min(barH / 2, w * .27)));
      if (spec.barColor != null) {
        body.color = spec.selected == i ? spec.ink : spec.barColor!;
      } else {
        body.color = spec.selected == null || spec.selected == i
            ? spec.ink
            : spec.ink.withValues(alpha: .43);
      }
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(l, bottom - barH, w, barH),
          topLeft: r,
          topRight: r,
        ),
        body,
      );
    }
    String tick(int i) => switch (spec.period) {
      1 => '周${'一二三四五六日'[i]}',
      2 => '${i + 1}日',
      3 => '${i + 1}月',
      4 =>
        spec.allByYear
            ? '${spec.start.year + i}年'
            : _trendMonthTick(spec.start, i, n),
      _ => '$i时',
    };
    final source = switch (spec.period) {
      1 => [0, 1, 2, 3, 4, 5, 6],
      2 => [0, 7, 14, 21, n - 1],
      3 => [0, 3, 6, 9, n - 1],
      4 => [0, (n - 1) ~/ 4, (n - 1) ~/ 2, 3 * (n - 1) ~/ 4, n - 1],
      _ => [0, 6, 12, 18, n - 1],
    };
    final markers = source.where((i) => i >= 0 && i < n).toSet().toList();
    double lastEnd = double.negativeInfinity;
    final endLabel = text(tick(markers.last));
    final endLeft = (((markers.last + .5) * cell) - endLabel.width / 2).clamp(
      0.0,
      max(0.0, width - endLabel.width),
    );
    for (final i in markers) {
      final s = text(tick(i));
      final left = ((i + .5) * cell - s.width / 2).clamp(
        0.0,
        max(0.0, width - s.width),
      );
      if (i == markers.last && i != markers.first && left < lastEnd + 5)
        continue;
      if (i != markers.first &&
          i != markers.last &&
          (left < lastEnd + 5 || left + s.width + 5 > endLeft))
        continue;
      s.paint(canvas, Offset(left.toDouble(), bottom + 6));
      lastEnd = left + s.width;
    }
  }

  @override
  bool shouldRepaint(_EditorialPlotPainter old) =>
      old.spec.period != spec.period ||
      old.spec.start != spec.start ||
      old.spec.allByYear != spec.allByYear ||
      old.spec.selected != spec.selected ||
      old.spec.gap != spec.gap ||
      old.spec.head != spec.head ||
      old.spec.foot != spec.foot ||
      old.spec.font != spec.font ||
      old.spec.ink != spec.ink ||
      old.spec.barColor != spec.barColor ||
      old.spec.baseline != spec.baseline ||
      old.spec.overview != spec.overview ||
      !listEquals(old.spec.enabled, spec.enabled) ||
      old.spec.line != spec.line ||
      old.spec.muted != spec.muted ||
      old.springs != springs ||
      old.unit != unit ||
      old.fontFamily != fontFamily;
}

// Decoration only. The surrounding goal row exposes real counts and progress,
