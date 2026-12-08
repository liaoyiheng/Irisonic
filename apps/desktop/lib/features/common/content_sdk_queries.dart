import '../../core/async/cancel_token.dart';
import '../../core/model/catalog_models.dart';
import '../../core/model/music_info.dart';
import '../../core/sdk/catalog/online_catalog_client.dart';
import '../../core/sdk/catalog_port.dart';

/// Shared SDK catalog query helpers with `all` source aggregation and cancellation.
abstract final class ContentSdkQueries {
  /// Fetches a page of songlists for [source], interleaving online sources when `all`.
  static Future<SongListPageResult> fetchSongListPage(
    CatalogPort sdk,
    String source, {
    String sortId = '',
    String tagId = '',
    int page = 1,
    CancelToken? cancelToken,
  }) async {
    cancelToken?.throwIfCancelled();
    if (source != MusicSources.all) {
      return _fetchSingleSongListPage(
        sdk,
        source,
        sortId: sortId,
        tagId: tagId,
        page: page,
      );
    }

    final pages = await Future.wait(
      MusicSources.online.map(
        (src) => _safeSongListPage(
          sdk,
          src,
          sortId: sortId,
          tagId: tagId,
          page: page,
        ),
      ),
    );
    cancelToken?.throwIfCancelled();
    final items = interleaveCatalog<SongListItem, String>(
      pages.map((p) => p.list).toList(growable: false),
      (item) => '${item.source}:${item.id}',
    );
    final total = pages.fold<int>(0, (sum, p) => sum + p.total);
    return SongListPageResult(
      list: items,
      total: total,
      page: page,
      limit: items.length,
      source: MusicSources.all,
    );
  }

  static Future<SongListPageResult> _safeSongListPage(
    CatalogPort sdk,
    String source, {
    required String sortId,
    required String tagId,
    required int page,
  }) async {
    try {
      return await _fetchSingleSongListPage(
        sdk,
        source,
        sortId: sortId,
        tagId: tagId,
        page: page,
      );
    } on Exception {
      return SongListPageResult(source: source);
    }
  }

  static Future<SongListPageResult> _fetchSingleSongListPage(
    CatalogPort sdk,
    String source, {
    required String sortId,
    required String tagId,
    required int page,
  }) async {
    final raw = await sdk.dispatch('getSongList', <String, Object?>{
      'source': source,
      'sortId': sortId,
      'tagId': tagId,
      'page': page,
    });
    final parsed = SongListPageResult.fromJson(<String, Object?>{
      ...raw,
      'source': raw['source'] ?? source,
    });
    final stamped = parsed.list
        .map(
          (item) => item.source.isEmpty
              ? SongListItem(
                  id: item.id,
                  name: item.name,
                  author: item.author,
                  img: item.img,
                  desc: item.desc,
                  playCount: item.playCount,
                  total: item.total,
                  source: source,
                  time: item.time,
                )
              : item,
        )
        .toList(growable: false);
    return SongListPageResult(
      list: stamped,
      total: parsed.total,
      page: parsed.page,
      limit: parsed.limit,
      source: source,
    );
  }

  /// Fetches playlist detail tracks and header metadata.
  static Future<SongListDetailResult> fetchSongListDetail(
    CatalogPort sdk,
    String source,
    String id, {
    int page = 1,
    CancelToken? cancelToken,
  }) async {
    cancelToken?.throwIfCancelled();
    final raw = await sdk.dispatch('getSongListDetail', <String, Object?>{
      'source': source,
      'id': id,
      'page': page,
    });
    cancelToken?.throwIfCancelled();
    return SongListDetailResult.fromJson(<String, Object?>{
      ...raw,
      'source': raw['source'] ?? source,
    });
  }

  /// Fetches leaderboards for [source], aggregating online sources when `all`.
  static Future<List<LeaderboardItem>> fetchLeaderboards(
    CatalogPort sdk,
    String source, {
    CancelToken? cancelToken,
  }) async {
    cancelToken?.throwIfCancelled();
    if (source != MusicSources.all) {
      return _fetchSingleLeaderboards(sdk, source);
    }
    final perSource = await Future.wait(
      MusicSources.online.map((src) => _safeLeaderboards(sdk, src)),
    );
    cancelToken?.throwIfCancelled();
    return interleaveCatalog<LeaderboardItem, String>(
      perSource,
      (item) => '${item.source}:${item.bangid}:${item.id}',
    );
  }

