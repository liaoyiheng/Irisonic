import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/app/bootstrap.dart';
import 'package:irisonic_desktop/core/model/catalog_models.dart';
import 'package:irisonic_desktop/core/model/music_info.dart';
import 'package:irisonic_desktop/core/sdk/catalog/catalog_parsers.dart';
import 'package:irisonic_desktop/core/sdk/catalog_port.dart';
import 'package:irisonic_desktop/features/common/content_page_builder.dart';
import 'package:irisonic_desktop/features/common/content_route.dart';
import 'package:irisonic_desktop/features/common/content_services.dart';
import 'package:irisonic_desktop/features/common/cover_art.dart';
import 'package:irisonic_desktop/features/detail/album_detail_page.dart';
import 'package:irisonic_desktop/features/detail/artist_detail_page.dart';
import 'package:irisonic_desktop/features/detail/leaderboard_detail_page.dart';
import 'package:irisonic_desktop/features/detail/playlist_detail_page.dart';
import 'package:irisonic_desktop/features/discover/discover_page.dart';
import 'package:irisonic_desktop/features/home/home_page.dart';
import 'package:irisonic_desktop/features/search/search_page.dart';
import 'package:irisonic_desktop/features/shell/shell_nav_state.dart';
import 'package:material_ui/material_ui.dart';

import 'content_test_fixtures.dart';

