import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show ThemeExtension;
import 'package:haptic_feedback/haptic_feedback.dart'
    show HapticsType, HapticsUsage;
import 'package:vibration/vibration_presets.dart' show VibrationPreset;

// Book Design Tokens.
//
// Three layers, all values audited from the existing widgets and paint code:
//   1. LeafPrimitive*  — raw palette, scale, motion and material values.
//   2. LeafSemantic*   — light/dark roles and reader paper themes.
//   3. Component tokens — reader, shelf, navigation, highlight and bookmark.
//
// Runtime code keeps using LeafColors/LeafSpacing/... in leaf_visual.dart;
// those classes are aliases over this file. See docs/DESIGN_SYSTEM.md for
// component-specific palettes and painting rules.

// ---------------------------------------------------------------------------
// 1. Primitive tokens
// ---------------------------------------------------------------------------

abstract final class LeafPrimitiveColors {
  static const white = Color(0xffffffff);
  static const black = Color(0xff000000);

  // App brand and editorial neutrals.
  static const brand = Color(0xff3161ad);
  static const cobalt = Color(0xff2451c6);
  static const cobaltDark = Color(0xff83a2ff);
  static const darkSurface = Color(0xff151517);
  static const darkSheet = Color(0xff232326);
  static const darkAccent = Color(0xffa6caff);
  static const darkText = Color(0xffe8e8ec);
  static const lightSecondary = Color(0xff64646a);
  static const darkSecondary = Color(0xffb4b4bd);

  // Editorial stats neutrals.
  static const dividerLight = Color(0xffeeeeee);
  static const dividerDark = Color(0x1fffffff);
  static const trackLight = Color(0xfff1f1f3);
  static const trackDark = Color(0xff2a2b31);
  static const historyAccentLight = Color(0xff2855ac);
  static const historyAccentDark = Color(0xff3d61b5);
  static const historyTextSecondaryDark = Color(0xff9da0a9);
  static const historyTextTertiaryLight = Color(0xff90959d);
  static const historyTextTertiaryDark = Color(0xff7e828c);
  static const historyErrorLight = Color(0xffb34c42);
  static const historyErrorDark = Color(0xffe08a80);
  static const segmentedBackgroundLight = Color(0xfff2f3f5);
  static const segmentedBackgroundDark = Color(0xff2a2a2e);
  static const segmentedActiveLight = Color(0xffffffff);
  static const segmentedActiveDark = Color(0xff4a4a50);

  // System-ish status colors that had literal values in widgets.
  static const systemRedLight = Color(0xffff3b30);
  static const systemRedDark = Color(0xffff453a);
  static const glassSolidLight = Color(0xffffffff);
  static const glassSolidDark = Color(0xff17191d);
  static const dockIdleLight = Color(0xff22242b);
  static const dockIdleDark = Color(0xffdedee3);

  // Reader papers (indices are persisted data; order must never change).
  static const paperWhite = Color(0xffffffff);
  static const paperParchment = Color(0xfff7edd7);
  static const paperGreen = Color(0xffe4e8df);
  static const paperCharcoal = Color(0xff343435);
  static const paperNight = Color(0xff151516);
  static const paperGray = Color(0xffefeff4);
  static const List<Color> papers = [
    paperWhite,
    paperParchment,
    paperGreen,
    paperCharcoal,
    paperNight,
    paperGray,
  ];

  static const bodyInkWhite = Color(0xff000000);
  static const bodyInkDarkPaper = Color(0xffe2e0dc);
  static const bodyInkLightPaper = Color(0xff242321);
  static const whiteFolioInk = Color(0xff737377);

  // Highlight inks and markers (indices are persisted data; order fixed).
  static const inkGold = Color(0xffbea413);
  static const inkGreen = Color(0xff559849);
  static const inkBlue = Color(0xff6189d7);
  static const inkPink = Color(0xffba627c);
  static const inkPurple = Color(0xff936bcd);
  static const List<Color> inks = [
    inkGold,
    inkGreen,
    inkBlue,
    inkPink,
    inkPurple,
  ];
  static const markerYellow = Color(0xffffdc00);
  static const markerGreen = Color(0xff83df76);
  static const markerBlue = Color(0xff96b8f9);
  static const markerPink = Color(0xfff19fb4);
  static const markerPurple = Color(0xffcaacff);
  static const List<Color> lightMarkers = [
    markerYellow,
    markerGreen,
    markerBlue,
    markerPink,
    markerPurple,
  ];
  static const dotGold = Color(0xffead158);
  static const dotGreen = Color(0xffa7da8b);
  static const dotBlue = Color(0xff9cb8f9);
  static const dotPink = Color(0xfff19fb4);
  static const dotPurple = Color(0xffc1b0f6);
  static const List<Color> paletteDots = [
    dotGold,
    dotGreen,
    dotBlue,
    dotPink,
    dotPurple,
  ];

