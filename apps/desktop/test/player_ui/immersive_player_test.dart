import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/app/bootstrap.dart';
import 'package:irisonic_desktop/core/audio/audio_port.dart';
import 'package:irisonic_desktop/core/model/catalog_models.dart';
import 'package:irisonic_desktop/core/model/music_info.dart';
import 'package:irisonic_desktop/core/theme/irisonic_theme.dart';
import 'package:irisonic_desktop/features/player/immersive_player.dart';
import 'package:material_ui/material_ui.dart';

import '../features/content_test_fixtures.dart';

void main() {
  late HttpOverrides? previousOverrides;

  setUp(() {
    previousOverrides = HttpOverrides.current;
    HttpOverrides.global = RejectingHttpOverrides();
  });

  tearDown(() {
    HttpOverrides.global = previousOverrides;
  });

  MusicInfo sampleTrack() => const MusicInfo(
    id: 'wy_100',
    name: 'Midnight Glass',
    singer: 'Aurora',
    source: MusicSources.wy,
    meta: MusicMeta(
      songId: '100',
      albumName: 'Pulse',
      picUrl: 'https://example.invalid/cover.jpg',
      qualitys: <QualityItem>[QualityItem(type: 'flac', size: '24M')],
    ),
  );

  testWidgets('renders safely without track and tolerates image failure with track', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final playback = InMemoryPlaybackCommands();
    addTearDown(playback.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: IrisonicTheme.light(),
        home: Scaffold(
          body: ImmersivePlayer(
            playback: playback,
            loadLyric: (_) async => null,
            onClose: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('未在播放'), findsOneWidget);

    await playback.dispatch(PlayCommand(track: sampleTrack()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Midnight Glass'), findsOneWidget);
    expect(find.text('Aurora'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Esc calls onClose and play button dispatches TogglePlayPauseCommand', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final playback = InMemoryPlaybackCommands(
      initial: PlaybackSnapshot(
        currentTrack: sampleTrack(),
        durationMs: 180000,
        positionMs: 1500,
        isPlaying: false,
      ),
    );
    addTearDown(playback.dispose);

    var closeCount = 0;
    var fxOpened = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: IrisonicTheme.dark(),
        home: Scaffold(
          body: ImmersivePlayer(
            playback: playback,
            loadLyric: (_) async => const LyricData(
              lyric: '[00:01.00]Lyric line one\n[00:05.00]Lyric line two',
            ),
            onClose: () => closeCount++,
            onOpenAudioFx: () => fxOpened = true,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(playback.snapshot.value.isPlaying, isFalse);
    await tester.tap(find.byTooltip('播放'));
    await tester.pump();
    expect(playback.snapshot.value.isPlaying, isTrue);

    await tester.tap(find.byTooltip('均衡器与音效'));
    await tester.pump();
    expect(fxOpened, isTrue);

    await tester.tap(find.text('歌词'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('队列'), findsOneWidget);

    await tester.tap(find.text('队列'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('继续播放'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(closeCount, 1);
  });
}
