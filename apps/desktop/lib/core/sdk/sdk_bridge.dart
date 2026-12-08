import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart' show rootBundle;

import '../model/music_info.dart';
import 'catalog_port.dart';
import 'host_http.dart';
import 'qjs_bindings.dart';
import 'script_host.dart';

/// Exception thrown by [SdkBridge] on initialization, JS dispatch, or timeout errors.
class SdkException implements Exception {
  const SdkException(this.message);
  final String message;
  @override
  String toString() => 'SdkException: $message';
}

/// Pure-Dart aggregation and legacy ID coercion helpers matching `music-sdk-bundle.js`.
abstract final class SdkAggregation {
  static const List<String> sourceOrder = <String>['kw', 'kg', 'tx', 'wy', 'mg'];
  static const int maxSearchPerSource = 20;
  static const int songListAggregatePerSource = 10;
  static const int maxHotSearchItems = 30;
  static final RegExp _allDigits = RegExp(r'^[0-9]+$');

  /// Interleaves per-source track search results in `kw,kg,tx,wy,mg` order.
  static JsonObject aggregateMusicSearch(
    Map<String, List<JsonObject>> perSourceLists, {
    int page = 1,
    int limit = 30,
  }) {
    final cap = min(max(limit, 0), maxSearchPerSource);
    final seenIds = <String>{};
    final buckets = <List<JsonObject>>[];
    for (final src in sourceOrder) {
      final bucket = <JsonObject>[];
      for (final item in perSourceLists[src] ?? const <JsonObject>[]) {
        if (bucket.length >= cap) break;
        final id = item['id'] as String?;
        if (id != null && id.isNotEmpty && seenIds.add(id)) bucket.add(item);
      }
      buckets.add(bucket);
    }
    final merged = _interleave<JsonObject>(buckets);
    return <String, Object?>{
      'list': merged,
      'allPage': merged.isNotEmpty ? page + 1 : page,
      'limit': limit,
      'total': merged.length,
      'source': MusicSources.all,
    };
  }

  /// Interleaves per-source songlist search results (10/source) in `kw,kg,tx,wy,mg` order.
  static JsonObject aggregateSongListSearch(
    Map<String, List<JsonObject>> perSourceLists, {
    int limit = 20,
  }) {
    final buckets = <List<JsonObject>>[];
    for (final src in sourceOrder) {
      final bucket = <JsonObject>[];
      for (final item in perSourceLists[src] ?? const <JsonObject>[]) {
        if (bucket.length >= songListAggregatePerSource) break;
        final hasSource = item['source'] is String && (item['source'] as String).isNotEmpty;
        bucket.add(hasSource ? item : <String, Object?>{...item, 'source': src});
      }
      buckets.add(bucket);
    }
    final merged = _interleave<JsonObject>(buckets);
    return <String, Object?>{'list': merged, 'total': merged.length, 'limit': limit, 'source': MusicSources.all};
  }

  /// Interleaves and deduplicates hot-search keywords in `kw,kg,tx,wy,mg` order, capped at 30.
  static JsonObject aggregateHotSearch(Map<String, List<String>> perSourceLists) {
    final ordered = <List<String>>[for (final src in sourceOrder) perSourceLists[src] ?? const <String>[]];
    final seen = <String>{};
    final merged = <String>[];
    for (final word in _interleave<String>(ordered)) {
      if (word.isEmpty || !seen.add(word)) continue;
      merged.add(word);
      if (merged.length >= maxHotSearchItems) break;
    }
    return <String, Object?>{'source': MusicSources.all, 'list': merged};
  }

  /// Coerces all-digit `tx.songId`, `tx.albumId`, and `wy.albumId` within
  /// signed 64-bit integer range to `int`; leaves others as `String`.
  static JsonObject coerceLegacyNumericIds(JsonObject oldInfo, String source) {
    if (source != MusicSources.tx && source != MusicSources.wy) return Map<String, Object?>.of(oldInfo);
    final fields = source == MusicSources.tx ? const <String>['songId', 'albumId'] : const <String>['albumId'];
    final updated = Map<String, Object?>.of(oldInfo);
    for (final field in fields) {
      final value = updated[field];
      if (value is! String || !_allDigits.hasMatch(value)) continue;
      final parsed = int.tryParse(value);
      if (parsed != null) updated[field] = parsed;
    }
    return updated;
  }