  // Reader selection and annotations.
  static const selectionBlue = Color(0xff3b86f7);
  static const selectionBlueDark = Color(0xff8abaff);
  static const selectionWash = Color(0x331e82f5);
  static const selectionWashDark = Color(0x5586b7ff);
  static const readerUnderline = Color(0xffff3b30);
  static const readerUnderlineDark = Color(0xffff736c);
  static const readerLinkDark = Color(0xff9dbdf2);

  // Stats heat maps. First entry is the empty cell.
  static const List<Color> statsHeatLight = [
    Color(0),
    Color(0xffeff3ff),
    Color(0xffd6e2ff),
    Color(0xffa7bff3),
    Color(0xff315fbd),
  ];
  static const List<Color> statsHeatDark = [
    Color(0),
    Color(0xff1e2b43),
    Color(0xff2b4063),
    Color(0xff436596),
    Color(0xff9abaff),
  ];
}

abstract final class LeafPrimitiveSpacing {
  static const xxs = 4.0;
  static const xs = 8.0;
  static const sm = 12.0;
  static const md = 16.0;
  static const gutter = 22.0;
  static const lg = 24.0;
  static const xl = 32.0;
  static const xxl = 40.0;
  static const section = 48.0;
  static const target = 44.0;
}

abstract final class LeafPrimitiveRadius {
  static const sheet = 30.0;
  static const floating = 22.0;
  static const selection = 23.0;
  static const menu = 24.0;
  static const editor = 25.0;
  static const pill = 999.0;
  static const cover = 3.0;
  static const highlight = 4.2;
}

abstract final class LeafPrimitiveSize {
  static const iconAuxiliary = 14.0;
  static const iconInline = 19.0;
  static const iconToolbar = 22.0;
  static const minimumHit = 48.0;
  static const visualControlHeight = 44.0;
  static const dockHeight = 56.0;
  static const dockIcon = 24.0;
  static const dockMaxWidth = 320.0;
  static const dockInset = 16.0;
  static const dockBottom = 12.0;
}

abstract final class LeafPrimitiveTypography {
  static const sizeAction = 14.5;
  static const sizeSheetTitle = 20.0;
  static const sizeHeading = 28.0;
  static const weightMedium = FontWeight.w500;
  static const weightSemibold = FontWeight.w600;
  static const headingTracking = -.4;
  static const List<FontFeature> tabularNumbers = [
    FontFeature.tabularFigures(),
  ];
}

abstract final class LeafPrimitiveMotion {
  static const pressDuration = Duration(milliseconds: 90);
  static const floatEnter = Duration(milliseconds: 160);
  static const standard = Duration(milliseconds: 240);
  static const emphasized = Duration(milliseconds: 380);
  static const menuEnter = Duration(milliseconds: 155);
  static const menuExit = Duration(milliseconds: 105);
  static const ink = Duration(milliseconds: 360);
  static const quick = Duration(milliseconds: 150);
  static const picker = Duration(milliseconds: 180);
  static const importDone = Duration(milliseconds: 260);
  static const importLoop = Duration(milliseconds: 1150);
  static const importHold = Duration(milliseconds: 1500);
  static const chromeRestore = Duration(milliseconds: 1050);

  static const Curve easeOut = Curves.easeOut;
  static const Curve easeOutCubic = Curves.easeOutCubic;
  static const Curve easeInCubic = Curves.easeInCubic;
  static const Cubic disclosure = Cubic(.22, 1, .36, 1);

  static const SpringDescription panelRestore = SpringDescription(
    mass: 1,
    stiffness: 360,
    damping: 38,
  );
  static const SpringDescription bookmarkPull = SpringDescription(
    mass: 1,
    stiffness: 415,
    damping: 40,
  );
  static const SpringDescription calendar = SpringDescription(
    mass: 1,
    stiffness: 205,
    damping: 29,
  );
}

abstract final class LeafPrimitiveOpacity {
  static const press = .62;
  static const pressScale = .985;
  static const disabled = .4;
  static const glassClearCoat = .025;
  static const glassSelectionTint = .07;
  static const glassPanelCoat = .12;
}

abstract final class LeafPrimitiveStroke {
  static const dockMark = 1.65;
}

abstract final class LeafPrimitiveElevation {
  static const light = Color(0x27000000);
  static const dark = Color(0x69000000);
  static const panelBarrierLight = Color(0x30101824);
  static const panelBarrierDark = Color(0x66000000);
  static const dockShadowLight = Color(0x160c1c31);
  static const dockShadowDark = Color(0x35000000);
}

abstract final class LeafPrimitiveMaterial {
  // Shared accessibility/geometry policy (see BookGlassTokens).
  static const centerBlur = 0.0;
  static const edgeWidth = 3.0;
  static const edgeRefraction = 1.75;
  static const clearCoat = LeafPrimitiveOpacity.glassClearCoat;
  static const selectionTint = LeafPrimitiveOpacity.glassSelectionTint;
  static const panelCoat = LeafPrimitiveOpacity.glassPanelCoat;

