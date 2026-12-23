part of '../main.dart';

const _soundEnabledKey = 'soundEnabled';
const _soundThemeKey = 'soundTheme';
const _soundVolumeKey = 'soundVolume';

/// Per-play options mirrored from Cuelume's `PlayOptions`.
class SoundPlayOptions {
  const SoundPlayOptions({
    this.volume,
    this.emphasis,
    this.direction,
    this.key,
    this.input,
    this.durationMs,
    this.theme,
  });

  final double? volume;
  final Emphasis? emphasis;
  final Direction? direction;
  final KeyRole? key;
  final InputMethod? input;
  final double? durationMs;
  final CuelumeTheme? theme;
}

class _SoundPlayed {
  const _SoundPlayed(
    this.cue,
    this.theme,
    this.recipe,
    this.volume,
    this.emphasis,
    this.context,
    this.shape,
    this.step,
    this.sinceBucket,
  );

  final Cue cue;
  final CuelumeTheme theme;
  final SoundRecipe recipe;
  final double volume;
  final Emphasis emphasis;
  final PlayContext context;
  final CuelumeShape shape;
  final int step;
  final int sinceBucket;
}

String _soundCacheKey({
  required CuelumeTheme theme,
  required Cue cue,
  required Emphasis emphasis,
  required PlayContext context,
  required String part,
  required int step,
  required int sinceBucket,
  required int take,
}) =>
    '${theme.id}|${cue.name}|${emphasis.name}|$part|'
    '${context.direction?.name ?? ''}|${context.key?.name ?? ''}|'
    '${context.input?.name ?? ''}|${context.durationMs?.round() ?? ''}|'
    '$step|$sinceBucket|$take';

int _soundTakeCount(SoundRecipe recipe) => recipe.vary == null ? 1 : 3;

/// The app-facing Cuelume port: chooses what to play, picks a cached PCM take,
/// and hands it to Android's low-latency mixer over the existing `leaf` channel.
class _LeafSound {
  static const _maxCacheBytes = 12 * 1024 * 1024;
  static const _maxCacheEntries = 96;

  final Random _random = Random();
  final Stopwatch _clock = Stopwatch()..start();
  final Map<Cue, int> _lastPlayedAt = {};
  final Map<Cue, int> _steps = {};
  final Map<String, _SoundPlayed> _held = {};
  final LinkedHashMap<String, Uint8List> _cache = LinkedHashMap();
  int _cacheBytes = 0;
  int _lastTypeAt = -1000;
  Future<void>? _warming;
  InputMethod _pointerInput = InputMethod.mouse;
  bool _soundWasEnabled = true;
  String? _warmingTheme;
  @visibleForTesting
  bool warmupEnabled = true;
  @visibleForTesting
  int get debugCachedTakes => _cache.length;
  @visibleForTesting
  Future<void>? get debugWarming => _warming;

  bool get enabled => settings[_soundEnabledKey] != false;

  CuelumeTheme get theme => CuelumeThemeName.parse(settings[_soundThemeKey]);

  double get volume {
    final value = settings[_soundVolumeKey];
    return value is num && value.isFinite
        ? value.clamp(0.0, 1.0).toDouble()
        : 1.0;
  }

  void applySettings() {
    final on = enabled;
    if (!on && _soundWasEnabled) _silence();
    _soundWasEnabled = on;
  }

  void notePointer(ui.PointerDeviceKind kind) {
    _pointerInput = switch (kind) {
      ui.PointerDeviceKind.touch => InputMethod.touch,
      ui.PointerDeviceKind.stylus ||
      ui.PointerDeviceKind.invertedStylus => InputMethod.pen,
      ui.PointerDeviceKind.mouse => InputMethod.mouse,
      _ => _pointerInput,
    };
  }

  void play(Cue cue, [SoundPlayOptions? options]) {
    final context = PlayContext(
      direction: options?.direction,
      key: options?.key,
      input:
          options?.input ??
          (cue == Cue.tap ? _pointerInput : null),
      durationMs: _quantizeDuration(options?.durationMs),
    );
    _playInContext(cue, options, context, 'both', null);
  }

  void press(Cue cue, [SoundPlayOptions? options]) {
    final context = PlayContext(
      direction: options?.direction,
      key: options?.key,
      input:
          options?.input ??
          (cue == Cue.tap ? _pointerInput : null),
      durationMs: _quantizeDuration(options?.durationMs),
    );
    _playInContext(cue, options, context, 'press', null);
  }

