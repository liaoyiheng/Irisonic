import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../backup/lxmc_codec.dart';
import '../model/music_info.dart';
import '../sdk/host_crypto.dart';
import 'lx_sync_protocol.dart';

export 'lx_sync_protocol.dart' show SyncCredential;

part 'lx_sync_rpc.dart';

enum SyncPhase { idle, hello, auth, socket, connected, synced, error }

abstract interface class SyncLibraryPort {
  Future<BackupPlaylistSnapshot> readPlaylists();
  Future<String> readDislikeRules();

  /// Read, reduce and commit in one transaction. A thrown reducer must leave
  /// the existing snapshot intact. Exclude local-only library state from sync.
  Future<void> updatePlaylists(
    BackupPlaylistSnapshot Function(BackupPlaylistSnapshot) update,
  );

  /// Apply the same transactional contract to the current dislike rules.
  Future<void> updateDislikeRules(String Function(String) update);
}

abstract interface class SyncCredentialPort {
  /// Store credentials securely and scope all operations to the given pair.
  Future<SyncCredential?> load(String baseUrl, String serverId);
  Future<void> save(String baseUrl, String serverId, SyncCredential credential);
  Future<void> clear(String baseUrl, String serverId);
}

class LxSyncClient {
  LxSyncClient({
    required this.library,
    required this.credentials,
    required this.deviceName,
    this.heartbeatTimeout = const Duration(seconds: 31),
    this.requestTimeout = const Duration(seconds: 15),
  }) {
    if (deviceName.trim().isEmpty || deviceName.contains(RegExp(r'[\r\n]'))) {
      throw ArgumentError('Invalid LX Sync device name');
    }
    if (heartbeatTimeout <= Duration.zero || requestTimeout <= Duration.zero) {
      throw ArgumentError('LX Sync timeouts must be positive');
    }
  }

  final SyncLibraryPort library;
  final SyncCredentialPort credentials;
  final String deviceName;
  final Duration heartbeatTimeout;
  final Duration requestTimeout;
  static const _backoff = [2, 4, 8, 16, 30];
  static const _normalClose = 1000;
  static const _goingAway = 1001;
  static const _maxHandshakeBytes = 8192;
  static const _maxQueuedFrames = 128;

  final _phases = StreamController<SyncPhase>.broadcast();
  SyncPhase _phase = SyncPhase.idle;
  String? _lastError;
  _Connection? _active;
  Timer? _retry;
  int _generation = 0;
  int _retryIndex = 0;
  bool _disposed = false;
  Future<void> _rpcTail = Future<void>.value();
  Future<void> _credentialTail = Future<void>.value();

  SyncPhase get phase => _phase;
  String? get lastError => _lastError;
  Stream<SyncPhase> get phases => _phases.stream;

  /// Start a session and await the first handshake attempt.
  Future<void> connect(String address, {String pairingCode = ''}) async {
    if (_disposed) throw StateError('LX Sync client has been disposed');
    final closing = _cancelSession();
    final generation = _generation;
    _retryIndex = 0;
    _lastError = null;
    try {
      final baseUrl = normalizeSyncEndpoint(address);
      await closing;
      if (generation != _generation) return;
      await _start(generation, baseUrl, pairingCode.trim());
    } on FormatException catch (error) {
      if (generation == _generation) _setError(error.message);
    }
  }

  Future<void> disconnect() {
    final closing = _cancelSession();
    _lastError = null;
    _setPhase(SyncPhase.idle);
    return closing;
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _cancelSession();
    await _phases.close();
  }

  Future<void> _cancelSession() {
    _generation++;
    _retry?.cancel();
    _retry = null;
    final session = _active;
    _active = null;
    return session == null
        ? Future<void>.value()
        : _close(session, _normalClose);
  }

  Future<void> _start(int generation, Uri baseUrl, String code) async {
    final session = _Connection(generation, baseUrl, code, requestTimeout);
    _active = session;
    _lastError = null;
    _setPhase(SyncPhase.hello);
    try {
      final hello = await _get(session, 'hello');
      if (hello != syncHello) {
        throw const SyncAuthException('LX Sync v4 hello mismatch');
      }
      final serverId = await _get(session, 'id');
      if (!serverId.startsWith(syncIdPrefix)) {
        throw const SyncAuthException('Invalid LX Sync server ID');
      }
      _checkActive(session);
      _setPhase(SyncPhase.auth);
      final credential = await _authenticate(session, serverId);
      _checkActive(session);
      _setPhase(SyncPhase.socket);
      await _openSocket(session, credential);
    } on _Cancelled {
      return;
    } on Object catch (error) {
      if (!_isActive(session)) return;
      _fail(session, _connectionError(error), reconnect: !_isTerminal(error));
    }
  }

