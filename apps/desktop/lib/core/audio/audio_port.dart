import 'dart:async';

import 'package:flutter/foundation.dart';

import '../model/music_info.dart';

/// Resolved stream location and HTTP headers ready for [AudioPort.open].
@immutable
class ResolvedAudio {
  const ResolvedAudio({
    required this.uri,
    required this.qualityKey,
    required this.qualityBadge,
    required this.provider,
    required this.trackId,
    this.headers = const <String, String>{},
  });

  final String uri;
  final String qualityKey;
  final String qualityBadge;
  final String provider;
  final String trackId;
  final Map<String, String> headers;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ResolvedAudio &&
          uri == other.uri &&
          qualityKey == other.qualityKey &&
          qualityBadge == other.qualityBadge &&
          provider == other.provider &&
          trackId == other.trackId &&
          mapEquals(headers, other.headers);

  @override
  int get hashCode => Object.hash(
    uri,
    qualityKey,
    qualityBadge,
    provider,
    trackId,
    Object.hashAll(headers.entries.map((e) => Object.hash(e.key, e.value))),
  );
}

/// Audio output device descriptor reported by [AudioPort.listOutputs].
@immutable
class OutputDevice {
  const OutputDevice({
    required this.id,
    required this.description,
    this.isDefault = false,
  });

  final String id;
  final String description;
  final bool isDefault;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is OutputDevice &&
          id == other.id &&
          description == other.description &&
          isDefault == other.isDefault;

  @override
  int get hashCode => Object.hash(id, description, isDefault);
}

/// Asynchronous notifications emitted by an [AudioPort] backend.
sealed class AudioEvent {
  const AudioEvent();
}

final class AudioReadyEvent extends AudioEvent {
  const AudioReadyEvent({required this.durationMs});
  final int durationMs;
}

final class AudioPositionEvent extends AudioEvent {
  const AudioPositionEvent({required this.positionMs, required this.durationMs});
  final int positionMs;
  final int durationMs;
}

final class AudioCompletedEvent extends AudioEvent {
  const AudioCompletedEvent();
}

final class AudioFormatEvent extends AudioEvent {
  const AudioFormatEvent({required this.sampleRateHz, required this.channels});
  final int sampleRateHz;
  final int channels;
}

final class AudioErrorEvent extends AudioEvent {
  const AudioErrorEvent({required this.message, this.code});
  final String message;
  final String? code;
}

/// Low-level audio engine abstraction implemented by desktop player backends.
abstract interface class AudioPort {
  Stream<AudioEvent> get events;

  Future<void> open(ResolvedAudio source, {int initialPositionMs = 0});
  Future<void> play();
  Future<void> pause();
  Future<void> seek(int positionMs);
  Future<void> setVolume(int volumePercent);
  Future<List<OutputDevice>> listOutputs();
  Future<void> switchOutput(String deviceId);
  Future<void> dispose();
}

/// Immutable snapshot of player state exposed to UI and IPC observers.
@immutable
class PlaybackSnapshot {
  const PlaybackSnapshot({
    this.revision = 0,
    this.currentTrack,
    this.positionMs = 0,
    this.durationMs = 0,
    this.isPlaying = false,
    this.isBuffering = false,
    this.playMode = PlayMode.order,
    this.volumePercent = 80,
    this.isFavorite = false,
    this.qualityBadge = '',
    this.queue = const <MusicInfo>[],
    this.currentIndex = -1,
  });

  static const PlaybackSnapshot empty = PlaybackSnapshot();
  static const Object _unset = Object();

  final int revision;
  final MusicInfo? currentTrack;
  final int positionMs;
  final int durationMs;
  final bool isPlaying;
  final bool isBuffering;
  final PlayMode playMode;
  final int volumePercent;
  final bool isFavorite;
  final String qualityBadge;
  final List<MusicInfo> queue;
  final int currentIndex;

