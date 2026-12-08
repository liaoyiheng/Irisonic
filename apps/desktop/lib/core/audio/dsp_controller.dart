import 'dart:async';

import 'package:flutter/foundation.dart';

import '../model/audio_effect_models.dart';
import 'audio_clock.dart';
import 'eq_graph.dart';
import 'media_kit_backend.dart';

/// Decoded audio stream format reported by the playback backend.
@immutable
class AudioFormatInfo {
  const AudioFormatInfo({required this.sampleRateHz, required this.channels});

  final int sampleRateHz;
  final int channels;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AudioFormatInfo &&
          sampleRateHz == other.sampleRateHz &&
          channels == other.channels;

  @override
  int get hashCode => Object.hash(sampleRateHz, channels);
}

/// Manages global and per-track EQ/enhancer settings, format re-injection, and
/// debounced `lavfi` filter-graph application across audio slots.
class DspController {
  DspController({
    List<DspAudioTarget> targets = const <DspAudioTarget>[],
    AudioEffectSettings initialSettings = const AudioEffectSettings(),
    DesktopEnhancerMode initialEnhancerMode = DesktopEnhancerMode.off,
    this._clock = const AudioClock(),
    this.debounceDelay = const Duration(milliseconds: 55),
  }) : _targets = List<DspAudioTarget>.of(targets),
       _globalSettings = ValueNotifier<AudioEffectSettings>(
         initialSettings.normalized(),
       ),
       _effectiveSettings = ValueNotifier<AudioEffectSettings>(
         initialSettings.normalized(),
       ),
       _enhancerMode = ValueNotifier<DesktopEnhancerMode>(initialEnhancerMode),
       _format = ValueNotifier<AudioFormatInfo?>(null),
       _activeGraph = ValueNotifier<String?>(null);

  final List<DspAudioTarget> _targets;
  final AudioClock _clock;
  final Duration debounceDelay;

  final Map<String, AudioEffectSettings> _trackOverrides =
      <String, AudioEffectSettings>{};
  final ValueNotifier<AudioEffectSettings> _globalSettings;
  final ValueNotifier<AudioEffectSettings> _effectiveSettings;
  final ValueNotifier<DesktopEnhancerMode> _enhancerMode;
  final ValueNotifier<AudioFormatInfo?> _format;
  final ValueNotifier<String?> _activeGraph;

  String? _activeTrackId;
  int _debounceToken = 0;
  bool _disposed = false;
  Future<void> _applyChain = Future<void>.value();

  ValueListenable<AudioEffectSettings> get settings => _globalSettings;
  ValueListenable<AudioEffectSettings> get effectiveSettings =>
      _effectiveSettings;
  ValueListenable<DesktopEnhancerMode> get enhancerMode => _enhancerMode;
  ValueListenable<AudioFormatInfo?> get format => _format;
  ValueListenable<String?> get activeFilterGraph => _activeGraph;
  String? get activeTrackId => _activeTrackId;

  void attachTarget(DspAudioTarget target) {
    if (_disposed || _targets.contains(target)) return;
    _targets.add(target);
  }

  /// Returns the effective settings snapshot for [trackId], preferring an
  /// explicit per-track override (including `enabled: false`) over global.
  AudioEffectSettings effectiveSettingsFor(String? trackId) {
    if (trackId != null && trackId.isNotEmpty) {
      final override = _trackOverrides[trackId];
      if (override != null) return override;
    }
    return _globalSettings.value;
  }

  AudioEffectSettings? overrideFor(String trackId) => _trackOverrides[trackId];

  /// Computes the filter graph string for [trackId] and [format] without
  /// mutating targets.
  String? buildGraphFor(String? trackId, AudioFormatInfo? format) {
    if (format == null) return null;
    final effective = effectiveSettingsFor(trackId);
    return EqGraph.build(
      effective,
      sampleRateHz: format.sampleRateHz,
      channels: format.channels,
      enhancerMode: _enhancerMode.value,
    );
  }

  /// Updates global EQ settings. Interactive slider drags should pass
  /// `debounce: true` to coalesce updates over [debounceDelay].
  Future<void> updateGlobalSettings(
    AudioEffectSettings next, {
    bool debounce = false,
  }) async {
    if (_disposed) return;
    _globalSettings.value = next.normalized();
    _syncEffective();
    await _scheduleApply(debounce: debounce);
  }

  /// Stores a full per-track override snapshot (e.g. explicit `enabled: false`
  /// to bypass an enabled global configuration).
  Future<void> setTrackOverride(
    String trackId,
    AudioEffectSettings? snapshot, {
    bool debounce = false,
  }) async {
    if (_disposed || trackId.isEmpty) return;
    if (snapshot == null) {
      _trackOverrides.remove(trackId);
    } else {
      _trackOverrides[trackId] = snapshot.normalized();
    }
    if (trackId == _activeTrackId) {
      _syncEffective();
      await _scheduleApply(debounce: debounce);
    }
  }

  Future<void> setEnhancerMode(
    DesktopEnhancerMode mode, {
    bool debounce = false,
  }) async {
    if (_disposed || _enhancerMode.value == mode) return;
    _enhancerMode.value = mode;
    await _scheduleApply(debounce: debounce);
  }

  /// Updates the active track ID and immediately re-applies DSP if needed.
  Future<void> setActiveTrack(String? trackId) async {
    if (_disposed) return;
    if (_activeTrackId == trackId) return;
    _activeTrackId = trackId;
    _syncEffective();
    await _scheduleApply(debounce: false);
  }

  /// Updates decoded stream format and immediately re-injects DSP when
  /// sample rate or channel count changes.
  Future<void> onFormatChanged(int sampleRateHz, int channels) async {
    if (_disposed || sampleRateHz <= 0 || channels <= 0) return;
    final next = AudioFormatInfo(
      sampleRateHz: sampleRateHz,
      channels: channels,
    );
    if (_format.value == next) return;
    _format.value = next;
    await _scheduleApply(debounce: false);
  }

  /// Pre-injects the active graph onto a specific [target] (e.g. standby slot
  /// before crossfade start) using optional [trackId] and [format] overrides.
  Future<bool> applyToTarget(
    DspAudioTarget target, {
    String? trackId,
    AudioFormatInfo? format,
  }) async {
    if (_disposed) return false;
    final effectiveTrack = trackId ?? _activeTrackId;
    final effectiveFormat = format ?? _format.value;
    final graph = buildGraphFor(effectiveTrack, effectiveFormat);
    return target.applyFilterGraph(graph);
  }

  void _syncEffective() {
    _effectiveSettings.value = effectiveSettingsFor(_activeTrackId);
  }

  Future<void> _scheduleApply({required bool debounce}) async {
    final token = ++_debounceToken;
    if (debounce) {
      await _clock.delay(debounceDelay);
      if (_disposed || token != _debounceToken) return;
    }
    final graph = buildGraphFor(_activeTrackId, _format.value);
    _applyChain = _applyChain.then((_) => _applyNow(graph, token));
    await _applyChain;
  }

  Future<void> _applyNow(String? graph, int token) async {
    if (_disposed || token != _debounceToken) return;
    _activeGraph.value = graph;
    for (final target in List<DspAudioTarget>.of(_targets)) {
      if (_disposed || token != _debounceToken) return;
      await target.applyFilterGraph(graph);
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _debounceToken++;
    _globalSettings.dispose();
    _effectiveSettings.dispose();
    _enhancerMode.dispose();
    _format.dispose();
    _activeGraph.dispose();
  }
}