  // Native liquid glass renderer settings (book_native_glass.dart).
  static const rendererBlur = 0.0;
  static const rendererThicknessClear = 7.0;
  static const rendererThicknessPanel = 5.0;
  static const rendererRefractiveIndex = 1.30;
  static const rendererChromaticAberration = .002;
  static const rendererAmbientStrength = .04;
  static const rendererLightAngle = .2 * 3.141592653589793;
  static const rendererGlassLight = Color(0x07ffffff);
  static const rendererGlassDark = Color(0x080b101a);

  static const dockSolidRadius = LeafPrimitiveRadius.pill;
  static const dockShadowBlur = 10.0;
  static const dockShadowOffset = Offset(0, 3);
  static const dockSampleIntervalNative = Duration(milliseconds: 150);
  static const dockSampleIntervalFallback = Duration(milliseconds: 32);
}

// ---------------------------------------------------------------------------
// 2. Semantic tokens
// ---------------------------------------------------------------------------

/// Platform-adaptive Cupertino roles kept dynamic so system appearance changes
/// resolve through `CupertinoDynamicColor.resolveFrom(context)`.
abstract final class LeafSemanticCupertinoColors {
  static const accent = LeafPrimitiveColors.brand;
  static const brand = CupertinoDynamicColor.withBrightness(
    color: accent,
    darkColor: LeafPrimitiveColors.darkAccent,
  );
  static const appSurface = CupertinoDynamicColor.withBrightness(
    color: LeafPrimitiveColors.white,
    darkColor: LeafPrimitiveColors.darkSurface,
  );
  static const surface = CupertinoDynamicColor.withBrightness(
    color: LeafPrimitiveColors.white,
    darkColor: LeafPrimitiveColors.darkSheet,
  );
  static const muted = CupertinoDynamicColor.withBrightness(
    color: LeafPrimitiveColors.lightSecondary,
    darkColor: LeafPrimitiveColors.darkSecondary,
  );
  static const foreground = CupertinoColors.label;
  static const border = CupertinoColors.separator;
  static const destructive = CupertinoColors.systemRed;
}

/// Concrete semantic palette for a fixed brightness. Used by ThemeExtension,
/// tests and new widgets that need values without a CupertinoDynamicColor.
class LeafSemanticTokens {
  const LeafSemanticTokens({
    required this.background,
    required this.surface,
    required this.sheet,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.textDisabled,
    required this.accent,
    required this.accentText,
    required this.accentFill,
    required this.destructive,
    required this.error,
    required this.divider,
    required this.track,
    required this.selectedBackground,
    required this.selectedFill,
    required this.selectedText,
    required this.inactiveText,
    required this.searchBackground,
    required this.iconSecondary,
    required this.scrubberInactive,
    required this.scrim,
    required this.glassSolid,
    required this.dockActive,
    required this.dockIdle,
  });

  final Color background, surface, sheet;
  final Color textPrimary, textSecondary, textTertiary, textDisabled;
  final Color accent, accentText, accentFill, destructive, error;
  final Color divider, track;
  final Color selectedBackground, selectedFill, selectedText, inactiveText;
  final Color searchBackground, iconSecondary, scrubberInactive;
  final Color scrim, glassSolid, dockActive, dockIdle;

  static const light = LeafSemanticTokens(
    background: LeafPrimitiveColors.white,
    surface: LeafPrimitiveColors.white,
    sheet: LeafPrimitiveColors.white,
    textPrimary: Color(0xff111111),
    textSecondary: LeafPrimitiveColors.lightSecondary,
    textTertiary: LeafPrimitiveColors.historyTextTertiaryLight,
    textDisabled: Color(0xffbebebe),
    accent: LeafPrimitiveColors.brand,
    accentText: LeafPrimitiveColors.historyAccentLight,
    accentFill: LeafPrimitiveColors.historyAccentLight,
    destructive: LeafPrimitiveColors.systemRedLight,
    error: LeafPrimitiveColors.historyErrorLight,
    divider: LeafPrimitiveColors.dividerLight,
    track: LeafPrimitiveColors.trackLight,
    selectedBackground: LeafPrimitiveColors.segmentedBackgroundLight,
    selectedFill: LeafPrimitiveColors.segmentedActiveLight,
    selectedText: Color(0xff25282e),
    inactiveText: Color(0xff8a8e95),
    searchBackground: Color(0xfff4f5f7),
    iconSecondary: Color(0xff737b85),
    scrubberInactive: Color(0xffe0e4ea),
    scrim: LeafPrimitiveElevation.panelBarrierLight,
    glassSolid: LeafPrimitiveColors.glassSolidLight,
    dockActive: LeafPrimitiveColors.cobalt,
    dockIdle: LeafPrimitiveColors.dockIdleLight,
  );

