import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart' as dio;
import 'package:dio/io.dart';

import '../async/cancel_token.dart';

/// Exception thrown for transport, timeout, cancellation, SSRF, or size-limit failures.
/// HTTP 4xx/5xx responses return [HostHttpResponse] instead of throwing.
class HostHttpException implements Exception {
  const HostHttpException(this.message, {this.isTimeout = false, this.isCancelled = false, this.isSsrfBlocked = false, this.isSizeLimitExceeded = false, this.cause});

  final String message;
  final bool isTimeout;
  final bool isCancelled;
  final bool isSsrfBlocked;
  final bool isSizeLimitExceeded;
  final Object? cause;

  @override
  String toString() => 'HostHttpException: $message';
}

enum HostHttpBodyKind { form, formData, json, rawBytes, rawText }

/// Request body payload descriptor supporting form, multipart, JSON, and raw data.
class HostHttpBody {
  const HostHttpBody.form(Map<String, Object?> fields) : this._(HostHttpBodyKind.form, payload: fields);
  const HostHttpBody.formData(Map<String, Object?> fields) : this._(HostHttpBodyKind.formData, payload: fields);
  const HostHttpBody.json(Object? value) : this._(HostHttpBodyKind.json, payload: value);
  const HostHttpBody.rawBytes(Uint8List bytes, {String? contentType}) : this._(HostHttpBodyKind.rawBytes, payload: bytes, contentType: contentType);
  const HostHttpBody.rawText(String text, {String? contentType}) : this._(HostHttpBodyKind.rawText, payload: text, contentType: contentType);
  const HostHttpBody._(this.kind, {this.payload, this.contentType});

  final HostHttpBodyKind kind;
  final Object? payload;
  final String? contentType;
}

/// High-level request descriptor for SDK, User Script, or Sync HTTP calls.
class HostHttpRequest {
  const HostHttpRequest({
    required this.url, this.method = 'GET', this.headers = const <String, String>{},
    this.body, this.binary = false, this.timeoutMs, this.cancelToken,
  });

  final String url, method;
  final Map<String, String> headers;
  final HostHttpBody? body;
  final bool binary;
  final int? timeoutMs;
  final CancelToken? cancelToken;
}

/// Structured HTTP response returned by [HostHttpPool] (including 4xx/5xx).
class HostHttpResponse {
  const HostHttpResponse({
    required this.statusCode, required this.statusMessage, required this.ok, required this.url,
    required this.headers, required this.bodyText, required this.bodyBytes, required this.bodyBase64,
  });

  final int statusCode;
  final String statusMessage, url, bodyText, bodyBase64;
  final bool ok;
  final Map<String, String> headers;
  final Uint8List bodyBytes;
}

typedef _PoolPolicy = ({
  dio.Dio client,
  _ConcurrencyLimiter limiter,
  CookieJar? cookieJar,
  bool blockDowngrade,
  bool scriptDefaults,
  bool ssrfGuard,
  int? maxBodyBytes,
});

/// Three isolated HTTP client pools matching Android `HttpClientProvider`.
class HostHttpPool {
  HostHttpPool({Set<String> allowedScriptHosts = const <String>{}})
      : _allowedScriptHosts = allowedScriptHosts.map(_normalizeHost).where((h) => h.isNotEmpty).toSet() {
    sdkClient = _createPoolClient(const Duration(seconds: 5), 16, const Duration(minutes: 3));
    scriptClient = _createPoolClient(const Duration(seconds: 6), 8, const Duration(minutes: 2), directOnly: true, ssrf: true);
    syncClient = _createPoolClient(const Duration(seconds: 5), 8, const Duration(minutes: 2));
  }

  static const int maxRedirects = 20;
  static const int maxScriptBodyBytes = 4 * 1024 * 1024;
  static const String scriptUserAgent = 'Mozilla/5.0 (Windows NT 10.0; WOW64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/69.0.3497.100 Safari/537.36';
  static final RegExp _headerNamePattern = RegExp(r"^[!#$%&'*+.^_`|~0-9A-Za-z-]+$");

