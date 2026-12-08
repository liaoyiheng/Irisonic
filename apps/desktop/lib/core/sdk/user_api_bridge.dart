import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../model/catalog_models.dart';
import '../model/music_info.dart';
import 'catalog_port.dart';
import 'host_crypto.dart';
import 'host_http.dart';
import 'qjs_bindings.dart';
import 'script_host.dart';
import 'sdk_bridge.dart';

/// Exception thrown when a custom user-source script fails or violates constraints.
class UserApiException implements Exception {
  const UserApiException(this.message);
  final String message;
  @override
  String toString() => 'UserApiException: $message';
}

/// Isolated QuickJS-NG bridge for untrusted LX User API scripts implementing
/// [UserSourcePort].
class UserApiBridge implements UserSourcePort {
  UserApiBridge({
    ScriptHttpClient? httpClient,
    HostHttpPool? httpPool,
    this._cryptoClient = const HostScriptCryptoClient(),
    this._qjsLibrary,
    this._preloadSource,
    this._preloadLoader,
    this._toOldMusicInfo,
    this._onLog,
    this._onUpdateAlert,
  })  : _ownedPool = (httpClient == null && httpPool == null) ? HostHttpPool() : null,
        _httpClient = httpClient,
        _externalPool = httpPool;

  static const String preloadAssetPath = 'assets/sdk/user-api-preload.js';
  static const int maxUrlLength = 2048;
  static const int maxHeaderChars = 4096;
  static const Duration defaultInitTimeout = Duration(seconds: 5);
  static const Duration musicUrlTimeout = Duration(seconds: 20);
  static const Duration metadataTimeout = Duration(seconds: 6);

  static const Map<String, Set<String>> allowedActionsBySource = <String, Set<String>>{
    MusicSources.kw: <String>{'musicUrl'},
    MusicSources.kg: <String>{'musicUrl'},
    MusicSources.tx: <String>{'musicUrl'},
    MusicSources.wy: <String>{'musicUrl'},
    MusicSources.mg: <String>{'musicUrl'},
    MusicSources.local: <String>{'musicUrl', 'lyric', 'pic'},
  };

  static final RegExp _httpUrlPrefix = RegExp(r'^https?://', caseSensitive: false);

  final HostHttpPool? _ownedPool;
  final HostHttpPool? _externalPool;
  final ScriptHttpClient? _httpClient;
  final ScriptCryptoClient _cryptoClient;
  final QjsLibrary? _qjsLibrary;
  final String? _preloadSource;
  final Future<String> Function()? _preloadLoader;
  final Future<JsonObject> Function(MusicInfo track)? _toOldMusicInfo;
  final void Function(String level, String message)? _onLog;
  final void Function(String scriptName, String log, String? updateUrl)? _onUpdateAlert;

  final ValueNotifier<UserSourceStatus> _status = ValueNotifier<UserSourceStatus>(UserSourceStatus.idle);
  final Map<String, Completer<JsonObject>> _pendingRequests = <String, Completer<JsonObject>>{};

  ScriptHost? _host;
  Map<String, Set<String>> _supportedActions = const <String, Set<String>>{};
  String _sessionKey = '';
  int _generation = 0;
  int _reqSeq = 0;
  bool _disposed = false;

  @override
  ValueListenable<UserSourceStatus> get status => _status;

  int get generation => _generation;

