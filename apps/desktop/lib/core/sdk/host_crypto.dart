import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/asn1.dart';
import 'package:pointycastle/export.dart';

/// Generated RSA key pair with PointyCastle keys and DER-encoded Base64 strings.
class RsaKeyPair {
  const RsaKeyPair({
    required this.publicKey,
    required this.privateKey,
    required this.publicKeyBase64,
    required this.privateKeyBase64,
  });

  final RSAPublicKey publicKey;
  final RSAPrivateKey privateKey;
  final String publicKeyBase64;
  final String privateKeyBase64;
}

/// RSA padding mode used by [HostCrypto.rsaEncrypt] / [HostCrypto.rsaDecrypt].
enum RsaPadding { pkcs1, oaepSha1, noPadding }

/// Host cryptography primitives matching Android `CryptoUtils` and JS polyfills.
abstract final class HostCrypto {
  static const int _aesBlockSize = 16;
  static const String _rsaOid = '1.2.840.113549.1.1.1';
  static final Random _secureRandom = Random.secure();

  /// Computes raw MD5 digest bytes for [data].
  static Uint8List md5Bytes(Uint8List data) => MD5Digest().process(data);

  /// Computes lowercase hex MD5 digest of UTF-8 encoded [input].
  static String md5Hex(String input) =>
      _bytesToHex(md5Bytes(Uint8List.fromList(utf8.encode(input))));

  /// Computes lowercase hex SHA-1 digest of UTF-8 encoded [input].
  static String sha1Hex(String input) =>
      _bytesToHex(SHA1Digest().process(Uint8List.fromList(utf8.encode(input))));

  /// JS-compatible Latin-1 to Base64 encoding (code units > 255 map to `0x3F`).
  static String btoa(String latin1Input) {
    final bytes = Uint8List(latin1Input.length);
    for (var i = 0; i < latin1Input.length; i++) {
      final code = latin1Input.codeUnitAt(i);
      bytes[i] = code <= 0xFF ? code : 0x3F;
    }
    return base64Encode(bytes);
  }

  /// JS-compatible Base64 to Latin-1 decoding. Returns `""` on invalid input.
  static String atob(String b64) {
    final bytes = base64ToBytes(b64);
    if (bytes.isEmpty && b64.trim().isNotEmpty) return '';
    return latin1.decode(bytes, allowInvalid: true);
  }

  /// Encodes [bytes] to single-line Base64 without line breaks.
  static String bytesToBase64(Uint8List bytes) => base64Encode(bytes);

  /// Decodes standard/whitespace-tolerant Base64 to bytes; empty on error.
  static Uint8List base64ToBytes(String b64) {
    final cleaned = b64.replaceAll(RegExp(r'\s+'), '');
    if (cleaned.isEmpty || cleaned.length % 4 == 1) return Uint8List(0);
    final mod = cleaned.length % 4;
    final padded = mod == 0 ? cleaned : cleaned.padRight(cleaned.length + (4 - mod), '=');
    try {
      return Uint8List.fromList(base64Decode(padded));
    } on Object {
      return Uint8List(0);
    }
  }

  /// Encodes UTF-8 [input] to Base64.
  static String utf8ToBase64(String input) => base64Encode(Uint8List.fromList(utf8.encode(input)));

  /// Decodes Base64 [b64] as UTF-8 text; returns `""` on invalid Base64.
  static String base64ToUtf8(String b64) {
    final bytes = base64ToBytes(b64);
    return bytes.isEmpty ? '' : utf8.decode(bytes, allowMalformed: true);
  }

  /// Encrypts [data] with AES using Android-compatible [mode] resolution.
  ///
  /// Preserves historical Android quirk: `ECB_128_NoPadding` and `aes-128-ecb`
  /// use ECB + PKCS7 padding; only explicit `/NoPadding` disables padding.
  static Uint8List aesEncrypt({
    required Uint8List data,
    required Uint8List key,
    Uint8List? iv,
    required String mode,
  }) =>
      _runAes(forEncryption: true, data: data, key: key, iv: iv, mode: mode);