  /// Pure-Dart conversion matching `shared/music-sdk/src/index.ts#toOldMusicInfo`.
  static JsonObject toLegacyMusicInfo(MusicInfo track) {
    final meta = track.meta;
    final out = <String, Object?>{
      'name': track.name, 'singer': track.singer, 'source': track.source,
      'songmid': meta.songId, 'interval': track.interval, 'albumName': meta.albumName,
      'img': meta.picUrl ?? '', 'typeUrl': <String, Object?>{},
    };
    if (track.source == MusicSources.local) {
      return <String, Object?>{
        ...out,
        'filePath': meta.filePath ?? '', 'ext': meta.ext ?? '',
        'albumId': '', 'types': const <Object?>[], '_types': const <String, Object?>{},
      };
    }
    out['albumId'] = meta.albumId;
    out['types'] = meta.qualitys.map((q) => q.toJson()).toList(growable: false);
    out['_types'] = meta.qualityMap;
    switch (track.source) {
      case MusicSources.kg:
        out['hash'] = meta.hash;
      case MusicSources.tx:
        out['strMediaMid'] = meta.strMediaMid;
        out['albumMid'] = meta.albumMid;
        out['songId'] = meta.id;
      case MusicSources.mg:
        out['copyrightId'] = meta.copyrightId;
        out['lrcUrl'] = meta.lrcUrl;
        out['mrcUrl'] = meta.mrcUrl;
        out['trcUrl'] = meta.trcUrl;
    }
    return coerceLegacyNumericIds(out, track.source);
  }

  static List<T> _interleave<T>(List<List<T>> buckets) {
    var maxLen = 0;
    for (final bucket in buckets) {
      if (bucket.length > maxLen) maxLen = bucket.length;
    }
    final out = <T>[];
    for (var i = 0; i < maxLen; i++) {
      for (final bucket in buckets) {
        if (i < bucket.length) out.add(bucket[i]);
      }
    }
    return out;
  }
}

/// Trusted QuickJS-NG bridge to `music-sdk-bundle.js` implementing [CatalogPort].
class SdkBridge implements CatalogPort {
  SdkBridge({
    ScriptHttpClient? httpClient,
    HostHttpPool? httpPool,
    this._cryptoClient = const HostScriptCryptoClient(),
    this._qjsLibrary,
    this._bundleSource,
    this._bundleLoader,
    this._onLog,
  })  : _ownedPool = (httpClient == null && httpPool == null) ? HostHttpPool() : null,
        _httpClient = httpClient,
        _externalPool = httpPool;

  static const String bundleAssetPath = 'assets/sdk/music-sdk-bundle.js';

  static const Map<String, Duration> actionDeadlines = <String, Duration>{
    'init': Duration(seconds: 22), 'searchMusic': Duration(seconds: 22),
    'searchSongList': Duration(seconds: 22), 'searchTips': Duration(seconds: 8),
    'hotSearch': Duration(seconds: 12), 'getSongListSorts': Duration(seconds: 8),
    'getSongListTags': Duration(seconds: 22), 'getSongList': Duration(seconds: 22),
    'getSongListDetail': Duration(seconds: 35), 'getLeaderboards': Duration(seconds: 22),
    'getLeaderboardDetail': Duration(seconds: 35), 'getLyric': Duration(seconds: 15),
    'getPic': Duration(seconds: 10), 'getComments': Duration(seconds: 15),
    'findMusic': Duration(seconds: 20), 'toOldMusicInfo': Duration(seconds: 5),
  };

  final HostHttpPool? _ownedPool;
  final HostHttpPool? _externalPool;
  final ScriptHttpClient? _httpClient;
  final ScriptCryptoClient _cryptoClient;
  final QjsLibrary? _qjsLibrary;
  final String? _bundleSource;
  final Future<String> Function()? _bundleLoader;
  final void Function(String level, String message)? _onLog;

  ScriptHost? _host;
  Future<void>? _initFuture;
  JsonObject _initResult = const <String, Object?>{'ok': true};
  int _taskSeq = 0;
  bool _disposed = false;
  final Map<String, Completer<String>> _pendingTasks = <String, Completer<String>>{};

  /// Initializes the trusted SDK VM and calls `init({})` once with a 22s deadline.
  Future<void> ensureInitialized() {
    if (_disposed) return Future<void>.error(const SdkException('SdkBridge has been disposed'));
    return _initFuture ??= _initializeInternal().catchError((Object err, StackTrace st) {
      _host?.dispose();
      _host = null;
      _initFuture = null;
      Error.throwWithStackTrace(err, st);
    });
  }