  static const dark = LeafSemanticTokens(
    background: LeafPrimitiveColors.darkSurface,
    surface: LeafPrimitiveColors.darkSheet,
    sheet: LeafPrimitiveColors.darkSheet,
    textPrimary: LeafPrimitiveColors.darkText,
    textSecondary: LeafPrimitiveColors.darkSecondary,
    textTertiary: LeafPrimitiveColors.historyTextTertiaryDark,
    textDisabled: Color(0xff5c5c66),
    accent: LeafPrimitiveColors.darkAccent,
    accentText: LeafPrimitiveColors.cobaltDark,
    accentFill: LeafPrimitiveColors.historyAccentDark,
    destructive: LeafPrimitiveColors.systemRedDark,
    error: LeafPrimitiveColors.historyErrorDark,
    divider: LeafPrimitiveColors.dividerDark,
    track: LeafPrimitiveColors.trackDark,
    selectedBackground: LeafPrimitiveColors.segmentedBackgroundDark,
    selectedFill: LeafPrimitiveColors.segmentedActiveDark,
    selectedText: LeafPrimitiveColors.darkText,
    inactiveText: Color(0xff8b8e94),
    searchBackground: Color(0xff24252a),
    iconSecondary: LeafPrimitiveColors.historyTextSecondaryDark,
    scrubberInactive: Color(0xff2e3038),
    scrim: LeafPrimitiveElevation.panelBarrierDark,
    glassSolid: LeafPrimitiveColors.glassSolidDark,
    dockActive: LeafPrimitiveColors.cobaltDark,
    dockIdle: LeafPrimitiveColors.dockIdleDark,
  );
}

enum LeafThemeVariant { light, dark, reading }

/// Reading theme semantic mapping: paper, body ink, folio ink, bookmark,
/// link, selection and underline derived from the persisted paper swatch.
class LeafReaderSemanticTokens {
  const LeafReaderSemanticTokens({
    required this.paper,
    required this.bodyInk,
    required this.folioInk,
    required this.bookmark,
    required this.link,
    required this.selection,
    required this.selectionWash,
    required this.underline,
  });

  final Color paper, bodyInk, folioInk, bookmark, link;
  final Color selection, selectionWash, underline;

  bool get isDarkPaper => paper.computeLuminance() < .25;

  static const white = LeafReaderSemanticTokens(
    paper: LeafPrimitiveColors.paperWhite,
    bodyInk: LeafPrimitiveColors.bodyInkWhite,
    folioInk: LeafPrimitiveColors.whiteFolioInk,
    bookmark: LeafPrimitiveColors.brand,
    link: LeafPrimitiveColors.brand,
    selection: LeafPrimitiveColors.selectionBlue,
    selectionWash: LeafPrimitiveColors.selectionWash,
    underline: LeafPrimitiveColors.readerUnderline,
  );

  static const parchment = LeafReaderSemanticTokens(
    paper: LeafPrimitiveColors.paperParchment,
    bodyInk: LeafPrimitiveColors.bodyInkLightPaper,
    folioInk: LeafPrimitiveColors.bodyInkLightPaper,
    bookmark: LeafPrimitiveColors.brand,
    link: LeafPrimitiveColors.brand,
    selection: LeafPrimitiveColors.selectionBlue,
    selectionWash: LeafPrimitiveColors.selectionWash,
    underline: LeafPrimitiveColors.readerUnderline,
  );

  static const green = LeafReaderSemanticTokens(
    paper: LeafPrimitiveColors.paperGreen,
    bodyInk: LeafPrimitiveColors.bodyInkLightPaper,
    folioInk: LeafPrimitiveColors.bodyInkLightPaper,
    bookmark: LeafPrimitiveColors.brand,
    link: LeafPrimitiveColors.brand,
    selection: LeafPrimitiveColors.selectionBlue,
    selectionWash: LeafPrimitiveColors.selectionWash,
    underline: LeafPrimitiveColors.readerUnderline,
  );

  static const charcoal = LeafReaderSemanticTokens(
    paper: LeafPrimitiveColors.paperCharcoal,
    bodyInk: LeafPrimitiveColors.bodyInkDarkPaper,
    folioInk: LeafPrimitiveColors.bodyInkDarkPaper,
    bookmark: LeafPrimitiveColors.darkAccent,
    link: LeafPrimitiveColors.readerLinkDark,
    selection: LeafPrimitiveColors.selectionBlueDark,
    selectionWash: LeafPrimitiveColors.selectionWashDark,
    underline: LeafPrimitiveColors.readerUnderlineDark,
  );

  static const night = LeafReaderSemanticTokens(
    paper: LeafPrimitiveColors.paperNight,
    bodyInk: LeafPrimitiveColors.bodyInkDarkPaper,
    folioInk: LeafPrimitiveColors.bodyInkDarkPaper,
    bookmark: LeafPrimitiveColors.darkAccent,
    link: LeafPrimitiveColors.readerLinkDark,
    selection: LeafPrimitiveColors.selectionBlueDark,
    selectionWash: LeafPrimitiveColors.selectionWashDark,
    underline: LeafPrimitiveColors.readerUnderlineDark,
  );