  /// Decrypts [data] with AES using Android-compatible [mode] resolution.
  static Uint8List aesDecrypt({
    required Uint8List data,
    required Uint8List key,
    Uint8List? iv,
    required String mode,
  }) =>
      _runAes(forEncryption: false, data: data, key: key, iv: iv, mode: mode);

  /// Base64 wrapper for [aesEncrypt], returning `""` on invalid input or error.
  static String aesEncryptBase64({
    required String dataBase64,
    required String keyBase64,
    String ivBase64 = '',
    required String mode,
  }) {
    final data = _decodeOptionalBase64(dataBase64);
    if (data == null) return '';
    final out = _runAesWithBase64Key(forEncryption: true, data: data, keyBase64: keyBase64, ivBase64: ivBase64, mode: mode);
    return out.isEmpty ? '' : bytesToBase64(out);
  }

  /// Base64 wrapper for [aesDecrypt], returning `""` on invalid input or error.
  static String aesDecryptBase64({
    required String dataBase64,
    required String keyBase64,
    String ivBase64 = '',
    required String mode,
  }) {
    final data = _decodeRequiredBase64(dataBase64);
    if (data == null) return '';
    final out = _runAesWithBase64Key(forEncryption: false, data: data, keyBase64: keyBase64, ivBase64: ivBase64, mode: mode);
    return out.isEmpty ? '' : bytesToBase64(out);
  }

  /// Encrypts UTF-8 [plainText] using [keyBase64] and returns Base64 ciphertext.
  static String aesEncryptUtf8(
    String plainText,
    String keyBase64, {
    String ivBase64 = '',
    String mode = 'AES/ECB/PKCS7Padding',
  }) {
    final out = _runAesWithBase64Key(
      forEncryption: true,
      data: Uint8List.fromList(utf8.encode(plainText)),
      keyBase64: keyBase64,
      ivBase64: ivBase64,
      mode: mode,
    );
    return out.isEmpty ? '' : bytesToBase64(out);
  }

  /// Decrypts Base64 [cipherBase64] using [keyBase64] and returns UTF-8 text.
  static String aesDecryptUtf8(
    String cipherBase64,
    String keyBase64, {
    String ivBase64 = '',
    String mode = 'AES/ECB/PKCS7Padding',
  }) {
    final data = _decodeRequiredBase64(cipherBase64);
    if (data == null) return '';
    final out = _runAesWithBase64Key(forEncryption: false, data: data, keyBase64: keyBase64, ivBase64: ivBase64, mode: mode);
    return out.isEmpty ? '' : utf8.decode(out, allowMalformed: true);
  }

  /// Encrypts [data] using [pemPublicKey] (PKCS#1 or X.509 SPKI PEM/Base64).
  ///
  /// Defaults to PKCS1v1.5 when [oaepSha1] is false and [padding] is omitted.
  /// Returns Base64 ciphertext or `""` on any key/input error.
  static String rsaEncrypt({
    required Uint8List data,
    required String pemPublicKey,
    bool oaepSha1 = false,
    String? padding,
  }) {
    try {
      final publicKey = parseRsaPublicKey(pemPublicKey);
      if (publicKey == null) return '';
      final resolved = _resolveRsaPadding(padding, oaepSha1: oaepSha1);
      final cipher = _createRsaCipher(resolved);
      final keyParam = PublicKeyParameter<RSAPublicKey>(publicKey);
      final params = resolved == RsaPadding.noPadding ? keyParam : ParametersWithRandom(keyParam, _newFortunaRandom());
      cipher.init(true, params);
      return bytesToBase64(cipher.process(data));
    } on Object {
      return '';
    }
  }

