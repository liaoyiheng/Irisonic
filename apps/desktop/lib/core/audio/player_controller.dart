import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../async/cancel_token.dart';
import '../async/serial_executor.dart';
import '../model/audio_effect_models.dart';
import '../model/music_info.dart';
import '../sdk/desktop_sdk_wiring.dart';
import 'audio_clock.dart';
import 'audio_port.dart';
import 'crossfade_engine.dart';
import 'crossfade_policy.dart';
import 'dsp_controller.dart';
import 'media_kit_audio_port.dart';
import 'media_kit_backend.dart';
import 'output_router.dart';
import 'playback_command_handler.dart';
import 'playback_event_coordinator.dart';
import 'queue_navigator.dart';
import 'track_url_resolver.dart';

/// Serialized desktop playback coordinator implementing [PlaybackCommands] with
/// dual-slot crossfade, DSP management, and WASAPI output hotplug recovery.
class PlayerController implements PlaybackCommands, PlaybackHostDelegate {
  PlayerController({
    required AudioPort slotA,
    required AudioPort slotB,
    required this._resolver,
    DspController? dsp,
    OutputRouter? outputRouter,
    AudioClock clock = const AudioClock(),
    math.Random? random,
    SongTransitionMode initialTransitionMode = SongTransitionMode.off,
    int initialCrossfadeSeconds = 4,
    AudioQuality initialPreferredQuality = AudioQuality.flac,
    bool initialAutoFallbackSource = true,
    PlayMode initialPlayMode = PlayMode.order,
    int initialVolumePercent = 80,
    Duration positionThrottleInterval = const Duration(milliseconds: 250),
    this._isFavoriteLookup,
    this._onToggleFavorite,
    this._onTrackCommitted,
  }) : _navigator = QueueNavigator(random: random),
       _autoFallbackSource = initialAutoFallbackSource,
       _snapshot = ValueNotifier<PlaybackSnapshot>(
         PlaybackSnapshot(
           playMode: initialPlayMode,
           volumePercent: initialVolumePercent.clamp(0, 100),
         ),
       ),
       _transitionMode = ValueNotifier<SongTransitionMode>(
         initialTransitionMode,
       ),
       _crossfadeSeconds = ValueNotifier<int>(
         initialCrossfadeSeconds.clamp(1, 12),
       ),
       _preferredQuality = ValueNotifier<AudioQuality>(initialPreferredQuality),
       _statusMessage = ValueNotifier<String?>(null) {
    _dsp =
        dsp ??
        DspController(targets: _dspTargets(slotA, slotB), clock: clock);
    for (final target in _dspTargets(slotA, slotB)) {
      _dsp.attachTarget(target);
    }
    _outputRouter =
        outputRouter ??
        OutputRouter(ports: <AudioPort>[slotA, slotB], clock: clock);
    _crossfade = CrossfadeEngine(
      slotA: slotA,
      slotB: slotB,
      dsp: _dsp,
      clock: clock,
      onActiveEvent: (e) => _events.onActiveSlotEvent(e),
      onTransitionCommit: ({
        required int trackGeneration,
        required int nextIndex,
        required MusicInfo nextTrack,
        required ResolvedAudio resolved,
        required int durationMs,
        required AudioFormatInfo? format,
      }) => _events.onCrossfadeCommit(
        trackGeneration: trackGeneration,
        nextIndex: nextIndex,
        nextTrack: nextTrack,
        resolved: resolved,
        durationMs: durationMs,
        format: format,
      ),
      onSingleSlotFallbackAdvance: (idx, trk) =>
          _events.onSingleSlotFallbackAdvance(idx, trk),
    );
    _events = PlaybackEventCoordinator(
      host: this,
      executor: _executor,
      crossfade: _crossfade,
      outputRouter: _outputRouter,
      dsp: _dsp,
      resolver: _resolver,
      navigator: _navigator,
      clock: clock,
      positionThrottleInterval: positionThrottleInterval,
    );
    _commands = PlaybackCommandHandler(
      host: this,
      crossfade: _crossfade,
      navigator: _navigator,
      events: _events,
      onToggleFavorite: _onToggleFavorite,
      readStatusMessage: () => _statusMessage.value,
    );
    _outputRouter.startObserving(
      onPreferredLost: (_) => _events.scheduleUnplugRecovery(reloadStream: true),
    );
  }

