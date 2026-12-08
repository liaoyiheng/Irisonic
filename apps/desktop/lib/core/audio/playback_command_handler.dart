import 'dart:math' as math;

import '../model/music_info.dart';
import 'audio_port.dart';
import 'crossfade_engine.dart';
import 'playback_event_coordinator.dart';
import 'queue_navigator.dart';

/// Executes serialized [PlaybackCommand] variants on behalf of
/// [PlayerController].
class PlaybackCommandHandler {
  const PlaybackCommandHandler({
    required this._host,
    required this._crossfade,
    required this._navigator,
    required this._events,
    required this._onToggleFavorite,
    required this._readStatusMessage,
  });

  final PlaybackHostDelegate _host;
  final CrossfadeEngine _crossfade;
  final QueueNavigator _navigator;
  final PlaybackEventCoordinator _events;
  final Future<void> Function(String trackId, bool nextFav)? _onToggleFavorite;
  final String? Function() _readStatusMessage;

  Future<CommandAck> execute(PlaybackCommand command) => switch (command) {
    PlayCommand() => handlePlay(command),
    PauseCommand() => handlePause(command),
    TogglePlayPauseCommand() => _handleTogglePlayPause(command),
    NextTrackCommand() => _handleStep(command, forward: true),
    PreviousTrackCommand() => _handleStep(command, forward: false),
    SeekCommand() => _handleSeek(command),
    SetVolumeCommand() => _handleSetVolume(command),
    CyclePlayModeCommand() => _handleCyclePlayMode(command),
    ToggleFavoriteCommand() => _handleToggleFavorite(command),
  };

  Future<CommandAck> handlePlay(
    PlayCommand command, {
    bool preserveAlbumContexts = false,
  }) async {
    if (command.queue != null && !preserveAlbumContexts) {
      _navigator.setAlbumContexts(null);
    }
    final st = _host.currentSnapshot;
    var queue = command.queue ?? st.queue;
    var index = command.index ?? st.currentIndex;
    var track = command.track;

    if (track != null) {
      final matched = queue.indexWhere((item) => item.id == track!.id);
      if (matched >= 0) {
        index = matched;
      } else {
        queue = <MusicInfo>[...queue, track];
        index = queue.length - 1;
      }
    } else if (queue.isNotEmpty) {
      if (index < 0 || index >= queue.length) index = 0;
      track = queue[index];
    } else if (st.currentTrack != null && _host.currentResolved != null) {
      await _crossfade.activePort.play();
      _host.emitSnapshot(st.copyWith(isPlaying: true));
      return _okAck(command.requestId);
    } else {
      return CommandAck(
        requestId: command.requestId,
        ok: false,
        revision: st.revision,
        error: 'No track or queue to play',
      );
    }

    if (command.queue != null) _navigator.clearHistory();
    _host.emitSnapshot(
      _host.currentSnapshot.copyWith(
        queue: List<MusicInfo>.unmodifiable(queue),
        currentIndex: index,
      ),
    );

    final opened = await _host.openAndPlayTrack(
      track: track,
      index: index,
      gen: _host.bumpPlayGeneration(),
      isRefresh: false,
      initialPositionMs: 0,
    );
    return CommandAck(
      requestId: command.requestId,
      ok: opened,
      revision: _host.currentSnapshot.revision,
      error: opened ? null : (_readStatusMessage() ?? 'Playback aborted'),
    );
  }

  Future<CommandAck> handlePause(PauseCommand command) async {
    _host.bumpPlayGeneration();
    await _crossfade.cancelTransition();
    await _crossfade.activePort.pause();
    _host.emitSnapshot(
      _host.currentSnapshot.copyWith(isPlaying: false, isBuffering: false),
    );
    return _okAck(command.requestId);
  }

  Future<CommandAck> _handleTogglePlayPause(
    TogglePlayPauseCommand command,
  ) async {
    final current = _host.currentSnapshot;
    if (current.isPlaying) {
      return handlePause(PauseCommand(requestId: command.requestId));
    }
    if (_host.currentResolved != null && current.currentTrack != null) {
      await _crossfade.activePort.play();
      _host.emitSnapshot(current.copyWith(isPlaying: true));
      return _okAck(command.requestId);
    }
    final track = current.currentTrack;
    if (track == null || current.currentIndex < 0) {
      return CommandAck(
        requestId: command.requestId,
        ok: false,
        revision: current.revision,
        error: 'No active track',
      );
    }
    final opened = await _host.openAndPlayTrack(
      track: track,
      index: current.currentIndex,
      gen: _host.bumpPlayGeneration(),
      isRefresh: false,
      initialPositionMs: 0,
    );
    return CommandAck(
      requestId: command.requestId,
      ok: opened,
      revision: _host.currentSnapshot.revision,
    );
  }

  Future<CommandAck> _handleStep(
    PlaybackCommand command, {
    required bool forward,
  }) async {
    final st = _host.currentSnapshot;
    final targetIndex = forward
        ? _navigator.nextIndex(
            queue: st.queue,
            currentIndex: st.currentIndex,
            playMode: st.playMode,
            autoTriggered: false,
          )
        : _navigator.previousIndex(
            queue: st.queue,
            currentIndex: st.currentIndex,
            playMode: st.playMode,
          );
    if (targetIndex == null) {
      return CommandAck(
        requestId: command.requestId,
        ok: false,
        revision: st.revision,
        error: 'Queue is empty',
      );
    }
    final opened = await _host.openAndPlayTrack(
      track: st.queue[targetIndex],
      index: targetIndex,
      gen: _host.bumpPlayGeneration(),
      isRefresh: false,
      initialPositionMs: 0,
    );
    return CommandAck(
      requestId: command.requestId,
      ok: opened,
      revision: _host.currentSnapshot.revision,
    );
  }

  Future<CommandAck> _handleSeek(SeekCommand command) async {
    final st = _host.currentSnapshot;
    final clamped = st.durationMs > 0
        ? command.positionMs.clamp(0, st.durationMs)
        : math.max(0, command.positionMs);
    await _crossfade.cancelTransition();
    await _crossfade.activePort.seek(clamped);
    _events.resetPositionThrottle();
    _host.emitSnapshot(st.copyWith(positionMs: clamped));
    return _okAck(command.requestId);
  }

  Future<CommandAck> _handleSetVolume(SetVolumeCommand command) async {
    final clamped = command.volumePercent.clamp(0, 100);
    await _crossfade.setMasterVolume(clamped);
    _host.emitSnapshot(_host.currentSnapshot.copyWith(volumePercent: clamped));
    return _okAck(command.requestId);
  }

  Future<CommandAck> _handleCyclePlayMode(CyclePlayModeCommand command) async {
    final nextMode = _host.currentSnapshot.playMode.next();
    await _crossfade.cancelTransition();
    _host.emitSnapshot(_host.currentSnapshot.copyWith(playMode: nextMode));
    return _okAck(command.requestId);
  }

  Future<CommandAck> _handleToggleFavorite(
    ToggleFavoriteCommand command,
  ) async {
    final st = _host.currentSnapshot;
    final nextFav = !st.isFavorite;
    final track = st.currentTrack;
    if (track != null && _onToggleFavorite != null) {
      await _onToggleFavorite(track.id, nextFav);
    }
    _host.emitSnapshot(st.copyWith(isFavorite: nextFav));
    return _okAck(command.requestId);
  }

  CommandAck _okAck(String? requestId) => CommandAck(
    requestId: requestId,
    ok: true,
    revision: _host.currentSnapshot.revision,
  );
}
