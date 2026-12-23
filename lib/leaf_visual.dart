part of 'main.dart';

abstract final class LeafSpacing {
  static const xxs = LeafPrimitiveSpacing.xxs;
  static const xs = LeafPrimitiveSpacing.xs;
  static const sm = LeafPrimitiveSpacing.sm;
  static const md = LeafPrimitiveSpacing.md;
  static const gutter = LeafPrimitiveSpacing.gutter;
  static const lg = LeafPrimitiveSpacing.lg;
  static const xl = LeafPrimitiveSpacing.xl;
  static const xxl = LeafPrimitiveSpacing.xxl;
  static const section = LeafPrimitiveSpacing.section;
  static const target = LeafPrimitiveSpacing.target;
}

abstract final class LeafTypography {
  static const heading = TextStyle(
    fontSize: LeafPrimitiveTypography.sizeHeading,
    fontWeight: LeafPrimitiveTypography.weightSemibold,
    letterSpacing: LeafPrimitiveTypography.headingTracking,
  );
  static const sheetTitle = TextStyle(
    fontSize: LeafPrimitiveTypography.sizeSheetTitle,
    fontWeight: LeafPrimitiveTypography.weightSemibold,
  );
  static const action = TextStyle(
    fontSize: LeafPrimitiveTypography.sizeAction,
    fontWeight: LeafPrimitiveTypography.weightMedium,
  );
  static const numbers = LeafPrimitiveTypography.tabularNumbers;
}

abstract final class LeafColors {
  static const accent = LeafSemanticCupertinoColors.accent;
  static const brand = LeafSemanticCupertinoColors.brand;
  static const appSurface = LeafSemanticCupertinoColors.appSurface;
  static const foreground = LeafSemanticCupertinoColors.foreground;
  static const muted = LeafSemanticCupertinoColors.muted;
  static const border = LeafSemanticCupertinoColors.border;
  static const surface = LeafSemanticCupertinoColors.surface;
  static const destructive = LeafSemanticCupertinoColors.destructive;
}

abstract final class LeafRadius {
  static const sheet = LeafPrimitiveRadius.sheet;
  static const floating = LeafPrimitiveRadius.floating;
  static const selection = LeafPrimitiveRadius.selection;
  static const editor = LeafPrimitiveRadius.editor;
}

abstract final class LeafElevation {
  static const shadowLight = LeafPrimitiveElevation.light;
  static const shadowDark = LeafPrimitiveElevation.dark;
}

abstract final class LeafMotion {
  static const pressOpacity = LeafPrimitiveOpacity.press;
  static const floatEnter = LeafPrimitiveMotion.floatEnter;
}

abstract final class LeafIconMetrics {
  static const auxiliary = LeafPrimitiveSize.iconAuxiliary;
  static const inline = LeafPrimitiveSize.iconInline;
  static const toolbar = LeafPrimitiveSize.iconToolbar;
}

enum LeafIconTone {
  inherited,
  primary,
  secondary,
  accent,
  disabled,
  destructive,
  readerInk,
}

enum LeafSymbol {
  statistics('阅读统计', CupertinoIcons.chart_bar_alt_fill),
  search('搜索', CupertinoIcons.search),
  import('导入', CupertinoIcons.plus),
  more('更多', CupertinoIcons.ellipsis_circle),
  bookMore('图书选项', CupertinoIcons.ellipsis),
  collections('集合', CupertinoIcons.square_stack),
  chevron('展开', CupertinoIcons.chevron_right),
  contents('目录', CupertinoIcons.list_bullet),
  annotations('高亮与批注', CupertinoIcons.pencil_ellipsis_rectangle),
  bookmark('书签', CupertinoIcons.bookmark),
  settings('主题与设置', CupertinoIcons.textformat),
  close('关闭', CupertinoIcons.xmark),
  returnToReading('回到阅读处', CupertinoIcons.arrow_uturn_left),
  copy('复制', CupertinoIcons.doc_on_doc),
  underline('下划线', CupertinoIcons.underline),
  goal('阅读目标', CupertinoIcons.scope);

