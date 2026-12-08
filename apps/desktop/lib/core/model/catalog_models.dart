import 'package:flutter/foundation.dart';

import 'music_info.dart';

const int maxLibraryPins = 6;

@immutable
class SongListItem {
  const SongListItem({
    required this.id, required this.name, this.author = '', this.img,
    this.desc, this.playCount, this.total, this.source = MusicSources.wy, this.time,
  });

  final String id;
  final String name;
  final String author;
  final String? img;
  final String? desc;
  final String? playCount;
  final int? total;
  final String source;
  final String? time;

  factory SongListItem.fromJson(Map<String, Object?> json) => SongListItem(
    id: _str(json['id']) ?? '',
    name: _str(json['name']) ?? '',
    author: _str(json['author']) ?? '',
    img: _str(json['img']),
    desc: _str(json['desc']),
    playCount: _str(json['play_count']),
    total: _int(json['total']),
    source: _str(json['source']) ?? MusicSources.wy,
    time: _str(json['time']),
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id, 'name': name, 'author': author, 'source': source,
    if (img != null) 'img': img,
    if (desc != null) 'desc': desc,
    if (playCount != null) 'play_count': playCount,
    if (total != null) 'total': total,
    if (time != null) 'time': time,
  };
}

@immutable
class SongListSort {
  const SongListSort({required this.id, required this.name, this.tid});
  final String id;
  final String name;
  final String? tid;

  factory SongListSort.fromJson(Map<String, Object?> json) => SongListSort(
    id: _str(json['id']) ?? '',
    name: _str(json['name']) ?? '',
    tid: _str(json['tid']),
  );

  Map<String, Object?> toJson() =>
      <String, Object?>{'id': id, 'name': name, if (tid != null) 'tid': tid};
}

@immutable
class SongListTag {
  const SongListTag({
    required this.id, required this.name, this.parentId, this.parentName, this.source,
  });

  final String id;
  final String name;
  final String? parentId;
  final String? parentName;
  final String? source;

  factory SongListTag.fromJson(Map<String, Object?> json) => SongListTag(
    id: _str(json['id']) ?? '',
    name: _str(json['name']) ?? '',
    parentId: _str(json['parent_id']),
    parentName: _str(json['parent_name']),
    source: _str(json['source']),
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id, 'name': name,
    if (parentId != null) 'parent_id': parentId,
    if (parentName != null) 'parent_name': parentName,
    if (source != null) 'source': source,
  };
}

@immutable
class SongListTagGroup {
  const SongListTagGroup({required this.name, this.list = const <SongListTag>[]});
  final String name;
  final List<SongListTag> list;

  factory SongListTagGroup.fromJson(Map<String, Object?> json) => SongListTagGroup(
    name: _str(json['name']) ?? '',
    list: _mapList(json['list'], SongListTag.fromJson),
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'name': name, 'list': list.map((e) => e.toJson()).toList(growable: false),
  };
}

@immutable
class SongListTagsResult {
  const SongListTagsResult({
    this.hotTag = const <SongListTag>[],
    this.tags = const <SongListTagGroup>[],
  });
  final List<SongListTag> hotTag;
  final List<SongListTagGroup> tags;

  factory SongListTagsResult.fromJson(Map<String, Object?> json) => SongListTagsResult(
    hotTag: _mapList(json['hotTag'], SongListTag.fromJson),
    tags: _mapList(json['tags'], SongListTagGroup.fromJson),
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'hotTag': hotTag.map((e) => e.toJson()).toList(growable: false),
    'tags': tags.map((e) => e.toJson()).toList(growable: false),
  };
}

@immutable
class SongListPageResult {
  const SongListPageResult({
    this.list = const <SongListItem>[], this.total = 0, this.page = 1,
    this.limit = 30, this.source = MusicSources.wy,
  });

  final List<SongListItem> list;
  final int total;
  final int page;
  final int limit;
  final String source;

  factory SongListPageResult.fromJson(Map<String, Object?> json) => SongListPageResult(
    list: _mapList(json['list'], SongListItem.fromJson),
    total: _int(json['total']) ?? 0,
    page: _int(json['page']) ?? 1,
    limit: _int(json['limit']) ?? 30,
    source: _str(json['source']) ?? MusicSources.wy,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'list': list.map((e) => e.toJson()).toList(growable: false),
    'total': total, 'page': page, 'limit': limit, 'source': source,
  };
}

