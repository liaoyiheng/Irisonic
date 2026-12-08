import '../async/cancel_token.dart';
import '../model/music_info.dart';
import 'catalog/online_catalog_client.dart';
import 'catalog_port.dart';
import 'host_http.dart';
import 'qjs_bindings.dart';
import 'sdk_bridge.dart';
import 'user_api_bridge.dart';

/// Assembled desktop SDK runtime wiring three-way [HostHttpPool], trusted
/// [SdkBridge], untrusted [UserApiBridge], and direct [OnlineCatalogClient].
class DesktopSdkRuntime {
  DesktopSdkRuntime({
    Set<String> allowedScriptHosts = const <String>{},
    QjsLibrary? qjsLibrary,
    String? sdkBundleSource,
    String? userPreloadSource,
  }) : httpPool = HostHttpPool(allowedScriptHosts: allowedScriptHosts) {
    sdk = SdkBridge(
      httpPool: httpPool,
      qjsLibrary: qjsLibrary,
      bundleSource: sdkBundleSource,
    );
    userApi = UserApiBridge(
      httpPool: httpPool,
      qjsLibrary: qjsLibrary,
      preloadSource: userPreloadSource,
      toOldMusicInfo: _toOldMusicInfo,
    );
    catalog = OnlineCatalogClient(
      fetch: _fetchCatalog,
      sdkSearch: _sdkSearchFallback,
      sdkLeaderboard: _sdkLeaderboardFallback,
    );
  }

  final HostHttpPool httpPool;
  late final SdkBridge sdk;
  late final UserApiBridge userApi;
  late final OnlineCatalogClient catalog;

  Future<JsonObject> _toOldMusicInfo(MusicInfo track) async {
    try {
      return await sdk.toOldMusicInfo(track);
    } on Object {
      return SdkAggregation.toLegacyMusicInfo(track);
    }
  }

  Future<String?> _fetchCatalog(
    CatalogHttpRequest req, {
    CancelToken? cancelToken,
  }) async {
    HostHttpBody? body;
    if (req.formFields != null) {
      body = HostHttpBody.form(req.formFields!);
    } else if (req.jsonBody != null) {
      body = HostHttpBody.json(req.jsonBody!);
    }
    final resp = await httpPool.executeSdkRequest(
      HostHttpRequest(
        url: req.url,
        method: req.method,
        headers: req.headers,
        body: body,
        timeoutMs: req.timeout.inMilliseconds,
        cancelToken: cancelToken,
      ),
    );
    return resp.ok ? resp.bodyText : null;
  }

  Future<List<MusicInfo>> _sdkSearchFallback(
    String source,
    String keyword,
    int page,
    int limit,
  ) async {
    final result = await sdk.dispatch('searchMusic', <String, Object?>{
      'source': source,
      'keyword': keyword,
      'page': page,
      'limit': limit,
    });
    return _decodeTrackList(result['list']);
  }

  Future<List<MusicInfo>> _sdkLeaderboardFallback(
    String source,
    String bangId,
  ) async {
    final result = await sdk.dispatch('getLeaderboardDetail', <String, Object?>{
      'source': source,
      'bangid': bangId,
      'page': 1,
    });
    return _decodeTrackList(result['list']);
  }

  static List<MusicInfo> _decodeTrackList(Object? raw) {
    if (raw is! List) return const <MusicInfo>[];
    final out = <MusicInfo>[];
    for (final item in raw) {
      if (item is Map<Object?, Object?>) {
        final mapped = item.map((k, v) => MapEntry(k.toString(), v));
        final track = MusicInfo.fromJson(mapped);
        if (track.id.isNotEmpty) out.add(track);
      }
    }
    return out;
  }

  Future<void> dispose() async {
    await userApi.dispose();
    await sdk.dispose();
    httpPool.close(force: true);
  }
}
