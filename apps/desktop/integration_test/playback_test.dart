import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:irisonic_desktop/core/audio/audio_port.dart';
import 'package:irisonic_desktop/core/audio/eq_graph.dart';
import 'package:irisonic_desktop/core/audio/media_kit_audio_port.dart';
import 'package:irisonic_desktop/core/audio/player_controller.dart';
import 'package:irisonic_desktop/core/audio/track_url_resolver.dart';
import 'package:irisonic_desktop/core/model/audio_effect_models.dart';
import 'package:irisonic_desktop/core/model/catalog_models.dart';
import 'package:irisonic_desktop/core/model/music_info.dart';
import 'package:irisonic_desktop/core/sdk/catalog_port.dart';
import 'package:path/path.dart' as p;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'MediaKitAudioPort plays sine WAV via WASAPI, applies EQ, switches to auto, and crossfades once',
    (tester) async {
      final tempDir = await Directory.systemTemp.createTemp('irisonic_d3_');
      final wav1 = File(p.join(tempDir.path, 'tone_440.wav'));
      final wav2 = File(p.join(tempDir.path, 'tone_660.wav'));
      await _writeSineWav(wav1, frequencyHz: 440.0, durationSeconds: 5);
      await _writeSineWav(wav2, frequencyHz: 660.0, durationSeconds: 5);

      try {
        await _verifySinglePort(wav1.path);
        await _verifyCrossfadeAdvanceOnce(wav1.path, wav2.path);
      } finally {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      }
    },
  );
}

Future<void> _verifySinglePort(String wavPath) async {
  final port = MediaKitAudioPort();
  final events = <AudioEvent>[];
  final sub = port.events.listen(events.add);
  try {
    await port.open(
      ResolvedAudio(
        uri: wavPath,
        qualityKey: 'local',
        qualityBadge: '本地',
        provider: MusicSources.local,
        trackId: 'wav_1',
      ),
    );
    await port.setVolume(30);
    await port.play();

    final ready = await _waitFor(
      () => events.whereType<AudioReadyEvent>().firstOrNull,
      timeout: const Duration(seconds: 6),
    );
    expect(ready, isNotNull);
    expect(ready!.durationMs, greaterThanOrEqualTo(4500));

    final advanced = await _waitFor(
      () => events
          .whereType<AudioPositionEvent>()
          .where((e) => e.positionMs > 0)
          .firstOrNull,
      timeout: const Duration(seconds: 6),
    );
    expect(advanced, isNotNull);

    final format = await _waitFor(
      () => events.whereType<AudioFormatEvent>().firstOrNull,
      timeout: const Duration(seconds: 6),
    );
    expect(format, isNotNull);
    expect(format!.sampleRateHz, 44100);
    expect(format.channels, 2);

    expect(await port.currentAo(), 'wasapi');

    final graph = EqGraph.build(
      const AudioEffectSettings(
        enabled: true,
        bandGainsDb: <double>[2, 0, 0, 0, 0, 3, 0, 0, 0, 0],
      ),
      sampleRateHz: format.sampleRateHz,
      channels: format.channels,
      enhancerMode: DesktopEnhancerMode.wide,
    );
    expect(await port.applyFilterGraph(graph), isTrue);

    final outputs = await port.listOutputs();
    expect(outputs.any((d) => d.id == 'auto'), isTrue);
    await port.switchOutput('auto');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(await port.currentAo(), 'wasapi');
  } finally {
    await sub.cancel();
    await port.dispose();
  }
}

