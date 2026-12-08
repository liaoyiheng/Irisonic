import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/core/download/download_manager.dart';
import 'package:irisonic_desktop/core/model/audio_effect_models.dart';
import 'package:irisonic_desktop/core/model/catalog_models.dart';
import 'package:irisonic_desktop/core/model/music_info.dart';
import 'package:irisonic_desktop/core/storage/app_database.dart';
import 'package:irisonic_desktop/core/storage/dpapi_credential_store.dart';
import 'package:irisonic_desktop/core/storage/library_repository.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

const a = MusicInfo(id: 'wy_a', name: 'First');
const b = MusicInfo(id: 'kw_b', name: 'Second', source: MusicSources.kw);
const c = MusicInfo(id: 'wy_c', name: 'Third');
const _endpoint = 'https://example.test/music';
const _uri = 'https://example.test/audio';
const _job = DownloadJobRecord(id: 'one', track: a, quality: AudioQuality.flac);

Future<Directory> _tempDir() async {
  final dir = await Directory.systemTemp.createTemp('irisonic-storage-');
  addTearDown(() => dir.delete(recursive: true));
  return dir;
}

void main() {
  _databaseTests();
  _libraryTests();
  _playbackTests();
  _metadataTests();
  _credentialTests();
  _downloadTests();
}

void _databaseTests() {
  test('file-backed V1 reopens in WAL with required tables and indexes', () async {
    final dir = await _tempDir();
    final path = p.join(dir.path, 'library.sqlite');
    AppDatabase.open(path).dispose();
    final db = AppDatabase.open(path);
    addTearDown(db.dispose);
    expect(db.select('PRAGMA user_version').single.values.single, 1);
    expect(db.select('PRAGMA journal_mode').single.values.single, 'wal');
    expect(db.select('PRAGMA synchronous').single.values.single, 1);
    expect(db.select('PRAGMA busy_timeout').single.values.single, 5000);
    expect(db.select('PRAGMA foreign_keys').single.values.single, 1);
    final schema = db.select('SELECT name FROM sqlite_schema');
    expect(
      schema.map((row) => row['name']),
      containsAll([
        'tracks',
        'playlists',
        'playlist_tracks',
        'folders',
        'folder_items',
        'pins',
        'history',
        'queue_state',
        'queue_entries',
        'download_jobs',
        'track_eq',
        'custom_lyrics',
        'user_scripts',
        'settings',
        'kv_cache',
        'dislike_rules',
      ]),
    );
    for (final table in ['playlist_tracks', 'history', 'kv_cache']) {
      expect(
        db.select('PRAGMA index_list($table)'),
        contains(predicate<Row>((row) => row['origin'] == 'c')),
      );
    }
    expect(
      () => db.execute('INSERT INTO folder_items VALUES (?, ?, 0)', ['missing', 'default']),
      throwsA(isA<SqliteException>()),
    );
    expect(LibraryRepository(db).listPlaylists().map((entry) => entry.id), ['default', 'love']);
  });

  test('a nested failure rolls back its writes and preserves the outer write', () {
    final db = AppDatabase.open(':memory:');
    addTearDown(db.dispose);
    final repo = LibraryRepository(db);
    db.runInTransaction(() {
      repo.createPlaylist('outer', 'Outer');
      expect(
        () => db.runInTransaction(() {
          repo.createPlaylist('inner', 'Inner');
          throw StateError('abort');
        }),
        throwsStateError,
      );
    });
    expect(repo.listPlaylists().map((entry) => entry.id), ['default', 'love', 'outer']);
  });
}

