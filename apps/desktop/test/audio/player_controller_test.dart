import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/core/audio/audio_port.dart';
import 'package:irisonic_desktop/core/audio/crossfade_engine.dart';
import 'package:irisonic_desktop/core/audio/crossfade_policy.dart';
import 'package:irisonic_desktop/core/audio/player_controller.dart';
import 'package:irisonic_desktop/core/audio/track_url_resolver.dart';
import 'package:irisonic_desktop/core/model/music_info.dart';

import 'audio_test_fakes.dart';

void main() {
  group('PlayerController & CrossfadeEngine', () {
    late FakeAudioClock clock;
    late FakeAudioPort slotA;
    late FakeAudioPort slotB;
    late FakeUserSourcePort userSource;
    late TrackUrlResolver resolver;
    late PlayerController controller;

    setUp(() {
      clock = FakeAudioClock();
      slotA = FakeAudioPort(
        name: 'A',
        initialOutputs: const <OutputDevice>[
          OutputDevice(id: 'auto', description: 'Auto', isDefault: true),
          OutputDevice(id: 'wasapi/dac', description: 'USB DAC'),
        ],
      );
      slotB = FakeAudioPort(
        name: 'B',
        initialOutputs: const <OutputDevice>[
          OutputDevice(id: 'auto', description: 'Auto', isDefault: true),
          OutputDevice(id: 'wasapi/dac', description: 'USB DAC'),
        ],
      );
      userSource = FakeUserSourcePort();
      resolver = TrackUrlResolver(
        userSource: userSource,
        fileExists: (_) => false,
        clock: clock,
      );
      controller = PlayerController(
        slotA: slotA,
        slotB: slotB,
        resolver: resolver,
        clock: clock,
        random: math.Random(42),
        initialTransitionMode: SongTransitionMode.crossfade,
        initialCrossfadeSeconds: 4,
      );
    });

    tearDown(() async {
      await controller.dispose();
      await userSource.dispose();
    });

    test('stale_resolver_does_not_open', () async {
      final track1 = makeTestTrack('wy_1', name: 'Slow Track');
      final track2 = makeTestTrack('wy_2', name: 'Fast Track');
      final slowCompleter = Completer<String?>();

      userSource.onGetMusicUrl = (track, quality) {
        if (track.id == 'wy_1') return slowCompleter.future;
        return Future<String?>.value('https://cdn.example.com/wy_2/$quality.mp3');
      };

      final f1 = controller.dispatch(PlayCommand(track: track1));
      await Future<void>.delayed(Duration.zero);

      final ack2 = await controller.dispatch(PlayCommand(track: track2));
      expect(ack2.ok, isTrue);

      // Late completion for track1 must NOT open on either AudioPort.
      slowCompleter.complete('https://cdn.example.com/wy_1/stale.mp3');
      final ack1 = await f1;
      expect(ack1.ok, isFalse);

      final openedIds = <String>[
        ...slotA.openedSources.map((s) => s.trackId),
        ...slotB.openedSources.map((s) => s.trackId),
      ];
      expect(openedIds, <String>['wy_2']);
      expect(controller.snapshot.value.currentTrack?.id, 'wy_2');
    });

    test('ordered_consecutive_same_album_bypasses', () async {
      final t1 = makeTestTrack('wy_1', albumId: 'alb1', interval: '00:20');
      final t2 = makeTestTrack('wy_2', albumId: 'alb1', interval: '00:20');
      final contexts = <AlbumQueueContext>[
        const AlbumQueueContext(
          source: MusicSources.wy,
          albumId: 'alb1',
          discNumber: 1,
          trackNumber: 1,
        ),
        const AlbumQueueContext(
          source: MusicSources.wy,
          albumId: 'alb1',
          discNumber: 1,
          trackNumber: 2,
        ),
      ];

      await controller.playQueue(
        <MusicInfo>[t1, t2],
        index: 0,
        albumContexts: contexts,
        playMode: PlayMode.order,
      );

      slotA.emitEvent(const AudioReadyEvent(durationMs: 20000));
      slotA.emitEvent(
        const AudioPositionEvent(positionMs: 11000, durationMs: 20000),
      );
      await Future<void>.delayed(Duration.zero);

      // Standby opens for gapless album, never starts volume crossfade.
      expect(slotB.openedSources.map((s) => s.trackId), <String>['wy_2']);
      expect(
        controller.crossfade.pendingPlan?.kind,
        TransitionKind.gaplessAlbum,
      );
      slotB.emitEvent(const AudioReadyEvent(durationMs: 20000));
      slotA.emitEvent(
        const AudioPositionEvent(positionMs: 17000, durationMs: 20000),
      );
      await Future<void>.delayed(Duration.zero);

      expect(controller.isCrossfading.value, isFalse);
      expect(slotA.currentVolume, 80);

      // Completion hands off gaplessly to slotB.
      slotA.emitEvent(const AudioCompletedEvent());
      for (var i = 0; i < 6; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(controller.snapshot.value.currentTrack?.id, 'wy_2');
      expect(controller.snapshot.value.currentIndex, 1);
      expect(slotB.isPlaying, isTrue);
    });

    test('shuffled_duplicate_album_names_fade_when_eligible', () async {
      final t1 = makeTestTrack(
        'wy_1',
        albumName: 'Greatest Hits',
        albumId: 'alb1',
        interval: '00:20',
      );
      final t2 = makeTestTrack(
        'tx_2',
        source: MusicSources.tx,
        albumName: 'Greatest Hits',
        albumId: 'alb1',
        interval: '00:20',
      );
      final contexts = <AlbumQueueContext>[
        const AlbumQueueContext(
          source: MusicSources.wy,
          albumId: 'alb1',
          discNumber: 1,
          trackNumber: 1,
        ),
        const AlbumQueueContext(
          source: MusicSources.wy,
          albumId: 'alb1',
          discNumber: 1,
          trackNumber: 2,
        ),
      ];

      await controller.playQueue(
        <MusicInfo>[t1, t2],
        index: 0,
        albumContexts: contexts,
        playMode: PlayMode.shuffle,
      );

      slotA.emitEvent(const AudioReadyEvent(durationMs: 20000));
      slotA.emitEvent(
        const AudioPositionEvent(positionMs: 11000, durationMs: 20000),
      );
      await Future<void>.delayed(Duration.zero);

      expect(controller.crossfade.pendingPlan?.kind, TransitionKind.crossfade);
      slotB.emitEvent(const AudioReadyEvent(durationMs: 20000));
      await Future<void>.delayed(Duration.zero);

      // Entering 4s crossfade window starts dual-slot ramp.
      slotA.emitEvent(
        const AudioPositionEvent(positionMs: 16500, durationMs: 20000),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.isCrossfading.value, isTrue);
      expect(slotB.isPlaying, isTrue);

      await clock.advance(const Duration(seconds: 4));
      expect(controller.isCrossfading.value, isFalse);
      expect(controller.snapshot.value.currentIndex, 1);
      expect(controller.snapshot.value.currentTrack?.id, 'tx_2');
      expect(slotB.currentVolume, 80);
    });

    test('endpoint_unplug_during_crossfade_advances_once', () async {
      final t1 = makeTestTrack('wy_1', interval: '00:20');
      final t2 = makeTestTrack('wy_2', interval: '00:20');
      final t3 = makeTestTrack('wy_3', interval: '00:20');

      await controller.selectOutput('wasapi/dac');
      expect(controller.activeOutputId.value, 'wasapi/dac');
      expect(controller.preferredOutputUnavailable.value, isFalse);

      await controller.playQueue(<MusicInfo>[t1, t2, t3], index: 0);
      slotA.emitEvent(const AudioReadyEvent(durationMs: 20000));

      // Pre-resolve t2 and start crossfade.
      slotA.emitEvent(
        const AudioPositionEvent(positionMs: 11000, durationMs: 20000),
      );
      await Future<void>.delayed(Duration.zero);
      slotB.emitEvent(const AudioReadyEvent(durationMs: 20000));
      await Future<void>.delayed(Duration.zero);
      slotA.emitEvent(
        const AudioPositionEvent(positionMs: 16500, durationMs: 20000),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.isCrossfading.value, isTrue);

      // Simulate USB DAC unplug during crossfade: device disappears & both slots error.
      const remaining = <OutputDevice>[
        OutputDevice(id: 'auto', description: 'Auto', isDefault: true),
      ];
      slotA.setOutputsAndNotify(remaining);
      slotB.setOutputsAndNotify(remaining);
      slotA.emitEvent(
        const AudioErrorEvent(message: 'WASAPI endpoint lost', code: 'ao_wasapi'),
      );
      slotB.emitEvent(
        const AudioErrorEvent(message: 'WASAPI endpoint lost', code: 'ao_wasapi'),
      );
      await Future<void>.delayed(Duration.zero);

      expect(controller.isCrossfading.value, isFalse);
      expect(controller.activeOutputId.value, 'auto');
      expect(controller.preferredOutputId.value, 'wasapi/dac');
      expect(controller.preferredOutputUnavailable.value, isTrue);
      // Must NOT double-skip during unplug recovery.
      expect(controller.snapshot.value.currentIndex, 0);

      // Completing t1 advances exactly once to t2 (index 1), never to t3.
      slotA.emitEvent(const AudioCompletedEvent());
      await Future<void>.delayed(Duration.zero);

      expect(controller.snapshot.value.currentIndex, 1);
      expect(controller.snapshot.value.currentTrack?.id, 'wy_2');
    });

    test('computes equal-power cos/sin envelope capped by max(1, out+in)', () {
      final start = CrossfadeEngine.computeEnvelope(0.0, 100);
      expect(start.outVolume, 100);
      expect(start.inVolume, 0);

      final mid = CrossfadeEngine.computeEnvelope(0.5, 100);
      // At t=0.5, cos(pi/4)=sin(pi/4)=0.7071, sum=1.4142 -> scaled to 50/50!
      expect(mid.outVolume, 50);
      expect(mid.inVolume, 50);
      expect(mid.outVolume + mid.inVolume, lessThanOrEqualTo(100));

      final end = CrossfadeEngine.computeEnvelope(1.0, 100);
      expect(end.outVolume, 0);
      expect(end.inVolume, 100);
    });

    test('skips fade on short tracks and cleans up deterministically on seek/pause', () async {
      final shortTrack = makeTestTrack('wy_short', interval: '00:06');
      final longTrack = makeTestTrack('wy_long', interval: '00:20');
      final longTrack2 = makeTestTrack('wy_long_2', interval: '00:20');

      await controller.playQueue(<MusicInfo>[shortTrack, longTrack], index: 0);
      slotA.emitEvent(const AudioReadyEvent(durationMs: 6000)); // < 4 + 3 = 7s
      slotA.emitEvent(
        const AudioPositionEvent(positionMs: 4000, durationMs: 6000),
      );
      await Future<void>.delayed(Duration.zero);

      expect(slotB.openedSources, isEmpty);
      expect(controller.isCrossfading.value, isFalse);

      // Long tracks: start crossfade, then seek cancels transition cleanly.
      await controller.playQueue(<MusicInfo>[longTrack, longTrack2], index: 0);
      slotA.emitEvent(const AudioReadyEvent(durationMs: 20000));
      slotA.emitEvent(
        const AudioPositionEvent(positionMs: 11000, durationMs: 20000),
      );
      await Future<void>.delayed(Duration.zero);
      slotB.emitEvent(const AudioReadyEvent(durationMs: 20000));
      await Future<void>.delayed(Duration.zero);
      slotA.emitEvent(
        const AudioPositionEvent(positionMs: 16500, durationMs: 20000),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.isCrossfading.value, isTrue);

      await controller.dispatch(const SeekCommand(positionMs: 5000));
      expect(controller.isCrossfading.value, isFalse);
      expect(slotA.currentVolume, 80);
      expect(slotB.isPlaying, isFalse);
    });

    test('missing preferred device falls back to auto and exposes preferredOutputUnavailable', () async {
      final ack = await controller.selectOutput('wasapi/missing-headset');
      expect(ack.ok, isTrue);
      expect(controller.activeOutputId.value, 'auto');
      expect(controller.preferredOutputId.value, 'wasapi/missing-headset');
      expect(controller.preferredOutputUnavailable.value, isTrue);
    });

    test('throttles position updates to <= 4 Hz with monotonic snapshot revisions', () async {
      final revisions = <int>[];
      controller.snapshot.addListener(() {
        revisions.add(controller.snapshot.value.revision);
      });

      await controller.dispatch(
        PlayCommand(track: makeTestTrack('wy_1', interval: '01:00')),
      );
      slotA.emitEvent(const AudioReadyEvent(durationMs: 60000));
      final revBeforeTicks = controller.snapshot.value.revision;

      // Rapid 50ms position ticks over 200ms -> at most 1 emitted tick.
      for (var ms = 100; ms <= 250; ms += 50) {
        slotA.emitEvent(AudioPositionEvent(positionMs: ms, durationMs: 60000));
        await clock.advance(const Duration(milliseconds: 50));
      }
      expect(
        controller.snapshot.value.revision - revBeforeTicks,
        lessThanOrEqualTo(2),
      );

      for (var i = 1; i < revisions.length; i++) {
        expect(revisions[i], greaterThan(revisions[i - 1]));
      }
    });
  });
}
