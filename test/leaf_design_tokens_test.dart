import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leaf/book_glass_tokens.dart';
import 'package:leaf/design_tokens.dart';
import 'package:leaf/main.dart' as app;

void main() {
  group('设计令牌单一来源', () {
    test('既有别名与原始令牌数值一致', () {
      expect(app.LeafColors.accent, LeafPrimitiveColors.brand);
      expect(app.LeafColors.brand, LeafSemanticCupertinoColors.brand);
      expect(app.LeafColors.appSurface, LeafSemanticCupertinoColors.appSurface);
      expect(app.LeafColors.surface, LeafSemanticCupertinoColors.surface);
      expect(app.LeafColors.muted, LeafSemanticCupertinoColors.muted);
      expect(app.LeafColors.foreground, CupertinoColors.label);
      expect(app.LeafColors.border, CupertinoColors.separator);
      expect(app.LeafColors.destructive, CupertinoColors.systemRed);

      expect(app.LeafSpacing.xxs, LeafPrimitiveSpacing.xxs);
      expect(app.LeafSpacing.gutter, LeafPrimitiveSpacing.gutter);
      expect(app.LeafSpacing.target, LeafPrimitiveSpacing.target);
      expect(app.LeafRadius.sheet, LeafPrimitiveRadius.sheet);
      expect(app.LeafRadius.editor, LeafPrimitiveRadius.editor);
      expect(app.LeafElevation.shadowLight, LeafPrimitiveElevation.light);
      expect(app.LeafElevation.shadowDark, LeafPrimitiveElevation.dark);
      expect(app.LeafMotion.pressOpacity, LeafPrimitiveOpacity.press);
      expect(app.LeafIconMetrics.toolbar, LeafPrimitiveSize.iconToolbar);
      expect(
        BookGlassTokens.disclosureCurve,
        LeafPrimitiveMotion.disclosure,
      );
      expect(BookGlassTokens.pressDuration, LeafPrimitiveMotion.pressDuration);
      expect(BookGlassTokens.minimumHitExtent, LeafPrimitiveSize.minimumHit);

      expect(app.bookDarkSurface, LeafPrimitiveColors.darkSurface);
      expect(app.bookDarkSheet, LeafPrimitiveColors.darkSheet);
      expect(app.bookDarkAccent, LeafPrimitiveColors.darkAccent);
      expect(app.bookDarkText, LeafPrimitiveColors.darkText);
      expect(app.bookLightSecondary, LeafPrimitiveColors.lightSecondary);
      expect(app.bookDarkSecondary, LeafPrimitiveColors.darkSecondary);
    });

    test('浅色与深色语义映射保持既有视觉值', () {
      const light = LeafSemanticTokens.light;
      const dark = LeafSemanticTokens.dark;
      expect(light.background, const Color(0xffffffff));
      expect(light.surface, const Color(0xffffffff));
      expect(light.textPrimary, const Color(0xff111111));
      expect(light.textSecondary, app.bookLightSecondary);
      expect(light.accent, LeafPrimitiveColors.brand);
      expect(light.destructive, const Color(0xffff3b30));
      expect(light.divider, const Color(0xffeeeeee));
      expect(light.track, const Color(0xfff1f1f3));
      expect(light.dockActive, const Color(0xff2451c6));

      expect(dark.background, app.bookDarkSurface);
      expect(dark.surface, app.bookDarkSheet);
      expect(dark.textPrimary, app.bookDarkText);
      expect(dark.textSecondary, app.bookDarkSecondary);
      expect(dark.accent, app.bookDarkAccent);
      expect(dark.destructive, const Color(0xffff453a));
      expect(dark.divider, const Color(0x1fffffff));
      expect(dark.track, const Color(0xff2a2b31));
      expect(dark.dockActive, const Color(0xff83a2ff));
      expect(dark.dockIdle, const Color(0xffdedee3));
    });

    test('阅读主题映射与现有纸张、墨色、高亮算法一致', () {
      expect(app.papers, LeafPrimitiveColors.papers);
      expect(app.inks, LeafPrimitiveColors.inks);
      expect(app.lightMarker, LeafPrimitiveColors.lightMarkers);
      expect(app.papers.length, LeafReaderSemanticTokens.presets.length);
      expect(app.papers.first, const Color(0xffffffff));
      expect(app.papers[1], const Color(0xfff7edd7));
      expect(app.papers[4], const Color(0xff151516));

      for (final paper in app.papers) {
        expect(app.bookReaderInk(paper), LeafReaderSemanticTokens.bodyInkFor(paper));
        final tokens = LeafReaderSemanticTokens.of(paper);
        expect(tokens.paper, paper);
        expect(tokens.bodyInk, app.bookReaderInk(paper));
        for (var i = 0; i < app.inks.length; i++) {
          expect(app.markerOn(i, paper), LeafReaderSemanticTokens.highlightMarkerFor(i, paper));
        }
      }
      expect(LeafReaderSemanticTokens.of(app.papers[0]).bookmark,
          LeafPrimitiveColors.brand);
      expect(LeafReaderSemanticTokens.of(app.papers[4]).bookmark,
          LeafPrimitiveColors.darkAccent);
      expect(LeafReaderComponentTokens.paperList, LeafPrimitiveColors.papers);
      expect(LeafReaderSemanticTokens.of(app.papers[4]).isDarkPaper, isTrue);
      expect(LeafReaderSemanticTokens.of(app.papers[0]).isDarkPaper, isFalse);
    });

    test('ThemeExtension 与 CupertinoThemeData 桥接', () {
      expect(LeafThemeTokens.light.variant, LeafThemeVariant.light);
      expect(LeafThemeTokens.dark.variant, LeafThemeVariant.dark);
      expect(LeafThemeTokens.light.semantic.background, const Color(0xffffffff));
      expect(LeafThemeTokens.dark.semantic.background, app.bookDarkSurface);
      final reading = LeafThemeTokens.reader(LeafReaderSemanticTokens.night);
      expect(reading.variant, LeafThemeVariant.reading);
      expect(reading.semantic.background, app.bookDarkSurface);
      final lerped = LeafThemeTokens.light.lerp(LeafThemeTokens.dark, .6);
      expect(lerped.variant, LeafThemeVariant.dark);
      expect(LeafThemeTokens.of(Brightness.light).variant, LeafThemeVariant.light);
      expect(LeafThemeTokens.of(Brightness.dark).variant, LeafThemeVariant.dark);

      final theme = LeafCupertinoTheme.data(brightness: Brightness.dark);
      expect(theme.brightness, Brightness.dark);
      expect(theme.primaryColor, LeafSemanticCupertinoColors.brand);
      expect(theme.scaffoldBackgroundColor, LeafSemanticCupertinoColors.appSurface);
      final readerTheme = LeafCupertinoTheme.reader(LeafReaderSemanticTokens.night);
      expect(readerTheme.brightness, Brightness.dark);
      expect(readerTheme.primaryColor, LeafPrimitiveColors.readerLinkDark);
      expect(readerTheme.scaffoldBackgroundColor, LeafPrimitiveColors.paperNight);
    });
  });
}
