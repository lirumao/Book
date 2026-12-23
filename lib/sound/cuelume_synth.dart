// Dart port of Cuelume's interaction sound palette and offline synthesis.
//
// Derived from Cuelume 0.2.10 (https://github.com/danielwh2/cuelume),
// Copyright (c) 2026 Daniel Belyi, licensed under the MIT License.
// The original engine renders Web Audio nodes in a browser; this port renders
// the same layers, envelopes, RBJ biquads, room convolution and output stage
// to PCM offline, following upstream scripts/sound.mjs. No audio files are
// bundled and no network access is used.

library cuelume_synth;

import 'dart:math' as math;
import 'dart:typed_data';

part 'cuelume_recipes.dart';

enum Cue {
  tap,
  type,
  select,
  toggle,
  open,
  close,
  navigate,
  success,
  error,
  warning,
  loading,
  ready,
  attention,
  count,
}

enum Emphasis { subtle, normal, strong }

enum CuelumeTheme { warm, mech, bubble, press }

extension CuelumeThemeName on CuelumeTheme {
  String get id => switch (this) {
    CuelumeTheme.warm => 'default',
    CuelumeTheme.mech => 'mech',
    CuelumeTheme.bubble => 'bubble',
    CuelumeTheme.press => 'press',
  };

  static CuelumeTheme parse(Object? value) => switch (value) {
    'mech' => CuelumeTheme.mech,
    'bubble' => CuelumeTheme.bubble,
    'press' => CuelumeTheme.press,
    _ => CuelumeTheme.warm,
  };
}

enum Direction { forward, back }

enum KeyRole { printable, space, delete, enter }

enum InputMethod { mouse, touch, pen, keyboard }

enum LayerKind { tone, noise }

enum FilterType { lowpass, highpass, bandpass }

/// One tone or one burst of filtered noise, shaped by an attack/decay envelope.
class SoundLayer {
  const SoundLayer.tone(
    this.frequency,
    this.attack,
    this.decay,
    this.peak, {
    this.glideTo,
    this.glideTime,
    this.offset,
    this.from,
    this.note = false,
    this.stretch = false,
  }) : kind = LayerKind.tone,
       waveform = 'sine',
       filterType = FilterType.lowpass,
       filterFrequency = 0,
       filterQ = null;

  const SoundLayer.noise(
    this.filterType,
    this.filterFrequency,
    this.attack,
    this.decay,
    this.peak, {
    this.filterQ,
    this.glideTo,
    this.glideTime,
    this.offset,
    this.from,
    this.stretch = false,
    this.note = false,
  }) : kind = LayerKind.noise,
       waveform = 'sine',
       frequency = 0;

  final LayerKind kind;
  final String waveform;
  final double frequency;
  final FilterType filterType;
  final double filterFrequency;
  final double? filterQ;
  final double? offset;
  final double attack;
  final double decay;
  final double peak;
  final double? glideTo;
  final double? glideTime;
  final Emphasis? from;
  final bool stretch;
  final bool note;

  SoundLayer _shaped({
    required double frequency,
    required double? glideTo,
    required double peak,
    required double decay,
    required double offset,
    required double attack,
    required double? glideTime,
  }) => SoundLayer._raw(
    kind: kind,
    waveform: waveform,
    frequency: kind == LayerKind.tone ? frequency : this.frequency,
    filterType: filterType,
    filterFrequency: kind == LayerKind.noise ? frequency : filterFrequency,
    filterQ: filterQ,
    offset: offset,
    attack: attack,
    decay: decay,
    peak: peak,
    glideTo: glideTo,
    glideTime: glideTime,
    from: from,
    stretch: stretch,
    note: note,
  );

  const SoundLayer._raw({
    required this.kind,
    required this.waveform,
    required this.frequency,
    required this.filterType,
    required this.filterFrequency,
    required this.filterQ,
    required this.offset,
    required this.attack,
    required this.decay,
    required this.peak,
    required this.glideTo,
    required this.glideTime,
    required this.from,
    required this.stretch,
    required this.note,
  });
}

class Variation {
  const Variation({required this.pitch, required this.level});
  final double pitch;
  final double level;
}

class SoundRecipe {
  const SoundRecipe({
    required this.masterGain,
    required this.layers,
    this.release,
    this.room,
    this.vary,
    this.walk,
  });

