part of 'main.dart';

bool _readerGlassRefracts(BuildContext context) =>
    bookNativeGlassAvailable &&
    !MediaQuery.highContrastOf(context) &&
    !BookGlassTokens.reduceTransparencyOf(context);

/// Pads no layout. A narrow paper-coloured mark, with a feathered edge,
/// prevents a refracted heading from reading as part of a button label or
/// swatch. All gaps between controls still show the actual refracted page.
class _ReaderGlassInkShield extends StatelessWidget {
  const _ReaderGlassInkShield({
    required this.paper,
    required this.child,
    this.dot = false,
  });

  final Color paper;
  final Widget child;
  final bool dot;

  @override
  Widget build(BuildContext context) {
    if (!_readerGlassRefracts(context)) return child;
    return CustomPaint(
      painter: _ReaderGlassInkShieldPainter(paper, dot),
      child: child,
    );
  }
}

class _ReaderGlassInkShieldPainter extends CustomPainter {
  const _ReaderGlassInkShieldPainter(this.paper, this.dot);

  final Color paper;
  final bool dot;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final bounds = Offset.zero & size;
    final area = dot
        ? bounds.inflate(1.1)
        : Rect.fromLTRB(-1.5, -.3, size.width + 1.5, size.height + .3);
    final r = dot ? area.shortestSide / 2 : 2.8;
    canvas.drawRRect(
      RRect.fromRectAndRadius(area, Radius.circular(r)),
      Paint()
        ..color = paper.withValues(alpha: .97)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, .82),
    );
  }

  @override
  bool shouldRepaint(_ReaderGlassInkShieldPainter oldDelegate) =>
      paper != oldDelegate.paper || dot != oldDelegate.dot;
}

enum ReaderGlassRole { controls, footnote, editor }

class ReaderGlassSurface extends StatelessWidget {
  const ReaderGlassSurface({
    super.key,
    required this.dark,
    required this.child,
    required this.radius,
    this.role = ReaderGlassRole.controls,
    this.paper,
  });

  final bool dark;
  final ReaderGlassRole role;
  final Color? paper;
  final Widget child;
  final double radius;

  // Only the edge of the lens is visible on surfaces carrying long text.
  static const _paperInset = 4.0;

  @override
  Widget build(BuildContext context) {
    final high = MediaQuery.highContrastOf(context);
    final refracts = _readerGlassRefracts(context);
    final panel = role != ReaderGlassRole.controls;
    final border = BorderRadius.circular(radius);
    final ink = dark ? const Color(0xffffffff) : const Color(0xff101820);
    final base =
        (paper ?? (dark ? const Color(0xff1b1d20) : const Color(0xfffafafa)))
            .withValues(alpha: 1);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: border,
        boxShadow: [
          BoxShadow(
            color: Color(dark ? 0x38000000 : 0x19000000),
            blurStyle: BlurStyle.outer,
            blurRadius: panel ? 13 : 9,
            offset: Offset(0, panel ? 4 : 2),
          ),
        ],
      ),
      child: ClipRSuperellipse(
        borderRadius: border,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            // The same sbis04 renderer path as the dock. Paint only the
            // backdrop here; never filter interactive foreground widgets.
            Positioned.fill(
              child: IgnorePointer(
                child: refracts
                    ? BookNativeGlass(
                        key: const ValueKey('reader-selection-refraction'),
                        radius: radius,
                        dark: dark,
                        clear: !panel,
                        child: const SizedBox.expand(),
                      )
                    : DecoratedBox(
                        key: const ValueKey('reader-glass-solid'),
                        decoration: BoxDecoration(
                          color: base,
                          borderRadius: border,
                          border: Border.all(
                            color: ink.withValues(
                              alpha: high ? .50 : (dark ? .30 : .18),
                            ),
                            width: .5,
                          ),
                        ),
                      ),
              ),
            ),
            if (panel && refracts)
              Positioned.fill(
                left: _paperInset,
                top: _paperInset,
                right: _paperInset,
                bottom: _paperInset,
                child: IgnorePointer(
                  child: DecoratedBox(
                    key: const ValueKey('reader-glass-content-inset'),
                    decoration: BoxDecoration(
                      color: base,
                      borderRadius: BorderRadius.circular(
                        max(0.0, radius - _paperInset),
                      ),
                    ),
                  ),
                ),
              ),
            // Focus, hit testing, keyboard and text remain independent of
            // both renderer capability and the accessibility fallback.
            child,
          ],
        ),
      ),
    );
  }
}

// Keep the last menu only for the reverse transition. Hit testing and
// accessibility stop immediately, even when the animation is interrupted.
class _MenuMotion extends StatefulWidget {
  const _MenuMotion(this.content);
  final Widget? content;
  @override
  State<_MenuMotion> createState() => _MenuMotionState();
}

class _MenuMotionState extends State<_MenuMotion>
    with SingleTickerProviderStateMixin {
  late final _fade =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 155),
        reverseDuration: const Duration(milliseconds: 105),
      )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed &&
            widget.content == null &&
            mounted) {
          setState(() => _last = null);
        }
      });
  Widget? _last;
  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final closing = widget.content == null;
    if (closing && _last == null) return const SizedBox.shrink();
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (!closing) {
      _last = widget.content;
      if (reduced) {
        _fade.value = 1;
      } else if (!_fade.isForwardOrCompleted) {
        _fade.forward();
      }
    } else if (reduced || _fade.value <= .001 || _fade.isDismissed) {
      _last = null;
      return const SizedBox.shrink();
    } else if (_fade.status != AnimationStatus.reverse) {
      _fade.reverse();
    }
    if (_last == null) return const SizedBox.shrink();
    return IgnorePointer(
      ignoring: closing,
      child: ExcludeSemantics(
        excluding: closing,
        child: FadeTransition(
          opacity: _fade,
          alwaysIncludeSemantics: true,
          child: _last,
        ),
      ),
    );
  }
}
