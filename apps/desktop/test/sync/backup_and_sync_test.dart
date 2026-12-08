// dart format width=110
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/core/backup/lxmc_codec.dart';
import 'package:irisonic_desktop/core/model/music_info.dart';
import 'package:irisonic_desktop/core/sdk/host_crypto.dart';
import 'package:irisonic_desktop/core/sync/lx_sync_client.dart';
import 'package:irisonic_desktop/core/sync/lx_sync_protocol.dart';

const _track = {'name': '曲😀', 'singer': '歌手', 'source': 'wy'};
const _userList = {
  'id': 'mix',
  'name': '收藏歌单',
  'source': 'wy',
  'sourceListId': 42,
  'locationUpdateTime': 12345,
  'list': [_track],
};
const _hello = 'Hello~::^-^::~v4~';
const _serverId = 'OjppZDo6desktop-test';
const _clientId = 'client+/ =';
const _key = 'AAECAwQFBgcICQoLDA0ODw==';
const _device = 'Windows Test';
const _code = '654321';

Uint8List _bytes(Object? json) => utf8.encode(jsonEncode(json));

String _compressed(String text) => 'cg_${base64Encode(gzip.encode(utf8.encode(text)))}';

void main() {
  _backupTypeTests();
  _backupTrackTests();
  _protocolTests();
  _connectionTests();
  _syncRpcTests();
}

void _backupTypeTests() {
  final songs = [_track];
  final userLists = [_userList];
  final listsWithTemp = [
    ...userLists,
    {..._userList, 'id': 'temp'},
  ];
  final legacy = {
    'defaultList': songs,
    'loveList': {..._userList, 'id': 'custom-id'},
    'userList': listsWithTemp,
  };
  final rulesObject = {'rules': 'bad'};
  final artistRule = {'singer': 'Artist'};
  final ruleItems = ['bad', artistRule, ' '];
  final cases = <String, (Map<String, Object?>, List<String>, String?)>{
    'playList_v2': ({'data': userLists}, ['mix'], null),
    'playList': ({'data': listsWithTemp}, ['mix'], null),
    'allData_v2': ({'playList': userLists, 'dislikeInfo': rulesObject}, ['mix'], 'bad'),
    'allData': ({'playList': legacy, 'dislikeInfo': ruleItems}, ['default', 'love', 'mix'], 'bad\n@Artist'),
    'playListPart': ({'data': _userList}, ['mix'], null),
    'playListPart_v2': ({'data': _userList}, ['mix'], null),
    'defautlList': ({'data': songs}, ['default'], null),
    'defaultList': ({'data': _userList}, ['default'], null),
    'loveList': ({'data': _userList}, ['love'], null),
    'dislikeList': ({'data': ' ', 'dislikeInfo': 'bad'}, [], 'bad'),
  };
  for (final MapEntry(key: type, value: (data, ids, rules)) in cases.entries) {
    test('decodes $type', () {
      final parsed = decodeBackup(_bytes({'type': type, ...data}));
      expect(parsed.type, type);
      expect(parsed.playlists.map((list) => list.id), ids);
      expect(parsed.dislikeRules, rules);
      for (final playlist in parsed.playlists) {
        expect(playlist.tracks.single.name, '曲😀');
      }
    });
  }
  test('unwraps one string, recognizes BOM and preserves playlist metadata', () {
    final data = jsonEncode({'type': 'playListPart', 'data': _userList});
    final parsed = decodeBackup(utf8.encode('﻿ \n${jsonEncode(data)}\r\n'));
    final playlist = parsed.playlists.single;
    expect(playlist.name, '收藏歌单');
    expect(playlist.source, 'wy');
    expect(playlist.sourceListId, '42');
    expect(playlist.locationUpdateTime, 12345);
    expect(() => decodeBackup(_bytes(jsonEncode(data))), throwsFormatException);
    expect(() => decodeBackup(utf8.encode('﻿﻿$data')), throwsFormatException);
  });
  test('rejects a raw or inflated backup larger than 32 MiB', () {
    final payload = _bytes({'type': 'defaultList', 'data': []});
    final oversized = Uint8List(32 * 1024 * 1024 + 1)
      ..fillRange(0, 32 * 1024 * 1024 + 1, 0x20)
      ..setRange(0, payload.length, payload);
    final limitMessage = isA<FormatException>().having(
      (error) => error.message,
      'reason',
      contains('exceeds'),
    );
    expect(() => decodeBackup(oversized), throwsA(limitMessage));
    final compressed = Uint8List.fromList(gzip.encode(oversized));
    expect(() => decodeBackup(compressed), throwsA(limitMessage));
  });
}

