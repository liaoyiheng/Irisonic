import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:sqlite3/sqlite3.dart';

import '../model/audio_effect_models.dart';
import '../model/catalog_models.dart';
import '../model/music_info.dart';
import 'app_database.dart';

export '../model/catalog_models.dart'
    show LibraryPin, LibraryPinType, PinTapAction, maxLibraryPins;

part 'library_persistence.dart';
part 'library_records.dart';

/// Synchronous library operations on the isolate that owns the database.
final class LibraryRepository with _LibraryPersistence {
  LibraryRepository(
    this._db, {
    int historyLimit = 500,
    DateTime Function()? clock,
  }) : _historyLimit = RangeError.checkValueInInterval(
         historyLimit,
         1,
         0x7fffffff,
         'historyLimit',
       ),
       _clock = clock ?? DateTime.now;

  @override
  final AppDatabase _db;
  @override
  final int _historyLimit;
  @override
  final DateTime Function() _clock;

  List<StoredPlaylist> listPlaylists() => _db
      .select('''
    SELECT p.*, (SELECT count(*) FROM playlist_tracks t WHERE t.playlist_id = p.id) AS track_count
    FROM playlists p ORDER BY builtin DESC, position, id
  ''')
      .map(StoredPlaylist._fromRow)
      .toList(growable: false);

  void createPlaylist(
    String id,
    String name, {
    String? source,
    String? sourceListId,
    String? coverUrl,
  }) {
    _checkCustomPlaylistId(id);
    _db.execute(
      '''INSERT INTO playlists (id, name, source, source_list_id, cover_url, position, updated_at)
      VALUES (?, ?, ?, ?, ?, (SELECT coalesce(max(position), -1) + 1 FROM playlists), ?)''',
      [id, _nonBlank(name, 'name'), source, sourceListId, coverUrl, _now],
    );
  }

  void renamePlaylist(String id, String name) {
    _checkCustomPlaylistId(id);
    _db.execute('UPDATE playlists SET name = ?, updated_at = ? WHERE id = ?', [
      _nonBlank(name, 'name'),
      _now,
      id,
    ]);
    if (_db.changedRows == 0) throw StateError('Playlist does not exist');
  }

  void deletePlaylist(String id) {
    _checkCustomPlaylistId(id);
    _db.runInTransaction(() {
      _db.execute('DELETE FROM playlists WHERE id = ?', [id]);
      _db.execute(
        '''DELETE FROM pins
        WHERE json_extract(payload_json, '\$.type') = 'LOCAL_PLAYLIST'
        AND json_extract(payload_json, '\$.targetId') = ?''',
        [id],
      );
    });
  }

  List<MusicInfo> listPlaylistTracks(String playlistId) => _db
      .select(
        '''
    SELECT wire_json FROM playlist_tracks WHERE playlist_id = ? ORDER BY position, track_id
  ''',
        [playlistId],
      )
      .map(_trackFromRow)
      .toList(growable: false);

  void addPlaylistTracks(
    String playlistId,
    Iterable<MusicInfo> tracks, {
    bool addToTop = false,
  }) {
    _db.runInTransaction(() {
      _requirePlaylist(playlistId);
      final additions = _uniqueTracks(tracks);
      if (additions.isEmpty) return;
      final order = addToTop ? 'min(position)' : 'max(position)';
      final edge =
          _db.select(
                'SELECT $order AS edge FROM playlist_tracks WHERE playlist_id = ?',
                [playlistId],
              ).single['edge']
              as int?;
      final first = addToTop
          ? (edge ?? 0) - additions.length
          : (edge ?? -1) + 1;
      _insertPlaylistTracks(playlistId, additions, first);
      _touchPlaylist(playlistId);
    });
  }

  void overwritePlaylistTracks(String playlistId, Iterable<MusicInfo> tracks) {
    _db.runInTransaction(() {
      _requirePlaylist(playlistId);
      _db.execute('DELETE FROM playlist_tracks WHERE playlist_id = ?', [
        playlistId,
      ]);
      _insertPlaylistTracks(playlistId, _uniqueTracks(tracks), 0);
      _touchPlaylist(playlistId);
    });
  }

