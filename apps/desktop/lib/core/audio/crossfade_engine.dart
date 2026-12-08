import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../async/cancel_token.dart';
import '../model/music_info.dart';
import 'audio_clock.dart';
import 'audio_port.dart';
import 'crossfade_policy.dart';
import 'dsp_controller.dart';
import 'media_kit_backend.dart';
import 'queue_navigator.dart';

/// Phases of the dual-slot transition state machine.
enum TransitionPhase {
  idle,
  resolving,
  standbyOpening,
  standbyReady,
  crossfading,
  singleSlotFadingOut,
}

/// Callback payload when [CrossfadeEngine] promotes the standby slot to active.
typedef TransitionCommitCallback =
    Future<void> Function({
      required int trackGeneration,
      required int nextIndex,
      required MusicInfo nextTrack,
      required ResolvedAudio resolved,
      required int durationMs,
      required AudioFormatInfo? format,
    });

/// Callback to resolve the next track for preloading.
typedef NextTrackLookup =
    ({int index, MusicInfo track, AlbumQueueContext? album})? Function();

/// Callback to resolve stream URL for a queued track.
typedef TrackResolverFn =
    Future<ResolvedAudio?> Function(MusicInfo track, CancelToken cancel);

/// Manages dual [AudioPort] slots, equal-power `cos/sin` volume crossfades,
/// gapless album handoffs, and deterministic transition cleanup.
class CrossfadeEngine {
  CrossfadeEngine({
    required AudioPort slotA,
    required AudioPort slotB,
    required this._dsp,
    required this._clock,
    required this.onActiveEvent,
    required this.onTransitionCommit,
    required this.onSingleSlotFallbackAdvance,
  }) : _slots = <AudioPort>[slotA, slotB],
       _isCrossfading = ValueNotifier<bool>(false) {
    _subs.add(slotA.events.listen((e) => _handleSlotEvent(0, e)));
    _subs.add(slotB.events.listen((e) => _handleSlotEvent(1, e)));
  }

  static const Duration preResolveLead = Duration(seconds: 6);
  static const Duration rampInterval = Duration(milliseconds: 50);

  final List<AudioPort> _slots;
  final DspController? _dsp;
  final AudioClock _clock;
  final void Function(AudioEvent event) onActiveEvent;
  final TransitionCommitCallback onTransitionCommit;
  final Future<void> Function(int nextIndex, MusicInfo nextTrack)
  onSingleSlotFallbackAdvance;

  final ValueNotifier<bool> _isCrossfading;
  final List<StreamSubscription<AudioEvent>> _subs =
      <StreamSubscription<AudioEvent>>[];

  int _activeIndex = 0;
  int _standbyGen = 0;
  int _masterVolume = 80;
  bool _disposed = false;

  TransitionPhase _phase = TransitionPhase.idle;
  CancelToken? _resolveCancel;
  TimerHandle? _rampTimer;
  DateTime? _rampStartedAt;
  int _rampWindowMs = 0;

  int? _pendingIndex;
  MusicInfo? _pendingTrack;
  ResolvedAudio? _pendingResolved;
  int _pendingDurationMs = 0;
  AudioFormatInfo? _pendingFormat;
  TransitionPlan? _pendingPlan;
  bool _standbyFailed = false;
  int _currentTrackGeneration = 0;

  AudioPort get activePort => _slots[_activeIndex];
  AudioPort get standbyPort => _slots[1 - _activeIndex];
  List<AudioPort> get allPorts => List<AudioPort>.unmodifiable(_slots);
  ValueListenable<bool> get isCrossfading => _isCrossfading;
  TransitionPhase get phase => _phase;
  bool get hasStandbyReady => _phase == TransitionPhase.standbyReady;
  TransitionPlan? get pendingPlan => _pendingPlan;
  ({int index, MusicInfo track, ResolvedAudio resolved, int durationMs, AudioFormatInfo? format})?
  get readyStandbyPayload =>
      (_phase == TransitionPhase.standbyReady &&
          _pendingIndex != null &&
          _pendingTrack != null &&
          _pendingResolved != null)
      ? (
          index: _pendingIndex!,
          track: _pendingTrack!,
          resolved: _pendingResolved!,
          durationMs: _pendingDurationMs,
          format: _pendingFormat,
        )
      : null;

