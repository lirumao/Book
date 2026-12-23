part of '../main.dart';

class _ReadingDurabilityObserver with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) unawaited(_tryHistoryFlush());
    if (state == AppLifecycleState.paused && readingStateWriter.pending) {
      // OS background is a durability boundary, not an in-app transition.
      persist();
    }
  }

  @override
  void didHaveMemoryPressure() {
    releaseGlobalReadCaches();
  }
}

class Leaf extends StatelessWidget {
  const Leaf({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: _appearanceRevision,
    builder: (_, __, ___) {
      final fontFamily = appFontFamily(settings);
      final fontFallback = appFontFallback(settings);
      return CupertinoApp(
        debugShowCheckedModeBanner: false,
        title: bookAppName,
        theme: LeafCupertinoTheme.data(
          brightness: _appBrightness,
          fontFamily: fontFamily,
          fontFamilyFallback: fontFallback,
        ),
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN')],
        localizationsDelegates: GlobalCupertinoLocalizations.delegates,
        home: const Shelf(),
        builder: (c, w) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: _overlayFor(_darkInterface(c)),
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (event) => leafSound.notePointer(event.kind),
            child: DefaultTextStyle.merge(
              style: TextStyle(
                fontFamily: fontFamily,
                fontFamilyFallback: fontFallback,
              ),
              child: ValueListenableBuilder(
                valueListenable: failure,
                builder: (c, v, _) => Stack(
                  children: [
                    BookGlassPreferences(
                      reduceTransparency: _bookReduceTransparency,
                      child: w!,
                    ),
                    if (v != null)
                      SafeArea(
                        child: ColoredBox(
                          color: const Color(0xff9d2429),
                          child: Text(
                            v,
                            style: const TextStyle(color: CupertinoColors.white),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

Widget icon(
  IconData i,
  String label,
  VoidCallback? f, {
  double size = LeafIconMetrics.toolbar,
  Color? color,
  Cue? cue = Cue.tap,
  Emphasis emphasis = Emphasis.normal,
  Direction? direction,
}) => CupertinoButton(
  minimumSize: const Size.square(LeafSpacing.target),
  padding: EdgeInsets.zero,
  pressedOpacity: LeafMotion.pressOpacity,
  onPressed: f == null
      ? null
      : () {
          if (cue != null) {
            leafSound.play(
              cue,
              SoundPlayOptions(emphasis: emphasis, direction: direction),
            );
            leafHaptics.play(LeafHapticIntent.buttonTap);
          }
          f();
        },
  child: LeafIcon.fromData(
    i,
    size: size,
    semanticLabel: label,
    color: color,
    tone: f == null ? LeafIconTone.disabled : LeafIconTone.inherited,
  ),
);
Widget label(
  String s, {
  double size = 14,
  Color? color = gray,
  int lines = 1,
  bool bold = false,
}) => Builder(
  builder: (context) => Text(
    s,
    maxLines: lines,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: size,
      color: color == null
          ? null
          : CupertinoDynamicColor.resolve(color, context),
      fontWeight: bold ? FontWeight.w600 : FontWeight.normal,
    ),
  ),
);
// Shelf status must not use the one-line ellipsizing label. Give the
// system font real ascent/descent room (not a forced line box), including
// the descender of %, and scale down only if the cell cannot fit the text.
Widget shelfProgressLabel(String status, {double size = 13}) => Align(
  alignment: AlignmentDirectional.centerStart,
  child: FittedBox(
    fit: BoxFit.scaleDown,
    alignment: AlignmentDirectional.centerStart,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Text(
        status,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.visible,
        textHeightBehavior: const TextHeightBehavior(
          applyHeightToFirstAscent: true,
          applyHeightToLastDescent: true,
          leadingDistribution: TextLeadingDistribution.even,
        ),
        style: TextStyle(
          inherit: false,
          fontFamily: appFontFamily(settings),
          fontFamilyFallback: appFontFallback(settings),
          fontSize: size,
          height: 1.4,
          color: gray,
          fontFeatures: const [ui.FontFeature.tabularFigures()],
        ),
      ),
    ),
  ),
);

Future<T?> push<T>(BuildContext c, Widget w) {
  leafSound.play(Cue.navigate);
  leafHaptics.play(LeafHapticIntent.buttonTap);
  return Navigator.push<T>(c, CupertinoPageRoute(builder: (_) => w));
}
Future<int?> choices(
  BuildContext c,
  List<String> names, {
  String? title,
  int? danger,
}) {
  if (danger != null) leafHaptics.play(LeafHapticIntent.riskWarning);
  return _choicesPanel(c, names, title: title, danger: danger);
}
Future<int?> _choicesPanel(
  BuildContext c,
  List<String> names, {
  String? title,
  int? danger,
}) => _bookPanel<int>(
  context: c,
  builder: (ctx) => CupertinoActionSheet(
    title: title == null ? null : Text(title),
    actions: [
      for (int i = 0; i < names.length; i++)
        CupertinoActionSheetAction(
          isDestructiveAction: i == danger,
          onPressed: () {
            leafSound.play(Cue.select);
            leafHaptics.play(LeafHapticIntent.optionToggle);
            Navigator.pop(ctx, i);
          },
          child: Text(names[i]),
        ),
    ],
    cancelButton: CupertinoActionSheetAction(
      onPressed: () => Navigator.pop(ctx),
      child: const Text('取消'),
    ),
  ),
);
Future<String?> input(BuildContext c, String title, [String value = '']) async {
  var ctl = TextEditingController(text: value);
  var last = value;
  leafSound.play(Cue.open, const SoundPlayOptions(emphasis: Emphasis.subtle));
  leafHaptics.play(LeafHapticIntent.menuOpen);
  final result = await showCupertinoDialog<String>(
    context: c,
    builder: (ctx) => CupertinoAlertDialog(
      title: Text(title),
      content: Padding(
        padding: const EdgeInsets.only(top: 14),
        child: CupertinoTextField(
          controller: ctl,
          autofocus: true,
          minLines: 1,
          maxLines: 5,
          onChanged: (v) {
            leafSound.typing(last, v, multiline: true);
            last = v;
          },
        ),
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
        CupertinoDialogAction(
          onPressed: () {
            leafSound.play(Cue.select);
            leafHaptics.play(LeafHapticIntent.optionToggle);
            Navigator.pop(ctx, ctl.text.trim());
          },
          child: const Text('完成'),
        ),
      ],
    ),
  );
  if (result == null) {
    leafSound.play(Cue.close, const SoundPlayOptions(emphasis: Emphasis.subtle));
  }
  return result;
}

Future<void> message(BuildContext c, String msg) async {
  leafSound.play(Cue.open, const SoundPlayOptions(emphasis: Emphasis.subtle));
  await showCupertinoDialog<void>(
    context: c,
    builder: (ctx) => CupertinoAlertDialog(
      content: Text(msg),
      actions: [
        CupertinoDialogAction(
          onPressed: () {
            leafSound.play(Cue.select, const SoundPlayOptions(emphasis: Emphasis.subtle));
            Navigator.pop(ctx);
          },
          child: const Text('好'),
        ),
      ],
    ),
  );
}
