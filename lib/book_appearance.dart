part of 'main.dart';

final _appearanceRevision = ValueNotifier<int>(0);
// Preserve the preference already written by Book 0.1.40.
const _reduceTransparencyKey = 'reduceTransparency';
bool get _bookReduceTransparency => settings[_reduceTransparencyKey] == true;
Brightness? get _bookBrightness => switch (settings['appearance']) {
  'light' => Brightness.light,
  'dark' => Brightness.dark,
  _ => null,
};

// A native sample deliberately is not persisted: it describes this device
// now, not the user's independent appearance override.
Brightness? _nativeBrightness;
int _nativeAppearanceEvent = 0, _nativeAppearanceRead = 0;
Brightness? get _appBrightness => _bookBrightness ?? _nativeBrightness;

Brightness? _parseSystemAppearance(Object? value) => switch (value) {
  'dark' => Brightness.dark,
  'light' => Brightness.light,
  _ => null,
};

void _applySystemAppearance(Object? value) {
  final next = _parseSystemAppearance(value);
  if (next == null) return;
  _nativeAppearanceEvent++;
  if (_nativeBrightness == next) return;
  _nativeBrightness = next;
  _appearanceRevision.value++;
}

Future<void> _readNativeAppearance() async {
  final read = ++_nativeAppearanceRead, event = _nativeAppearanceEvent;
  try {
    final result = await bridge.invokeMethod<String>('systemAppearance');
    if (read == _nativeAppearanceRead && event == _nativeAppearanceEvent) {
      _applySystemAppearance(result);
    }
  } on MissingPluginException {
    // Non-Android hosts continue to use Flutter platformBrightness.
  } on PlatformException {
    // Keep the last native sample, or Flutter's value when not sampled yet.
  }
}

const bookDarkSurface = LeafPrimitiveColors.darkSurface;
const bookDarkSheet = LeafPrimitiveColors.darkSheet;
const bookDarkAccent = LeafPrimitiveColors.darkAccent;
const bookDarkText = LeafPrimitiveColors.darkText;
const bookLightSecondary = LeafPrimitiveColors.lightSecondary;
const bookDarkSecondary = LeafPrimitiveColors.darkSecondary;

bool _darkInterface(BuildContext context) =>
    CupertinoTheme.brightnessOf(context) == Brightness.dark;

SystemUiOverlayStyle _overlayFor(bool dark, {bool readerPaper = false}) =>
    SystemUiOverlayStyle(
      statusBarColor: const Color(0),
      systemNavigationBarColor: const Color(0),
      systemNavigationBarDividerColor: readerPaper ? const Color(0) : null,
      systemStatusBarContrastEnforced: readerPaper ? false : null,
      systemNavigationBarContrastEnforced: readerPaper ? false : null,
      statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      systemNavigationBarIconBrightness: dark
          ? Brightness.light
          : Brightness.dark,
    );

Future<void> _bookAppearanceOptions(BuildContext context) async {
  const labels = ['跟随系统', '浅色', '深色'];
  final current = switch (_bookBrightness) {
    Brightness.light => 1,
    Brightness.dark => 2,
    _ => 0,
  };
  final choice = await choices(context, [
    for (var i = 0; i < labels.length; i++)
      i == current ? '${labels[i]} · 当前' : labels[i],
    _bookReduceTransparency ? '降低透明度：开' : '降低透明度：关',
  ], title: '应用外观');
  if (choice == null || choice == current || !context.mounted) return;
  if (choice == labels.length) {
    final existed = settings.containsKey(_reduceTransparencyKey);
    final before = settings[_reduceTransparencyKey];
    final next = !_bookReduceTransparency;
    settings[_reduceTransparencyKey] = next;
    if (persist()) {
      _appearanceRevision.value++;
      leafHaptics.play(
        next ? LeafHapticIntent.switchOn : LeafHapticIntent.switchOff,
      );
    } else {
      if (existed) {
        settings[_reduceTransparencyKey] = before;
      } else {
        settings.remove(_reduceTransparencyKey);
      }
      leafSound.play(Cue.error);
      leafHaptics.play(LeafHapticIntent.actionFailed);
    }
    return;
  }
  final old = settings['appearance'];
  if (choice == 0) {
    settings.remove('appearance');
  } else {
    settings['appearance'] = choice == 1 ? 'light' : 'dark';
  }
  if (persist()) {
    _appearanceRevision.value++;
  } else if (old != null) {
    settings['appearance'] = old;
  } else {
    settings.remove('appearance');
  }
}