  final double masterGain;
  final List<SoundLayer> layers;
  final List<SoundLayer>? release;
  final double? room;
  final Variation? vary;
  final List<int>? walk;

  SoundRecipe withoutVariation() => SoundRecipe(
    masterGain: masterGain,
    layers: layers,
    release: release,
    room: room,
    walk: walk,
  );
}

/// Shape context for one play, mirroring Cuelume's `contextFrom(options)`.
class PlayContext {
  const PlayContext({
    this.direction,
    this.key,
    this.input,
    this.durationMs,
  });

  final Direction? direction;
  final KeyRole? key;
  final InputMethod? input;
  final double? durationMs;
}

/// Combined shape factors for one play of a cue.
class CuelumeShape {
  const CuelumeShape({
    this.pitch = 1,
    this.level = 1,
    this.length = 1,
    this.bright = 1,
    this.tail = 1,
    this.sweep = 1,
    this.time = 1,
  });

  final double pitch,
      level,
      length,
      bright,
      tail,
      sweep,
      time;

  CuelumeShape multiplied(CuelumeShape other) => CuelumeShape(
    pitch: pitch * other.pitch,
    level: level * other.level,
    length: length * other.length,
    bright: bright * other.bright,
    tail: tail * other.tail,
    sweep: sweep * other.sweep,
    time: time * other.time,
  );
}

const _emphasisShapes = <Emphasis, CuelumeShape>{
  Emphasis.subtle: CuelumeShape(level: 0.8, length: 0.85, bright: 0.75),
  Emphasis.normal: CuelumeShape(),
  Emphasis.strong: CuelumeShape(
    pitch: 0.98,
    level: 1.08,
    length: 1.2,
    bright: 1.1,
  ),
};

const _emphasisRank = <Emphasis, int>{
  Emphasis.subtle: 0,
  Emphasis.normal: 1,
  Emphasis.strong: 2,
};

const _keyShapes = <KeyRole, CuelumeShape>{
  KeyRole.printable: CuelumeShape(),
  KeyRole.space: CuelumeShape(pitch: 0.86, level: 1.08, length: 1.15),
  KeyRole.delete: CuelumeShape(pitch: 0.92, level: 0.9, bright: 0.8),
  KeyRole.enter: CuelumeShape(pitch: 0.8, level: 1.12, length: 1.25),
};

const _inputShapes = <InputMethod, CuelumeShape>{
  InputMethod.mouse: CuelumeShape(),
  InputMethod.touch: CuelumeShape(pitch: 0.97, level: 0.92, bright: 0.45),
  InputMethod.pen: CuelumeShape(pitch: 1.02, bright: 1.3),
  InputMethod.keyboard: CuelumeShape(pitch: 0.94, length: 0.85, bright: 0.7),
};

const _directionStep = 0.05;
const _fastMs = 70.0;
const _slowMs = 220.0;
const _countMs = 800.0;
const _countMinMs = 300.0;
const _countMaxMs = 2000.0;
const _brightHz = 2500.0;

const _cadenceCues = <Cue>{
  Cue.type,
  Cue.select,
  Cue.tap,
  Cue.toggle,
  Cue.navigate,
};

const _reversible = <Cue>{Cue.navigate, Cue.toggle, Cue.count};

bool isCuelumeCadenceCue(Cue cue) => _cadenceCues.contains(cue);

CuelumeShape createCuelumeShape(
  Cue sound,
  PlayContext context,
  Emphasis emphasis,
  double sinceLastMs,
) {
  var shape = _emphasisShapes[emphasis]!;
  if (_cadenceCues.contains(sound)) {
    final speed = ((_slowMs - sinceLastMs) / (_slowMs - _fastMs)).clamp(
      0.0,
      1.0,
    );
    shape = shape.multiplied(
      CuelumeShape(
        level: 1 - 0.22 * speed,
        length: 1 - 0.25 * speed,
        bright: 1 - 0.2 * speed,
        tail: 1 - 0.8 * speed,
      ),
    );
  }
  if (sound == Cue.type && context.key != null) {
    shape = shape.multiplied(_keyShapes[context.key]!);
  }
  if (sound == Cue.tap && context.input != null) {
    shape = shape.multiplied(_inputShapes[context.input]!);
  }
  if (sound == Cue.select && context.direction != null) {
    shape = shape.multiplied(
      CuelumeShape(
        pitch: 1 + _directionStep * (context.direction == Direction.forward ? 1 : -1),
      ),
    );
  }
  if (sound == Cue.count && context.durationMs != null) {
    shape = shape.multiplied(
      CuelumeShape(
        time: context.durationMs!.clamp(_countMinMs, _countMaxMs) / _countMs,
      ),
    );
  }
  if (_reversible.contains(sound) && context.direction == Direction.back) {
    shape = shape.multiplied(const CuelumeShape(sweep: -1));
  }
  return shape;
}

