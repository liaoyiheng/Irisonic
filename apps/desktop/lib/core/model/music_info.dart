import 'package:flutter/foundation.dart';

/// Canonical music source identifiers and display helpers.
abstract final class MusicSources {
  static const String all = 'all';
  static const String kw = 'kw';
  static const String kg = 'kg';
  static const String tx = 'tx';
  static const String wy = 'wy';
  static const String mg = 'mg';
  static const String local = 'local';

  static const List<String> online = <String>[wy, tx, kw, kg, mg];
  static const List<String> searchSources = <String>[all, wy, tx, kw, kg, mg];

  static String displayName(String id) => switch (id) {
    all => '聚合',
    wy => '网易云',
    tx => 'QQ音乐',
    kw => '酷我',
    kg => '酷狗',
    mg => '咪咕',
    local => '本地',
    _ => id.toUpperCase(),
  };

  static String shortBadge(String id) => switch (id) {
    wy => 'WY',
    tx => 'TX',
    kw => 'KW',
    kg => 'KG',
    mg => 'MG',
    local => 'LOCAL',
    _ => id.toUpperCase(),
  };
}

/// Built-in playlist identifiers.
abstract final class PlaylistIds {
  static const String defaultList = 'default';
  static const String love = 'love';
  static const String temp = 'temp';
}

/// Queue playback progression modes.
enum PlayMode {
  order('顺序播放'),
  shuffle('随机播放'),
  single('单曲循环'),
  singleStop('播完暂停');

  const PlayMode(this.label);
  final String label;

  PlayMode next() => PlayMode.values[(index + 1) % PlayMode.values.length];
}

/// Supported audio quality tiers ordered from lowest to highest fidelity.
enum AudioQuality {
  q128('128k', '标准音质 (128k)', 'SQ'),
  q320('320k', '极高音质 (320k)', 'HQ'),
  flac('flac', '无损音质 (FLAC)', '无损'),
  flac24('flac24bit', '母带音质 (Hi-Res)', 'Hi-Res');

  const AudioQuality(this.key, this.label, this.badge);
  final String key;
  final String label;
  final String badge;

  static AudioQuality fromKey(String key) {
    for (final value in AudioQuality.values) {
      if (value.key == key) return value;
    }
    return AudioQuality.flac;
  }

  static List<String> fallbackOrder(AudioQuality preferred) =>
      AudioQuality.values
          .take(preferred.index + 1)
          .toList()
          .reversed
          .map((q) => q.key)
          .toList(growable: false);
}

/// Track-to-track transition behavior.
enum SongTransitionMode {
  off('关闭'),
  crossfade('淡入淡出');

  const SongTransitionMode(this.label);
  final String label;
}

/// Describes one available audio stream quality for a track.
@immutable
class QualityItem {
  const QualityItem({this.type = '128k', this.size = '', this.hash});

  final String type;
  final String size;
  final String? hash;

  factory QualityItem.fromJson(Map<String, Object?> json) => QualityItem(
    type: json['type'] as String? ?? '128k',
    size: json['size'] as String? ?? '',
    hash: json['hash'] as String?,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'type': type,
    'size': size,
    if (hash != null) 'hash': hash,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is QualityItem &&
          type == other.type &&
          size == other.size &&
          hash == other.hash;

  @override
  int get hashCode => Object.hash(type, size, hash);
}

/// Provider-specific metadata attached to a [MusicInfo].
@immutable
class MusicMeta {
  const MusicMeta({
    this.songId = '',
    this.albumName = '',
    this.picUrl,
    this.qualitys = const <QualityItem>[],
    this.qualityMap = const <String, Map<String, String?>>{},
    this.albumId,
    this.hash,
    this.strMediaMid,
    this.albumMid,
    this.id,
    this.copyrightId,
    this.lrcUrl,
    this.mrcUrl,
    this.trcUrl,
    this.filePath,
    this.ext,
  });

  final String songId;
  final String albumName;
  final String? picUrl;
  final List<QualityItem> qualitys;
  final Map<String, Map<String, String?>> qualityMap;
  final String? albumId;
  final String? hash;
  final String? strMediaMid;
  final String? albumMid;
  final String? id;
  final String? copyrightId;
  final String? lrcUrl;
  final String? mrcUrl;
  final String? trcUrl;
  final String? filePath;
  final String? ext;

  static String? _str(Object? v) => v == null ? null : (v is String ? v : '$v');

