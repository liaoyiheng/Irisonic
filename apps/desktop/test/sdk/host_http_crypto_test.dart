import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/core/async/cancel_token.dart';
import 'package:irisonic_desktop/core/sdk/host_crypto.dart';
import 'package:irisonic_desktop/core/sdk/host_http.dart';
import 'package:pointycastle/asn1.dart';

Future<HttpServer> _startServer(
  FutureOr<void> Function(HttpRequest req) handler,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    try {
      await handler(req);
    } on Object {
      req.response.statusCode = HttpStatus.internalServerError;
      await req.response.close();
    }
  });
  addTearDown(() => server.close(force: true));
  return server;
}

String _encodePkcs1PublicPem(RsaKeyPair pair) {
  final seq = ASN1Sequence(
    elements: <ASN1Object>[
      ASN1Integer(pair.publicKey.modulus),
      ASN1Integer(pair.publicKey.publicExponent),
    ],
  );
  final b64 = base64Encode(seq.encode());
  return '-----BEGIN RSA PUBLIC KEY-----\n$b64\n-----END RSA PUBLIC KEY-----';
}

void main() {
  group('HostHttpPool', () {
    test('script_form_binary_and_http_error_match_android', () async {
      String? capturedMethod;
      String? capturedContentType;
      String? capturedAccept;
      String? capturedUa;
      String? capturedFormBody;

      final server = await _startServer((req) async {
        final path = req.uri.path;
        if (path == '/form') {
          capturedMethod = req.method;
          capturedContentType = req.headers.value(HttpHeaders.contentTypeHeader);
          capturedAccept = req.headers.value(HttpHeaders.acceptHeader);
          capturedUa = req.headers.value(HttpHeaders.userAgentHeader);
          capturedFormBody = await utf8.decoder.bind(req).join();
          req.response.statusCode = 200;
          req.response.headers.noFolding('X-Custom-Multi');
          req.response.headers.add('X-Custom-Multi', 'one');
          req.response.headers.add('X-Custom-Multi', 'two');
          req.response.write('﻿{"ok":true}\x00');
          await req.response.close();
          return;
        }
        if (path == '/binary') {
          req.response.statusCode = 200;
          req.response.add(<int>[0x00, 0x01, 0xFE, 0xFF]);
          await req.response.close();
          return;
        }
        if (path == '/missing') {
          req.response.statusCode = 404;
          req.response.write('not found');
          await req.response.close();
          return;
        }
        req.response.statusCode = 400;
        await req.response.close();
      });

      final pool = HostHttpPool(allowedScriptHosts: const <String>{'127.0.0.1'});
      addTearDown(pool.close);
      final base = 'http://127.0.0.1:${server.port}';

      final formResp = await pool.executeScriptRequest(
        HostHttpRequest(
          url: '$base/form',
          method: 'POST',
          body: const HostHttpBody.form(<String, Object?>{
            'q': 'hello world',
            'expr': '1+2=3',
          }),
        ),
      );
      expect(capturedMethod, 'POST');
      expect(capturedContentType, contains('application/x-www-form-urlencoded'));
      expect(capturedAccept, 'application/json');
      expect(capturedUa, HostHttpPool.scriptUserAgent);
      expect(capturedFormBody, 'q=hello%20world&expr=1%2B2%3D3');
      expect(formResp.statusCode, 200);
      expect(formResp.ok, isTrue);
      expect(formResp.headers['x-custom-multi'], 'one; two');
      expect(formResp.bodyText, '{"ok":true}');

      final binResp = await pool.executeScriptRequest(
        HostHttpRequest(url: '$base/binary', binary: true),
      );
      expect(binResp.statusCode, 200);
      expect(binResp.bodyBytes, Uint8List.fromList(<int>[0x00, 0x01, 0xFE, 0xFF]));
      expect(binResp.bodyBase64, 'AAH+/w==');
      expect(binResp.bodyText, isEmpty);

      final errResp = await pool.executeScriptRequest(
        HostHttpRequest(url: '$base/missing'),
      );
      expect(errResp.statusCode, 404);
      expect(errResp.ok, isFalse);
      expect(errResp.bodyText, 'not found');
    });

    test('scriptClient blocks loopback and private/link-local/ULA hosts by default and on redirect', () async {
      var secretHit = false;
      final server = await _startServer((req) async {
        if (req.uri.path == '/redir') {
          req.response.statusCode = 302;
          req.response.headers.set('Location', 'http://localhost:${req.connectionInfo!.localPort}/secret');
          await req.response.close();
          return;
        }
        if (req.uri.path == '/secret') {
          secretHit = true;
        }
        req.response.statusCode = 200;
        await req.response.close();
      });

      final blockedPool = HostHttpPool();
      addTearDown(blockedPool.close);

      for (final url in <String>[
        'http://127.0.0.1:${server.port}/',
        'http://localhost:${server.port}/',
        'http://[::1]:${server.port}/',
        'http://[::ffff:127.0.0.1]:${server.port}/',
        'http://10.0.0.1/',
        'http://172.16.0.1/',
        'http://192.168.1.1/',
        'http://169.254.169.254/',
        'http://[fe80::1]/',
        'http://[fc00::1]/',
        'http://0.0.0.0/',
        'http://printer.local/',
        'http://metadata.internal/',
      ]) {
        await expectLater(
          blockedPool.executeScriptRequest(HostHttpRequest(url: url)),
          throwsA(isA<HostHttpException>().having((e) => e.isSsrfBlocked, 'isSsrfBlocked', isTrue)),
        );
      }

      // Allow 127.0.0.1 only; redirect to non-allowlisted localhost must still be blocked.
      final redirPool = HostHttpPool(allowedScriptHosts: const <String>{'127.0.0.1'});
      addTearDown(redirPool.close);
      await expectLater(
        redirPool.executeScriptRequest(
          HostHttpRequest(url: 'http://127.0.0.1:${server.port}/redir'),
        ),
        throwsA(isA<HostHttpException>().having((e) => e.isSsrfBlocked, 'isSsrfBlocked', isTrue)),
      );
      expect(secretHit, isFalse);
    });

    test('scriptClient aborts oversized 4 MiB streaming and declared responses', () async {
      final server = await _startServer((req) async {
        if (req.uri.path == '/stream-over') {
          req.response.statusCode = 200;
          req.response.headers.chunkedTransferEncoding = true;
          final chunk = Uint8List(256 * 1024);
          // 17 * 256 KiB = 4.25 MiB (> 4 MiB cap)
          for (var i = 0; i < 17; i++) {
            req.response.add(chunk);
            await req.response.flush();
          }
          await req.response.close();
          return;
        }
        req.response.statusCode = 200;
        req.response.contentLength = HostHttpPool.maxScriptBodyBytes + 1;
        req.response.add(Uint8List(1024));
        await req.response.flush();
      });

      final pool = HostHttpPool(allowedScriptHosts: const <String>{'127.0.0.1'});
      addTearDown(pool.close);
      final base = 'http://127.0.0.1:${server.port}';

      await expectLater(
        pool.executeScriptRequest(HostHttpRequest(url: '$base/stream-over')),
        throwsA(isA<HostHttpException>().having((e) => e.isSizeLimitExceeded, 'isSizeLimitExceeded', isTrue)),
      );
      await expectLater(
        pool.executeScriptRequest(HostHttpRequest(url: '$base/declared-over')),
        throwsA(isA<HostHttpException>().having((e) => e.isSizeLimitExceeded, 'isSizeLimitExceeded', isTrue)),
      );
    });

    test('sdkClient isolates CookieJar and honors CancelToken while syncClient allows loopback', () async {
      final server = await _startServer((req) async {
        if (req.uri.path == '/set-cookie') {
          req.response.statusCode = 302;
          req.response.headers.add('Set-Cookie', 'sid=abc123; Path=/');
          req.response.headers.set('Location', '/echo-cookie');
          await req.response.close();
          return;
        }
        if (req.uri.path == '/echo-cookie') {
          req.response.statusCode = 200;
          req.response.write(req.headers.value(HttpHeaders.cookieHeader) ?? 'none');
          await req.response.close();
          return;
        }
        if (req.uri.path == '/slow') {
          await Future<void>.delayed(const Duration(seconds: 3));
          req.response.statusCode = 200;
          await req.response.close();
        }
      });

      final pool = HostHttpPool(allowedScriptHosts: const <String>{'127.0.0.1'});
      addTearDown(pool.close);
      final base = 'http://127.0.0.1:${server.port}';

      final sdkResp = await pool.executeSdkRequest(HostHttpRequest(url: '$base/set-cookie'));
      expect(sdkResp.url, '$base/echo-cookie');
      expect(sdkResp.bodyText, 'sid=abc123');

      final scriptResp = await pool.executeScriptRequest(HostHttpRequest(url: '$base/echo-cookie'));
      expect(scriptResp.bodyText, 'none');

      final syncResp = await pool.executeSyncRequest(HostHttpRequest(url: '$base/echo-cookie'));
      expect(syncResp.statusCode, 200);

      final cancelToken = CancelToken();
      Timer(const Duration(milliseconds: 50), cancelToken.cancel);
      await expectLater(
        pool.executeSdkRequest(HostHttpRequest(url: '$base/slow', cancelToken: cancelToken)),
        throwsA(isA<HostHttpException>().having((e) => e.isCancelled, 'isCancelled', isTrue)),
      );
    });

    test('supports json, formData, rawBytes bodies and enforces 20 redirect cap', () async {
      final server = await _startServer((req) async {
        final path = req.uri.path;
        if (path == '/echo') {
          final ct = req.headers.value(HttpHeaders.contentTypeHeader) ?? '';
          final raw = await req.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
          req.response.statusCode = 200;
          req.response.write('$ct|${base64Encode(raw)}');
          await req.response.close();
          return;
        }
        if (path.startsWith('/loop/')) {
          final n = int.parse(path.split('/').last);
          req.response.statusCode = 302;
          req.response.headers.set('Location', '/loop/${n + 1}');
          await req.response.close();
          return;
        }
      });

      final pool = HostHttpPool();
      addTearDown(pool.close);
      final base = 'http://127.0.0.1:${server.port}';

      final jsonResp = await pool.executeSdkRequest(
        HostHttpRequest(
          url: '$base/echo',
          method: 'POST',
          body: const HostHttpBody.json(<String, Object?>{'k': 'v'}),
        ),
      );
      expect(jsonResp.bodyText, startsWith('application/json'));
      expect(utf8.decode(base64Decode(jsonResp.bodyText.split('|').last)), '{"k":"v"}');

      final rawResp = await pool.executeSdkRequest(
        HostHttpRequest(
          url: '$base/echo',
          method: 'POST',
          body: HostHttpBody.rawBytes(Uint8List.fromList(<int>[1, 2, 3]), contentType: 'application/octet-stream'),
        ),
      );
      expect(rawResp.bodyText, 'application/octet-stream|AQID');

      final mpResp = await pool.executeSdkRequest(
        HostHttpRequest(
          url: '$base/echo',
          method: 'POST',
          body: const HostHttpBody.formData(<String, Object?>{'field': 'val'}),
        ),
      );
      expect(mpResp.bodyText, startsWith('multipart/form-data; boundary='));
      expect(utf8.decode(base64Decode(mpResp.bodyText.split('|').last)), contains('name="field"'));

      await expectLater(
        pool.executeSdkRequest(HostHttpRequest(url: '$base/loop/0')),
        throwsA(isA<HostHttpException>()),
      );
    });
  });

  group('HostCrypto', () {
    test('hashes and base64 helpers match JS and Android', () {
      expect(HostCrypto.md5Hex(''), 'd41d8cd98f00b204e9800998ecf8427e');
      expect(HostCrypto.md5Hex('hello'), '5d41402abc4b2a76b9719d911017c592');
      expect(HostCrypto.sha1Hex(''), 'da39a3ee5e6b4b0d3255bfef95601890afd80709');
      expect(HostCrypto.sha1Hex('hello'), 'aaf4c61ddcc5e8a2dabede0f3b482cd9aea9434d');

      final latin = String.fromCharCodes(List<int>.generate(256, (i) => i));
      expect(HostCrypto.atob(HostCrypto.btoa(latin)), latin);
      expect(HostCrypto.atob('not*valid!b64==='), isEmpty);

      const utf8Text = 'Irisonic 音乐';
      expect(HostCrypto.base64ToUtf8(HostCrypto.utf8ToBase64(utf8Text)), utf8Text);
    });

    test('AES ECB historical PKCS7 quirk vs explicit /NoPadding and CBC IV padding', () {
      final key = Uint8List.fromList(utf8.encode('0123456789abcdef'));
      final plain = Uint8List.fromList(utf8.encode('short'));

      // Historical Android quirk: ECB_128_NoPadding / aes-128-ecb / AES actually use PKCS7.
      final ecbLegacy = HostCrypto.aesEncrypt(data: plain, key: key, mode: 'ECB_128_NoPadding');
      final ecbAlias = HostCrypto.aesEncrypt(data: plain, key: key, mode: 'aes-128-ecb');
      final ecbPkcs5 = HostCrypto.aesEncrypt(data: plain, key: key, mode: 'AES/ECB/PKCS5Padding');
      expect(ecbLegacy, isNotEmpty);
      expect(ecbLegacy, ecbAlias);
      expect(ecbLegacy, ecbPkcs5);
      expect(HostCrypto.aesDecrypt(data: ecbLegacy, key: key, mode: 'ECB_128_NoPadding'), plain);

      // Explicit /NoPadding disables padding.
      expect(HostCrypto.aesEncrypt(data: plain, key: key, mode: 'AES/ECB/NoPadding'), isEmpty);
      final exactBlock = Uint8List.fromList(utf8.encode('0123456789ABCDEF'));
      final rawCipher = HostCrypto.aesEncrypt(data: exactBlock, key: key, mode: 'AES/ECB/NoPadding');
      expect(rawCipher.length, 16);
      expect(HostCrypto.aesDecrypt(data: rawCipher, key: key, mode: 'AES/ECB/NoPadding'), exactBlock);

      // CBC IV normalization: truncate >16 bytes, zero-pad <16 bytes, default 16 zero bytes.
      final shortIv = Uint8List.fromList(<int>[1, 2, 3, 4]);
      final paddedIv = Uint8List(16)..setRange(0, 4, shortIv);
      final cbcShort = HostCrypto.aesEncrypt(data: plain, key: key, iv: shortIv, mode: 'CBC_128_PKCS7Padding');
      final cbcPadded = HostCrypto.aesEncrypt(data: plain, key: key, iv: paddedIv, mode: 'AES/CBC/PKCS5Padding');
      expect(cbcShort, cbcPadded);

      final longIv = Uint8List.fromList(List<int>.generate(24, (i) => i + 1));
      final truncIv = Uint8List.sublistView(longIv, 0, 16);
      expect(
        HostCrypto.aesEncrypt(data: plain, key: key, iv: longIv, mode: 'aes-128-cbc'),
        HostCrypto.aesEncrypt(data: plain, key: key, iv: truncIv, mode: 'AES/CBC/PKCS7Padding'),
      );

      final zeroIv = Uint8List(16);
      expect(
        HostCrypto.aesEncrypt(data: plain, key: key, mode: 'AES/CBC/PKCS7Padding'),
        HostCrypto.aesEncrypt(data: plain, key: key, iv: zeroIv, mode: 'AES/CBC/PKCS7Padding'),
      );

      // Invalid key / bad decrypt returns empty cleanly.
      expect(HostCrypto.aesEncrypt(data: plain, key: Uint8List(5), mode: 'AES'), isEmpty);
      expect(HostCrypto.aesDecrypt(data: Uint8List(16), key: key, mode: 'AES'), isEmpty);

      // Empty plaintext PKCS7 + UTF-8 Base64 helpers.
      final keyB64 = HostCrypto.bytesToBase64(key);
      final emptyCipher = HostCrypto.aesEncrypt(data: Uint8List(0), key: key, mode: 'AES/ECB/PKCS7Padding');
      expect(emptyCipher.length, 16);
      expect(HostCrypto.aesDecrypt(data: emptyCipher, key: key, mode: 'AES/ECB/PKCS7Padding'), isEmpty);
      final utf8Cipher = HostCrypto.aesEncryptUtf8('Hello~::^-^::~v4~', keyB64);
      expect(HostCrypto.aesDecryptUtf8(utf8Cipher, keyB64), 'Hello~::^-^::~v4~');
    });

    test('RSA 2048 OAEP-SHA1 and PKCS1v15 round-trip and PEM handling', () {
      final pair = HostCrypto.generateRsa2048KeyPair();
      final payload = Uint8List.fromList(utf8.encode('lx-music-sync-key-123456'));

      final oaepB64 = HostCrypto.rsaEncrypt(
        data: payload,
        pemPublicKey: '-----BEGIN PUBLIC KEY-----\n${pair.publicKeyBase64}\n-----END PUBLIC KEY-----',
        oaepSha1: true,
      );
      expect(oaepB64, isNotEmpty);
      expect(
        HostCrypto.rsaDecryptOaepSha1(
          cipherBytes: HostCrypto.base64ToBytes(oaepB64),
          privateKey: pair.privateKey,
        ),
        payload,
      );

      final pkcs1B64 = HostCrypto.rsaEncrypt(
        data: payload,
        pemPublicKey: _encodePkcs1PublicPem(pair),
        oaepSha1: false,
      );
      expect(pkcs1B64, isNotEmpty);
      expect(
        HostCrypto.rsaDecryptPkcs1(
          cipherBytes: HostCrypto.base64ToBytes(pkcs1B64),
          privateKey: pair.privateKey,
        ),
        payload,
      );

      final noPadInput = Uint8List(256)..setRange(240, 256, Uint8List(16)..fillRange(0, 16, 0x41));
      final noPadB64 = HostCrypto.rsaEncrypt(
        data: noPadInput,
        pemPublicKey: pair.publicKeyBase64,
        padding: 'RSA/ECB/NoPadding',
      );
      expect(HostCrypto.base64ToBytes(noPadB64).length, 256);

      // Invalid key or corrupted ciphertext returns empty cleanly.
      expect(HostCrypto.rsaEncrypt(data: payload, pemPublicKey: 'invalid-key'), isEmpty);
      expect(
        HostCrypto.rsaDecryptOaepSha1(cipherBytes: Uint8List(256), privateKey: pair.privateKey),
        isEmpty,
      );
    });
  });
}