  /// Computes equal-power `cos/sin` volumes scaled by `max(1, out + in)`
  /// so summed overlap gain never exceeds 1.0.
  static ({int outVolume, int inVolume}) computeEnvelope(
    double t,
    int masterVolume,
  ) {
    final clampedT = t.clamp(0.0, 1.0);
    final rawOut = math.cos(math.pi * clampedT / 2.0);
    final rawIn = math.sin(math.pi * clampedT / 2.0);
    final denom = math.max(1.0, rawOut + rawIn);
    final clampedMaster = masterVolume.clamp(0, 100);
    final outVol = (clampedMaster * (rawOut / denom)).round().clamp(0, 100);
    final inVol = (clampedMaster * (rawIn / denom)).round().clamp(0, 100);
    return (outVolume: outVol, inVolume: inVol);
  }

  /// Sets the master playback volume and applies it to the active slot when
  /// not mid-ramp.
  Future<void> setMasterVolume(int volumePercent) async {
    _masterVolume = volumePercent.clamp(0, 100);
    if (_phase != TransitionPhase.crossfading &&
        _phase != TransitionPhase.singleSlotFadingOut) {
      await activePort.setVolume(_masterVolume);
    }
  }

  /// Bumps track generation when a fresh primary open begins so late preload
  /// work from an earlier track is discarded.
  void resetForNewTrack(int trackGeneration) {
    _currentTrackGeneration = trackGeneration;
    _standbyFailed = false;
    unawaited(cancelTransition(restoreVolume: false));
  }

  /// Evaluates playback progress for pre-resolution and transition start.
  Future<void> onProgress({
    required int positionMs,
    required int durationMs,
    required bool isPlaying,
    required SongTransitionMode transitionMode,
    required int crossfadeSeconds,
    required PlayMode playMode,
    required AlbumQueueContext? currentAlbum,
    required NextTrackLookup lookupNext,
    required TrackResolverFn resolveTrack,
  }) async {
    if (_disposed || !isPlaying || durationMs <= 0) return;
    if (transitionMode == SongTransitionMode.off ||
        playMode == PlayMode.single ||
        playMode == PlayMode.singleStop) {
      return;
    }

    final windowSec = crossfadeSeconds.clamp(1, 12);
    final windowMs = windowSec * 1000;
    final minDurationMs = (windowSec + 3) * 1000;
    if (durationMs < minDurationMs) return;

    final remainingMs = durationMs - positionMs;
    final preloadLeadMs = windowMs + preResolveLead.inMilliseconds;

    if (_phase == TransitionPhase.idle &&
        !_standbyFailed &&
        remainingMs <= preloadLeadMs) {
      final next = lookupNext();
      if (next == null) return;
      await _beginPreload(
        nextIndex: next.index,
        nextTrack: next.track,
        nextAlbum: next.album,
        transitionMode: transitionMode,
        crossfadeSeconds: windowSec,
        playMode: playMode,
        currentDurationMs: durationMs,
        currentAlbum: currentAlbum,
        resolveTrack: resolveTrack,
      );
    }

    if (remainingMs > windowMs) return;

    if (_phase == TransitionPhase.standbyReady &&
        _pendingPlan?.kind == TransitionKind.crossfade) {
      await _startDualCrossfade(windowMs);
      return;
    }

    if (_standbyFailed && _phase == TransitionPhase.idle) {
      final next = lookupNext();
      if (next != null) {
        await _startSingleSlotFadeOut(next.index, next.track, windowMs);
      }
    }
  }

  Future<void> _beginPreload({
    required int nextIndex,
    required MusicInfo nextTrack,
    required AlbumQueueContext? nextAlbum,
    required SongTransitionMode transitionMode,
    required int crossfadeSeconds,
    required PlayMode playMode,
    required int currentDurationMs,
    required AlbumQueueContext? currentAlbum,
    required TrackResolverFn resolveTrack,
  }) async {
    final trackGen = _currentTrackGeneration;
    final standbyGen = ++_standbyGen;
    _phase = TransitionPhase.resolving;
    _pendingIndex = nextIndex;
    _pendingTrack = nextTrack;
    _pendingDurationMs = QueueNavigator.parseTrackIntervalMs(nextTrack.interval);
    _pendingFormat = null;
    _pendingPlan = CrossfadePolicy.plan(
      mode: transitionMode,
      crossfadeSeconds: crossfadeSeconds,
      playMode: playMode,
      currentDurationMs: currentDurationMs,
      nextDurationMs: _pendingDurationMs > 0
          ? _pendingDurationMs
          : currentDurationMs,
      currentAlbum: currentAlbum,
      nextAlbum: nextAlbum,
    );

    if (_pendingPlan!.kind == TransitionKind.cut) {
      _clearPendingFields();
      _phase = TransitionPhase.idle;
      return;
    }

    final cancel = CancelToken();
    _resolveCancel = cancel;
    ResolvedAudio? resolved;
    try {
      resolved = await resolveTrack(nextTrack, cancel);
    } on CancelledException {
      return;
    } on Object {
      resolved = null;
    }
    if (_disposed ||
        cancel.isCancelled ||
        trackGen != _currentTrackGeneration ||
        standbyGen != _standbyGen) {
      return;
    }
    if (resolved == null) {
      _standbyFailed = true;
      _clearPendingFields();
      _phase = TransitionPhase.idle;
      return;
    }

    _pendingResolved = resolved;
    _phase = TransitionPhase.standbyOpening;
    try {
      final port = standbyPort;
      if (_dsp != null && port is DspAudioTarget) {
        await _dsp.applyToTarget(port as DspAudioTarget, trackId: nextTrack.id);
      }
      final initialVol =
          _pendingPlan!.kind == TransitionKind.crossfade ? 0 : _masterVolume;
      await port.setVolume(initialVol);
      await port.open(resolved, initialPositionMs: 0);
    } on Object {
      if (standbyGen == _standbyGen && trackGen == _currentTrackGeneration) {
        _standbyFailed = true;
        _clearPendingFields();
        _phase = TransitionPhase.idle;
      }
    }
  }