void main() {
  setUpAll(() {
    HttpOverrides.global = RejectingHttpOverrides();
  });

  testWidgets('album_detail_renders_track_numbers_without_row_covers', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final sdk = FakeCatalogPort((_, _) async => const <String, Object?>{});
    final services = ContentServices(
      catalog: buildFakeCatalog(),
      sdk: sdk,
      playback: InMemoryPlaybackCommands(),
      coverImageBuilder: stubCoverBuilder,
    );
    const seed = CatalogAlbumSummary(
      id: '88',
      name: 'Midnight Glass',
      artistName: 'Aurora',
      picUrl: 'https://example.com/album88.jpg',
      source: MusicSources.wy,
    );

    await tester.pumpWidget(
      wrapWithContentScope(
        services: services,
        child: const AlbumDetailPage(route: AlbumDetailRoute(seed)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('First Light'), findsOneWidget);
    expect(find.text('Second Echo'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.byType(CoverArt), findsOneWidget);
  });

  testWidgets('playlist_detail_uses_small_covers_without_index', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final tracks = <MusicInfo>[
      makeTestTrack('p1', 'Playlist Song Alpha', picUrl: 'https://example.com/1.jpg'),
      makeTestTrack('p2', 'Playlist Song Beta', picUrl: 'https://example.com/2.jpg'),
    ];
    final sdk = FakeCatalogPort((action, params) async {
      if (action == 'getSongListDetail') {
        return <String, Object?>{
          'source': MusicSources.wy,
          'list': tracks.map((t) => t.toJson()).toList(),
          'info': const <String, Object?>{'name': 'Chill Mix', 'author': 'DJ'},
        };
      }
      return const <String, Object?>{};
    });
    final services = ContentServices(
      catalog: buildFakeCatalog(),
      sdk: sdk,
      playback: InMemoryPlaybackCommands(),
      coverImageBuilder: stubCoverBuilder,
    );

    await tester.pumpWidget(
      wrapWithContentScope(
        services: services,
        child: const PlaylistDetailPage(
          route: PlaylistDetailRoute(
            source: MusicSources.wy,
            id: 'sl_1',
            name: 'Chill Mix',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Playlist Song Alpha'), findsOneWidget);
    expect(find.text('Playlist Song Beta'), findsOneWidget);
    final covers = tester.widgetList<CoverArt>(find.byType(CoverArt)).toList();
    expect(covers.length, 3);
    expect(covers.where((c) => c.width == 44 && c.height == 44).length, 2);
    expect(find.text('1'), findsNothing);
    expect(find.text('2'), findsNothing);
  });

  testWidgets('search_ignores_stale_response', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final slowCompleter = Completer<JsonObject>();
    final sdk = FakeCatalogPort((action, params) async {
      if (action == 'hotSearch') return const <String, Object?>{'list': <String>[]};
      if (action == 'searchMusic') {
        if (params['keyword'] == 'slow') return slowCompleter.future;
        return <String, Object?>{
          'source': MusicSources.all,
          'list': <Object?>[makeTestTrack('fast_1', 'Fast Result Track').toJson()],
        };
      }
      if (action == 'searchSongList') {
        return const <String, Object?>{'list': <Object>[]};
      }
      return const <String, Object?>{};
    });

    final services = ContentServices(
      catalog: buildFakeCatalog(customFetch: (_, {cancelToken}) async => null),
      sdk: sdk,
      playback: InMemoryPlaybackCommands(),
      coverImageBuilder: stubCoverBuilder,
    );

    await tester.pumpWidget(
      wrapWithContentScope(services: services, child: const SearchPage()),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'slow');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();

    await tester.enterText(find.byType(TextField), 'fast');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(find.text('Fast Result Track'), findsWidgets);

    slowCompleter.complete(<String, Object?>{
      'source': MusicSources.all,
      'list': <Object?>[makeTestTrack('slow_1', 'Stale Slow Track').toJson()],
    });
    await tester.pumpAndSettle();

    expect(find.text('Fast Result Track'), findsWidgets);
    expect(find.text('Stale Slow Track'), findsNothing);
  });

  testWidgets('home_source_capsule_switch_reloads_with_new_source', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final sdk = FakeCatalogPort((action, params) async {
      if (action == 'getSongList') {
        final src = params['source'] as String? ?? MusicSources.wy;
        return <String, Object?>{
          'source': src,
          'list': <Object?>[
            <String, Object?>{
              'id': '${src}_pl',
              'name': 'Playlist For $src',
              'author': 'Curator',
              'source': src,
            },
          ],
        };
      }
      return const <String, Object?>{};
    });

    final services = ContentServices(
      catalog: buildFakeCatalog(customFetch: (_, {cancelToken}) async => null),
      sdk: sdk,
      playback: InMemoryPlaybackCommands(),
      selectedSource: ValueNotifier<String>(MusicSources.wy),
      coverImageBuilder: stubCoverBuilder,
    );

    await tester.pumpWidget(
      wrapWithContentScope(services: services, child: const HomePage()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Playlist For wy'), findsOneWidget);

    await tester.tap(find.text('QQ音乐'));
    await tester.pumpAndSettle();

    expect(services.selectedSource.value, MusicSources.tx);
    expect(find.text('Playlist For tx'), findsOneWidget);
    expect(find.text('Playlist For wy'), findsNothing);
  });

  testWidgets('track_double_click_dispatches_play_with_queue_and_index', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final tracks = <MusicInfo>[
      makeTestTrack('t0', 'Song Zero'),
      makeTestTrack('t1', 'Song One'),
      makeTestTrack('t2', 'Song Two'),
    ];
    final playback = InMemoryPlaybackCommands();
    final sdk = FakeCatalogPort((action, _) async {
      if (action == 'getSongListDetail') {
        return <String, Object?>{
          'source': MusicSources.wy,
          'list': tracks.map((t) => t.toJson()).toList(),
          'info': const <String, Object?>{'name': 'Queue Test'},
        };
      }
      return const <String, Object?>{};
    });
    final services = ContentServices(
      catalog: buildFakeCatalog(),
      sdk: sdk,
      playback: playback,
      coverImageBuilder: stubCoverBuilder,
    );

    await tester.pumpWidget(
      wrapWithContentScope(
        services: services,
        child: const PlaylistDetailPage(
          route: PlaylistDetailRoute(
            source: MusicSources.wy,
            id: 'sl_q',
            name: 'Queue Test',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final target = find.text('Song One');
    await tester.tap(target);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tap(target);
    await tester.pump(const Duration(milliseconds: 100));

    final snap = playback.snapshot.value;
    expect(snap.isPlaying, isTrue);
    expect(snap.currentTrack?.id, 't1');
    expect(snap.currentIndex, 1);
    expect(snap.queue.length, 3);
    expect(snap.queue.map((t) => t.id).toList(), <String>['t0', 't1', 't2']);
  });

  testWidgets('content_page_builder_and_network_error_fallback', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    expect(buildContentPage(const DestinationRoute(ShellDestination.home)), isA<HomePage>());
    expect(buildContentPage(const DestinationRoute(ShellDestination.discover)), isA<DiscoverPage>());
    expect(buildContentPage(const DestinationRoute(ShellDestination.search)), isA<SearchPage>());
    expect(buildContentPage(const DestinationRoute(ShellDestination.pins)), isNull);
    expect(buildContentPage(const DestinationRoute(ShellDestination.favorites)), isNull);
    expect(
      buildContentPage(const ArtistDetailRoute(CatalogArtistSummary(id: '9', name: 'Aurora'))),
      isA<ArtistDetailPage>(),
    );
    expect(
      buildContentPage(
        const LeaderboardDetailRoute(
          source: MusicSources.wy,
          board: LeaderboardItem(id: 'b1', name: 'Hot', bangid: 'b1'),
        ),
      ),
      isA<LeaderboardDetailPage>(),
    );

    final sdk = FakeCatalogPort((_, _) async => const <String, Object?>{});
    final services = ContentServices(
      catalog: buildFakeCatalog(),
      sdk: sdk,
      playback: InMemoryPlaybackCommands(),
    );

    await tester.pumpWidget(
      wrapWithContentScope(
        services: services,
        child: const Column(
          children: <Widget>[
            CoverArt(url: 'https://example.com/broken.jpg', width: 44, height: 44),
            Expanded(child: SearchPage()),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('资料库'));
    await tester.pumpAndSettle();

    expect(find.text('资料库将在 Wave D4 接入'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