  const LeafSymbol(this.label, this.data);
  final String label;
  final IconData data;
}

class LeafIcon extends StatelessWidget {
  const LeafIcon(
    LeafSymbol symbol, {
    super.key,
    this.size = LeafIconMetrics.toolbar,
    this.tone = LeafIconTone.inherited,
    this.color,
    this.semanticLabel,
  }) : _symbol = symbol,
       _data = null;
  const LeafIcon.fromData(
    IconData data, {
    super.key,
    this.size = LeafIconMetrics.toolbar,
    this.tone = LeafIconTone.inherited,
    this.color,
    this.semanticLabel,
  }) : _symbol = null,
       _data = data;

  final LeafSymbol? _symbol;
  final IconData? _data;
  final double size;
  final LeafIconTone tone;
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final resolved =
        color ??
        switch (tone) {
          LeafIconTone.inherited => null,
          LeafIconTone.primary ||
          LeafIconTone.readerInk => LeafColors.foreground,
          LeafIconTone.secondary => LeafColors.muted,
          LeafIconTone.accent => LeafColors.brand,
          LeafIconTone.disabled => CupertinoColors.tertiaryLabel,
          LeafIconTone.destructive => LeafColors.destructive,
        };
    return Icon(
      _data ?? _symbol!.data,
      size: size,
      color: resolved == null
          ? null
          : CupertinoDynamicColor.maybeResolve(resolved, context),
      semanticLabel: semanticLabel,
    );
  }
}

enum LeafGlyph {
  highlight,
  underline,
  bookmark,
  copy,
  stack,
  search,
  add,
  more,
}

/// Line icons drawn from fixed 24-unit vector paths. The paint color reuses
/// the theme accent so light and dark appearances stay consistent.
class LeafGlyphIcon extends StatelessWidget {
  const LeafGlyphIcon(
    this.glyph, {
    super.key,
    this.size = LeafIconMetrics.toolbar,
    this.color,
    this.semanticLabel,
  });
  final LeafGlyph glyph;
  final double size;
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final ink = color == null
        ? LeafColors.brand.resolveFrom(context)
        : CupertinoDynamicColor.maybeResolve(color, context)!;
    final mark = CustomPaint(
      size: Size.square(size),
      painter: _LeafGlyphPainter(glyph, ink),
    );
    if (semanticLabel == null) return ExcludeSemantics(child: mark);
    return Semantics(
      label: semanticLabel,
      child: ExcludeSemantics(child: mark),
    );
  }
}

class _LeafGlyphPainter extends CustomPainter {
  const _LeafGlyphPainter(this.glyph, this.color);
  final LeafGlyph glyph;
  final Color color;