  void release(Cue cue) {
    _playInContext(cue, null, const PlayContext(), 'release', null);
  }

  double? _quantizeDuration(double? value) {
    if (value == null || !value.isFinite) return null;
    final clamped = value.clamp(300.0, 2000.0);
    return (clamped / 50).round() * 50.0;
  }

  void _playInContext(
    Cue cue,
    SoundPlayOptions? options,
    PlayContext context,
    String part,
    String? gesture,
  ) {
    if (!enabled) return;
    final themeChoice = options?.theme;
    final activeTheme = themeChoice ?? theme;
    final holding = gesture == null ? cue.name : '${cue.name}:$gesture';
    final _SoundPlayed played;
    if (part == 'release') {
      final pressed = _held.remove(holding);
      if (pressed == null) return;
      played = pressed;
    } else {
      // The previous press is over even when this play turns out silent.
      _held.remove(holding);
      final requestedVolume = options?.volume;
      final normalized =
          requestedVolume != null && requestedVolume.isFinite
          ? requestedVolume.clamp(0.0, 1.0).toDouble()
          : 1.0;
      final playVolume = volume * normalized;
      if (playVolume == 0) return;
      final recipe = cuelumeThemes[activeTheme]![cue]!;
      final emphasis = options?.emphasis ?? Emphasis.normal;
      final last = _lastPlayedAt[cue];
      final now = _clock.elapsedMilliseconds;
      final since = last == null ? double.infinity : (now - last).toDouble();
      _lastPlayedAt[cue] = now;
      final int sinceBucket;
      final double effectiveSince;
      if (!isCuelumeCadenceCue(cue) || since >= 220 || since.isInfinite) {
        sinceBucket = -1;
        effectiveSince = double.infinity;
      } else {
        // Quantize only for caching; the cadence curve is smooth and the
        // step is well below what the ear resolves in a UI cue.
        sinceBucket = (since / 13.75).floor().clamp(0, 15);
        effectiveSince = sinceBucket * 13.75;
      }
      final shape = createCuelumeShape(cue, context, emphasis, effectiveSince);
      final walk = recipe.walk;
      final int step;
      if (walk != null && walk.isNotEmpty && since < 1000) {
        step = ((_steps[cue] ?? -1) + 1) % walk.length;
      } else {
        step = 0;
      }
      _steps[cue] = step;
      played = _SoundPlayed(
        cue,
        activeTheme,
        recipe,
        playVolume,
        emphasis,
        context,
        shape,
        step,
        sinceBucket,
      );
      if (part == 'press') _held[holding] = played;
    }
    _renderAndSend(played, part);
  }

  void _renderAndSend(_SoundPlayed played, String part) {
    final recipe = played.recipe;
    final takes = _soundTakeCount(recipe);
    final take = takes == 1 ? 0 : _random.nextInt(takes);
    final key = _soundCacheKey(
      theme: played.theme,
      cue: played.cue,
      emphasis: played.emphasis,
      context: played.context,
      part: part,
      step: played.step,
      sinceBucket: played.sinceBucket,
      take: take,
    );
    var pcm = _cache.remove(key);
    if (pcm == null) {
      final layers = layersFor(
        recipe,
        played.emphasis,
        played.shape,
        played.step,
        part,
        random: _random,
      );
      final audio = CuelumeRenderer.render(recipe, layers, random: _random);
      pcm = audio.toPcm16();
      _remember(key, pcm);
    } else {
      _cache[key] = pcm;
    }
    if (pcm.isEmpty) return;
    final hasNote = recipe.layers.any((layer) => layer.note);
    final fade = part == 'release'
        ? 0
        : (hasNote ? 400 : 80);
    unawaited(
      _invoke('soundPlay', {
        'key': played.cue.name,
        'pcm': pcm,
        'volume': played.volume,
        'fadeMs': fade,
      }),
    );
  }

  void _remember(String key, Uint8List pcm) {
    _cache[key] = pcm;
    _cacheBytes += pcm.length;
    while (_cache.length > _maxCacheEntries ||
        _cacheBytes > _maxCacheBytes) {
      final oldest = _cache.keys.first;
      final removed = _cache.remove(oldest);
      if (removed != null) _cacheBytes -= removed.length;
    }
  }