void _libraryTests() {
  late LibraryRepository repo;
  setUp(() => repo = _repository());

  test('playlist ordering, duplicate suppression, and edits persist', () {
    repo.createPlaylist('one', 'First', source: 'wy', sourceListId: 'remote');
    repo.createPlaylist('two', 'Second');
    repo.renamePlaylist('one', 'Renamed');
    final playlists = repo.listPlaylists();
    expect(playlists.map((entry) => entry.id), ['default', 'love', 'one', 'two']);
    expect(playlists[2].name, 'Renamed');
    expect(playlists[2].sourceListId, 'remote');
    repo.addPlaylistTracks('one', [a, a, b]);
    repo.addPlaylistTracks('one', [b, c], addToTop: true);
    expect(repo.listPlaylistTracks('one'), [c, a, b]);
    expect(repo.getTrack(b.id), b);
    repo.movePlaylistTrack('one', b.id, 0);
    repo.removePlaylistTrack('one', c.id);
    expect(repo.listPlaylistTracks('one'), [b, a]);
    repo.overwritePlaylistTracks('one', [a, b, a]);
    expect(repo.listPlaylistTracks('one'), [a, b]);
  });

  test('reserved playlists cannot be redefined or moved into a folder', () {
    repo.createFolder('folder', 'Folder');
    for (final id in ['default', 'love', 'temp']) {
      expect(() => repo.createPlaylist(id, id), throwsArgumentError);
      expect(() => repo.renamePlaylist(id, id), throwsArgumentError);
      expect(() => repo.deletePlaylist(id), throwsArgumentError);
      expect(() => repo.movePlaylistToFolder(id, 'folder'), throwsArgumentError);
    }
    expect(repo.toggleFavorite(a), isTrue);
    expect(repo.listPlaylistTracks('love'), [a]);
    expect(repo.toggleFavorite(a), isFalse);
    expect(repo.listPlaylistTracks('love'), isEmpty);
  });

  test('folder reassignment is atomic and deleting a folder keeps playlists', () {
    repo.createPlaylist('one', 'One');
    repo.createFolder('first', 'First');
    repo.createFolder('second', 'Second');
    repo.movePlaylistToFolder('one', 'first');
    expect(() => repo.movePlaylistToFolder('one', 'missing'), throwsStateError);
    expect(repo.listFolders().first.playlistIds, ['one']);
    repo.renameFolder('second', 'Renamed');
    repo.movePlaylistToFolder('one', 'second');
    final folders = repo.listFolders();
    expect(folders.first.playlistIds, isEmpty);
    expect(folders.last.name, 'Renamed');
    expect(folders.last.playlistIds, ['one']);
    repo.movePlaylistToFolder('one', null);
    expect(repo.listFolders().last.playlistIds, isEmpty);
    repo.movePlaylistToFolder('one', 'second');
    repo.deleteFolder('second');
    expect(repo.listPlaylists().last.id, 'one');
  });

  test('pins cap at six, support updates at capacity, and prune deleted targets', () {
    repo.createPlaylist('one', 'One');
    repo.createFolder('folder', 'Folder');
    repo.movePlaylistToFolder('one', 'folder');
    repo.upsertPin(const LibraryPin(id: 'local', title: 'One', targetId: 'one'));
    for (var i = 1; i <= 5; i++) {
      repo.upsertPin(
        LibraryPin(id: '$i', title: 'Pin $i', targetId: 'one', type: LibraryPinType.onlinePlaylist),
      );
    }
    const chart = LibraryPin(
      id: 'chart',
      title: 'Chart',
      targetId: 'chart',
      type: LibraryPinType.leaderboard,
      tapAction: PinTapAction.shuffle,
    );
    expect(() => repo.upsertPin(chart), throwsStateError);
    repo.upsertPin(
      const LibraryPin(
        id: '5',
        title: 'Updated',
        targetId: 'online',
        type: LibraryPinType.onlinePlaylist,
        tapAction: PinTapAction.play,
      ),
    );
    expect(() => repo.reorderPins(['5', '5']), throwsArgumentError);
    repo.reorderPins(['5', '4', '3', '2', '1', 'local']);
    expect(repo.listPins().first.title, 'Updated');
    expect(repo.listPins().first.tapAction, PinTapAction.play);
    repo.deletePlaylist('one');
    expect(repo.listFolders().single.playlistIds, isEmpty);
    expect(repo.listPins().map((entry) => entry.id), ['5', '4', '3', '2', '1']);
    repo.upsertPin(chart);
    expect(repo.listPins().last.tapAction, PinTapAction.shuffle);
    repo.removePin('chart');
    expect(repo.listPins(), hasLength(5));
  });
}

