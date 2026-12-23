import 'package:flutter/widgets.dart';

import 'design_tokens.dart';

/// Shared accessibility policy and logical geometry for Book's glass.
/// The native path uses the renderer pinned by sbis04/liquid_glass_demo.
/// Optical values below are Book's compatibility-path tuning, aliased to
/// [LeafGlassTokens] so the design-token source stays single.
abstract final class BookGlassTokens {
  static const double centerBlur = LeafGlassTokens.centerBlur;
  static const double edgeWidth = LeafGlassTokens.edgeWidth;
  static const double edgeRefraction = LeafGlassTokens.edgeRefraction;
  static const double clearCoat = LeafGlassTokens.clearCoat;
  static const double selectionTint = LeafGlassTokens.selectionTint;
  static const double panelCoat = LeafGlassTokens.panelCoat;
  // Visual dimensions in logical pixels, independent of the renderer.
  static const double floatingRadius = LeafGlassTokens.floatingRadius;
  static const double menuRadius = LeafGlassTokens.menuRadius;
  static const double visualControlHeight =
      LeafGlassTokens.visualControlHeight;
  // Android touch-target geometry is not the macOS visual height.
  static const double minimumHitExtent = LeafGlassTokens.minimumHitExtent;
  static const Duration pressDuration = LeafGlassTokens.pressDuration;
  static const double pressScale = LeafGlassTokens.pressScale;
  static const Cubic disclosureCurve = LeafGlassTokens.disclosureCurve;
  static const Duration standardMotion = LeafGlassTokens.standardMotion;
  static const Duration emphasizedMotion = LeafGlassTokens.emphasizedMotion;

  // The Android "Remove animations" setting maps to disableAnimations.
  static bool reduceMotionOf(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context);
  static bool highContrastOf(BuildContext context) =>
      MediaQuery.highContrastOf(context);

  // Flutter's Android MediaQuery exposes motion and contrast, but does not
  // expose a system reduce-transparency flag. This is an explicit Book choice.
  static bool reduceTransparencyOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<BookGlassPreferences>()
          ?.reduceTransparency ??
      false;
}

/// A single preference above the Navigator also reaches new routes/overlays.
/// It never reads, mutates or caches the library/reader document state.
class BookGlassPreferences extends InheritedWidget {
  const BookGlassPreferences({
    super.key,
    required this.reduceTransparency,
    required super.child,
  });
  final bool reduceTransparency;

  @override
  bool updateShouldNotify(BookGlassPreferences oldWidget) =>
      reduceTransparency != oldWidget.reduceTransparency;
}
