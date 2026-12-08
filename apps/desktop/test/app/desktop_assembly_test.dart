import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/app/bootstrap.dart';
import 'package:irisonic_desktop/app/desktop_sync_adapters.dart';
import 'package:irisonic_desktop/app/primary_app.dart';
import 'package:irisonic_desktop/app/secondary_app.dart';
import 'package:irisonic_desktop/core/audio/audio_port.dart';
import 'package:irisonic_desktop/core/backup/lxmc_codec.dart';
import 'package:irisonic_desktop/core/model/music_info.dart';
import 'package:irisonic_desktop/core/storage/app_database.dart';
import 'package:irisonic_desktop/core/storage/dpapi_credential_store.dart';
import 'package:irisonic_desktop/core/storage/library_repository.dart';
import 'package:irisonic_desktop/core/sync/lx_sync_client.dart';
import 'package:irisonic_desktop/core/window/window_ipc_protocol.dart';
import 'package:irisonic_desktop/core/window/window_roles.dart';
import 'package:irisonic_desktop/features/audio_fx/audio_fx_panel.dart';
import 'package:irisonic_desktop/features/desktop_lyrics/desktop_lyrics_window.dart';
import 'package:irisonic_desktop/features/library/library_controller.dart';
import 'package:irisonic_desktop/features/library/library_pins_view.dart';
import 'package:irisonic_desktop/features/mini_player/mini_player_window.dart';
import 'package:irisonic_desktop/features/player/immersive_player.dart';
import 'package:irisonic_desktop/features/settings/settings_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

class _XorCipher implements DpapiCipher {
  @override
  Uint8List protect(Uint8List bytes, {Uint8List? entropy}) =>
      Uint8List.fromList(bytes.map((b) => b ^ 0x5A).toList());

  @override
  Uint8List unprotect(Uint8List bytes, {Uint8List? entropy}) =>
      Uint8List.fromList(bytes.map((b) => b ^ 0x5A).toList());
}

