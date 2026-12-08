import 'package:flutter/foundation.dart';

import '../../core/model/catalog_models.dart';
import '../../core/model/music_info.dart';
import '../../core/sdk/catalog/catalog_parsers.dart';
import '../shell/shell_nav_state.dart';

/// Navigation route targets inside the desktop content viewport.
@immutable
sealed class ContentRoute {
  const ContentRoute();
}

/// Top-level sidebar destination route.
final class DestinationRoute extends ContentRoute {
  const DestinationRoute(this.destination);

  final ShellDestination destination;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DestinationRoute && destination == other.destination;

  @override
  int get hashCode => destination.hashCode;
}

/// Online playlist detail route.
final class PlaylistDetailRoute extends ContentRoute {
  const PlaylistDetailRoute({
    required this.source,
    required this.id,
    required this.name,
    this.coverUrl,
    this.author,
    this.description,
    this.playCount,
  });

  factory PlaylistDetailRoute.fromItem(SongListItem item) => PlaylistDetailRoute(
    source: item.source,
    id: item.id,
    name: item.name,
    coverUrl: item.img,
    author: item.author.isEmpty ? null : item.author,
    description: item.desc,
    playCount: item.playCount,
  );

  final String source;
  final String id;
  final String name;
  final String? coverUrl;
  final String? author;
  final String? description;
  final String? playCount;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaylistDetailRoute &&
          source == other.source &&
          id == other.id &&
          name == other.name &&
          coverUrl == other.coverUrl &&
          author == other.author &&
          description == other.description &&
          playCount == other.playCount;

  @override
  int get hashCode =>
      Object.hash(source, id, name, coverUrl, author, description, playCount);
}

/// Album detail route backed by [CatalogAlbumSeed].
final class AlbumDetailRoute extends ContentRoute {
  const AlbumDetailRoute(this.seed);

  final CatalogAlbumSeed seed;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AlbumDetailRoute &&
          seed.source == other.seed.source &&
          seed.id == other.seed.id &&
          seed.mid == other.seed.mid &&
          seed.name == other.seed.name &&
          seed.artistName == other.seed.artistName &&
          seed.artistId == other.seed.artistId &&
          seed.picUrl == other.seed.picUrl &&
          seed.publishTime == other.seed.publishTime &&
          seed.trackCount == other.seed.trackCount &&
          seed.company == other.seed.company;

  @override
  int get hashCode => Object.hash(
    seed.source,
    seed.id,
    seed.mid,
    seed.name,
    seed.artistName,
    seed.artistId,
    seed.picUrl,
    seed.publishTime,
    seed.trackCount,
    seed.company,
  );
}

/// Artist detail route backed by [CatalogArtistSeed].
final class ArtistDetailRoute extends ContentRoute {
  const ArtistDetailRoute(this.seed);

  final CatalogArtistSeed seed;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ArtistDetailRoute &&
          seed.source == other.seed.source &&
          seed.id == other.seed.id &&
          seed.mid == other.seed.mid &&
          seed.name == other.seed.name &&
          seed.alias == other.seed.alias &&
          seed.picUrl == other.seed.picUrl &&
          seed.musicCount == other.seed.musicCount &&
          seed.albumCount == other.seed.albumCount;

  @override
  int get hashCode => Object.hash(
    seed.source,
    seed.id,
    seed.mid,
    seed.name,
    seed.alias,
    seed.picUrl,
    seed.musicCount,
    seed.albumCount,
  );
}

/// Leaderboard detail route backed by a [LeaderboardItem].
final class LeaderboardDetailRoute extends ContentRoute {
  const LeaderboardDetailRoute({required this.source, required this.board});

  final String source;
  final LeaderboardItem board;

  String get effectiveSource =>
      board.source.isNotEmpty ? board.source : (source.isNotEmpty ? source : MusicSources.wy);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LeaderboardDetailRoute &&
          source == other.source &&
          board.id == other.board.id &&
          board.bangid == other.board.bangid &&
          board.name == other.board.name &&
          board.coverImg == other.board.coverImg &&
          board.source == other.board.source;

  @override
  int get hashCode => Object.hash(
    source,
    board.id,
    board.bangid,
    board.name,
    board.coverImg,
    board.source,
  );
}