  /// Convenience factory wiring real [MediaKitAudioPort] slots and
  /// [TrackUrlResolver] from a [DesktopSdkRuntime].
  factory PlayerController.fromSdkRuntime(
    DesktopSdkRuntime runtime, {
    CompletedDownloadLookup? lookupCompletedDownload,
    String Function()? scriptContentHashProvider,
    SongTransitionMode initialTransitionMode = SongTransitionMode.off,
    int initialCrossfadeSeconds = 4,
    AudioQuality initialPreferredQuality = AudioQuality.flac,
    bool initialAutoFallbackSource = true,
    PlayMode initialPlayMode = PlayMode.order,
    int initialVolumePercent = 80,
    Future<bool> Function(String trackId)? isFavoriteLookup,
    Future<void> Function(String trackId, bool nextFavorite)? onToggleFavorite,
    void Function(MusicInfo track, ResolvedAudio audio)? onTrackCommitted,
  }) => PlayerController(
    slotA: MediaKitAudioPort(),
    slotB: MediaKitAudioPort(),
    resolver: TrackUrlResolver(
      userSource: runtime.userApi,
      catalog: runtime.sdk,
      lookupCompletedDownload: lookupCompletedDownload,
      scriptContentHashProvider: scriptContentHashProvider,
    ),
    initialTransitionMode: initialTransitionMode,
    initialCrossfadeSeconds: initialCrossfadeSeconds,
    initialPreferredQuality: initialPreferredQuality,
    initialAutoFallbackSource: initialAutoFallbackSource,
    initialPlayMode: initialPlayMode,
    initialVolumePercent: initialVolumePercent,
    isFavoriteLookup: isFavoriteLookup,
    onToggleFavorite: onToggleFavorite,
    onTrackCommitted: onTrackCommitted,
  );

  final TrackUrlResolver _resolver;
  final QueueNavigator _navigator;
  final SerialExecutor _executor = SerialExecutor();
  final Future<bool> Function(String trackId)? _isFavoriteLookup;
  final Future<void> Function(String trackId, bool nextFavorite)?
  _onToggleFavorite;
  final void Function(MusicInfo track, ResolvedAudio audio)? _onTrackCommitted;

  late final DspController _dsp;
  late final OutputRouter _outputRouter;
  late final CrossfadeEngine _crossfade;
  late final PlaybackEventCoordinator _events;
  late final PlaybackCommandHandler _commands;

  final ValueNotifier<PlaybackSnapshot> _snapshot;
  final ValueNotifier<SongTransitionMode> _transitionMode;
  final ValueNotifier<int> _crossfadeSeconds;
  final ValueNotifier<AudioQuality> _preferredQuality;
  final ValueNotifier<String?> _statusMessage;

  bool _autoFallbackSource;
  bool _disposed = false;
  int _playGeneration = 0;
  CancelToken? _activeResolveCancel;
  ResolvedAudio? _currentResolved;

  @override
  int streamRefreshAttempts = 0;
  @override
  int consecutiveErrors = 0;

  @override
  ValueListenable<PlaybackSnapshot> get snapshot => _snapshot;
  ValueListenable<List<OutputDevice>> get outputDevices =>
      _outputRouter.outputDevices;
  ValueListenable<String> get preferredOutputId =>
      _outputRouter.preferredOutputId;
  ValueListenable<String> get activeOutputId => _outputRouter.activeOutputId;
  ValueListenable<bool> get preferredOutputUnavailable =>
      _outputRouter.preferredUnavailable;
  ValueListenable<AudioFormatInfo?> get currentFormat => _dsp.format;
  ValueListenable<AudioEffectSettings> get dspSettings => _dsp.settings;
  ValueListenable<AudioEffectSettings> get effectiveDspSettings =>
      _dsp.effectiveSettings;
  ValueListenable<DesktopEnhancerMode> get enhancerMode => _dsp.enhancerMode;
  ValueListenable<String?> get statusMessage => _statusMessage;
  ValueListenable<bool> get isCrossfading => _crossfade.isCrossfading;
  ValueListenable<SongTransitionMode> get transitionMode => _transitionMode;
  ValueListenable<int> get crossfadeSeconds => _crossfadeSeconds;
  ValueListenable<AudioQuality> get preferredQuality => _preferredQuality;

  DspController get dsp => _dsp;
  OutputRouter get outputRouter => _outputRouter;
  TrackUrlResolver get resolver => _resolver;
  CrossfadeEngine get crossfade => _crossfade;

  @override
  bool get isDisposed => _disposed;
  @override
  int get playGeneration => _playGeneration;
  @override
  PlaybackSnapshot get currentSnapshot => _snapshot.value;
  @override
  ResolvedAudio? get currentResolved => _currentResolved;
  @override
  SongTransitionMode get currentTransitionMode => _transitionMode.value;
  @override
  int get currentCrossfadeSeconds => _crossfadeSeconds.value;
  @override
  AudioQuality get currentPreferredQuality => _preferredQuality.value;
  @override
  bool get autoFallbackSource => _autoFallbackSource;