void main() {
  test('parseWindowLaunchConfig resolves multi-window JSON and CLI fallback', () {
    final mini = parseWindowLaunchConfig(
      windowArguments: '{"role":"miniPlayer","primaryWindowId":"win-0"}',
    );
    expect(mini.role, WindowRole.miniPlayer);
    expect(mini.primaryWindowId, 'win-0');

    final lyrics = parseWindowLaunchConfig(
      windowArguments: '{"role":"desktopLyrics","primaryWindowId":"win-0"}',
    );
    expect(lyrics.role, WindowRole.desktopLyrics);
    expect(lyrics.primaryWindowId, 'win-0');

    final cliFallback = parseWindowLaunchConfig(
      windowArguments: '',
      args: const <String>['--desktop-lyrics'],
    );
    expect(cliFallback.role, WindowRole.desktopLyrics);
    expect(cliFallback.primaryWindowId, isNull);
  });

  testWidgets(
    'PrimaryApp routes to real Library views and opens Settings, AudioFX, and ImmersivePlayer overlays',
    (tester) async {
      tester.view.physicalSize = const Size(1360, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final library = LibraryController();
      final bootstrap = await AppBootstrap.start(
        WindowRole.primary,
        primaryPortsFactory: () async => PrimaryRuntimePorts(
          playback: InMemoryPlaybackCommands(),
          libraryController: library,
        ),
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await bootstrap.dispose();
        library.dispose();
      });

      await tester.pumpWidget(PrimaryApp(bootstrap: bootstrap));
      await tester.pumpAndSettle();

      // Navigate to Library -> 置顶 and verify real LibraryPinsView renders
      await tester.tap(find.text('置顶'));
      await tester.pumpAndSettle();
      expect(find.byType(LibraryPinsView), findsOneWidget);

      // Open AudioFX overlay from titlebar and dismiss with Escape
      await tester.tap(find.byTooltip('音效与均衡器'));
      await tester.pumpAndSettle();
      expect(find.byType(AudioFxPanel), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(AudioFxPanel), findsNothing);

      // Open Settings modal from titlebar
      await tester.tap(find.byTooltip('设置'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsDialog), findsOneWidget);

      await tester.tap(find.byTooltip('关闭设置'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsDialog), findsNothing);

      // Open ImmersivePlayer by clicking cover chip in FloatingPlaybackBar
      await tester.tap(find.byTooltip('展开沉浸播放视图'));
      await tester.pumpAndSettle();
      expect(find.byType(ImmersivePlayer), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(ImmersivePlayer), findsNothing);
    },
  );

  testWidgets(
    'SecondaryApp renders MiniPlayerWindow and DesktopLyricsWindow without primary ports',
    (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final miniBoot = await AppBootstrap.start(WindowRole.miniPlayer);
      expect(miniBoot.primaryPorts, isNull);
      await tester.pumpWidget(SecondaryApp(bootstrap: miniBoot));
      await tester.pumpAndSettle();
      expect(find.byType(MiniPlayerWindow), findsOneWidget);
      await miniBoot.dispose();

      final lyricsBoot = await AppBootstrap.start(WindowRole.desktopLyrics);
      expect(lyricsBoot.primaryPorts, isNull);
      await tester.pumpWidget(SecondaryApp(bootstrap: lyricsBoot));
      await tester.pumpAndSettle();
      expect(find.byType(DesktopLyricsWindow), findsOneWidget);
      await lyricsBoot.dispose();
    },
  );

  test('projectionToFloatingViewModel maps sanitized track, queue, and lyrics', () {
    const track = MusicInfo(
      id: 'wy_101',
      name: 'Night Drive',
      singer: 'Irisonic Band',
      source: MusicSources.wy,
      interval: '03:45',
      meta: MusicMeta(
        songId: '101',
        albumName: 'Midnight',
        picUrl: 'https://img.example.com/cover.jpg?token=secret',
      ),
    );
    final projection = ProjectionSnapshot.fromPlayback(
      const PlaybackSnapshot(
        revision: 7,
        isPlaying: true,
        positionMs: 42000,
        durationMs: 225000,
        volumePercent: 65,
        isFavorite: true,
        currentIndex: 0,
        currentTrack: track,
        queue: <MusicInfo>[track],
      ),
      lyrics: ProjectionLyricSnapshot(
        text: 'Floating through neon rain',
        translation: '穿梭在霓虹细雨中',
        nextLineText: 'Next lyric line',
        timelineOffsetMs: 40000,
      ),
      lyricsLocked: true,
    );

    final vm = projectionToFloatingViewModel(projection);
    expect(vm.title, 'Night Drive');
    expect(vm.artist, 'Irisonic Band');
    expect(vm.coverUrl, 'https://img.example.com/cover.jpg');
    expect(vm.isPlaying, isTrue);
    expect(vm.positionMs, 42000);
    expect(vm.volumePercent, 65);
    expect(vm.queueItems.length, 1);
    expect(vm.timeline.lines.length, 2);
    expect(vm.timeline.lines.first.text, 'Floating through neon rain');
  });

  test('SqliteSyncLibraryAdapter and DpapiSyncCredentialAdapter round-trip', () async {
    final db = AppDatabase.open(':memory:');
    final repo = LibraryRepository(db);
    final tempDir = await Directory.systemTemp.createTemp('irisonic_cred_');
    addTearDown(() {
      db.dispose();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    final syncLib = SqliteSyncLibraryAdapter(db, repo);
    const song = MusicInfo(
      id: 'tx_55',
      name: 'Prism',
      singer: 'Solstice',
      source: MusicSources.tx,
    );
    await syncLib.updatePlaylists(
      (_) => const BackupPlaylistSnapshot(
        defaultList: <MusicInfo>[song],
        loveList: <MusicInfo>[song],
        userList: <ParsedPlaylist>[
          ParsedPlaylist(id: 'user_1', name: 'Focus', tracks: <MusicInfo>[song]),
        ],
      ),
    );
    final readBack = await syncLib.readPlaylists();
    expect(readBack.defaultList.map((t) => t.id), <String>['tx_55']);
    expect(readBack.loveList.map((t) => t.id), <String>['tx_55']);
    expect(readBack.userList.single.name, 'Focus');

    final credStore = DpapiCredentialStore(
      File(p.join(tempDir.path, 'cred.json')),
      cipher: _XorCipher(),
    );
    final credAdapter = DpapiSyncCredentialAdapter(credStore);
    const cred = SyncCredential(
      clientId: 'client-desktop-1',
      key: 'MDEyMzQ1Njc4OWFiY2RlZg==',
    );
    await credAdapter.save('http://127.0.0.1:9527', 'srv-1', cred);
    final loaded = await credAdapter.load('http://127.0.0.1:9527', 'srv-1');
    expect(loaded?.clientId, cred.clientId);
    expect(loaded?.key, cred.key);

    await credAdapter.clear('http://127.0.0.1:9527', 'srv-1');
    expect(await credAdapter.load('http://127.0.0.1:9527', 'srv-1'), isNull);
  });
}