  static final Map<LeafGlyph, List<Path>> _paths = {
    LeafGlyph.highlight: [
      Path()
        ..moveTo(5, 3.5)
        ..lineTo(19, 3.5),
      Path()
        ..moveTo(5, 20.5)
        ..lineTo(15, 20.5),
      Path()
        ..moveTo(4.5, 8)
        ..lineTo(19.5, 8)
        ..quadraticBezierTo(21, 8, 21, 9.5)
        ..lineTo(21, 14.5)
        ..quadraticBezierTo(21, 16, 19.5, 16)
        ..lineTo(4.5, 16)
        ..quadraticBezierTo(3, 16, 3, 14.5)
        ..lineTo(3, 9.5)
        ..quadraticBezierTo(3, 8, 4.5, 8)
        ..close(),
      Path()
        ..moveTo(7, 12)
        ..lineTo(17, 12),
    ],
    LeafGlyph.underline: [
      Path()
        ..moveTo(6, 3.5)
        ..lineTo(6, 11.5)
        ..cubicTo(6, 19.5, 18, 19.5, 18, 11.5)
        ..lineTo(18, 3.5),
      Path()
        ..moveTo(4, 21)
        ..lineTo(20, 21),
    ],
    LeafGlyph.bookmark: [
      Path()
        ..moveTo(6.5, 3.5)
        ..lineTo(17.5, 3.5)
        ..quadraticBezierTo(19, 3.5, 19, 5)
        ..lineTo(19, 21)
        ..lineTo(12, 16)
        ..lineTo(5, 21)
        ..lineTo(5, 5)
        ..quadraticBezierTo(5, 3.5, 6.5, 3.5)
        ..close(),
    ],
    LeafGlyph.copy: [
      Path()
        ..moveTo(7.5, 16.5)
        ..lineTo(5, 16.5)
        ..quadraticBezierTo(3, 16.5, 3, 14.5)
        ..lineTo(3, 5)
        ..quadraticBezierTo(3, 3, 5, 3)
        ..lineTo(14.5, 3)
        ..quadraticBezierTo(16.5, 3, 16.5, 5)
        ..lineTo(16.5, 7.5),
      Path()
        ..moveTo(9.5, 7.5)
        ..lineTo(19, 7.5)
        ..quadraticBezierTo(21, 7.5, 21, 9.5)
        ..lineTo(21, 19)
        ..quadraticBezierTo(21, 21, 19, 21)
        ..lineTo(9.5, 21)
        ..quadraticBezierTo(7.5, 21, 7.5, 19)
        ..lineTo(7.5, 9.5)
        ..quadraticBezierTo(7.5, 7.5, 9.5, 7.5)
        ..close(),
    ],
    LeafGlyph.stack: [
      Path()
        ..moveTo(8.5, 2.9)
        ..lineTo(15.5, 2.9),
      Path()
        ..moveTo(6.5, 5.8)
        ..lineTo(17.5, 5.8),
      Path()
        ..moveTo(6.9, 8.8)
        ..lineTo(17.1, 8.8)
        ..cubicTo(18.48, 8.8, 19.6, 9.92, 19.6, 11.3)
        ..lineTo(19.6, 18.1)
        ..cubicTo(19.6, 19.48, 18.48, 20.6, 17.1, 20.6)
        ..lineTo(6.9, 20.6)
        ..cubicTo(5.52, 20.6, 4.4, 19.48, 4.4, 18.1)
        ..lineTo(4.4, 11.3)
        ..cubicTo(4.4, 9.92, 5.52, 8.8, 6.9, 8.8)
        ..close(),
    ],
    LeafGlyph.search: [
      Path()
        ..moveTo(15.28, 15.28)
        ..lineTo(20.6, 20.6),
    ],
    LeafGlyph.add: [
      Path()
        ..moveTo(12, 3.8)
        ..lineTo(12, 20.2),
      Path()
        ..moveTo(3.8, 12)
        ..lineTo(20.2, 12),
    ],
    LeafGlyph.more: [],
  };

  static double _strokeWidth(LeafGlyph glyph) => switch (glyph) {
    LeafGlyph.underline => 1.8,
    LeafGlyph.stack => 1.5,
    LeafGlyph.search => 1.75,
    LeafGlyph.add => 2.2,
    LeafGlyph.more => 1.55,
    LeafGlyph.highlight || LeafGlyph.bookmark || LeafGlyph.copy => 1.65,
  };

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final scale = min(size.width, size.height) / 24;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = _strokeWidth(glyph)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.save();
    canvas.translate(
      (size.width - 24 * scale) / 2,
      (size.height - 24 * scale) / 2,
    );
    canvas.scale(scale);
    for (final path in _paths[glyph]!) {
      canvas.drawPath(path, stroke);
    }
    if (glyph == LeafGlyph.search) {
      canvas.drawCircle(const Offset(10.4, 10.4), 6.9, stroke);
    } else if (glyph == LeafGlyph.more) {
      canvas.drawCircle(const Offset(12, 12), 8.65, stroke);
      final dot = Paint()
        ..color = color
        ..style = PaintingStyle.fill;
      for (final x in const [7.9, 12.0, 16.1]) {
        canvas.drawCircle(Offset(x, 12), 1, dot);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LeafGlyphPainter old) =>
      old.glyph != glyph || old.color != color;
}

/// Line-style calendar with a day grid, matching the Cupertino toolbar glyph
/// weight. Used where a calendar action needs a quieter mark than a text button.
class LeafCalendarDaysIcon extends StatelessWidget {
  const LeafCalendarDaysIcon({
    super.key,
    this.size = LeafIconMetrics.toolbar,
    this.color,
    this.semanticLabel,
  });
  final double size;
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final ink = color == null
        ? LeafColors.brand.resolveFrom(context)
        : CupertinoDynamicColor.maybeResolve(color, context)!;
    final mark = CustomPaint(
      size: Size.square(size),
      painter: _CalendarDaysPainter(ink),
    );
    if (semanticLabel == null) return ExcludeSemantics(child: mark);
    return Semantics(
      label: semanticLabel,
      child: ExcludeSemantics(child: mark),
    );
  }
}

