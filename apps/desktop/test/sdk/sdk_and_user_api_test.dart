import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/core/model/music_info.dart';
import 'package:irisonic_desktop/core/sdk/catalog_port.dart';
import 'package:irisonic_desktop/core/sdk/host_crypto.dart';
import 'package:irisonic_desktop/core/sdk/qjs_bindings.dart';
import 'package:irisonic_desktop/core/sdk/script_host.dart';
import 'package:irisonic_desktop/core/sdk/sdk_bridge.dart';
import 'package:irisonic_desktop/core/sdk/user_api_bridge.dart';
import 'package:path/path.dart' as p;

String? _findBuiltQjsDll() {
  final cwd = Directory.current.path;
  final candidates = <String>[
    p.join(cwd, 'build', 'windows', 'x64', 'runner', 'Debug', 'irisonic_qjs.dll'),
    p.join(cwd, 'build', 'windows', 'x64', 'runner', 'Release', 'irisonic_qjs.dll'),
    p.join(cwd, 'build', 'windows', 'x64', 'runner', 'Profile', 'irisonic_qjs.dll'),
  ];
  for (final path in candidates) {
    if (File(path).existsSync()) return path;
  }
  return null;
}

class _RecordedHttpCall {
  _RecordedHttpCall(this.request, this.completer);

  final ScriptHttpRequest request;
  final Completer<ScriptHttpReply> completer;
}

class _FakeScriptHttpClient implements ScriptHttpClient {
  final List<_RecordedHttpCall> calls = <_RecordedHttpCall>[];
  final List<String> cancelledIds = <String>[];

  @override
  Future<ScriptHttpReply> send(ScriptHttpRequest req) {
    final completer = Completer<ScriptHttpReply>();
    calls.add(_RecordedHttpCall(req, completer));
    return completer.future;
  }

  @override
  void cancel(String reqId) {
    cancelledIds.add(reqId);
  }
}

