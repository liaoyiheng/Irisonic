import 'dart:convert';
import 'dart:io';

import '../backup/bounded_gzip.dart';
import '../sdk/host_crypto.dart';

const syncHello = 'Hello~::^-^::~v4~';
const syncIdPrefix = 'OjppZDo6';
const syncProtocolCloseCode = 4100;
const syncMergeMode = 'merge_local_remote';
const _authPrefix = 'lx-music auth::';
const _compressedPrefix = 'cg_';
const _compressionThreshold = 1024;
const _maxInflatedSize = 16 * 1024 * 1024;
const syncMaxWireSize = 24 * 1024 * 1024;

class SyncCredential {
  const SyncCredential({required this.clientId, required this.key});

  final String clientId;
  final String key;

  bool get isValid =>
      clientId.trim().isNotEmpty &&
      !clientId.contains(RegExp(r'[\x00-\x1f\x7f]')) &&
      HostCrypto.base64ToBytes(key).length == 16;
}

class SyncAuthException implements Exception {
  const SyncAuthException(this.message);

  final String message;

  @override
  String toString() => message;
}

class SyncFrameException implements Exception {
  const SyncFrameException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Canonical HTTP endpoint for both handshake requests and credential lookup.
/// Both `ws://` and `http://` refer to the same self-hosted endpoint.
Uri normalizeSyncEndpoint(String address) {
  final input = address.trim();
  final hasScheme = RegExp(
    r'^[a-z][a-z0-9+.-]*://',
    caseSensitive: false,
  ).hasMatch(input);
  final uri = Uri.parse(hasScheme ? input : 'https://$input');
  final scheme = switch (uri.scheme) {
    'http' || 'ws' => 'http',
    'https' || 'wss' => 'https',
    _ => throw const FormatException('Unsupported LX Sync scheme'),
  };
  if (uri.host.isEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.userInfo.isNotEmpty) {
    throw const FormatException('Invalid LX Sync base URL');
  }
  return uri.replace(
    scheme: scheme,
    path: uri.path.replaceFirst(RegExp(r'/+$'), ''),
  );
}

Uri syncEndpoint(Uri baseUrl, String route) =>
    baseUrl.replace(path: '${baseUrl.path}/$route');

Uri syncSocketUrl(Uri baseUrl, SyncCredential credential) {
  final socket = syncEndpoint(
    baseUrl,
    'socket',
  ).replace(scheme: baseUrl.scheme == 'https' ? 'wss' : 'ws');
  final id = Uri.encodeQueryComponent(credential.clientId);
  final token = Uri.encodeQueryComponent(
    _encrypt('lx-music connect', credential.key),
  );
  return socket.replace(query: 'i=$id&t=$token');
}

String storedAuthMessage(SyncCredential credential, String deviceName) {
  if (!credential.isValid) {
    throw const SyncAuthException('Invalid stored LX Sync credential');
  }
  return _encrypt('$_authPrefix$deviceName', credential.key);
}

void verifyStoredAuth(SyncCredential credential, String response) {
  if (HostCrypto.aesDecryptUtf8(response, credential.key) != syncHello) {
    throw const SyncAuthException('Stored LX Sync credential rejected');
  }
}

class SyncPairing {
  SyncPairing._(this.message, this._keys);

  final String message;
  final RsaKeyPair _keys;

  factory SyncPairing.prepare(String code, String deviceName) {
    final trimmed = code.trim();
    if (trimmed.isEmpty) {
      throw const SyncAuthException('LX Sync pairing code required');
    }
    final aesKey = HostCrypto.utf8ToBase64(
      HostCrypto.md5Hex(trimmed).substring(0, 16),
    );
    final keys = HostCrypto.generateRsa2048KeyPair();
    final plain =
        '$_authPrefix\n${keys.publicKeyBase64}\n$deviceName\nlx_music_mobile';
    return SyncPairing._(_encrypt(plain, aesKey), keys);
  }

  SyncCredential decodeResponse(String response) {
    final decrypted = HostCrypto.rsaDecryptOaepSha1(
      cipherBytes: HostCrypto.base64ToBytes(response),
      privateKey: _keys.privateKey,
    );
    try {
      final bytes = HostCrypto.base64ToBytes(utf8.decode(decrypted));
      final payload = jsonDecode(utf8.decode(bytes));
      if (payload case {'clientId': final String id, 'key': final String key}) {
        final credential = SyncCredential(clientId: id, key: key);
        if (credential.isValid) return credential;
      }
    } on FormatException {
      throw const SyncAuthException('Invalid LX Sync pairing response');
    }
    throw const SyncAuthException('Invalid LX Sync pairing credential');
  }
}

String _encrypt(String plain, String key) {
  final encrypted = HostCrypto.aesEncryptUtf8(plain, key);
  if (encrypted.isEmpty) {
    throw const SyncAuthException('LX Sync authentication encryption failed');
  }
  return encrypted;
}

String encodeSyncFrame(String jsonStr) {
  if (jsonStr.length <= _compressionThreshold) return jsonStr;
  final gzipped = gzip.encode(utf8.encode(jsonStr));
  return '$_compressedPrefix${base64Encode(gzipped)}';
}

String decodeSyncFrame(String frame) {
  if (!frame.startsWith(_compressedPrefix)) return frame;
  if (frame.length > syncMaxWireSize) {
    throw const SyncFrameException('Compressed LX Sync frame too large');
  }
  try {
    final bytes = base64Decode(frame.substring(_compressedPrefix.length));
    return utf8.decode(decodeBoundedGzip(bytes, _maxInflatedSize));
  } on FormatException catch (error) {
    throw SyncFrameException(error.message);
  }
}

String canonicalSnapshotMd5(Map<String, Object?> snapshot) => HostCrypto.md5Hex(
  jsonEncode({
    'defaultList': snapshot['defaultList'],
    'loveList': snapshot['loveList'],
    'userList': snapshot['userList'],
  }),
);
