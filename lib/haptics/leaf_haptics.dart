part of '../main.dart';

const _hapticEnabledKey = 'hapticEnabled';
const _hapticStrengthKey = 'hapticStrength';

/// Capability snapshot reported by the upstream Vibration and Haptic Feedback
/// plugins. Missing plugins or platform errors resolve to safe `false` values.
class LeafHapticCapabilities {
  const LeafHapticCapabilities({
    required this.hasVibrator,
    required this.hasAmplitudeControl,
    required this.hasCustomVibrationsSupport,
    required this.canUseHaptics,
  });

  const LeafHapticCapabilities.unknown()
    : hasVibrator = false,
      hasAmplitudeControl = false,
      hasCustomVibrationsSupport = false,
      canUseHaptics = false;

  final bool hasVibrator;
  final bool hasAmplitudeControl;
  final bool hasCustomVibrationsSupport;
  final bool canUseHaptics;

  bool get hasAnyVibration => hasVibrator || canUseHaptics;
  bool get amplitudeSupported => hasAmplitudeControl;
}

/// Lightweight business adapter over haptic_feedback and vibration.
///
/// It owns only upstream API calls, semantic dispatch, global switch and
/// strength preference, capability detection, duplicate suppression and
/// lifecycle. No vibration waveform or substitute engine lives here.
class _LeafHaptics {
  final capabilities = ValueNotifier<LeafHapticCapabilities?>(null);
  final Stopwatch _clock = Stopwatch()..start();
  final Map<LeafHapticIntent, int> _lastPlayedAt = {};
  Future<LeafHapticCapabilities>? _refreshing;
  int _generation = 0;

  bool get enabled => settings[_hapticEnabledKey] != false;

  LeafHapticStrength get strength =>
      LeafHapticStrengthName.parse(settings[_hapticStrengthKey]);

  void applySettings() {
    if (!enabled) {
      stop();
      return;
    }
    unawaited(refreshCapabilities());
  }

  /// Cancels any ongoing Vibration output and invalidates pending fallbacks.
  void stop() {
    _generation++;
    _lastPlayedAt.clear();
    unawaited(_cancelVibration());
  }

  Future<void> _cancelVibration() async {
    try {
      await Vibration.cancel();
    } catch (_) {
      // Hosts without a vibration plugin have nothing to cancel.
    }
  }

  Future<LeafHapticCapabilities> refreshCapabilities() {
    return _refreshing ??= _loadCapabilities().whenComplete(() {
      _refreshing = null;
    });
  }

  Future<LeafHapticCapabilities> _loadCapabilities() async {
    final values = await Future.wait<bool>([
      _safeBool(Vibration.hasVibrator),
      _safeBool(Vibration.hasAmplitudeControl),
      _safeBool(Vibration.hasCustomVibrationsSupport),
      _safeBool(Haptics.canVibrate),
    ]);
    final snapshot = LeafHapticCapabilities(
      hasVibrator: values[0],
      hasAmplitudeControl: values[1],
      hasCustomVibrationsSupport: values[2],
      canUseHaptics: values[3],
    );
    capabilities.value = snapshot;
    return snapshot;
  }

  Future<bool> _safeBool(Future<bool> Function() read) async {
    try {
      return await read();
    } catch (_) {
      return false;
    }
  }

  /// Dispatches one semantic haptic. Never calls both upstream libraries for
  /// the same operation: Haptic Feedback is primary and Vibration is used only
  /// as a sequential fallback when semantic haptics are unavailable or fail.
  void play(LeafHapticIntent intent, {bool preview = false}) {
    if (!enabled) return;
    final now = _clock.elapsedMilliseconds;
    if (!preview) {
      final cooldown =
          LeafHapticTokens.policyFor(intent).cooldown.inMilliseconds;
      final last = _lastPlayedAt[intent];
      if (last != null && now - last < cooldown) return;
    }
    _lastPlayedAt[intent] = now;
    final generation = _generation;
    unawaited(_dispatch(intent, generation));
  }