void _backupTrackTests() {
  test('derives Android V1/V2 IDs using UTF-16 and unsigned hex', () {
    expect(parseFlexibleTrack(_track)?.id, 'wy_f76db929');
    expect(parseFlexibleTrack({..._track, 'songId': 7})?.id, 'wy_7');
    expect(parseFlexibleTrack({..._track, 'source': 'kg', 'songmid': 8, 'hash': 'abc'})?.id, '8_abc');
    expect(
      parseFlexibleTrack({
        ..._track,
        'source': 'kg',
        'meta': {'songId': 8, 'hash': 'abc'},
      })?.id,
      '8_abc',
    );
    expect(parseFlexibleTrack({..._track, 'id': 'explicit', 'songId': 7})?.id, 'explicit');
    expect(parseFlexibleTrack({'id': 'no-name'}), isNull);
  });
  test('merges legacy quality representations in first-seen order', () {
    final track = parseFlexibleTrack({
      ..._track,
      'types': [
        {'type': '320k'},
        {'type': 'flac32bit', 'size': '20 MB'},
      ],
      '_types': {
        'flac32bit': {'hash': 'abc'},
        '320k': {'size': '5 MB'},
        '128k': {'size': '2 MB'},
      },
    });
    expect(track?.meta.qualitys, const [
      QualityItem(type: '320k', size: '5 MB'),
      QualityItem(type: 'flac24bit', size: '20 MB', hash: 'abc'),
      QualityItem(type: '128k', size: '2 MB'),
    ]);
    expect(track?.meta.qualityMap['flac24bit']?['hash'], 'abc');
  });
  for (final gzip in [false, true]) {
    test('round-trips v2 playlist export with gzip=$gzip', () {
      final user = decodeBackup(_bytes({'type': 'playListPart', 'data': _userList})).playlists.single;
      final snapshot = BackupPlaylistSnapshot(
        defaultList: user.tracks,
        userList: [
          user,
          const ParsedPlaylist(id: 'temp', name: 'Temp'),
        ],
      );
      final bytes = encodePlaylistBackup(snapshot, gzip: gzip);
      expect(bytes.first, gzip ? 0x1f : 0x7b);
      final decoded = decodeBackup(bytes);
      expect(decoded.type, 'playList_v2');
      expect(decoded.playlists.map((list) => list.id), ['default', 'love', 'mix']);
      expect(decoded.playlists.last.tracks, user.tracks);
      expect(decoded.playlists.last.locationUpdateTime, 12345);
    });
  }
}

void _protocolTests() {
  test('normalizes self-hosted endpoints without dropping the path', () {
    expect(normalizeSyncEndpoint(' example.org:8080/lx/// ').toString(), 'https://example.org:8080/lx');
    expect(normalizeSyncEndpoint('ws://localhost:8080/lx/').toString(), 'http://localhost:8080/lx');
    expect(normalizeSyncEndpoint('wss://example.org/lx/').toString(), 'https://example.org/lx');
    expect(() => normalizeSyncEndpoint('ftp://example.org'), throwsFormatException);
  });
  test('hashes compact snapshots in canonical order, retaining explicit nulls', () {
    expect(
      canonicalSnapshotMd5({
        'userList': [
          {'source': null},
        ],
        'loveList': [],
        'defaultList': [],
      }),
      'a8b68ecdc416262c19bbe4d44df1d271',
    );
  });
  test('compresses only above 1024 UTF-16 code units', () {
    final plain = jsonEncode('😀' * 511);
    expect(encodeSyncFrame(plain), plain);
    final long = jsonEncode('😀' * 512);
    final frame = encodeSyncFrame(long);
    expect(frame, startsWith('cg_'));
    expect(decodeSyncFrame(frame), long);
    expect(() => decodeSyncFrame('cg_!!'), throwsA(isA<SyncFrameException>()));
  });
}

