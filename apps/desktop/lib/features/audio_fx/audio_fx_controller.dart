import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../core/audio/audio_port.dart';
import '../../core/model/audio_effect_models.dart';

/// Thin controller contract bridging [AudioFxPanel] to the desktop audio engine.
abstract interface class AudioFxController {
  ValueListenable<AudioEffectSettings> get settings;
  ValueListenable<DesktopEnhancerMode> get enhancerMode;
  ValueListenable<bool> get perSongEnabled;
  ValueListenable<List<OutputDevice>> get devices;
  ValueListenable<String> get selectedDeviceId;
  ValueListenable<bool> get selectedDeviceUnavailable;

  Future<void> updateSettings(AudioEffectSettings next);
  Future<void> setEnhancerMode(DesktopEnhancerMode mode);
  Future<void> setPerSongEnabled(bool enabled);
  Future<void> selectDevice(String deviceId);
  Future<void> resetToZero();
  Future<void> refreshDevices();
}

const List<double> _bassContour = <double>[
  5.5, 4.5, 2.0, -0.8, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
];
const List<double> _vocalContour = <double>[
  0.0, 0.0, -1.0, -1.8, -0.5, 0.8, 2.5, 3.0, 1.5, 0.5,
];
const List<double> _airContour = <double>[
  0.0, 0.0, 0.0, -0.6, -0.4, 0.0, 0.4, 0.8, 1.6, 2.0,
];

/// Computes effective per-band gains (in dB, clamped to [-12, 12]) including
/// bass/vocal/spatial contours, matching [EqGraph.build].
List<double> computeEffectiveBandGains(AudioEffectSettings settings) {
  final norm = settings.normalized();
  return List<double>.generate(eqBandFrequenciesHz.length, (i) {
    final sum =
        norm.bandGainsDb[i] +
        norm.bassBoost * _bassContour[i] +
        norm.vocalClarity * _vocalContour[i] +
        norm.spatialWidth * _airContour[i];
    return sum.clamp(eqMinDb, eqMaxDb).toDouble();
  }, growable: false);
}

/// Returns true when [settings] is enabled and computed positive peak gain
/// after headroom compensation will engage the soft limiter (`alimiter`).
bool isSoftLimiterEngaged(AudioEffectSettings settings) {
  if (!settings.enabled) return false;
  final norm = settings.normalized();
  final effective = computeEffectiveBandGains(norm);
  var maxPositive = 0.0;
  for (final gain in effective) {
    maxPositive = math.max(maxPositive, gain);
  }
  final headroomCut = (maxPositive * 0.65).clamp(0.0, 9.0);
  final inputGainDb = (norm.preampDb - headroomCut).clamp(-15.0, 3.0);
  final residualPeakDb = inputGainDb + maxPositive;
  return residualPeakDb > 0.01;
}
