import 'package:flutter/cupertino.dart';

import 'book_glass_tokens.dart';
import 'design_tokens.dart';
import 'dock_glass.dart';

class BookDock extends StatelessWidget {
  const BookDock({
    super.key,
    required this.backdrop,
    required this.index,
    required this.onChanged,
  }) : assert(index >= 0 && index < 3);

  final GlobalKey backdrop;
  final int index;
  final ValueChanged<int> onChanged;
  static const _labels = ['书库', '统计', '收藏'];

  @override
  Widget build(BuildContext context) {
    final dark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
    final high = BookGlassTokens.highContrastOf(context);
    final active = dark
        ? LeafSemanticTokens.dark.dockActive
        : LeafSemanticTokens.light.dockActive;
    final idle = dark
        ? (high ? CupertinoColors.white : LeafSemanticTokens.dark.dockIdle)
        : (high ? CupertinoColors.black : LeafSemanticTokens.light.dockIdle);
    final reduceMotion = BookGlassTokens.reduceMotionOf(context);
    return DockGlass(
      backdrop: backdrop,
      position: index.toDouble(),
      child: SizedBox(
        height: LeafNavigationTokens.dockHeight,
        child: Row(
          textDirection: TextDirection.ltr,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (int i = 0; i < _labels.length; i++)
              Expanded(
                child: Builder(
                  builder: (tabContext) => _tab(
                    i,
                    i == index
                        ? active
                        : DockGlass.unselectedInkOf(tabContext, i, idle, high),
                    reduceMotion,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _tab(int i, Color ink, bool reduceMotion) {
    final selected = i == index;
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: _DockPressScale(
        reduced: reduceMotion,
        child: CupertinoButton(
          key: ValueKey('dock-$i'),
          padding: EdgeInsets.zero,
          pressedOpacity: 1,
          onPressed: () {
            if (selected) return;
            onChanged(i);
          },
          child: Center(
            child: Semantics(
              label: _labels[i],
              child: CustomPaint(
                size: const Size.square(LeafNavigationTokens.dockIconSize),
                painter: _DockMark(i, ink),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Press feedback is independent of which tab is selected.
class _DockPressScale extends StatefulWidget {
  const _DockPressScale({required this.reduced, required this.child});
  final bool reduced;
  final Widget child;
  @override
  State<_DockPressScale> createState() => _DockPressScaleState();
}

class _DockPressScaleState extends State<_DockPressScale> {
  bool down = false;
  void mark(bool value) {
    if (!mounted || value == down) return;
    setState(() => down = value);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => mark(true),
    onPointerUp: (_) => mark(false),
    onPointerCancel: (_) => mark(false),
    child: AnimatedScale(
      duration: widget.reduced ? Duration.zero : BookGlassTokens.pressDuration,
      curve: Curves.easeOut,
      scale: !widget.reduced && down ? BookGlassTokens.pressScale : 1,
      child: widget.child,
    ),
  );
}

class _DockMark extends CustomPainter {
  const _DockMark(this.index, this.color);
  final int index;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = LeafPrimitiveStroke.dockMark;
    switch (index) {
      case 0:
        for (final x in [3.5, 9.5]) {
          canvas.drawRRect(
            RRect.fromLTRBR(x, 3.8, x + 3.5, 20.2, const Radius.circular(1.1)),
            pen,
          );
        }
        canvas.save();
        canvas.translate(18, 13);
        canvas.rotate(-.26);
        canvas.drawRRect(
          RRect.fromLTRBR(-1.8, -7, 1.8, 7, const Radius.circular(1.1)),
          pen,
        );
        canvas.restore();
      case 1:
        pen.strokeWidth += 1.05;
        for (int i = 0; i < 3; i++) {
          final x = 5.0 + 7 * i;
          final y = const [13.0, 5.0, 9.0][i];
          canvas.drawLine(Offset(x, y), Offset(x, 19.5), pen);
        }
      case 2:
        final path = Path()
          ..moveTo(5, 6)
          ..quadraticBezierTo(5, 3, 8, 3)
          ..lineTo(16, 3)
          ..quadraticBezierTo(19, 3, 19, 6)
          ..lineTo(19, 19.8)
          ..quadraticBezierTo(19, 21.6, 17.5, 20.6)
          ..lineTo(12, 17)
          ..lineTo(6.5, 20.6)
          ..quadraticBezierTo(5, 21.6, 5, 19.8)
          ..close();
        canvas.drawPath(path, pen);
    }
  }

  @override
  bool shouldRepaint(_DockMark old) => old.index != index || old.color != color;
}
