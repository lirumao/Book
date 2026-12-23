// Generated from Cuelume 0.2.10 recipe definitions (MIT License, Copyright (c) 2026 Daniel Belyi).
// Source: https://github.com/danielwh2/cuelume (src/sounds/{recipes,mech,bubble,press}.ts).
// Keep the upstream copyright and license notice when redistributing.

part of 'cuelume_synth.dart';

const _normal = Emphasis.normal;
const _strong = Emphasis.strong;
const _bandpass = FilterType.bandpass;
const _lowpass = FilterType.lowpass;

const Map<CuelumeTheme, Map<Cue, SoundRecipe>> cuelumeThemes = <CuelumeTheme, Map<Cue, SoundRecipe>>{
  CuelumeTheme.warm: <Cue, SoundRecipe>{
      Cue.tap: SoundRecipe(
        masterGain: 0.39,
        layers: [
          SoundLayer.noise(_bandpass, 4500, 0.001, 0.00242, 0.03, filterQ: 1.2, from: _normal),
          SoundLayer.tone(1174.66, 0.001, 0.18, 0.0135),
          SoundLayer.tone(1180, 0.001, 0.164, 0.008),
          SoundLayer.tone(3242, 0.001, 0.0827, 0.0055),
          SoundLayer.tone(480, 0.001, 0.0261, 0.02, glideTo: 300, glideTime: 0.018, from: _normal),
          SoundLayer.tone(587.33, 0.002, 0.246, 0.009, from: _strong),
          SoundLayer.tone(240, 0.001, 0.0489, 0.014, glideTo: 150, glideTime: 0.018, from: _strong),
        ],
        vary: Variation(pitch: 0.012, level: 0.12),
      ),
      Cue.type: SoundRecipe(
        masterGain: 0.375,
        layers: [
          SoundLayer.noise(_bandpass, 3900, 0.001, 0.00517, 0.08, filterQ: 0.8),
          SoundLayer.noise(_bandpass, 1550, 0.001, 0.0144, 0.22, filterQ: 3.5, from: _normal),
          SoundLayer.noise(_bandpass, 310, 0.002, 0.0254, 0.35, filterQ: 2.5),
          SoundLayer.noise(_bandpass, 140, 0.002, 0.037, 0.45, filterQ: 2, from: _strong),
        ],
        vary: Variation(pitch: 0.07, level: 0.2),
      ),
      Cue.select: SoundRecipe(
        masterGain: 0.306,
        layers: [
          SoundLayer.noise(_bandpass, 2800, 0.001, 0.00749, 0.16, filterQ: 2.2, from: _normal),
          SoundLayer.tone(664, 0.001, 0.0194, 0.03, glideTo: 415, glideTime: 0.018),
          SoundLayer.tone(332.8, 0.001, 0.0313, 0.025, glideTo: 208, glideTime: 0.018, from: _strong),
        ],
      ),
      Cue.toggle: SoundRecipe(
        masterGain: 0.24,
        layers: [
          SoundLayer.noise(_bandpass, 1830, 0.001, 0.0156, 0.12, filterQ: 1.6),
          SoundLayer.tone(528, 0.001, 0.0339, 0.045, glideTo: 330, glideTime: 0.018),
          SoundLayer.noise(_bandpass, 3150, 0.001, 0.0124, 0.08, filterQ: 1.6, from: _normal),
          SoundLayer.tone(264, 0.001, 0.0375, 0.025, glideTo: 165, glideTime: 0.018, from: _strong),
        ],
      ),
      Cue.open: SoundRecipe(
        masterGain: 0.335,
        layers: [
          SoundLayer.noise(_bandpass, 600, 0.05, 0.0558, 0.168, filterQ: 1.4, glideTo: 1500, glideTime: 0.1),
          SoundLayer.tone(659.25, 0.05, 0.165, 0.015),
          SoundLayer.tone(1318.51, 0.05, 0.0883, 0.005, from: _normal),
          SoundLayer.noise(_lowpass, 250, 0.04, 0.0779, 0.12, filterQ: 0.7, from: _strong),
        ],
      ),
      Cue.close: SoundRecipe(
        masterGain: 0.258,
        layers: [
          SoundLayer.noise(_bandpass, 1400, 0.02, 0.054, 0.216, filterQ: 1.4, glideTo: 540, glideTime: 0.07),
          SoundLayer.tone(261.63, 0.003, 0.104, 0.02),
          SoundLayer.noise(_bandpass, 350, 0.001, 0.0273, 0.2, filterQ: 2, from: _normal),
          SoundLayer.noise(_bandpass, 165, 0.001, 0.0345, 0.3, filterQ: 2, from: _strong),
        ],
      ),
      Cue.success: SoundRecipe(
        masterGain: 0.566,
        layers: [
          SoundLayer.noise(_lowpass, 1500, 0.001, 0.0035, 0.04, filterQ: -3),
          SoundLayer.tone(523.25, 0.003, 0.333, 0.022),
          SoundLayer.tone(2087.7675, 0.003, 0.11795451296543794, 0.0044, from: _normal),
          SoundLayer.tone(783.99, 0.003, 0.391, 0.02),
          SoundLayer.tone(3128.1201, 0.003, 0.13849914285131001, 0.004, from: _normal),
          SoundLayer.tone(1318.51, 0.003, 0.335, 0.014),
          SoundLayer.tone(261.63, 0.003, 0.469, 0.02, from: _strong),
          SoundLayer.tone(1043.9037, 0.003, 0.1661281278702414, 0.004, from: _strong),
        ],
        room: 2,
      ),
      Cue.error: SoundRecipe(
        masterGain: 0.501,
        layers: [
          SoundLayer.noise(_lowpass, 900, 0.001, 0.0035, 0.05, filterQ: -3),
          SoundLayer.tone(293.66, 0.003, 0.138, 0.04),
          SoundLayer.tone(1171.7034, 0.003, 0.04888205041810942, 0.008, from: _normal),
          SoundLayer.tone(698.46, 0.003, 0.106, 0.018),
          SoundLayer.tone(2786.8554000000004, 0.003, 0.03754708220521447, 0.0036, from: _normal),
          SoundLayer.noise(_bandpass, 250, 0.001, 0.0273, 0.2, filterQ: 1.5, from: _strong),
        ],
      ),
      Cue.navigate: SoundRecipe(
        masterGain: 0.322,
        layers: [
          SoundLayer.noise(_bandpass, 400, 0.12, 0.111, 0.18, filterQ: 1.2, glideTo: 1100, glideTime: 0.21),
          SoundLayer.noise(_lowpass, 540, 0.09, 0.109, 0.045, filterQ: 0.7, from: _normal),
          SoundLayer.noise(_lowpass, 230, 0.1, 0.144, 0.1, filterQ: 0.7, from: _strong),
        ],
      ),
      Cue.warning: SoundRecipe(
        masterGain: 0.437,
        layers: [
          SoundLayer.noise(_lowpass, 1200, 0.001, 0.0035, 0.04, filterQ: -3),
          SoundLayer.tone(440, 0.003, 0.163, 0.038),
          SoundLayer.tone(1755.6000000000001, 0.003, 0.057737494334433585, 0.0076, from: _normal),
          SoundLayer.tone(659.25, 0.003, 0.145, 0.03),
          SoundLayer.tone(2630.4075000000003, 0.003, 0.051361574714680176, 0.006, from: _normal),
          SoundLayer.tone(220, 0.003, 0.261, 0.02, from: _strong),
          SoundLayer.tone(877.8000000000001, 0.003, 0.09245083448642433, 0.004, from: _strong),
        ],
      ),
      Cue.loading: SoundRecipe(
        masterGain: 0.106,
        layers: [
          SoundLayer.tone(196, 0.35, 0.969, 0.03),
          SoundLayer.tone(392, 0.35, 0.9, 0.01),
          SoundLayer.noise(_lowpass, 500, 0.35, 0.844, 0.006, filterQ: 0.7, from: _normal),
          SoundLayer.tone(98, 0.35, 1.04, 0.02, from: _strong),
        ],
      ),
      Cue.ready: SoundRecipe(
        masterGain: 0.467,
        layers: [
          SoundLayer.noise(_lowpass, 1500, 0.001, 0.0035, 0.02, filterQ: -3),
          SoundLayer.tone(392, 0.003, 0.497, 0.026),
          SoundLayer.tone(1081.9199999999998, 0.003, 0.23209969897100804, 0.0078, from: _normal),
          SoundLayer.tone(2116.8, 0.003, 0.14030109768491306, 0.0026, from: _normal),
          SoundLayer.tone(393.2, 0.003, 0.462, 0.012),
          SoundLayer.tone(196, 0.003, 0.612, 0.016, from: _strong),
          SoundLayer.tone(540.9599999999999, 0.003, 0.2858048607047423, 0.0048, from: _strong),
          SoundLayer.tone(1058.4, 0.003, 0.172765134372569, 0.0016, from: _strong),
        ],
        room: 2,
      ),
      Cue.attention: SoundRecipe(
        masterGain: 0.551,
        layers: [
          SoundLayer.noise(_lowpass, 2500, 0.001, 0.0035, 0.02, filterQ: -3),
          SoundLayer.tone(880, 0.003, 0.599, 0.018),
          SoundLayer.tone(2428.7999999999997, 0.003, 0.27973384242179844, 0.005399999999999999, from: _normal),
          SoundLayer.tone(4752, 0.003, 0.16909528674700788, 0.0018, from: _normal),
          SoundLayer.tone(882, 0.003, 0.57, 0.01),
          SoundLayer.tone(1318.51, 0.003, 0.559, 0.014),
          SoundLayer.tone(3639.0876, 0.003, 0.26105378616658653, 0.0042, from: _normal),
          SoundLayer.tone(440, 0.003, 0.649, 0.012, from: _strong),
          SoundLayer.tone(1214.3999999999999, 0.003, 0.3030839127408133, 0.0036, from: _strong),
          SoundLayer.tone(2376, 0.003, 0.1832100853068583, 0.0012000000000000001, from: _strong),
        ],
      ),
      Cue.count: SoundRecipe(
        masterGain: 0.336,
        layers: [
          SoundLayer.noise(_bandpass, 700, 0.15, 0.611, 0.05, filterQ: 1.2, glideTo: 1400, glideTime: 0.6, stretch: true),
          SoundLayer.tone(1046.5, 0.15, 0.721, 0.012, stretch: true),
          SoundLayer.noise(_bandpass, 2000, 0.15, 0.652, 0.02, filterQ: 2, glideTo: 3200, glideTime: 0.6, stretch: true, from: _normal),
          SoundLayer.tone(261.63, 0.15, 0.758, 0.015, stretch: true, from: _strong),
        ],
        vary: Variation(pitch: 0.02, level: 0.12),
      ),
  },
  CuelumeTheme.mech: <Cue, SoundRecipe>{
      Cue.tap: SoundRecipe(
        masterGain: 0.964,
        layers: [
          SoundLayer.noise(_bandpass, 2650, 0.001, 0.00413, 0.08, filterQ: 1.5),
          SoundLayer.tone(728, 0.001, 0.0156, 0.02, glideTo: 455, glideTime: 0.018),
          SoundLayer.noise(_bandpass, 4600, 0.001, 0.00222, 0.05, filterQ: 2, from: _normal),
          SoundLayer.noise(_bandpass, 215, 0.001, 0.0216, 0.3, filterQ: 2, from: _strong),
        ],
        vary: Variation(pitch: 0.02, level: 0.1),
      ),
      Cue.type: SoundRecipe(
        masterGain: 0.484,
        layers: [
          SoundLayer.noise(_bandpass, 3000, 0.001, 0.003, 0.1, filterQ: 1.2),
          SoundLayer.noise(_bandpass, 2150, 0.001, 0.00737, 0.18, filterQ: 5, from: _normal),
          SoundLayer.noise(_bandpass, 750, 0.001, 0.00898, 0.22, filterQ: 3),
          SoundLayer.noise(_bandpass, 330, 0.001, 0.0173, 0.3, filterQ: 2.5, from: _strong),
        ],
        vary: Variation(pitch: 0.05, level: 0.15),
      ),
      Cue.select: SoundRecipe(
        masterGain: 0.295,
        layers: [
          SoundLayer.noise(_bandpass, 3650, 0.001, 0.00273, 0.2, filterQ: 3, from: _normal),
          SoundLayer.noise(_bandpass, 1500, 0.001, 0.00762, 0.35, filterQ: 8),
          SoundLayer.tone(1480, 0.001, 0.0433, 0.012),
          SoundLayer.tone(400, 0.001, 0.0188, 0.025, glideTo: 250, glideTime: 0.018, from: _strong),
        ],
      ),
      Cue.toggle: SoundRecipe(
        masterGain: 0.293,
        layers: [
          SoundLayer.noise(_bandpass, 1650, 0.001, 0.00381, 0.14, filterQ: 2),
          SoundLayer.tone(528, 0.001, 0.0288, 0.04, glideTo: 330, glideTime: 0.018),
          SoundLayer.noise(_bandpass, 2650, 0.001, 0.00553, 0.18, filterQ: 3, from: _normal),
          SoundLayer.noise(_bandpass, 250, 0.001, 0.0259, 0.3, filterQ: 2, from: _strong),
        ],
      ),
      Cue.open: SoundRecipe(
        masterGain: 0.869,
        layers: [
          SoundLayer.noise(_bandpass, 2150, 0.001, 0.00375, 0.16, filterQ: 3),
          SoundLayer.noise(_bandpass, 1160, 0.02, 0.031, 0.08, filterQ: 2, glideTo: 2150, glideTime: 0.05),
          SoundLayer.noise(_bandpass, 1330, 0.001, 0.00763, 0.14, filterQ: 5, from: _normal),
          SoundLayer.noise(_bandpass, 290, 0.001, 0.0265, 0.25, filterQ: 2, from: _strong),
        ],
      ),
      Cue.close: SoundRecipe(
        masterGain: 0.96,
        layers: [
          SoundLayer.noise(_bandpass, 2150, 0.015, 0.0288, 0.04, filterQ: 2, glideTo: 1080, glideTime: 0.04),
          SoundLayer.noise(_bandpass, 1000, 0.001, 0.00898, 0.22, filterQ: 4),
          SoundLayer.noise(_bandpass, 3300, 0.001, 0.003, 0.1, filterQ: 2, from: _normal),
          SoundLayer.noise(_bandpass, 180, 0.001, 0.0302, 0.3, filterQ: 2, from: _strong),
        ],
      ),
      Cue.success: SoundRecipe(
        masterGain: 0.662,
        layers: [
          SoundLayer.noise(_lowpass, 2200, 0.001, 0.0035, 0.05, filterQ: -3),
          SoundLayer.tone(698.46, 0.003, 0.121, 0.03),
          SoundLayer.tone(1927.7495999999999, 0.003, 0.05650717017201604, 0.009, from: _normal),
          SoundLayer.tone(3771.6840000000007, 0.003, 0.03415781251483799, 0.003, from: _normal),
          SoundLayer.tone(1046.5, 0.003, 0.149, 0.026),
          SoundLayer.tone(2888.3399999999997, 0.003, 0.06958320955066438, 0.0078, from: _normal),
          SoundLayer.tone(1760, 0.003, 0.106, 0.018),
          SoundLayer.tone(4857.599999999999, 0.003, 0.04950214907631157, 0.005399999999999999, from: _normal),
          SoundLayer.noise(_bandpass, 4150, 0.001, 0.00324, 0.06, filterQ: 2, from: _strong),
        ],
      ),
      Cue.error: SoundRecipe(
        masterGain: 0.59,
        layers: [
          SoundLayer.noise(_bandpass, 430, 0.001, 0.0173, 0.3, filterQ: 4),
          SoundLayer.tone(293.66, 0.003, 0.0678, 0.045),
          SoundLayer.tone(810.5016, 0.003, 0.031662695352584196, 0.0135, from: _normal),
          SoundLayer.tone(1585.7640000000004, 0.003, 0.028, 0.0045, from: _normal),
          SoundLayer.tone(698.46, 0.003, 0.0522, 0.02),
          SoundLayer.tone(1927.7495999999999, 0.003, 0.028, 0.006, from: _normal),
          SoundLayer.tone(3771.6840000000007, 0.003, 0.028, 0.002, from: _normal),
          SoundLayer.noise(_bandpass, 1830, 0.001, 0.006, 0.1, filterQ: 3, from: _normal),
          SoundLayer.noise(_bandpass, 150, 0.001, 0.0345, 0.3, filterQ: 2, from: _strong),
        ],
      ),
      Cue.navigate: SoundRecipe(
        masterGain: 0.804,
        layers: [
          SoundLayer.noise(_bandpass, 750, 0.05, 0.096, 0.1, filterQ: 1.8, glideTo: 1400, glideTime: 0.13),
          SoundLayer.noise(_bandpass, 2500, 0.001, 0.003, 0.1, filterQ: 4, from: _normal),
          SoundLayer.noise(_bandpass, 250, 0.04, 0.109, 0.12, filterQ: 1.5, from: _strong),
        ],
      ),
      Cue.warning: SoundRecipe(
        masterGain: 0.484,
        layers: [
          SoundLayer.noise(_lowpass, 2000, 0.001, 0.0035, 0.05, filterQ: -3),
          SoundLayer.tone(587.33, 0.003, 0.0922, 0.04),
          SoundLayer.tone(1621.0308, 0.003, 0.04305752966826347, 0.012, from: _normal),
          SoundLayer.tone(3171.5820000000003, 0.003, 0.028, 0.004, from: _normal),
          SoundLayer.tone(880, 0.003, 0.0969, 0.03),
          SoundLayer.tone(2428.7999999999997, 0.003, 0.04525243627825087, 0.009, from: _normal),
          SoundLayer.tone(4752, 0.003, 0.028, 0.003, from: _normal),
          SoundLayer.noise(_bandpass, 300, 0.001, 0.0265, 0.25, filterQ: 2, from: _strong),
        ],
      ),
      Cue.loading: SoundRecipe(
        masterGain: 0.223,
        layers: [
          SoundLayer.noise(_bandpass, 500, 0.35, 0.848, 0.03, filterQ: 1),
          SoundLayer.tone(233.08, 0.35, 0.965, 0.015),
          SoundLayer.noise(_bandpass, 1000, 0.35, 0.883, 0.005, filterQ: 2, from: _normal),
          SoundLayer.noise(_lowpass, 250, 0.35, 0.807, 0.04, filterQ: 0.7, from: _strong),
        ],
      ),
      Cue.ready: SoundRecipe(
        masterGain: 0.546,
        layers: [
          SoundLayer.noise(_lowpass, 2000, 0.001, 0.0035, 0.05, filterQ: -3),
          SoundLayer.tone(523.25, 0.003, 0.178, 0.05),
          SoundLayer.tone(1444.1699999999998, 0.003, 0.08312625033569301, 0.015, from: _normal),
          SoundLayer.tone(2825.55, 0.003, 0.050248682873067455, 0.005000000000000001, from: _normal),
          SoundLayer.tone(261.63, 0.003, 0.242, 0.03, from: _strong),
          SoundLayer.tone(722.0988, 0.003, 0.11301434034403209, 0.009, from: _strong),
          SoundLayer.tone(1412.8020000000001, 0.003, 0.06831562502967597, 0.003, from: _strong),
        ],
      ),
      Cue.attention: SoundRecipe(
        masterGain: 0.481,
        layers: [
          SoundLayer.noise(_lowpass, 2500, 0.001, 0.0035, 0.04, filterQ: -3),
          SoundLayer.tone(880, 0.003, 0.231, 0.04),
          SoundLayer.tone(2428.7999999999997, 0.003, 0.10787732487384881, 0.012, from: _normal),
          SoundLayer.tone(4752, 0.003, 0.0652103693465089, 0.004, from: _normal),
          SoundLayer.tone(1318.51, 0.003, 0.242, 0.03),
          SoundLayer.tone(3639.0876, 0.003, 0.11301434034403209, 0.009, from: _normal),
          SoundLayer.noise(_bandpass, 300, 0.001, 0.0265, 0.25, filterQ: 2, from: _strong),
        ],
      ),
      Cue.count: SoundRecipe(
        masterGain: 0.654,
        layers: [
          SoundLayer.noise(_bandpass, 500, 0.1, 0.648, 0.06, filterQ: 2, glideTo: 900, glideTime: 0.6, stretch: true),
          SoundLayer.noise(_bandpass, 1900, 0.1, 0.606, 0.03, filterQ: 4, glideTo: 3300, glideTime: 0.6, stretch: true, from: _normal),
          SoundLayer.noise(_bandpass, 220, 0.1, 0.5, 0.1, filterQ: 2, stretch: true, from: _strong),
        ],
        vary: Variation(pitch: 0.03, level: 0.1),
      ),
  },
  CuelumeTheme.bubble: <Cue, SoundRecipe>{
      Cue.tap: SoundRecipe(
        masterGain: 0.411,
        layers: [
          SoundLayer.tone(480, 0.001, 0.0216, 0.06, glideTo: 300, glideTime: 0.018),
          SoundLayer.tone(600, 0.012, 0.0489, 0.014, glideTo: 900, glideTime: 0.04),
          SoundLayer.tone(960, 0.001, 0.0165, 0.015, glideTo: 600, glideTime: 0.018, from: _normal),
          SoundLayer.tone(240, 0.001, 0.0389, 0.05, glideTo: 150, glideTime: 0.018, from: _strong),
        ],
        vary: Variation(pitch: 0.08, level: 0.1),
      ),
      Cue.type: SoundRecipe(
        masterGain: 0.383,
        layers: [
          SoundLayer.tone(664, 0.001, 0.0151, 0.06, glideTo: 415, glideTime: 0.018),
          SoundLayer.noise(_lowpass, 2500, 0.001, 0.0032, 0.03, filterQ: 0.9, from: _normal),
          SoundLayer.tone(332.8, 0.001, 0.0278, 0.05, glideTo: 208, glideTime: 0.018, from: _strong),
        ],
        vary: Variation(pitch: 0.1, level: 0.2),
      ),
      Cue.select: SoundRecipe(
        masterGain: 0.214,
        layers: [
          SoundLayer.tone(700, 0.001, 0.0278, 0.05, glideTo: 1050, glideTime: 0.012),
          SoundLayer.noise(_lowpass, 3000, 0.001, 0.0032, 0.075, filterQ: 0.9, from: _normal),
          SoundLayer.tone(350, 0.002, 0.0606, 0.03, glideTo: 525, glideTime: 0.04, from: _strong),
        ],
        vary: Variation(pitch: 0.03, level: 0.1),
      ),
      Cue.toggle: SoundRecipe(
        masterGain: 0.175,
        layers: [
          SoundLayer.noise(_lowpass, 900, 0.001, 0.00779, 0.12, filterQ: 0.9),
          SoundLayer.tone(330, 0.003, 0.0791, 0.045, glideTo: 660, glideTime: 0.06),
          SoundLayer.tone(990, 0.03, 0.045, 0.01, glideTo: 1485, glideTime: 0.02, from: _normal),
          SoundLayer.tone(165, 0.002, 0.0969, 0.03, glideTo: 330, glideTime: 0.06, from: _strong),
        ],
        vary: Variation(pitch: 0.04, level: 0.1),
      ),
      Cue.open: SoundRecipe(
        masterGain: 0.221,
        layers: [
          SoundLayer.tone(220, 0.1, 0.0692, 0.04, glideTo: 520, glideTime: 0.14),
          SoundLayer.tone(330, 0.1, 0.0866, 0.012, glideTo: 780, glideTime: 0.14, from: _normal),
          SoundLayer.tone(110, 0.1, 0.0969, 0.03, glideTo: 260, glideTime: 0.14, from: _strong),
        ],
        vary: Variation(pitch: 0.06, level: 0.1),
      ),
      Cue.close: SoundRecipe(
        masterGain: 0.357,
        layers: [
          SoundLayer.tone(700, 0.004, 0.0905, 0.045, glideTo: 220, glideTime: 0.07),
          SoundLayer.noise(_lowpass, 1200, 0.001, 0.0032, 0.06, filterQ: 0.9, from: _normal),
          SoundLayer.tone(350, 0.004, 0.121, 0.03, glideTo: 110, glideTime: 0.07, from: _strong),
        ],
        vary: Variation(pitch: 0.06, level: 0.1),
      ),
      Cue.success: SoundRecipe(
        masterGain: 0.52,
        layers: [
          SoundLayer.tone(523.25, 0.003, 0.323, 0.04, glideTo: 783.99, glideTime: 0.08),
          SoundLayer.tone(1046.5, 0.003, 0.12, 0.01, glideTo: 1567.98, glideTime: 0.08, from: _normal),
          SoundLayer.tone(261.63, 0.003, 0.391, 0.02, glideTo: 392, glideTime: 0.08, from: _strong),
        ],
        room: 2,
        vary: Variation(pitch: 0, level: 0.08),
      ),
      Cue.error: SoundRecipe(
        masterGain: 0.387,
        layers: [
          SoundLayer.tone(349.23, 0.004, 0.226, 0.045, glideTo: 261.63, glideTime: 0.14),
          SoundLayer.noise(_lowpass, 900, 0.001, 0.0032, 0.12, filterQ: 0.9, from: _normal),
          SoundLayer.tone(235.20000000000002, 0.001, 0.0556, 0.05, glideTo: 147, glideTime: 0.018, from: _strong),
        ],
        vary: Variation(pitch: 0, level: 0.08),
      ),
      Cue.navigate: SoundRecipe(
        masterGain: 0.554,
        layers: [
          SoundLayer.tone(300, 0.01, 0.0943, 0.035, glideTo: 1500, glideTime: 0.09),
          SoundLayer.noise(_bandpass, 1500, 0.02, 0.0778, 0.05, filterQ: 1, glideTo: 3000, glideTime: 0.09, from: _normal),
          SoundLayer.tone(150, 0.01, 0.125, 0.025, glideTo: 600, glideTime: 0.1, from: _strong),
        ],
        vary: Variation(pitch: 0.06, level: 0.1),
      ),
      Cue.warning: SoundRecipe(
        masterGain: 0.436,
        layers: [
          SoundLayer.tone(500, 0.002, 0.181, 0.045, glideTo: 440, glideTime: 0.05),
          SoundLayer.noise(_lowpass, 1800, 0.001, 0.0032, 0.09, filterQ: 0.9, from: _normal),
          SoundLayer.tone(220, 0.003, 0.225, 0.025, from: _strong),
        ],
        vary: Variation(pitch: 0, level: 0.08),
      ),
      Cue.loading: SoundRecipe(
        masterGain: 0.194,
        layers: [
          SoundLayer.noise(_lowpass, 900, 0.35, 0.727, 0.03, filterQ: 0.7),
          SoundLayer.tone(400, 0.35, 0.953, 0.016, glideTo: 600, glideTime: 0.35),
          SoundLayer.noise(_bandpass, 1800, 0.35, 0.749, 0.004, filterQ: 1.5, from: _normal),
          SoundLayer.noise(_lowpass, 400, 0.35, 0.807, 0.04, filterQ: 0.7, from: _strong),
        ],
        vary: Variation(pitch: 0, level: 0.08),
      ),
      Cue.ready: SoundRecipe(
        masterGain: 0.532,
        layers: [
          SoundLayer.tone(1400, 0.001, 0.0242, 0.03, glideTo: 700, glideTime: 0.012),
          SoundLayer.tone(392, 0.012, 0.288, 0.04, glideTo: 587.33, glideTime: 0.06),
          SoundLayer.noise(_lowpass, 2000, 0.001, 0.0032, 0.03, filterQ: 0.9, from: _normal),
          SoundLayer.tone(196, 0.012, 0.391, 0.02, glideTo: 294, glideTime: 0.08, from: _strong),
        ],
        room: 2,
        vary: Variation(pitch: 0, level: 0.08),
      ),
      Cue.attention: SoundRecipe(
        masterGain: 0.666,
        layers: [
          SoundLayer.tone(659.25, 0.003, 0.295, 0.035, glideTo: 880, glideTime: 0.14),
          SoundLayer.noise(_lowpass, 2200, 0.001, 0.0032, 0.12, filterQ: 0.9, from: _normal),
          SoundLayer.tone(329.63, 0.002, 0.261, 0.02, glideTo: 494.445, glideTime: 0.04, from: _strong),
        ],
        vary: Variation(pitch: 0, level: 0.08),
      ),
      Cue.count: SoundRecipe(
        masterGain: 0.267,
        layers: [
          SoundLayer.noise(_lowpass, 900, 0.15, 0.634, 0.04, filterQ: 0.7, glideTo: 1800, glideTime: 0.6, stretch: true),
          SoundLayer.tone(587.33, 0.15, 0.717, 0.02, glideTo: 880, glideTime: 0.6, stretch: true),
          SoundLayer.noise(_lowpass, 1600, 0.001, 0.0032, 0.05, filterQ: 0.9, from: _normal),
          SoundLayer.tone(293.66, 0.15, 0.717, 0.02, glideTo: 440, glideTime: 0.6, stretch: true, from: _strong),
        ],
        vary: Variation(pitch: 0.06, level: 0.1),
      ),
  },
  CuelumeTheme.press: <Cue, SoundRecipe>{
      Cue.tap: SoundRecipe(
        masterGain: 0.0431,
        layers: [
          SoundLayer.noise(_bandpass, 4000, 0.001, 0.0055, 0.53, filterQ: 8),
          SoundLayer.noise(_bandpass, 2700, 0.001, 0.0055, 0.265, filterQ: 2),
          SoundLayer.tone(71.29690000000001, 0.11, 1.36, 0.12, glideTo: 65.41, glideTime: 0.015, note: true),
          SoundLayer.tone(142.59380000000002, 0.11, 1.2240000000000002, 0.06, glideTo: 130.82, glideTime: 0.015, note: true),
          SoundLayer.tone(213.8907, 0.11, 1.36, 0.0048, glideTo: 196.23, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(285.18760000000003, 0.11, 0.9928, 0.00672, glideTo: 261.64, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.noise(_lowpass, 200, 0.001, 0.0472, 0.15, filterQ: 0.7, from: _strong),
        ],
        release: [
          SoundLayer.noise(_bandpass, 4800, 0.001, 0.0055, 0.28, filterQ: 8, from: _normal),
          SoundLayer.noise(_bandpass, 3240, 0.001, 0.0055, 0.14, filterQ: 2, from: _normal),
        ],
        walk: [0, 4, 9],
        vary: Variation(pitch: 0, level: 0.08),
      ),
      Cue.type: SoundRecipe(
        masterGain: 0.297,
        layers: [
          SoundLayer.noise(_bandpass, 4200, 0.001, 0.0055, 0.25, filterQ: 8),
          SoundLayer.noise(_bandpass, 2835, 0.001, 0.0055, 0.125, filterQ: 2),
          SoundLayer.tone(488, 0.001, 0.0288, 0.04, glideTo: 305, glideTime: 0.018),
          SoundLayer.tone(240, 0.001, 0.0424, 0.03, glideTo: 150, glideTime: 0.018, from: _strong),
        ],
        release: [
          SoundLayer.noise(_bandpass, 4100, 0.001, 0.0055, 0.08, filterQ: 8, from: _normal),
          SoundLayer.noise(_bandpass, 1000, 0.001, 0.0055, 0.06, filterQ: 2, from: _normal),
          SoundLayer.tone(662.4000000000001, 0.001, 0.0216, 0.012, glideTo: 414, glideTime: 0.018, from: _normal),
        ],
        vary: Variation(pitch: 0.08, level: 0.15),
      ),
      Cue.select: SoundRecipe(
        masterGain: 0.442,
        layers: [
          SoundLayer.noise(_bandpass, 4800, 0.001, 0.0055, 0.12, filterQ: 8),
          SoundLayer.noise(_bandpass, 3240, 0.001, 0.0055, 0.06, filterQ: 2),
          SoundLayer.tone(1120, 0.001, 0.0196, 0.02, glideTo: 700, glideTime: 0.018),
          SoundLayer.tone(560, 0.001, 0.0326, 0.02, glideTo: 350, glideTime: 0.018, from: _strong),
        ],
        release: [
          SoundLayer.noise(_bandpass, 4800, 0.001, 0.0055, 0.03, filterQ: 8, from: _normal),
        ],
        vary: Variation(pitch: 0.02, level: 0.1),
      ),
      Cue.toggle: SoundRecipe(
        masterGain: 0.0571,
        layers: [
          SoundLayer.noise(_bandpass, 4000, 0.001, 0.0055, 0.245, filterQ: 8),
          SoundLayer.noise(_bandpass, 2700, 0.001, 0.0055, 0.1225, filterQ: 2),
          SoundLayer.tone(528, 0.001, 0.0389, 0.05, glideTo: 330, glideTime: 0.018),
          SoundLayer.tone(89.82690000000001, 0.11, 0.324, 0.06, glideTo: 82.41, glideTime: 0.015, note: true),
          SoundLayer.tone(179.65380000000002, 0.11, 0.2916, 0.03, glideTo: 164.82, glideTime: 0.015, note: true),
          SoundLayer.tone(269.4807, 0.11, 0.324, 0.0024, glideTo: 247.23, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(359.30760000000004, 0.11, 0.23652, 0.00336, glideTo: 329.64, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(264, 0.001, 0.05, 0.05, glideTo: 165, glideTime: 0.018, from: _strong),
        ],
        release: [
          SoundLayer.noise(_bandpass, 4800, 0.001, 0.0055, 0.1, filterQ: 8, from: _normal),
          SoundLayer.noise(_bandpass, 3240, 0.001, 0.0055, 0.05, filterQ: 2, from: _normal),
        ],
        vary: Variation(pitch: 0, level: 0.08),
      ),
      Cue.open: SoundRecipe(
        masterGain: 0.0857,
        layers: [
          SoundLayer.noise(_bandpass, 4800, 0.001, 0.0055, 0.15, filterQ: 8),
          SoundLayer.noise(_bandpass, 3240, 0.001, 0.0055, 0.075, filterQ: 2),
          SoundLayer.tone(704, 0.001, 0.0363, 0.03, glideTo: 440, glideTime: 0.018),
          SoundLayer.noise(_bandpass, 1600, 0.008, 0.035, 0.1, filterQ: 1.5, glideTo: 3200, glideTime: 0.035),
          SoundLayer.tone(119.9, 0.11, 0.827, 0.08, glideTo: 110, glideTime: 0.015, note: true),
          SoundLayer.tone(239.8, 0.11, 0.7443, 0.04, glideTo: 220, glideTime: 0.015, note: true),
          SoundLayer.tone(359.70000000000005, 0.11, 0.827, 0.0032, glideTo: 330, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(479.6, 0.11, 0.60371, 0.0044800000000000005, glideTo: 440, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.noise(_lowpass, 260, 0.001, 0.039, 0.12, filterQ: 0.7, from: _strong),
        ],
        release: [
          SoundLayer.noise(_bandpass, 4800, 0.001, 0.0055, 0.05, filterQ: 8, from: _normal),
        ],
        walk: [0, 4, 9],
        vary: Variation(pitch: 0, level: 0.08),
      ),
      Cue.close: SoundRecipe(
        masterGain: 0.099,
        layers: [
          SoundLayer.noise(_bandpass, 3200, 0.001, 0.0055, 0.204, filterQ: 8),
          SoundLayer.noise(_bandpass, 2160, 0.001, 0.0055, 0.102, filterQ: 2),
          SoundLayer.tone(209.29600000000002, 0.001, 0.0432, 0.06, glideTo: 130.81, glideTime: 0.018),
          SoundLayer.noise(_bandpass, 1800, 0.008, 0.04, 0.1, filterQ: 1.5, glideTo: 700, glideTime: 0.04, from: _normal),
          SoundLayer.tone(71.29690000000001, 0.11, 0.258, 0.08, glideTo: 65.41, glideTime: 0.015, note: true),
          SoundLayer.tone(142.59380000000002, 0.11, 0.23220000000000002, 0.04, glideTo: 130.82, glideTime: 0.015, note: true),
          SoundLayer.tone(213.8907, 0.11, 0.258, 0.0032, glideTo: 196.23, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(285.18760000000003, 0.11, 0.18834, 0.0044800000000000005, glideTo: 261.64, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.noise(_lowpass, 180, 0.001, 0.0364, 0.2, filterQ: 0.7, from: _strong),
        ],
        vary: Variation(pitch: 0, level: 0.08),
      ),
      Cue.success: SoundRecipe(
        masterGain: 0.102,
        layers: [
          SoundLayer.tone(285.17670000000004, 0.11, 1.47, 0.072, glideTo: 261.63, glideTime: 0.015, note: true),
          SoundLayer.tone(570.3534000000001, 0.11, 1.323, 0.036, glideTo: 523.26, glideTime: 0.015, note: true),
          SoundLayer.tone(855.5301000000001, 0.11, 1.47, 0.0028799999999999997, glideTo: 784.89, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(1140.7068000000002, 0.11, 1.0731, 0.004032, glideTo: 1046.52, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(427.28000000000003, 0.11, 1.51, 0.06, glideTo: 392, glideTime: 0.015, note: true),
          SoundLayer.tone(854.5600000000001, 0.11, 1.359, 0.03, glideTo: 784, glideTime: 0.015, note: true),
          SoundLayer.tone(1281.8400000000001, 0.11, 1.51, 0.0024, glideTo: 1176, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(1709.1200000000001, 0.11, 1.1023, 0.00336, glideTo: 1568, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(718.5825000000001, 0.11, 1.36, 0.045, glideTo: 659.25, glideTime: 0.015, note: true),
          SoundLayer.tone(1437.1650000000002, 0.11, 1.2240000000000002, 0.0225, glideTo: 1318.5, glideTime: 0.015, note: true),
          SoundLayer.tone(2155.7475, 0.11, 1.36, 0.0018, glideTo: 1977.75, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(2874.3300000000004, 0.11, 0.9928, 0.00252, glideTo: 2637, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(142.58835000000002, 0.11, 1.64, 0.036, glideTo: 130.815, glideTime: 0.015, note: true, from: _strong),
          SoundLayer.tone(285.17670000000004, 0.11, 1.476, 0.018, glideTo: 261.63, glideTime: 0.015, note: true, from: _strong),
          SoundLayer.tone(427.76505000000003, 0.11, 1.64, 0.0014399999999999999, glideTo: 392.445, glideTime: 0.015, note: true, from: _strong),
          SoundLayer.tone(570.3534000000001, 0.11, 1.1971999999999998, 0.002016, glideTo: 523.26, glideTime: 0.015, note: true, from: _strong),
        ],
        room: 2,
      ),
      Cue.error: SoundRecipe(
        masterGain: 0.0708,
        layers: [
          SoundLayer.tone(119.9, 0.11, 0.487, 0.12, glideTo: 110, glideTime: 0.015, note: true),
          SoundLayer.tone(239.8, 0.11, 0.4383, 0.06, glideTo: 220, glideTime: 0.015, note: true),
          SoundLayer.tone(359.70000000000005, 0.11, 0.487, 0.0048, glideTo: 330, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(479.6, 0.11, 0.35551, 0.00672, glideTo: 440, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(570.3425000000001, 0.11, 0.461, 0.04, glideTo: 523.25, glideTime: 0.015, note: true),
          SoundLayer.tone(1140.6850000000002, 0.11, 0.41490000000000005, 0.02, glideTo: 1046.5, glideTime: 0.015, note: true),
          SoundLayer.tone(1711.0275000000001, 0.11, 0.461, 0.0016, glideTo: 1569.75, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(2281.3700000000003, 0.11, 0.33653, 0.0022400000000000002, glideTo: 2093, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.noise(_lowpass, 200, 0.01, 0.0545, 0.2, filterQ: 0.7),
          SoundLayer.noise(_lowpass, 120, 0.001, 0.0727, 0.2, filterQ: 0.7, from: _strong),
        ],
      ),
      Cue.navigate: SoundRecipe(
        masterGain: 0.837,
        layers: [
          SoundLayer.noise(_bandpass, 4800, 0.001, 0.0055, 0.15, filterQ: 8),
          SoundLayer.noise(_bandpass, 3240, 0.001, 0.0055, 0.075, filterQ: 2),
          SoundLayer.noise(_bandpass, 600, 0.008, 0.0877, 0.12, filterQ: 1, glideTo: 1400, glideTime: 0.0877),
          SoundLayer.tone(939.7280000000001, 0.001, 0.0207, 0.015, glideTo: 587.33, glideTime: 0.018, from: _normal),
          SoundLayer.noise(_lowpass, 300, 0.001, 0.0487, 0.12, filterQ: 0.7, from: _strong),
        ],
        vary: Variation(pitch: 0, level: 0.08),
      ),
      Cue.warning: SoundRecipe(
        masterGain: 0.0716,
        layers: [
          SoundLayer.tone(239.8, 0.11, 0.905, 0.096, glideTo: 220, glideTime: 0.015, note: true),
          SoundLayer.tone(479.6, 0.11, 0.8145, 0.048, glideTo: 440, glideTime: 0.015, note: true),
          SoundLayer.tone(719.4000000000001, 0.11, 0.905, 0.00384, glideTo: 660, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(959.2, 0.11, 0.66065, 0.005376000000000001, glideTo: 880, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(359.29670000000004, 0.11, 0.84, 0.072, glideTo: 329.63, glideTime: 0.015, note: true),
          SoundLayer.tone(718.5934000000001, 0.11, 0.756, 0.036, glideTo: 659.26, glideTime: 0.015, note: true),
          SoundLayer.tone(1077.8901, 0.11, 0.84, 0.0028799999999999997, glideTo: 988.89, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(1437.1868000000002, 0.11, 0.6132, 0.004032, glideTo: 1318.52, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(119.9, 0.11, 1.01, 0.048, glideTo: 110, glideTime: 0.015, note: true, from: _strong),
          SoundLayer.tone(239.8, 0.11, 0.909, 0.024, glideTo: 220, glideTime: 0.015, note: true, from: _strong),
          SoundLayer.tone(359.70000000000005, 0.11, 1.01, 0.00192, glideTo: 330, glideTime: 0.015, note: true, from: _strong),
          SoundLayer.tone(479.6, 0.11, 0.7373, 0.0026880000000000003, glideTo: 440, glideTime: 0.015, note: true, from: _strong),
        ],
      ),
      Cue.loading: SoundRecipe(
        masterGain: 0.0661,
        layers: [
          SoundLayer.tone(196, 0.35, 0.889, 0.05),
          SoundLayer.tone(392, 0.35, 0.9, 0.01, from: _normal),
          SoundLayer.tone(98, 0.35, 0.969, 0.03, from: _strong),
        ],
      ),
      Cue.ready: SoundRecipe(
        masterGain: 0.0983,
        layers: [
          SoundLayer.tone(213.64000000000001, 0.11, 1.78, 0.108, glideTo: 196, glideTime: 0.015, note: true),
          SoundLayer.tone(427.28000000000003, 0.11, 1.602, 0.054, glideTo: 392, glideTime: 0.015, note: true),
          SoundLayer.tone(640.9200000000001, 0.11, 1.78, 0.00432, glideTo: 588, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(854.5600000000001, 0.11, 1.2993999999999999, 0.006048, glideTo: 784, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(106.82000000000001, 0.11, 1.98, 0.054, glideTo: 98, glideTime: 0.015, note: true, from: _strong),
          SoundLayer.tone(213.64000000000001, 0.11, 1.782, 0.027, glideTo: 196, glideTime: 0.015, note: true, from: _strong),
          SoundLayer.tone(320.46000000000004, 0.11, 1.98, 0.00216, glideTo: 294, glideTime: 0.015, note: true, from: _strong),
          SoundLayer.tone(427.28000000000003, 0.11, 1.4454, 0.003024, glideTo: 392, glideTime: 0.015, note: true, from: _strong),
        ],
        room: 2,
      ),
      Cue.attention: SoundRecipe(
        masterGain: 0.125,
        layers: [
          SoundLayer.tone(479.6, 0.11, 2.34, 0.067, glideTo: 440, glideTime: 0.015, note: true),
          SoundLayer.tone(959.2, 0.11, 2.106, 0.0335, glideTo: 880, glideTime: 0.015, note: true),
          SoundLayer.tone(1438.8000000000002, 0.11, 2.34, 0.00268, glideTo: 1320, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(1918.4, 0.11, 1.7082, 0.003752, glideTo: 1760, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(718.5825000000001, 0.11, 2.24, 0.048, glideTo: 659.25, glideTime: 0.015, note: true),
          SoundLayer.tone(1437.1650000000002, 0.11, 2.0160000000000005, 0.024, glideTo: 1318.5, glideTime: 0.015, note: true),
          SoundLayer.tone(2155.7475, 0.11, 2.24, 0.00192, glideTo: 1977.75, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(2874.3300000000004, 0.11, 1.6352000000000002, 0.0026880000000000003, glideTo: 2637, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(959.2, 0.11, 1.89, 0.024, glideTo: 880, glideTime: 0.015, note: true),
          SoundLayer.tone(1918.4, 0.11, 1.7009999999999998, 0.012, glideTo: 1760, glideTime: 0.015, note: true),
          SoundLayer.tone(2877.6000000000004, 0.11, 1.89, 0.00096, glideTo: 2640, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(3836.8, 0.11, 1.3797, 0.0013440000000000001, glideTo: 3520, glideTime: 0.015, note: true, from: _normal),
          SoundLayer.tone(239.8, 0.11, 2.61, 0.034, glideTo: 220, glideTime: 0.015, note: true, from: _strong),
          SoundLayer.tone(479.6, 0.11, 2.3489999999999998, 0.017, glideTo: 440, glideTime: 0.015, note: true, from: _strong),
          SoundLayer.tone(719.4000000000001, 0.11, 2.61, 0.00136, glideTo: 660, glideTime: 0.015, note: true, from: _strong),
          SoundLayer.tone(959.2, 0.11, 1.9052999999999998, 0.001904, glideTo: 880, glideTime: 0.015, note: true, from: _strong),
        ],
      ),
      Cue.count: SoundRecipe(
        masterGain: 0.362,
        layers: [
          SoundLayer.noise(_bandpass, 900, 0.15, 0.568, 0.08, filterQ: 2, glideTo: 1800, glideTime: 0.6, stretch: true),
          SoundLayer.noise(_lowpass, 200, 0.15, 0.594, 0.06, filterQ: 0.7, glideTo: 500, glideTime: 0.6, stretch: true),
          SoundLayer.noise(_bandpass, 2600, 0.15, 0.587, 0.02, filterQ: 4, glideTo: 3600, glideTime: 0.6, stretch: true, from: _normal),
          SoundLayer.noise(_lowpass, 150, 0.15, 0.568, 0.08, filterQ: 0.7, glideTo: 300, glideTime: 0.6, stretch: true, from: _strong),
        ],
        vary: Variation(pitch: 0.02, level: 0.1),
      ),
  },
};