void _connectionTests() {
  test('pairs with RSA, authenticates by stored key, and stops on 1000', () async {
    final peer = await _Peer.start();
    final credentials = _Credentials();
    final client = _client(peer, credentials: credentials);
    await client.connect(peer.url, pairingCode: ' $_code ');
    final first = await peer.nextSocket();
    expect(credentials.saved[(peer.url, _serverId)]?.key, _key);
    await client.disconnect();
    await first.closed;
    await client.connect(peer.url);
    final second = await peer.nextSocket();
    expect(peer.authRequests, ['pair', 'stored']);
    await second.socket.close(1000);
    await _pastRetry();
    expect(peer.connections, 2);
  });
  test('clears a stale stored key on terminal auth failure', () async {
    final peer = await _Peer.start(rejectStored: true);
    final credentials = _Credentials()
      ..saved[(peer.url, _serverId)] = const SyncCredential(clientId: _clientId, key: _key);
    final client = _client(peer, credentials: credentials);
    await client.connect(peer.url);
    expect(client.phase, SyncPhase.error);
    expect(credentials.saved, isEmpty);
    await _pastRetry();
    expect(peer.authRequests, ['stored']);
  });
  test('stops after a 4xx on WebSocket upgrade', () async {
    final peer = await _Peer.start(socketStatus: 403);
    final client = _client(peer);
    await client.connect(peer.url);
    expect(client.phase, SyncPhase.error);
    await _pastRetry();
    expect(peer.connections, 1);
  });
  test('text ping extends the watchdog without replying with pong', () async {
    final peer = await _Peer.start();
    final client = _client(peer, heartbeat: const Duration(milliseconds: 350));
    await client.connect(peer.url);
    final ws = await peer.nextSocket();
    final elapsed = Stopwatch()..start();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    ws.socket.add('ping');
    await ws.closed.timeout(const Duration(seconds: 2));
    expect(elapsed.elapsedMilliseconds, greaterThanOrEqualTo(500));
    expect(ws.messages, isEmpty);
  });
  test('closes with 4100 for oversized compressed frames and stops retrying', () async {
    final peer = await _Peer.start();
    final client = _client(peer);
    await client.connect(peer.url);
    final ws = await peer.nextSocket();
    ws.socket.add(_compressed(' ' * (16 * 1024 * 1024 + 1)));
    await ws.closed.timeout(const Duration(seconds: 5));
    expect(ws.socket.closeCode, 4100);
    expect(client.phase, SyncPhase.error);
    await _pastRetry();
    expect(peer.connections, 1);
  });
}

