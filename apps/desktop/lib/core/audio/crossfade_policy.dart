import 'package:flutter/foundation.dart';

import '../model/music_info.dart';

/// Album sequence metadata used to detect consecutive album playback.
@immutable
class AlbumQueueContext {
  const AlbumQueueContext({
    required this.source,
    required this.albumId,
    this.discNumber = 1,
    this.trackNumber = 0,
  });

  final String source;
  final String albumId;
  final int discNumber;
  final int trackNumber;
}

/// Selected transition strategy between two adjacent tracks.
enum TransitionKind { cut, gaplessAlbum, crossfade }

/// Decision produced by [CrossfadePolicy.plan].
@immutable
class TransitionPlan {
  const TransitionPlan({
    required this.kind,
    required this.windowSeconds,
    required this.reason,
  });

  final TransitionKind kind;
  final int windowSeconds;
  final String reason;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TransitionPlan &&
          kind == other.kind &&
          windowSeconds == other.windowSeconds &&
          reason == other.reason;

  @override
  int get hashCode => Object.hash(kind, windowSeconds, reason);
}

/// Pure policy determining whether two tracks cut, play gaplessly, or crossfade.
abstract final class CrossfadePolicy {
  static TransitionPlan plan({
    required SongTransitionMode mode,
    required int crossfadeSeconds,
    required PlayMode playMode,
    required int currentDurationMs,
    required int nextDurationMs,
    AlbumQueueContext? currentAlbum,
    AlbumQueueContext? nextAlbum,
    bool userInitiated = false,
  }) {
    if (userInitiated) {
      return const TransitionPlan(
        kind: TransitionKind.cut,
        windowSeconds: 0,
        reason: 'userInitiated',
      );
    }
    if (mode == SongTransitionMode.off) {
      return const TransitionPlan(
        kind: TransitionKind.cut,
        windowSeconds: 0,
        reason: 'transitionOff',
      );
    }
    if (playMode == PlayMode.singleStop) {
      return const TransitionPlan(
        kind: TransitionKind.cut,
        windowSeconds: 0,
        reason: 'singleStop',
      );
    }

    final window = crossfadeSeconds.clamp(1, 12);
    if (playMode == PlayMode.order &&
        _isConsecutiveAlbumTrack(currentAlbum, nextAlbum)) {
      return const TransitionPlan(
        kind: TransitionKind.gaplessAlbum,
        windowSeconds: 0,
        reason: 'consecutiveAlbumTrack',
      );
    }

    final minDurationMs = (window + 3) * 1000;
    if (currentDurationMs < minDurationMs || nextDurationMs < minDurationMs) {
      return const TransitionPlan(
        kind: TransitionKind.cut,
        windowSeconds: 0,
        reason: 'trackTooShort',
      );
    }

    return TransitionPlan(
      kind: TransitionKind.crossfade,
      windowSeconds: window,
      reason: 'crossfade',
    );
  }

  static bool _isConsecutiveAlbumTrack(
    AlbumQueueContext? current,
    AlbumQueueContext? next,
  ) {
    if (current == null || next == null) return false;
    if (current.source.isEmpty || current.albumId.isEmpty) return false;
    if (current.source != next.source || current.albumId != next.albumId) {
      return false;
    }
    if (current.trackNumber <= 0 || next.trackNumber <= 0) return false;

    final sameDiscNext =
        next.discNumber == current.discNumber &&
        next.trackNumber == current.trackNumber + 1;
    final nextDiscFirst =
        current.discNumber > 0 &&
        next.discNumber == current.discNumber + 1 &&
        next.trackNumber == 1;
    return sameDiscNext || nextDiscFirst;
  }
}