  void removePlaylistTrack(String playlistId, String trackId) {
    _db.runInTransaction(() {
      _requirePlaylist(playlistId);
      _db.execute(
        'DELETE FROM playlist_tracks WHERE playlist_id = ? AND track_id = ?',
        [playlistId, trackId],
      );
      if (_db.changedRows != 0) _touchPlaylist(playlistId);
    });
  }

  void movePlaylistTrack(String playlistId, String trackId, int newIndex) {
    _db.runInTransaction(() {
      final ids = _db
          .select(
            '''SELECT track_id FROM playlist_tracks
        WHERE playlist_id = ? ORDER BY position, track_id''',
            [playlistId],
          )
          .map((row) => row['track_id'] as String)
          .toList();
      final previous = ids.indexOf(trackId);
      if (previous == -1) throw StateError('Track is not in the playlist');
      RangeError.checkValidIndex(newIndex, ids, 'newIndex');
      if (previous == newIndex) return;
      ids.insert(newIndex, ids.removeAt(previous));
      for (final (position, id) in ids.indexed) {
        _db.execute(
          'UPDATE playlist_tracks SET position = ? WHERE playlist_id = ? AND track_id = ?',
          [position, playlistId, id],
        );
      }
      _touchPlaylist(playlistId);
    });
  }

  /// Returns whether the track is now a favorite.
  bool toggleFavorite(MusicInfo track) => _db.runInTransaction(() {
    const id = PlaylistIds.love;
    final exists = _db.select(
      'SELECT 1 FROM playlist_tracks WHERE playlist_id = ? AND track_id = ?',
      [id, track.id],
    ).isNotEmpty;
    if (exists) {
      removePlaylistTrack(id, track.id);
    } else {
      addPlaylistTracks(id, [track], addToTop: true);
    }
    return !exists;
  });

  void _insertPlaylistTracks(
    String playlistId,
    List<MusicInfo> tracks,
    int start,
  ) {
    for (final (index, track) in tracks.indexed) {
      final wire = _storeTrack(track);
      _db.execute(
        '''INSERT INTO playlist_tracks (playlist_id, track_id, position, wire_json)
        VALUES (?, ?, ?, ?) ON CONFLICT(playlist_id, track_id) DO NOTHING''',
        [playlistId, track.id, start + index, wire],
      );
    }
  }

  void _requirePlaylist(String id) {
    if (_db.select('SELECT 1 FROM playlists WHERE id = ?', [id]).isEmpty) {
      throw StateError('Playlist does not exist');
    }
  }

  void _touchPlaylist(String id) => _db.execute(
    'UPDATE playlists SET updated_at = ? WHERE id = ?',
    [_now, id],
  );

  List<StoredFolder> listFolders() => _db.runInTransaction(() {
    final membership = <String, List<String>>{};
    for (final row in _db.select(
      'SELECT * FROM folder_items ORDER BY position, playlist_id',
    )) {
      (membership[row['folder_id'] as String] ??= []).add(
        row['playlist_id'] as String,
      );
    }
    return _db
        .select('SELECT * FROM folders ORDER BY position, id')
        .map((row) {
          final id = row['id'] as String;
          return StoredFolder(
            id: id,
            name: row['name'] as String,
            position: row['position'] as int,
            createdAt: row['created_at'] as int,
            playlistIds: List.unmodifiable(membership[id] ?? const <String>[]),
          );
        })
        .toList(growable: false);
  });

  void createFolder(String id, String name) => _db.execute(
    '''
    INSERT INTO folders (id, name, position, created_at)
    VALUES (?, ?, (SELECT coalesce(max(position), -1) + 1 FROM folders), ?)
  ''',
    [_nonBlank(id, 'id'), _nonBlank(name, 'name'), _now],
  );

  void renameFolder(String id, String name) {
    _db.execute('UPDATE folders SET name = ? WHERE id = ?', [
      _nonBlank(name, 'name'),
      id,
    ]);
    if (_db.changedRows == 0) throw StateError('Folder does not exist');
  }