  Future<void> _dispatch(LeafHapticIntent intent, int generation) async {
    final type = LeafHapticTokens.semantics[intent];
    if (type == null) return;
    final policy = LeafHapticTokens.policyFor(intent);
    final snapshot = capabilities.value;
    if (snapshot == null || snapshot.canUseHaptics) {
      try {
        await Haptics.vibrate(type, usage: policy.usage);
        return;
      } catch (_) {
        // Fall through to Vibration instead of leaving the operation silent.
        // This also covers a missing plugin and failures before capability
        // detection has completed.
      }
      if (generation != _generation || !enabled) return;
    }
    final caps = snapshot ?? await refreshCapabilities();
    if (generation != _generation || !enabled) return;
    if (!caps.hasAnyVibration) return;
    final preset = LeafHapticTokens.fallbackPresets[type];
    if (preset == null) return;
    try {
      await Vibration.vibrate(preset: preset);
    } catch (_) {
      // Unsupported devices degrade silently; reading keeps working.
    }
  }

  /// Plays a custom-amplitude pulse through Vibration when the device reports
  /// amplitude control. Used by the strength selector's tactile preview.
  void previewStrength(LeafHapticStrength tier) {
    if (!enabled) return;
    final snapshot = capabilities.value;
    if (snapshot == null || !snapshot.hasAmplitudeControl) return;
    final amplitude = LeafHapticTokens.strengthAmplitudes[tier];
    if (amplitude == null) return;
    unawaited(_vibrateAmplitude(amplitude));
  }

  Future<void> _vibrateAmplitude(int amplitude) async {
    try {
      await Vibration.vibrate(
        duration: LeafHapticTokens.strengthPreviewDuration.inMilliseconds,
        amplitude: amplitude,
      );
    } catch (_) {
      // Amplitude output is optional; reading keeps working.
    }
  }
}

final leafHaptics = _LeafHaptics();

/// Persists the haptics master switch with rollback and applies it immediately.
bool _storeHapticEnabled(bool next) {
  final had = settings.containsKey(_hapticEnabledKey);
  final before = settings[_hapticEnabledKey];
  settings[_hapticEnabledKey] = next;
  if (persist()) {
    leafHaptics.applySettings();
    return true;
  }
  if (had) {
    settings[_hapticEnabledKey] = before;
  } else {
    settings.remove(_hapticEnabledKey);
  }
  return false;
}

/// Persists one of the three strength tiers with rollback on failure.
bool _storeHapticStrength(LeafHapticStrength next) {
  final had = settings.containsKey(_hapticStrengthKey);
  final before = settings[_hapticStrengthKey];
  settings[_hapticStrengthKey] = next.id;
  if (persist()) return true;
  if (had) {
    settings[_hapticStrengthKey] = before;
  } else {
    settings.remove(_hapticStrengthKey);
  }
  return false;
}

const _hapticStrengthChoices = <(LeafHapticStrength, String, String)>[
  (LeafHapticStrength.gentle, '轻柔', '更轻的震动强度'),
  (LeafHapticStrength.standard, '标准', '开源库原始触觉反馈'),
  (LeafHapticStrength.clear, '清晰', '更明确的震动强度'),
];

const _hapticPreviewChoices = <(LeafHapticIntent, String, String)>[
  (LeafHapticIntent.optionToggle, '选择', '选项切换与滑块刻度'),
  (LeafHapticIntent.buttonTap, '轻触', '普通按钮点击'),
  (LeafHapticIntent.menuOpen, '轻柔', '菜单展开与翻页完成'),
  (LeafHapticIntent.longPress, '中等', '长按触发与删除确认'),
  (LeafHapticIntent.bookmarkThreshold, '明确', '下拉书签达到阈值'),
  (LeafHapticIntent.noteAdd, '成功', '添加书签、批注与导入完成'),
  (LeafHapticIntent.riskWarning, '警告', '风险操作提醒'),
  (LeafHapticIntent.actionFailed, '失败', '操作失败'),
];