  factory MusicMeta.fromJson(Map<String, Object?> json) => MusicMeta(
    songId: _str(json['songId']) ?? '',
    albumName: _str(json['albumName']) ?? '',
    picUrl: _str(json['picUrl']),
    qualitys: _parseQualityItems(json['qualitys']),
    qualityMap: _parseQualityMap(json['_qualitys']),
    albumId: _str(json['albumId']),
    hash: _str(json['hash']),
    strMediaMid: _str(json['strMediaMid']),
    albumMid: _str(json['albumMid']),
    id: _str(json['id']),
    copyrightId: _str(json['copyrightId']),
    lrcUrl: _str(json['lrcUrl']),
    mrcUrl: _str(json['mrcUrl']),
    trcUrl: _str(json['trcUrl']),
    filePath: _str(json['filePath']),
    ext: _str(json['ext']),
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'songId': songId,
    'albumName': albumName,
    if (picUrl != null) 'picUrl': picUrl,
    'qualitys': qualitys.map((q) => q.toJson()).toList(growable: false),
    '_qualitys': qualityMap,
    if (albumId != null) 'albumId': albumId,
    if (hash != null) 'hash': hash,
    if (strMediaMid != null) 'strMediaMid': strMediaMid,
    if (albumMid != null) 'albumMid': albumMid,
    if (id != null) 'id': id,
    if (copyrightId != null) 'copyrightId': copyrightId,
    if (lrcUrl != null) 'lrcUrl': lrcUrl,
    if (mrcUrl != null) 'mrcUrl': mrcUrl,
    if (trcUrl != null) 'trcUrl': trcUrl,
    if (filePath != null) 'filePath': filePath,
    if (ext != null) 'ext': ext,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MusicMeta &&
          songId == other.songId &&
          albumName == other.albumName &&
          picUrl == other.picUrl &&
          listEquals(qualitys, other.qualitys) &&
          _nestedMapEquals(qualityMap, other.qualityMap) &&
          albumId == other.albumId &&
          hash == other.hash &&
          strMediaMid == other.strMediaMid &&
          albumMid == other.albumMid &&
          id == other.id &&
          copyrightId == other.copyrightId &&
          lrcUrl == other.lrcUrl &&
          mrcUrl == other.mrcUrl &&
          trcUrl == other.trcUrl &&
          filePath == other.filePath &&
          ext == other.ext;

  @override
  int get hashCode => Object.hash(
    songId,
    albumName,
    picUrl,
    Object.hashAll(qualitys),
    _nestedMapHash(qualityMap),
    albumId,
    hash,
    strMediaMid,
    albumMid,
    id,
    copyrightId,
    lrcUrl,
    mrcUrl,
    trcUrl,
    filePath,
    ext,
  );
}

/// Core immutable track entity shared across catalog, queue, and player.
@immutable
class MusicInfo {
  const MusicInfo({
    required this.id,
    required this.name,
    this.singer = '',
    this.source = MusicSources.wy,
    this.interval,
    this.meta = const MusicMeta(),
  });

  final String id;
  final String name;
  final String singer;
  final String source;
  final String? interval;
  final MusicMeta meta;

  String? get picUrl {
    final value = meta.picUrl;
    return (value != null && value.trim().isNotEmpty) ? value : null;
  }

  String get albumName => meta.albumName;

  String bestAvailableQuality(AudioQuality preferred) {
    final supported = meta.qualitys.map((q) => q.type).toSet();
    if (supported.isEmpty) return preferred.key;
    for (final candidate in AudioQuality.fallbackOrder(preferred)) {
      if (supported.contains(candidate)) return candidate;
    }
    return meta.qualitys.last.type;
  }

  String highestQualityBadge() {
    final types = meta.qualitys.map((q) => q.type).toSet();
    if (types.contains('flac24bit')) return 'Hi-Res';
    if (types.contains('flac')) return '无损';
    if (types.contains('320k')) return 'HQ';
    return 'SQ';
  }

  factory MusicInfo.fromJson(Map<String, Object?> json) {
    final rawMeta = json['meta'];
    return MusicInfo(
      id: MusicMeta._str(json['id']) ?? '',
      name: MusicMeta._str(json['name']) ?? '',
      singer: MusicMeta._str(json['singer']) ?? '',
      source: MusicMeta._str(json['source']) ?? MusicSources.wy,
      interval: MusicMeta._str(json['interval']),
      meta: rawMeta is Map
          ? MusicMeta.fromJson(
              rawMeta.map((k, v) => MapEntry(k.toString(), v)),
            )
          : const MusicMeta(),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'singer': singer,
    'source': source,
    if (interval != null) 'interval': interval,
    'meta': meta.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MusicInfo &&
          id == other.id &&
          name == other.name &&
          singer == other.singer &&
          source == other.source &&
          interval == other.interval &&
          meta == other.meta;

  @override
  int get hashCode => Object.hash(id, name, singer, source, interval, meta);
}

List<QualityItem> _parseQualityItems(Object? raw) {
  if (raw is! List) return const <QualityItem>[];
  return List<QualityItem>.unmodifiable(
    raw.whereType<Map<String, Object?>>().map(QualityItem.fromJson),
  );
}

Map<String, Map<String, String?>> _parseQualityMap(Object? raw) {
  if (raw is! Map) return const <String, Map<String, String?>>{};
  final outer = <String, Map<String, String?>>{};
  for (final entry in raw.entries) {
    final key = entry.key;
    final val = entry.value;
    if (key is String && val is Map) {
      final inner = <String, String?>{};
      for (final sub in val.entries) {
        final subKey = sub.key;
        if (subKey is String) {
          inner[subKey] = sub.value?.toString();
        }
      }
      outer[key] = Map<String, String?>.unmodifiable(inner);
    }
  }
  return Map<String, Map<String, String?>>.unmodifiable(outer);
}

bool _nestedMapEquals(
  Map<String, Map<String, String?>> a,
  Map<String, Map<String, String?>> b,
) {
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    final otherInner = b[entry.key];
    if (otherInner == null || !mapEquals(entry.value, otherInner)) return false;
  }
  return true;
}

int _nestedMapHash(Map<String, Map<String, String?>> map) => Object.hashAll(
  map.entries.map(
    (e) => Object.hash(
      e.key,
      Object.hashAll(e.value.entries.map((s) => Object.hash(s.key, s.value))),
    ),
  ),
);