void _syncRpcTests() {
  test('syncs compressed snapshots and gates incremental actions per feature', () async {
    final peer = await _Peer.start();
    final client = _client(peer);
    await client.connect(peer.url);
    final ws = await peer.nextSocket();
    expect(
      await ws.rpc('getEnabledFeatures', [
        'desktop',
        {'list': 1, 'dislike': 2, 'other': 1},
      ]),
      {
        'list': {'skipSnapshot': false},
      },
    );
    expect(await ws.rpc('onFeatureChanged'), isNull);
    for (final feature in ['list', 'dislike']) {
      expect(await ws.rpc('${feature}_sync_get_sync_mode'), 'merge_local_remote');
    }
    final snapshot = {
      'defaultList': [_track],
      'loveList': [],
      'userList': [
        {..._userList, 'name': '歌' * 1100},
      ],
    };
    ws.socket.add('{not JSON');
    await ws.rpcCompressed('list_sync_set_list_data', [snapshot]);
    final add = {
      'action': 'list_music_add',
      'data': {
        'id': 'default',
        'musicInfos': [
          {..._track, 'id': 'top'},
        ],
        'addMusicLocationType': 'top',
      },
    };
    const dislike = {
      'action': 'dislike_music_add',
      'data': [
        'a',
        {'singer': 'b'},
        'a',
      ],
    };
    await ws.rpc('dislike_sync_set_list_data', ['z\na']);
    await ws.rpc('onListSyncAction', [add]);
    await ws.rpc('onDislikeSyncAction', [dislike]);
    final gated = await ws.rpc('list_sync_get_list_data') as Map;
    expect(_ids(gated['defaultList'] as List), ['wy_f76db929']);
    expect(await ws.rpc('dislike_sync_get_list_data'), 'z\na');
    await ws.rpc('list_sync_finished');
    await ws.rpc('onListSyncAction', [add]);
    expect(await ws.rpc('dislike_sync_get_list_data'), 'z\na');
    await ws.rpc('dislike_sync_finished');
    await ws.rpc('onDislikeSyncAction', [dislike]);
    final applied = await ws.rpc('list_sync_get_list_data') as Map;
    expect(_ids(applied['defaultList'] as List), ['top', 'wy_f76db929']);
    expect(ws.messages.last, startsWith('cg_'));
    expect(await ws.rpc('list_sync_get_md5'), HostCrypto.md5Hex(jsonEncode(applied)));
    expect(await ws.rpc('dislike_sync_get_list_data'), 'z\na\n@b');
    expect(await ws.rpc('dislike_sync_get_md5'), HostCrypto.md5Hex('z\na\n@b'));
    await ws.rpc('finished');
    expect(client.phase, SyncPhase.synced);
  });
}

Iterable<Object?> _ids(List tracks) => tracks.map((track) => (track as Map)['id']);

Future<void> _pastRetry() => Future<void>.delayed(const Duration(milliseconds: 2100));

LxSyncClient _client(
  _Peer peer, {
  _Credentials? credentials,
  Duration heartbeat = const Duration(seconds: 31),
}) {
  final store =
      credentials ??
      (_Credentials()..saved[(peer.url, _serverId)] = const SyncCredential(clientId: _clientId, key: _key));
  final client = LxSyncClient(
    library: _Library(),
    credentials: store,
    deviceName: _device,
    heartbeatTimeout: heartbeat,
  );
  addTearDown(client.dispose);
  return client;
}

class _Library implements SyncLibraryPort {
  var playlists = const BackupPlaylistSnapshot();
  var rules = '';

  @override
  Future<BackupPlaylistSnapshot> readPlaylists() async => playlists;
  @override
  Future<String> readDislikeRules() async => rules;
  @override
  Future<void> updatePlaylists(BackupPlaylistSnapshot Function(BackupPlaylistSnapshot) update) async =>
      playlists = update(playlists);
  @override
  Future<void> updateDislikeRules(String Function(String) update) async => rules = update(rules);
}

class _Credentials implements SyncCredentialPort {
  final saved = <(String, String), SyncCredential>{};
  @override
  Future<SyncCredential?> load(String baseUrl, String serverId) async => saved[(baseUrl, serverId)];
  @override
  Future<void> save(String baseUrl, String serverId, SyncCredential credential) async =>
      saved[(baseUrl, serverId)] = credential;
  @override
  Future<void> clear(String baseUrl, String serverId) async => saved.remove((baseUrl, serverId));
}

class _Peer {
  _Peer(this.server, this.rejectStored, this.socketStatus);

  final HttpServer server;
  final bool rejectStored;
  final int? socketStatus;
  final sockets = StreamController<_PeerSocket>();
  late final socketEvents = StreamIterator(sockets.stream);
  final authRequests = <String>[];
  int connections = 0;

  String get url => 'http://127.0.0.1:${server.port}/lx';

