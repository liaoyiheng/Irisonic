import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/core/audio/audio_port.dart';
import 'package:irisonic_desktop/core/model/catalog_models.dart';
import 'package:irisonic_desktop/core/model/music_info.dart';
import 'package:irisonic_desktop/core/theme/irisonic_theme.dart';
import 'package:irisonic_desktop/features/common/content_route.dart';
import 'package:irisonic_desktop/features/common/cover_art.dart';
import 'package:irisonic_desktop/features/library/library_albums_view.dart';
import 'package:irisonic_desktop/features/library/library_artists_view.dart';
import 'package:irisonic_desktop/features/library/library_controller.dart';
import 'package:irisonic_desktop/features/library/library_page_router.dart';
import 'package:irisonic_desktop/features/shell/shell_nav_state.dart';
import 'package:material_ui/material_ui.dart';

import 'content_test_fixtures.dart';

class _RecordingPlayback implements PlaybackCommands {
  final ValueNotifier<PlaybackSnapshot> _snapshot =
      ValueNotifier<PlaybackSnapshot>(PlaybackSnapshot.empty);
  final List<PlaybackCommand> commands = <PlaybackCommand>[];

  @override
  ValueListenable<PlaybackSnapshot> get snapshot => _snapshot;

  @override
  Future<CommandAck> dispatch(PlaybackCommand command) async {
    commands.add(command);
    return CommandAck(ok: true, revision: commands.length);
  }

  @override
  Future<void> dispose() async => _snapshot.dispose();
}

LibrarySnapshot _buildFixtureSnapshot() {
  const t1 = MusicInfo(id: 't1', name: 'Alpha Dawn', singer: 'Aurora', source: MusicSources.tx, interval: '03:10', meta: MusicMeta(albumId: 'alb_a', albumName: 'Northern Lights'));
  const t2 = MusicInfo(id: 't2', name: 'Beta Pulse', singer: 'Aurora', source: MusicSources.tx, interval: '04:05', meta: MusicMeta(albumId: 'alb_a', albumName: 'Northern Lights'));
  const t3 = MusicInfo(id: 't3', name: 'Gamma Nocturne', singer: 'Chopin', source: MusicSources.wy, interval: '02:30', meta: MusicMeta(albumId: 'alb_b', albumName: 'Velvet Rain'));
  const t4 = MusicInfo(id: 't4', name: 'Delta Drift', singer: 'Miles', source: MusicSources.kg, interval: '05:20', meta: MusicMeta(albumId: 'alb_c', albumName: 'Blue Horizon'));
  return const LibrarySnapshot(
    pins: <LibraryPinItem>[
      LibraryPinItem(id: 'pin_1', title: '我喜欢的音乐', subtitle: '红心歌单', type: LibraryPinType.localPlaylist, targetId: PlaylistIds.love, tapAction: PinTapAction.play),
      LibraryPinItem(id: 'pin_2', title: '热歌榜', subtitle: '网易云榜单', type: LibraryPinType.leaderboard, targetId: 'board_hot', source: MusicSources.wy, tapAction: PinTapAction.open, position: 1),
    ],
    folders: <LibraryFolderGroup>[LibraryFolderGroup(id: 'fld_1', name: '工作专注')],
    playlists: <LibraryPlaylistSummary>[
      LibraryPlaylistSummary(id: PlaylistIds.love, name: '我喜欢的音乐', isBuiltIn: true, tracks: <MusicInfo>[t1, t3]),
      LibraryPlaylistSummary(id: 'pl_1', name: '深夜钢琴', folderId: 'fld_1', tracks: <MusicInfo>[t3]),
      LibraryPlaylistSummary(id: 'pl_2', name: '通勤节奏', tracks: <MusicInfo>[t1, t2]),
    ],
    songs: <MusicInfo>[t1, t2, t3, t4],
    downloads: <DownloadedTrackItem>[
      DownloadedTrackItem(id: 'dl_done', track: t1, filePath: r'D:\Music\Irisonic\Alpha Dawn.flac', sizeBytes: 33973862, quality: 'flac', bitrateKbps: 980),
      DownloadedTrackItem(id: 'dl_active', track: t3, filePath: r'D:\Music\Irisonic\Gamma Nocturne.mp3', sizeBytes: 8400000, quality: '320k', status: DownloadJobStatus.downloading, progress: 0.45),
    ],
  );
}

