import 'dart:math' as math;

import '../model/audio_effect_models.dart';

/// Builds FFmpeg/mpv `lavfi` audio filter graphs from [AudioEffectSettings].
abstract final class EqGraph {
  static const List<double> _bassContour = <double>[
    5.5,
    4.5,
    2.0,
    -0.8,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
    0.0,
  ];
  static const List<double> _vocalContour = <double>[
    0.0,
    0.0,
    -1.0,
    -1.8,
    -0.5,
    0.8,
    2.5,
    3.0,
    1.5,
    0.5,
  ];
  static const List<double> _airContour = <double>[
    0.0,
    0.0,
    0.0,
    -0.6,
    -0.4,
    0.0,
    0.4,
    0.8,
    1.6,
    2.0,
  ];

  /// Returns a `lavfi=[...]` filter graph string, or `null` when DSP is disabled
  /// or audio format parameters are invalid.
  static String? build(
    AudioEffectSettings settings, {
    required int sampleRateHz,
    required int channels,
    DesktopEnhancerMode enhancerMode = DesktopEnhancerMode.off,
  }) {
    if (!settings.enabled || sampleRateHz <= 0 || channels <= 0) {
      return null;
    }

    final norm = settings.normalized();
    final bandGains = List<double>.generate(eqBandFrequenciesHz.length, (i) {
      final sum =
          norm.bandGainsDb[i] +
          norm.bassBoost * _bassContour[i] +
          norm.vocalClarity * _vocalContour[i] +
          norm.spatialWidth * _airContour[i];
      return sum.clamp(eqMinDb, eqMaxDb).toDouble();
    }, growable: false);

    final nyquistHz = sampleRateHz / 2.0;
    var maxPositiveGain = 0.0;
    for (var i = 0; i < bandGains.length; i++) {
      if (eqBandFrequenciesHz[i] < nyquistHz) {
        maxPositiveGain = math.max(maxPositiveGain, bandGains[i]);
      }
    }

    final headroomCut = (maxPositiveGain * 0.65).clamp(0.0, 9.0);
    final inputGainDb = (norm.preampDb - headroomCut).clamp(-15.0, 3.0);

    final filters = <String>['volume=volume=${_fmt(inputGainDb)}dB'];
    for (var i = 0; i < eqBandFrequenciesHz.length; i++) {
      final freq = eqBandFrequenciesHz[i];
      final gain = bandGains[i];
      if (freq >= nyquistHz || gain.abs() < 0.01) continue;
      filters.add('equalizer=f=$freq:t=o:w=1:g=${_fmt(gain)}');
    }

    if (channels >= 2) {
      if (enhancerMode == DesktopEnhancerMode.wide) {
        filters.add('extrastereo=m=1.25:c=0');
      } else if (enhancerMode == DesktopEnhancerMode.headphones) {
        filters.add(
          'crossfeed=strength=0.2:range=0.5:slope=0.5:level_in=0.9:level_out=1',
        );
      }
    }

    filters.add('alimiter=limit=0.89125:attack=1.5:release=80:level=0');
    return 'lavfi=[${filters.join(',')}]';
  }

  static String _fmt(double value) => value.toStringAsFixed(2);
}
