import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:haptic_feedback/haptic_feedback.dart';
import 'package:leaf/design_tokens.dart';
import 'package:leaf/main.dart' as app;
import 'package:vibration/vibration_presets.dart';

const _hapticChannel = MethodChannel('haptic_feedback');
const _vibrationChannel = MethodChannel('vibration');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Haptic Tokens', () {
    test('maps every semantic intent to installed upstream APIs', () {
      expect(LeafHapticIntent.values, hasLength(20));
      expect(LeafHapticTokens.semantics.keys, containsAll(LeafHapticIntent.values));
      expect(LeafHapticTokens.policies.keys, containsAll(LeafHapticIntent.values));
      expect(LeafHapticTokens.semantics[LeafHapticIntent.buttonTap], HapticsType.light);
      expect(LeafHapticTokens.semantics[LeafHapticIntent.menuOpen], HapticsType.soft);
      expect(LeafHapticTokens.semantics[LeafHapticIntent.longPress], HapticsType.medium);
      expect(LeafHapticTokens.semantics[LeafHapticIntent.optionToggle], HapticsType.selection);
      expect(LeafHapticTokens.semantics[LeafHapticIntent.switchOn], HapticsType.light);
      expect(LeafHapticTokens.semantics[LeafHapticIntent.switchOff], HapticsType.soft);
      expect(LeafHapticTokens.semantics[LeafHapticIntent.pageTurn], HapticsType.soft);
      expect(LeafHapticTokens.semantics[LeafHapticIntent.bookmarkThreshold], HapticsType.rigid);
      expect(LeafHapticTokens.semantics[LeafHapticIntent.bookmarkAdd], HapticsType.success);
      expect(LeafHapticTokens.semantics[LeafHapticIntent.bookmarkRemove], HapticsType.light);
      expect(LeafHapticTokens.semantics[LeafHapticIntent.highlightAdd], HapticsType.light);
      expect(LeafHapticTokens.semantics[LeafHapticIntent.noteAdd], HapticsType.success);
      expect(LeafHapticTokens.semantics[LeafHapticIntent.textSelection], HapticsType.selection);
      expect(LeafHapticTokens.semantics[LeafHapticIntent.sliderTick], HapticsType.selection);
      expect(LeafHapticTokens.semantics[LeafHapticIntent.chapterJump], HapticsType.light);
      expect(LeafHapticTokens.semantics[LeafHapticIntent.importSuccess], HapticsType.success);
      expect(LeafHapticTokens.semantics[LeafHapticIntent.restoreSuccess], HapticsType.success);
      expect(LeafHapticTokens.semantics[LeafHapticIntent.deleteConfirm], HapticsType.medium);
      expect(LeafHapticTokens.semantics[LeafHapticIntent.actionFailed], HapticsType.error);
      expect(LeafHapticTokens.semantics[LeafHapticIntent.riskWarning], HapticsType.warning);
      for (final type in HapticsType.values) {
        expect(LeafHapticTokens.fallbackPresets[type], isNotNull);
        expect(presets[LeafHapticTokens.fallbackPresets[type]], isNotNull);
      }
      expect(
        LeafHapticTokens.strengthAmplitudes[LeafHapticStrength.gentle]! <
            LeafHapticTokens.strengthAmplitudes[LeafHapticStrength.standard]!,
        isTrue,
      );
      expect(
        LeafHapticTokens.strengthAmplitudes[LeafHapticStrength.standard]! <
            LeafHapticTokens.strengthAmplitudes[LeafHapticStrength.clear]!,
        isTrue,
      );
    });
  });

  group('Leaf haptics adapter', () {
    late Directory tmp;
    late List<MethodCall> hapticCalls;
    late List<MethodCall> vibrationCalls;
    var hasVibrator = true;
    var hasAmplitude = true;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('leaf-haptics-');
      app.root = tmp.path;
      app.db = <String, dynamic>{
        'version': 1,
        'books': <String, dynamic>{},
        'events': <dynamic>[],
        'settings': <String, dynamic>{},
      };
      app.leafHaptics.capabilities.value = null;
      app.leafHaptics.stop();
      hapticCalls = <MethodCall>[];
      vibrationCalls = <MethodCall>[];
      hasVibrator = true;
      hasAmplitude = true;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(_hapticChannel, (call) async {
        hapticCalls.add(call);
        if (call.method == 'canVibrate') return true;
        return null;
      });
      messenger.setMockMethodCallHandler(_vibrationChannel, (call) async {
        vibrationCalls.add(call);
        return switch (call.method) {
          'hasVibrator' => hasVibrator,
          'hasAmplitudeControl' => hasAmplitude,
          'hasCustomVibrationsSupport' => true,
          _ => null,
        };
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(_hapticChannel, null);
        messenger.setMockMethodCallHandler(_vibrationChannel, null);
        app.leafHaptics.capabilities.value = null;
        app.leafHaptics.stop();
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });
    });

    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 15));

    test('semantic events call Haptic Feedback only', () async {
      app.leafHaptics.play(LeafHapticIntent.bookmarkThreshold);
      app.leafHaptics.play(LeafHapticIntent.noteAdd);
      await settle();
      expect(hapticCalls.map((c) => c.method), ['rigid', 'success']);
      expect(
        hapticCalls.every(
          (c) =>
              (c.arguments as Map)['usage'] == HapticsUsage.media.name &&
              (c.arguments as Map)['useAndroidHapticConstants'] == false,
        ),
        isTrue,
      );
      expect(vibrationCalls.where((c) => c.method == 'vibrate'), isEmpty);
    });

    test('failed semantic haptics fall back to Vibration before capabilities load', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(_hapticChannel, (call) async {
        hapticCalls.add(call);
        if (call.method == 'canVibrate') return true;
        throw PlatformException(code: 'VIBRATION_ERROR');
      });
      app.leafHaptics.play(LeafHapticIntent.noteAdd);
      await settle();
      final vibrate = vibrationCalls.singleWhere((c) => c.method == 'vibrate');
      final args = vibrate.arguments as Map;
      final preset = presets[VibrationPreset.quickSuccessAlert]!;
      expect(args['pattern'], preset.pattern);
      expect(args['intensities'], preset.intensities);
    });

    test('missing semantic plugin falls back to Vibration', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(_hapticChannel, (call) async {
        hapticCalls.add(call);
        if (call.method == 'canVibrate') return true;
        throw MissingPluginException();
      });
      app.leafHaptics.play(LeafHapticIntent.chapterJump);
      await settle();
      expect(
        vibrationCalls.where((c) => c.method == 'vibrate'),
        hasLength(1),
      );
    });

    test('duplicate triggers within cooldown are suppressed', () async {
      app.leafHaptics.play(LeafHapticIntent.optionToggle);
      app.leafHaptics.play(LeafHapticIntent.optionToggle);
      await settle();
      expect(hapticCalls.where((c) => c.method == 'selection'), hasLength(1));
    });

    test('global off cancels Vibration and blocks later events', () async {
      app.settings['hapticEnabled'] = true;
      app.leafHaptics.applySettings();
      await settle();
      app.settings['hapticEnabled'] = false;
      app.leafHaptics.applySettings();
      await settle();
      expect(
        vibrationCalls.where((c) => c.method == 'cancel'),
        isNotEmpty,
      );
      hapticCalls.clear();
      vibrationCalls.clear();
      app.leafHaptics.play(LeafHapticIntent.buttonTap);
      app.leafHaptics.play(LeafHapticIntent.actionFailed);
      await settle();
      expect(hapticCalls, isEmpty);
      expect(vibrationCalls.where((c) => c.method == 'vibrate'), isEmpty);
    });

    test('capability detection and fallback use unmodified Vibration preset', () async {
      hasAmplitude = false;
      final caps = await app.leafHaptics.refreshCapabilities();
      expect(caps.hasVibrator, isTrue);
      expect(caps.hasAmplitudeControl, isFalse);
      expect(caps.hasCustomVibrationsSupport, isTrue);
      expect(caps.canUseHaptics, isTrue);
      expect(app.leafHaptics.capabilities.value, same(caps));

      app.leafHaptics.capabilities.value = const app.LeafHapticCapabilities(
        hasVibrator: true,
        hasAmplitudeControl: false,
        hasCustomVibrationsSupport: true,
        canUseHaptics: false,
      );
      app.leafHaptics.play(LeafHapticIntent.importSuccess);
      await settle();
      expect(hapticCalls.where((c) => c.method == 'success'), isEmpty);
      final vibrate = vibrationCalls.singleWhere((c) => c.method == 'vibrate');
      final args = vibrate.arguments as Map;
      final preset = presets[VibrationPreset.quickSuccessAlert]!;
      expect(args['pattern'], preset.pattern);
      expect(args['intensities'], preset.intensities);
    });

    test('strength preview is gated by upstream amplitude capability', () async {
      app.settings['hapticStrength'] = 'clear';
      app.leafHaptics.capabilities.value = const app.LeafHapticCapabilities(
        hasVibrator: true,
        hasAmplitudeControl: false,
        hasCustomVibrationsSupport: true,
        canUseHaptics: true,
      );
      app.leafHaptics.previewStrength(LeafHapticStrength.clear);
      await settle();
      expect(vibrationCalls.where((c) => c.method == 'vibrate'), isEmpty);

      app.leafHaptics.capabilities.value = const app.LeafHapticCapabilities(
        hasVibrator: true,
        hasAmplitudeControl: true,
        hasCustomVibrationsSupport: true,
        canUseHaptics: true,
      );
      app.leafHaptics.previewStrength(LeafHapticStrength.clear);
      await settle();
      final vibrate = vibrationCalls.singleWhere((c) => c.method == 'vibrate');
      final args = vibrate.arguments as Map;
      expect(args['amplitude'], 255);
      expect(
        args['duration'],
        LeafHapticTokens.strengthPreviewDuration.inMilliseconds,
      );
    });
  });

  testWidgets('haptics settings sheet persists toggle, strength and previews', (
    tester,
  ) async {
    final tmp = Directory.systemTemp.createTempSync('leaf-haptics-ui-');
    app.root = tmp.path;
    app.db = <String, dynamic>{
      'version': 1,
      'books': <String, dynamic>{},
      'events': <dynamic>[],
      'settings': <String, dynamic>{},
    };
    app.leafSound.warmupEnabled = false;
    app.leafHaptics.capabilities.value = null;
    app.leafHaptics.stop();
    final hapticCalls = <MethodCall>[];
    final vibrationCalls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(app.bridge, (call) async {
      if (call.method == 'takeExternalBooks') return <dynamic>[];
      return null;
    });
    messenger.setMockMethodCallHandler(_hapticChannel, (call) async {
      hapticCalls.add(call);
      if (call.method == 'canVibrate') return true;
      return null;
    });
    messenger.setMockMethodCallHandler(_vibrationChannel, (call) async {
      vibrationCalls.add(call);
      return switch (call.method) {
        'hasVibrator' => true,
        'hasAmplitudeControl' => true,
        'hasCustomVibrationsSupport' => true,
        _ => null,
      };
    });
    addTearDown(() {
      app.leafSound.warmupEnabled = true;
      app.leafSound.applySettings();
      app.leafHaptics.capabilities.value = null;
      app.leafHaptics.stop();
      messenger.setMockMethodCallHandler(app.bridge, null);
      messenger.setMockMethodCallHandler(_hapticChannel, null);
      messenger.setMockMethodCallHandler(_vibrationChannel, null);
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(const app.Leaf());
    await tester.pumpAndSettle();
    app.leafHaptics.applySettings();
    await tester.runAsync(app.leafHaptics.refreshCapabilities);

    await tester.tap(
      find.byWidgetPredicate(
        (widget) => widget is app.LeafGlyphIcon && widget.semanticLabel == '更多',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('交互震动'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('haptic-enabled')), findsOneWidget);
    expect(find.text('触觉强度'), findsOneWidget);
    expect(find.text('触觉试听'), findsOneWidget);

    final preview = find.byKey(
      const ValueKey('haptic-preview-bookmarkThreshold'),
    );
    await tester.ensureVisible(preview);
    await tester.pumpAndSettle();
    await tester.tap(preview);
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    expect(hapticCalls.where((c) => c.method == 'rigid'), hasLength(1));

    final clear = find.byKey(const ValueKey('haptic-strength-clear'));
    await tester.ensureVisible(clear);
    await tester.pumpAndSettle();
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(app.settings['hapticStrength'], 'clear');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    expect(
      vibrationCalls.any(
        (c) =>
            c.method == 'vibrate' &&
            (c.arguments as Map)['amplitude'] == 255,
      ),
      isTrue,
    );

    final toggle = find.byKey(const ValueKey('haptic-enabled'));
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    vibrationCalls.clear();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(app.settings['hapticEnabled'], false);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    expect(vibrationCalls.where((c) => c.method == 'cancel'), isNotEmpty);
    final disk = jsonDecode(File('${tmp.path}/state').readAsStringSync())
        as Map<String, dynamic>;
    expect((disk['settings'] as Map)['hapticEnabled'], false);
    expect((disk['settings'] as Map)['hapticStrength'], 'clear');

    hapticCalls.clear();
    final previewAfterOff = find.byKey(
      const ValueKey('haptic-preview-bookmarkThreshold'),
    );
    await tester.ensureVisible(previewAfterOff);
    await tester.pumpAndSettle();
    await tester.tap(previewAfterOff);
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    expect(hapticCalls.where((c) => c.method == 'rigid'), isEmpty);
  });
}