Future<void> _verifyCrossfadeAdvanceOnce(String path1, String path2) async {
  final userSource = _UnusedUserSourcePort();
  final committedIds = <String>[];
  final controller = PlayerController(
    slotA: MediaKitAudioPort(),
    slotB: MediaKitAudioPort(),
    resolver: TrackUrlResolver(userSource: userSource),
    initialTransitionMode: SongTransitionMode.crossfade,
    initialCrossfadeSeconds: 1,
    initialVolumePercent: 30,
    onTrackCommitted: (track, _) => committedIds.add(track.id),
  );

  try {
    final t1 = MusicInfo(
      id: 'local_1',
      name: 'Sine 440',
      source: MusicSources.local,
      interval: '00:05',
      meta: MusicMeta(filePath: path1),
    );
    final t2 = MusicInfo(
      id: 'local_2',
      name: 'Sine 660',
      source: MusicSources.local,
      interval: '00:05',
      meta: MusicMeta(filePath: path2),
    );

    final ack = await controller.playQueue(<MusicInfo>[t1, t2], index: 0);
    expect(ack.ok, isTrue);

    final loadedFirst = await _waitFor(
      () => controller.snapshot.value.durationMs >= 4500 ? true : null,
      timeout: const Duration(seconds: 6),
    );
    expect(loadedFirst, isTrue);

    // Jump near the tail so preload + 1s crossfade complete quickly.
    await controller.dispatch(const SeekCommand(positionMs: 2600));

    final advanced = await _waitFor(
      () => controller.snapshot.value.currentIndex == 1 ? true : null,
      timeout: const Duration(seconds: 10),
    );
    expect(advanced, isTrue);

    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(controller.snapshot.value.currentIndex, 1);
    expect(controller.snapshot.value.currentTrack?.id, 'local_2');
    expect(committedIds, <String>['local_1', 'local_2']);
  } finally {
    await controller.dispose();
    await userSource.dispose();
  }
}

Future<T?> _waitFor<T>(
  T? Function() probe, {
  required Duration timeout,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    final value = probe();
    if (value != null) return value;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  return probe();
}

Future<void> _writeSineWav(
  File file, {
  required double frequencyHz,
  required int durationSeconds,
}) async {
  const sampleRate = 44100;
  const channels = 2;
  const bitsPerSample = 16;
  final numFrames = sampleRate * durationSeconds;
  final dataSize = numFrames * channels * (bitsPerSample ~/ 8);
  final bytes = Uint8List(44 + dataSize);
  final view = ByteData.sublistView(bytes);

  void writeAscii(int offset, String s) {
    for (var i = 0; i < s.length; i++) {
      bytes[offset + i] = s.codeUnitAt(i);
    }
  }

  writeAscii(0, 'RIFF');
  view.setUint32(4, 36 + dataSize, Endian.little);
  writeAscii(8, 'WAVE');
  writeAscii(12, 'fmt ');
  view.setUint32(16, 16, Endian.little);
  view.setUint16(20, 1, Endian.little);
  view.setUint16(22, channels, Endian.little);
  view.setUint32(24, sampleRate, Endian.little);
  view.setUint32(28, sampleRate * channels * 2, Endian.little);
  view.setUint16(32, channels * 2, Endian.little);
  view.setUint16(34, bitsPerSample, Endian.little);
  writeAscii(36, 'data');
  view.setUint32(40, dataSize, Endian.little);

  const amplitude = 2600.0;
  var offset = 44;
  for (var i = 0; i < numFrames; i++) {
    final sample = (math.sin(2.0 * math.pi * frequencyHz * i / sampleRate) *
            amplitude)
        .round()
        .clamp(-32768, 32767);
    view.setInt16(offset, sample, Endian.little);
    view.setInt16(offset + 2, sample, Endian.little);
    offset += 4;
  }

  await file.writeAsBytes(bytes, flush: true);
}

class _UnusedUserSourcePort implements UserSourcePort {
  final ValueNotifier<UserSourceStatus> _status =
      ValueNotifier<UserSourceStatus>(UserSourceStatus.idle);

  @override
  ValueListenable<UserSourceStatus> get status => _status;

  @override
  Future<void> activate(UserScript script) async {}

  @override
  Future<UserSourceStatus> awaitInitialized({Duration? timeout}) async =>
      _status.value;

  @override
  Future<LyricData?> getLyricOverride(MusicInfo track) async => null;

  @override
  Future<String?> getMusicUrl(MusicInfo track, String quality) async => null;

  @override
  Future<String?> getPicOverride(MusicInfo track) async => null;

  @override
  bool supportsAction(String source, String action) => false;

  @override
  Future<void> unload() async {}

  @override
  Future<void> dispose() async => _status.dispose();
}
