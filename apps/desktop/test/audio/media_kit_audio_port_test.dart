import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/core/audio/audio_port.dart';
import 'package:irisonic_desktop/core/audio/media_kit_audio_port.dart';

import 'audio_test_fakes.dart';

void main() {
  group('MediaKitAudioPort', () {
    late FakeMediaKitBackend backend;
    late MediaKitAudioPort port;

    setUp(() {
      backend = FakeMediaKitBackend();
      port = MediaKitAudioPort(
        backend: backend,
        filterVerifyDelay: Duration.zero,
      );
    });

    tearDown(() async {
      await port.dispose();
    });

    test('initializes required libmpv properties and opens media with headers', () async {
      await port.open(
        const ResolvedAudio(
          uri: 'https://cdn.example.com/stream.flac?token=secret',
          qualityKey: 'flac',
          qualityBadge: '无损',
          provider: 'wy',
          trackId: 'wy_1',
          headers: <String, String>{'Referer': 'https://music.163.com/'},
        ),
        initialPositionMs: 12500,
      );

      expect(backend.properties, <String, String>{
        'vid': 'no',
        'audio-exclusive': 'no',
        'audio-fallback-to-null': 'no',
        'gapless-audio': 'weak',
        'audio-device': 'auto',
        'cache': 'auto',
        'demuxer-max-bytes': '67108864',
        'demuxer-max-back-bytes': '16777216',
        'cache-on-disk': 'no',
      });
      expect(backend.openedCalls.length, 1);
      expect(
        backend.openedCalls.single.headers,
        const <String, String>{'Referer': 'https://music.163.com/'},
      );
      expect(
        backend.openedCalls.single.start,
        const Duration(milliseconds: 12500),
      );
      expect(backend.openedCalls.single.play, isFalse);
    });

    test('maps backend streams to AudioEvent and redacts signed URLs in errors', () async {
      final emitted = <AudioEvent>[];
      final sub = port.events.listen(emitted.add);

      await port.open(
        const ResolvedAudio(
          uri: 'https://cdn.example.com/a.mp3',
          qualityKey: '320k',
          qualityBadge: 'HQ',
          provider: 'wy',
          trackId: 'wy_1',
        ),
      );

      backend.durationCtrl.add(const Duration(seconds: 180));
      backend.audioParamsCtrl.add((sampleRate: 48000, channelCount: 2));
      backend.positionCtrl.add(const Duration(milliseconds: 2400));
      backend.completedCtrl.add(true);
      backend.errorCtrl.add(
        'Failed opening https://user:pass@cdn.example.com/track.flac?sig=secret123&cookie=abc',
      );
      await Future<void>.delayed(Duration.zero);

      expect(emitted.whereType<AudioReadyEvent>().single.durationMs, 180000);
      final format = emitted.whereType<AudioFormatEvent>().single;
      expect(format.sampleRateHz, 48000);
      expect(format.channels, 2);
      final pos = emitted.whereType<AudioPositionEvent>().single;
      expect(pos.positionMs, 2400);
      expect(pos.durationMs, 180000);
      expect(emitted.whereType<AudioCompletedEvent>().length, 1);

      final err = emitted.whereType<AudioErrorEvent>().single;
      expect(err.message, isNot(contains('secret123')));
      expect(err.message, isNot(contains('pass')));
      expect(err.message, contains('?[redacted]'));

      await sub.cancel();
    });

    test('lists outputs with auto, switches output, clamps volume, and seeks exact', () async {
      final outputs = await port.listOutputs();
      expect(outputs.first.id, 'auto');
      expect(outputs.first.isDefault, isTrue);
      expect(outputs.map((d) => d.id), contains('wasapi/{1}'));

      await port.switchOutput('wasapi/{1}');
      expect(backend.lastAudioDevice, 'wasapi/{1}');
      expect(port.currentDeviceId, 'wasapi/{1}');

      await port.setVolume(150);
      expect(backend.lastVolume, 100.0);
      await port.setVolume(-5);
      expect(backend.lastVolume, 0.0);

      await port.seek(42350);
      expect(
        backend.commands.last,
        <String>['seek', '42.3500', 'absolute+exact'],
      );
      expect(await port.currentAo(), 'wasapi');
    });

    test('applyFilterGraph rolls back to last valid graph on failure and clears cleanly', () async {
      const validGraph =
          'lavfi=[volume=volume=-1.00dB,equalizer=f=1000:t=o:w=1:g=3.00,alimiter=limit=0.89125:attack=1.5:release=80:level=0]';
      expect(await port.applyFilterGraph(validGraph), isTrue);
      expect(backend.properties['af'], validGraph);

      backend.rejectNextAfSet = true;
      expect(await port.applyFilterGraph('lavfi=[broken_filter]'), isFalse);
      // Rolled back to previous valid graph.
      expect(backend.properties['af'], validGraph);

      expect(await port.applyFilterGraph(null), isTrue);
      expect(backend.properties['af'], isEmpty);
    });
  });
}
