import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../async/cancel_token.dart';
import '../../model/music_info.dart';
import 'catalog_parsers.dart';

/// Descriptor for a direct catalog HTTP call executed by an injected fetcher.
@immutable
class CatalogHttpRequest {
  const CatalogHttpRequest({
    required this.source, required this.url, this.method = 'GET',
    this.headers = const <String, String>{}, this.formFields, this.jsonBody,
    this.timeout = const Duration(seconds: 4),
  });

  final String source, url, method;
  final Map<String, String> headers;
  final Map<String, String>? formFields;
  final Map<String, Object?>? jsonBody;
  final Duration timeout;
}

typedef CatalogHttpFetcher = Future<String?> Function(CatalogHttpRequest req, {CancelToken? cancelToken});
typedef CatalogSdkSearch = Future<List<MusicInfo>> Function(String source, String keyword, int page, int limit);
typedef CatalogSdkLeaderboard = Future<List<MusicInfo>> Function(String source, String bangId);
typedef CatalogClock = DateTime Function();

/// Independent direct-HTTP catalog client with SDK fallback, TTL cache, and
/// concurrent in-flight request coalescing.
class OnlineCatalogClient {
  OnlineCatalogClient({
    required this.fetch,
    this.sdkSearch,
    this.sdkLeaderboard,
    CatalogClock? now,
    this.requestTimeout = const Duration(seconds: 12),
    this.aggregateTimeout = const Duration(seconds: 6),
    this.directTimeout = const Duration(seconds: 4),
    this.spotlightTtl = const Duration(minutes: 15),
    this.detailTtl = const Duration(minutes: 30),
  }) : _now = now ?? DateTime.now;

  static const String desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';
  static const String _wyApi = 'https://music.163.com/api';
  static const String _txApi = 'https://u.y.qq.com/cgi-bin/musicu.fcg';
  static const String _kwApi = 'http://search.kuwo.cn/r.s';
  static const String _kgApi = 'http://mobilecdn.kugou.com/api/v3';
  static const String _mgApi = 'https://app.c.nf.migu.cn';
  static const String _mgContent = '$_mgApi/MIGUM2.0/v1.0/content';
  static const String _mgResource = '$_mgApi/MIGUM3.0/resource';
  static const String _mgSearch = 'https://pd.musicapp.migu.cn/MIGUM3.0/v1.0/content/search_all.do';
  static const int _spotlightLimit = 18;
  static const Map<String, String> _spotlightCharts = <String, String>{
    MusicSources.wy: '3779629', MusicSources.tx: '27', MusicSources.kw: '17',
    MusicSources.kg: '31308', MusicSources.mg: '27553319',
  };

  final CatalogHttpFetcher fetch;
  final CatalogSdkSearch? sdkSearch;
  final CatalogSdkLeaderboard? sdkLeaderboard;
  final CatalogClock _now;
  final Duration requestTimeout, aggregateTimeout, directTimeout, spotlightTtl, detailTtl;
  final Map<String, _CacheEntry<Object>> _cache = <String, _CacheEntry<Object>>{};
  final Map<String, _InFlightCall<Object>> _inFlight = <String, _InFlightCall<Object>>{};

  void clearCache() => _cache.clear();

  Future<CatalogSpotlight> discoverSpotlight(String source, {CancelToken? cancelToken}) =>
      _cached<CatalogSpotlight>('catalog:spotlight:$source', spotlightTtl, (s) => s.isNotEmpty, cancelToken, (token) async {
        if (source != MusicSources.all) {
          return await _withinBudget(requestTimeout, token, (scope) => _loadSpotlight(source, scope)) ??
              CatalogSpotlight(source: source);
        }
        final results = await Future.wait(MusicSources.online.map(
          (src) => _withinBudget(aggregateTimeout, token, (scope) => _loadSpotlight(src, scope)),
        ));
        final nonNull = results.whereType<CatalogSpotlight>().toList(growable: false);
        return CatalogSpotlight(
          source: MusicSources.all,
          newAlbums: interleaveCatalog(nonNull.map((s) => s.newAlbums).toList(), (a) => '${a.source}:${a.id}').take(_spotlightLimit).toList(growable: false),
          newSongs: interleaveCatalog(nonNull.map((s) => s.newSongs).toList(), (t) => '${t.source}:${t.id}').take(_spotlightLimit).toList(growable: false),
          hotArtists: interleaveCatalog(nonNull.map((s) => s.hotArtists).toList(), (a) => '${a.source}:${a.id}').take(_spotlightLimit).toList(growable: false),
        );
      });