  PlaybackSnapshot copyWith({
    int? revision,
    Object? currentTrack = _unset,
    int? positionMs,
    int? durationMs,
    bool? isPlaying,
    bool? isBuffering,
    PlayMode? playMode,
    int? volumePercent,
    bool? isFavorite,
    String? qualityBadge,
    List<MusicInfo>? queue,
    int? currentIndex,
  }) => PlaybackSnapshot(
    revision: revision ?? this.revision,
    currentTrack: identical(currentTrack, _unset)
        ? this.currentTrack
        : currentTrack as MusicInfo?,
    positionMs: positionMs ?? this.positionMs,
    durationMs: durationMs ?? this.durationMs,
    isPlaying: isPlaying ?? this.isPlaying,
    isBuffering: isBuffering ?? this.isBuffering,
    playMode: playMode ?? this.playMode,
    volumePercent: volumePercent ?? this.volumePercent,
    isFavorite: isFavorite ?? this.isFavorite,
    qualityBadge: qualityBadge ?? this.qualityBadge,
    queue: queue ?? this.queue,
    currentIndex: currentIndex ?? this.currentIndex,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaybackSnapshot &&
          revision == other.revision &&
          currentTrack == other.currentTrack &&
          positionMs == other.positionMs &&
          durationMs == other.durationMs &&
          isPlaying == other.isPlaying &&
          isBuffering == other.isBuffering &&
          playMode == other.playMode &&
          volumePercent == other.volumePercent &&
          isFavorite == other.isFavorite &&
          qualityBadge == other.qualityBadge &&
          listEquals(queue, other.queue) &&
          currentIndex == other.currentIndex;

  @override
  int get hashCode => Object.hash(
    revision,
    currentTrack,
    positionMs,
    durationMs,
    isPlaying,
    isBuffering,
    playMode,
    volumePercent,
    isFavorite,
    qualityBadge,
    Object.hashAll(queue),
    currentIndex,
  );
}

/// High-level player commands dispatched from UI, hotkeys, or secondary windows.
sealed class PlaybackCommand {
  const PlaybackCommand({this.requestId});

  final String? requestId;
}

final class PlayCommand extends PlaybackCommand {
  const PlayCommand({super.requestId, this.track, this.queue, this.index});
  final MusicInfo? track;
  final List<MusicInfo>? queue;
  final int? index;
}

final class PauseCommand extends PlaybackCommand {
  const PauseCommand({super.requestId});
}

final class TogglePlayPauseCommand extends PlaybackCommand {
  const TogglePlayPauseCommand({super.requestId});
}

final class NextTrackCommand extends PlaybackCommand {
  const NextTrackCommand({super.requestId});
}

final class PreviousTrackCommand extends PlaybackCommand {
  const PreviousTrackCommand({super.requestId});
}

final class SeekCommand extends PlaybackCommand {
  const SeekCommand({required this.positionMs, super.requestId});
  final int positionMs;
}

final class SetVolumeCommand extends PlaybackCommand {
  const SetVolumeCommand({required this.volumePercent, super.requestId});
  final int volumePercent;
}

final class CyclePlayModeCommand extends PlaybackCommand {
  const CyclePlayModeCommand({super.requestId});
}

final class ToggleFavoriteCommand extends PlaybackCommand {
  const ToggleFavoriteCommand({super.requestId});
}

/// Result returned after [PlaybackCommands.dispatch] processes a command.
@immutable
class CommandAck {
  const CommandAck({
    this.requestId,
    required this.ok,
    required this.revision,
    this.error,
  });

  final String? requestId;
  final bool ok;
  final int revision;
  final String? error;
}

/// Command bus for controlling playback and observing [PlaybackSnapshot].
abstract interface class PlaybackCommands {
  ValueListenable<PlaybackSnapshot> get snapshot;

  Future<CommandAck> dispatch(PlaybackCommand command);

  Future<void> dispose();
}