void _playbackTests() {
  test('history suppresses a repeated play checkpoint and retains the newest entries', () {
    final repo = _repository(historyLimit: 2);
    repo.recordPlay(a, playedAt: DateTime.utc(2026, 1, 1));
    repo.recordPlay(a, playedAt: DateTime.utc(2026, 1, 2));
    expect(repo.listHistory(), hasLength(1));
    repo.recordPlay(b, playedAt: DateTime.utc(2026, 1, 3));
    repo.recordPlay(c, playedAt: DateTime.utc(2026, 1, 4));
    expect(repo.listHistory().map((entry) => entry.track), [c, b]);
    repo.clearHistory();
    expect(repo.listHistory(), isEmpty);
  });

  test('queue restores order, duplicate tracks and active entry across reopen', () async {
    final dir = await _tempDir();
    final path = p.join(dir.path, 'library.sqlite');
    final writer = AppDatabase.open(path);
    try {
      final repo = LibraryRepository(writer);
      expect(repo.loadQueue(), isNull);
      const queue = PersistedQueue(
        entries: [
          PersistedQueueEntry(entryId: 22, track: a),
          PersistedQueueEntry(entryId: 11, track: a),
        ],
        activeEntryId: 11,
        positionMs: 400,
        mode: PlayMode.singleStop,
        context: {'kind': 'playlist', 'streamUrl': _uri},
      );
      repo.saveQueue(queue);
      expect(
        () => repo.saveQueue(
          const PersistedQueue(entries: [PersistedQueueEntry(entryId: 2, track: b)], activeEntryId: 11),
        ),
        throwsArgumentError,
      );
    } finally {
      writer.dispose();
    }
    final reader = AppDatabase.open(path);
    addTearDown(reader.dispose);
    final result = LibraryRepository(reader).loadQueue()!;
    expect(result.entries.map((entry) => entry.entryId), [22, 11]);
    expect(result.entries.map((entry) => entry.track), [a, a]);
    expect(result.activeEntryId, 11);
    expect(result.positionMs, 400);
    expect(result.mode, PlayMode.singleStop);
    expect(result.context, {'kind': 'playlist'});
  });
}

void _metadataTests() {
  test('explicit EQ bypass is distinct from inheriting the global EQ', () {
    final repo = _repository();
    expect(repo.getTrackEq(a.id), isNull);
    repo.setTrackEq(a.id, const AudioEffectSettings(enabled: false, preampDb: 2));
    final eq = repo.getTrackEq(a.id)!;
    expect(eq.enabled, isFalse);
    expect(eq.preampDb, 2);
    repo.setTrackEq(a.id, null);
    expect(repo.getTrackEq(a.id), isNull);
  });

  test('custom lyrics round trip and can revert to provider lyrics', () {
    final repo = _repository();
    repo.setCustomLyrics(a.id, const LyricData(lyric: '[00:00.00]Lyric', tlyric: 'Translation'));
    expect(repo.getCustomLyrics(a.id)?.tlyric, 'Translation');
    repo.setCustomLyrics(a.id, null);
    expect(repo.getCustomLyrics(a.id), isNull);
  });

  test('active script selection only references persisted scripts', () {
    final repo = _repository();
    const script = UserScriptRecord(
      id: 'script',
      metadata: {'name': 'Custom'},
      script: 'const x = 1;',
      contentHash: 'hash',
      createdAt: 123,
    );
    repo.upsertUserScript(script, activate: true);
    expect(repo.listUserScripts().single.script, script.script);
    expect(repo.listUserScripts().single.metadata, {'name': 'Custom'});
    expect(repo.activeScriptId, 'script');
    expect(() => repo.setActiveScript('unknown'), throwsStateError);
    expect(() => repo.putSetting('activeScriptId', 'unknown'), throwsArgumentError);
    expect(repo.activeScriptId, 'script');
    repo.deleteUserScript('script');
    expect(repo.listUserScripts(), isEmpty);
    expect(repo.activeScriptId, isNull);
  });

  test('settings round trip and reject normalized and nested secret keys', () {
    final repo = _repository();
    repo.putSetting('theme', 'dark', version: 2);
    expect(repo.getSetting<String>('theme'), 'dark');
    for (final key in ['syncAuthKey', 'access_token', 'provider.password', 'api-key']) {
      expect(() => repo.putSetting(key, 'secret'), throwsArgumentError);
    }
    expect(
      () => repo.putSetting('profile', {
        'entries': [
          {'refreshToken': 'secret'},
        ],
      }),
      throwsArgumentError,
    );
    expect(repo.getSetting<Object>('profile'), isNull);
  });

  test('cache expires at its deadline and dislike rules preserve ordered uniqueness', () {
    var now = DateTime.utc(2026);
    final repo = _repository(clock: () => now);
    repo.putCache('page', {'page': 2}, ttl: const Duration(seconds: 5));
    expect(repo.getCache<Map<String, Object?>>('page'), {'page': 2});
    now = now.add(const Duration(seconds: 5));
    expect(repo.getCache<Object>('page'), isNull);
    expect(repo.purgeExpiredCache(), 1);
    repo.setDislikeRules(['A', 'B', 'A']);
    repo.addDislikeRules(['B', 'C']);
    expect(repo.getDislikeRules(), ['A', 'B', 'C']);
    repo.clearDislikeRules();
    expect(repo.getDislikeRules(), isEmpty);
  });
}