  Future<CatalogSearchPage<CatalogAlbumSummary>> searchAlbums(
    String source, String query, {int page = 1, int limit = 20, CancelToken? cancelToken}
  ) => _search<CatalogAlbumSummary>(
    source: source, query: query, requestedPage: page, requestedLimit: limit, artist: false,
    parse: parseCatalogAlbumPage, fromTrack: albumFromTrack,
    matches: (a, q) => a.name.toLowerCase().contains(q.toLowerCase()),
    keyOf: (a) => '${a.source}:${a.id}', cancelToken: cancelToken,
  );

  Future<CatalogSearchPage<CatalogArtistSummary>> searchArtists(
    String source, String query, {int page = 1, int limit = 20, CancelToken? cancelToken}
  ) => _search<CatalogArtistSummary>(
    source: source, query: query, requestedPage: page, requestedLimit: limit, artist: true,
    parse: parseCatalogArtistPage, fromTrack: artistFromTrack,
    matches: (a, q) => a.name.toLowerCase().contains(q.toLowerCase()),
    keyOf: (a) => '${a.source}:${a.id}', cancelToken: cancelToken,
  );

  Future<CatalogAlbumDetail> albumDetail(CatalogAlbumSeed seed, {CancelToken? cancelToken}) =>
      _cached<CatalogAlbumDetail>(
        'catalog:album:${seed.source}:${seed.id}', detailTtl,
        (d) => d.tracks.isNotEmpty || d.description != null, cancelToken,
        (token) async => await _withinBudget(requestTimeout, token, (token) async {
          final id = CatalogSyntheticId.remoteId(seed.id, seed.mid);
          final parts = await Future.wait(_albumRequests(seed, id).map((r) => _request(r, token)));
          final detail = parseCatalogAlbumDetail(seed, parts.elementAtOrNull(0), parts.elementAtOrNull(1) ?? parts.elementAtOrNull(0));
          if (detail.tracks.isNotEmpty) return detail;
          final query = detail.album.name.trim().isNotEmpty ? detail.album.name : seed.name;
          final tracks = (await _fallbackTracks(seed.source, query, token)).where((t) => matchesCatalogAlbum(detail.album, t)).toList(growable: false);
          return CatalogAlbumDetail(album: detail.album, description: detail.description, tracks: List.unmodifiable(tracks));
        }) ?? CatalogAlbumDetail(album: seed),
      );

  Future<CatalogArtistDetail> artistDetail(CatalogArtistSeed seed, {CancelToken? cancelToken}) =>
      _cached<CatalogArtistDetail>(
        'catalog:artist:${seed.source}:${seed.id}', detailTtl,
        (d) => d.hotTracks.isNotEmpty || d.albums.isNotEmpty || d.description != null, cancelToken,
        (token) async => await _withinBudget(requestTimeout, token, (token) async {
          final id = CatalogSyntheticId.remoteId(seed.id, seed.mid);
          final parts = await Future.wait(_artistRequests(seed, id).map((r) => _request(r, token)));
          final detail = parseCatalogArtistDetail(seed, parts.elementAtOrNull(0), parts.elementAtOrNull(1), parts.elementAtOrNull(2));
          final tracks = detail.hotTracks.isNotEmpty
              ? detail.hotTracks
              : (await _fallbackTracks(seed.source, detail.artist.name, token)).where((t) => matchesCatalogArtist(detail.artist.name, t.singer)).toList(growable: false);
          final albums = detail.albums.isNotEmpty
              ? detail.albums
              : distinctCatalogBy(tracks.map(albumFromTrack).whereType<CatalogAlbumSummary>(), (a) => a.id)
                  .map((a) => a.withArtist(a.artistName, detail.artist.id)).toList(growable: false);
          return detail.withMusic(List.unmodifiable(tracks), List.unmodifiable(albums));
        }) ?? CatalogArtistDetail(artist: seed),
      );

