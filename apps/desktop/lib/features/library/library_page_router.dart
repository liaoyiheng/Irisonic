import 'package:material_ui/material_ui.dart';

import '../../core/audio/audio_port.dart';
import '../common/content_route.dart';
import '../shell/shell_nav_state.dart';
import 'library_albums_view.dart';
import 'library_artists_view.dart';
import 'library_controller.dart';
import 'library_pins_view.dart';
import 'library_songs_downloaded_views.dart';

/// Standard scroll padding matching [DesktopShell]'s titlebar and playback bar.
const EdgeInsets libraryPagePadding = EdgeInsets.fromLTRB(28, 64, 28, 112);

/// Maps all 8 library [ShellDestination]s to their desktop views, or `null` otherwise.
Widget? buildLibraryPage(
  ShellDestination destination, {
  required PlaybackCommands playback,
  ValueChanged<ContentRoute>? onNavigate,
  LibraryController? controller,
}) {
  final page = switch (destination) {
    ShellDestination.pins => LibraryPinsView(
      playback: playback,
      onNavigate: onNavigate,
      padding: libraryPagePadding,
    ),
    ShellDestination.recentlyAdded => LibraryAlbumsView(
      playback: playback,
      isRecentlyAdded: true,
      onNavigate: onNavigate,
      padding: libraryPagePadding,
    ),
    ShellDestination.artists => LibraryArtistsView(
      playback: playback,
      padding: libraryPagePadding,
    ),
    ShellDestination.albums => LibraryAlbumsView(
      playback: playback,
      isRecentlyAdded: false,
      onNavigate: onNavigate,
      padding: libraryPagePadding,
    ),
    ShellDestination.songs => LibrarySongsView(
      playback: playback,
      padding: libraryPagePadding,
    ),
    ShellDestination.downloaded => LibraryDownloadedView(
      playback: playback,
      padding: libraryPagePadding,
    ),
    ShellDestination.allPlaylists => LibraryAllPlaylistsView(
      playback: playback,
      padding: libraryPagePadding,
    ),
    ShellDestination.favorites => LibraryFavoritesView(
      playback: playback,
      padding: libraryPagePadding,
    ),
    ShellDestination.search ||
    ShellDestination.home ||
    ShellDestination.discover => null,
  };

  if (page == null) return null;
  if (controller != null) {
    return LibraryScope(controller: controller, child: page);
  }
  return _LibraryScopeFallbackHost(child: page);
}

class _LibraryScopeFallbackHost extends StatefulWidget {
  const _LibraryScopeFallbackHost({required this.child});

  final Widget child;

  @override
  State<_LibraryScopeFallbackHost> createState() =>
      _LibraryScopeFallbackHostState();
}

class _LibraryScopeFallbackHostState extends State<_LibraryScopeFallbackHost> {
  LibraryController? _fallback;

  @override
  void dispose() {
    _fallback?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (LibraryScope.maybeOf(context) != null) {
      return widget.child;
    }
    _fallback ??= LibraryController();
    return LibraryScope(controller: _fallback!, child: widget.child);
  }
}