  Future<void> _startDualCrossfade(int windowMs) async {
    final nextIndex = _pendingIndex;
    final nextTrack = _pendingTrack;
    final resolved = _pendingResolved;
    if (nextIndex == null || nextTrack == null || resolved == null) return;

    _phase = TransitionPhase.crossfading;
    _isCrossfading.value = true;
    _rampWindowMs = windowMs;
    _rampStartedAt = _clock.now();

    final initial = computeEnvelope(0.0, _masterVolume);
    await activePort.setVolume(initial.outVolume);
    await standbyPort.setVolume(initial.inVolume);
    await standbyPort.play();

    _rampTimer?.cancel();
    _rampTimer = _clock.startPeriodic(rampInterval, () {
      unawaited(_tickCrossfade());
    });
  }

  Future<void> _tickCrossfade() async {
    if (_disposed || _phase != TransitionPhase.crossfading) {
      _rampTimer?.cancel();
      return;
    }
    final startedAt = _rampStartedAt;
    if (startedAt == null || _rampWindowMs <= 0) return;

    final elapsedMs = _clock.now().difference(startedAt).inMilliseconds;
    final t = (elapsedMs / _rampWindowMs).clamp(0.0, 1.0);
    final env = computeEnvelope(t, _masterVolume);
    await activePort.setVolume(env.outVolume);
    await standbyPort.setVolume(env.inVolume);

    if (t >= 1.0) {
      await _finishCrossfade();
    }
  }

  Future<void> _finishCrossfade() async {
    if (_disposed || _phase != TransitionPhase.crossfading) return;
    _rampTimer?.cancel();
    _rampTimer = null;

    final trackGen = _currentTrackGeneration;
    final nextIndex = _pendingIndex;
    final nextTrack = _pendingTrack;
    final resolved = _pendingResolved;
    final durationMs = _pendingDurationMs;
    final format = _pendingFormat;

    final outgoing = activePort;
    final incoming = standbyPort;
    _activeIndex = 1 - _activeIndex;
    _standbyGen++;
    _clearPendingFields();
    _phase = TransitionPhase.idle;
    _isCrossfading.value = false;

    await _stopPortSafely(outgoing);
    await outgoing.setVolume(_masterVolume);
    await incoming.setVolume(_masterVolume);

    if (nextIndex != null && nextTrack != null && resolved != null) {
      await onTransitionCommit(
        trackGeneration: trackGen,
        nextIndex: nextIndex,
        nextTrack: nextTrack,
        resolved: resolved,
        durationMs: durationMs,
        format: format,
      );
    }
  }

  /// Promotes the already-ready standby slot for gapless album playback and
  /// returns the committed transition payload if promotion occurred.
  Future<({int trackGeneration, int nextIndex, MusicInfo nextTrack, ResolvedAudio resolved, int durationMs, AudioFormatInfo? format})?>
  promoteStandbyGapless() async {
    final payload = readyStandbyPayload;
    if (_disposed || payload == null) return null;
    final trackGen = _currentTrackGeneration;
    final outgoing = activePort;
    final incoming = standbyPort;
    _activeIndex = 1 - _activeIndex;
    _standbyGen++;
    _clearPendingFields();
    _phase = TransitionPhase.idle;

    await incoming.setVolume(_masterVolume);
    await incoming.play();
    await _stopPortSafely(outgoing);
    await outgoing.setVolume(_masterVolume);

    return (
      trackGeneration: trackGen,
      nextIndex: payload.index,
      nextTrack: payload.track,
      resolved: payload.resolved,
      durationMs: payload.durationMs,
      format: payload.format,
    );
  }