  Future<CatalogSearchPage<T>> _search<T>({
    required String source, required String query, required int requestedPage, required int requestedLimit,
    required bool artist, required CatalogSearchPage<T> Function(String, CatalogJson?, int, int) parse,
    required T? Function(MusicInfo) fromTrack, required bool Function(T, String) matches,
    required String Function(T) keyOf, CancelToken? cancelToken,
  }) async {
    cancelToken?.throwIfCancelled();
    final trimmed = query.trim();
    if (trimmed.isEmpty) return CatalogSearchPage<T>(source: source);
    final page = requestedPage.clamp(1, maxCatalogTotal ~/ 100);
    final limit = requestedLimit.clamp(1, 100);
    Future<CatalogSearchPage<T>?> load(String provider, Duration budget) =>
        _withinBudget(budget, cancelToken, (scope) => _searchSource(
          source: provider, query: trimmed, page: page, limit: limit, artist: artist,
          parse: parse, fromTrack: fromTrack, matches: matches, keyOf: keyOf,
          cancelToken: scope,
        ));
    if (source != MusicSources.all) {
      return await load(source, requestTimeout) ?? CatalogSearchPage<T>(source: source);
    }
    final results = (await Future.wait(MusicSources.online.map(
      (provider) => load(provider, aggregateTimeout),
    ))).whereType<CatalogSearchPage<T>>().toList(growable: false);
    final total = results.fold<int>(0, (sum, r) => (sum + r.total).clamp(0, maxCatalogTotal));
    return CatalogSearchPage<T>(
      list: interleaveCatalog(results.map((r) => r.list).toList(), keyOf),
      total: total, hasMore: results.any((r) => r.hasMore), source: MusicSources.all,
    );
  }

  Future<CatalogSearchPage<T>> _searchSource<T>({
    required String source, required String query, required int page, required int limit, required bool artist,
    required CatalogSearchPage<T> Function(String, CatalogJson?, int, int) parse,
    required T? Function(MusicInfo) fromTrack, required bool Function(T, String) matches,
    required String Function(T) keyOf, required CancelToken cancelToken,
  }) async {
    cancelToken.throwIfCancelled();
    if (!MusicSources.online.contains(source)) return CatalogSearchPage<T>(source: source);
    final root = await _request(_searchRequest(source, query, page, limit, artist: artist, timeout: directTimeout), cancelToken);
    final direct = parse(source, root, page, limit);
    final pastTotal = direct.total > 0 && (page - 1) * limit >= direct.total;
    if (direct.list.isNotEmpty || pastTotal || (root != null && page > 1 && !direct.hasMore)) {
      return direct;
    }
    final sdk = sdkSearch;
    if (sdk == null) return direct;
    final tracks = await _attempt(cancelToken, () => sdk(source, query, page, limit));
    if (tracks == null) return direct;
    final items = distinctCatalogBy(tracks.map(fromTrack).whereType<T>().where((it) => matches(it, query)), keyOf);
    final total = items.isEmpty ? 0 : ((page - 1) * limit + items.length).clamp(0, maxCatalogTotal);
    return CatalogSearchPage<T>(list: items, total: total, hasMore: tracks.length >= limit, source: source);
  }

  Future<CatalogSpotlight> _loadSpotlight(String source, CancelToken cancelToken) async {
    cancelToken.throwIfCancelled();
    if (!MusicSources.online.contains(source)) return CatalogSpotlight(source: source);
    final modules = await Future.wait(_spotlightRequests(source, directTimeout).map((r) => _request(r, cancelToken)));
    final newAlbums = parseCatalogAlbums(source, modules.elementAtOrNull(0));
    final hotArtists = parseCatalogArtists(source, modules.elementAtOrNull(2));
    final directSongs = parseCatalogTracks(source, modules.elementAtOrNull(1));
    final songs = (directSongs.isNotEmpty ? directSongs : await _spotlightFallback(source, cancelToken)).take(_spotlightLimit).toList(growable: false);
    final albums = (newAlbums.isNotEmpty ? newAlbums : distinctCatalogBy(songs.map(albumFromTrack).whereType<CatalogAlbumSummary>(), (a) => a.id)).take(_spotlightLimit).toList(growable: false);
    final artists = (hotArtists.isNotEmpty ? hotArtists : distinctCatalogBy(songs.map(artistFromTrack).whereType<CatalogArtistSummary>(), (a) => a.id)).take(_spotlightLimit).toList(growable: false);
    return CatalogSpotlight(source: source, newAlbums: albums, newSongs: songs, hotArtists: artists);
  }

