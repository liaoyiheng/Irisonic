import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../async/cancel_token.dart';
import 'host_crypto.dart';
import 'host_http.dart';
import 'qjs_bindings.dart';

/// Outbound HTTP request issued by a QuickJS script runtime.
class ScriptHttpRequest {
  const ScriptHttpRequest({
    required this.reqId,
    required this.url,
    this.method = 'GET',
    this.headers = const <String, String>{},
    this.body,
    this.form,
    this.formData,
    this.binary = false,
    this.timeoutMs,
    this.followMax,
  });

  final String reqId;
  final String url;
  final String method;
  final Map<String, String> headers;
  final Object? body;
  final Map<String, Object?>? form;
  final Object? formData;
  final bool binary;
  final int? timeoutMs;
  final int? followMax;
}

/// HTTP response delivered back to a QuickJS script runtime.
class ScriptHttpReply {
  const ScriptHttpReply({
    required this.statusCode,
    required this.statusMessage,
    required this.url,
    required this.ok,
    required this.headers,
    required this.bodyText,
    required this.bodyBytes,
  });

  final int statusCode;
  final String statusMessage;
  final String url;
  final bool ok;
  final Map<String, String> headers;
  final String bodyText;
  final Uint8List bodyBytes;
}

/// Transport abstraction allowing tests to inject deterministic async HTTP fakes.
abstract interface class ScriptHttpClient {
  Future<ScriptHttpReply> send(ScriptHttpRequest req);

  void cancel(String reqId);
}

/// [ScriptHttpClient] adapter backed by an isolated [HostHttpPool] lane.
class HostPoolScriptHttpClient implements ScriptHttpClient {
  HostPoolScriptHttpClient.sdk(HostHttpPool pool)
      : _pool = pool,
        _trustedSdk = true;

  HostPoolScriptHttpClient.script(HostHttpPool pool)
      : _pool = pool,
        _trustedSdk = false;

  final HostHttpPool _pool;
  final bool _trustedSdk;
  final Map<String, CancelToken> _activeTokens = <String, CancelToken>{};

  @override
  Future<ScriptHttpReply> send(ScriptHttpRequest req) async {
    final token = CancelToken();
    _activeTokens[req.reqId] = token;
    try {
      final hostReq = HostHttpRequest(
        url: req.url,
        method: req.method,
        headers: req.headers,
        body: _toHostBody(req),
        binary: req.binary,
        timeoutMs: req.timeoutMs,
        cancelToken: token,
      );
      final resp = _trustedSdk
          ? await _pool.executeSdkRequest(hostReq)
          : await _pool.executeScriptRequest(hostReq);
      return ScriptHttpReply(
        statusCode: resp.statusCode,
        statusMessage: resp.statusMessage,
        url: resp.url,
        ok: resp.ok,
        headers: resp.headers,
        bodyText: resp.bodyText,
        bodyBytes: resp.bodyBytes,
      );
    } finally {
      if (identical(_activeTokens[req.reqId], token)) _activeTokens.remove(req.reqId);
    }
  }

  @override
  void cancel(String reqId) {
    _activeTokens.remove(reqId)?.cancel();
  }

  static HostHttpBody? _toHostBody(ScriptHttpRequest req) {
    if (req.form != null) return HostHttpBody.form(req.form!);
    final formData = req.formData;
    if (formData is Map<String, Object?>) {
      return HostHttpBody.formData(formData);
    }
    final contentType = _findHeader(req.headers, 'content-type');
    if (formData is String) {
      return HostHttpBody.rawText(
        formData,
        contentType: contentType ?? 'multipart/form-data',
      );
    }
    final body = req.body;
    if (body == null) return null;
    if (body is String) {
      return HostHttpBody.rawText(body, contentType: contentType);
    }
    return HostHttpBody.json(body);
  }

  static String? _findHeader(Map<String, String> headers, String target) {
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == target) return entry.value;
    }
    return null;
  }
}

/// Crypto abstraction bridging JS runtime utilities and Dart cryptography.
abstract interface class ScriptCryptoClient {
  String md5(String input);
  String sha1(String input);
  String btoa(String latin1Input);
  String atob(String base64Input);
  String utf8ToBase64(String input);
  Uint8List base64ToBytes(String base64Input);
  String aesEncrypt(
    String dataBase64,
    String keyBase64,
    String ivBase64,
    String mode,
  );
  String aesDecrypt(
    String dataBase64,
    String keyBase64,
    String ivBase64,
    String mode,
  );
  String rsaEncrypt(String dataBase64, String publicKey, String padding);
  String rsaDecrypt(String dataBase64, String privateKey, String padding);
}

/// Default [ScriptCryptoClient] delegating to [HostCrypto] (PointyCastle).
class HostScriptCryptoClient implements ScriptCryptoClient {
  const HostScriptCryptoClient();

  @override
  String md5(String input) => HostCrypto.md5Hex(input);

