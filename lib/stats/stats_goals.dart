part of '../main.dart';

// including values above 100%; only the circumference is capped.
class _EditorialGoalRing extends StatefulWidget {
  const _EditorialGoalRing({required this.value, this.size = 56});
  final double value, size;
  @override
  State<_EditorialGoalRing> createState() => _EditorialGoalRingState();
}

class _EditorialGoalRingState extends State<_EditorialGoalRing>
    with SingleTickerProviderStateMixin {
  late final _progress = AnimationController(
    vsync: this,
    duration: _inkDuration,
    value: 1,
  );
  late _InkSpring _spring;
  bool _reduce = false;
  double get v => widget.value.isFinite ? widget.value.clamp(0.0, 1.0) : 0;
  @override
  void initState() {
    super.initState();
    _spring = _InkSpring(v, 0, v);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce = MediaQuery.disableAnimationsOf(context);
    if (_reduce) {
      _progress.value = 1;
    }
  }

  @override
  void didUpdateWidget(_EditorialGoalRing old) {
    super.didUpdateWidget(old);
    if (v != _spring.end) {
      _spring = _spring.retarget(_progress.value, v);
      if (_reduce) {
        _progress.value = 1;
      } else {
        _progress.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => ExcludeSemantics(
    child: RepaintBoundary(
      child: SizedBox.square(
        dimension: widget.size,
        child: CustomPaint(
          painter: _GoalInkPainter(
            _spring,
            _progress,
            _statsCobalt(c),
            CupertinoColors.label.resolveFrom(c).withValues(alpha: .12),
          ),
        ),
      ),
    ),
  );
}

class _GoalInkPainter extends CustomPainter {
  _GoalInkPainter(this.spring, this.progress, this.ink, this.track)
    : super(repaint: progress);
  final _InkSpring spring;
  final AnimationController progress;
  final Color ink, track;
  @override
  void paint(Canvas c, Size s) {
    final width = (s.shortestSide * .05).clamp(2.0, 3.2),
        center = s.center(Offset.zero);
    final radius = (s.shortestSide - width) / 2 - 1.5;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..color = track;
    c.drawCircle(center, radius, p);
    final v = spring.at(progress.value).clamp(0.0, 1.0);
    if (v <= 0) return;
    p.color = ink;
    if (v >= 1) {
      c.drawCircle(center, radius, p);
    } else {
      c.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -pi / 2,
        2 * pi * v,
        false,
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_GoalInkPainter old) =>
      spring != old.spring || ink != old.ink || track != old.track;
}

String _trendMonthTick(DateTime first, int index, int count) {
  final d = DateTime(first.year, first.month + index);
  return index == 0 || index == count - 1 || d.month == 1
      ? '${d.year}/${d.month}'
      : '${d.month}月';
}

// Each group is indivisible. Compact mode truncates only the smaller unit;
// exact mode is lossless in milliseconds, including sub-second residuals.
List<(int, String)> _durationParts(int ms, {bool exact = false}) {
  assert(ms >= 0);
  final hours = ms ~/ 3600000, minutes = ms ~/ 60000 % 60;
  final seconds = ms ~/ 1000 % 60, rest = ms % 1000;
  return [
    if (hours > 0) (hours, '小时'),
    if (minutes > 0) (minutes, '分钟'),
    if (seconds > 0 && (exact || hours == 0)) (seconds, '秒'),
    if (rest > 0 && (exact || ms < 1000)) (rest, '毫秒'),
    if (ms == 0) (0, '秒'),
  ];
}

String _formatParts(List<(int, String)> p) =>
    p.map((v) => '${v.$1} ${v.$2}').join(' ');
String _statsDuration(int ms) => _formatParts(_durationParts(ms));
String _readingDetail(int ms) => _formatParts(_durationParts(ms, exact: true));
const _statsLightCobalt = Color(0xff2451c6);
const _statsDarkCobalt = Color(0xff83a2ff);
Color _statsCobalt(BuildContext c) =>
    CupertinoTheme.brightnessOf(c) == Brightness.dark
    ? _statsDarkCobalt
    : _statsLightCobalt;
TextStyle _statsCaption(BuildContext c, {double size = 13}) => TextStyle(
  color: LeafColors.muted.resolveFrom(c),
  fontSize: size,
  height: 1.35,
  fontWeight: FontWeight.w400,
  fontFeatures: LeafTypography.numbers,
);
TextStyle _statsSectionStyle(BuildContext c) => TextStyle(
  color: CupertinoColors.label.resolveFrom(c),
  fontSize: 20,
  height: 1.25,
  fontWeight: FontWeight.w600,
  fontFeatures: LeafTypography.numbers,
);

class _StatsQuantity extends StatelessWidget {
  const _StatsQuantity(
    this.groups, {
    required this.size,
    required this.unitSize,
    this.space = 8,
  });
  final List<(int, String)> groups;
  final double size, unitSize, space;
  @override
  Widget build(BuildContext c) {
    final numberStyle = TextStyle(
      fontSize: size,
      height: 1.12,
      letterSpacing: size >= 48 ? -1.3 : -.35,
      fontWeight: FontWeight.w400,
      color: CupertinoColors.label.resolveFrom(c),
      fontFeatures: LeafTypography.numbers,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(c);
        final base = DefaultTextStyle.of(c).style;
        return Wrap(
          spacing: space,
          runSpacing: 4,
          children: [
            for (final (n, u) in groups)
              Builder(
                builder: (_) {
                  final span = TextSpan(
                    style: base,
                    children: [
                      TextSpan(text: '$n', style: numberStyle),
                      TextSpan(
                        text: '\u2009$u',
                        style: _statsCaption(c, size: unitSize),
                      ),
                    ],
                  );
                  final text = Text.rich(span, maxLines: 1, softWrap: false);
                  final painter = TextPainter(
                    text: span,
                    textScaler: scale,
                    textDirection: Directionality.of(c),
                    maxLines: 1,
                  )..layout();
                  final overflow = painter.width > box.maxWidth;
                  painter.dispose();
                  // The whole number–unit pair scrolls at its original accessible size.
                  // This fallback matters for years of totals at very large font scales.
                  return overflow
                      ? SizedBox(
                          width: box.maxWidth,
                          child: SingleChildScrollView(
                            primary: false,
                            scrollDirection: Axis.horizontal,
                            child: text,
                          ),
                        )
                      : text;
                },
              ),
          ],
        );
      },
    );
  }
}

class _EditorialMetrics extends StatelessWidget {
  const _EditorialMetrics({required this.entries});
  final List<(String, List<(int, String)>)> entries;
  @override
  Widget build(BuildContext c) {
    Widget caption((String, List<(int, String)>) e) =>
        ExcludeSemantics(child: Text(e.$1, style: _statsCaption(c, size: 14)));
    Widget value((String, List<(int, String)>) e) => Semantics(
      key: ValueKey('stats-metric-${e.$1}'),
      label: '${e.$1}，${_formatParts(e.$2)}',
      child: ExcludeSemantics(
        child: _StatsQuantity(e.$2, size: 28, unitSize: 14),
      ),
    );
    Widget pair(int i, Widget Function((String, List<(int, String)>)) f) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: f(entries[i])),
        const SizedBox(width: 16),
        Expanded(
          child: i + 1 < entries.length
              ? f(entries[i + 1])
              : const SizedBox.shrink(),
        ),
      ],
    );
    return Column(
      key: const ValueKey('stats-metric-grid'),
      children: [
        for (int i = 0; i < entries.length; i += 2) ...[
          pair(i, caption),
          const SizedBox(height: 4),
          pair(i, value),
          if (i + 2 < entries.length) const SizedBox(height: 20),
        ],
      ],
    );
  }
}