  Future<List<MusicInfo>> _spotlightFallback(String source, CancelToken? cancelToken) async {
    final chart = _spotlightCharts[source];
    if (chart == null) return const <MusicInfo>[];
    final board = sdkLeaderboard;
    final chartTracks = board == null ? null : await _attempt(cancelToken, () => board(source, chart));
    if (chartTracks != null && chartTracks.isNotEmpty) return chartTracks;
    return source == MusicSources.mg ? _fallbackTracks(source, '新歌', cancelToken) : const <MusicInfo>[];
  }

  Future<List<MusicInfo>> _fallbackTracks(String source, String query, CancelToken? cancelToken) async {
    final sdk = sdkSearch;
    if (sdk == null || !MusicSources.online.contains(source) || query.trim().isEmpty) return const <MusicInfo>[];
    return await _attempt(cancelToken, () => sdk(source, query, 1, 50)) ?? const <MusicInfo>[];
  }

  CatalogHttpRequest? _searchRequest(String source, String query, int page, int limit, {required bool artist, required Duration timeout}) {
    final offset = (page - 1) * limit;
    return switch (source) {
      MusicSources.wy => _postForm(MusicSources.wy, '$_wyApi/cloudsearch/pc', {'s': query, 'type': artist ? '100' : '10', 'offset': '$offset', 'limit': '$limit', 'total': 'true'}, timeout: timeout),
      MusicSources.tx => _qq('music.search.SearchCgiService', 'DoSearchForQQMusicDesktop', {'query': query, 'search_type': artist ? 9 : 2, 'num_per_page': limit, 'page_num': page}, timeout: timeout),
      MusicSources.kw => _get(MusicSources.kw, _kwApi, query: {'client': 'kt', 'all': query, 'pn': '${page - 1}', 'rn': '$limit', 'ft': artist ? 'artist' : 'album', 'rformat': 'json', 'encoding': 'utf8', 'mobi': '1'}, timeout: timeout),
      MusicSources.kg => _get(MusicSources.kg, '$_kgApi/search/${artist ? 'singer' : 'album'}', query: {'format': 'json', 'keyword': query, 'page': '$page', 'pagesize': '$limit'}, timeout: timeout),
      MusicSources.mg => _get(MusicSources.mg, _mgSearch, query: {'text': query, 'pageNo': '$page', 'pageSize': '$limit', 'searchSwitch': artist ? '{"singer":1}' : '{"album":1}'}, timeout: timeout),
      _ => null,
    };
  }

  List<CatalogHttpRequest?> _spotlightRequests(String source, Duration timeout) => switch (source) {
    MusicSources.wy => [
      _get(MusicSources.wy, '$_wyApi/album/new', query: {'area': 'ALL', 'offset': '0', 'limit': '$_spotlightLimit'}, timeout: timeout),
      _get(MusicSources.wy, '$_wyApi/v1/discovery/new/songs', query: {'type': '0'}, timeout: timeout),
      _get(MusicSources.wy, '$_wyApi/artist/top', query: {'offset': '0', 'limit': '$_spotlightLimit'}, timeout: timeout),
    ],
    MusicSources.tx => [
      _qq('newalbum.NewAlbumServer', 'get_new_album_info', {'area': 1, 'start': 0, 'num': _spotlightLimit}, key: 'new_album', timeout: timeout),
      _qq('newsong.NewSongServer', 'get_new_song_info', {'type': 0}, key: 'new_song', timeout: timeout),
      _qq('music.musichallSinger.SingerList', 'get_singer_list', {'area': -100, 'sex': -100, 'genre': -100, 'index': -100, 'sin': 0, 'cur_page': 1}, key: 'singer_list', timeout: timeout),
    ],
    MusicSources.kg => [
      null,
      _get(MusicSources.kg, '$_kgApi/rank/newsong', query: {'version': '9108', 'plat': '0', 'page': '1', 'pagesize': '$_spotlightLimit'}, timeout: timeout),
      _get(MusicSources.kg, '$_kgApi/singer/list', query: {'classid': '88', 'page': '1', 'pagesize': '$_spotlightLimit'}, timeout: timeout),
    ],
    MusicSources.mg => [null, _get(MusicSources.mg, '$_mgContent/querycontentbyId.do', query: {'columnId': '27553319', 'needAll': '0'}, timeout: timeout), null],
    _ => const <CatalogHttpRequest?>[],
  };