  Future<SyncCredential> _authenticate(
    _Connection session,
    String serverId,
  ) async {
    final baseUrl = session.baseUrl.toString();
    final saved = await _credentialOperation(
      session,
      () => credentials.load(baseUrl, serverId),
    );
    if (saved != null) {
      try {
        final response = await _get(session, 'ah', {
          'i': saved.clientId,
          'm': storedAuthMessage(saved, deviceName),
        });
        verifyStoredAuth(saved, response);
        return saved;
      } on Object catch (error) {
        if (!_isTerminal(error)) rethrow;
        await _credentialOperation(
          session,
          () => credentials.clear(baseUrl, serverId),
        );
        if (session.code.isEmpty) rethrow;
      }
    }
    final pairing = SyncPairing.prepare(session.code, deviceName);
    final response = await _get(session, 'ah', {'m': pairing.message});
    final credential = pairing.decodeResponse(response);
    await _credentialOperation(
      session,
      () => credentials.save(baseUrl, serverId, credential),
    );
    return credential;
  }

  Future<T> _credentialOperation<T>(
    _Connection session,
    Future<T> Function() action,
  ) {
    final operation = _credentialTail.then((_) {
      _checkActive(session);
      return action();
    });
    // The caller observes failure. The queue must still admit the next operation.
    _credentialTail = operation.then<void>(
      (_) => null,
      onError: (Object _) => null,
    );
    return operation.timeout(requestTimeout);
  }

  Future<String> _get(
    _Connection session,
    String route, [
    Map<String, String> headers = const {},
  ]) {
    return _readEndpoint(session, route, headers).timeout(requestTimeout);
  }

