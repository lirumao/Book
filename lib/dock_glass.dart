import 'dart:async' show Timer;
import 'dart:math' show pow;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';

import 'book_glass_tokens.dart';
import 'book_native_glass.dart';
import 'design_tokens.dart';

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

/// The material is a sibling of this boundary, never part of its texture.
class DockBackdrop extends StatelessWidget {
  const DockBackdrop({super.key, required this.child});
  final Widget child;

  // Lazy lists isolate individual rows. A decoded cover can repaint a row
  // without repainting its surrounding boundary or moving the viewport.
  static Widget onImage(
    BuildContext context,
    Widget child,
    int? frame,
    bool sync,
  ) {
    if (!sync && frame == 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted)
          context
              .findAncestorRenderObjectOfType<_Surface>()
              ?.invalidated
              ?.call();
      });
    }
    return child;
  }

  @override
  Widget build(BuildContext context) => _Source(
    child: Builder(
      builder: (inner) => NotificationListener<ScrollNotification>(
        onNotification: (_) {
          inner.findAncestorRenderObjectOfType<_Surface>()?.invalidated?.call();
          return false;
        },
        child: child,
      ),
    ),
  );
}

class _Source extends RepaintBoundary {
  const _Source({required super.child});
  @override
  RenderRepaintBoundary createRenderObject(BuildContext context) => _Surface();
}

class _Surface extends RenderRepaintBoundary {
  VoidCallback? invalidated;
  OffsetLayer? get pixels => layer as OffsetLayer?;
  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    invalidated?.call();
  }
}

class DockGlass extends StatelessWidget {
  const DockGlass({
    super.key,
    required this.backdrop,
    required this.child,
    required this.position,
  });

  final GlobalKey backdrop;
  final Widget child;

  /// Current tab location for the existing inspection and navigation tests.
  /// The glass itself is not dependent on selection.
  final double position;

  static Color unselectedInkOf(
    BuildContext context,
    int tab,
    Color fallback,
    bool high,
  ) {
    final lightInk = context
        .dependOnInheritedWidgetOfExactType<_DockInk>()
        ?.whiteInk[tab];
    if (lightInk == null) return fallback;
    return lightInk
        ? (high ? CupertinoColors.white : LeafSemanticTokens.dark.dockIdle)
        : (high ? CupertinoColors.black : LeafSemanticTokens.light.dockIdle);
  }

  @override
  Widget build(BuildContext context) {
    final dark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
    final solid = BookGlassTokens.reduceTransparencyOf(context);
    final Widget content;
    if (solid) {
      // Only the user's explicit accessibility preference can make it solid.
      content = ClipRRect(
        borderRadius: BorderRadius.circular(LeafNavigationTokens.dockSolidRadius),
        child: ColoredBox(
          color: dark
              ? LeafSemanticTokens.dark.glassSolid
              : LeafSemanticTokens.light.glassSolid,
          child: child,
        ),
      );
    } else {
      content = _SampledGlass(
        backdrop: backdrop,
        dark: dark,
        native: bookNativeGlassAvailable,
        child: child,
      );
    }
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(LeafNavigationTokens.dockSolidRadius),
          boxShadow: [
            BoxShadow(
              color: dark
                  ? LeafNavigationTokens.dockShadowDark
                  : LeafNavigationTokens.dockShadowLight,
              blurRadius: LeafNavigationTokens.dockShadowBlur,
              offset: LeafNavigationTokens.dockShadowOffset,
              blurStyle: BlurStyle.outer,
            ),
          ],
        ),
        child: content,
      ),
    );
  }
}

/// Each unselected item has a single foreground colour. In native glass
/// mode, a 1/8-scale strip is sampled only after a backdrop invalidation,
/// at most once per 150ms, and never used as a rendered layer or retained.
class _SampledGlass extends StatefulWidget {
  const _SampledGlass({
    required this.backdrop,
    required this.dark,
    required this.native,
    required this.child,
  });
  final GlobalKey backdrop;
  final Widget child;
  final bool dark;
  final bool native;

  @override
  State<_SampledGlass> createState() => _SampledGlassState();
}

class _DockInk extends InheritedWidget {
  const _DockInk({required this.whiteInk, required super.child});
  final List<bool?> whiteInk;
  @override
  bool updateShouldNotify(_DockInk old) => whiteInk != old.whiteInk;
}

class _SampledGlassState extends State<_SampledGlass> {
  static Future<ui.FragmentProgram>? _program;
  _Surface? _surface;
  ui.Image? _image;
  ui.FragmentShader? _shader;
  Size? _sampledSize;
  bool _queued = false, _busy = false, _dirty = true, _failed = false;
  final Stopwatch _clock = Stopwatch()..start();
  Timer? _delay;
  Duration? _lastCapture, _lastTone;
  List<bool?> _whiteInk = const [null, null, null];

  @override
  void dispose() {
    _surface?.invalidated = null;
    _delay?.cancel();
    _shader?.dispose();
    _image?.dispose();
    super.dispose();
  }

  void _invalidate() {
    _dirty = true;
    _queue();
  }