  List<CatalogHttpRequest?> _albumRequests(CatalogAlbumSeed album, String? id) {
    if (id == null) return const <CatalogHttpRequest?>[];
    return switch (album.source) {
      MusicSources.wy => [_get(MusicSources.wy, '$_wyApi/v1/album', id: id)],
      MusicSources.tx => [
        _qq('music.musichallAlbum.AlbumInfoServer', 'GetAlbumDetail', _qqId(album.id, album.mid, 'albumMid', 'albumId')),
        _qq('music.musichallAlbum.AlbumSongList', 'GetAlbumSongList', {..._qqId(album.id, album.mid, 'albumMid', 'albumId'), 'begin': 0, 'num': 100}),
      ],
      MusicSources.kw => [_kuwoDetail('albuminfo', 'albumid', id, 100)],
      MusicSources.kg => [
        _get(MusicSources.kg, '$_kgApi/album/info', query: {'albumid': id, 'plat': '0', 'version': '9108'}),
        _get(MusicSources.kg, '$_kgApi/album/song', query: {'albumid': id, 'page': '1', 'pagesize': '100', 'version': '9108'}),
      ],
      MusicSources.mg => [
        _get(MusicSources.mg, '$_mgResource/album/v2.0', query: {'albumId': id}),
        _get(MusicSources.mg, '$_mgContent/queryAlbumSong', query: {'albumId': id, 'pageNo': '1'}),
      ],
      _ => const <CatalogHttpRequest?>[],
    };
  }

  List<CatalogHttpRequest?> _artistRequests(CatalogArtistSeed artist, String? id) {
    if (id == null) return const <CatalogHttpRequest?>[];
    return switch (artist.source) {
      MusicSources.wy => [_get(MusicSources.wy, '$_wyApi/v1/artist', id: id), null, _get(MusicSources.wy, '$_wyApi/artist/albums', id: id, query: {'offset': '0', 'limit': '30'})],
      MusicSources.tx => [
        _qq('music.web_singer_info_svr', 'get_singer_detail_info', {..._qqId(artist.id, artist.mid, 'singermid', 'singerid'), 'sin': 0, 'num': 50}),
        _qq('music.musichallSinger.SingerSongList', 'GetSingerSongList', {..._qqId(artist.id, artist.mid, 'singerMid', 'singerId'), 'begin': 0, 'num': 50, 'order': 1}),
        _qq('music.musichallAlbum.AlbumListServer', 'GetAlbumList', {..._qqId(artist.id, artist.mid, 'singerMid', 'singerId'), 'begin': 0, 'num': 30}),
      ],
      MusicSources.kw => [null, _kuwoDetail('artist2music', 'artistid', id, 50), _kuwoDetail('albumlist', 'artistid', id, 30)],
      MusicSources.kg => [
        _get(MusicSources.kg, '$_kgApi/singer/info', query: {'singerid': id}),
        _get(MusicSources.kg, '$_kgApi/singer/song', query: {'singerid': id, 'page': '1', 'pagesize': '50', 'sorttype': '2'}),
        _get(MusicSources.kg, '$_kgApi/singer/album', query: {'singerid': id, 'page': '1', 'pagesize': '30'}),
      ],
      MusicSources.mg => [
        _get(MusicSources.mg, '$_mgResource/singer/v2.0', query: {'singerId': id}),
        _get(MusicSources.mg, '$_mgContent/querySingerSong', query: {'singerId': id, 'pageNo': '1', 'pageSize': '50'}),
        _get(MusicSources.mg, '$_mgContent/querySingerAlbum', query: {'singerId': id, 'pageNo': '1', 'pageSize': '30'}),
      ],
      _ => const <CatalogHttpRequest?>[],
    };
  }

