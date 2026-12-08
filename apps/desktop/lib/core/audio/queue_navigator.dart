import 'dart:math' as math;

import '../model/music_info.dart';
import 'crossfade_policy.dart';

/// Pure queue index and shuffle history helper for [PlayerController].
class QueueNavigator {
  QueueNavigator({math.Random? random}) : _random = random ?? math.Random();

  final math.Random _random;
  final List<int> _shuffleHistory = <int>[];
  List<AlbumQueueContext?> _albumContexts = const <AlbumQueueContext?>[];

  void setAlbumContexts(List<AlbumQueueContext?>? contexts) {
    _albumContexts = contexts == null
        ? const <AlbumQueueContext?>[]
        : List<AlbumQueueContext?>.unmodifiable(contexts);
  }

  void clearHistory() => _shuffleHistory.clear();

  AlbumQueueContext? albumAt(int index) {
    if (index < 0 || index >= _albumContexts.length) return null;
    return _albumContexts[index];
  }

  void recordVisited(int index) {
    if (index < 0) return;
    if (_shuffleHistory.isEmpty || _shuffleHistory.last != index) {
      _shuffleHistory.add(index);
      if (_shuffleHistory.length > 64) {
        _shuffleHistory.removeAt(0);
      }
    }
  }

  /// Picks the next queue index for [playMode]. Returns `null` when [queue]
  /// is empty or when [autoTriggered] stops on [PlayMode.singleStop].
  int? nextIndex({
    required List<MusicInfo> queue,
    required int currentIndex,
    required PlayMode playMode,
    required bool autoTriggered,
  }) {
    if (queue.isEmpty) return null;
    if (autoTriggered && playMode == PlayMode.singleStop) return null;
    if (autoTriggered && playMode == PlayMode.single) {
      return currentIndex.clamp(0, queue.length - 1);
    }
    if (queue.length == 1) return 0;

    final base = currentIndex < 0 || currentIndex >= queue.length
        ? 0
        : currentIndex;
    if (playMode == PlayMode.shuffle) {
      final offset = 1 + _random.nextInt(queue.length - 1);
      return (base + offset) % queue.length;
    }
    return (base + 1) % queue.length;
  }

  /// Picks the previous queue index for [playMode].
  int? previousIndex({
    required List<MusicInfo> queue,
    required int currentIndex,
    required PlayMode playMode,
  }) {
    if (queue.isEmpty) return null;
    if (queue.length == 1) return 0;

    if (playMode == PlayMode.shuffle && _shuffleHistory.length >= 2) {
      _shuffleHistory.removeLast();
      final prev = _shuffleHistory.last;
      if (prev >= 0 && prev < queue.length) return prev;
    }

    final base = currentIndex < 0 || currentIndex >= queue.length
        ? 0
        : currentIndex;
    return (base - 1 + queue.length) % queue.length;
  }

  /// Parses `mm:ss` or `hh:mm:ss` track interval strings into milliseconds.
  static int parseTrackIntervalMs(String? interval) {
    if (interval == null || interval.trim().isEmpty) return 0;
    final parts = interval.split(':');
    if (parts.length < 2 || parts.length > 3) return 0;
    var seconds = 0;
    for (final part in parts) {
      final v = int.tryParse(part.trim());
      if (v == null || v < 0) return 0;
      seconds = seconds * 60 + v;
    }
    return seconds * 1000;
  }
}