  /// Parses script header annotations in the first 4,096 UTF-16 chars and
  /// derives a deterministic `user_api_<12-hex>` identifier.
  static UserScript parseScriptHeader(
    String rawScript, {
    String fallbackName = '自定义音源',
    String Function(String input)? md5Hex,
    int? createdAtMs,
  }) {
    final header = rawScript.length <= maxHeaderChars ? rawScript : rawScript.substring(0, maxHeaderChars);
    String tag(String name) => RegExp('@$name\\s+([^\\r\\n]+)').firstMatch(header)?.group(1)?.trim() ?? '';

    final rawName = tag('name');
    final name = rawName.isEmpty ? fallbackName : rawName;
    final rawVer = tag('version');
    final version = rawVer.isEmpty ? '1.0.0' : rawVer;
    final prefix = rawScript.length <= 256 ? rawScript : rawScript.substring(0, 256);
    final hash = (md5Hex ?? HostCrypto.md5Hex)('$name:$prefix');
    return UserScript(
      id: 'user_api_${hash.substring(0, min(12, hash.length))}',
      name: name,
      description: tag('description'),
      version: version,
      author: tag('author'),
      homepage: tag('homepage'),
      script: rawScript,
      enabled: false,
      createdAt: createdAtMs ?? DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// Validates that [source] permits [action] under the host allowlist.
  static bool isAllowedSourceAction(String source, String action) =>
      allowedActionsBySource[source]?.contains(action) ?? false;

  /// Validates HTTP(S) URLs returned by untrusted scripts (length `<= 2048`).
  static bool isValidHttpUrl(String? url) {
    if (url == null || url.isEmpty || url.length > maxUrlLength || !_httpUrlPrefix.hasMatch(url)) {
      return false;
    }
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    final scheme = uri.scheme.toLowerCase();
    return (scheme == 'http' || scheme == 'https') && uri.host.isNotEmpty;
  }

  @override
  Future<void> activate(UserScript script) async {
    if (_disposed) return;
    final gen = _resetRuntimeState('正在切换自定义源');
    _status.value = UserSourceStatus(activeScriptId: script.id, activeScriptName: script.name, initialized: false);

    try {
      final preload = _preloadSource ?? await (_preloadLoader?.call() ?? rootBundle.loadString(preloadAssetPath));
      if (_generation != gen) return;
      final sessionKey = 'uapi_${gen}_${++_reqSeq}';
      final client = _httpClient ?? HostPoolScriptHttpClient.script(_externalPool ?? _ownedPool!);
      final host = ScriptHost(library: _qjsLibrary, timeoutMs: 5000, httpClient: client, cryptoClient: _cryptoClient, onLog: _onLog);
      _host = host;
      _sessionKey = sessionKey;
      host.setOpHandler((op, payload) => _handleHostOp(host, script, op, payload));
      host.eval(ScriptHost.consoleShimJs, name: '<console-shim>');
      host.eval(_userApiShimJs, name: '<user-api-shim>');
      host.eval(preload, name: 'user-api-preload.js');
      host.callGlobal('lx_setup', argsJson: jsonEncode(<Object?>[
        sessionKey, script.id, script.name, script.description,
        script.version, script.author, script.homepage, script.script,
      ]));
      host.eval(script.script, name: '${script.id}.js');
      host.pumpAll();
    } catch (err) {
      if (_disposed || _generation != gen) return;
      _resetRuntimeState('脚本执行异常');
      _status.value = UserSourceStatus(
        activeScriptId: script.id, activeScriptName: script.name,
        initialized: false, errorMessage: err.toString(),
      );
    }
  }

  @override
  Future<void> unload() async {
    if (_disposed) return;
    _resetRuntimeState('自定义源已卸载');
    _status.value = UserSourceStatus.idle;
  }

  @override
  Future<UserSourceStatus> awaitInitialized({Duration? timeout}) async {
    final current = _status.value;
    if (current.initialized || current.activeScriptId == null || current.errorMessage != null) return current;
    final generation = _generation;
    final completer = Completer<UserSourceStatus>();
    void listener() {
      final next = _status.value;
      if ((next.initialized || next.errorMessage != null || _generation != generation) && !completer.isCompleted) {
        completer.complete(next);
      }
    }

    _status.addListener(listener);
    try {
      listener();
      return await completer.future.timeout(timeout ?? defaultInitTimeout, onTimeout: () => _status.value);
    } finally {
      _status.removeListener(listener);
    }
  }

  @override
  bool supportsAction(String source, String action) {
    return _status.value.initialized &&
        (_supportedActions[source]?.contains(action) ?? false);
  }

  @override
  Future<String?> getMusicUrl(MusicInfo track, String quality) async {
    if (!_status.value.initialized) {
      throw const UserApiException('未启用可用的自定义音源，请在 设置 → 自定义音源 中导入并启用 .js 脚本');
    }
    if (!supportsAction(track.source, 'musicUrl')) {
      throw UserApiException('不支持的音源: ${track.source}');
    }
    final res = await _dispatchScriptRequest(track, 'musicUrl', quality, musicUrlTimeout);
    final data = res['data'];
    final url = data is JsonObject ? data['url'] as String? : null;
    if (!isValidHttpUrl(url)) throw const UserApiException('音源未返回有效播放链接');
    return url;
  }

  @override
  Future<LyricData?> getLyricOverride(MusicInfo track) async {
    if (!supportsAction(track.source, 'lyric')) return null;
    final data = await _requestMetadata(track, 'lyric');
    if (data is! Map) return null;
    final parsed = LyricData.fromJson(Map<String, Object?>.from(data));
    return parsed.lyric.trim().isNotEmpty ? parsed : null;
  }

  @override
  Future<String?> getPicOverride(MusicInfo track) async {
    if (!supportsAction(track.source, 'pic')) return null;
    final data = await _requestMetadata(track, 'pic');
    return (data is String && isValidHttpUrl(data)) ? data : null;
  }

  Future<Object?> _requestMetadata(MusicInfo track, String action) async {
    if (!_status.value.initialized || _host == null || _host!.isDisposed) return null;
    try {
      return (await _dispatchScriptRequest(track, action, 'music', metadataTimeout))['data'];
    } catch (err) {
      _onLog?.call('warn', 'UserApi $action failed for ${track.id}: $err');
      return null;
    }
  }

  Future<JsonObject> _dispatchScriptRequest(MusicInfo track, String action, String type, Duration timeout) async {
    final expectedGen = _generation;
    final host = _host;
    final sessionKey = _sessionKey;
    if (_disposed || host == null || host.isDisposed || sessionKey.isEmpty) {
      throw const UserApiException('自定义音源未就绪');
    }
    final oldInfo = await (_toOldMusicInfo?.call(track) ?? Future<JsonObject>.value(SdkAggregation.toLegacyMusicInfo(track)));
    if (_disposed || _generation != expectedGen || host.isDisposed) throw const UserApiException('自定义源已切换');

    final reqKey = 'uapi_${expectedGen}_${++_reqSeq}';
    final payload = jsonEncode(<String, Object?>{
      'requestKey': reqKey,
      'data': <String, Object?>{
        'source': track.source, 'action': action,
        'info': <String, Object?>{'type': type, 'musicInfo': oldInfo},
      },
    });
    final completer = Completer<JsonObject>();
    _pendingRequests[reqKey] = completer;
    try {
      host.callGlobal('__lx_native__', argsJson: jsonEncode(<Object?>[sessionKey, 'request', payload]));
      host.pumpAll();
      return await completer.future.timeout(timeout, onTimeout: () {
        _pendingRequests.remove(reqKey);
        throw TimeoutException('UserApi $action timed out after ${timeout.inSeconds}s', timeout);
      });
    } finally {
      _pendingRequests.remove(reqKey);
    }
  }

  String _handleHostOp(
    ScriptHost host, UserScript script, String op, String payload,
  ) {
    switch (op) {
      case 'lx_call':
        _handleLxNativeCall(host, script, payload);
        return '';
      case 'set_timeout':
        final args = jsonDecode(payload) as List;
        host.scheduleTimer('${args[0]}', (args[1] as num?)?.toInt() ?? 0,
          () => _callNative(host, '__set_timeout__', args[0]));
        return '';
      case 'utils_str2b64':
        return _safeCrypto(op, () => _cryptoClient.utf8ToBase64(payload));
      case 'utils_b642buf':
        return _safeCrypto(op, () {
          final bytes = _cryptoClient.base64ToBytes(payload);
          return bytes.isEmpty ? '[]' : jsonEncode(bytes);
        }, fallback: '[]');
      case 'utils_str2md5':
        return _safeCrypto(op, () => _cryptoClient.md5(Uri.decodeComponent(payload)));
      case 'utils_aes_encrypt':
        return _safeCrypto(op, () {
          final a = ScriptHost.decodeStringArgs(payload, 4);
          return _cryptoClient.aesEncrypt(a[0], a[1], a[2], a[3]);
        });
      case 'utils_rsa_encrypt':
        return _safeCrypto(op, () {
          final a = ScriptHost.decodeStringArgs(payload, 3);
          return _cryptoClient.rsaEncrypt(a[0], a[1], a[2]);
        });
      default:
        throw UserApiException('Unsupported UserApi host op: $op');
    }
  }

  void _handleLxNativeCall(ScriptHost host, UserScript script, String payload) {
    final [key, action, dataJson] = ScriptHost.decodeStringArgs(payload, 3);
    if (key != _sessionKey) return;
    switch (action) {
      case 'init':
        _handleInitAction(script, dataJson);
      case 'request':
        _handleHttpAction(host, dataJson);
      case 'cancelRequest':
        final canceled = jsonDecode(dataJson);
        if (canceled is String) host.cancelHttp('g${_generation}_$canceled');
      case 'response':
        _handleScriptResponseAction(dataJson);
      case 'showUpdateAlert':
        _handleUpdateAlertAction(script.name, dataJson);
    }
  }

  void _handleInitAction(UserScript script, String dataJson) {
    final obj = jsonDecode(dataJson) as Map<String, Object?>;
    final ok = obj['status'] == true;
    final errMsg = obj['errorMessage'] as String?;
    final rawSources = (obj['info'] as Map?)?['sources'];
    final qualityMap = <String, List<String>>{};
    final actionMap = <String, Set<String>>{};
    if (rawSources is Map) {
      for (final entry in rawSources.entries) {
        final src = entry.key?.toString() ?? '';
        final allowed = allowedActionsBySource[src];
        final value = entry.value;
        if (allowed == null || value is! Map) continue;
        final actions = _filterAllowedStrings(value['actions'], allowed);
        if (actions.isEmpty) continue;
        actionMap[src] = actions;
        qualityMap[src] = _stringList(value['qualitys']);
      }
    }
    final gen = _generation;
    scheduleMicrotask(() {
      if (_generation != gen) return;
      _supportedActions = actionMap;
      _status.value = UserSourceStatus(
        activeScriptId: script.id, activeScriptName: script.name,
        initialized: ok, errorMessage: ok ? null : (errMsg ?? '初始化失败'),
        supportedSources: Map.unmodifiable(qualityMap),
      );
    });
  }

  void _handleHttpAction(ScriptHost host, String dataJson) {
    final obj = jsonDecode(dataJson) as JsonObject;
    final reqKey = obj['requestKey'] as String;
    final url = obj['url'] as String;
    final req = _parseScriptHttpRequest('g${_generation}_$reqKey', url, obj['options'] as JsonObject?);
    host.startHttp(
      req,
      onSuccess: (reply) => _callNative(host, 'response', _formatReplyPayload(reqKey, req.binary, reply)),
      onError: (_) => _callNative(host, 'response', {
        'error': 'Network request failed', 'requestKey': reqKey, 'response': null,
      }),
    );
  }

  Map<String, Object?> _formatReplyPayload(String reqKey, bool binary, ScriptHttpReply reply) {
    final raw = binary ? null : ScriptHost.sanitizeForJs(reply.bodyText);
    final Object? parsedBody = binary
        ? (reply.bodyBytes.isNotEmpty ? <String, Object?>{'type': 'Buffer', 'data': reply.bodyBytes.toList(growable: false)} : null)
        : (raw == null || raw.isEmpty ? '' : _decodeBody(raw));
    return <String, Object?>{
      'error': null,
      'requestKey': reqKey,
      'response': <String, Object?>{
        'statusCode': reply.statusCode, 'statusMessage': reply.statusMessage,
        'headers': reply.headers, 'body': parsedBody, 'raw': raw,
      },
    };
  }

  void _callNative(ScriptHost host, String action, Object? body) {
    if (!identical(_host, host)) return;
    try {
      host.callGlobal('__lx_native__', argsJson: jsonEncode([_sessionKey, action, jsonEncode(body)]));
      host.pumpAll();
    } catch (_) {
      _onLog?.call('warn', 'User API $action delivery failed');
    }
  }

  void _handleScriptResponseAction(String dataJson) {
    final obj = jsonDecode(dataJson) as Map<String, Object?>;
    final reqKey = obj['requestKey']?.toString() ?? '';
    final completer = _pendingRequests.remove(reqKey);
    if (completer == null || completer.isCompleted) return;
    if (obj['status'] == true) {
      final result = obj['result'];
      completer.complete(result is Map ? Map<String, Object?>.from(result) : const <String, Object?>{});
      return;
    }
    completer.completeError(UserApiException(obj['errorMessage']?.toString() ?? '自定义源返回失败'));
  }

  void _handleUpdateAlertAction(String scriptName, String dataJson) {
    final obj = jsonDecode(dataJson) as Map<String, Object?>;
    final log = obj['log']?.toString() ?? '';
    final updateUrl = obj['updateUrl']?.toString();
    final generation = _generation;
    scheduleMicrotask(() {
      if (_generation == generation && log.isNotEmpty) {
        _onUpdateAlert?.call(scriptName, log, isValidHttpUrl(updateUrl) ? updateUrl : null);
      }
    });
  }

  String _safeCrypto(String op, String Function() fn, {String fallback = ''}) {
    try {
      return fn();
    } catch (err) {
      _onLog?.call('warn', '$op failed: $err');
      return fallback;
    }
  }

  int _resetRuntimeState(String reason) {
    final nextGen = ++_generation;
    _sessionKey = '';
    _supportedActions = const <String, Set<String>>{};
    for (final completer in _pendingRequests.values) {
      if (!completer.isCompleted) completer.completeError(UserApiException(reason));
    }
    _pendingRequests.clear();
    _host?.dispose();
    _host = null;
    return nextGen;
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _resetRuntimeState('UserApiBridge disposed');
    _status.dispose();
    _ownedPool?.close(force: true);
  }

  static ScriptHttpRequest _parseScriptHttpRequest(String reqId, String url, Map<String, Object?>? options) {
    final rawHeaders = options?['headers'];
    final headers = <String, String>{
      if (rawHeaders is JsonObject)
        for (final entry in rawHeaders.entries)
          if (entry.value != null) entry.key.toLowerCase(): entry.value.toString(),
      'accept': 'application/json',
      'user-agent': HostHttpPool.scriptUserAgent,
    };
    final rawForm = options?['form'];
    return ScriptHttpRequest(
      reqId: reqId, url: url,
      method: (options?['method']?.toString() ?? 'GET').toUpperCase(),
      headers: headers, body: options?['body'],
      form: rawForm is Map ? Map<String, Object?>.from(rawForm) : null,
      formData: options?['formData'], binary: options?['binary'] == true,
      timeoutMs: (options?['timeout'] as num?)?.toInt(),
    );
  }

  static Set<String> _filterAllowedStrings(Object? raw, Set<String> allowed) =>
      raw is List ? <String>{for (final item in raw) if (item is String && allowed.contains(item)) item} : const <String>{};

  static List<String> _stringList(Object? raw) =>
      raw is List ? raw.whereType<String>().toList(growable: false) : const <String>[];

  static Object? _decodeBody(String raw) {
    try {
      return jsonDecode(raw);
    } on FormatException {
      return raw;
    }
  }
}

const String _userApiShimJs = '''
(function() {
  const hc = globalThis.__ir_host_call;
  delete globalThis.__ir_host_call;
  globalThis.__lx_native_call__ = (key, action, data) => hc('lx_call', JSON.stringify([key ?? '', action ?? '', data ?? '']));
  globalThis.__lx_native_call__set_timeout = (id, ms) => hc('set_timeout', JSON.stringify([id, Number(ms) || 0]));
  globalThis.__lx_native_call__utils_str2b64 = (str) => hc('utils_str2b64', String(str ?? ''));
  globalThis.__lx_native_call__utils_b642buf = (b64) => hc('utils_b642buf', String(b64 ?? ''));
  globalThis.__lx_native_call__utils_str2md5 = (str) => hc('utils_str2md5', String(str ?? ''));
  globalThis.__lx_native_call__utils_aes_encrypt = (d, k, iv, m) => hc('utils_aes_encrypt', JSON.stringify([String(d ?? ''), String(k ?? ''), String(iv ?? ''), String(m ?? '')]));
  globalThis.__lx_native_call__utils_rsa_encrypt = (d, k, p) => hc('utils_rsa_encrypt', JSON.stringify([String(d ?? ''), String(k ?? ''), String(p ?? '')]));
})();
''';