  CatalogHttpRequest _kuwoDetail(String type, String key, String id, int limit) => _get(
    MusicSources.kw, _kwApi,
    query: {'pn': '0', 'rn': '$limit', 'stype': type, key: id, 'show_copyright_off': '0', 'alflac': '1', 'vipver': '1', 'mobi': '1'},
  );

  Map<String, Object> _qqId(String id, String? mid, String midKey, String idKey) {
    final trimmedMid = mid?.trim();
    if (trimmedMid != null && CatalogSyntheticId.remoteId('', trimmedMid) != null) {
      return {midKey: trimmedMid};
    }
    final numeric = int.tryParse(id.trim());
    return numeric != null ? <String, Object>{idKey: numeric} : <String, Object>{midKey: id};
  }

  CatalogHttpRequest _qq(String module, String method, Map<String, Object> params, {String key = 'req', Duration? timeout}) =>
      CatalogHttpRequest(
        source: MusicSources.tx, url: _txApi, method: 'POST',
        headers: {..._headersFor(MusicSources.tx), 'Content-Type': 'application/json'},
        jsonBody: {'comm': const {'ct': 24, 'cv': 0, 'uin': 0}, key: {'module': module, 'method': method, 'param': params}},
        timeout: timeout ?? directTimeout,
      );

  CatalogHttpRequest _postForm(String source, String url, Map<String, String> form, {Duration? timeout}) =>
      CatalogHttpRequest(source: source, url: url, method: 'POST', headers: _headersFor(source), formFields: form, timeout: timeout ?? directTimeout);

  CatalogHttpRequest _get(String source, String base, {Map<String, String> query = const {}, String? id, Duration? timeout}) {
    final parsed = Uri.parse(base);
    final segments = id == null ? parsed.pathSegments : [...parsed.pathSegments, id];
    final uri = parsed.replace(pathSegments: segments, queryParameters: query.isEmpty ? null : {...parsed.queryParameters, ...query});
    return CatalogHttpRequest(source: source, url: uri.toString(), method: 'GET', headers: _headersFor(source), timeout: timeout ?? directTimeout);
  }

  Map<String, String> _headersFor(String source) => <String, String>{
    'User-Agent': desktopUserAgent,
    if (source == MusicSources.wy) 'Referer': 'https://music.163.com/',
    if (source == MusicSources.tx) 'Referer': 'https://y.qq.com/',
    if (source == MusicSources.mg) 'channel': '0146921',
  };

  Future<CatalogJson?> _request(CatalogHttpRequest? req, CancelToken token) async {
    if (req == null) return null;
    return _withinBudget(req.timeout, token, (scope) => _attempt(scope, () async {
      final raw = await fetch(req, cancelToken: scope);
      if (raw == null || raw.trim().isEmpty) return null;
      final root = parseCatalogJson(raw, req.source);
      return catalogResponseError(root, req.source) != null ? null : root;
    }));
  }

  Future<T> _cached<T extends Object>(
    String key, Duration ttl, bool Function(T value) hasData, CancelToken? cancelToken, Future<T> Function(CancelToken token) load,
  ) {
    cancelToken?.throwIfCancelled();
    final existing = _cache[key];
    if (existing != null && _now().isBefore(existing.expiresAt)) {
      final value = existing.value as T;
      if (hasData(value)) return Future<T>.value(value);
    }
    final active = _inFlight[key];
    if (active != null && !active.sharedToken.isCancelled) {
      return _awaitCoalesced<T>(active, cancelToken);
    }
    _cache.remove(key);
    final sharedToken = CancelToken();
    final future = Future<T>.microtask(() => load(sharedToken)).then<Object>((value) {
      sharedToken.throwIfCancelled();
      if (hasData(value)) _cache[key] = _CacheEntry<Object>(value, _now().add(ttl));
      return value;
    }).whenComplete(() {
      if (identical(_inFlight[key]?.sharedToken, sharedToken)) _inFlight.remove(key);
    });
    final call = _InFlightCall<Object>(future, sharedToken);
    _inFlight[key] = call;
    return _awaitCoalesced<T>(call, cancelToken);
  }