  @override
  String sha1(String input) => HostCrypto.sha1Hex(input);

  @override
  String btoa(String latin1Input) => HostCrypto.btoa(latin1Input);

  @override
  String atob(String base64Input) => HostCrypto.atob(base64Input);

  @override
  String utf8ToBase64(String input) => HostCrypto.utf8ToBase64(input);

  @override
  Uint8List base64ToBytes(String base64Input) =>
      HostCrypto.base64ToBytes(base64Input);

  @override
  String aesEncrypt(
    String dataBase64,
    String keyBase64,
    String ivBase64,
    String mode,
  ) =>
      HostCrypto.aesEncryptBase64(
        dataBase64: dataBase64,
        keyBase64: keyBase64,
        ivBase64: ivBase64,
        mode: mode,
      );

  @override
  String aesDecrypt(
    String dataBase64,
    String keyBase64,
    String ivBase64,
    String mode,
  ) =>
      HostCrypto.aesDecryptUtf8(
        dataBase64,
        keyBase64,
        ivBase64: ivBase64,
        mode: mode,
      );

  @override
  String rsaEncrypt(String dataBase64, String publicKey, String padding) {
    if (dataBase64.trim().isEmpty) return '';
    final data = HostCrypto.base64ToBytes(dataBase64);
    if (data.isEmpty) return '';
    return HostCrypto.rsaEncrypt(
      data: data,
      pemPublicKey: publicKey,
      padding: padding.isEmpty ? null : padding,
    );
  }

  @override
  String rsaDecrypt(String dataBase64, String privateKey, String padding) {
    final priv = HostCrypto.parseRsaPrivateKey(privateKey);
    if (priv == null || dataBase64.trim().isEmpty) return '';
    final bytes = HostCrypto.base64ToBytes(dataBase64);
    if (bytes.isEmpty) return '';
    final out = HostCrypto.rsaDecrypt(
      cipherBytes: bytes,
      privateKey: priv,
      padding: padding.isEmpty ? null : padding,
    );
    return out.isEmpty ? '' : HostCrypto.bytesToBase64(out);
  }
}

typedef ScriptHostOpHandler = String Function(String op, String payload);

/// Single-isolate owner around a sandboxed [QjsVm] with generation-isolated
/// bounded timer and HTTP tables.
class ScriptHost {
  ScriptHost({
    QjsLibrary? library,
    int memoryLimitBytes = 64 * 1024 * 1024,
    int stackLimitBytes = 1024 * 1024,
    int timeoutMs = 500,
    required this._httpClient,
    ScriptCryptoClient cryptoClient = const HostScriptCryptoClient(),
    this._onLog,
  })  : _crypto = cryptoClient,
        _timeoutMs = timeoutMs {
    _vm = QjsVm(
      library: library,
      memoryLimitBytes: memoryLimitBytes,
      stackLimitBytes: stackLimitBytes,
      timeoutMs: timeoutMs,
      onHostCall: _handleVmHostCall,
    );
  }

  static const int maxTimers = 128;
  static const int maxActiveHttp = 128;

  late final QjsVm _vm;
  final ScriptHttpClient _httpClient;
  final ScriptCryptoClient _crypto;
  final int _timeoutMs;
  final void Function(String level, String message)? _onLog;

  ScriptHostOpHandler? _opHandler;
  final Map<String, Timer> _timers = <String, Timer>{};
  final Map<String, Object> _activeHttp = <String, Object>{};

  int _generation = 0;
  bool _disposed = false;

  int get generation => _generation;
  bool get isDisposed => _disposed;
  int get activeTimerCount => _timers.length;
  int get activeHttpCount => _activeHttp.length;
  ScriptCryptoClient get crypto => _crypto;

  /// Registers the synchronous host-call handler for `__ir_host_call`.
  void setOpHandler(ScriptHostOpHandler handler) {
    _ensureOpen();
    _opHandler = handler;
  }

  String eval(String source, {String name = '<eval>'}) {
    _ensureOpen();
    return _vm.eval(source, name: name);
  }

  String callGlobal(String globalName, {String argsJson = ''}) {
    _ensureOpen();
    return _vm.callGlobal(globalName, argsJson: argsJson);
  }

  bool pump({int maxJobs = 64}) {
    _ensureOpen();
    return _vm.pump(maxJobs: maxJobs);
  }

  /// Drains pending microtasks up to [maxRounds] rounds, aborting early if
  /// the host is disposed or its generation changes.
  void pumpAll({int maxJobsPerRound = 64, int maxRounds = 64}) {
    if (_disposed) return;
    final budgetMs = _timeoutMs > 0 ? _timeoutMs : 500;
    final elapsed = Stopwatch()..start();
    for (var round = 0; round < maxRounds; round++) {
      if (!_vm.pump(maxJobs: maxJobsPerRound)) return;
      if (elapsed.elapsedMilliseconds >= budgetMs) break;
    }
    throw const QjsException(IrQjsStatus.errTimeout, 'Microtask drain limit exceeded');
  }