  final Set<String> _allowedScriptHosts;
  final DefaultCookieJar _sdkCookieJar = DefaultCookieJar();
  final _ConcurrencyLimiter _sdkLimiter = _ConcurrencyLimiter(64, 16);
  final _ConcurrencyLimiter _scriptLimiter = _ConcurrencyLimiter(32, 8);
  final _ConcurrencyLimiter _syncLimiter = _ConcurrencyLimiter(16, 8);
  late final dio.Dio sdkClient;
  late final dio.Dio scriptClient;
  late final dio.Dio syncClient;
  bool _closed = false;

  Set<String> get allowedScriptHosts => Set<String>.unmodifiable(_allowedScriptHosts);

  /// Executes a Trusted SDK HTTP request with CookieJar and downgrade protection.
  Future<HostHttpResponse> executeSdkRequest(HostHttpRequest req) {
    final ov = req.timeoutMs;
    final budgetMs = (ov != null && ov > 0 && ov != 15000) ? min(ov, 20000) : 20000;
    return _execute(req, Duration(milliseconds: budgetMs), (
      client: sdkClient, limiter: _sdkLimiter, cookieJar: _sdkCookieJar,
      blockDowngrade: true, scriptDefaults: false, ssrfGuard: false, maxBodyBytes: null,
    ));
  }

  /// Executes a Custom User Script HTTP request with SSRF guard and 4 MiB cap.
  Future<HostHttpResponse> executeScriptRequest(HostHttpRequest req) {
    final ov = req.timeoutMs;
    final budgetMs = min((ov != null && ov > 0) ? ov : 13000, 20000);
    return _execute(req, Duration(milliseconds: budgetMs), (
      client: scriptClient, limiter: _scriptLimiter, cookieJar: null,
      blockDowngrade: false, scriptDefaults: true, ssrfGuard: true, maxBodyBytes: maxScriptBodyBytes,
    ));
  }

  /// Executes an LX Sync request on the isolated LAN-permissive pool.
  Future<HostHttpResponse> executeSyncRequest(HostHttpRequest req) {
    final budgetMs = (req.timeoutMs != null && req.timeoutMs! > 0) ? req.timeoutMs! : 20000;
    return _execute(req, Duration(milliseconds: budgetMs), (
      client: syncClient, limiter: _syncLimiter, cookieJar: null,
      blockDowngrade: false, scriptDefaults: false, ssrfGuard: false, maxBodyBytes: null,
    ));
  }

  /// Closes all underlying HTTP pools.
  void close({bool force = false}) {
    if (_closed) return;
    _closed = true;
    sdkClient.close(force: force);
    scriptClient.close(force: force);
    syncClient.close(force: force);
  }

  dio.Dio _createPoolClient(
    Duration connectTimeout, int maxPerHost, Duration idleTimeout, {
    bool directOnly = false,
    bool ssrf = false,
  }) {
    const recv = Duration(seconds: 15);
    final adapter = IOHttpClientAdapter(createHttpClient: () {
      final client = HttpClient()..idleTimeout = idleTimeout..maxConnectionsPerHost = maxPerHost;
      if (directOnly) client.findProxy = (_) => 'DIRECT';
      client.connectionFactory = (Uri uri, String? proxyHost, int? proxyPort) async {
        if (proxyHost != null && proxyPort != null) {
          if (ssrf) throw const HostHttpException('Proxy bypassed by SSRF guard', isSsrfBlocked: true);
          return Socket.startConnect(proxyHost, proxyPort);
        }
        final resolved = await _resolveHost(uri.host);
        if (ssrf) _assertAllowedScriptAddresses(uri.host, resolved);
        final isHttps = uri.scheme.toLowerCase() == 'https';
        return _connectOrdered(
          _preferIpv4(resolved),
          uri.hasPort ? uri.port : (isHttps ? 443 : 80),
          tlsHost: isHttps ? uri.host : null,
        );
      };
      return client;
    });
    return dio.Dio(dio.BaseOptions(
      connectTimeout: connectTimeout, receiveTimeout: recv, sendTimeout: recv, followRedirects: false, validateStatus: (_) => true,
    ))..httpClientAdapter = adapter;
  }

