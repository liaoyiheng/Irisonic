import 'dart:async';

import '../async/serial_executor.dart';
import '../model/music_info.dart';
import 'audio_clock.dart';
import 'audio_port.dart';
import 'crossfade_engine.dart';
import 'crossfade_policy.dart';
import 'dsp_controller.dart';
import 'output_router.dart';
import 'queue_navigator.dart';
import 'track_url_resolver.dart';

/// Host callbacks used by [PlaybackEventCoordinator] to mutate controller state.
abstract interface class PlaybackHostDelegate {
  bool get isDisposed;
  int get playGeneration;
  PlaybackSnapshot get currentSnapshot;
  ResolvedAudio? get currentResolved;
  SongTransitionMode get currentTransitionMode;
  int get currentCrossfadeSeconds;
  AudioQuality get currentPreferredQuality;
  bool get autoFallbackSource;
  int get streamRefreshAttempts;
  set streamRefreshAttempts(int value);
  int get consecutiveErrors;
  set consecutiveErrors(int value);

  void emitSnapshot(PlaybackSnapshot next);
  void setStatusMessage(String? message);
  int bumpPlayGeneration();
  void commitResolved(ResolvedAudio resolved);
  Future<bool> lookupFavorite(String trackId);
  void notifyTrackCommitted(MusicInfo track, ResolvedAudio audio);
  Future<bool> openAndPlayTrack({
    required MusicInfo track,
    required int index,
    required int gen,
    bool isRefresh,
    int initialPositionMs,
  });
}

/// Handles active [AudioPort] events, crossfade promotion commits, stream
/// error retries, and serialized WASAPI unplug recovery.
class PlaybackEventCoordinator {
  PlaybackEventCoordinator({
    required this._host,
    required this._executor,
    required this._crossfade,
    required this._outputRouter,
    required this._dsp,
    required this._resolver,
    required this._navigator,
    required this._clock,
    required this._positionThrottleInterval,
  });

  final PlaybackHostDelegate _host;
  final SerialExecutor _executor;
  final CrossfadeEngine _crossfade;
  final OutputRouter _outputRouter;
  final DspController _dsp;
  final TrackUrlResolver _resolver;
  final QueueNavigator _navigator;
  final AudioClock _clock;
  final Duration _positionThrottleInterval;

  DateTime? _lastPositionEmitAt;
  DateTime? _lastUnplugRecoveryAt;
  bool _unplugRecoveryQueued = false;

  void resetPositionThrottle() {
    _lastPositionEmitAt = null;
  }

  void onActiveSlotEvent(AudioEvent event) {
    if (_host.isDisposed) return;
    switch (event) {
      case AudioReadyEvent(:final durationMs):
        _host.consecutiveErrors = 0;
        if (durationMs > 0) {
          _host.emitSnapshot(
            _host.currentSnapshot.copyWith(
              durationMs: durationMs,
              isBuffering: false,
            ),
          );
        }
      case AudioPositionEvent(:final positionMs, :final durationMs):
        _handlePositionTick(positionMs, durationMs);
      case AudioFormatEvent(:final sampleRateHz, :final channels):
        unawaited(_dsp.onFormatChanged(sampleRateHz, channels));
      case AudioCompletedEvent():
        unawaited(_handleActiveCompleted());
      case AudioErrorEvent(:final message, :final code):
        unawaited(_handleActiveError(message, code));
    }
  }

  void _handlePositionTick(int positionMs, int durationMs) {
    final st = _host.currentSnapshot;
    final effectiveDuration = durationMs > 0 ? durationMs : st.durationMs;
    unawaited(
      _crossfade.onProgress(
        positionMs: positionMs,
        durationMs: effectiveDuration,
        isPlaying: st.isPlaying,
        transitionMode: _host.currentTransitionMode,
        crossfadeSeconds: _host.currentCrossfadeSeconds,
        playMode: st.playMode,
        currentAlbum: _navigator.albumAt(st.currentIndex),
        lookupNext: _lookupNextForPreload,
        resolveTrack: (track, cancel) => _resolver.resolve(
          track,
          preferredQuality: _host.currentPreferredQuality,
          autoFallbackSource: _host.autoFallbackSource,
          cancel: cancel,
        ),
      ),
    );

    final now = _clock.now();
    final last = _lastPositionEmitAt;
    if (last != null && now.difference(last) < _positionThrottleInterval) {
      return;
    }
    _lastPositionEmitAt = now;
    if (positionMs != st.positionMs || effectiveDuration != st.durationMs) {
      _host.emitSnapshot(
        st.copyWith(positionMs: positionMs, durationMs: effectiveDuration),
      );
    }
  }