@immutable
class SongListDetailInfo {
  const SongListDetailInfo({this.name, this.img, this.desc, this.author, this.playCount});
  final String? name;
  final String? img;
  final String? desc;
  final String? author;
  final String? playCount;

  factory SongListDetailInfo.fromJson(Map<String, Object?> json) => SongListDetailInfo(
    name: _str(json['name']),
    img: _str(json['img']),
    desc: _str(json['desc']),
    author: _str(json['author']),
    playCount: _str(json['play_count']),
  );

  Map<String, Object?> toJson() => <String, Object?>{
    if (name != null) 'name': name,
    if (img != null) 'img': img,
    if (desc != null) 'desc': desc,
    if (author != null) 'author': author,
    if (playCount != null) 'play_count': playCount,
  };
}

@immutable
class SongListDetailResult {
  const SongListDetailResult({
    this.list = const <MusicInfo>[], this.page = 1, this.limit = 100,
    this.total = 0, this.source = MusicSources.wy, this.info = const SongListDetailInfo(),
  });

  final List<MusicInfo> list;
  final int page;
  final int limit;
  final int total;
  final String source;
  final SongListDetailInfo info;

  factory SongListDetailResult.fromJson(Map<String, Object?> json) {
    final rawInfo = json['info'];
    return SongListDetailResult(
      list: _mapList(json['list'], MusicInfo.fromJson),
      page: _int(json['page']) ?? 1,
      limit: _int(json['limit']) ?? 100,
      total: _int(json['total']) ?? 0,
      source: _str(json['source']) ?? MusicSources.wy,
      info: rawInfo is Map
          ? SongListDetailInfo.fromJson(rawInfo.map((k, v) => MapEntry(k.toString(), v)))
          : const SongListDetailInfo(),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'list': list.map((e) => e.toJson()).toList(growable: false),
    'page': page, 'limit': limit, 'total': total, 'source': source, 'info': info.toJson(),
  };
}

@immutable
class SearchMusicResult {
  const SearchMusicResult({
    this.list = const <MusicInfo>[], this.allPage = 0, this.limit = 30,
    this.total = 0, this.source = MusicSources.wy,
  });

  final List<MusicInfo> list;
  final int allPage;
  final int limit;
  final int total;
  final String source;

  factory SearchMusicResult.fromJson(Map<String, Object?> json) => SearchMusicResult(
    list: _mapList(json['list'], MusicInfo.fromJson),
    allPage: _int(json['allPage']) ?? 0,
    limit: _int(json['limit']) ?? 30,
    total: _int(json['total']) ?? 0,
    source: _str(json['source']) ?? MusicSources.wy,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'list': list.map((e) => e.toJson()).toList(growable: false),
    'allPage': allPage, 'limit': limit, 'total': total, 'source': source,
  };
}

@immutable
class LeaderboardItem {
  const LeaderboardItem({
    required this.id, required this.name, required this.bangid,
    this.coverImg, this.source = MusicSources.wy,
  });

  final String id;
  final String name;
  final String bangid;
  final String? coverImg;
  final String source;

  factory LeaderboardItem.fromJson(Map<String, Object?> json) => LeaderboardItem(
    id: _str(json['id']) ?? '',
    name: _str(json['name']) ?? '',
    bangid: _str(json['bangid']) ?? '',
    coverImg: _str(json['coverImg']),
    source: _str(json['source']) ?? MusicSources.wy,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id, 'name': name, 'bangid': bangid, 'source': source,
    if (coverImg != null) 'coverImg': coverImg,
  };
}

@immutable
class LyricData {
  const LyricData({this.lyric = '', this.tlyric = '', this.rlyric = '', this.lxlyric = ''});
  final String lyric;
  final String tlyric;
  final String rlyric;
  final String lxlyric;