  Future<String> _readEndpoint(
    _Connection session,
    String route,
    Map<String, String> headers,
  ) async {
    _checkActive(session);
    final request = await session.http.getUrl(
      syncEndpoint(session.baseUrl, route),
    );
    _checkActive(session);
    request.followRedirects = false;
    headers.forEach(request.headers.set);
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      throw _SyncHttpException(response.statusCode);
    }
    final bytes = <int>[];
    await for (final chunk in response) {
      _checkActive(session);
      if (chunk.length > _maxHandshakeBytes - bytes.length) {
        throw const SyncAuthException('LX Sync handshake response too large');
      }
      bytes.addAll(chunk);
    }
    try {
      return utf8.decode(bytes);
    } on FormatException {
      throw const SyncAuthException('Invalid LX Sync handshake text');
    }
  }

  Future<void> _openSocket(
    _Connection session,
    SyncCredential credential,
  ) async {
    final connecting = WebSocket.connect(
      syncSocketUrl(session.baseUrl, credential).toString(),
      customClient: session.http,
      compression: CompressionOptions.compressionOff,
      maxPayloadLength: syncMaxWireSize,
    );
    final socket = await connecting
        .then((socket) async {
          if (_isActive(session)) return socket;
          await _closeSocket(socket, _normalClose);
          throw const _Cancelled();
        })
        .timeout(requestTimeout);
    if (!_isActive(session)) {
      await _closeSocket(socket, _normalClose);
      return;
    }
    session.socket = socket;
    session.code = '';
    final rpc = _SyncRpc(library, () {
      if (!_isActive(session)) return;
      _retryIndex = 0;
      _setPhase(SyncPhase.synced);
    });
    socket.listen(
      (Object? message) => _receive(session, rpc, message),
      onError: (Object error) =>
          _fail(session, 'LX Sync socket interrupted', reconnect: true),
      onDone: () => _socketClosed(session, socket.closeCode),
    );
    _resetWatchdog(session);
    _setPhase(SyncPhase.connected);
  }

  void _receive(_Connection session, _SyncRpc rpc, Object? message) {
    if (!_isActive(session) || message is! String) return;
    if (message == 'ping') {
      _resetWatchdog(session);
      return;
    }
    if (session.queuedFrames >= _maxQueuedFrames ||
        message.length > syncMaxWireSize - session.queuedUnits) {
      _fail(
        session,
        'LX Sync receive queue exceeded its limit',
        closeCode: syncProtocolCloseCode,
      );
      return;
    }
    session.queuedFrames++;
    session.queuedUnits += message.length;
    _rpcTail = _rpcTail.then((_) => _handleFrame(session, rpc, message));
  }

  Future<void> _handleFrame(
    _Connection session,
    _SyncRpc rpc,
    String message,
  ) async {
    try {
      if (!_isActive(session)) return;
      final reply = await rpc.dispatch(decodeSyncFrame(message));
      if (reply == null || !_isActive(session)) return;
      session.socket!.add(encodeSyncFrame(reply));
    } on SyncFrameException catch (error) {
      _fail(session, error.message, closeCode: syncProtocolCloseCode);
    } on Object {
      _fail(session, 'LX Sync socket interrupted', reconnect: true);
    } finally {
      session.queuedFrames--;
      session.queuedUnits -= message.length;
    }
  }

  void _resetWatchdog(_Connection session) {
    session.watchdog?.cancel();
    session.watchdog = Timer(heartbeatTimeout, () {
      _fail(session, 'LX Sync heartbeat timed out', reconnect: true);
    });
  }

  void _socketClosed(_Connection session, int? code) {
    if (!_isActive(session)) return;
    if (code == _normalClose) {
      _active = null;
      unawaited(_close(session, _normalClose));
      _setPhase(SyncPhase.idle);
      return;
    }
    _fail(
      session,
      'LX Sync socket closed${code == null ? '' : ' ($code)'}',
      reconnect: code != syncProtocolCloseCode,
      closeCode: code == syncProtocolCloseCode
          ? syncProtocolCloseCode
          : _goingAway,
    );
  }

  void _fail(
    _Connection session,
    String message, {
    bool reconnect = false,
    int closeCode = _goingAway,
  }) {
    if (!_isActive(session)) return;
    _active = null;
    unawaited(_close(session, closeCode));
    _setError(message);
    if (!reconnect) return;
    final seconds = _backoff[_retryIndex];
    if (_retryIndex < _backoff.length - 1) _retryIndex++;
    _retry = Timer(Duration(seconds: seconds), () {
      _retry = null;
      if (session.generation != _generation) return;
      unawaited(_start(session.generation, session.baseUrl, session.code));
    });
  }

  Future<void> _close(_Connection session, int code) async {
    session.watchdog?.cancel();
    session.http.close(force: true);
    final socket = session.socket;
    if (socket != null) await _closeSocket(socket, code);
  }

  Future<void> _closeSocket(WebSocket socket, int code) async {
    try {
      await socket.close(code).timeout(requestTimeout);
    } on Object {
      // The session has already detached; a failed close cannot change state.
      return;
    }
  }

  bool _isActive(_Connection session) => identical(_active, session);

  void _checkActive(_Connection session) {
    if (!_isActive(session)) throw const _Cancelled();
  }

  void _setPhase(SyncPhase next) {
    if (_phase == next) return;
    _phase = next;
    _phases.add(next);
  }

  void _setError(String message) {
    _lastError = message;
    _setPhase(SyncPhase.error);
  }
}

class _Connection {
  _Connection(this.generation, this.baseUrl, this.code, Duration timeout)
    : http = (HttpClient()..connectionTimeout = timeout);

  final int generation;
  final Uri baseUrl;
  String code;
  final HttpClient http;
  WebSocket? socket;
  Timer? watchdog;
  int queuedFrames = 0;
  int queuedUnits = 0;
}

class _Cancelled implements Exception {
  const _Cancelled();
}

class _SyncHttpException implements Exception {
  const _SyncHttpException(this.statusCode);

  final int statusCode;
}

int? _statusCode(Object error) => switch (error) {
  _SyncHttpException() => error.statusCode,
  WebSocketException() => error.httpStatusCode,
  _ => null,
};

bool _isTerminal(Object error) {
  final status = _statusCode(error);
  return error is SyncAuthException ||
      (status != null && status >= 400 && status < 500);
}

String _connectionError(Object error) {
  if (error is SyncAuthException) return error.message;
  final status = _statusCode(error);
  if (status != null) return 'LX Sync HTTP $status';
  if (error is TimeoutException) return 'LX Sync connection timed out';
  return 'LX Sync connection failed';
}