  Future<void> _initializeInternal() async {
    final source = _bundleSource ?? await (_bundleLoader?.call() ?? rootBundle.loadString(bundleAssetPath));
    if (_disposed) throw const SdkException('SdkBridge has been disposed');
    final client = _httpClient ?? HostPoolScriptHttpClient.sdk(_externalPool ?? _ownedPool!);
    final host = ScriptHost(library: _qjsLibrary, timeoutMs: 3000, httpClient: client, cryptoClient: _cryptoClient, onLog: _onLog);
    _host = host;
    host.setOpHandler(_handleHostOp);
    host.eval(ScriptHost.consoleShimJs, name: '<console-shim>');
    host.eval(_sdkShimJs, name: '<sdk-shim>');
    host.eval(source, name: 'music-sdk-bundle.js');
    host.pumpAll();
    final decoded = _decodeJsonValue(await _dispatchRaw('init', const <String, Object?>{}));
    _initResult = decoded is Map ? Map<String, Object?>.from(decoded) : const <String, Object?>{'ok': true};
  }

  @override
  Future<JsonObject> dispatch(String action, [JsonObject params = const {}]) async {
    await ensureInitialized();
    if (action == 'init') return Map<String, Object?>.of(_initResult);
    final aggregate = switch (action) {
      'hotSearch' => (params['source'] ?? 'all') == 'all',
      'searchMusic' || 'searchSongList' => params['source'] == 'all',
      _ => false,
    };
    if (aggregate) return _dispatchAggregate(action, params);
    final effectiveParams = await _prepareParams(action, params);
    final raw = await _dispatchRaw(action, effectiveParams);
    return _normalizeResult(action, params, _decodeJsonValue(raw));
  }

  Future<JsonObject> _dispatchAggregate(String action, JsonObject params) async {
    final page = (params['page'] as int?) ?? 1;
    final limit = (params['limit'] as int?) ?? (action == 'searchMusic' ? 30 : 20);
    final sources = SdkAggregation.sourceOrder;
    final replies = await Future.wait(sources.map((source) async {
      final result = await _dispatchRaw(action, {
        ...params, 'source': source,
        if (action == 'searchMusic') 'limit': max(0, min(limit, SdkAggregation.maxSearchPerSource)),
        if (action == 'searchSongList') 'limit': SdkAggregation.songListAggregatePerSource,
      }).then<Object?>(jsonDecode, onError: (Object error) => null);
      return result is JsonObject && result['list'] is List
          ? result['list'] as List : const [];
    }));
    if (_disposed) throw const SdkException('SdkBridge disposed');
    if (action == 'hotSearch') {
      return SdkAggregation.aggregateHotSearch({
        for (var i = 0; i < sources.length; i++) sources[i]: replies[i].whereType<String>().toList(),
      });
    }
    final lists = {
      for (var i = 0; i < sources.length; i++) sources[i]: replies[i].whereType<JsonObject>().toList(),
    };
    return action == 'searchMusic'
        ? SdkAggregation.aggregateMusicSearch(lists, page: page, limit: limit)
        : SdkAggregation.aggregateSongListSearch(lists, limit: limit);
  }

  Future<JsonObject> toOldMusicInfo(MusicInfo track) =>
      dispatch('toOldMusicInfo', <String, Object?>{'musicInfo': track.toJson()});

  Future<JsonObject> _prepareParams(String action, JsonObject params) async {
    if (action != 'getLyric') return params;
    final rawInfo = params['musicInfo'];
    if (rawInfo is! Map || rawInfo['source'] != MusicSources.tx || rawInfo['meta'] == null) return params;
    final oldMap = _decodeJsonValue(await _dispatchRaw('toOldMusicInfo', <String, Object?>{'musicInfo': rawInfo}));
    if (oldMap is! Map) return params;
    final coerced = SdkAggregation.coerceLegacyNumericIds(Map<String, Object?>.from(oldMap), MusicSources.tx);
    return <String, Object?>{...params, 'musicInfo': coerced};
  }

  Future<String> _dispatchRaw(String action, JsonObject params) async {
    final host = _host;
    if (_disposed || host == null || host.isDisposed) throw const SdkException('SdkBridge runtime is not active');
    final taskId = 'sdk_${++_taskSeq}';
    final completer = Completer<String>();
    _pendingTasks[taskId] = completer;
    final deadline = actionDeadlines[action] ?? const Duration(seconds: 22);
    try {
      host.callGlobal('__sdk_dispatch', argsJson: jsonEncode(<Object?>[taskId, action, jsonEncode(params)]));
      host.pumpAll();
      return await completer.future.timeout(deadline, onTimeout: () {
        _pendingTasks.remove(taskId);
        throw TimeoutException('SDK $action timed out after ${deadline.inSeconds}s', deadline);
      });
    } finally {
      _pendingTasks.remove(taskId);
    }
  }