Future<void> _hapticOptions(BuildContext context) async {
  unawaited(leafHaptics.refreshCapabilities());
  await _bookPanel<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) => ValueListenableBuilder<LeafHapticCapabilities?>(
        valueListenable: leafHaptics.capabilities,
        builder: (ctx, caps, _) {
          final enabled = leafHaptics.enabled;
          final active = leafHaptics.strength;
          final amplitudeSupported = caps?.amplitudeSupported == true;
          final anyVibration = caps?.hasAnyVibration ?? true;
          final separator = LeafColors.border.resolveFrom(ctx);
          final secondary = CupertinoColors.secondaryLabel.resolveFrom(ctx);

          void pickStrength(LeafHapticStrength next) {
            if (!enabled || !amplitudeSupported) return;
            if (!_storeHapticStrength(next)) {
              update(() {});
              leafHaptics.play(LeafHapticIntent.actionFailed);
              return;
            }
            update(() {});
            leafHaptics.previewStrength(next);
          }

          return Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.82,
            ),
            decoration: _panelSurface(ctx),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  LeafSpacing.gutter,
                  LeafSpacing.sm,
                  LeafSpacing.gutter,
                  MediaQuery.viewInsetsOf(ctx).bottom + LeafSpacing.md,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('交互震动', style: LeafTypography.sheetTitle),
                        ),
                        CupertinoButton(
                          padding: EdgeInsets.zero,
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('完成'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '开启交互震动',
                              style: TextStyle(
                                fontSize: 16,
                                color: LeafColors.foreground.resolveFrom(ctx),
                              ),
                            ),
                          ),
                          CupertinoSwitch(
                            key: const ValueKey('haptic-enabled'),
                            value: enabled,
                            onChanged: (v) {
                              if (!_storeHapticEnabled(v)) return;
                              update(() {});
                              if (v) {
                                leafHaptics.play(LeafHapticIntent.switchOn);
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                    Text(
                      anyVibration
                          ? '按钮、翻页、选择与完成操作时给予触觉反馈；关闭后立即停止并阻止后续震动。'
                          : '当前设备未报告震动能力，触觉反馈将安全降级且不影响阅读。',
                      style: TextStyle(fontSize: 13, height: 1.4, color: secondary),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      '触觉强度',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: secondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        color: CupertinoColors.tertiarySystemFill.resolveFrom(ctx),
                      ),
                      child: Column(
                        children: [
                          for (
                            var i = 0;
                            i < _hapticStrengthChoices.length;
                            i++
                          ) ...[
                            if (i > 0) Container(height: 1, color: separator),
                            Builder(
                              builder: (rowContext) {
                                final (value, title, detail) =
                                    _hapticStrengthChoices[i];
                                final selected = value == active;
                                final usable =
                                    enabled && amplitudeSupported;
                                return Opacity(
                                  opacity: usable ? 1 : LeafPrimitiveOpacity.disabled,
                                  child: CupertinoButton(
                                    key: ValueKey('haptic-strength-${value.id}'),
                                    padding: EdgeInsets.zero,
                                    minimumSize: const Size.square(44),
                                    onPressed: usable
                                        ? () => pickStrength(value)
                                        : null,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 10,
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  title,
                                                  style: TextStyle(
                                                    fontSize: 16,
                                                    fontWeight: FontWeight.w500,
                                                    color: selected
                                                        ? LeafColors.brand.resolveFrom(
                                                            rowContext,
                                                          )
                                                        : LeafColors.foreground
                                                              .resolveFrom(
                                                                rowContext,
                                                              ),
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  detail,
                                                  style: TextStyle(
                                                    fontSize: 12.5,
                                                    color: secondary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (selected)
                                            const LeafIcon.fromData(
                                              CupertinoIcons.check_mark,
                                              tone: LeafIconTone.accent,
                                              size: 18,
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (!amplitudeSupported) ...[
                      const SizedBox(height: 6),
                      Text(
                        '当前设备不支持振幅调节，强度保持为标准档。',
                        style: TextStyle(fontSize: 12.5, height: 1.4, color: secondary),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Text(
                      '触觉试听',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: secondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        color: CupertinoColors.tertiarySystemFill.resolveFrom(ctx),
                      ),
                      child: Column(
                        children: [
                          for (
                            var i = 0;
                            i < _hapticPreviewChoices.length;
                            i++
                          ) ...[
                            if (i > 0) Container(height: 1, color: separator),
                            Builder(
                              builder: (rowContext) {
                                final (intent, title, detail) =
                                    _hapticPreviewChoices[i];
                                return Opacity(
                                  opacity: enabled
                                      ? 1
                                      : LeafPrimitiveOpacity.disabled,
                                  child: CupertinoButton(
                                    key: ValueKey('haptic-preview-${intent.name}'),
                                    padding: EdgeInsets.zero,
                                    minimumSize: const Size.square(44),
                                    onPressed: enabled
                                        ? () => leafHaptics.play(
                                            intent,
                                            preview: true,
                                          )
                                        : null,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 10,
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  title,
                                                  style: TextStyle(
                                                    fontSize: 16,
                                                    fontWeight: FontWeight.w500,
                                                    color: LeafColors.foreground
                                                        .resolveFrom(rowContext),
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  detail,
                                                  style: TextStyle(
                                                    fontSize: 12.5,
                                                    color: secondary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          LeafIcon.fromData(
                                            CupertinoIcons.waveform,
                                            tone: LeafIconTone.secondary,
                                            size: 18,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}