  Future<T> _awaitCoalesced<T extends Object>(_InFlightCall<Object> call, CancelToken? cancelToken) async {
    final waiter = Object();
    call.waiters.add(waiter);
    final completer = Completer<T>();
    final unsub = cancelToken?.onCancel(() {
      call.waiters.remove(waiter);
      if (call.waiters.isEmpty) call.sharedToken.cancel();
      if (!completer.isCompleted) completer.completeError(const CancelledException());
    });
    call.future.then(
      (v) { if (!completer.isCompleted) completer.complete(v as T); },
      onError: (Object e, StackTrace st) { if (!completer.isCompleted) completer.completeError(e, st); },
    );
    try { return await completer.future; } finally { unsub?.call(); call.waiters.remove(waiter); }
  }

  Future<T?> _withinBudget<T>(Duration timeout, CancelToken? parent, Future<T?> Function(CancelToken) load) async {
    parent?.throwIfCancelled();
    final scope = CancelToken();
    final stopped = Completer<T?>();
    final unsub = parent?.onCancel(() {
      if (!stopped.isCompleted) stopped.completeError(const CancelledException());
      scope.cancel();
    });
    final timer = Timer(timeout, () {
      if (!stopped.isCompleted) stopped.complete(null);
      scope.cancel();
    });
    try {
      final value = await Future.any([stopped.future, Future<T?>.sync(() => load(scope))]);
      parent?.throwIfCancelled();
      return value;
    } finally {
      timer.cancel();
      unsub?.call();
    }
  }

  Future<T?> _attempt<T>(CancelToken? token, Future<T?> Function() load) async {
    token?.throwIfCancelled();
    try {
      final value = await load();
      token?.throwIfCancelled();
      return value;
    } on Exception {
      token?.throwIfCancelled();
      return null;
    }
  }
}

List<T> interleaveCatalog<T, K>(List<List<T>> lists, K Function(T) keyOf) {
  final unique = lists.map((list) => distinctCatalogBy(list, keyOf)).toList();
  final longest = unique.fold(0, (length, list) => list.length > length ? list.length : length);
  return distinctCatalogBy([
    for (var index = 0; index < longest; index++)
      for (final list in unique)
        if (index < list.length) list[index],
  ], keyOf);
}

CatalogAlbumSummary? albumFromTrack(MusicInfo track) {
  final name = track.albumName.trim();
  if (name.isEmpty) return null;
  final mid = CatalogSyntheticId.remoteId('', track.meta.albumMid);
  final rawId = track.meta.albumId?.trim();
  final id = rawId == '0' || rawId?.toLowerCase() == 'null'
      ? null : CatalogSyntheticId.remoteId(rawId ?? '');
  return CatalogAlbumSummary(
    id: id ?? mid ?? CatalogSyntheticId.fromName(name), mid: mid,
    name: name, artistName: extractPrimaryArtistName(track.singer),
    picUrl: normalizeCatalogCoverUrl(track.picUrl), source: track.source,
  );
}

CatalogArtistSummary? artistFromTrack(MusicInfo track) {
  final name = extractPrimaryArtistName(track.singer);
  if (name.isEmpty) return null;
  return CatalogArtistSummary(id: CatalogSyntheticId.fromName(name), name: name, source: track.source);
}

bool matchesCatalogAlbum(CatalogAlbumSummary album, MusicInfo track) {
  final expectedId = CatalogSyntheticId.remoteId(album.id, album.mid);
  final derived = albumFromTrack(track);
  final actualId = derived == null ? null : CatalogSyntheticId.remoteId(derived.id, derived.mid);
  if (expectedId != null && actualId != null) {
    return expectedId == actualId || album.id == track.meta.albumId;
  }
  if (album.name.toLowerCase() != track.albumName.trim().toLowerCase()) return false;
  return album.artistName.trim().isEmpty || matchesCatalogArtist(album.artistName, track.singer);
}

class _CacheEntry<T> {
  const _CacheEntry(this.value, this.expiresAt);
  final T value;
  final DateTime expiresAt;
}

class _InFlightCall<T> {
  _InFlightCall(this.future, this.sharedToken);
  final Future<T> future;
  final CancelToken sharedToken;
  final Set<Object> waiters = <Object>{};
}