  @override
  Future<CommandAck> dispatch(PlaybackCommand command) async {
    if (_disposed) return _disposedAck(command.requestId);

    final supersedes =
        command is PlayCommand ||
        command is PauseCommand ||
        command is NextTrackCommand ||
        command is PreviousTrackCommand;
    if (supersedes) {
      _cancelPendingResolution();
      _executor.invalidatePending();
    }

    try {
      return await _executor.run((enqueuedGen) async {
        if (_disposed) return _disposedAck(command.requestId);
        if (supersedes && enqueuedGen != _executor.generation) {
          return CommandAck(
            requestId: command.requestId,
            ok: false,
            revision: _snapshot.value.revision,
            error: 'Superseded',
          );
        }
        return _commands.execute(command);
      });
    } on CancelledException {
      return CommandAck(
        requestId: command.requestId,
        ok: false,
        revision: _snapshot.value.revision,
        error: 'Cancelled',
      );
    }
  }

  /// Replaces the queue with optional per-index [albumContexts] and plays.
  Future<CommandAck> playQueue(
    List<MusicInfo> queue, {
    int index = 0,
    List<AlbumQueueContext?>? albumContexts,
    PlayMode? playMode,
    String? requestId,
  }) async {
    if (_disposed) return _disposedAck(requestId);
    _cancelPendingResolution();
    _executor.invalidatePending();
    return _executor.run((_) async {
      _navigator.setAlbumContexts(albumContexts);
      if (playMode != null && playMode != _snapshot.value.playMode) {
        emitSnapshot(_snapshot.value.copyWith(playMode: playMode));
      }
      return _commands.handlePlay(
        PlayCommand(queue: queue, index: index, requestId: requestId),
        preserveAlbumContexts: true,
      );
    });
  }

  Future<CommandAck> selectOutput(String deviceId) {
    if (_disposed) return Future<CommandAck>.value(_disposedAck(null));
    return _executor.run((_) async {
      await _crossfade.cancelTransition();
      final selected = await _outputRouter.selectOutput(deviceId);
      if (_currentResolved != null && _snapshot.value.isPlaying) {
        await _dsp.setActiveTrack(_snapshot.value.currentTrack?.id);
      }
      final fellBack =
          selected != deviceId && deviceId != OutputRouter.autoDeviceId;
      return CommandAck(
        ok: true,
        revision: _snapshot.value.revision,
        error: fellBack
            ? 'Preferred output unavailable; fell back to auto'
            : null,
      );
    });
  }

  Future<void> setTransitionMode(SongTransitionMode mode) =>
      _executor.run((_) async {
        if (_transitionMode.value == mode) return;
        _transitionMode.value = mode;
        if (mode == SongTransitionMode.off) {
          await _crossfade.cancelTransition();
        }
      });

  Future<void> setCrossfadeSeconds(int seconds) => _executor.run((_) async {
    final clamped = seconds.clamp(1, 12);
    if (_crossfadeSeconds.value == clamped) return;
    _crossfadeSeconds.value = clamped;
    await _crossfade.cancelTransition();
  });

  void setPreferredQuality(AudioQuality quality) {
    _preferredQuality.value = quality;
  }

  void setAutoFallbackSource(bool enabled) {
    _autoFallbackSource = enabled;
  }

  Future<CommandAck> refreshCurrentTrack() => _executor.run((_) async {
    final track = _snapshot.value.currentTrack;
    final index = _snapshot.value.currentIndex;
    if (track == null || index < 0) {
      return CommandAck(
        ok: false,
        revision: _snapshot.value.revision,
        error: 'No active track',
      );
    }
    await openAndPlayTrack(
      track: track,
      index: index,
      gen: bumpPlayGeneration(),
      isRefresh: true,
      initialPositionMs: _snapshot.value.positionMs,
    );
    return CommandAck(ok: true, revision: _snapshot.value.revision);
  });