  ({int index, MusicInfo track, AlbumQueueContext? album})?
  _lookupNextForPreload() {
    final st = _host.currentSnapshot;
    final idx = _navigator.nextIndex(
      queue: st.queue,
      currentIndex: st.currentIndex,
      playMode: st.playMode,
      autoTriggered: true,
    );
    if (idx == null || idx < 0 || idx >= st.queue.length) return null;
    if (st.playMode == PlayMode.single) return null;
    return (index: idx, track: st.queue[idx], album: _navigator.albumAt(idx));
  }

  Future<void> _handleActiveCompleted() async {
    if (_host.isDisposed) return;
    final capturedGen = _host.playGeneration;
    await _executor.run((_) async {
      if (_host.isDisposed || capturedGen != _host.playGeneration) return;
      if (_crossfade.pendingPlan?.kind == TransitionKind.gaplessAlbum &&
          _crossfade.hasStandbyReady) {
        final promoted = await _crossfade.promoteStandbyGapless();
        if (promoted != null) {
          await _commitTransitionPayload(
            trackGeneration: promoted.trackGeneration,
            nextIndex: promoted.nextIndex,
            nextTrack: promoted.nextTrack,
            resolved: promoted.resolved,
            durationMs: promoted.durationMs,
            format: promoted.format,
          );
          return;
        }
      }
      await _crossfade.cancelTransition();
      final st = _host.currentSnapshot;
      if (st.playMode == PlayMode.singleStop) {
        await _crossfade.activePort.pause();
        _host.emitSnapshot(st.copyWith(isPlaying: false));
        return;
      }
      if (st.playMode == PlayMode.single) {
        await _crossfade.activePort.seek(0);
        await _crossfade.activePort.play();
        _host.emitSnapshot(st.copyWith(positionMs: 0, isPlaying: true));
        return;
      }
      final nextIdx = _navigator.nextIndex(
        queue: st.queue,
        currentIndex: st.currentIndex,
        playMode: st.playMode,
        autoTriggered: true,
      );
      if (nextIdx == null) return;
      final nextGen = _host.bumpPlayGeneration();
      await _host.openAndPlayTrack(
        track: st.queue[nextIdx],
        index: nextIdx,
        gen: nextGen,
        isRefresh: false,
        initialPositionMs: 0,
      );
    });
  }

  Future<void> onCrossfadeCommit({
    required int trackGeneration,
    required int nextIndex,
    required MusicInfo nextTrack,
    required ResolvedAudio resolved,
    required int durationMs,
    required AudioFormatInfo? format,
  }) async {
    if (_host.isDisposed || trackGeneration != _host.playGeneration) return;
    await _executor.run(
      (_) => _commitTransitionPayload(
        trackGeneration: trackGeneration,
        nextIndex: nextIndex,
        nextTrack: nextTrack,
        resolved: resolved,
        durationMs: durationMs,
        format: format,
      ),
    );
  }

  Future<void> _commitTransitionPayload({
    required int trackGeneration,
    required int nextIndex,
    required MusicInfo nextTrack,
    required ResolvedAudio resolved,
    required int durationMs,
    required AudioFormatInfo? format,
  }) async {
    if (_host.isDisposed || trackGeneration != _host.playGeneration) return;
    final newGen = _host.bumpPlayGeneration();
    _crossfade.resetForNewTrack(newGen);
    _navigator.recordVisited(nextIndex);
    _host.commitResolved(resolved);
    _host.consecutiveErrors = 0;
    _host.streamRefreshAttempts = 0;
    _lastPositionEmitAt = _clock.now();

    await _dsp.setActiveTrack(nextTrack.id);
    if (format != null) {
      await _dsp.onFormatChanged(format.sampleRateHz, format.channels);
    }

    final favorite = await _host.lookupFavorite(nextTrack.id);
    if (_host.isDisposed || newGen != _host.playGeneration) return;

    _host.emitSnapshot(
      _host.currentSnapshot.copyWith(
        currentTrack: nextTrack,
        currentIndex: nextIndex,
        positionMs: 0,
        durationMs: durationMs > 0
            ? durationMs
            : QueueNavigator.parseTrackIntervalMs(nextTrack.interval),
        isPlaying: true,
        isBuffering: false,
        isFavorite: favorite,
        qualityBadge: resolved.qualityBadge,
      ),
    );
    _host.notifyTrackCommitted(nextTrack, resolved);
  }