void _credentialTests() {
  test('Windows DPAPI round trips and rejects the wrong endpoint entropy', () async {
    final dir = await _tempDir();
    final file = File(p.join(dir.path, 'credentials.json'));
    final cipher = WindowsDpapiCipher();
    final store = DpapiCredentialStore(file, cipher: cipher);
    store.write('HTTPS://EXAMPLE.TEST:443/music/', 'server-A', 'clé 🔒');
    expect(DpapiCredentialStore(file).read(_endpoint, 'server-A'), 'clé 🔒');
    expect(store.read(_endpoint, 'server-B'), isNull);
    expect(file.readAsStringSync(), isNot(contains('clé')));
    final blob = cipher.protect(Uint8List.fromList([1, 2, 3]), entropy: Uint8List.fromList([9]));
    expect(
      () => cipher.unprotect(blob, entropy: Uint8List.fromList([8])),
      throwsA(isA<DpapiException>()),
    );
    store.delete(_endpoint, 'server-A');
    expect(store.read(_endpoint, 'server-A'), isNull);
  }, skip: !Platform.isWindows);

  test('failed encryption preserves the credential file', () async {
    final dir = await _tempDir();
    final file = File(p.join(dir.path, 'credentials.json'));
    file.writeAsStringSync('{"https://example.test/music/id#server-A":"AQI="}');
    final original = file.readAsBytesSync();
    final store = DpapiCredentialStore(file, cipher: _FailingCipher());
    expect(() => store.write(_endpoint, 'server-A', 'replacement'), throwsStateError);
    expect(file.readAsBytesSync(), original);
    expect(() => store.read(_endpoint, 'server-A'), throwsStateError);
  });
}

