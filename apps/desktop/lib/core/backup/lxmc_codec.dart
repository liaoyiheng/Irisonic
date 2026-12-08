import 'dart:convert';
import 'dart:io' as io;
import 'dart:typed_data';

import '../model/music_info.dart';
import 'bounded_gzip.dart';

const _maxBackupBytes = 32 * 1024 * 1024;
const _defaultName = '试听列表';
const _loveName = '我的收藏';

typedef _Json = Map<String, Object?>;

class ParsedPlaylist {
  const ParsedPlaylist({
    required this.id,
    required this.name,
    this.source,
    this.sourceListId,
    this.locationUpdateTime,
    this.tracks = const [],
  });

  final String id;
  final String name;
  final String? source;
  final String? sourceListId;
  final int? locationUpdateTime;
  final List<MusicInfo> tracks;
}

class ParsedBackup {
  const ParsedBackup({
    required this.type,
    required this.playlists,
    this.dislikeRules,
  });

  final String type;
  final List<ParsedPlaylist> playlists;
  final String? dislikeRules;
}

class BackupPlaylistSnapshot {
  const BackupPlaylistSnapshot({
    this.defaultList = const [],
    this.loveList = const [],
    this.userList = const [],
  });

  final List<MusicInfo> defaultList;
  final List<MusicInfo> loveList;
  final List<ParsedPlaylist> userList;
}

ParsedBackup decodeBackup(Uint8List bytes) {
  if (bytes.length > _maxBackupBytes) {
    throw const FormatException('Backup exceeds 32 MiB');
  }
  final raw = hasGzipHeader(bytes)
      ? decodeBoundedGzip(bytes, _maxBackupBytes)
      : bytes;
  // Utf8Decoder already drops one leading BOM. jsonDecode handles JSON whitespace.
  final outer = jsonDecode(utf8.decode(raw));
  final root = outer is String
      ? jsonDecode(outer.startsWith('﻿') ? outer.substring(1) : outer)
      : outer;
  if (root is! _Json) throw const FormatException('Expected a backup object');
  final type = root['type'];
  final data = root['data'];
  final playlists = switch (type) {
    'playList_v2' || 'playList' => parsePlaylistArray(data),
    'allData_v2' || 'allData' => _allDataPlaylists(root),
    'playListPart' || 'playListPart_v2' => [?_parsePlaylist(data)],
    'defautlList' ||
    'defaultList' => [?_builtIn(data, PlaylistIds.defaultList, _defaultName)],
    'loveList' => [?_builtIn(data, PlaylistIds.love, _loveName)],
    'dislikeList' => const <ParsedPlaylist>[],
    _ => throw const FormatException('Unsupported backup type'),
  };
  final rules = switch (type) {
    'dislikeList' => _extractRules(data) ?? _extractRules(root['dislikeInfo']),
    'allData_v2' || 'allData' => _extractRules(root['dislikeInfo']),
    _ => null,
  };
  return ParsedBackup(
    type: type as String,
    playlists: playlists,
    dislikeRules: rules,
  );
}

List<ParsedPlaylist> _allDataPlaylists(_Json root) {
  final lists = root['playList'];
  if (lists is List) return parsePlaylistArray(lists);
  final data = lists is _Json ? lists : root;
  return [
    ?_builtIn(
      data['defaultList'] ?? data['defautlList'],
      PlaylistIds.defaultList,
      _defaultName,
    ),
    ?_builtIn(data['loveList'], PlaylistIds.love, _loveName),
    ...parsePlaylistArray(data['userList'])
        .where((playlist) => isUserPlaylistId(playlist.id)),
  ];
}

ParsedPlaylist? _builtIn(Object? value, String id, String name) => value is List
    ? ParsedPlaylist(id: id, name: name, tracks: parseTrackArray(value))
    : _parsePlaylist(value, forcedId: id, fallbackName: name);

List<ParsedPlaylist> parsePlaylistArray(Object? value) => [
  for (final item in _array(value)) ?_parsePlaylist(item),
];