class _LayerFactors {
  const _LayerFactors(this.pitch, this.gain, this.length);
  final double pitch, gain, length;
}

_LayerFactors _layerFactors(SoundLayer layer, CuelumeShape shape) {
  final frequency = layer.kind == LayerKind.tone
      ? layer.frequency
      : layer.filterFrequency;
  final gain =
      shape.level *
      (frequency >= _brightHz ? shape.bright : 1) *
      ((layer.offset ?? 0) > 0 ? shape.tail : 1);
  return _LayerFactors(
    shape.pitch.clamp(0.75, 1.25),
    gain.clamp(0.0, 1.5),
    shape.length.clamp(0.6, 1.6),
  );
}

double _nudge(math.Random random, double amount) =>
    1 + (random.nextDouble() * 2 - 1) * amount;

const _decayJitter = 0.1;
const _modeJitter = 0.005;
const releaseGap = 0.09;

List<SoundLayer> _arrangement(List<SoundLayer> layers, Emphasis emphasis) {
  final rank = _emphasisRank[emphasis]!;
  return layers
      .where((layer) => rank >= _emphasisRank[layer.from ?? Emphasis.subtle]!)
      .toList(growable: false);
}

SoundLayer _shapedLayer(
  SoundLayer layer,
  CuelumeShape shape,
  double strikePitch,
  double strikeForce,
  Variation? vary,
  double walk,
  math.Random random,
) {
  final factors = _layerFactors(layer, shape);
  final tune = layer.kind == LayerKind.tone
      ? (vary != null ? _nudge(random, _modeJitter) : 1.0)
      : strikeForce;
  final pitch = factors.pitch * strikePitch * tune * (layer.note ? walk : 1);
  final peak = layer.peak * factors.gain * strikeForce;
  final stretch = layer.stretch ? shape.time : 1.0;
  final decay =
      layer.decay *
      factors.length *
      stretch *
      (vary != null ? _nudge(random, _decayJitter) : 1.0);
  final start = layer.kind == LayerKind.tone
      ? layer.frequency
      : layer.filterFrequency;
  final reversed = shape.sweep < 0 && layer.glideTo != null;
  final from = reversed ? layer.glideTo! : start;
  final to = reversed ? start : layer.glideTo;
  final glideTo = to == null ? null : to * pitch;
  final offset = (layer.offset ?? 0) * shape.time;
  final attack = layer.attack * stretch;
  final glideTime = layer.glideTime == null ? null : layer.glideTime! * stretch;
  return layer._shaped(
    frequency: from * pitch,
    glideTo: glideTo,
    peak: peak,
    decay: decay,
    offset: offset,
    attack: attack,
    glideTime: glideTime,
  );
}

/// The layers one part of a play sounds, mirroring upstream `layersFor`.
List<SoundLayer> layersFor(
  SoundRecipe recipe,
  Emphasis emphasis,
  CuelumeShape shape,
  int step,
  String part, {
  math.Random? random,
}) {
  final parts = <(List<SoundLayer>, double)>[];
  if (part != 'release') parts.add((recipe.layers, 0));
  if (part != 'press' && recipe.release != null) {
    parts.add((recipe.release!, part == 'both' ? releaseGap : 0));
  }
  final walkSteps = recipe.walk;
  final semitones = walkSteps != null && step >= 0 && step < walkSteps.length
      ? walkSteps[step]
      : 0;
  final walk = math.pow(2, semitones / 12).toDouble();
  final vary = recipe.vary;
  final rand = random ?? math.Random();
  final strikePitch = vary != null ? _nudge(rand, vary.pitch) : 1.0;
  final strikeForce = vary != null ? _nudge(rand, vary.level) : 1.0;
  final result = <SoundLayer>[];
  for (final (partLayers, delay) in parts) {
    for (final layer in _arrangement(partLayers, emphasis)) {
      final bent = _shapedLayer(
        layer,
        shape,
        strikePitch,
        strikeForce,
        vary,
        walk,
        rand,
      );
      result.add(
        bent._shaped(
          frequency: bent.kind == LayerKind.tone
              ? bent.frequency
              : bent.filterFrequency,
          glideTo: bent.glideTo,
          peak: bent.peak,
          decay: bent.decay,
          offset: (bent.offset ?? 0) + delay,
          attack: bent.attack,
          glideTime: bent.glideTime,
        ),
      );
    }
  }
  return result;
}