  /// Schedules a bounded one-shot timer that fires only if generation matches.
  void scheduleTimer(String id, int delayMs, void Function() onFire) {
    _ensureOpen();
    _timers.remove(id)?.cancel();
    if (_timers.length >= maxTimers) {
      throw StateError('Timer limit ($maxTimers) exceeded');
    }
    final gen = _generation;
    final clampedMs = delayMs < 0 ? 0 : delayMs;
    _timers[id] = Timer(Duration(milliseconds: clampedMs), () {
      if (_disposed || _generation != gen) return;
      _timers.remove(id);
      try {
        onFire();
      } catch (err) {
        _onLog?.call('error', 'Timer $id callback failed: $err');
      }
    });
  }

  void cancelTimer(String id) {
    _timers.remove(id)?.cancel();
  }

  /// Starts a bounded async HTTP request; late completions from a cancelled or
  /// superseded generation are silently discarded.
  void startHttp(
    ScriptHttpRequest request, {
    required void Function(ScriptHttpReply reply) onSuccess,
    required void Function(Object error) onError,
  }) {
    _ensureOpen();
    if (_activeHttp.containsKey(request.reqId)) {
      cancelHttp(request.reqId);
    }
    if (_activeHttp.length >= maxActiveHttp) {
      throw StateError('Active HTTP request limit ($maxActiveHttp) exceeded');
    }
    final token = Object();
    _activeHttp[request.reqId] = token;
    Future.sync(() => _httpClient.send(request)).then(
      (reply) {
        if (_consumeActiveHttp(request.reqId, token)) onSuccess(reply);
      },
      onError: (Object error) {
        if (_consumeActiveHttp(request.reqId, token)) onError(error);
      },
    );
  }

  void cancelHttp(String reqId) {
    final removed = _activeHttp.remove(reqId);
    if (removed != null) {
      _httpClient.cancel(reqId);
    }
  }

  /// Bumps the generation counter and cancels all pending timers and HTTP calls.
  int resetGeneration() {
    _generation++;
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    final pendingIds = _activeHttp.keys.toList(growable: false);
    _activeHttp.clear();
    for (final reqId in pendingIds) {
      _httpClient.cancel(reqId);
    }
    return _generation;
  }

  void dispose() {
    if (_disposed) return;
    resetGeneration();
    _disposed = true;
    _opHandler = null;
    _vm.dispose();
  }

  bool _consumeActiveHttp(String reqId, Object token) {
    if (!identical(_activeHttp[reqId], token)) return false;
    _activeHttp.remove(reqId);
    return true;
  }

  String _handleVmHostCall(String op, String payload) {
    if (op.startsWith('console_')) {
      _onLog?.call(op.substring('console_'.length), payload);
      return '';
    }
    final handler = _opHandler;
    if (handler == null) {
      throw StateError('No ScriptHost op handler registered for $op');
    }
    return handler(op, payload);
  }

  void _ensureOpen() {
    if (_disposed) {
      throw StateError('ScriptHost has been disposed');
    }
  }

  /// Shared JS snippet installing `globalThis.console` over `__ir_host_call`.
  static const String consoleShimJs = '''
(function() {
  const hc = globalThis.__ir_host_call;
  const fmt = (v) => { try { return String(v); } catch { return '[object]'; } };
  const log = (lvl) => (...args) => hc(lvl, args.map(fmt).join(' '));
  globalThis.console = {
    log: log('console_log'),
    info: log('console_info'),
    warn: log('console_warn'),
    error: log('console_error'),
    debug: log('console_log'),
  };
})();
''';

  /// Decodes a JSON array payload into a fixed-length list of strings.
  static List<String> decodeStringArgs(String payload, int count) {
    final raw = jsonDecode(payload) as List<Object?>;
    return List<String>.generate(
      count,
      (i) => i < raw.length ? (raw[i]?.toString() ?? '') : '',
      growable: false,
    );
  }

  /// Strips NUL bytes and unpaired UTF-16 surrogates before crossing to JS.
  static String sanitizeForJs(String value) {
    if (value.isEmpty) return value;
    final buf = StringBuffer();
    for (var i = 0; i < value.length; i++) {
      final unit = value.codeUnitAt(i);
      if (unit == 0) continue;
      if (unit >= 0xD800 && unit <= 0xDBFF) {
        if (i + 1 < value.length) {
          final next = value.codeUnitAt(i + 1);
          if (next >= 0xDC00 && next <= 0xDFFF) {
            buf.writeCharCode(unit);
            buf.writeCharCode(next);
            i++;
          }
        }
        continue;
      }
      if (unit >= 0xDC00 && unit <= 0xDFFF) continue;
      buf.writeCharCode(unit);
    }
    return buf.toString();
  }
}