Widget _wrapLibrary({
  required Widget child,
  required LibraryController controller,
  ThemeData? theme,
}) {
  return MaterialApp(
    theme: theme ?? IrisonicTheme.dark(),
    home: Scaffold(
      body: LibraryScope(controller: controller, child: child),
    ),
  );
}

void _setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  setUpAll(() => HttpOverrides.global = RejectingHttpOverrides());

  testWidgets('all_library_destinations_render_in_light_and_dark_themes', (
    tester,
  ) async {
    _setViewport(tester, const Size(1280, 820));
    final playback = _RecordingPlayback();

    expect(
      buildLibraryPage(ShellDestination.search, playback: playback),
      isNull,
    );
    expect(
      buildLibraryPage(ShellDestination.home, playback: playback),
      isNull,
    );
    expect(
      buildLibraryPage(ShellDestination.discover, playback: playback),
      isNull,
    );

    const destinations = <ShellDestination>[
      ShellDestination.pins,
      ShellDestination.recentlyAdded,
      ShellDestination.artists,
      ShellDestination.albums,
      ShellDestination.songs,
      ShellDestination.downloaded,
      ShellDestination.allPlaylists,
      ShellDestination.favorites,
    ];

    for (final theme in <ThemeData>[IrisonicTheme.light(), IrisonicTheme.dark()]) {
      for (final dest in destinations) {
        final ctrl = LibraryController(initialSnapshot: _buildFixtureSnapshot());
        addTearDown(ctrl.dispose);
        final page = buildLibraryPage(dest, playback: playback);
        expect(page, isNotNull);
        await tester.pumpWidget(
          _wrapLibrary(controller: ctrl, theme: theme, child: page!),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('pins_view_enforces_max_6_reorders_and_triggers_actions', (
    tester,
  ) async {
    _setViewport(tester, const Size(1280, 800));
    final playback = _RecordingPlayback();
    final routes = <ContentRoute>[];
    final ctrl = LibraryController(initialSnapshot: _buildFixtureSnapshot());
    addTearDown(ctrl.dispose);

    // Fill up to 6 pins and ensure 7th is rejected.
    for (var i = 3; i <= 6; i++) {
      expect(
        ctrl.addPin(
          LibraryPinItem(
            id: 'pin_$i',
            title: '歌单 $i',
            targetId: 'target_$i',
            type: LibraryPinType.onlinePlaylist,
          ),
        ),
        isTrue,
      );
    }
    expect(ctrl.pins.length, maxLibraryPins);
    expect(
      ctrl.addPin(
        const LibraryPinItem(
          id: 'pin_7',
          title: 'Overflow',
          targetId: 'target_7',
        ),
      ),
      isFalse,
    );

    await tester.pumpWidget(
      _wrapLibrary(
        controller: ctrl,
        child: buildLibraryPage(
          ShellDestination.pins,
          playback: playback,
          onNavigate: routes.add,
        )!,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('已置顶 6 / 6'), findsOneWidget);
    expect(find.text('已达上限'), findsOneWidget);
    expect(find.text('播放'), findsOneWidget);

    // Reorder first pin to index 1 via controller and verify state & UI update.
    ctrl.reorderPins(0, 1);
    await tester.pumpAndSettle();
    expect(ctrl.pins.first.id, 'pin_2');
    expect(ctrl.pins[1].id, 'pin_1');

    // Trigger OPEN leaderboard pin -> routes to LeaderboardDetailRoute.
    await tester.tap(find.text('热歌榜'));
    await tester.pump();
    expect(routes.last, isA<LeaderboardDetailRoute>());

    // Trigger PLAY local playlist pin -> dispatches PlayCommand.
    await tester.tap(find.text('我喜欢的音乐'));
    await tester.pump();
    expect(playback.commands.last, isA<PlayCommand>());
  });

  testWidgets('albums_and_recently_added_adapt_4_to_6_columns_and_open_route', (
    tester,
  ) async {
    final playback = _RecordingPlayback();
    final routes = <ContentRoute>[];
    final ctrl = LibraryController(initialSnapshot: _buildFixtureSnapshot());
    addTearDown(ctrl.dispose);

    expect(LibraryAlbumsView.columnCountForWidth(700), 4);
    expect(LibraryAlbumsView.columnCountForWidth(900), 5);
    expect(LibraryAlbumsView.columnCountForWidth(1200), 6);

    _setViewport(tester, const Size(1280, 800));
    await tester.pumpWidget(
      _wrapLibrary(
        controller: ctrl,
        child: buildLibraryPage(
          ShellDestination.recentlyAdded,
          playback: playback,
          onNavigate: routes.add,
        )!,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('最近添加'), findsOneWidget);
    final grid = tester.widget<SliverGrid>(find.byType(SliverGrid));
    final delegate =
        grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
    expect(delegate.crossAxisCount, 6);

    await tester.tap(find.text('Northern Lights'));
    await tester.pump();
    expect(routes.single, isA<AlbumDetailRoute>());
  });

  testWidgets('artists_view_renders_250dp_master_detail_and_tnum_track_rows', (
    tester,
  ) async {
    _setViewport(tester, const Size(1280, 800));
    final playback = _RecordingPlayback();
    final ctrl = LibraryController(initialSnapshot: _buildFixtureSnapshot());
    addTearDown(ctrl.dispose);

    await tester.pumpWidget(
      _wrapLibrary(
        controller: ctrl,
        child: buildLibraryPage(ShellDestination.artists, playback: playback)!,
      ),
    );
    await tester.pumpAndSettle();

    final masterSizedBox = tester.widget<SizedBox>(
      find.byWidgetPredicate(
        (w) => w is SizedBox && w.width == LibraryArtistsView.masterPaneWidth,
      ),
    );
    expect(masterSizedBox.width, 250.0);

    // Default selected artist (Aurora) shows Northern Lights & 2 inline tracks with tnum 1 & 2.
    expect(find.text('Northern Lights'), findsOneWidget);
    expect(find.text('Alpha Dawn'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);

    // Select Chopin in left pane -> right detail updates to Velvet Rain.
    await tester.tap(find.text('Chopin'));
    await tester.pumpAndSettle();
    expect(find.text('Velvet Rain'), findsOneWidget);
    expect(find.text('Gamma Nocturne'), findsOneWidget);

    // Only master avatars (3) + header avatar (1) + album cover (1) = 5 CoverArt; zero per-row covers.
    expect(find.byType(CoverArt), findsNWidgets(5));

    await tester.tap(find.text('播放'));
    await tester.pump();
    expect(playback.commands.last, isA<PlayCommand>());
  });

  testWidgets('songs_view_sorts_multi_selects_with_ctrl_shift_and_deletes', (
    tester,
  ) async {
    _setViewport(tester, const Size(1280, 800));
    final playback = _RecordingPlayback();
    final removedBatches = <List<MusicInfo>>[];
    final ctrl = LibraryController(
      initialSnapshot: _buildFixtureSnapshot(),
      delegates: LibraryBackendDelegates(
        onRemoveSongs: (batch) async => removedBatches.add(batch),
      ),
    );
    addTearDown(ctrl.dispose);

    await tester.pumpWidget(
      _wrapLibrary(
        controller: ctrl,
        child: buildLibraryPage(ShellDestination.songs, playback: playback)!,
      ),
    );
    await tester.pumpAndSettle();

    // Sort by 时长 ascending -> Gamma Nocturne (02:30) first.
    await tester.tap(find.text('时长'));
    await tester.pumpAndSettle();
    expect(ctrl.sortedSongs.first.name, 'Gamma Nocturne');

    // Toggle descending -> Delta Drift (05:20) first.
    await tester.tap(find.text('时长'));
    await tester.pumpAndSettle();
    expect(ctrl.sortedSongs.first.name, 'Delta Drift');

    // Reset to title ascending (Alpha, Beta, Delta, Gamma).
    await tester.tap(find.text('标题'));
    await tester.pumpAndSettle();

    // Click Alpha Dawn, then Shift-click Delta Drift -> 3 rows selected.
    await tester.tap(find.text('Alpha Dawn'));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(find.text('Delta Drift'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(find.textContaining('已选 3 首'), findsOneWidget);

    // Ctrl-click Beta Pulse to deselect it -> 2 rows selected.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.text('Beta Pulse'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(find.textContaining('已选 2 首'), findsOneWidget);

    // Press Delete -> confirmation dialog -> confirm removal.
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(find.text('移除所选歌曲'), findsOneWidget);
    await tester.tap(find.text('移除'));
    await tester.pumpAndSettle();

    expect(ctrl.songs.length, 2);
    expect(removedBatches.single.length, 2);

    // Double-click remaining row starts playback at that song.
    await tester.tap(find.text('Beta Pulse'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Beta Pulse'));
    await tester.pump();
    expect((playback.commands.last as PlayCommand).track?.name, 'Beta Pulse');
  });

  testWidgets('downloaded_view_shows_tnum_metadata_progress_and_reveal', (
    tester,
  ) async {
    _setViewport(tester, const Size(1280, 800));
    final playback = _RecordingPlayback();
    final revealedPaths = <String>[];
    final ctrl = LibraryController(
      initialSnapshot: _buildFixtureSnapshot(),
      delegates: LibraryBackendDelegates(
        onRevealInExplorer: revealedPaths.add,
      ),
    );
    addTearDown(ctrl.dispose);

    await tester.pumpWidget(
      _wrapLibrary(
        controller: ctrl,
        child: buildLibraryPage(
          ShellDestination.downloaded,
          playback: playback,
        )!,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('FLAC'), findsOneWidget);
    expect(find.text('320k'), findsOneWidget);
    expect(find.text('32.4 MB'), findsOneWidget);
    expect(find.text('45%'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    await tester.tap(find.byIcon(Icons.folder_open_rounded).first);
    await tester.pump();
    expect(revealedPaths.single, r'D:\Music\Irisonic\Alpha Dawn.flac');
  });

  testWidgets('playlists_and_favorites_views_create_items_and_play_love', (
    tester,
  ) async {
    _setViewport(tester, const Size(1280, 800));
    final playback = _RecordingPlayback();
    final ctrl = LibraryController(initialSnapshot: _buildFixtureSnapshot());
    addTearDown(ctrl.dispose);

    await tester.pumpWidget(
      _wrapLibrary(
        controller: ctrl,
        child: buildLibraryPage(
          ShellDestination.allPlaylists,
          playback: playback,
        )!,
      ),
    );
    await tester.pumpAndSettle();

    // Collapse folder hides its child playlist card.
    expect(find.text('深夜钢琴'), findsOneWidget);
    await tester.tap(find.text('工作专注'));
    await tester.pumpAndSettle();
    expect(find.text('深夜钢琴'), findsNothing);

    // Create new playlist via dialog.
    await tester.tap(find.text('新建歌单'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '周末清晨');
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();
    expect(find.text('周末清晨'), findsOneWidget);

    // Create new folder via dialog.
    await tester.tap(find.text('新建文件夹'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '黑胶收藏');
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();
    expect(find.text('黑胶收藏'), findsOneWidget);

    // Favorites view hero playback.
    await tester.pumpWidget(
      _wrapLibrary(
        controller: ctrl,
        child: buildLibraryPage(ShellDestination.favorites, playback: playback)!,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('我喜欢的音乐'), findsOneWidget);
    await tester.tap(find.text('播放'));
    await tester.pump();
    expect(playback.commands.last, isA<PlayCommand>());
  });
}