class CuelumeAudio {
  const CuelumeAudio(this.left, this.right);
  final Float64List left;
  final Float64List right;

  int get frames => left.length;
  bool get isEmpty => left.isEmpty;

  double peak() {
    var peak = 0.0;
    for (var i = 0; i < left.length; i++) {
      final l = left[i].abs();
      if (l > peak) peak = l;
      final r = right[i].abs();
      if (r > peak) peak = r;
    }
    return peak;
  }

  /// 16-bit little-endian stereo PCM, interleaved, as Android AudioTrack reads.
  Uint8List toPcm16() {
    final bytes = Uint8List(left.length * 4);
    final data = ByteData.view(bytes.buffer);
    var offset = 0;
    for (var i = 0; i < left.length; i++) {
      data.setInt16(offset, _quantize(left[i]), Endian.little);
      data.setInt16(offset + 2, _quantize(right[i]), Endian.little);
      offset += 4;
    }
    return bytes;
  }

  static int _quantize(double v) {
    final q = (v * 32767).round();
    return q < -32768 ? -32768 : (q > 32767 ? 32767 : q);
  }
}

/// Offline synthesis that mirrors Cuelume's output bus.
class CuelumeRenderer {
  static const sampleRate = 48000;
  static const _sourceStopPadding = 0.05;
  static const _decayDb = 60.0;
  static const _outputGain = 5.8;
  static const _subsonicHz = 40.0;
  static const _noiseSeconds = 2.0;
  static const _roomSeconds = 0.25;
  static const _roomPredelay = 0.008;
  static const _roomLowpass = 3500.0;
  static const _roomSend = 0.08;
  static const _roomDecayDb = 60.0;
  static const _roomSeeds = [3110, 5639];
  static const _roomReflectionsPerSecond = 48000;
  static const _flatQ = -3.0;

  static double fallTime(double decay) =>
      decay / ((_decayDb / 20) * math.ln10);

  static final Float64List _noise = _makeNoise();
  static final List<Float64List> _rooms = [
    for (final seed in _roomSeeds) _makeRoom(seed),
  ];
  static final Map<String, _Spectrum> _roomSpectra = {};
  static final List<String> _roomSpectrumOrder = [];

  static int _imul32(int a, int b) {
    a &= 0xffffffff;
    b &= 0xffffffff;
    final lo = (a & 0xffff) * b;
    final hi = ((a >> 16) * b) & 0xffff;
    return (lo + (hi << 16)) & 0xffffffff;
  }

  static ({int state, double value}) _seededStep(int state) {
    state = (state + 0x6d2b79f5) & 0xffffffff;
    var mixed = _imul32(state ^ (state >> 15), 1 | state);
    mixed =
        ((mixed + _imul32(mixed ^ (mixed >> 7), 61 | mixed)) ^ mixed) &
        0xffffffff;
    final value = ((mixed ^ (mixed >> 14)) & 0xffffffff) / 4294967296.0;
    return (state: state, value: value);
  }

  static Float64List _makeNoise() {
    final data = Float64List((_noiseSeconds * sampleRate).floor());
    var state = 1, index = 0;
    while (index < data.length) {
      final step = _seededStep(state);
      state = step.state;
      data[index++] = 2 * step.value - 1;
    }
    return data;
  }