  ConnectionTask<Socket> _connectOrdered(
    List<InternetAddress> addresses,
    int port, {
    String? tlsHost,
  }) {
    var cancelled = false;
    ConnectionTask<Socket>? activeTask;
    final future = () async {
      Object? lastErr;
      StackTrace? lastSt;
      for (final addr in addresses) {
        if (cancelled) throw const SocketException('Connection attempt cancelled');
        try {
          final task = await Socket.startConnect(addr, port);
          if (cancelled) {
            task.cancel();
            throw const SocketException('Connection attempt cancelled');
          }
          activeTask = task;
          final socket = await task.socket;
          if (tlsHost == null) return socket;
          if (cancelled) {
            socket.destroy();
            throw const SocketException('Connection attempt cancelled');
          }
          try {
            return await SecureSocket.secure(socket, host: tlsHost);
          } on Object {
            socket.destroy();
            rethrow;
          }
        } on Object catch (e, st) {
          lastErr = e;
          lastSt = st;
          if (cancelled) rethrow;
        }
      }
      Error.throwWithStackTrace(lastErr!, lastSt!);
    }();
    return ConnectionTask.fromSocket<Socket>(future, () {
      cancelled = true;
      activeTask?.cancel();
    });
  }

  Future<HostHttpResponse> _execute(HostHttpRequest req, Duration budget, _PoolPolicy policy) async {
    if (_closed) throw const HostHttpException('HostHttpPool has been closed');
    if (req.cancelToken?.isCancelled == true) throw const HostHttpException('Request cancelled', isCancelled: true);
    final initialUri = _parseHttpUri(req.url);
    final dioToken = dio.CancelToken();
    var timedOut = false;
    final timer = Timer(budget, () { timedOut = true; if (!dioToken.isCancelled) dioToken.cancel('Request timeout'); });
    final unsub = req.cancelToken?.onCancel(() => !dioToken.isCancelled ? dioToken.cancel('Request cancelled') : null);
    try {
      return await _runWithRedirects(req, initialUri, dioToken, policy);
    } on HostHttpException { rethrow; } on CancelledException {
      throw const HostHttpException('Request cancelled', isCancelled: true);
    } on dio.DioException catch (e) {
      throw _mapDioError(e, timedOut: timedOut, userToken: req.cancelToken);
    } on Object catch (e) {
      if (timedOut) throw HostHttpException('Request timed out', isTimeout: true, cause: e);
      if (req.cancelToken?.isCancelled == true) throw HostHttpException('Request cancelled', isCancelled: true, cause: e);
      throw HostHttpException(e.toString(), cause: e);
    } finally { timer.cancel(); unsub?.call(); }
  }

  Future<HostHttpResponse> _runWithRedirects(HostHttpRequest req, Uri initialUri, dio.CancelToken dioToken, _PoolPolicy policy) async {
    var uri = initialUri;
    var method = req.method.trim().isEmpty ? 'GET' : req.method.trim().toUpperCase();
    final headers = _sanitizeHeaders(req.headers, enforceScriptDefaults: policy.scriptDefaults);
    var body = req.body;
    for (var hop = 0; hop <= maxRedirects; hop++) {
      if (policy.ssrfGuard) await _validateScriptUri(uri);
      final resp = await policy.limiter.run(uri.host, req.cancelToken, () => _sendSingleHop(policy, uri, method, headers, body, dioToken));
      if (policy.cookieJar != null) await _saveCookies(policy.cookieJar!, uri, resp.headers);
      final status = resp.statusCode ?? 0;
      final location = resp.headers.value('location');
      if (!const {301, 302, 303, 307, 308}.contains(status) || location == null || location.isEmpty) {
        final bytes = await _readStreamBytes(resp, method: method, maxBodyBytes: policy.maxBodyBytes);
        final flatHeaders = <String, String>{for (final e in resp.headers.map.entries) e.key.toLowerCase(): e.value.join('; ')};
        return HostHttpResponse(
          statusCode: status, statusMessage: resp.statusMessage ?? '', ok: status >= 200 && status <= 299, url: uri.toString(),
          headers: flatHeaders, bodyText: req.binary ? '' : _decodeBodyText(bytes, flatHeaders['content-type']),
          bodyBytes: bytes, bodyBase64: req.binary ? base64Encode(bytes) : '',
        );
      }
      await _drainStream(resp.data);
      if (hop == maxRedirects) throw const HostHttpException('Too many redirects');
      final nextUri = _parseHttpUri(uri.resolve(location).toString());
      if (policy.blockDowngrade && uri.scheme == 'https' && nextUri.scheme == 'http') {
        throw const HostHttpException('HTTPS to HTTP redirect downgrade blocked');
      }
      if (status != 307 && status != 308 && method != 'GET' && method != 'HEAD') {
        method = 'GET';
        body = null;
        headers..remove('content-type')..remove('content-length');
      }
      headers.remove('cookie');
      if (uri.scheme != nextUri.scheme || uri.host != nextUri.host || uri.port != nextUri.port) headers.remove('authorization');
      uri = nextUri;
    }
    throw const HostHttpException('Too many redirects');
  }

