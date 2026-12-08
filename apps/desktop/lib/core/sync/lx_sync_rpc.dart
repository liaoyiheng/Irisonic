part of 'lx_sync_client.dart';

typedef _Json = Map<String, Object?>;

class _SyncRpc {
  _SyncRpc(this.library, this.onFinished);

  final SyncLibraryPort library;
  final void Function() onFinished;
  bool _listReady = false;
  bool _dislikeReady = false;

  Future<String?> dispatch(String raw) async {
    final Object? root;
    try {
      root = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    if (root
        case {
          'name': final String name,
          'path': final List<Object?> path,
          'data': final List<Object?> args,
        }
        when name.trim().isNotEmpty && path.isNotEmpty && path.last is String) {
      try {
        final result = await _invoke(path.last as String, args);
        return jsonEncode({'name': name, 'error': null, 'data': result});
      } on FormatException catch (error) {
        return jsonEncode({'name': name, 'error': error.message});
      } on Object {
        return jsonEncode({'name': name, 'error': 'LX Sync operation failed'});
      }
    }
    return null;
  }

  Future<Object?> _invoke(String method, List<Object?> args) async {
    final data = args.firstOrNull;
    switch (method) {
      case 'getEnabledFeatures':
        final features = args.elementAtOrNull(1);
        return {
          for (final name in ['list', 'dislike'])
            if (features is _Json && features[name] == 1)
              name: {'skipSnapshot': false},
        };
      case 'finished':
        onFinished();
      case 'onFeatureChanged':
        break;
      case 'list_sync_get_md5':
        return canonicalSnapshotMd5(
          _snapshotJson(await library.readPlaylists()),
        );
      case 'list_sync_get_list_data':
        return _snapshotJson(await library.readPlaylists());
      case 'list_sync_get_sync_mode':
      case 'dislike_sync_get_sync_mode':
        return syncMergeMode;
      case 'list_sync_set_list_data':
        final snapshot = _decodeSnapshot(data);
        await library.updatePlaylists((_) => snapshot);
      case 'list_sync_finished':
        _listReady = true;
      case 'onListSyncAction':
        if (_listReady) await _listAction(data);
      case 'dislike_sync_get_md5':
        return HostCrypto.md5Hex((await library.readDislikeRules()).trim());
      case 'dislike_sync_get_list_data':
        return library.readDislikeRules();
      case 'dislike_sync_set_list_data':
        final rules = _rules(data);
        await library.updateDislikeRules((_) => rules);
      case 'dislike_sync_finished':
        _dislikeReady = true;
      case 'onDislikeSyncAction':
        if (_dislikeReady) await _dislikeAction(data);
      default:
        throw FormatException('$method is not defined');
    }
    return null;
  }

  Future<void> _listAction(Object? action) async {
    final payload = _object(action);
    final data = payload['data'];
    if (payload['action'] == 'list_data_overwrite') {
      final snapshot = _decodeSnapshot(data);
      await library.updatePlaylists((_) => snapshot);
      return;
    }
    await library.updatePlaylists((snapshot) {
      final lists = _MutableLists(snapshot);
      lists.apply(payload['action'], data);
      return lists.snapshot;
    });
  }

  Future<void> _dislikeAction(Object? action) async {
    final payload = _object(action);
    final data = payload['data'];
    switch (payload['action']) {
      case 'dislike_data_overwrite':
        final rules = _rules(data);
        await library.updateDislikeRules((_) => rules);
      case 'dislike_music_add':
        final added = parseDislikeItems(_list(data));
        if (added.isNotEmpty) {
          await library.updateDislikeRules(
            (current) => {
              ...parseDislikeItems(current.split('\n')),
              ...added,
            }.join('\n'),
          );
        }
      case 'dislike_music_clear':
        await library.updateDislikeRules((_) => '');
      default:
        throw const FormatException('Unknown dislike sync action');
    }
  }
}

_Json _snapshotJson(BackupPlaylistSnapshot snapshot) => {
  'defaultList': _wireTracks(snapshot.defaultList),
  'loveList': _wireTracks(snapshot.loveList),
  'userList': [
    for (final list in snapshot.userList.where(
      (list) => isUserPlaylistId(list.id),
    ))
      {
        'id': list.id,
        'name': list.name,
        'source': list.source,
        'sourceListId': list.sourceListId,
        'locationUpdateTime': list.locationUpdateTime,
        'list': _wireTracks(list.tracks),
      },
  ],
};

List<_Json> _wireTracks(List<MusicInfo> tracks) => [
  for (final track in tracks)
    {
      'id': track.id,
      'name': track.name,
      'singer': track.singer,
      'source': track.source,
      'interval': track.interval,
      'meta': {
        'songId': track.meta.songId,
        'albumName': track.meta.albumName,
        'picUrl': track.meta.picUrl,
        'qualitys': [
          for (final q in track.meta.qualitys)
            {'type': q.type, 'size': q.size, 'hash': q.hash},
        ],
        '_qualitys': track.meta.qualityMap,
        'albumId': track.meta.albumId,
        'hash': track.meta.hash,
        'strMediaMid': track.meta.strMediaMid,
        'albumMid': track.meta.albumMid,
        'id': track.meta.id,
        'copyrightId': track.meta.copyrightId,
        'lrcUrl': track.meta.lrcUrl,
        'mrcUrl': track.meta.mrcUrl,
        'trcUrl': track.meta.trcUrl,
        'filePath': track.meta.filePath,
        'ext': track.meta.ext,
      },
    },
];

BackupPlaylistSnapshot _decodeSnapshot(Object? payload) {
  final data = _object(payload);
  // Null is an allowed explicit representation of an empty list. Require keys
  // so a malformed overwrite cannot erase the existing library.
  if (!['defaultList', 'loveList', 'userList'].every(data.containsKey)) {
    throw const FormatException('Incomplete LX Sync snapshot');
  }
  return BackupPlaylistSnapshot(
    defaultList: parseTrackArray(_nullableList(data['defaultList'])),
    loveList: parseTrackArray(_nullableList(data['loveList'])),
    userList: parsePlaylistArray(_nullableList(data['userList']))
        .where((list) => isUserPlaylistId(list.id))
        .toList(),
  );
}

class _MutableLists {
  _MutableLists(BackupPlaylistSnapshot source)
    : _defaultList = source.defaultList,
      _loveList = source.loveList,
      _users = {
        for (final list in source.userList.where(
          (list) => isUserPlaylistId(list.id),
        ))
          list.id: list,
      },
      _order = [
        for (final list in source.userList.where(
          (list) => isUserPlaylistId(list.id),
        ))
          list.id,
      ];