  static const gray = LeafReaderSemanticTokens(
    paper: LeafPrimitiveColors.paperGray,
    bodyInk: LeafPrimitiveColors.bodyInkLightPaper,
    folioInk: LeafPrimitiveColors.bodyInkLightPaper,
    bookmark: LeafPrimitiveColors.brand,
    link: LeafPrimitiveColors.brand,
    selection: LeafPrimitiveColors.selectionBlue,
    selectionWash: LeafPrimitiveColors.selectionWash,
    underline: LeafPrimitiveColors.readerUnderline,
  );

  /// Presets in persisted paper-index order.
  static const List<LeafReaderSemanticTokens> presets = [
    white,
    parchment,
    green,
    charcoal,
    night,
    gray,
  ];

  static Color bodyInkFor(Color paper) => paper == LeafPrimitiveColors.paperWhite
      ? LeafPrimitiveColors.bodyInkWhite
      : paper.computeLuminance() < .25
      ? LeafPrimitiveColors.bodyInkDarkPaper
      : LeafPrimitiveColors.bodyInkLightPaper;

  static Color folioInkFor(Color paper) =>
      paper == LeafPrimitiveColors.paperWhite
      ? LeafPrimitiveColors.whiteFolioInk
      : bodyInkFor(paper);

  static Color bookmarkFor(Color paper) =>
      paper.computeLuminance() < .25
      ? LeafPrimitiveColors.darkAccent
      : LeafPrimitiveColors.brand;

  static Color linkFor(Color paper) =>
      paper.computeLuminance() < .25
      ? LeafPrimitiveColors.readerLinkDark
      : LeafPrimitiveColors.brand;

  static Color selectionFor(Color paper) => paper.computeLuminance() < .25
      ? LeafPrimitiveColors.selectionBlueDark
      : LeafPrimitiveColors.selectionBlue;

  static Color selectionWashFor(Color paper) =>
      paper.computeLuminance() < .25
      ? LeafPrimitiveColors.selectionWashDark
      : LeafPrimitiveColors.selectionWash;

  static Color underlineFor(Color paper) => paper.computeLuminance() < .25
      ? LeafPrimitiveColors.readerUnderlineDark
      : LeafPrimitiveColors.readerUnderline;

  /// Highlight marker composite matching the existing reader paint rules.
  static Color highlightMarkerFor(int index, Color paper) {
    final dark = paper.computeLuminance() < .25;
    return dark
        ? Color.alphaBlend(
            LeafPrimitiveColors.inks[index].withValues(
              alpha: index == 0 ? .24 : .52,
            ),
            paper,
          )
        : paper == LeafPrimitiveColors.paperWhite
        ? LeafPrimitiveColors.lightMarkers[index]
        : Color.lerp(
            paper,
            LeafPrimitiveColors.lightMarkers[index],
            .86,
          )!;
  }

  static LeafReaderSemanticTokens of(Color paper) {
    return LeafReaderSemanticTokens(
      paper: paper,
      bodyInk: bodyInkFor(paper),
      folioInk: folioInkFor(paper),
      bookmark: bookmarkFor(paper),
      link: linkFor(paper),
      selection: selectionFor(paper),
      selectionWash: selectionWashFor(paper),
      underline: underlineFor(paper),
    );
  }
}

/// ThemeExtension bridge. Attach to `ThemeData.extensions` or read directly
/// from `CupertinoApp` via `CupertinoTheme.brightnessOf`.
class LeafThemeTokens extends ThemeExtension<LeafThemeTokens> {
  const LeafThemeTokens({
    required this.variant,
    required this.semantic,
    required this.reader,
  });

  final LeafThemeVariant variant;
  final LeafSemanticTokens semantic;
  final LeafReaderSemanticTokens reader;

  static const light = LeafThemeTokens(
    variant: LeafThemeVariant.light,
    semantic: LeafSemanticTokens.light,
    reader: LeafReaderSemanticTokens.white,
  );
  static const dark = LeafThemeTokens(
    variant: LeafThemeVariant.dark,
    semantic: LeafSemanticTokens.dark,
    reader: LeafReaderSemanticTokens.night,
  );

  factory LeafThemeTokens.reader(LeafReaderSemanticTokens reader) =>
      LeafThemeTokens(
        variant: LeafThemeVariant.reading,
        semantic: reader.isDarkPaper
            ? LeafSemanticTokens.dark
            : LeafSemanticTokens.light,
        reader: reader,
      );