  Future<void> _invoke(String method, [Object? arguments]) async {
    try {
      await bridge.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      // Hosts other than Android have no native audio output.
    } on PlatformException {
      // Audio output can be unavailable; reading itself must keep working.
    }
  }

  void _silence() {
    unawaited(_invoke('soundSilence'));
  }

  /// Plays one keystroke for a text edit; mirrors Cuelume's typing rules:
  /// only single-character edits, no IME composition, max one cue per 40 ms.
  void typing(String before, String after, {bool multiline = false}) {
    if (!enabled || after == before) return;
    KeyRole? key;
    if (after.length == before.length + 1) {
      final inserted = after.codeUnitAt(after.length - 1);
      if (inserted == 0x0a) {
        if (!multiline) return;
        key = KeyRole.enter;
      } else if (inserted == 0x20) {
        key = KeyRole.space;
      } else {
        key = KeyRole.printable;
      }
    } else if (after.length == before.length - 1) {
      key = KeyRole.delete;
    } else {
      return;
    }
    final now = _clock.elapsedMilliseconds;
    if (now - _lastTypeAt < 40) return;
    _lastTypeAt = now;
    play(Cue.type, SoundPlayOptions(key: key));
  }

  /// Renders the common cues for the active theme off the UI thread so the
  /// first taps of a session do not pay for synthesis or room setup.
  void warmUp() {
    if (!warmupEnabled || !enabled) return;
    final active = theme;
    if (_warmingTheme == active.id) return;
    _warmingTheme = active.id;
    _warming = _warmUpInBackground(active);
    unawaited(_warming);
  }

  Future<void> _warmUpInBackground(CuelumeTheme active) async {
    try {
      final entries = await compute(_soundWarmupWorker, active.id);
      for (final entry in entries.entries) {
        if (!_cache.containsKey(entry.key)) {
          _remember(entry.key, entry.value);
        }
      }
    } catch (_) {
      // Pre-rendering is an optimization; cues still render on demand.
      _warmingTheme = null;
    }
  }
}

Future<Map<String, Uint8List>> _soundWarmupWorker(String themeId) async {
  final active = CuelumeThemeName.parse(themeId);
  final result = <String, Uint8List>{};
  final random = Random(7);
  for (final cue in Cue.values) {
    final recipe = cuelumeThemes[active]![cue]!;
    final takes = _soundTakeCount(recipe);
    final emphases = const [Emphasis.subtle, Emphasis.normal];
    for (final emphasis in emphases) {
      final contexts = <PlayContext>[
        if (cue == Cue.tap) ...const [
          PlayContext(input: InputMethod.mouse),
          PlayContext(input: InputMethod.touch),
          PlayContext(input: InputMethod.pen),
        ],
        if (cue != Cue.tap) const PlayContext(),
        if (cue == Cue.navigate)
          const PlayContext(direction: Direction.forward),
        if (cue == Cue.navigate)
          const PlayContext(direction: Direction.back),
      ];
      for (final context in contexts) {
        final shape = createCuelumeShape(
          cue,
          context,
          emphasis,
          double.infinity,
        );
        for (var take = 0; take < takes; take++) {
          final key = _soundCacheKey(
            theme: active,
            cue: cue,
            emphasis: emphasis,
            context: context,
            part: 'both',
            step: 0,
            sinceBucket: -1,
            take: take,
          );
          final layers = layersFor(
            recipe,
            emphasis,
            shape,
            0,
            'both',
            random: random,
          );
          final audio = CuelumeRenderer.render(recipe, layers, random: random);
          result[key] = audio.toPcm16();
        }
      }
    }
  }
  return result;
}

final leafSound = _LeafSound();

/// Persists the sound toggle with rollback, and silences output immediately.
bool _storeSoundEnabled(bool next) {
  final had = settings.containsKey(_soundEnabledKey);
  final before = settings[_soundEnabledKey];
  settings[_soundEnabledKey] = next;
  if (persist()) {
    leafSound.applySettings();
    return true;
  }
  if (had) {
    settings[_soundEnabledKey] = before;
  } else {
    settings.remove(_soundEnabledKey);
  }
  return false;
}