  List<MusicInfo> _defaultList;
  List<MusicInfo> _loveList;
  final Map<String, ParsedPlaylist> _users;
  List<String> _order;

  BackupPlaylistSnapshot get snapshot => BackupPlaylistSnapshot(
    defaultList: _defaultList,
    loveList: _loveList,
    userList: [for (final id in _order) _users[id]!],
  );

  void apply(Object? action, Object? data) {
    switch (action) {
      case 'list_create':
        _create(_object(data));
      case 'list_remove':
        for (final id in _ids(data)) {
          _users.remove(id);
          _order.remove(id);
        }
      case 'list_update':
        for (final info in _list(data).whereType<_Json>()) {
          _updateMetadata(info);
        }
      case 'list_update_position':
        final args = _object(data);
        _order = _reorder(_order, _ids(args['ids']), _position(args));
      case 'list_music_overwrite':
        final args = _object(data);
        _setTracks(args['listId'], _uniqueTracks(_music(args)));
      case 'list_music_add':
        final args = _object(data);
        _add(args['id'], _music(args), args['addMusicLocationType'] == 'top');
      case 'list_music_move':
        _move(_object(data));
      case 'list_music_remove':
        final args = _object(data);
        _remove(args['listId'], _ids(args['ids']).toSet());
      case 'list_music_update':
        _updateTracks(_list(data));
      case 'list_music_clear':
        for (final id in _ids(data)) {
          _setTracks(id, const []);
        }
      case 'list_music_update_position':
        _reorderTracks(_object(data));
      default:
        throw const FormatException('Unknown list sync action');
    }
  }

  void _create(_Json args) {
    final created = <String>[];
    for (final list in parsePlaylistArray(_list(args['listInfos']))) {
      if (!isUserPlaylistId(list.id) || _users.containsKey(list.id)) continue;
      _users[list.id] = list;
      _order.add(list.id);
      created.add(list.id);
    }
    _order = _reorder(
      _order,
      created,
      _position(args, fallback: _order.length),
    );
  }

  void _updateMetadata(_Json update) {
    final old = _users[update['id']];
    if (old == null) return;
    final name = update['name'];
    _users[old.id] = ParsedPlaylist(
      id: old.id,
      name: name is String && name.trim().isNotEmpty ? name : old.name,
      source: _metadataText(update['source']) ?? old.source,
      sourceListId: _metadataText(update['sourceListId']) ?? old.sourceListId,
      locationUpdateTime:
          _int(update['locationUpdateTime']) ?? old.locationUpdateTime,
      tracks: old.tracks,
    );
  }

