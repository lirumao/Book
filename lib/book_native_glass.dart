import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';

import 'design_tokens.dart';

/// The exact renderer pinned by sbis04/liquid_glass_demo needs Impeller's
/// image shader filter, not merely FragmentProgram or GLES availability.
bool get bookNativeGlassAvailable => ui.ImageFilter.isShaderFilterSupported;

/// The LiquidGlassLayer / LiquidGlass.inLayer composition is adapted from
/// Souvik Biswas' MIT-licensed Flutter demo. It does not filter its own labels.
/// Settings here are Book-specific, not the demo's deliberately hazy settings.
class BookNativeGlass extends StatelessWidget {
  const BookNativeGlass({
    super.key,
    required this.child,
    required this.radius,
    this.dark = false,
    this.clear = true,
  });

  final Widget child;
  final double radius;
  final bool dark;
  final bool clear;

  @override
  Widget build(BuildContext context) {
    if (!bookNativeGlassAvailable) return child;
    return LiquidGlassLayer(
      settings: LiquidGlassSettings(
        blur: LeafGlassTokens.rendererBlur,
        thickness: clear
            ? LeafGlassTokens.rendererThicknessClear
            : LeafGlassTokens.rendererThicknessPanel,
        refractiveIndex: LeafGlassTokens.rendererRefractiveIndex,
        chromaticAberration: LeafGlassTokens.rendererChromaticAberration,
        ambientStrength: LeafGlassTokens.rendererAmbientStrength,
        lightAngle: .2 * math.pi,
        glassColor: dark
            ? LeafGlassTokens.rendererGlassDark
            : LeafGlassTokens.rendererGlassLight,
      ),
      child: LiquidGlass.inLayer(
        shape: LiquidRoundedSuperellipse(borderRadius: Radius.circular(radius)),
        glassContainsChild: false,
        child: child,
      ),
    );
  }
}