  Future<dio.Response<dio.ResponseBody>> _sendSingleHop(
    _PoolPolicy policy, Uri uri, String method, Map<String, String> headers, HostHttpBody? body, dio.CancelToken dioToken,
  ) async {
    final hopHeaders = _newHeaderMap()..addAll(headers);
    if (policy.cookieJar != null) {
      final cookies = await policy.cookieJar!.loadForRequest(uri);
      if (cookies.isNotEmpty) {
        final line = cookies.map((c) => '${c.name}=${c.value}').join('; ');
        hopHeaders['Cookie'] = hopHeaders['cookie'] == null ? line : '${hopHeaders['cookie']}; $line';
      }
    }
    final payload = (method == 'GET' || method == 'HEAD') ? null : _encodeRequestBody(body, hopHeaders);
    return policy.client.requestUri<dio.ResponseBody>(
      uri, data: payload, cancelToken: dioToken,
      options: dio.Options(method: method, headers: hopHeaders, responseType: dio.ResponseType.stream, followRedirects: false, validateStatus: (_) => true),
    );
  }

  Future<Uint8List> _readStreamBytes(dio.Response<dio.ResponseBody> response, {required String method, required int? maxBodyBytes}) async {
    final body = response.data;
    if (body == null || method == 'HEAD') {
      await _drainStream(body);
      return Uint8List(0);
    }
    final declared = int.tryParse(response.headers.value('content-length')?.trim() ?? '');
    if (maxBodyBytes != null && declared != null && declared > maxBodyBytes) {
      await _drainStream(body);
      throw HostHttpException('Response exceeds $maxBodyBytes byte limit', isSizeLimitExceeded: true);
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in body.stream) {
      if (maxBodyBytes != null && builder.length + chunk.length > maxBodyBytes) {
        throw HostHttpException('Response stream exceeds $maxBodyBytes byte limit', isSizeLimitExceeded: true);
      }
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  Future<List<InternetAddress>> _resolveHost(String rawHost) async {
    final host = _normalizeHost(rawHost);
    final parsed = InternetAddress.tryParse(host);
    final resolved = parsed != null ? <InternetAddress>[parsed] : await InternetAddress.lookup(host);
    if (resolved.isEmpty) throw SocketException('Failed host lookup: $host');
    return resolved;
  }

  Future<void> _validateScriptUri(Uri uri) async {
    final host = _normalizeHost(uri.host);
    if (_allowedScriptHosts.contains(host)) return;
    _assertAllowedScriptAddresses(host, await _resolveHost(host));
  }

  void _assertAllowedScriptAddresses(String host, List<InternetAddress> addrs) {
    final norm = _normalizeHost(host);
    if (_allowedScriptHosts.contains(norm)) return;
    if (norm.isEmpty || norm == 'localhost' || norm.endsWith('.localhost') || norm == 'local' || norm.endsWith('.local') || norm == 'internal' || norm.endsWith('.internal')) {
      throw HostHttpException('SSRF blocked host: $norm', isSsrfBlocked: true);
    }
    for (final addr in addrs) {
      if (_isBlockedAddress(addr)) throw HostHttpException('SSRF blocked resolved IP ${addr.address} for $norm', isSsrfBlocked: true);
    }
  }

  static Uri _parseHttpUri(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) throw HostHttpException('Unsupported or invalid HTTP(S) URL: $raw');
    return uri;
  }

  static String _normalizeHost(String host) {
    var r = host.trim().toLowerCase();
    if (r.startsWith('[') && r.endsWith(']') && r.length > 2) r = r.substring(1, r.length - 1);
    return r.replaceFirst(RegExp(r'\.+$'), '');
  }

  static bool _isBlockedAddress(InternetAddress addr) {
    final b = addr.rawAddress;
    if (b.length == 4) return _isBlockedIpv4(b);
    if (b.length != 16) return true;
    final p0 = Uint8List.sublistView(b, 0, 10).every((x) => x == 0);
    if (p0 && b[10] == 0 && b[11] == 0) {
      return (b[12] == 0 && b[13] == 0 && b[14] == 0 && (b[15] == 0 || b[15] == 1)) || _isBlockedIpv4(Uint8List.sublistView(b, 12, 16));
    }
    if (p0 && b[10] == 0xff && b[11] == 0xff) return _isBlockedIpv4(Uint8List.sublistView(b, 12, 16));
    return (b[0] == 0xfe && (b[1] & 0xc0) == 0x80) || ((b[0] & 0xfe) == 0xfc);
  }

  static bool _isBlockedIpv4(Uint8List b) =>
      b[0] == 0 || b[0] == 10 || b[0] == 127 || (b[0] == 169 && b[1] == 254) || (b[0] == 172 && b[1] >= 16 && b[1] <= 31) || (b[0] == 192 && b[1] == 168);

  static List<InternetAddress> _preferIpv4(List<InternetAddress> addresses) {
    if (addresses.length <= 1) return addresses;
    final ipv4 = addresses.where((a) => a.type == InternetAddressType.IPv4).toList();
    final other = addresses.where((a) => a.type != InternetAddressType.IPv4).toList();
    return (ipv4.isEmpty || other.isEmpty) ? addresses : <InternetAddress>[...ipv4, ...other];
  }

  static Object? _encodeRequestBody(HostHttpBody? body, Map<String, String> headers) {
    if (body == null) return null;
    switch (body.kind) {
      case HostHttpBodyKind.form:
        headers.putIfAbsent('Content-Type', () => 'application/x-www-form-urlencoded');
        final encoded = (body.payload! as Map<String, Object?>).entries.map((e) => '${Uri.encodeComponent(e.key)}=${Uri.encodeComponent(_fieldText(e.value))}').join('&');
        return Uint8List.fromList(utf8.encode(encoded));
      case HostHttpBodyKind.formData:
        final fields = body.payload! as Map<String, Object?>;
        if (fields.isEmpty) {
          final boundary = 'irisonic-${DateTime.now().microsecondsSinceEpoch}';
          headers.putIfAbsent('Content-Type', () => 'multipart/form-data; boundary="$boundary"');
          return Uint8List.fromList(utf8.encode('--$boundary--\r\n'));
        }
        return dio.FormData.fromMap(fields.map((k, v) => MapEntry<String, dynamic>(k, _fieldText(v))));
      case HostHttpBodyKind.json:
        headers.putIfAbsent('Content-Type', () => 'application/json; charset=utf-8');
        return Uint8List.fromList(utf8.encode(body.payload is String ? body.payload as String : jsonEncode(body.payload)));
      case HostHttpBodyKind.rawBytes:
        if (body.contentType != null) headers.putIfAbsent('Content-Type', () => body.contentType!);
        return body.payload! as Uint8List;
      case HostHttpBodyKind.rawText:
        headers.putIfAbsent('Content-Type', () => body.contentType ?? 'application/json; charset=utf-8');
        return Uint8List.fromList(utf8.encode(body.payload! as String));
    }
  }

  static String _fieldText(Object? value) {
    if (value == null) return '';
    if (value is List) return value.map((e) => e == null ? '' : _fieldText(e)).join(',');
    return value is Map ? '[object Object]' : value.toString();
  }

  static Map<String, String> _newHeaderMap() => LinkedHashMap<String, String>(equals: (a, b) => a.toLowerCase() == b.toLowerCase(), hashCode: (k) => k.toLowerCase().hashCode);

  static Map<String, String> _sanitizeHeaders(Map<String, String> raw, {required bool enforceScriptDefaults}) {
    final cleaned = _newHeaderMap();
    raw.forEach((name, value) {
      if (_headerNamePattern.hasMatch(name) && value.isNotEmpty && value.codeUnits.every((c) => c == 0x09 || (c >= 0x20 && c <= 0x7E))) cleaned[name] = value;
    });
    if (enforceScriptDefaults) {
      cleaned.putIfAbsent('Accept', () => 'application/json');
      cleaned.putIfAbsent('User-Agent', () => scriptUserAgent);
    }
    return cleaned;
  }

  static Future<void> _saveCookies(CookieJar jar, Uri uri, dio.Headers headers) async {
    final rawCookies = headers.map['set-cookie'];
    if (rawCookies == null || rawCookies.isEmpty) return;
    final parsed = <Cookie>[];
    for (final line in rawCookies) {
      try {
        parsed.add(Cookie.fromSetCookieValue(line));
      } on FormatException {
        continue;
      }
    }
    if (parsed.isNotEmpty) await jar.saveFromResponse(uri, parsed);
  }

  static String _decodeBodyText(Uint8List bytes, String? contentType) {
    if (bytes.isEmpty) return '';
    String text;
    if (bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
      text = utf8.decode(Uint8List.sublistView(bytes, 3), allowMalformed: true);
    } else if (bytes.length >= 2 && (bytes[0] == 0xFE && bytes[1] == 0xFF || bytes[0] == 0xFF && bytes[1] == 0xFE)) {
      final be = bytes[0] == 0xFE;
      text = String.fromCharCodes([for (var i = 2; i + 1 < bytes.length; i += 2) be ? ((bytes[i] << 8) | bytes[i + 1]) : (bytes[i] | (bytes[i + 1] << 8))]);
    } else {
      final cs = RegExp(r'charset\s*=\s*"?([^";\s]+)"?', caseSensitive: false).firstMatch(contentType ?? '')?.group(1)?.toLowerCase();
      text = (cs == 'iso-8859-1' || cs == 'latin1' || cs == 'iso_8859_1') ? latin1.decode(bytes, allowInvalid: true) : utf8.decode(bytes, allowMalformed: true);
    }
    return (text.startsWith(String.fromCharCode(0xFEFF)) ? text.substring(1) : text).replaceAll('\u0000', '');
  }

  static Future<void> _drainStream(dio.ResponseBody? body) async {
    if (body == null) return;
    try {
      await body.stream.listen((_) {}).cancel();
    } on Object {
      return;
    }
  }

  static HostHttpException _mapDioError(dio.DioException e, {required bool timedOut, required CancelToken? userToken}) {
    if (e.error is HostHttpException) return e.error! as HostHttpException;
    if (timedOut || e.type == dio.DioExceptionType.connectionTimeout || e.type == dio.DioExceptionType.sendTimeout || e.type == dio.DioExceptionType.receiveTimeout) {
      return HostHttpException(e.message ?? 'HTTP timeout', isTimeout: true, cause: e);
    }
    if (e.type == dio.DioExceptionType.cancel || userToken?.isCancelled == true) return const HostHttpException('Request cancelled', isCancelled: true);
    return HostHttpException(e.message ?? 'Network error', cause: e);
  }
}

class _ConcurrencyLimiter {
  _ConcurrencyLimiter(this.maxTotal, this.maxPerHost);
  final int maxTotal, maxPerHost;
  int _activeTotal = 0;
  final Map<String, int> _activePerHost = <String, int>{};
  final List<({String host, Completer<void> completer})> _waiters = [];

  Future<T> run<T>(String host, CancelToken? cancelToken, Future<T> Function() fn) async {
    final key = host.toLowerCase();
    while (_activeTotal >= maxTotal || (_activePerHost[key] ?? 0) >= maxPerHost) {
      cancelToken?.throwIfCancelled();
      final completer = Completer<void>();
      final entry = (host: key, completer: completer);
      _waiters.add(entry);
      final unsub = cancelToken?.onCancel(() => !completer.isCompleted ? completer.completeError(const CancelledException()) : null);
      try { await completer.future; } finally { unsub?.call(); _waiters.remove(entry); }
    }
    cancelToken?.throwIfCancelled();
    _activeTotal++;
    _activePerHost[key] = (_activePerHost[key] ?? 0) + 1;
    try { return await fn(); } finally {
      _activeTotal--;
      final next = (_activePerHost[key] ?? 1) - 1;
      next <= 0 ? _activePerHost.remove(key) : _activePerHost[key] = next;
      if (_activeTotal < maxTotal) {
        final idx = _waiters.indexWhere((w) => !w.completer.isCompleted && (_activePerHost[w.host] ?? 0) < maxPerHost);
        if (idx >= 0) _waiters.removeAt(idx).completer.complete();
      }
    }
  }
}
