import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/core/audio/crossfade_policy.dart';
import 'package:irisonic_desktop/core/model/music_info.dart';

void main() {
  group('CrossfadePolicy.plan', () {
    test('returns cut when userInitiated, mode is off, or playMode is singleStop', () {
      final userPlan = CrossfadePolicy.plan(
        mode: SongTransitionMode.crossfade,
        crossfadeSeconds: 4,
        playMode: PlayMode.order,
        currentDurationMs: 180000,
        nextDurationMs: 180000,
        userInitiated: true,
      );
      expect(userPlan.kind, TransitionKind.cut);

      final offPlan = CrossfadePolicy.plan(
        mode: SongTransitionMode.off,
        crossfadeSeconds: 4,
        playMode: PlayMode.order,
        currentDurationMs: 180000,
        nextDurationMs: 180000,
      );
      expect(offPlan.kind, TransitionKind.cut);

      final singleStopPlan = CrossfadePolicy.plan(
        mode: SongTransitionMode.crossfade,
        crossfadeSeconds: 4,
        playMode: PlayMode.singleStop,
        currentDurationMs: 180000,
        nextDurationMs: 180000,
      );
      expect(singleStopPlan.kind, TransitionKind.cut);
    });

    test('returns gaplessAlbum for consecutive album tracks in order mode', () {
      final sameDisc = CrossfadePolicy.plan(
        mode: SongTransitionMode.crossfade,
        crossfadeSeconds: 5,
        playMode: PlayMode.order,
        currentDurationMs: 180000,
        nextDurationMs: 180000,
        currentAlbum: const AlbumQueueContext(
          source: MusicSources.wy,
          albumId: 'alb-1',
          discNumber: 1,
          trackNumber: 2,
        ),
        nextAlbum: const AlbumQueueContext(
          source: MusicSources.wy,
          albumId: 'alb-1',
          discNumber: 1,
          trackNumber: 3,
        ),
      );
      expect(sameDisc.kind, TransitionKind.gaplessAlbum);
      expect(sameDisc.windowSeconds, 0);

      final nextDisc = CrossfadePolicy.plan(
        mode: SongTransitionMode.crossfade,
        crossfadeSeconds: 5,
        playMode: PlayMode.order,
        currentDurationMs: 180000,
        nextDurationMs: 180000,
        currentAlbum: const AlbumQueueContext(
          source: MusicSources.wy,
          albumId: 'alb-1',
          discNumber: 1,
          trackNumber: 10,
        ),
        nextAlbum: const AlbumQueueContext(
          source: MusicSources.wy,
          albumId: 'alb-1',
          discNumber: 2,
          trackNumber: 1,
        ),
      );
      expect(nextDisc.kind, TransitionKind.gaplessAlbum);
    });

    test('uses crossfade when shuffled or non-consecutive and clamps window', () {
      final shuffledAlbum = CrossfadePolicy.plan(
        mode: SongTransitionMode.crossfade,
        crossfadeSeconds: 20,
        playMode: PlayMode.shuffle,
        currentDurationMs: 180000,
        nextDurationMs: 180000,
        currentAlbum: const AlbumQueueContext(
          source: MusicSources.wy,
          albumId: 'alb-1',
          discNumber: 1,
          trackNumber: 1,
        ),
        nextAlbum: const AlbumQueueContext(
          source: MusicSources.wy,
          albumId: 'alb-1',
          discNumber: 1,
          trackNumber: 2,
        ),
      );
      expect(shuffledAlbum.kind, TransitionKind.crossfade);
      expect(shuffledAlbum.windowSeconds, 12);

      final minClamped = CrossfadePolicy.plan(
        mode: SongTransitionMode.crossfade,
        crossfadeSeconds: 0,
        playMode: PlayMode.order,
        currentDurationMs: 10000,
        nextDurationMs: 10000,
      );
      expect(minClamped.kind, TransitionKind.crossfade);
      expect(minClamped.windowSeconds, 1);
    });

    test('returns cut when either track is shorter than window + 3s', () {
      final shortCurrent = CrossfadePolicy.plan(
        mode: SongTransitionMode.crossfade,
        crossfadeSeconds: 5,
        playMode: PlayMode.order,
        currentDurationMs: 7999,
        nextDurationMs: 180000,
      );
      expect(shortCurrent.kind, TransitionKind.cut);

      final shortNext = CrossfadePolicy.plan(
        mode: SongTransitionMode.crossfade,
        crossfadeSeconds: 5,
        playMode: PlayMode.order,
        currentDurationMs: 180000,
        nextDurationMs: 7999,
      );
      expect(shortNext.kind, TransitionKind.cut);
    });
  });
}