  static LeafThemeTokens of(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  @override
  LeafThemeTokens copyWith({
    LeafThemeVariant? variant,
    LeafSemanticTokens? semantic,
    LeafReaderSemanticTokens? reader,
  }) => LeafThemeTokens(
    variant: variant ?? this.variant,
    semantic: semantic ?? this.semantic,
    reader: reader ?? this.reader,
  );

  @override
  LeafThemeTokens lerp(covariant ThemeExtension<LeafThemeTokens>? other, double t) {
    if (other is! LeafThemeTokens) return this;
    return t < .5 ? this : other;
  }
}

/// CupertinoThemeData built from the same semantic roles as the app theme.
abstract final class LeafCupertinoTheme {
  static CupertinoTextThemeData? _textTheme(
    String? fontFamily,
    List<String>? fontFamilyFallback,
  ) {
    if (fontFamily == null && fontFamilyFallback == null) return null;
    const base = CupertinoTextThemeData();
    TextStyle apply(TextStyle style) => style.copyWith(
      fontFamily: fontFamily,
      fontFamilyFallback: fontFamilyFallback,
    );
    return CupertinoTextThemeData(
      textStyle: apply(base.textStyle),
      actionTextStyle: apply(base.actionTextStyle),
      tabLabelTextStyle: apply(base.tabLabelTextStyle),
      navTitleTextStyle: apply(base.navTitleTextStyle),
      navLargeTitleTextStyle: apply(base.navLargeTitleTextStyle),
      navActionTextStyle: apply(base.navActionTextStyle),
      pickerTextStyle: apply(base.pickerTextStyle),
      dateTimePickerTextStyle: apply(base.dateTimePickerTextStyle),
    );
  }

  static CupertinoThemeData data({
    Brightness? brightness,
    String? fontFamily,
    List<String>? fontFamilyFallback,
  }) => CupertinoThemeData(
    brightness: brightness,
    primaryColor: LeafSemanticCupertinoColors.brand,
    scaffoldBackgroundColor: LeafSemanticCupertinoColors.appSurface,
    textTheme: _textTheme(fontFamily, fontFamilyFallback),
  );

  static CupertinoThemeData reader(
    LeafReaderSemanticTokens tokens, {
    String? fontFamily,
    List<String>? fontFamilyFallback,
  }) {
    final dark = tokens.isDarkPaper;
    return CupertinoThemeData(
      brightness: dark ? Brightness.dark : Brightness.light,
      primaryColor: tokens.link,
      scaffoldBackgroundColor: tokens.paper,
      textTheme: _textTheme(fontFamily, fontFamilyFallback),
    );
  }
}

// ---------------------------------------------------------------------------
// 3. Component tokens
// ---------------------------------------------------------------------------

abstract final class LeafHighlightTokens {
  static const radius = LeafPrimitiveRadius.highlight;
  static const insetMax = .75;
  static const insetRatio = .1;
  static const inks = LeafPrimitiveColors.inks;
  static const lightMarkers = LeafPrimitiveColors.lightMarkers;
  static const paletteDots = LeafPrimitiveColors.paletteDots;
  static const underline = LeafPrimitiveColors.readerUnderline;
}

abstract final class LeafBookmarkTokens {
  static const glyphSize = Size(22, 26);
  static const inkRight = 17.0;
  static const headerTop = 8.0;
}

abstract final class LeafReaderComponentTokens {
  static const paperList = LeafPrimitiveColors.papers;
}

abstract final class LeafShelfComponentTokens {
  static const coverRadius = LeafPrimitiveRadius.cover;
  static const coverShadow = Color(0x26000000);
  static const coverShadowBlur = 8.0;
  static const coverShadowOffset = Offset(0, 4);
  static const coverKeyShadow = Color(0x13000000);
  static const coverKeyShadowBlur = 2.0;
}

abstract final class LeafNavigationTokens {
  static const dockHeight = LeafPrimitiveSize.dockHeight;
  static const dockIconSize = LeafPrimitiveSize.dockIcon;
  static const dockMaxWidth = LeafPrimitiveSize.dockMaxWidth;
  static const dockInset = LeafPrimitiveSize.dockInset;
  static const dockBottom = LeafPrimitiveSize.dockBottom;
  static const dockSolidRadius = LeafPrimitiveRadius.pill;
  static const dockShadowLight = LeafPrimitiveElevation.dockShadowLight;
  static const dockShadowDark = LeafPrimitiveElevation.dockShadowDark;
  static const dockShadowBlur = LeafPrimitiveMaterial.dockShadowBlur;
  static const dockShadowOffset = LeafPrimitiveMaterial.dockShadowOffset;
  static const pressDuration = LeafPrimitiveMotion.pressDuration;
  static const pressScale = LeafPrimitiveOpacity.pressScale;
  static const dockSampleIntervalNative =
      LeafPrimitiveMaterial.dockSampleIntervalNative;
  static const dockSampleIntervalFallback =
      LeafPrimitiveMaterial.dockSampleIntervalFallback;
  static const chromeRestore = LeafPrimitiveMotion.chromeRestore;
}

/// Semantic interaction intents for the haptic feedback layer. Values map to
/// upstream libraries in [LeafHapticTokens]; this file never defines waveforms.
enum LeafHapticIntent {
  buttonTap,
  menuOpen,
  longPress,
  optionToggle,
  switchOn,
  switchOff,
  pageTurn,
  bookmarkThreshold,
  bookmarkAdd,
  bookmarkRemove,
  highlightAdd,
  noteAdd,
  textSelection,
  sliderTick,
  chapterJump,
  importSuccess,
  restoreSuccess,
  deleteConfirm,
  actionFailed,
  riskWarning,
}

enum LeafHapticStrength { gentle, standard, clear }

extension LeafHapticStrengthName on LeafHapticStrength {
  String get id => switch (this) {
    LeafHapticStrength.gentle => 'gentle',
    LeafHapticStrength.standard => 'standard',
    LeafHapticStrength.clear => 'clear',
  };