  Future<void> _startSingleSlotFadeOut(
    int nextIndex,
    MusicInfo nextTrack,
    int windowMs,
  ) async {
    _phase = TransitionPhase.singleSlotFadingOut;
    _isCrossfading.value = true;
    _pendingIndex = nextIndex;
    _pendingTrack = nextTrack;
    _rampWindowMs = math.max(200, windowMs ~/ 2);
    _rampStartedAt = _clock.now();
    _rampTimer?.cancel();
    _rampTimer = _clock.startPeriodic(rampInterval, () {
      unawaited(_tickSingleSlotFadeOut());
    });
  }

  Future<void> _tickSingleSlotFadeOut() async {
    if (_disposed || _phase != TransitionPhase.singleSlotFadingOut) {
      _rampTimer?.cancel();
      return;
    }
    final startedAt = _rampStartedAt;
    if (startedAt == null) return;
    final elapsedMs = _clock.now().difference(startedAt).inMilliseconds;
    final t = (elapsedMs / _rampWindowMs).clamp(0.0, 1.0);
    final vol = (_masterVolume * (1.0 - t)).round().clamp(0, 100);
    await activePort.setVolume(vol);

    if (t >= 1.0) {
      _rampTimer?.cancel();
      _rampTimer = null;
      final nextIndex = _pendingIndex;
      final nextTrack = _pendingTrack;
      _clearPendingFields();
      _phase = TransitionPhase.idle;
      _isCrossfading.value = false;
      await activePort.setVolume(_masterVolume);
      if (nextIndex != null && nextTrack != null) {
        await onSingleSlotFallbackAdvance(nextIndex, nextTrack);
      }
    }
  }

  /// Deterministically cancels any in-flight preload or crossfade and restores
  /// the active slot to [masterVolume].
  Future<void> cancelTransition({bool restoreVolume = true}) async {
    _standbyGen++;
    _resolveCancel?.cancel();
    _resolveCancel = null;
    _rampTimer?.cancel();
    _rampTimer = null;
    _rampStartedAt = null;
    final wasCrossfading =
        _phase == TransitionPhase.crossfading ||
        _phase == TransitionPhase.singleSlotFadingOut ||
        _phase == TransitionPhase.standbyOpening ||
        _phase == TransitionPhase.standbyReady;
    _clearPendingFields();
    _phase = TransitionPhase.idle;
    _isCrossfading.value = false;

    if (wasCrossfading) {
      await _stopPortSafely(standbyPort);
      await standbyPort.setVolume(_masterVolume);
    }
    if (restoreVolume && !_disposed) {
      await activePort.setVolume(_masterVolume);
    }
  }

  void _handleSlotEvent(int slotIndex, AudioEvent event) {
    if (_disposed) return;
    if (slotIndex == _activeIndex) {
      if (event is AudioCompletedEvent &&
          _phase == TransitionPhase.crossfading) {
        unawaited(_finishCrossfade());
        return;
      }
      onActiveEvent(event);
      return;
    }
    _handleStandbyEvent(event);
  }

  void _handleStandbyEvent(AudioEvent event) {
    if (_phase != TransitionPhase.standbyOpening &&
        _phase != TransitionPhase.standbyReady) {
      return;
    }
    switch (event) {
      case AudioReadyEvent(:final durationMs):
        _pendingDurationMs = durationMs;
        if (_pendingPlan != null && _pendingPlan!.kind == TransitionKind.crossfade) {
          final minMs = (_pendingPlan!.windowSeconds + 3) * 1000;
          if (durationMs > 0 && durationMs < minMs) {
            unawaited(cancelTransition(restoreVolume: true));
            return;
          }
        }
        _phase = TransitionPhase.standbyReady;
      case AudioFormatEvent(:final sampleRateHz, :final channels):
        _pendingFormat = AudioFormatInfo(
          sampleRateHz: sampleRateHz,
          channels: channels,
        );
      case AudioErrorEvent():
        _standbyFailed = true;
        _standbyGen++;
        _clearPendingFields();
        _phase = TransitionPhase.idle;
      case AudioPositionEvent():
      case AudioCompletedEvent():
        break;
    }
  }

  void _clearPendingFields() {
    _pendingIndex = null;
    _pendingTrack = null;
    _pendingResolved = null;
    _pendingDurationMs = 0;
    _pendingFormat = null;
    _pendingPlan = null;
  }

  Future<void> _stopPortSafely(AudioPort port) async {
    try {
      await port.pause();
    } on Object {
      // Slot might already be stopped or torn down during disposal.
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await cancelTransition(restoreVolume: false);
    for (final sub in _subs) {
      await sub.cancel();
    }
    _subs.clear();
    _isCrossfading.dispose();
  }
}
