import 'package:material_ui/material_ui.dart';

import '../../core/audio/audio_port.dart';
import '../../core/model/music_info.dart';
import '../../core/sdk/catalog/online_catalog_client.dart';
import '../../core/sdk/catalog_port.dart';
import 'content_route.dart';
import 'track_cover_cache.dart';

/// Optional custom builder for network cover images (useful in headless tests).
typedef CoverImageBuilder = Widget Function(
  BuildContext context,
  String url, {
  double? width,
  double? height,
  BoxFit fit,
});

/// Immutable bundle of content-layer services injected via [ContentScope].
@immutable
class ContentServices {
  ContentServices({
    required this.catalog,
    required this.sdk,
    required this.playback,
    ValueNotifier<String>? selectedSource,
    this.coverImageBuilder,
    TrackCoverCache? coverCache,
  }) : selectedSource =
           selectedSource ?? ValueNotifier<String>(MusicSources.all),
       coverCache = coverCache ?? TrackCoverCache(sdk);

  final OnlineCatalogClient catalog;
  final CatalogPort sdk;
  final PlaybackCommands playback;
  final ValueNotifier<String> selectedSource;
  final CoverImageBuilder? coverImageBuilder;
  final TrackCoverCache coverCache;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ContentServices &&
          catalog == other.catalog &&
          sdk == other.sdk &&
          playback == other.playback &&
          selectedSource == other.selectedSource &&
          coverImageBuilder == other.coverImageBuilder;

  @override
  int get hashCode =>
      Object.hash(catalog, sdk, playback, selectedSource, coverImageBuilder);
}

/// Provides [ContentServices] and navigation callback to content pages.
class ContentScope extends InheritedWidget {
  const ContentScope({
    super.key,
    required this.services,
    required this.onNavigate,
    this.currentRoute,
    required super.child,
  });

  final ContentServices services;
  final ValueChanged<ContentRoute> onNavigate;
  final ContentRoute? currentRoute;

  /// Returns the nearest [ContentScope] or throws a descriptive error.
  static ContentScope of(BuildContext context) {
    final scope = maybeOf(context);
    assert(scope != null, 'No ContentScope found in widget tree');
    return scope!;
  }

  /// Returns the nearest [ContentScope], or null if none exists above [context].
  static ContentScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ContentScope>();

  @override
  bool updateShouldNotify(ContentScope oldWidget) =>
      services != oldWidget.services ||
      onNavigate != oldWidget.onNavigate ||
      currentRoute != oldWidget.currentRoute;
}