  @override
  Future<bool> openAndPlayTrack({
    required MusicInfo track,
    required int index,
    required int gen,
    bool isRefresh = false,
    int initialPositionMs = 0,
  }) async {
    if (_disposed || gen != _playGeneration) return false;
    streamRefreshAttempts = isRefresh ? 1 : 0;
    _crossfade.resetForNewTrack(gen);
    await _crossfade.cancelTransition(restoreVolume: false);
    if (_disposed || gen != _playGeneration) return false;

    _navigator.recordVisited(index);
    _currentResolved = null;
    _statusMessage.value = null;
    _events.resetPositionThrottle();
    final favorite = await lookupFavorite(track.id);
    if (_disposed || gen != _playGeneration) return false;

    emitSnapshot(
      _snapshot.value.copyWith(
        currentTrack: track,
        currentIndex: index,
        positionMs: initialPositionMs,
        durationMs: QueueNavigator.parseTrackIntervalMs(track.interval),
        isPlaying: false,
        isBuffering: true,
        isFavorite: favorite,
        qualityBadge: '',
      ),
    );

    final token = CancelToken();
    _activeResolveCancel = token;
    final resolved = await _resolveTrackUrl(track, gen, isRefresh, token);
    if (_disposed || token.isCancelled || gen != _playGeneration) return false;
    if (resolved == null) {
      emitSnapshot(
        _snapshot.value.copyWith(isBuffering: false, isPlaying: false),
      );
      _statusMessage.value ??= '无法解析《${track.name}》的播放链接';
      return false;
    }

    return _startResolvedPlayback(
      track: track,
      resolved: resolved,
      gen: gen,
      token: token,
      initialPositionMs: initialPositionMs,
    );
  }

  Future<ResolvedAudio?> _resolveTrackUrl(
    MusicInfo track,
    int gen,
    bool isRefresh,
    CancelToken token,
  ) async {
    try {
      return await _resolver.resolve(
        track,
        isRefresh: isRefresh,
        preferredQuality: _preferredQuality.value,
        autoFallbackSource: _autoFallbackSource,
        cancel: token,
        onStatus: (msg) {
          if (gen == _playGeneration && !_disposed) _statusMessage.value = msg;
        },
      );
    } on CancelledException {
      return null;
    } on Object catch (err) {
      if (gen == _playGeneration && !_disposed) {
        _statusMessage.value = '解析失败: $err';
      }
      return null;
    }
  }

  Future<bool> _startResolvedPlayback({
    required MusicInfo track,
    required ResolvedAudio resolved,
    required int gen,
    required CancelToken token,
    required int initialPositionMs,
  }) async {
    consecutiveErrors = 0;
    _currentResolved = resolved;
    await _dsp.setActiveTrack(track.id);
    await _crossfade.activePort.setVolume(_snapshot.value.volumePercent);
    await _crossfade.activePort.open(
      resolved,
      initialPositionMs: initialPositionMs,
    );
    if (_disposed || token.isCancelled || gen != _playGeneration) return false;
    await _crossfade.activePort.play();
    if (_disposed || gen != _playGeneration) return false;

    emitSnapshot(
      _snapshot.value.copyWith(
        isPlaying: true,
        isBuffering: false,
        qualityBadge: resolved.qualityBadge,
      ),
    );
    _onTrackCommitted?.call(track, resolved);
    return true;
  }

  void _cancelPendingResolution() {
    _playGeneration++;
    _activeResolveCancel?.cancel();
    _activeResolveCancel = null;
  }

  @override
  int bumpPlayGeneration() {
    _activeResolveCancel?.cancel();
    _activeResolveCancel = null;
    return ++_playGeneration;
  }

  @override
  void emitSnapshot(PlaybackSnapshot next) {
    if (_disposed) return;
    _snapshot.value = next.copyWith(revision: _snapshot.value.revision + 1);
  }

  @override
  void setStatusMessage(String? message) {
    if (!_disposed) _statusMessage.value = message;
  }

  @override
  void commitResolved(ResolvedAudio resolved) {
    _currentResolved = resolved;
  }

  @override
  Future<bool> lookupFavorite(String trackId) async =>
      _isFavoriteLookup != null
      ? await _isFavoriteLookup(trackId)
      : _snapshot.value.isFavorite;

  @override
  void notifyTrackCommitted(MusicInfo track, ResolvedAudio audio) {
    _onTrackCommitted?.call(track, audio);
  }

  CommandAck _disposedAck(String? requestId) => CommandAck(
    requestId: requestId,
    ok: false,
    revision: _snapshot.value.revision,
    error: 'PlayerController has been disposed',
  );

  static List<DspAudioTarget> _dspTargets(AudioPort a, AudioPort b) =>
      <DspAudioTarget>[
        if (a is DspAudioTarget) a as DspAudioTarget,
        if (b is DspAudioTarget) b as DspAudioTarget,
      ];

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _cancelPendingResolution();
    await _crossfade.dispose();
    await _outputRouter.dispose();
    _dsp.dispose();
    for (final port in _crossfade.allPorts) {
      await port.dispose();
    }
    _snapshot.dispose();
    _transitionMode.dispose();
    _crossfadeSeconds.dispose();
    _preferredQuality.dispose();
    _statusMessage.dispose();
  }
}