  /// Decrypts RSA OAEP-SHA1 [cipherBytes] using [privateKey]; empty on error.
  static Uint8List rsaDecryptOaepSha1({required Uint8List cipherBytes, required RSAPrivateKey privateKey}) =>
      rsaDecrypt(cipherBytes: cipherBytes, privateKey: privateKey, oaepSha1: true);

  /// Decrypts RSA PKCS1v1.5 [cipherBytes] using [privateKey]; empty on error.
  static Uint8List rsaDecryptPkcs1({required Uint8List cipherBytes, required RSAPrivateKey privateKey}) =>
      rsaDecrypt(cipherBytes: cipherBytes, privateKey: privateKey, oaepSha1: false);

  /// Decrypts [cipherBytes] using [privateKey] and padding; empty on error.
  static Uint8List rsaDecrypt({
    required Uint8List cipherBytes,
    required RSAPrivateKey privateKey,
    bool oaepSha1 = false,
    String? padding,
  }) {
    if (cipherBytes.isEmpty) return Uint8List(0);
    try {
      final resolved = _resolveRsaPadding(padding, oaepSha1: oaepSha1);
      final cipher = _createRsaCipher(resolved)..init(false, PrivateKeyParameter<RSAPrivateKey>(privateKey));
      return cipher.process(cipherBytes);
    } on Object {
      return Uint8List(0);
    }
  }

  /// Generates a fresh 2048-bit RSA key pair with X.509 SPKI and PKCS#8 Base64.
  static RsaKeyPair generateRsa2048KeyPair() {
    final generator = RSAKeyGenerator()
      ..init(ParametersWithRandom(RSAKeyGeneratorParameters(BigInt.from(65537), 2048, 64), _newFortunaRandom()));
    final pair = generator.generateKeyPair();
    final pub = pair.publicKey;
    final priv = pair.privateKey;
    return RsaKeyPair(
      publicKey: pub,
      privateKey: priv,
      publicKeyBase64: bytesToBase64(_encodePublicKeySpki(pub)),
      privateKeyBase64: bytesToBase64(_encodePrivateKeyPkcs8(priv)),
    );
  }

  /// Parses PKCS#1 or X.509 SubjectPublicKeyInfo PEM/Base64 into [RSAPublicKey].
  static RSAPublicKey? parseRsaPublicKey(String pemOrBase64) {
    final der = _decodePemOrBase64(pemOrBase64);
    if (der == null || der.isEmpty) return null;
    try {
      final top = ASN1Parser(der).nextObject();
      if (top is! ASN1Sequence || top.elements == null || top.elements!.length < 2) return null;
      final elements = top.elements!;
      if (elements[0] is ASN1Integer && elements[1] is ASN1Integer) {
        return _rsaPublicKeyFromInts(elements[0] as ASN1Integer, elements[1] as ASN1Integer);
      }
      if (elements[0] is ASN1Sequence && elements[1] is ASN1BitString) {
        final bitBytes = (elements[1] as ASN1BitString).stringValues;
        if (bitBytes == null || bitBytes.isEmpty) return null;
        final inner = ASN1Parser(Uint8List.fromList(bitBytes)).nextObject();
        if (inner is! ASN1Sequence || inner.elements == null || inner.elements!.length < 2) return null;
        final m = inner.elements![0];
        final e = inner.elements![1];
        if (m is ASN1Integer && e is ASN1Integer) return _rsaPublicKeyFromInts(m, e);
      }
      return null;
    } on Object {
      return null;
    }
  }

  /// Parses PKCS#1 or PKCS#8 PEM/Base64 into [RSAPrivateKey].
  static RSAPrivateKey? parseRsaPrivateKey(String pemOrBase64) {
    final der = _decodePemOrBase64(pemOrBase64);
    if (der == null || der.isEmpty) return null;
    try {
      final top = ASN1Parser(der).nextObject();
      if (top is! ASN1Sequence || top.elements == null) return null;
      final elements = top.elements!;
      if (elements.length >= 3 && elements[2] is ASN1OctetString) {
        final innerBytes = (elements[2] as ASN1OctetString).valueBytes;
        if (innerBytes == null) return null;
        final inner = ASN1Parser(innerBytes).nextObject();
        return inner is ASN1Sequence ? _rsaPrivateKeyFromPkcs1(inner) : null;
      }
      return _rsaPrivateKeyFromPkcs1(top);
    } on Object {
      return null;
    }
  }