  List<MusicInfo>? _tracks(Object? id) => switch (id) {
    PlaylistIds.defaultList => _defaultList,
    PlaylistIds.love => _loveList,
    _ => _users[id]?.tracks,
  };

  void _setTracks(Object? id, List<MusicInfo> tracks) {
    if (id == PlaylistIds.defaultList) {
      _defaultList = tracks;
      return;
    }
    if (id == PlaylistIds.love) {
      _loveList = tracks;
      return;
    }
    final entry = _users[id];
    if (entry == null) return;
    _users[entry.id] = ParsedPlaylist(
      id: entry.id,
      name: entry.name,
      source: entry.source,
      sourceListId: entry.sourceListId,
      locationUpdateTime: entry.locationUpdateTime,
      tracks: tracks,
    );
  }

  void _add(Object? id, List<MusicInfo> added, bool top) {
    final existing = _tracks(id);
    if (existing == null || added.isEmpty) return;
    final ids = existing.map((track) => track.id).toSet();
    final distinct = added.where((track) => ids.add(track.id)).toList();
    _setTracks(
      id,
      top ? [...distinct, ...existing] : [...existing, ...distinct],
    );
  }

  void _remove(Object? id, Set<String> ids) {
    final existing = _tracks(id);
    if (existing == null) return;
    _setTracks(id, existing.where((track) => !ids.contains(track.id)).toList());
  }

  void _move(_Json args) {
    final from = args['fromId'];
    final to = args['toId'];
    if (_tracks(from) == null || _tracks(to) == null) return;
    final tracks = _music(args);
    _remove(from, tracks.map((track) => track.id).toSet());
    _add(to, tracks, args['addMusicLocationType'] == 'top');
  }

  void _updateTracks(List<Object?> items) {
    final updates = <Object?, Map<String, MusicInfo>>{};
    for (final item in items.whereType<_Json>()) {
      final music = item['musicInfo'];
      final track = music is _Json ? parseFlexibleTrack(music) : null;
      if (track == null) continue;
      updates.putIfAbsent(item['id'], () => {})[track.id] = track;
    }
    for (final MapEntry(key: id, value: replacements) in updates.entries) {
      final tracks = _tracks(id);
      if (tracks == null) continue;
      _setTracks(id, [
        for (final track in tracks) replacements[track.id] ?? track,
      ]);
    }
  }

  void _reorderTracks(_Json args) {
    final id = args['listId'];
    final tracks = _tracks(id);
    if (tracks == null) return;
    final byId = {for (final track in tracks) track.id: track};
    final order = _reorder(
      byId.keys.toList(),
      _ids(args['ids']),
      _position(args),
    );
    _setTracks(id, [for (final id in order) byId[id]!]);
  }
}

List<String> _reorder(List<String> current, List<String> ids, int position) {
  final available = current.toSet();
  final moved = ids.where(available.remove).toList();
  final remaining = current.where(available.contains).toList();
  return remaining..insertAll(position.clamp(0, remaining.length), moved);
}

List<MusicInfo> _music(_Json args) =>
    parseTrackArray(_list(args['musicInfos']));

List<MusicInfo> _uniqueTracks(List<MusicInfo> tracks) {
  final ids = <String>{};
  return tracks.where((track) => ids.add(track.id)).toList();
}

_Json _object(Object? data) {
  if (data is! _Json) throw const FormatException('Expected object payload');
  return data;
}

List<Object?> _list(Object? data) {
  if (data is! List<Object?>) {
    throw const FormatException('Expected array payload');
  }
  return data;
}

List<Object?> _nullableList(Object? data) =>
    data == null ? const [] : _list(data);

List<String> _ids(Object? data) => _list(data).whereType<String>().toList();

String _rules(Object? data) {
  if (data is! String) {
    throw const FormatException('Expected dislike rules text');
  }
  return data;
}

String? _metadataText(Object? data) => switch (data) {
  String() => data,
  num() => data.toString(),
  _ => null,
};

int? _int(Object? data) => int.tryParse(_metadataText(data) ?? '');

int _position(_Json args, {int fallback = 0}) =>
    _int(args['position']) ?? fallback;

extension<T> on List<T> {
  T? elementAtOrNull(int index) => index < length ? this[index] : null;
}