  static LeafHapticStrength parse(Object? value) => switch (value) {
    'gentle' => LeafHapticStrength.gentle,
    'clear' => LeafHapticStrength.clear,
    _ => LeafHapticStrength.standard,
  };
}

/// Trigger policy attached to one semantic haptic intent.
class LeafHapticPolicy {
  const LeafHapticPolicy({
    required this.cooldown,
    // Android routes USAGE_TOUCH through the system touch-feedback switch, so
    // users who turn off system touch haptics receive nothing from the app's
    // own switch. Media feedback stays controlled by the in-app setting.
    this.usage = HapticsUsage.media,
  });

  final Duration cooldown;
  final HapticsUsage usage;
}

/// Haptic Tokens: single source for semantic -> upstream API mapping and
/// trigger policy. Upstream enums and presets are referenced directly; no
/// waveform lengths, intensities or pattern arrays are duplicated here.
abstract final class LeafHapticTokens {
  static const semantics = <LeafHapticIntent, HapticsType>{
    LeafHapticIntent.buttonTap: HapticsType.light,
    LeafHapticIntent.menuOpen: HapticsType.soft,
    LeafHapticIntent.longPress: HapticsType.medium,
    LeafHapticIntent.optionToggle: HapticsType.selection,
    LeafHapticIntent.switchOn: HapticsType.light,
    LeafHapticIntent.switchOff: HapticsType.soft,
    LeafHapticIntent.pageTurn: HapticsType.soft,
    LeafHapticIntent.bookmarkThreshold: HapticsType.rigid,
    LeafHapticIntent.bookmarkAdd: HapticsType.success,
    LeafHapticIntent.bookmarkRemove: HapticsType.light,
    LeafHapticIntent.highlightAdd: HapticsType.light,
    LeafHapticIntent.noteAdd: HapticsType.success,
    LeafHapticIntent.textSelection: HapticsType.selection,
    LeafHapticIntent.sliderTick: HapticsType.selection,
    LeafHapticIntent.chapterJump: HapticsType.light,
    LeafHapticIntent.importSuccess: HapticsType.success,
    LeafHapticIntent.restoreSuccess: HapticsType.success,
    LeafHapticIntent.deleteConfirm: HapticsType.medium,
    LeafHapticIntent.actionFailed: HapticsType.error,
    LeafHapticIntent.riskWarning: HapticsType.warning,
  };

  /// Upstream Vibration presets used only when Haptic Feedback reports that
  /// the device cannot play semantic haptics. Presets stay unmodified.
  static const fallbackPresets = <HapticsType, VibrationPreset>{
    HapticsType.success: VibrationPreset.quickSuccessAlert,
    HapticsType.warning: VibrationPreset.zigZagAlert,
    HapticsType.error: VibrationPreset.emergencyAlert,
    HapticsType.light: VibrationPreset.singleShortBuzz,
    HapticsType.medium: VibrationPreset.doubleBuzz,
    HapticsType.heavy: VibrationPreset.longAlarmBuzz,
    HapticsType.rigid: VibrationPreset.pulseWave,
    HapticsType.soft: VibrationPreset.softPulse,
    HapticsType.selection: VibrationPreset.rapidTapFeedback,
  };

  static const policies = <LeafHapticIntent, LeafHapticPolicy>{
    LeafHapticIntent.buttonTap: LeafHapticPolicy(
      cooldown: Duration(milliseconds: 45),
    ),
    LeafHapticIntent.menuOpen: LeafHapticPolicy(
      cooldown: Duration(milliseconds: 120),
    ),
    LeafHapticIntent.longPress: LeafHapticPolicy(
      cooldown: Duration(milliseconds: 180),
    ),
    LeafHapticIntent.optionToggle: LeafHapticPolicy(
      cooldown: Duration(milliseconds: 45),
    ),
    LeafHapticIntent.switchOn: LeafHapticPolicy(
      cooldown: Duration(milliseconds: 80),
    ),
    LeafHapticIntent.switchOff: LeafHapticPolicy(
      cooldown: Duration(milliseconds: 80),
    ),
    LeafHapticIntent.pageTurn: LeafHapticPolicy(
      cooldown: Duration(milliseconds: 90),
    ),
    LeafHapticIntent.bookmarkThreshold: LeafHapticPolicy(
      cooldown: Duration(milliseconds: 220),
    ),
    LeafHapticIntent.bookmarkAdd: LeafHapticPolicy(
      cooldown: Duration(milliseconds: 140),
    ),
    LeafHapticIntent.bookmarkRemove: LeafHapticPolicy(
      cooldown: Duration(milliseconds: 80),
    ),
    LeafHapticIntent.highlightAdd: LeafHapticPolicy(
      cooldown: Duration(milliseconds: 120),
    ),
    LeafHapticIntent.noteAdd: LeafHapticPolicy(
      cooldown: Duration(milliseconds: 160),
    ),
    LeafHapticIntent.textSelection: LeafHapticPolicy(
      cooldown: Duration(milliseconds: 36),
    ),
    LeafHapticIntent.sliderTick: LeafHapticPolicy(
      cooldown: Duration(milliseconds: 36),
    ),
    LeafHapticIntent.chapterJump: LeafHapticPolicy(
      cooldown: Duration(milliseconds: 120),
    ),
    LeafHapticIntent.importSuccess: LeafHapticPolicy(
      cooldown: Duration(milliseconds: 200),
    ),
    LeafHapticIntent.restoreSuccess: LeafHapticPolicy(
      cooldown: Duration(milliseconds: 200),
    ),
    LeafHapticIntent.deleteConfirm: LeafHapticPolicy(
      cooldown: Duration(milliseconds: 180),
    ),
    LeafHapticIntent.actionFailed: LeafHapticPolicy(
      cooldown: Duration(milliseconds: 140),
    ),
    LeafHapticIntent.riskWarning: LeafHapticPolicy(
      cooldown: Duration(milliseconds: 180),
    ),
  };