class _CalendarDaysPainter extends CustomPainter {
  const _CalendarDaysPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawRRect(
      RRect.fromLTRBR(
        3.2 * s,
        5.0 * s,
        20.8 * s,
        20.8 * s,
        Radius.circular(2.6 * s),
      ),
      stroke,
    );
    canvas.drawLine(Offset(3.2 * s, 9.6 * s), Offset(20.8 * s, 9.6 * s), stroke);
    for (final x in [8.2, 15.8]) {
      canvas.drawLine(Offset(x * s, 2.8 * s), Offset(x * s, 6.4 * s), stroke);
    }
    final dot = Paint()..color = color;
    for (final y in [13.2, 17.2]) {
      for (final x in [7.6, 12.0, 16.4]) {
        canvas.drawCircle(Offset(x * s, y * s), 1.05 * s, dot);
      }
    }
  }

  @override
  bool shouldRepaint(_CalendarDaysPainter old) => old.color != color;
}

ShapeDecoration _panelSurface(BuildContext context) => ShapeDecoration(
  color: LeafColors.surface.resolveFrom(context),
  shape: const RoundedSuperellipseBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(LeafRadius.sheet)),
  ),
);

Future<T?> _bookPanel<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) async {
  leafSound.play(Cue.open, const SoundPlayOptions(emphasis: Emphasis.subtle));
  leafHaptics.play(LeafHapticIntent.menuOpen);
  final result = await showCupertinoModalPopup<T>(
    context: context,
    barrierColor: CupertinoTheme.brightnessOf(context) == Brightness.dark
        ? LeafPrimitiveElevation.panelBarrierDark
        : LeafPrimitiveElevation.panelBarrierLight,
    builder: (ctx) => _PanelDrag(child: builder(ctx)),
  );
  if (result == null) {
    leafSound.play(Cue.close, const SoundPlayOptions(emphasis: Emphasis.subtle));
  }
  return result;
}

// Nested lists win vertical drags in their viewports. Drag the header or
// non-scrollable margins to dismiss without taking over list physics.
class _PanelDrag extends StatefulWidget {
  const _PanelDrag({required this.child});
  final Widget child;
  @override
  State<_PanelDrag> createState() => _PanelDragState();
}

class _PanelDragState extends State<_PanelDrag>
    with SingleTickerProviderStateMixin {
  late final _dy = AnimationController.unbounded(vsync: this);

  @override
  void dispose() {
    _dy.dispose();
    super.dispose();
  }

  void _restore(double velocity) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _dy.value = 0;
      return;
    }
    _dy.animateWith(
      SpringSimulation(
        LeafMotionTokens.panelRestore,
        _dy.value,
        0,
        velocity,
        snapToEnd: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _dy,
    child: GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragStart: (_) => _dy.stop(),
      onVerticalDragUpdate: (d) => _dy.value = max(0.0, _dy.value + d.delta.dy),
      onVerticalDragCancel: () => _restore(0),
      onVerticalDragEnd: (d) {
        final speed = d.primaryVelocity ?? 0;
        if (_dy.value > 12 &&
            _dy.value + speed * .12 >
                min(148.0, (context.size?.height ?? 600) * .24)) {
          if (ModalRoute.of(context)?.isCurrent == true)
            Navigator.of(context).pop();
        } else {
          _restore(speed);
        }
      },
      child: widget.child,
    ),
    builder: (_, child) => Transform.translate(
      offset: Offset(0, max(0.0, _dy.value)),
      child: child,
    ),
  );
}
