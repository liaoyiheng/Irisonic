import 'package:material_ui/material_ui.dart';

import '../detail/album_detail_page.dart';
import '../detail/artist_detail_page.dart';
import '../detail/leaderboard_detail_page.dart';
import '../detail/playlist_detail_page.dart';
import '../discover/discover_page.dart';
import '../home/home_page.dart';
import '../search/search_page.dart';
import '../shell/shell_nav_state.dart';
import 'content_route.dart';

/// Resolves [route] to a desktop content page, or `null` for shell placeholders.
Widget? buildContentPage(ContentRoute route) {
  return switch (route) {
    DestinationRoute(:final destination) => switch (destination) {
      ShellDestination.home => const HomePage(),
      ShellDestination.discover => const DiscoverPage(),
      ShellDestination.search => const SearchPage(),
      ShellDestination.pins ||
      ShellDestination.recentlyAdded ||
      ShellDestination.artists ||
      ShellDestination.albums ||
      ShellDestination.songs ||
      ShellDestination.downloaded ||
      ShellDestination.allPlaylists ||
      ShellDestination.favorites =>
        null,
    },
    PlaylistDetailRoute() => PlaylistDetailPage(
      key: ValueKey<ContentRoute>(route),
      route: route,
    ),
    AlbumDetailRoute() => AlbumDetailPage(
      key: ValueKey<ContentRoute>(route),
      route: route,
    ),
    ArtistDetailRoute() => ArtistDetailPage(
      key: ValueKey<ContentRoute>(route),
      route: route,
    ),
    LeaderboardDetailRoute() => LeaderboardDetailPage(
      key: ValueKey<ContentRoute>(route),
      route: route,
    ),
  };
}
