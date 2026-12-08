import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/app/bootstrap.dart';
import 'package:irisonic_desktop/core/model/music_info.dart';
import 'package:irisonic_desktop/core/sdk/catalog/catalog_parsers.dart';
import 'package:irisonic_desktop/features/common/content_route.dart';
import 'package:irisonic_desktop/features/common/content_services.dart';
import 'package:irisonic_desktop/features/detail/artist_detail_page.dart';
import 'package:irisonic_desktop/features/discover/discover_page.dart';
import 'package:material_ui/material_ui.dart';

import 'content_test_fixtures.dart';

void main() {
  setUpAll(() {
    HttpOverrides.global = RejectingHttpOverrides();
  });

  testWidgets('discover_and_artist_and_context_menu_render_cleanly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final tracks = <MusicInfo>[
      makeTestTrack('d1', 'Chart Hit 1'),
      makeTestTrack('d2', 'Chart Hit 2'),
    ];
    final sdk = FakeCatalogPort((action, _) async {
      return switch (action) {
        'getLeaderboards' => <String, Object?>{
          'list': <Object?>[
            <String, Object?>{
              'id': 'hot',
              'bangid': 'hot',
              'name': '热歌榜',
              'source': MusicSources.wy,
            },
          ],
        },
        'getLeaderboardDetail' => <String, Object?>{
          'source': MusicSources.wy,
          'list': tracks.map((t) => t.toJson()).toList(),
        },
        'getSongListTags' => <String, Object?>{
          'hotTag': <Object?>[
            <String, Object?>{'id': 'tag1', 'name': '华语流行'},
          ],
          'tags': const <Object>[],
        },
        _ => const <String, Object?>{},
      };
    });

    final services = ContentServices(
      catalog: buildFakeCatalog(),
      sdk: sdk,
      playback: InMemoryPlaybackCommands(),
      selectedSource: ValueNotifier<String>(MusicSources.wy),
      coverImageBuilder: stubCoverBuilder,
    );

    await tester.pumpWidget(
      wrapWithContentScope(services: services, child: const DiscoverPage()),
    );
    await tester.pumpAndSettle();

    expect(find.text('热歌榜'), findsOneWidget);
    expect(find.text('Chart Hit 1'), findsOneWidget);
    expect(find.text('华语流行'), findsOneWidget);

    final center = tester.getCenter(find.text('Chart Hit 1'));
    await tester.tapAt(center, buttons: 2);
    await tester.pumpAndSettle();

    expect(find.text('下一首播放'), findsOneWidget);
    expect(find.text('显示简介'), findsOneWidget);

    await tester.tap(find.text('下一首播放'));
    await tester.pumpAndSettle();
    expect(services.playback.snapshot.value.isPlaying, isFalse);

    await tester.tap(find.text('显示简介'));
    await tester.pumpAndSettle();
    expect(find.text('关闭'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();

    await tester.pumpWidget(
      wrapWithContentScope(
        services: services,
        child: const ArtistDetailPage(
          route: ArtistDetailRoute(
            CatalogArtistSummary(id: '9', name: 'Aurora', source: MusicSources.wy),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Aurora'), findsAtLeastNWidgets(1));
    expect(find.text('First Light'), findsOneWidget);
    expect(find.text('Midnight Glass'), findsOneWidget);
    expect(find.text('Synth-pop artist'), findsOneWidget);
  });
}