void _downloadTests() {
  test('download commits after the closed part file has moved into place', () async {
    final dir = await _tempDir();
    final repo = _repository();
    final target = p.join(dir.path, 'one.flac');
    final part = File('$target.part');
    final writing = Completer<void>();
    final release = Completer<void>();
    final manager = DownloadManager(
      repo,
      downloader: (uri, destination, cancel) async {
        expect(uri, Uri.parse(_uri));
        expect(destination.path, part.path);
        await destination.writeAsBytes([1, 2, 3], flush: true);
        writing.complete();
        await release.future;
        return 'etag';
      },
    );
    final download = manager.download(_job, Uri.parse(_uri), target);
    await writing.future;
    try {
      expect(repo.getDownloadJob('one')?.state, DownloadState.downloading);
      expect(await File(target).exists(), isFalse);
      expect(await part.exists(), isTrue);
      await expectLater(manager.download(_job, Uri.parse(_uri), target), throwsStateError);
    } finally {
      release.complete();
    }
    final completed = await download;
    expect(completed.state, DownloadState.complete);
    expect(completed.validator, 'etag');
    expect(repo.getDownloadJob('one')?.bytes, 3);
    expect(repo.getDownloadJob('one')?.localPath, target);
    expect(await part.exists(), isFalse);
    expect(await File(target).readAsBytes(), [1, 2, 3]);
  });

  test('download failure and startup recovery keep incomplete files uncommitted', () async {
    final dir = await _tempDir();
    final repo = _repository();
    final target = p.join(dir.path, 'broken.flac');
    final manager = DownloadManager(
      repo,
      downloader: (uri, destination, cancel) async {
        await destination.writeAsString('partial');
        throw const FileSystemException('transfer failed');
      },
    );
    await expectLater(
      manager.download(_job, Uri.parse(_uri), target),
      throwsA(isA<FileSystemException>()),
    );
    expect(File(target).existsSync(), isFalse);
    expect(File('$target.part').existsSync(), isFalse);
    expect(repo.getDownloadJob('one')?.state, DownloadState.failed);
    const interrupted = DownloadJobRecord(
      id: 'interrupted',
      track: b,
      quality: AudioQuality.q128,
      state: DownloadState.downloading,
    );
    repo.upsertDownloadJob(interrupted);
    final orphan = File(p.join(dir.path, 'orphan.mp3.part'))..writeAsStringSync('partial');
    final completed = File(p.join(dir.path, 'kept.mp3'))..writeAsStringSync('complete');
    await DownloadManager.start(repo, dir);
    expect(orphan.existsSync(), isFalse);
    expect(completed.existsSync(), isTrue);
    expect(repo.getDownloadJob('interrupted')?.state, DownloadState.failed);
  });

  test('cancellation during a real HTTP transfer removes the part file', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final dir = await _tempDir();
    final repo = _repository();
    final target = p.join(dir.path, 'cancel.flac');
    server.listen((request) async {
      final response = request.response;
      response.done.ignore();
      response.contentLength = 100000;
      response.add(List<int>.filled(32768, 1));
      await response.flush();
    });
    final source = Uri.parse('http://127.0.0.1:${server.port}/audio');
    final manager = DownloadManager(repo);
    final pending = manager.download(_job, source, target);
    final failed = expectLater(pending, throwsA(isA<Exception>()));
    final part = File('$target.part');
    final stop = DateTime.now().add(const Duration(seconds: 5));
    while (!part.existsSync() && DateTime.now().isBefore(stop)) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(part.existsSync(), isTrue);
    expect(manager.cancel(_job.id), isTrue);
    await failed;
    expect(repo.getDownloadJob(_job.id)?.state, DownloadState.failed);
    expect(part.existsSync(), isFalse);
    expect(File(target).existsSync(), isFalse);
  });

  test('Explorer gets one selector argument with spaces and shell metacharacters', () async {
    final dir = await _tempDir();
    final path = p.join(dir.path, 'Track & Artist.mp3');
    File(path).createSync();
    final invocations = <List<String>>[];
    final manager = DownloadManager(
      _repository(),
      processRunner: (executable, args) async {
        invocations.add([executable, ...args]);
      },
    );
    await manager.revealInExplorer(path);
    expect(invocations, [
      ['explorer.exe', '/select,$path'],
    ]);
  }, skip: !Platform.isWindows);
}

LibraryRepository _repository({int historyLimit = 500, DateTime Function()? clock}) {
  final db = AppDatabase.open(':memory:');
  addTearDown(db.dispose);
  return LibraryRepository(db, historyLimit: historyLimit, clock: clock);
}

class _FailingCipher implements DpapiCipher {
  @override
  Uint8List protect(Uint8List bytes, {Uint8List? entropy}) => throw StateError('cannot encrypt');

  @override
  Uint8List unprotect(Uint8List bytes, {Uint8List? entropy}) => throw StateError('cannot decrypt');
}