  factory LyricData.fromJson(Map<String, Object?> json) => LyricData(
    lyric: json['lyric'] as String? ?? '',
    tlyric: json['tlyric'] as String? ?? '',
    rlyric: json['rlyric'] as String? ?? '',
    lxlyric: json['lxlyric'] as String? ?? '',
  );

  Map<String, Object?> toJson() =>
      <String, Object?>{'lyric': lyric, 'tlyric': tlyric, 'rlyric': rlyric, 'lxlyric': lxlyric};
}

@immutable
class LyricWord {
  const LyricWord({required this.startMs, required this.durationMs, required this.text});
  final int startMs;
  final int durationMs;
  final String text;
}

@immutable
class LyricLine {
  const LyricLine({
    required this.timeMs, required this.text, this.translation,
    this.romaji, this.words = const <LyricWord>[],
  });
  final int timeMs;
  final String text;
  final String? translation;
  final String? romaji;
  final List<LyricWord> words;
}

@immutable
class UserPlaylist {
  const UserPlaylist({
    required this.id, required this.name, this.isBuiltIn = false, this.source,
    this.sourceListId, this.coverUrl, this.trackCount = 0, this.position = 0, this.updatedAt = 0,
  });

  final String id;
  final String name;
  final bool isBuiltIn;
  final String? source;
  final String? sourceListId;
  final String? coverUrl;
  final int trackCount;
  final int position;
  final int updatedAt;
}

enum PinTapAction {
  open('打开', 'OPEN'),
  play('播放', 'PLAY'),
  shuffle('随机播放', 'SHUFFLE');

  const PinTapAction(this.label, this.wireName);
  final String label;
  final String wireName;

  static PinTapAction fromWire(String? value) => switch (value?.toUpperCase()) {
    'PLAY' => PinTapAction.play,
    'SHUFFLE' => PinTapAction.shuffle,
    _ => PinTapAction.open,
  };
}

enum LibraryPinType {
  localPlaylist('LOCAL_PLAYLIST'),
  onlinePlaylist('ONLINE_PLAYLIST'),
  leaderboard('LEADERBOARD');

  const LibraryPinType(this.wireName);
  final String wireName;

  static LibraryPinType fromWire(String? value) {
    final norm = value?.toUpperCase();
    for (final entry in LibraryPinType.values) {
      if (entry.wireName == norm || entry.name.toUpperCase() == norm) return entry;
    }
    return LibraryPinType.localPlaylist;
  }
}

@immutable
class LibraryPin {
  const LibraryPin({
    required this.id, required this.title, this.subtitle = '', this.coverUrl,
    this.type = LibraryPinType.localPlaylist, required this.targetId,
    this.source, this.tapAction = PinTapAction.open,
  });

  final String id;
  final String title;
  final String subtitle;
  final String? coverUrl;
  final LibraryPinType type;
  final String targetId;
  final String? source;
  final PinTapAction tapAction;

  factory LibraryPin.fromJson(Map<String, Object?> json) => LibraryPin(
    id: json['id'] as String? ?? '',
    title: json['title'] as String? ?? '',
    subtitle: json['subtitle'] as String? ?? '',
    coverUrl: json['coverUrl'] as String?,
    type: LibraryPinType.fromWire(json['type'] as String?),
    targetId: json['targetId'] as String? ?? '',
    source: json['source'] as String?,
    tapAction: PinTapAction.fromWire(json['tapAction'] as String?),
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id, 'title': title, 'subtitle': subtitle,
    if (coverUrl != null) 'coverUrl': coverUrl,
    'type': type.wireName, 'targetId': targetId,
    if (source != null) 'source': source,
    'tapAction': tapAction.wireName,
  };
}

String? _str(Object? v) => v == null ? null : (v is String ? v : '$v');

int? _int(Object? v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v.trim());
  return null;
}

List<T> _mapList<T>(Object? raw, T Function(Map<String, Object?>) fromJson) {
  if (raw is! List) return List<T>.unmodifiable(const <Never>[]);
  final out = <T>[];
  for (final item in raw) {
    if (item is Map<String, Object?>) {
      out.add(fromJson(item));
    } else if (item is Map) {
      out.add(fromJson(item.map((k, v) => MapEntry(k.toString(), v))));
    }
  }
  return List<T>.unmodifiable(out);
}