  static Future<List<LeaderboardItem>> _safeLeaderboards(
    CatalogPort sdk,
    String source,
  ) async {
    try {
      return await _fetchSingleLeaderboards(sdk, source);
    } on Exception {
      return const <LeaderboardItem>[];
    }
  }

  static Future<List<LeaderboardItem>> _fetchSingleLeaderboards(
    CatalogPort sdk,
    String source,
  ) async {
    final raw = await sdk.dispatch('getLeaderboards', <String, Object?>{
      'source': source,
    });
    final list = raw['list'];
    if (list is! List) return const <LeaderboardItem>[];
    return list
        .whereType<Map<Object?, Object?>>()
        .map((m) {
          final json = m.map((k, v) => MapEntry(k.toString(), v));
          return LeaderboardItem.fromJson(<String, Object?>{
            ...json,
            'source': json['source'] ?? source,
          });
        })
        .toList(growable: false);
  }

  /// Fetches tracks and metadata for a specific leaderboard.
  static Future<SongListDetailResult> fetchLeaderboardDetail(
    CatalogPort sdk,
    String source,
    String bangid, {
    int page = 1,
    CancelToken? cancelToken,
  }) async {
    cancelToken?.throwIfCancelled();
    final raw = await sdk.dispatch('getLeaderboardDetail', <String, Object?>{
      'source': source,
      'bangid': bangid,
      'page': page,
    });
    cancelToken?.throwIfCancelled();
    return SongListDetailResult.fromJson(<String, Object?>{
      ...raw,
      'source': raw['source'] ?? source,
    });
  }

  /// Fetches genre/mood tags for [source] (defaults to `wy` when `all`).
  static Future<SongListTagsResult> fetchSongListTags(
    CatalogPort sdk,
    String source, {
    CancelToken? cancelToken,
  }) async {
    cancelToken?.throwIfCancelled();
    final effective = source == MusicSources.all ? MusicSources.wy : source;
    final raw = await sdk.dispatch('getSongListTags', <String, Object?>{
      'source': effective,
    });
    cancelToken?.throwIfCancelled();
    return SongListTagsResult.fromJson(raw);
  }

  /// Fetches hot search keywords for [source].
  static Future<List<String>> fetchHotSearch(
    CatalogPort sdk,
    String source, {
    CancelToken? cancelToken,
  }) async {
    cancelToken?.throwIfCancelled();
    final raw = await sdk.dispatch('hotSearch', <String, Object?>{
      'source': source,
    });
    cancelToken?.throwIfCancelled();
    final list = raw['list'];
    if (list is! List) return const <String>[];
    return list.whereType<String>().where((s) => s.trim().isNotEmpty).toList();
  }

  /// Searches tracks via SDK `searchMusic`.
  static Future<SearchMusicResult> searchTracks(
    CatalogPort sdk,
    String source,
    String keyword, {
    int page = 1,
    int limit = 30,
    CancelToken? cancelToken,
  }) async {
    cancelToken?.throwIfCancelled();
    final raw = await sdk.dispatch('searchMusic', <String, Object?>{
      'source': source,
      'keyword': keyword,
      'page': page,
      'limit': limit,
    });
    cancelToken?.throwIfCancelled();
    return SearchMusicResult.fromJson(raw);
  }

  /// Searches playlists via SDK `searchSongList`.
  static Future<SongListPageResult> searchSongLists(
    CatalogPort sdk,
    String source,
    String keyword, {
    int page = 1,
    int limit = 15,
    CancelToken? cancelToken,
  }) async {
    cancelToken?.throwIfCancelled();
    final raw = await sdk.dispatch('searchSongList', <String, Object?>{
      'source': source,
      'keyword': keyword,
      'page': page,
      'limit': limit,
    });
    cancelToken?.throwIfCancelled();
    return SongListPageResult.fromJson(raw);
  }
}