  static Uint8List _runAesWithBase64Key({
    required bool forEncryption,
    required Uint8List data,
    required String keyBase64,
    required String ivBase64,
    required String mode,
  }) {
    final key = _decodeRequiredBase64(keyBase64);
    if (key == null) return Uint8List(0);
    final iv = ivBase64.isEmpty ? null : base64ToBytes(ivBase64);
    return _runAes(forEncryption: forEncryption, data: data, key: key, iv: iv, mode: mode);
  }

  static Uint8List _runAes({
    required bool forEncryption,
    required Uint8List data,
    required Uint8List key,
    required Uint8List? iv,
    required String mode,
  }) {
    if (key.length != 16 && key.length != 24 && key.length != 32) return Uint8List(0);
    final spec = _resolveAesMode(mode);
    if (spec == null) return Uint8List(0);
    if (!forEncryption && data.isEmpty) return Uint8List(0);
    if (!spec.usePadding && (data.isEmpty || data.length % _aesBlockSize != 0)) return Uint8List(0);
    try {
      final blockCipher = spec.isEcb ? ECBBlockCipher(AESEngine()) : CBCBlockCipher(AESEngine());
      final CipherParameters params = spec.isEcb ? KeyParameter(key) : ParametersWithIV(KeyParameter(key), _normalizeIv(iv));
      if (!spec.usePadding) return _processRawBlocks(blockCipher, forEncryption: forEncryption, params: params, data: data);
      if (forEncryption && data.isEmpty) {
        final paddedEmpty = Uint8List(_aesBlockSize)..fillRange(0, _aesBlockSize, _aesBlockSize);
        return _processRawBlocks(blockCipher, forEncryption: true, params: params, data: paddedEmpty);
      }
      final padded = PaddedBlockCipherImpl(PKCS7Padding(), blockCipher)..init(forEncryption, PaddedBlockCipherParameters(params, null));
      return padded.process(data);
    } on Object {
      return Uint8List(0);
    }
  }

  static Uint8List _processRawBlocks(
    BlockCipher cipher, {
    required bool forEncryption,
    required CipherParameters params,
    required Uint8List data,
  }) {
    cipher.init(forEncryption, params);
    final out = Uint8List(data.length);
    for (var offset = 0; offset < data.length; offset += _aesBlockSize) {
      cipher.processBlock(data, offset, out, offset);
    }
    return out;
  }

  static ({bool isEcb, bool usePadding})? _resolveAesMode(String mode) {
    final upper = mode.trim().toUpperCase();
    if (upper.isEmpty || upper == 'CBC' || upper == 'AES-128-CBC') return (isEcb: false, usePadding: true);
    if (upper == 'AES' || upper == 'ECB' || upper == 'AES-128-ECB') return (isEcb: true, usePadding: true);
    if (upper.contains('ECB')) return (isEcb: true, usePadding: !upper.endsWith('/NOPADDING'));
    if (upper.contains('CBC')) return (isEcb: false, usePadding: !upper.endsWith('/NOPADDING'));
    return null;
  }

  static Uint8List _normalizeIv(Uint8List? iv) {
    final normalized = Uint8List(_aesBlockSize);
    if (iv == null || iv.isEmpty) return normalized;
    normalized.setRange(0, min(iv.length, _aesBlockSize), iv);
    return normalized;
  }