void main() {
  final dllPath = _findBuiltQjsDll();

  test('sdk_all_orders_kw_kg_tx_wy_mg', () {
    final wyItems = List<JsonObject>.generate(
      25,
      (i) => <String, Object?>{'id': 'wy_$i', 'source': 'wy', 'name': 'WY $i'},
    );
    final kwItems = <JsonObject>[
      <String, Object?>{'id': 'kw_0', 'source': 'kw', 'name': 'KW 0'},
      <String, Object?>{'id': 'shared_1', 'source': 'kw', 'name': 'KW Shared'},
    ];
    final kgItems = <JsonObject>[
      <String, Object?>{'id': 'shared_1', 'source': 'kg', 'name': 'KG Dup'},
      <String, Object?>{'id': 'kg_1', 'source': 'kg', 'name': 'KG 1'},
    ];
    final txItems = <JsonObject>[
      <String, Object?>{'id': 'tx_0', 'source': 'tx', 'name': 'TX 0'},
    ];
    final mgItems = <JsonObject>[
      <String, Object?>{'id': 'mg_0', 'source': 'mg', 'name': 'MG 0'},
    ];

    final res = SdkAggregation.aggregateMusicSearch(
      <String, List<JsonObject>>{
        'mg': mgItems,
        'wy': wyItems,
        'tx': txItems,
        'kg': kgItems,
        'kw': kwItems,
      },
      page: 2,
      limit: 30,
    );

    final list = res['list']! as List<JsonObject>;
    final firstFive = list.take(5).map((e) => e['source']).toList();
    expect(firstFive, <String>['kw', 'kg', 'tx', 'wy', 'mg']);
    expect(list.where((e) => e['id'] == 'shared_1').length, 1);
    expect(list.where((e) => e['source'] == 'wy').length, 20);
    expect(res['allPage'], 3);
    expect(res['source'], 'all');

    final empty = SdkAggregation.aggregateMusicSearch(const <String, List<JsonObject>>{}, page: 2);
    expect(empty['allPage'], 2);

    final songLists = SdkAggregation.aggregateSongListSearch(<String, List<JsonObject>>{
      'wy': List<JsonObject>.generate(15, (i) => <String, Object?>{'id': 'wy_sl_$i'}),
      'kw': <JsonObject>[<String, Object?>{'id': 'kw_sl_0'}],
    });
    final sl = songLists['list']! as List<JsonObject>;
    expect(sl.first['source'], 'kw');
    expect(sl.where((e) => e['source'] == 'wy').length, 10);

    final hot = SdkAggregation.aggregateHotSearch(<String, List<String>>{
      'wy': List<String>.generate(35, (i) => 'hot_$i'),
      'kw': <String>['alpha', 'hot_0'],
    });
    final hotList = hot['list']! as List<String>;
    expect(hotList.first, 'alpha');
    expect(hotList.length, 30);
    expect(hotList.where((w) => w == 'hot_0').length, 1);
  });

  test('legacy_album_song_id_numeric_coercion', () {
    final txCoerced = SdkAggregation.coerceLegacyNumericIds(<String, Object?>{
      'songId': '9223372036854775807',
      'albumId': '10042',
      'songmid': '00123',
    }, 'tx');
    expect(txCoerced['songId'], 9223372036854775807);
    expect(txCoerced['albumId'], 10042);
    expect(txCoerced['songmid'], '00123');

    final txOverflow = SdkAggregation.coerceLegacyNumericIds(<String, Object?>{
      'songId': '9223372036854775808',
      'albumId': 'abc123',
    }, 'tx');
    expect(txOverflow['songId'], '9223372036854775808');
    expect(txOverflow['albumId'], 'abc123');

    final wyCoerced = SdkAggregation.coerceLegacyNumericIds(<String, Object?>{
      'songId': '12345',
      'albumId': '67890',
    }, 'wy');
    expect(wyCoerced['songId'], '12345');
    expect(wyCoerced['albumId'], 67890);

    final kwUnchanged = SdkAggregation.coerceLegacyNumericIds(<String, Object?>{
      'songId': '12345',
      'albumId': '67890',
    }, 'kw');
    expect(kwUnchanged['songId'], '12345');
    expect(kwUnchanged['albumId'], '67890');
  });

  test('user script header parsing, allowlist, and URL validation match spec', () {
    final paddedHeader = '${' ' * 4096}\n// @name IgnoredPast4096\n';
    final defaults = UserApiBridge.parseScriptHeader(paddedHeader, createdAtMs: 100);
    expect(defaults.name, '自定义音源');
    expect(defaults.version, '1.0.0');
    expect(defaults.id.startsWith('user_api_'), isTrue);
    expect(defaults.id.length, 'user_api_'.length + 12);

    const annotated = '''
/**
 * @name Test Source
 * @description Demo script
 * @version 2.3.4
 * @author Alice
 * @homepage https://example.com
 */
''';
    final a1 = UserApiBridge.parseScriptHeader(annotated, createdAtMs: 1);
    final a2 = UserApiBridge.parseScriptHeader(annotated, createdAtMs: 2);
    expect(a1.id, a2.id);
    final prefix = annotated.substring(0, annotated.length < 256 ? annotated.length : 256);
    final expectedId = 'user_api_${HostCrypto.md5Hex('Test Source:$prefix').substring(0, 12)}';
    expect(a1.id, expectedId);
    expect(a1.description, 'Demo script');
    expect(a1.version, '2.3.4');
    expect(a1.author, 'Alice');
    expect(a1.homepage, 'https://example.com');

    for (final src in const <String>['kw', 'kg', 'tx', 'wy', 'mg']) {
      expect(UserApiBridge.isAllowedSourceAction(src, 'musicUrl'), isTrue);
      expect(UserApiBridge.isAllowedSourceAction(src, 'lyric'), isFalse);
      expect(UserApiBridge.isAllowedSourceAction(src, 'pic'), isFalse);
    }
    expect(UserApiBridge.isAllowedSourceAction('local', 'musicUrl'), isTrue);
    expect(UserApiBridge.isAllowedSourceAction('local', 'lyric'), isTrue);
    expect(UserApiBridge.isAllowedSourceAction('local', 'pic'), isTrue);
    expect(UserApiBridge.isAllowedSourceAction('xm', 'musicUrl'), isFalse);

    final ok2048 = 'https://example.com/${'a' * (2048 - 'https://example.com/'.length)}';
    expect(ok2048.length, 2048);
    expect(UserApiBridge.isValidHttpUrl(ok2048), isTrue);
    expect(UserApiBridge.isValidHttpUrl('${ok2048}x'), isFalse);
    expect(UserApiBridge.isValidHttpUrl('ftp://example.com/a.mp3'), isFalse);
    expect(UserApiBridge.isValidHttpUrl('javascript:alert(1)'), isFalse);
  });

  test(
    'script_switch_discards_late_http_and_timer',
    () async {
      final lib = QjsLibrary.open(libraryPath: dllPath);
      final preload = File(
        p.join(Directory.current.path, 'assets', 'sdk', 'user-api-preload.js'),
      ).readAsStringSync();
      final http = _FakeScriptHttpClient();
      final bridge = UserApiBridge(
        httpClient: http,
        qjsLibrary: lib,
        preloadSource: preload,
      );
      addTearDown(bridge.dispose);

      const scriptASource = '''
// @name Script A
globalThis.__lateTimerFired = false;
lx.on(lx.EVENT_NAMES.request, ({ source, action }) => {
  return new Promise((resolve, reject) => {
    setTimeout(() => {
      globalThis.__lateTimerFired = true;
      reject(new Error('late timer should be discarded'));
    }, 40);
    lx.request('https://a.example.com/resolve', { method: 'get' }, (err, resp) => {
      if (err) return reject(err);
      resolve(resp.body.url);
    });
  });
});
lx.send(lx.EVENT_NAMES.inited, {
  sources: {
    kw: { type: 'music', actions: ['musicUrl'], qualitys: ['128k', '320k'] },
    local: { type: 'music', actions: ['musicUrl', 'lyric', 'pic'], qualitys: ['128k'] },
  },
});
''';

      const scriptBSource = '''
// @name Script B
lx.on(lx.EVENT_NAMES.request, ({ source, action }) => {
  if (action === 'lyric') {
    return Promise.resolve({ lyric: '[00:00.00]Hello B' });
  }
  return new Promise((resolve, reject) => {
    lx.request('https://b.example.com/resolve', { method: 'get' }, (err, resp) => {
      if (err) return reject(err);
      resolve(resp.body.url);
    });
  });
});
lx.send(lx.EVENT_NAMES.inited, {
  sources: {
    kw: { type: 'music', actions: ['musicUrl', 'lyric'], qualitys: ['128k'] },
    local: { type: 'music', actions: ['musicUrl', 'lyric', 'pic'], qualitys: ['128k'] },
  },
});
''';

      final scriptA = UserApiBridge.parseScriptHeader(scriptASource);
      final scriptB = UserApiBridge.parseScriptHeader(scriptBSource);

      await bridge.activate(scriptA);
      final statusA = await bridge.awaitInitialized();
      expect(statusA.initialized, isTrue);

      const trackKw = MusicInfo(
        id: 'kw_1',
        name: 'Song',
        source: MusicSources.kw,
        meta: MusicMeta(songId: '1'),
      );

      final pendingUrlA = bridge.getMusicUrl(trackKw, '128k');
      final errA = expectLater(pendingUrlA, throwsA(isA<UserApiException>()));

      // Wait for Script A's HTTP call to reach the fake client.
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(http.calls.length, 1);
      final callA = http.calls.first;

      // Switch to Script B while Script A's HTTP and timer are still pending.
      await bridge.activate(scriptB);
      final statusB = await bridge.awaitInitialized();
      expect(statusB.initialized, isTrue);
      expect(statusB.activeScriptId, scriptB.id);
      await errA;

      expect(http.cancelledIds, contains(callA.request.reqId));
      // Online sources must never allow 'lyric' even if the script claims it.
      expect(bridge.supportsAction('kw', 'musicUrl'), isTrue);
      expect(bridge.supportsAction('kw', 'lyric'), isFalse);
      expect(bridge.supportsAction('local', 'lyric'), isTrue);

      // Deliver Script A's late HTTP response AND wait past Script A's 40ms timer.
      callA.completer.complete(
        ScriptHttpReply(
          statusCode: 200,
          statusMessage: 'OK',
          url: callA.request.url,
          ok: true,
          headers: const <String, String>{},
          bodyText: jsonEncode(<String, Object?>{'url': 'https://a.example.com/late.mp3'}),
          bodyBytes: Uint8List(0),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 65));

      // Script B must remain completely unaffected and resolve its own request.
      final pendingUrlB = bridge.getMusicUrl(trackKw, '128k');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(http.calls.length, 2);
      final callB = http.calls[1];
      callB.completer.complete(
        ScriptHttpReply(
          statusCode: 200,
          statusMessage: 'OK',
          url: callB.request.url,
          ok: true,
          headers: const <String, String>{},
          bodyText: jsonEncode(<String, Object?>{'url': 'https://b.example.com/ok.mp3'}),
          bodyBytes: Uint8List(0),
        ),
      );
      expect(await pendingUrlB, 'https://b.example.com/ok.mp3');

      const localTrack = MusicInfo(
        id: 'local_1',
        name: 'Local Song',
        source: MusicSources.local,
        meta: MusicMeta(songId: 'C:/music/a.flac', filePath: 'C:/music/a.flac', ext: 'flac'),
      );
      final lyric = await bridge.getLyricOverride(localTrack);
      expect(lyric?.lyric, '[00:00.00]Hello B');

      await bridge.unload();
      expect(bridge.status.value, UserSourceStatus.idle);
    },
    skip: dllPath == null ? 'Build windows debug/release first to produce irisonic_qjs.dll' : false,
  );

  test(
    'UserApiBridge utils crypto/buffer and ScriptHost bounded timer & resetGeneration work',
    () async {
      final lib = QjsLibrary.open(libraryPath: dllPath);
      final http = _FakeScriptHttpClient();
      final host = ScriptHost(library: lib, httpClient: http);
      addTearDown(host.dispose);

      var timerFired = false;
      for (var i = 0; i < ScriptHost.maxTimers; i++) {
        host.scheduleTimer('t_$i', 50, () => timerFired = true);
      }
      expect(() => host.scheduleTimer('t_overflow', 50, () {}), throwsStateError);
      expect(host.resetGeneration(), 1);
      expect(host.activeTimerCount, 0);
      await Future<void>.delayed(const Duration(milliseconds: 70));
      expect(timerFired, isFalse);

      final preload = File(
        p.join(Directory.current.path, 'assets', 'sdk', 'user-api-preload.js'),
      ).readAsStringSync();
      final bridge = UserApiBridge(httpClient: http, qjsLibrary: lib, preloadSource: preload);
      addTearDown(bridge.dispose);

      const utilScript = '''
// @name Crypto Check
lx.on(lx.EVENT_NAMES.request, async () => {
  const md5 = lx.utils.crypto.md5('hello world');
  const b64 = lx.utils.buffer.bufToString(lx.utils.buffer.from('hi', 'utf8'), 'base64');
  const aes = lx.utils.crypto.aesEncrypt('secret', 'aes-128-cbc', '1234567890123456', '1234567890123456');
  const hex = lx.utils.buffer.bufToString(aes, 'hex');
  return 'https://cdn.example.com/' + md5 + '/' + b64 + '/' + hex;
});
lx.send(lx.EVENT_NAMES.inited, { sources: { kw: { type: 'music', actions: ['musicUrl'], qualitys: ['128k'] } } });
''';
      await bridge.activate(UserApiBridge.parseScriptHeader(utilScript));
      expect((await bridge.awaitInitialized()).initialized, isTrue);
      const track = MusicInfo(id: 'kw_1', name: 'A', source: MusicSources.kw, meta: MusicMeta(songId: '1'));
      final url = await bridge.getMusicUrl(track, '128k');
      expect(url, startsWith('https://cdn.example.com/${HostCrypto.md5Hex('hello world')}/aGk=/'));
    },
    skip: dllPath == null ? 'Build windows debug/release first to produce irisonic_qjs.dll' : false,
  );

  test(
    'music-sdk-bundle.js boots, completes init({}), and coerces tx toOldMusicInfo IDs',
    () async {
      final lib = QjsLibrary.open(libraryPath: dllPath);
      final bundle = File(
        p.join(Directory.current.path, 'assets', 'sdk', 'music-sdk-bundle.js'),
      ).readAsStringSync();
      final http = _FakeScriptHttpClient();
      final sdk = SdkBridge(
        httpClient: http,
        qjsLibrary: lib,
        bundleSource: bundle,
      );
      addTearDown(sdk.dispose);

      await sdk.ensureInitialized();
      final initRes = await sdk.dispatch('init');
      expect(initRes['ok'], isTrue);

      const txTrack = MusicInfo(
        id: 'tx_001abc',
        name: 'Test Track',
        singer: 'Singer',
        source: MusicSources.tx,
        interval: '03:20',
        meta: MusicMeta(
          songId: '001abc',
          id: '456789012',
          albumId: '987654',
          albumName: 'Album',
          strMediaMid: '001media',
          albumMid: '002album',
        ),
      );
      final oldInfo = await sdk.toOldMusicInfo(txTrack);
      expect(oldInfo['songId'], 456789012);
      expect(oldInfo['albumId'], 987654);
      expect(oldInfo['songmid'], '001abc');
    },
    skip: dllPath == null ? 'Build windows debug/release first to produce irisonic_qjs.dll' : false,
  );
}