ParsedPlaylist? _parsePlaylist(
  Object? value, {
  String? forcedId,
  String? fallbackName,
}) {
  if (value is! _Json) return null;
  final id = forcedId ?? _nonBlank(value['id']);
  if (id == null || id == PlaylistIds.temp) return null;
  return ParsedPlaylist(
    id: id,
    name: _nonBlank(value['name']) ?? fallbackName ?? _playlistName(id),
    source: _text(value['source']),
    sourceListId: _text(value['sourceListId']),
    locationUpdateTime: int.tryParse(_text(value['locationUpdateTime']) ?? ''),
    tracks: parseTrackArray(value['list']),
  );
}

String _playlistName(String id) => switch (id) {
  PlaylistIds.defaultList => _defaultName,
  PlaylistIds.love => _loveName,
  _ => '导入歌单',
};

bool isUserPlaylistId(String id) =>
    id.trim().isNotEmpty &&
    id != PlaylistIds.defaultList &&
    id != PlaylistIds.love &&
    id != PlaylistIds.temp;

String? _extractRules(Object? value) => switch (value) {
  _Json() => _nonBlank(value['rules']),
  List() => _nonBlank(parseDislikeItems(value).join('\n')),
  String() => _nonBlank(value),
  _ => null,
};

List<String> parseDislikeItems(Object? value) => [
  for (final item in _array(value)) ?_dislikeItem(item),
];

String? _dislikeItem(Object? value) {
  if (value is String) return _nonBlank(value)?.trim();
  if (value is! _Json) return null;
  final name = _text(value['name'])?.trim() ?? '';
  final singer = _text(value['singer'])?.trim() ?? '';
  return singer.isEmpty ? _nonBlank(name) : '$name@$singer';
}

List<MusicInfo> parseTrackArray(Object? value) => [
  for (final item in _array(value).whereType<_Json>())
    ?parseFlexibleTrack(item),
];

MusicInfo? parseFlexibleTrack(Map<String, Object?> value) {
  final name = _nonBlank(value['name']);
  if (name == null) return null;
  final meta = value['meta'] is _Json
      ? value['meta'] as _Json
      : const <String, Object?>{};
  final source = _nonBlank(value['source']) ?? MusicSources.wy;
  final singer = _text(value['singer']) ?? '';
  final explicitId = _nonBlank(value['id']);
  final songId =
      _nonBlank(meta['songId']) ??
      _nonBlank(value['songmid']) ??
      _nonBlank(value['songId']) ??
      '';
  final hash = _nonBlank(meta['hash']) ?? _nonBlank(value['hash']);
  final (qualities, qualityMap) = _parseQualities(value, meta);
  String? field(String name) => _text(meta[name]) ?? _text(value[name]);
  return MusicInfo(
    id: explicitId ?? _fallbackId(source, songId, hash, name, singer),
    name: name,
    singer: singer,
    source: source,
    interval: _text(value['interval']),
    meta: MusicMeta(
      songId: songId,
      albumName: field('albumName') ?? '',
      picUrl: field('picUrl') ?? _text(value['img']),
      qualitys: qualities,
      qualityMap: qualityMap,
      albumId: field('albumId'),
      hash: hash,
      strMediaMid: field('strMediaMid'),
      albumMid: field('albumMid'),
      id: _text(meta['id']) ?? _text(value['songId']),
      copyrightId: field('copyrightId'),
      lrcUrl: field('lrcUrl'),
      mrcUrl: field('mrcUrl'),
      trcUrl: field('trcUrl'),
      filePath: source == MusicSources.local ? field('filePath') : null,
      ext: source == MusicSources.local ? field('ext') : null,
    ),
  );
}

String _fallbackId(
  String source,
  String songId,
  String? hash,
  String name,
  String singer,
) {
  if (songId.isNotEmpty) {
    return source == MusicSources.kg && hash != null
        ? '${songId}_$hash'
        : '${source}_$songId';
  }
  final identity = '${name}_$singer';
  var digest = 0;
  for (var i = 0; i < identity.length; i++) {
    digest = (31 * digest + identity.codeUnitAt(i)) & 0xffffffff;
  }
  return '${source}_${digest.toRadixString(16)}';
}