  static RsaPadding _resolveRsaPadding(String? padding, {required bool oaepSha1}) {
    if (padding == null) return oaepSha1 ? RsaPadding.oaepSha1 : RsaPadding.pkcs1;
    final upper = padding.trim().toUpperCase();
    if (upper == 'RSA/ECB/NOPADDING' || upper == 'NOPADDING') return RsaPadding.noPadding;
    if (upper == 'RSA/ECB/PKCS1PADDING' || upper == 'PKCS1PADDING') return RsaPadding.pkcs1;
    return RsaPadding.oaepSha1;
  }

  static AsymmetricBlockCipher _createRsaCipher(RsaPadding padding) => switch (padding) {
        RsaPadding.oaepSha1 => OAEPEncoding.withSHA1(RSAEngine()),
        RsaPadding.pkcs1 => PKCS1Encoding(RSAEngine()),
        RsaPadding.noPadding => RSAEngine(),
      };

  static FortunaRandom _newFortunaRandom() {
    final seed = Uint8List(32);
    for (var i = 0; i < seed.length; i++) {
      seed[i] = _secureRandom.nextInt(256);
    }
    return FortunaRandom()..seed(KeyParameter(seed));
  }

  static Uint8List _encodePublicKeySpki(RSAPublicKey key) {
    final pkcs1 = ASN1Sequence(elements: <ASN1Object>[ASN1Integer(key.modulus), ASN1Integer(key.publicExponent)]).encode();
    return ASN1SubjectPublicKeyInfo(ASN1AlgorithmIdentifier.fromIdentifier(_rsaOid), ASN1BitString(stringValues: pkcs1)).encode();
  }

  static Uint8List _encodePrivateKeyPkcs8(RSAPrivateKey key) {
    final n = key.modulus!;
    final d = key.privateExponent!;
    final p = key.p!;
    final q = key.q!;
    final e = key.publicExponent!;
    final pkcs1 = ASN1Sequence(elements: <ASN1Object>[
      ASN1Integer.fromtInt(0), ASN1Integer(n), ASN1Integer(e), ASN1Integer(d),
      ASN1Integer(p), ASN1Integer(q), ASN1Integer(d % (p - BigInt.one)), ASN1Integer(d % (q - BigInt.one)),
      ASN1Integer(q.modInverse(p)),
    ]);
    return ASN1PrivateKeyInfo.fromPkcs1Rsa(pkcs1).encode();
  }

  static RSAPublicKey? _rsaPublicKeyFromInts(ASN1Integer m, ASN1Integer e) {
    final modulus = m.integer;
    final exponent = e.integer;
    return (modulus == null || exponent == null || modulus <= BigInt.zero) ? null : RSAPublicKey(modulus, exponent);
  }

  static RSAPrivateKey? _rsaPrivateKeyFromPkcs1(ASN1Sequence seq) {
    final items = seq.elements;
    if (items == null || items.length < 6) return null;
    final n = (items[1] as ASN1Integer).integer;
    final d = (items[3] as ASN1Integer).integer;
    final p = (items[4] as ASN1Integer).integer;
    final q = (items[5] as ASN1Integer).integer;
    return (n == null || d == null || p == null || q == null) ? null : RSAPrivateKey(n, d, p, q);
  }

  static Uint8List? _decodePemOrBase64(String pemOrBase64) {
    final body = pemOrBase64
        .replaceAll(RegExp(r'-----BEGIN [^-]+-----'), '')
        .replaceAll(RegExp(r'-----END [^-]+-----'), '')
        .replaceAll(RegExp(r'\s+'), '');
    if (body.isEmpty) return null;
    final bytes = base64ToBytes(body);
    return bytes.isEmpty ? null : bytes;
  }

  static Uint8List? _decodeRequiredBase64(String b64) {
    if (b64.trim().isEmpty) return null;
    final bytes = base64ToBytes(b64);
    return bytes.isEmpty ? null : bytes;
  }

  static Uint8List? _decodeOptionalBase64(String b64) {
    if (b64.trim().isEmpty) return Uint8List(0);
    final bytes = base64ToBytes(b64);
    return bytes.isEmpty ? null : bytes;
  }

  static String _bytesToHex(Uint8List bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}