  void deleteFolder(String id) =>
      _db.execute('DELETE FROM folders WHERE id = ?', [id]);

  /// Pass null to move a playlist to the library root.
  void movePlaylistToFolder(String playlistId, String? folderId) {
    _checkCustomPlaylistId(playlistId);
    _db.runInTransaction(() {
      _requirePlaylist(playlistId);
      if (folderId == null) {
        _db.execute('DELETE FROM folder_items WHERE playlist_id = ?', [
          playlistId,
        ]);
        return;
      }
      if (_db.select('SELECT 1 FROM folders WHERE id = ?', [
        folderId,
      ]).isEmpty) {
        throw StateError('Folder does not exist');
      }
      _db.execute(
        '''INSERT INTO folder_items (folder_id, playlist_id, position)
        VALUES (?, ?, (SELECT coalesce(max(position), -1) + 1 FROM folder_items WHERE folder_id = ?))
        ON CONFLICT(playlist_id) DO UPDATE SET folder_id = excluded.folder_id,
        position = excluded.position WHERE folder_items.folder_id <> excluded.folder_id''',
        [folderId, playlistId, folderId],
      );
    });
  }

  List<LibraryPin> listPins() => _db
      .select('SELECT payload_json FROM pins ORDER BY position, id')
      .map((row) => LibraryPin.fromJson(_decodeMap(row['payload_json'])))
      .toList(growable: false);

  void upsertPin(LibraryPin pin) {
    _nonBlank(pin.id, 'id');
    _nonBlank(pin.targetId, 'targetId');
    _db.runInTransaction(() {
      if (pin.type == LibraryPinType.localPlaylist) {
        _requirePlaylist(pin.targetId);
      }
      final stats = _db
          .select(
            '''SELECT count(*) AS total, count(CASE WHEN id = ? THEN 1 END) AS matches
        FROM pins''',
            [pin.id],
          )
          .single;
      if (stats['matches'] == 0 && (stats['total'] as int) >= maxLibraryPins) {
        throw StateError('The library already has $maxLibraryPins pins');
      }
      _db.execute(
        '''INSERT INTO pins (id, payload_json, position)
        VALUES (?, ?, (SELECT coalesce(max(position), -1) + 1 FROM pins))
        ON CONFLICT(id) DO UPDATE SET payload_json = excluded.payload_json''',
        [pin.id, jsonEncode(pin.toJson())],
      );
    });
  }

  void removePin(String id) =>
      _db.execute('DELETE FROM pins WHERE id = ?', [id]);

  void reorderPins(List<String> ids) {
    _db.runInTransaction(() {
      final present = _db
          .select('SELECT id FROM pins')
          .map((row) => row['id'])
          .toSet();
      if (ids.length != present.length || !setEquals(ids.toSet(), present)) {
        throw ArgumentError(
          'Pin order must contain each existing pin exactly once',
        );
      }
      for (final (position, id) in ids.indexed) {
        _db.execute('UPDATE pins SET position = ? WHERE id = ?', [
          position,
          id,
        ]);
      }
    });
  }
}

void _checkCustomPlaylistId(String id) {
  _nonBlank(id, 'id');
  if (const {
    PlaylistIds.defaultList,
    PlaylistIds.love,
    PlaylistIds.temp,
  }.contains(id)) {
    throw ArgumentError('The playlist ID is reserved');
  }
}

String _nonBlank(String value, String name) {
  if (value.trim().isEmpty) throw ArgumentError('$name cannot be blank');
  return value;
}

List<MusicInfo> _uniqueTracks(Iterable<MusicInfo> tracks) {
  final ids = <String>{};
  return tracks.where((track) => ids.add(track.id)).toList(growable: false);
}

Map<String, Object?> _decodeMap(Object? value) {
  final decoded = jsonDecode(value as String);
  if (decoded is! Map<String, Object?>) {
    throw const FormatException('Expected a JSON object');
  }
  return decoded;
}

MusicInfo _trackFromRow(Row row) =>
    MusicInfo.fromJson(_decodeMap(row['wire_json']));