class _EditorialGoal extends StatelessWidget {
  const _EditorialGoal({
    super.key,
    required this.label,
    required this.unit,
    required this.value,
    required this.goal,
    required this.fraction,
    required this.onEdit,
    this.actualMillis,
  });
  final String label, unit;
  final int value, goal;
  final double fraction;
  final int? actualMillis;
  final VoidCallback onEdit;
  @override
  Widget build(BuildContext c) {
    final read = actualMillis;
    // Format from the original units, not from the rounded animation value.
    final denominator =
        BigInt.from(max(1, goal)) * BigInt.from(read == null ? 1 : 60000);
    final scaled = BigInt.from(max(0, read ?? value)) * BigInt.from(100);
    final whole = scaled ~/ denominator;
    final hasRemainder = scaled.remainder(denominator) != BigInt.zero;
    final progress = hasRemainder && whole == BigInt.zero
        ? '<1%'
        : hasRemainder && whole == BigInt.from(99)
        ? '>99%'
        : hasRemainder && whole == BigInt.from(100)
        ? '>100%'
        : '$whole%';
    final achieved = read == null ? '$value' : _statsDuration(read);
    final exact = read == null ? '$value' : _readingDetail(read);
    return Semantics(
      label: goal <= 0
          ? '$label，未设置，设置目标'
          : '$label，$exact / $goal $unit，$progress，修改目标',
      button: true,
      onTap: onEdit,
      child: ExcludeSemantics(
        child: CupertinoButton(
          padding: const EdgeInsets.symmetric(vertical: 8),
          alignment: Alignment.centerLeft,
          onPressed: onEdit,
          child: Row(
            children: [
              if (goal > 0) ...[
                _EditorialGoalRing(value: fraction, size: 40),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: _statsCaption(c, size: 14)),
                    if (goal > 0) ...[
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '$achieved / $goal $unit',
                            style: TextStyle(
                              color: CupertinoColors.label.resolveFrom(c),
                              fontSize: 17,
                              height: 1.3,
                              fontWeight: FontWeight.w500,
                              fontFeatures: LeafTypography.numbers,
                            ),
                          ),
                          Text(progress, style: _statsCaption(c)),
                        ],
                      ),
                    ] else
                      Text(
                        '设置目标',
                        style: TextStyle(fontSize: 16, color: _statsCobalt(c)),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                CupertinoIcons.chevron_right,
                size: 14,
                color: LeafColors.muted.resolveFrom(c),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Reading goal module tokens. Light values follow the Editorial Minimalism
// reference; dark values adapt through the app's existing dark surface scale.
abstract final class _GoalTokens {
  static const text = CupertinoDynamicColor.withBrightness(
    color: Color(0xff111111),
    darkColor: bookDarkText,
  );
  static const muted = CupertinoDynamicColor.withBrightness(
    color: Color(0xff606060),
    darkColor: bookDarkSecondary,
  );
  static const blue = CupertinoDynamicColor.withBrightness(
    color: Color(0xff345db8),
    darkColor: Color(0xff8fabff),
  );
  static const tick = CupertinoDynamicColor.withBrightness(
    color: Color(0xffe4e6e9),
    darkColor: Color(0xff2c2d33),
  );
  static const spineFill = CupertinoDynamicColor.withBrightness(
    color: Color(0xffedeef0),
    darkColor: Color(0xff25262b),
  );
  static const spineStroke = CupertinoDynamicColor.withBrightness(
    color: Color(0xffced1d6),
    darkColor: Color(0xff3f414a),
  );
  static const divider = CupertinoDynamicColor.withBrightness(
    color: Color(0xffecedef),
    darkColor: Color(0xff2c2d32),
  );
  static const barTrack = CupertinoDynamicColor.withBrightness(
    color: Color(0xffecedef),
    darkColor: Color(0xff2c2d32),
  );
}

String _goalClock(int ms) {
  final total = max(0, ms) ~/ 1000;
  final h = total ~/ 3600, m = total ~/ 60 % 60, s = total % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '${two(h)}:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

String _goalRemainingText(int seconds) {
  final h = seconds ~/ 3600, m = seconds ~/ 60 % 60, s = seconds % 60;
  final out = StringBuffer();
  if (h > 0) out.write('$h小时');
  if (m > 0) out.write('$m分');
  if (s > 0 || out.isEmpty) out.write('$s秒');
  return out.toString();
}

String _goalPercent(BigInt actual, BigInt goal) {
  if (goal <= BigInt.zero) return '0%';
  final scaled = (actual.sign < 0 ? BigInt.zero : actual) * BigInt.from(100);
  final whole = scaled ~/ goal;
  if (whole == BigInt.zero && scaled.remainder(goal) != BigInt.zero) {
    return '<1%';
  }
  return '$whole%';
}

double _goalFraction(int actual, int total) {
  if (total <= 0 || actual <= 0) return 0;
  return (actual / total).clamp(0.0, 1.0).toDouble();
}

TextStyle _goalTitleStyle(BuildContext c) => TextStyle(
  color: _GoalTokens.text.resolveFrom(c),
  fontSize: 24,
  height: 1.25,
  fontWeight: FontWeight.w700,
  letterSpacing: -.2,
);

TextStyle _goalLabelStyle(BuildContext c) => TextStyle(
  color: _GoalTokens.muted.resolveFrom(c),
  fontSize: 14,
  height: 1.35,
  fontWeight: FontWeight.w400,
  letterSpacing: .1,
  fontFeatures: LeafTypography.numbers,
);

TextStyle _goalNumberStyle(BuildContext c) => TextStyle(
  color: _GoalTokens.text.resolveFrom(c),
  fontSize: 42,
  height: 1.05,
  fontWeight: FontWeight.w500,
  letterSpacing: -1.2,
  fontFeatures: LeafTypography.numbers,
);

TextStyle _goalTargetStyle(BuildContext c) => TextStyle(
  color: _GoalTokens.muted.resolveFrom(c),
  fontSize: 16,
  height: 1.3,
  fontWeight: FontWeight.w400,
  fontFeatures: LeafTypography.numbers,
);

TextStyle _goalPercentStyle(BuildContext c) => TextStyle(
  color: _GoalTokens.blue.resolveFrom(c),
  fontSize: 27,
  height: 1.1,
  fontWeight: FontWeight.w500,
  letterSpacing: -.4,
  fontFeatures: LeafTypography.numbers,
);

/// Drives all goal graphics with the same critically damped spring so a goal
/// change moves every mark continuously from its previous position.
class _GoalAnimatedFraction extends StatefulWidget {
  const _GoalAnimatedFraction({required this.value, required this.builder});
  final double value;
  final Widget Function(BuildContext context, double value) builder;

  @override
  State<_GoalAnimatedFraction> createState() => _GoalAnimatedFractionState();
}

class _GoalAnimatedFractionState extends State<_GoalAnimatedFraction>
    with SingleTickerProviderStateMixin {
  late final _progress = AnimationController(
    vsync: this,
    duration: _inkDuration,
    value: 1,
  );
  late _InkSpring _spring;
  bool _reduce = false;

  double get _target =>
      widget.value.isFinite ? widget.value.clamp(0.0, 1.0).toDouble() : 0;

  @override
  void initState() {
    super.initState();
    _spring = _InkSpring(_target, 0, _target);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce = MediaQuery.disableAnimationsOf(context);
    if (_reduce) _progress.value = 1;
  }

  @override
  void didUpdateWidget(_GoalAnimatedFraction old) {
    super.didUpdateWidget(old);
    if (_target != _spring.end) {
      _spring = _spring.retarget(_progress.value, _target);
      if (_reduce) {
        _progress.value = 1;
      } else {
        _progress.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => ExcludeSemantics(
    child: RepaintBoundary(
      child: AnimatedBuilder(
        animation: _progress,
        builder: (c, _) => widget.builder(
          c,
          _spring.at(_progress.value).clamp(0.0, 1.0).toDouble(),
        ),
      ),
    ),
  );
}

class _GoalTicksPainter extends CustomPainter {
  const _GoalTicksPainter(this.value, this.ink, this.track);
  final double value;
  final Color ink, track;

  static const count = 40;
  static const mainHeight = 38.0;
  static const tickHeight = 30.0;

  @override
  void paint(Canvas c, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final slot = size.width / count;
    final width = min(3.6, slot * .55).clamp(1.5, 4.0).toDouble();
    final radius = Radius.circular(width / 2);
    final trackPaint = Paint()..color = track;
    final inkPaint = Paint()..color = ink;
    final baseline = size.height;
    for (var i = 0; i < count; i++) {
      final h = i % 5 == 0 ? min(mainHeight, size.height) : min(tickHeight, size.height);
      final left = slot * (i + .5) - width / 2;
      final full = Rect.fromLTWH(left, baseline - h, width, h);
      final fullRRect = RRect.fromRectAndRadius(full, radius);
      c.drawRRect(fullRRect, trackPaint);
      final fill = (value * count - i).clamp(0.0, 1.0).toDouble();
      if (fill <= 0) continue;
      if (fill >= 1) {
        c.drawRRect(fullRRect, inkPaint);
      } else {
        final filled = max(width, h * fill);
        final rect = Rect.fromLTWH(left, baseline - filled, width, filled);
        c.drawRRect(RRect.fromRectAndRadius(rect, radius), inkPaint);
      }
    }
  }

  @override
  bool shouldRepaint(_GoalTicksPainter old) =>
      old.value != value || old.ink != ink || old.track != track;
}

class _GoalShelfPainter extends CustomPainter {
  const _GoalShelfPainter(this.value, this.count, this.ink, this.fill, this.stroke);
  final double value;
  final int count;
  final Color ink, fill, stroke;

  static const _heights = [
    .94,
    .80,
    1.0,
    .85,
    .92,
    .76,
    .89,
    .97,
    .91,
    .82,
  ];

  @override
  void paint(Canvas c, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final baseline = size.height - 1.5;
    final line = Paint()
      ..color = stroke
      ..strokeWidth = 1
      ..strokeCap = StrokeCap.round;
    c.drawLine(Offset(0, baseline + .5), Offset(size.width, baseline + .5), line);
    final n = count.clamp(0, _heights.length);
    if (n == 0 || size.width <= 10) return;
    const baseWidth = 8.6, baseGap = 4.4;
    var groupWidth = n * baseWidth + (n - 1) * baseGap;
    final maxWidth = size.width - 10;
    final scale = min(1.0, maxWidth / groupWidth);
    final bookWidth = baseWidth * scale;
    final gap = baseGap * scale;
    groupWidth *= scale;
    final radius = Radius.circular(2.2 * scale);
    final maxHeight = min(33.0, baseline - 4);
    final fillPaint = Paint()..color = fill;
    final inkPaint = Paint()..color = ink;
    final strokePaint = Paint()
      ..color = stroke
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final start = (size.width - groupWidth) / 2;
    for (var i = 0; i < n; i++) {
      final h = maxHeight * _heights[i % _heights.length];
      final left = start + i * (bookWidth + gap);
      final rect = Rect.fromLTWH(left, baseline - h, bookWidth, h);
      final rrect = RRect.fromRectAndRadius(rect, radius);
      c.drawRRect(rrect, fillPaint);
      final amount = (value * n - i).clamp(0.0, 1.0).toDouble();
      final filled = h * amount;
      if (filled > 0) {
        c.save();
        c.clipRRect(rrect);
        c.drawRect(Rect.fromLTWH(left, baseline - filled, bookWidth, filled), inkPaint);
        c.restore();
      }
      strokePaint.color = amount >= 1 ? ink : stroke;
      c.drawRRect(rrect, strokePaint);
      final dashY = rect.top + min(5.5, h * .28);
      final dash = Paint()
        ..color = amount >= 1 || dashY >= baseline - filled
            ? const Color(0xccffffff)
            : stroke
        ..strokeWidth = 1
        ..strokeCap = StrokeCap.round;
      c.drawLine(
        Offset(left + bookWidth * .26, dashY),
        Offset(left + bookWidth * .74, dashY),
        dash,
      );
    }
  }

  @override
  bool shouldRepaint(_GoalShelfPainter old) =>
      old.value != value ||
      old.count != count ||
      old.ink != ink ||
      old.fill != fill ||
      old.stroke != stroke;
}

class _GoalLinearBarPainter extends CustomPainter {
  const _GoalLinearBarPainter(this.value, this.ink, this.track);
  final double value;
  final Color ink, track;

  @override
  void paint(Canvas c, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final y = size.height / 2;
    final stroke = min(3.0, size.height);
    final start = stroke / 2;
    final end = max(start, size.width - stroke / 2);
    final paint = Paint()
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    c.drawLine(Offset(start, y), Offset(end, y), paint..color = track);
    if (value <= 0) return;
    final fillEnd = start + (end - start) * value;
    c.drawLine(Offset(start, y), Offset(fillEnd, y), paint..color = ink);
  }

  @override
  bool shouldRepaint(_GoalLinearBarPainter old) =>
      old.value != value || old.ink != ink || old.track != track;
}

class _GoalHeader extends StatelessWidget {
  const _GoalHeader({required this.onEdit});
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext c) {
    final muted = _GoalTokens.muted.resolveFrom(c);
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Semantics(
                header: true,
                child: Text('阅读目标', style: _goalTitleStyle(c)),
              ),
            ),
          ),
          const SizedBox(width: 8),
          CupertinoButton(
            key: const ValueKey('stats-goals-edit'),
            padding: EdgeInsets.zero,
            minimumSize: const Size(44, 44),
            pressedOpacity: LeafMotion.pressOpacity,
            onPressed: onEdit,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(CupertinoIcons.slider_horizontal_3, size: 18, color: muted),
                const SizedBox(width: 6),
                Text(
                  '调整目标',
                  maxLines: 1,
                  style: TextStyle(
                    color: muted,
                    fontSize: 14,
                    height: 1.2,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GoalLabelRow extends StatelessWidget {
  const _GoalLabelRow(this.left, this.right);
  final String left, right;

  @override
  Widget build(BuildContext c) {
    final style = _goalLabelStyle(c);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(left, maxLines: 1, style: style),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(right, maxLines: 1, style: style),
          ),
        ),
      ],
    );
  }
}

class _GoalDailySection extends StatelessWidget {
  const _GoalDailySection({
    super.key,
    required this.todayMs,
    required this.goalMinutes,
  });
  final int todayMs, goalMinutes;

  @override
  Widget build(BuildContext c) {
    final clock = _goalClock(todayMs);
    final target = goalMinutes > 0 ? '/ $goalMinutes 分钟' : '/ 未设置';
    final percent = _goalPercent(
      BigInt.from(max(0, todayMs)),
      BigInt.from(max(0, goalMinutes)) * BigInt.from(60000),
    );
    final fraction = _goalFraction(max(0, todayMs), goalMinutes * 60000);
    final remaining = max(0, goalMinutes * 60 - max(0, todayMs) ~/ 1000);
    final remainingLabel = goalMinutes <= 0
        ? '未设置每日目标'
        : remaining <= 0
        ? '今日目标已达成'
        : '还差${_goalRemainingText(remaining)}';
    final caption = _goalLabelStyle(c);
    return Semantics(
      container: true,
      label: '每日阅读，今日累计 $clock，目标 $target，完成 $percent，$remainingLabel',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _GoalLabelRow('每日阅读', '01 / DAILY'),
            const SizedBox(height: 18),
            LayoutBuilder(
              builder: (c, box) => Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            clock,
                            key: const ValueKey('stats-daily-duration'),
                            maxLines: 1,
                            style: _goalNumberStyle(c),
                          ),
                          const SizedBox(width: 7),
                          Text(
                            target,
                            key: const ValueKey('stats-daily-target'),
                            maxLines: 1,
                            style: _goalTargetStyle(c),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth * .46),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        percent,
                        key: const ValueKey('stats-daily-percent'),
                        maxLines: 1,
                        style: _goalPercentStyle(c),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            _GoalAnimatedFraction(
              value: fraction,
              builder: (c, value) => SizedBox(
                key: const ValueKey('stats-daily-ticks'),
                height: 38,
                width: double.infinity,
                child: CustomPaint(
                  painter: _GoalTicksPainter(
                    value,
                    _GoalTokens.blue.resolveFrom(c),
                    _GoalTokens.tick.resolveFrom(c),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '今日累计',
                      key: const ValueKey('stats-daily-total'),
                      maxLines: 1,
                      style: caption,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      remainingLabel,
                      key: const ValueKey('stats-daily-remaining'),
                      maxLines: 1,
                      style: caption,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _GoalAnnualSection extends StatelessWidget {
  const _GoalAnnualSection({
    super.key,
    required this.finished,
    required this.goal,
    required this.year,
  });
  final int finished, goal, year;

  static const maxSpines = 10;

  @override
  Widget build(BuildContext c) {
    final target = goal > 0 ? '/ $goal 本' : '/ 未设置';
    final percent = _goalPercent(
      BigInt.from(max(0, finished)),
      BigInt.from(max(0, goal)),
    );
    final fraction = _goalFraction(max(0, finished), goal);
    final spines = goal <= 0 ? 0 : min(goal, maxSpines);
    final caption = _goalLabelStyle(c);
    return Semantics(
      container: true,
      label:
          '年度读完，${max(0, finished)} / ${goal > 0 ? '$goal 本' : '未设置'}，$year年度进度 $percent',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _GoalLabelRow('年度读完', '02 / YEARLY'),
            const SizedBox(height: 18),
            LayoutBuilder(
              builder: (c, box) {
                final shelfWidth = min(146.0, max(104.0, box.maxWidth * .42));
                return Row(
                  children: [
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              '$finished',
                              key: const ValueKey('stats-annual-finished'),
                              maxLines: 1,
                              style: _goalNumberStyle(c),
                            ),
                            const SizedBox(width: 7),
                            Text(
                              target,
                              key: const ValueKey('stats-annual-target'),
                              maxLines: 1,
                              style: _goalTargetStyle(c),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: shelfWidth,
                      height: 40,
                      child: _GoalAnimatedFraction(
                        value: fraction,
                        builder: (c, value) => CustomPaint(
                          key: const ValueKey('stats-annual-shelf'),
                          painter: _GoalShelfPainter(
                            value,
                            spines,
                            _GoalTokens.blue.resolveFrom(c),
                            _GoalTokens.spineFill.resolveFrom(c),
                            _GoalTokens.spineStroke.resolveFrom(c),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '$year年度进度',
                      key: const ValueKey('stats-annual-progress'),
                      maxLines: 1,
                      style: caption,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      percent,
                      key: const ValueKey('stats-annual-percent'),
                      maxLines: 1,
                      style: caption,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _GoalAnimatedFraction(
              value: fraction,
              builder: (c, value) => SizedBox(
                key: const ValueKey('stats-annual-bar'),
                height: 3,
                width: double.infinity,
                child: CustomPaint(
                  painter: _GoalLinearBarPainter(
                    value,
                    _GoalTokens.blue.resolveFrom(c),
                    _GoalTokens.barTrack.resolveFrom(c),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OverviewGoals extends StatelessWidget {
  const _OverviewGoals({
    required this.scope,
    required this.now,
    required this.onEdit,
  });
  final ReadingScope scope;
  final DateTime now;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext c) {
    final todayMs = scope.days[dateKey(now)] ?? 0;
    final daily = (settings['daily'] as int?) ?? 0;
    final annual = (settings['annual'] as int?) ?? 0;
    final finished = scope.annualFinished(now.year);
    return Column(
      key: const ValueKey('stats-goals'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _GoalHeader(onEdit: onEdit),
        const SizedBox(height: 18),
        _GoalDailySection(
          key: const ValueKey('stats-daily-goal'),
          todayMs: todayMs,
          goalMinutes: daily,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 30),
          child: SizedBox(
            height: 1,
            child: ColoredBox(color: _GoalTokens.divider.resolveFrom(c)),
          ),
        ),
        _GoalAnnualSection(
          key: const ValueKey('stats-annual-goal'),
          finished: finished,
          goal: annual,
          year: now.year,
        ),
      ],
    );
  }
}

// Closed civil ranges. Day arithmetic uses calendar components, never adds 24h.
DateTime _statsDateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime _statsBoundDate(DateTime d, DateTime first, DateTime last) =>
    d.isBefore(first)
    ? first
    : d.isAfter(last)
    ? last
    : d;
DateTime _statsMonthDay(int y, int m, int d) =>
    DateTime(y, m, min(d, DateTime(y, m + 1, 0).day));
String _statsDateCaption(DateTime d, int precision) => precision == 2
    ? '${d.year} 年'
    : precision == 1
    ? '${d.year} 年 ${d.month} 月'
    : '${d.year} 年 ${d.month} 月 ${d.day} 日';

// Shared tokens for the history/date bottom sheets. They reuse the existing