(List<QualityItem>, Map<String, Map<String, String?>>) _parseQualities(
  _Json value,
  _Json meta,
) {
  final items = <String, QualityItem>{};
  for (final raw in [
    meta['qualitys'],
    value['qualitys'],
    meta['types'],
    value['types'],
  ]) {
    for (final entry in _array(raw).whereType<_Json>()) {
      final type = _nonBlank(entry['type']);
      if (type == null) continue;
      final key = _qualityType(type);
      items.putIfAbsent(
        key,
        () => QualityItem(
          type: key,
          size: _text(entry['size']) ?? '',
          hash: _text(entry['hash']),
        ),
      );
    }
  }
  final map = <String, Map<String, String?>>{};
  for (final raw in [
    meta['_qualitys'],
    value['_qualitys'],
    meta['_types'],
    value['_types'],
  ].whereType<_Json>()) {
    _mergeQualityMap(map, raw);
  }
  for (final MapEntry(key: type, value: detail) in map.entries) {
    final previous = items[type];
    items[type] = QualityItem(
      type: type,
      size: _nonBlank(previous?.size) ?? detail['size'] ?? '',
      hash: _nonBlank(previous?.hash) ?? detail['hash'],
    );
  }
  final hasLegacyQualities =
      value.containsKey('types') ||
      value.containsKey('_types') ||
      meta.containsKey('types') ||
      meta.containsKey('_types');
  final orderedMap = {
    for (final item in items.values)
      if (hasLegacyQualities || map.containsKey(item.type))
        item.type: Map<String, String?>.unmodifiable({
          if (hasLegacyQualities) 'size': _nonBlank(item.size),
          if (hasLegacyQualities) 'hash': item.hash,
          ...?map[item.type],
        }),
  };
  return (List.unmodifiable(items.values), Map.unmodifiable(orderedMap));
}

void _mergeQualityMap(Map<String, Map<String, String?>> map, _Json raw) {
  for (final MapEntry(key: type, value: detail) in raw.entries) {
    if (type.trim().isEmpty || detail is! _Json) continue;
    final merged = map.putIfAbsent(_qualityType(type), () => {});
    for (final MapEntry(key: key, value: value) in detail.entries) {
      if (_nonBlank(merged[key]) == null) merged[key] = _text(value);
    }
  }
}

String _qualityType(String type) => type == 'flac32bit' ? 'flac24bit' : type;

String? _text(Object? value) => switch (value) {
  String() => value,
  num() => value.toString(),
  _ => null,
};

String? _nonBlank(Object? value) {
  final text = _text(value);
  return text == null || text.trim().isEmpty ? null : text;
}

List<Object?> _array(Object? value) =>
    value is List<Object?> ? value : const [];

Uint8List encodePlaylistBackup(
  BackupPlaylistSnapshot snapshot, {
  required bool gzip,
}) {
  final playlists = [
    ParsedPlaylist(
      id: PlaylistIds.defaultList,
      name: _defaultName,
      tracks: snapshot.defaultList,
    ),
    ParsedPlaylist(
      id: PlaylistIds.love,
      name: _loveName,
      tracks: snapshot.loveList,
    ),
    ...snapshot.userList.where((list) => isUserPlaylistId(list.id)),
  ];
  final bytes = utf8.encode(
    jsonEncode({
      'type': 'playList_v2',
      'data': playlists.map(_backupPlaylistJson).toList(),
    }),
  );
  return gzip ? Uint8List.fromList(io.gzip.encode(bytes)) : bytes;
}

_Json _backupPlaylistJson(ParsedPlaylist playlist) => {
  'id': playlist.id,
  'name': playlist.name,
  if (playlist.source != null) 'source': playlist.source,
  if (playlist.sourceListId != null) 'sourceListId': playlist.sourceListId,
  if (playlist.locationUpdateTime != null)
    'locationUpdateTime': playlist.locationUpdateTime,
  'list': playlist.tracks.map((track) => track.toJson()).toList(),
};