const _soundThemeChoices = <(CuelumeTheme, String, String)>[
  (CuelumeTheme.warm, '温润', '玻璃、木质与轻柔木槌'),
  (CuelumeTheme.mech, '机械', '精密锁扣、棘轮与击打金属'),
  (CuelumeTheme.bubble, '水泡', '敲击、水滴与气泡'),
  (CuelumeTheme.press, '按压', '触控板轻响与深沉共鸣'),
];

Future<void> _soundOptions(BuildContext context) async {
  await _bookPanel<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) {
        final active = leafSound.theme;
        final currentVolume = leafSound.volume;
        void pickTheme(CuelumeTheme next) {
          final had = settings.containsKey(_soundThemeKey);
          final before = settings[_soundThemeKey];
          settings[_soundThemeKey] = next.id;
          if (!persist()) {
            if (had) {
              settings[_soundThemeKey] = before;
            } else {
              settings.remove(_soundThemeKey);
            }
            update(() {});
            leafSound.play(Cue.error, const SoundPlayOptions(emphasis: Emphasis.subtle));
            return;
          }
          update(() {});
          leafHaptics.play(LeafHapticIntent.optionToggle);
          leafSound.play(Cue.select, SoundPlayOptions(theme: next));
          leafSound.warmUp();
        }

        void commitVolume(double value) {
          final had = settings.containsKey(_soundVolumeKey);
          final before = settings[_soundVolumeKey];
          settings[_soundVolumeKey] = value;
          if (!persist()) {
            if (had) {
              settings[_soundVolumeKey] = before;
            } else {
              settings.remove(_soundVolumeKey);
            }
          }
          update(() {});
          leafSound.play(Cue.select, const SoundPlayOptions(emphasis: Emphasis.subtle));
        }

        final separator = LeafColors.border.resolveFrom(ctx);
        final secondary = CupertinoColors.secondaryLabel.resolveFrom(ctx);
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
                        child: Text('交互音效', style: LeafTypography.sheetTitle),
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
                            '开启交互音效',
                            style: TextStyle(
                              fontSize: 16,
                              color: LeafColors.foreground.resolveFrom(ctx),
                            ),
                          ),
                        ),
                        CupertinoSwitch(
                          key: const ValueKey('sound-enabled'),
                          value: leafSound.enabled,
                          onChanged: (v) {
                            if (!_storeSoundEnabled(v)) return;
                            update(() {});
                            leafHaptics.play(
                              v
                                  ? LeafHapticIntent.switchOn
                                  : LeafHapticIntent.switchOff,
                            );
                            if (v) {
                              leafSound.play(
                                Cue.select,
                                const SoundPlayOptions(
                                  emphasis: Emphasis.subtle,
                                ),
                              );
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '轻点、翻页、输入与完成操作时给予声音反馈；关闭后立即静音。',
                    style: TextStyle(fontSize: 13, height: 1.4, color: secondary),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '音效风格',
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
                          i < _soundThemeChoices.length;
                          i++
                        ) ...[
                          if (i > 0)
                            Container(height: 1, color: separator),
                          Builder(
                            builder: (rowContext) {
                              final (value, title, detail) =
                                  _soundThemeChoices[i];
                              final selected = value == active;
                              return CupertinoButton(
                                key: ValueKey('sound-theme-${value.id}'),
                                padding: EdgeInsets.zero,
                                minimumSize: const Size.square(44),
                                onPressed: () => pickTheme(value),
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
                                      if (selected)
                                        const LeafIcon.fromData(
                                          CupertinoIcons.check_mark,
                                          tone: LeafIconTone.accent,
                                          size: 18,
                                        ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '音量',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: secondary,
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: CupertinoSlider(
                          key: const ValueKey('sound-volume'),
                          value: currentVolume,
                          min: 0,
                          max: 1,
                          divisions: 20,
                          onChanged: (v) {
                            final tick = (v * 20).round();
                            if (tick != (currentVolume * 20).round()) {
                              leafHaptics.play(LeafHapticIntent.sliderTick);
                            }
                            settings[_soundVolumeKey] = v;
                            update(() {});
                          },
                          onChangeEnd: commitVolume,
                        ),
                      ),
                      SizedBox(
                        width: 46,
                        child: Text(
                          '${(currentVolume * 100).round()}%',
                          textAlign: TextAlign.end,
                          style: TextStyle(
                            fontSize: 14,
                            color: secondary,
                            fontFeatures: LeafTypography.numbers,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}