  JsonObject _normalizeResult(String action, JsonObject params, Object? decoded) {
    if (decoded == null) return const <String, Object?>{};
    if (decoded is List) return <String, Object?>{'list': decoded};
    if (decoded is String) return <String, Object?>{'url': decoded};
    if (decoded is! Map) return <String, Object?>{'value': decoded};
    final map = Map<String, Object?>.from(decoded);
    if (action == 'toOldMusicInfo') {
      final info = params['musicInfo'];
      final source = info is Map ? (info['source'] as String? ?? '') : (map['source'] as String? ?? '');
      return SdkAggregation.coerceLegacyNumericIds(map, source);
    }
    return map;
  }

  String _handleHostOp(String op, String payload) {
    switch (op) {
      case 'md5':
        return _cryptoClient.md5(payload);
      case 'sha1':
        return _cryptoClient.sha1(payload);
      case 'btoa':
        return _cryptoClient.btoa(payload);
      case 'atob':
        return _cryptoClient.atob(payload);
      case 'aes_encrypt':
        return _safeCrypto(op, () {
          final a = ScriptHost.decodeStringArgs(payload, 4);
          return _cryptoClient.aesEncrypt(a[0], a[1], a[2], a[3]);
        });
      case 'aes_decrypt':
        return _safeCrypto(op, () {
          final a = ScriptHost.decodeStringArgs(payload, 4);
          return _cryptoClient.aesDecrypt(a[0], a[1], a[2], a[3]);
        });
      case 'rsa_encrypt':
        return _safeCrypto(op, () {
          final a = ScriptHost.decodeStringArgs(payload, 3);
          return _cryptoClient.rsaEncrypt(a[0], a[1], a[2]);
        });
      case 'rsa_decrypt':
        return _safeCrypto(op, () {
          final a = ScriptHost.decodeStringArgs(payload, 3);
          return _cryptoClient.rsaDecrypt(a[0], a[1], a[2]);
        });
      case 'set_timeout':
        return _handleSetTimeout(payload);
      case 'clear_timeout':
        _host?.cancelTimer(payload);
        return '';
      case 'http':
        return _handleHttpStart(payload);
      case 'http_cancel':
        _host?.cancelHttp(payload);
        return '';
      case 'task_resolve':
        return _completeTask(payload, isSuccess: true);
      case 'task_reject':
        return _completeTask(payload, isSuccess: false);
      default:
        throw SdkException('Unsupported SDK host op: $op');
    }
  }

  String _safeCrypto(String op, String Function() fn) {
    try {
      return fn();
    } catch (err) {
      _onLog?.call('error', 'SDK $op failed: $err');
      return '';
    }
  }

  String _handleSetTimeout(String payload) {
    final host = _host;
    if (host == null || host.isDisposed) return '';
    final args = jsonDecode(payload) as List<Object?>;
    final id = args[0]?.toString() ?? '';
    final delayMs = (args[1] as num?)?.toInt() ?? 0;
    final gen = host.generation;
    host.scheduleTimer(id, delayMs, () {
      if (_disposed || host.isDisposed || host.generation != gen) return;
      host.callGlobal('__sdk_timer_fire', argsJson: jsonEncode(<Object?>[id]));
      host.pumpAll();
    });
    return '';
  }

  String _handleHttpStart(String payload) {
    final host = _host;
    if (host == null || host.isDisposed) return '';
    final args = jsonDecode(payload) as List<Object?>;
    final reqId = args[0]?.toString() ?? '';
    final opt = jsonDecode(args[1]?.toString() ?? '{}') as Map<String, Object?>;
    final req = _parseSdkHttpRequest(reqId, opt);
    final gen = host.generation;
    host.startHttp(
      req,
      onSuccess: (reply) => _deliverHttpSuccess(host, gen, reqId, req.binary, reply),
      onError: (err) => _deliverHttpFailure(host, gen, reqId, err.toString()),
    );
    return '';
  }

  void _deliverHttpSuccess(ScriptHost host, int expectedGen, String reqId, bool binary, ScriptHttpReply reply) {
    if (_disposed || host.isDisposed || host.generation != expectedGen) return;
    final body = binary ? base64Encode(reply.bodyBytes) : ScriptHost.sanitizeForJs(reply.bodyText);
    final payload = jsonEncode(<String, Object?>{
      'statusCode': reply.statusCode, 'statusMessage': reply.statusMessage,
      'url': reply.url, 'ok': reply.ok, 'headers': reply.headers, 'body': body,
    });
    try {
      host.callGlobal('__sdk_http_resolve', argsJson: jsonEncode(<Object?>[reqId, payload]));
      host.pumpAll();
    } catch (err) {
      _onLog?.call('warn', 'SDK HTTP response delivery failed: $err');
      _deliverHttpFailure(host, expectedGen, reqId, 'Could not deliver HTTP response');
    }
  }