  void _queue() {
    if (_queued || _busy || _failed || _delay != null || !mounted) return;
    final now = _clock.elapsed;
    final previous = _lastCapture;
    final interval = widget.native
        ? LeafNavigationTokens.dockSampleIntervalNative
        : LeafNavigationTokens.dockSampleIntervalFallback;
    if (previous != null && now - previous < interval) {
      _delay = Timer(interval - (now - previous), () {
        _delay = null;
        _queue();
      });
      return;
    }
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback(_capture);
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  Future<void> _capture(Duration now) async {
    _queued = false;
    if (!mounted) return;
    final source = widget.backdrop.currentContext?.findRenderObject();
    final box = context.findRenderObject();
    if (source is! _Surface ||
        !source.attached ||
        box is! RenderBox ||
        !box.attached ||
        !box.hasSize ||
        box.size.isEmpty)
      return;
    if (_surface != source) {
      _surface?.invalidated = null;
      _surface = source;
      source.invalidated = _invalidate;
    }
    final layer = source.pixels;
    if (layer == null || !layer.attached) return;
    final when = _clock.elapsed;
    _lastCapture = when;
    _busy = true;
    _dirty = false;
    final rect =
        source.globalToLocal(box.localToGlobal(Offset.zero)) & box.size;
    ui.Image? next;
    try {
      final native = widget.native;
      next = await layer.toImage(rect, pixelRatio: native ? .125 : 1);
      if (!mounted || native != widget.native) return;

      // Reuse the compatibility texture on fallback, but analyse at most
      // once every 150ms even if that texture is refreshed more often.
      final lastTone = _lastTone;
      if (lastTone == null ||
          when - lastTone >= const Duration(milliseconds: 150)) {
        _lastTone = when;
        final changed = await _resolveInk(next);
        if (!mounted || native != widget.native) return;
        if (native && changed) setState(() {});
      }
      _sampledSize = rect.size;
      if (native) return;
      final p = await (_program ??= ui.FragmentProgram.fromAsset(
        'shaders/dock.frag',
      ));
      if (!mounted) return;
      final shader = _shader ??= p.fragmentShader();
      shader.setImageSampler(0, next, filterQuality: FilterQuality.low);
      _image?.dispose();
      _image = next;
      next = null;
      setState(() {});
    } catch (error) {
      _failed = true;
      debugPrint('Dock fallback: $error');
    } finally {
      next?.dispose();
      _busy = false;
      if (_dirty) _queue();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sampledSize = null;
    _invalidate();
  }

  @override
  void didUpdateWidget(_SampledGlass old) {
    super.didUpdateWidget(old);
    if (widget.backdrop != old.backdrop ||
        widget.dark != old.dark ||
        widget.native != old.native) {
      _sampledSize = null;
      _invalidate();
    }
  }

  Future<bool> _resolveInk(ui.Image image) async {
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (!mounted || data == null) return false;
    final w = image.width, h = image.height;
    final tones = List<bool?>.of(_whiteInk);
    final old = _whiteInk;
    var changed = false;
    final fill = widget.dark ? .07 : 1.0;
    for (int i = 0; i < 3; i++) {
      final center = (w * (i + .5) / 3).floor();
      final radius = (w * .047).ceil().clamp(1, w).toInt();
      final left = (center - radius).clamp(0, w - 1).toInt();
      final right = (center + radius).clamp(0, w - 1).toInt();
      final top = (h * .23).floor();
      final bottom = (h * .77).ceil().clamp(top + 1, h).toInt();
      var sum = 0.0, count = 0;
      final step = w > 60 ? 4 : 1;
      for (int y = top; y < bottom; y += step) {
        for (int x = left; x <= right; x += step) {
          final offset = 4 * (y * w + x);
          final a = data.getUint8(offset + 3) / 255;
          double channel(int n) =>
              _linear(data.getUint8(offset + n) / 255 + (1 - a) * fill);
          sum += .2126 * channel(0) + .7152 * channel(1) + .0722 * channel(2);
          count++;
        }
      }
      // Hysteresis prevents flickering between white and black due to a
      // few letters crossing the underlying region during a slow scroll.
      final threshold = old[i] == true
          ? .207
          : old[i] == false
          ? .154
          : .18;
      tones[i] = sum / count < threshold;
      changed = changed || old[i] != tones[i];
    }
    if (changed) _whiteInk = tones;
    return changed;
  }

  static double _linear(double c) =>
      c < .04045 ? c / 12.92 : pow((c + .055) / 1.055, 2.4).toDouble();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, limits) {
      final matched =
          _sampledSize != null &&
          (_sampledSize!.width - limits.maxWidth).abs() < .5;
      if (!matched) _queue();
      final ink = _DockInk(whiteInk: _whiteInk, child: widget.child);
      if (widget.native) {
        return BookNativeGlass(radius: 40, dark: widget.dark, child: ink);
      }
      if (!matched || _shader == null) return ink;
      return ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: CustomPaint(
          painter: _Optics(_shader!, _image, widget.dark),
          child: ink,
        ),
      );
    },
  );
}

class _Optics extends CustomPainter {
  const _Optics(this.shader, this.image, this.dark);
  final ui.FragmentShader shader;
  final ui.Image? image;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, dark ? 1 : 0)
      ..setFloat(3, BookGlassTokens.edgeWidth)
      ..setFloat(4, BookGlassTokens.edgeRefraction);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_Optics old) =>
      shader != old.shader || image != old.image || dark != old.dark;
}