  static Future<_Peer> start({bool rejectStored = false, int? socketStatus}) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final peer = _Peer(server, rejectStored, socketStatus);
    server.listen(peer._request);
    addTearDown(() async {
      await server.close(force: true);
      await peer.socketEvents.cancel();
      // HTTP rejection tests never start the socket iterator.
      unawaited(peer.sockets.close());
    });
    return peer;
  }

  Future<_PeerSocket> nextSocket() async {
    expect(await socketEvents.moveNext().timeout(const Duration(seconds: 5)), isTrue);
    return socketEvents.current;
  }

  Future<void> _request(HttpRequest request) async {
    if (request.uri.path == '/lx/socket') {
      connections++;
      if (socketStatus != null) {
        await (request.response..statusCode = socketStatus!).close();
        return;
      }
      final query = request.uri.queryParameters;
      expect(query['i'], _clientId);
      expect(HostCrypto.aesDecryptUtf8(query['t']!, _key), 'lx-music connect');
      expect(request.headers.value('i'), isNull);
      expect(request.headers.value('t'), isNull);
      sockets.add(_PeerSocket(await WebSocketTransformer.upgrade(request)));
      return;
    }
    switch (request.uri.path) {
      case '/lx/hello':
        request.response.write(_hello);
      case '/lx/id':
        request.response.write(_serverId);
      case '/lx/ah':
        _authenticate(request);
      default:
        request.response.statusCode = 404;
    }
    await request.response.close();
  }

  void _authenticate(HttpRequest request) {
    final id = request.headers.value('i');
    final message = request.headers.value('m')!;
    if (id != null) {
      authRequests.add('stored');
      expect(id, _clientId);
      expect(HostCrypto.aesDecryptUtf8(message, _key), 'lx-music auth::$_device');
      if (rejectStored) {
        request.response.statusCode = 401;
      } else {
        request.response.write(HostCrypto.aesEncryptUtf8(_hello, _key));
      }
      return;
    }
    authRequests.add('pair');
    final aes = HostCrypto.utf8ToBase64(HostCrypto.md5Hex(_code).substring(0, 16));
    final parts = HostCrypto.aesDecryptUtf8(message, aes).split('\n');
    expect(parts, hasLength(4));
    expect(parts[0], 'lx-music auth::');
    expect(parts[2], _device);
    expect(parts[3], 'lx_music_mobile');
    final payload = base64Encode(_bytes({'clientId': _clientId, 'key': _key, 'serverName': 'Self-hosted'}));
    request.response.write(
      HostCrypto.rsaEncrypt(data: utf8.encode(payload), pemPublicKey: parts[1], oaepSha1: true),
    );
  }
}

class _PeerSocket {
  _PeerSocket(this.socket) {
    socket.listen(_receive, onDone: _closed.complete);
  }

  final WebSocket socket;
  final _closed = Completer<void>();
  final messages = <String>[];
  final _pending = <String, Completer<Object?>>{};
  var _requestId = 0;

  Future<void> get closed => _closed.future;

  Future<Object?> rpc(String method, [List<Object?> args = const []]) => _rpc(method, args, false);

  Future<Object?> rpcCompressed(String method, List<Object?> args) => _rpc(method, args, true);

  Future<Object?> _rpc(String method, List<Object?> args, bool compressed) async {
    final id = '${++_requestId}';
    final result = _pending[id] = Completer<Object?>();
    final body = jsonEncode({
      'name': id,
      'path': [method],
      'data': args,
    });
    socket.add(compressed ? _compressed(body) : body);
    return result.future.timeout(const Duration(seconds: 5));
  }

  void _receive(dynamic message) {
    if (message is! String) return;
    messages.add(message);
    if (message == 'pong') return;
    final json = message.startsWith('cg_')
        ? utf8.decode(gzip.decode(base64Decode(message.substring(3))))
        : message;
    final response = jsonDecode(json) as Map;
    expect(response['error'], isNull);
    expect(response.containsKey('data'), isTrue);
    _pending.remove(response['name'])?.complete(response['data']);
  }
}