  void _deliverHttpFailure(ScriptHost host, int expectedGen, String reqId, String message) {
    if (_disposed || host.isDisposed || host.generation != expectedGen) return;
    try {
      host.callGlobal('__sdk_http_reject', argsJson: jsonEncode(<Object?>[reqId, ScriptHost.sanitizeForJs(message)]));
      host.pumpAll();
    } catch (err) {
      _onLog?.call('warn', 'SDK HTTP rejection delivery failed: $err');
    }
  }

  String _completeTask(String payload, {required bool isSuccess}) {
    final args = ScriptHost.decodeStringArgs(payload, 2);
    final completer = _pendingTasks.remove(args[0]);
    if (completer == null || completer.isCompleted) return '';
    if (isSuccess) {
      completer.complete(args[1]);
    } else {
      completer.completeError(SdkException(args[1].isEmpty ? 'SDK error' : args[1]));
    }
    return '';
  }

  static ScriptHttpRequest _parseSdkHttpRequest(String reqId, JsonObject opt) {
    final rawHeaders = opt['headers'];
    final headers = <String, String>{};
    if (rawHeaders is Map) {
      for (final entry in rawHeaders.entries) {
        if (entry.key != null && entry.value != null) headers[entry.key.toString()] = entry.value.toString();
      }
    }
    return ScriptHttpRequest(
      reqId: reqId,
      url: opt['url']?.toString() ?? '',
      method: (opt['method']?.toString() ?? 'GET').toUpperCase(),
      headers: headers,
      body: opt['body'],
      binary: opt['binary'] == true,
      timeoutMs: (opt['timeout'] as num?)?.toInt(),
      followMax: (opt['followMax'] as num?)?.toInt(),
    );
  }

  static Object? _decodeJsonValue(String raw) {
    if (raw.isEmpty) return null;
    try {
      return jsonDecode(raw);
    } on FormatException {
      return raw;
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final completer in _pendingTasks.values) {
      if (!completer.isCompleted) completer.completeError(const SdkException('SdkBridge disposed'));
    }
    _pendingTasks.clear();
    _host?.dispose();
    _host = null;
    _ownedPool?.close(force: true);
  }
}

const String _sdkShimJs = '''
(function() {
  const hc = globalThis.__ir_host_call;
  delete globalThis.__ir_host_call;
  globalThis.__sdk_md5 = (s) => hc('md5', String(s ?? ''));
  globalThis.__sdk_sha1 = (s) => hc('sha1', String(s ?? ''));
  globalThis.__sdk_btoa = (s) => hc('btoa', String(s ?? ''));
  globalThis.__sdk_atob = (s) => hc('atob', String(s ?? ''));
  globalThis.__sdk_aes_encrypt = (d, k, iv, m) => hc('aes_encrypt', JSON.stringify([String(d ?? ''), String(k ?? ''), String(iv ?? ''), String(m ?? '')]));
  globalThis.__sdk_aes_decrypt = (d, k, iv, m) => hc('aes_decrypt', JSON.stringify([String(d ?? ''), String(k ?? ''), String(iv ?? ''), String(m ?? '')]));
  globalThis.__sdk_rsa_encrypt = (d, k, p) => hc('rsa_encrypt', JSON.stringify([String(d ?? ''), String(k ?? ''), String(p ?? '')]));
  globalThis.__sdk_rsa_decrypt = (d, k, p) => hc('rsa_decrypt', JSON.stringify([String(d ?? ''), String(k ?? ''), String(p ?? '')]));
  globalThis.__sdk_set_timeout = (id, ms) => hc('set_timeout', JSON.stringify([String(id ?? ''), Number(ms) || 0]));
  globalThis.__sdk_clear_timeout = (id) => hc('clear_timeout', String(id ?? ''));
  globalThis.__sdk_http = (reqId, optJson) => hc('http', JSON.stringify([String(reqId ?? ''), String(optJson ?? '{}')]));
  globalThis.__sdk_http_cancel = (reqId) => hc('http_cancel', String(reqId ?? ''));
  globalThis.__sdk_task_resolve = (taskId, resultJson) => hc('task_resolve', JSON.stringify([String(taskId ?? ''), resultJson == null ? 'null' : String(resultJson)]));
  globalThis.__sdk_task_reject = (taskId, errMsg) => hc('task_reject', JSON.stringify([String(taskId ?? ''), String(errMsg ?? 'SDK error')]));
})();
''';