  static LeafHapticPolicy policyFor(LeafHapticIntent intent) =>
      policies[intent] ?? const LeafHapticPolicy(cooldown: Duration.zero);

  /// Custom-amplitude tiers for Vibration when the device supports amplitude
  /// control. These amplitudes are public Vibration API inputs, not presets.
  static const strengthAmplitudes = <LeafHapticStrength, int>{
    LeafHapticStrength.gentle: 88,
    LeafHapticStrength.standard: 168,
    LeafHapticStrength.clear: 255,
  };

  static const strengthPreviewDuration = Duration(milliseconds: 46);
}

abstract final class LeafMotionTokens {
  static const pressOpacity = LeafPrimitiveOpacity.press;
  static const floatEnter = LeafPrimitiveMotion.floatEnter;
  static const menuEnter = LeafPrimitiveMotion.menuEnter;
  static const menuExit = LeafPrimitiveMotion.menuExit;
  static const standard = LeafPrimitiveMotion.standard;
  static const emphasized = LeafPrimitiveMotion.emphasized;
  static const quick = LeafPrimitiveMotion.quick;
  static const picker = LeafPrimitiveMotion.picker;
  static const ink = LeafPrimitiveMotion.ink;
  static const importDone = LeafPrimitiveMotion.importDone;
  static const importLoop = LeafPrimitiveMotion.importLoop;
  static const importHold = LeafPrimitiveMotion.importHold;
  static const Cubic disclosureCurve = LeafPrimitiveMotion.disclosure;
  static const panelRestore = LeafPrimitiveMotion.panelRestore;
  static const bookmarkPull = LeafPrimitiveMotion.bookmarkPull;
  static const calendar = LeafPrimitiveMotion.calendar;
}

abstract final class LeafGlassTokens {
  static const centerBlur = LeafPrimitiveMaterial.centerBlur;
  static const edgeWidth = LeafPrimitiveMaterial.edgeWidth;
  static const edgeRefraction = LeafPrimitiveMaterial.edgeRefraction;
  static const clearCoat = LeafPrimitiveMaterial.clearCoat;
  static const selectionTint = LeafPrimitiveMaterial.selectionTint;
  static const panelCoat = LeafPrimitiveMaterial.panelCoat;
  static const floatingRadius = LeafPrimitiveRadius.floating;
  static const menuRadius = LeafPrimitiveRadius.menu;
  static const visualControlHeight = LeafPrimitiveSize.visualControlHeight;
  static const minimumHitExtent = LeafPrimitiveSize.minimumHit;
  static const pressDuration = LeafPrimitiveMotion.pressDuration;
  static const pressScale = LeafPrimitiveOpacity.pressScale;
  static const disclosureCurve = LeafPrimitiveMotion.disclosure;
  static const standardMotion = LeafPrimitiveMotion.standard;
  static const emphasizedMotion = LeafPrimitiveMotion.emphasized;
  static const rendererBlur = LeafPrimitiveMaterial.rendererBlur;
  static const rendererThicknessClear =
      LeafPrimitiveMaterial.rendererThicknessClear;
  static const rendererThicknessPanel =
      LeafPrimitiveMaterial.rendererThicknessPanel;
  static const rendererRefractiveIndex =
      LeafPrimitiveMaterial.rendererRefractiveIndex;
  static const rendererChromaticAberration =
      LeafPrimitiveMaterial.rendererChromaticAberration;
  static const rendererAmbientStrength =
      LeafPrimitiveMaterial.rendererAmbientStrength;
  static const rendererLightAngle = LeafPrimitiveMaterial.rendererLightAngle;
  static const rendererGlassLight = LeafPrimitiveMaterial.rendererGlassLight;
  static const rendererGlassDark = LeafPrimitiveMaterial.rendererGlassDark;
}