  Future<void> onSingleSlotFallbackAdvance(
    int nextIndex,
    MusicInfo nextTrack,
  ) async {
    if (_host.isDisposed) return;
    final capturedGen = _host.playGeneration;
    await _executor.run((_) async {
      if (_host.isDisposed || capturedGen != _host.playGeneration) return;
      final nextGen = _host.bumpPlayGeneration();
      await _host.openAndPlayTrack(
        track: nextTrack,
        index: nextIndex,
        gen: nextGen,
        isRefresh: false,
        initialPositionMs: 0,
      );
    });
  }

  Future<void> _handleActiveError(String message, String? code) async {
    if (_host.isDisposed) return;
    if (_looksLikeOutputError(message, code)) {
      await _outputRouter.refreshOutputs();
      final recentlyRecovered =
          _lastUnplugRecoveryAt != null &&
          _clock.now().difference(_lastUnplugRecoveryAt!) <
              const Duration(seconds: 2);
      if (!recentlyRecovered) {
        scheduleUnplugRecovery(reloadStream: true);
      }
      return;
    }
    if (_unplugRecoveryQueued) return;

    final capturedGen = _host.playGeneration;
    await _executor.run((_) async {
      if (_host.isDisposed ||
          capturedGen != _host.playGeneration ||
          _unplugRecoveryQueued) {
        return;
      }
      await _recoverOrAdvanceOnStreamError(message);
    });
  }

  Future<void> _recoverOrAdvanceOnStreamError(String message) async {
    final st = _host.currentSnapshot;
    final track = st.currentTrack;
    if (track == null) return;

    final hasLocalPath =
        track.meta.filePath != null && track.meta.filePath!.trim().isNotEmpty;
    if (_host.streamRefreshAttempts < 1 && !hasLocalPath) {
      _host.streamRefreshAttempts++;
      _host.setStatusMessage('播放连接中断，正在刷新链接...');
      final nextGen = _host.bumpPlayGeneration();
      final ok = await _host.openAndPlayTrack(
        track: track,
        index: st.currentIndex,
        gen: nextGen,
        isRefresh: true,
        initialPositionMs: st.positionMs,
      );
      if (ok) return;
    }

    _host.consecutiveErrors++;
    _host.setStatusMessage(message);
    final canAdvance =
        _host.consecutiveErrors <= 2 &&
        st.queue.length > 1 &&
        st.playMode != PlayMode.singleStop;
    if (!canAdvance) {
      _host.emitSnapshot(st.copyWith(isPlaying: false, isBuffering: false));
      return;
    }
    final nextIdx = _navigator.nextIndex(
      queue: st.queue,
      currentIndex: st.currentIndex,
      playMode: st.playMode,
      autoTriggered: true,
    );
    if (nextIdx == null) return;
    final nextGen = _host.bumpPlayGeneration();
    await _host.openAndPlayTrack(
      track: st.queue[nextIdx],
      index: nextIdx,
      gen: nextGen,
      isRefresh: false,
      initialPositionMs: 0,
    );
  }

  void scheduleUnplugRecovery({required bool reloadStream}) {
    if (_host.isDisposed || _unplugRecoveryQueued) return;
    _unplugRecoveryQueued = true;
    unawaited(
      _executor.run((_) async {
        try {
          if (_host.isDisposed) return;
          final st = _host.currentSnapshot;
          final wasPlaying = st.isPlaying;
          final savedPosMs = st.positionMs;
          final resolved = _host.currentResolved;
          final track = st.currentTrack;

          await _crossfade.cancelTransition();
          await _outputRouter.fallbackToAuto(markPreferredUnavailable: true);
          _lastUnplugRecoveryAt = _clock.now();

          if (reloadStream && track != null && resolved != null && wasPlaying) {
            await _dsp.setActiveTrack(track.id);
            await _crossfade.activePort.setVolume(st.volumePercent);
            await _crossfade.activePort.open(
              resolved,
              initialPositionMs: savedPosMs,
            );
            await _crossfade.activePort.play();
          }
        } finally {
          _unplugRecoveryQueued = false;
        }
      }),
    );
  }

  bool _looksLikeOutputError(String message, String? code) {
    if (code != null && code.startsWith('ao_')) return true;
    final lower = message.toLowerCase();
    final mentionsDevice =
        lower.contains('wasapi') ||
        lower.contains('audio device') ||
        lower.contains('endpoint');
    return mentionsDevice && _outputRouter.preferredUnavailable.value;
  }
}