  static Float64List _makeRoom(int seed) {
    final length = math.max(1, (_roomSeconds * sampleRate).floor());
    final data = Float64List(length);
    final fall = (_roomDecayDb / 20) * math.ln10;
    final count = (_roomSeconds * _roomReflectionsPerSecond).floor();
    final reflections = Float64List(count);
    var energy = 0.0, state = seed;
    for (var i = 0; i < count; i++) {
      final t = i / _roomReflectionsPerSecond;
      var value = 0.0;
      if (t >= _roomPredelay) {
        final step = _seededStep(state);
        state = step.state;
        value = (2 * step.value - 1) * math.exp((-fall * t) / _roomSeconds);
      }
      reflections[i] = value;
      energy += value * value;
    }
    final scale = 1 / math.sqrt(energy);
    for (var i = 0; i < count; i++) {
      final at = (i / _roomReflectionsPerSecond) * sampleRate;
      final sample = at.floor();
      final late = at - sample;
      if (sample < data.length) {
        data[sample] += reflections[i] * scale * (1 - late);
      }
      if (sample + 1 < data.length) {
        data[sample + 1] += reflections[i] * scale * late;
      }
    }
    return _filter(data, _biquad(FilterType.lowpass, _roomLowpass, _flatQ));
  }

  static List<double> _biquad(FilterType type, double frequency, double q) {
    final w = (2 * math.pi * math.min(frequency, sampleRate / 2 - 1)) /
        sampleRate;
    final c = math.cos(w), s = math.sin(w);
    if (type == FilterType.bandpass) {
      final a = s / (2 * q), a0 = 1 + a;
      return [a / a0, 0, -a / a0, (-2 * c) / a0, (1 - a) / a0];
    }
    final a = s / (2 * math.pow(10, q / 20));
    final b = type == FilterType.lowpass
        ? [(1 - c) / 2, 1 - c, (1 - c) / 2]
        : [(1 + c) / 2, -(1 + c), (1 + c) / 2];
    final a0 = 1 + a;
    return [b[0] / a0, b[1] / a0, b[2] / a0, (-2 * c) / a0, (1 - a) / a0];
  }

  static Float64List _filter(Float64List x, List<double> k) {
    final y = Float64List(x.length);
    var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0;
    final k0 = k[0], k1 = k[1], k2 = k[2], k3 = k[3], k4 = k[4];
    for (var i = 0; i < x.length; i++) {
      final value = k0 * x[i] + k1 * x1 + k2 * x2 - k3 * y1 - k4 * y2;
      x2 = x1;
      x1 = x[i];
      y2 = y1;
      y1 = value;
      y[i] = value;
    }
    return y;
  }

  static double _expAt(
    double v0,
    double v1,
    double t0,
    double t1,
    double t,
  ) => t <= t0
      ? v0
      : t >= t1
      ? v1
      : v0 * math.pow(v1 / v0, (t - t0) / (t1 - t0));

  static double _envAt(SoundLayer layer, double t) {
    if (t < 0) return 0;
    if (t < layer.attack) return layer.peak * t / layer.attack;
    return layer.peak *
        math.exp((layer.attack - t) / fallTime(layer.decay));
  }

  static double _pitchAt(SoundLayer layer, double from, double t) {
    final glideTo = layer.glideTo;
    if (glideTo == null) return from;
    return _expAt(
      from,
      glideTo,
      0,
      layer.glideTime ?? (layer.attack + layer.decay),
      t,
    );
  }

  static void _addLayer(
    Float64List out,
    SoundLayer layer,
    math.Random random,
  ) {
    final start = ((layer.offset ?? 0) * sampleRate).round();
    final n = ((layer.attack + layer.decay + _sourceStopPadding) * sampleRate)
        .round();
    final from = layer.kind == LayerKind.tone
        ? layer.frequency
        : layer.filterFrequency;
    final noiseFrom = (random.nextDouble() * _noise.length).floor();
    var phase = 0.0, x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0;
    var k = const <double>[];
    for (var i = 0; i < n && start + i < out.length; i++) {
      final t = i / sampleRate;
      final g = _envAt(layer, t);
      if (layer.kind == LayerKind.tone) {
        phase += (2 * math.pi * _pitchAt(layer, from, t)) / sampleRate;
        out[start + i] += g * math.sin(phase);
      } else {
        if (i % 32 == 0) {
          k = _biquad(
            layer.filterType,
            _pitchAt(layer, from, t),
            layer.filterQ ?? 1,
          );
        }
        final x = _noise[(noiseFrom + i) % _noise.length];
        final y = k[0] * x + k[1] * x1 + k[2] * x2 - k[3] * y1 - k[4] * y2;
        x2 = x1;
        x1 = x;
        y2 = y1;
        y1 = y;
        out[start + i] += g * y;
      }
    }
  }

  static void _fft(Float64List re, Float64List im) {
    final n = re.length;
    var j = 0;
    for (var i = 1; i < n; i++) {
      var bit = n >> 1;
      for (; (j & bit) != 0; bit >>= 1) {
        j ^= bit;
      }
      j ^= bit;
      if (i < j) {
        final tr = re[i];
        re[i] = re[j];
        re[j] = tr;
        final ti = im[i];
        im[i] = im[j];
        im[j] = ti;
      }
    }
    for (var len = 2; len <= n; len <<= 1) {
      final a = (-2 * math.pi) / len;
      final half = len >> 1;
      for (var i = 0; i < n; i += len) {
        for (var k = 0; k < half; k++) {
          final c = math.cos(a * k), s = math.sin(a * k);
          final u = i + k, v = u + half;
          final tr = re[v] * c - im[v] * s;
          final ti = re[v] * s + im[v] * c;
          re[v] = re[u] - tr;
          im[v] = im[u] - ti;
          re[u] += tr;
          im[u] += ti;
        }
      }
    }
  }

  static int _fftSize(int needed) {
    var n = 1;
    while (n < needed) {
      n <<= 1;
    }
    return n;
  }

  static _Spectrum _roomSpectrum(int channel, int n) {
    final key = '$channel:$n';
    final cached = _roomSpectra[key];
    if (cached != null) return cached;
    final impulse = _rooms[channel];
    final re = Float64List(n), im = Float64List(n);
    re.setAll(0, impulse);
    _fft(re, im);
    final spectrum = _Spectrum(re, im);
    _roomSpectra[key] = spectrum;
    _roomSpectrumOrder.add(key);
    while (_roomSpectrumOrder.length > 4) {
      _roomSpectra.remove(_roomSpectrumOrder.removeAt(0));
    }
    return spectrum;
  }

  static Float64List _convolve(Float64List x, int channel) {
    final impulse = _rooms[channel];
    final n = _fftSize(x.length + impulse.length);
    final ar = Float64List(n), ai = Float64List(n);
    ar.setAll(0, x);
    _fft(ar, ai);
    final room = _roomSpectrum(channel, n);
    final br = room.re, bi = room.im;
    for (var i = 0; i < n; i++) {
      final r = ar[i] * br[i] - ai[i] * bi[i];
      final im = ar[i] * bi[i] + ai[i] * br[i];
      ar[i] = r;
      ai[i] = -im;
    }
    _fft(ar, ai);
    final y = Float64List(x.length);
    final inv = 1.0 / n;
    for (var i = 0; i < x.length; i++) {
      y[i] = ar[i] * inv;
    }
    return y;
  }

  /// Renders [layers] for [recipe] to stereo float PCM with the shared room
  /// and subsonic cut already applied. Caller applies per-play volume.
  static CuelumeAudio render(
    SoundRecipe recipe,
    List<SoundLayer> layers, {
    math.Random? random,
  }) {
    if (layers.isEmpty) {
      return CuelumeAudio(Float64List(0), Float64List(0));
    }
    var end = 0.0;
    for (final layer in layers) {
      final layerEnd =
          (layer.offset ?? 0) +
          layer.attack +
          layer.decay +
          _sourceStopPadding;
      if (layerEnd > end) end = layerEnd;
    }
    end += _roomSeconds + 0.05;
    final dry = Float64List((end * sampleRate).ceil());
    final rand = random ?? math.Random();
    for (final layer in layers) {
      _addLayer(dry, layer, rand);
    }
    final gain = recipe.masterGain * _outputGain;
    final send = _roomSend * (recipe.room ?? 1);
    final wetLeft = _convolve(dry, 0);
    final wetRight = _convolve(dry, 1);
    final left = Float64List(dry.length), right = Float64List(dry.length);
    for (var i = 0; i < dry.length; i++) {
      left[i] = (dry[i] + wetLeft[i] * send) * gain;
      right[i] = (dry[i] + wetRight[i] * send) * gain;
    }
    final subsonic = _biquad(FilterType.highpass, _subsonicHz, _flatQ);
    return CuelumeAudio(
      _filter(left, subsonic),
      _filter(right, subsonic),
    );
  }
}

class _Spectrum {
  const _Spectrum(this.re, this.im);
  final Float64List re, im;
}
