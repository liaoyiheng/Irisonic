import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../model/music_info.dart';

typedef CatalogJson = Map<String, Object?>;
typedef CatalogAlbumSeed = CatalogAlbumSummary;
typedef CatalogArtistSeed = CatalogArtistSummary;

const int maxCatalogTotal = 0x7fffffff;

/// Synthetic ID helpers for catalog items derived without a remote source ID.
abstract final class CatalogSyntheticId {
  static const String prefix = 'name:';

  static String fromName(String name) => '$prefix${name.trim().toLowerCase()}';
  static bool isSynthetic(String id) => id.startsWith(prefix);

  /// Returns the remote ID to query, preferring [mid] and never returning `name:` IDs.
  static String? remoteId(String id, [String? mid]) {
    final m = mid?.trim();
    if (m != null && m.isNotEmpty && !isSynthetic(m)) return m;
    final i = id.trim();
    return i.isNotEmpty && !isSynthetic(i) ? i : null;
  }
}

@immutable
class CatalogAlbumSummary {
  const CatalogAlbumSummary({
    required this.id, this.mid, required this.name, this.artistName = '',
    this.artistId, this.picUrl, this.publishTime, this.trackCount = 0,
    this.company, this.source = MusicSources.wy,
  });

  final String id, name, artistName, source;
  final String? mid, artistId, picUrl, publishTime, company;
  final int trackCount;

  CatalogAlbumSummary withArtist(String artist, String artistId) => CatalogAlbumSummary(
    id: id, mid: mid, name: name, source: source, artistName: artist,
    artistId: artistId, picUrl: picUrl, publishTime: publishTime,
    trackCount: trackCount, company: company,
  );}

@immutable
class CatalogArtistSummary {
  const CatalogArtistSummary({
    required this.id, this.mid, required this.name, this.alias,
    this.picUrl, this.musicCount = 0, this.albumCount = 0, this.source = MusicSources.wy,
  });

  final String id, name, source;
  final String? mid, alias, picUrl;
  final int musicCount, albumCount;

}

@immutable
class CatalogAlbumDetail {
  const CatalogAlbumDetail({required this.album, this.description, this.tracks = const <MusicInfo>[]});
  final CatalogAlbumSummary album;
  final String? description;
  final List<MusicInfo> tracks;

}

@immutable
class CatalogArtistDetail {
  const CatalogArtistDetail({
    required this.artist, this.description,
    this.hotTracks = const <MusicInfo>[], this.albums = const <CatalogAlbumSummary>[],
  });
  final CatalogArtistSummary artist;
  final String? description;
  final List<MusicInfo> hotTracks;
  final List<CatalogAlbumSummary> albums;

  CatalogArtistDetail withMusic(List<MusicInfo> tracks, List<CatalogAlbumSummary> releases) =>
      CatalogArtistDetail(artist: artist, description: description, hotTracks: tracks, albums: releases);
}

@immutable
class CatalogSpotlight {
  const CatalogSpotlight({
    this.source = MusicSources.wy,
    this.newAlbums = const <CatalogAlbumSummary>[],
    this.newSongs = const <MusicInfo>[],
    this.hotArtists = const <CatalogArtistSummary>[],
  });
  final String source;
  final List<CatalogAlbumSummary> newAlbums;
  final List<MusicInfo> newSongs;
  final List<CatalogArtistSummary> hotArtists;
  bool get isNotEmpty => newAlbums.isNotEmpty || newSongs.isNotEmpty || hotArtists.isNotEmpty;
}

@immutable
class CatalogSearchPage<T> {
  const CatalogSearchPage({
    this.list = const <Never>[], this.total = 0, this.hasMore = false, this.source = MusicSources.wy,
  });
  final List<T> list;
  final int total;
  final bool hasMore;
  final String source;
}

final RegExp _primaryArtistSep = RegExp(r'[、/&,，]|\bfeat\.', caseSensitive: false);
final RegExp _invalidQqCover = RegExp(r'M000(?:null|undefined|0|空)?\.(?:jpg|jpeg|png)$', caseSensitive: false);
final RegExp _singleQuotedToken = RegExp('"(?:\\\\.|[^"\\\\])*"|\'((?:\\\\.|[^\\\\])*?)\'(?=\\s*[:,}\\]])');

String extractPrimaryArtistName(String singer) => singer.trim().split(_primaryArtistSep).first.trim();

bool matchesCatalogArtist(String name, String credits) {
  final primary = extractPrimaryArtistName(name);
  if (primary.isEmpty) return false;
  if (name.trim().toLowerCase() == credits.trim().toLowerCase()) return true;
  final pLower = primary.toLowerCase();
  return credits.split(_primaryArtistSep).any((s) => s.trim().toLowerCase() == pLower);
}

String? normalizeCatalogCoverUrl(String? raw, {int size = 500}) {
  final value = raw?.trim();
  if (value == null || value.isEmpty) return null;
  final lower = value.toLowerCase();
  final String secured;
  if (lower.startsWith('http://')) {
    secured = 'https://${value.substring(7)}';
  } else if (value.startsWith('//')) {
    secured = 'https:$value';
  } else if (lower.startsWith('https://')) {
    secured = value;
  } else {
    return null;
  }
  final encoded = secured.replaceAll(' ', '%20').replaceAll('|', '%7C');
  final uri = Uri.tryParse(encoded.replaceAll('{size}', '$size'));
  if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty || _invalidQqCover.hasMatch(uri.path)) return null;
  final host = uri.host.toLowerCase();
  return (host == 'kugou.com' || host.endsWith('.kugou.com')) ? encoded.replaceAll('{size}', '400') : uri.toString();
}

/// Decodes catalog JSON payloads, normalizing Kuwo single-quoted pseudo-JSON.
CatalogJson parseCatalogJson(String raw, String source) {
  final text = raw.trim().replaceFirst(RegExp(r'^﻿'), '');
  final input = source == MusicSources.kw && text.contains("'") ? _fixSingleQuotes(text) : text;
  final decoded = jsonDecode(input);
  if (decoded is! Map) throw const FormatException('Expected catalog JSON object');
  return decoded.cast<String, Object?>();
}

String _fixSingleQuotes(String text) => text.replaceAllMapped(_singleQuotedToken, (m) {
  final quoted = m.group(1);
  if (quoted == null) return m.group(0)!;
  final escaped = quoted.replaceAllMapped(RegExp(r'\\.|"'), (inner) => switch (inner.group(0)) {
    r"\'" => "'",
    '"' => r'\"',
    final other => other!,
  });
  return '"$escaped"';
});

String? catalogResponseError(CatalogJson? root, String source) {
  if (root == null) return null;
  return switch (source) {
    MusicSources.wy => _nonMatchingCode(root, const ['code'], const {'200'}),
    MusicSources.tx => _nonMatchingCode(root, const ['code'], const {'0'}) ??
        _nonMatchingCode(_obj(root, const ['req', 'new_album', 'new_song', 'singer_list']), const ['code'], const {'0'}),
    MusicSources.kg => _nonMatchingCode(root, const ['status'], const {'1'}) ??
        _nonMatchingCode(root, const ['error_code', 'errcode'], const {'0'}),
    MusicSources.mg => _nonMatchingCode(root, const ['code'], const {'000000', '0', '200'}),
    _ => null,
  };
}

String? _nonMatchingCode(CatalogJson? obj, List<String> keys, Set<String> allowed) {
  final value = _text(obj, keys);
  return value != null && !allowed.contains(value) ? value : null;
}

List<T> distinctCatalogBy<T, K>(Iterable<T> items, K Function(T) keyOf) {
  final seen = <K>{};
  return List<T>.unmodifiable([for (final item in items) if (seen.add(keyOf(item))) item]);
}

List<CatalogAlbumSummary> parseCatalogAlbums(String source, CatalogJson? root) => distinctCatalogBy(
  _catalogRows(source, root, artist: false).map((r) => _parseAlbum(source, r)).whereType<CatalogAlbumSummary>(),
  (a) => a.id,
);

List<CatalogArtistSummary> parseCatalogArtists(String source, CatalogJson? root) => distinctCatalogBy(
  _catalogRows(source, root, artist: true).map((r) => _parseArtist(source, r)).whereType<CatalogArtistSummary>(),
  (a) => a.id,
);

CatalogSearchPage<CatalogAlbumSummary> parseCatalogAlbumPage(String source, CatalogJson? root, int page, int limit) =>
    _searchPage(source, root, page, limit, false, parseCatalogAlbums(source, root));

CatalogSearchPage<CatalogArtistSummary> parseCatalogArtistPage(String source, CatalogJson? root, int page, int limit) =>
    _searchPage(source, root, page, limit, true, parseCatalogArtists(source, root));

CatalogAlbumDetail parseCatalogAlbumDetail(CatalogAlbumSeed seed, CatalogJson? info, CatalogJson? songs) {
  final data = _moduleData(seed.source, info, artist: false);
  final row = _obj(data, const ['album', 'basicInfo', 'albumInfo']) ?? data;
  final parsed = row == null ? null : _parseAlbum(seed.source, row, fallbackId: seed.id);
  final album = CatalogAlbumSummary(
    id: seed.id, source: seed.source, mid: parsed?.mid ?? seed.mid,
    name: parsed?.name ?? seed.name,
    artistName: _nonEmpty(parsed?.artistName) ?? seed.artistName,
    artistId: parsed?.artistId ?? seed.artistId, picUrl: parsed?.picUrl ?? _cover(row) ?? seed.picUrl,
    publishTime: parsed?.publishTime ?? seed.publishTime,
    trackCount: (parsed?.trackCount ?? 0) > 0 ? parsed!.trackCount : seed.trackCount,
    company: parsed?.company ?? seed.company,
  );
  final desc = _text(row, const ['description', 'desc', 'intro', 'info', 'summary']) ?? _text(data, const ['description', 'desc']);
  return CatalogAlbumDetail(album: album, description: desc, tracks: parseCatalogTracks(seed.source, songs, album: album));
}

CatalogArtistDetail parseCatalogArtistDetail(CatalogArtistSeed seed, CatalogJson? info, CatalogJson? songs, CatalogJson? albums) {
  final data = _moduleData(seed.source, info, artist: true);
  final row = _obj(data, const ['artist', 'singer', 'singerInfo', 'singer_info', 'basicInfo']) ?? data;
  final parsed = row == null ? null : _parseArtist(seed.source, row, fallbackId: seed.id);
  final artist = CatalogArtistSummary(
    id: seed.id, source: seed.source, name: parsed?.name ?? seed.name,
    mid: parsed?.mid ?? seed.mid, alias: parsed?.alias ?? seed.alias,
    picUrl: (parsed == null ? _cover(row) : parsed.picUrl) ?? seed.picUrl,
    musicCount: parsed != null && parsed.musicCount > 0 ? parsed.musicCount : seed.musicCount,
    albumCount: parsed != null && parsed.albumCount > 0 ? parsed.albumCount : seed.albumCount,
  );
  final parsedTracks = parseCatalogTracks(seed.source, songs);
  final tracks = parsedTracks.isNotEmpty ? parsedTracks : parseCatalogTracks(seed.source, info);
  final releases = parseCatalogAlbums(seed.source, albums)
      .map((a) => a.withArtist(a.artistName.isEmpty ? artist.name : a.artistName, a.artistId ?? artist.id))
      .toList(growable: false);
  final desc = _text(row, const ['briefDesc', 'desc', 'description', 'intro', 'info', 'summary']) ?? _text(data, const ['desc', 'description']);
  return CatalogArtistDetail(artist: artist, description: desc, hotTracks: tracks, albums: releases);
}

List<MusicInfo> parseCatalogTracks(String source, CatalogJson? root, {CatalogAlbumSummary? album}) {
  final data = _moduleData(source, root, artist: false);
  final rows = switch (source) {
    MusicSources.wy => _rows(data, const ['songs', 'hotSongs', 'data']),
    MusicSources.tx => _rows(data, const ['songList', 'songlist', 'list', 'songs']),
    MusicSources.kw => _rows(data, const ['musiclist', 'abslist', 'list']),
    MusicSources.kg => _rows(data, const ['info', 'list', 'lists', 'songs']),
    MusicSources.mg => _rows(_obj(data, const ['columnInfo']), const ['contents']).ifEmpty(() => _rows(data, const ['songList', 'songs', 'list'])),
    _ => const <CatalogJson>[],
  };
  return distinctCatalogBy(
    rows.map((r) => _parseTrack(source, _obj(r, const ['songInfo', 'songinfo', 'musicData', 'objectInfo']) ?? r, album)).whereType<MusicInfo>(),
    (t) => t.id,
  );
}

CatalogSearchPage<T> _searchPage<T>(String source, CatalogJson? root, int page, int limit, bool artist, List<T> list) {
  final data = _moduleData(source, root, artist: artist);
  final count = switch (source) {
    MusicSources.wy => _number(data, [artist ? 'artistCount' : 'albumCount']),
    MusicSources.tx => _number(_obj(data, const ['meta']), const ['sum', 'total']) ??
        _number(_qqSearchCategory(data, artist: artist), const ['total', 'sum']),
    MusicSources.kw || MusicSources.kg || MusicSources.mg => _number(data, const ['total', 'TOTAL', 'totalCount', 'count']),
    _ => null,
  };
  final end = page * limit;
  final total = count ?? (list.isEmpty ? 0 : (end - limit + list.length).clamp(0, maxCatalogTotal));
  final moreFlag = _text(data, const ['more', 'hasMore'])?.toLowerCase();
  final hasMore = moreFlag == 'true' ? true : (moreFlag == 'false' ? false : (count != null ? count > end : list.length >= limit));
  return CatalogSearchPage<T>(list: list, total: total, hasMore: hasMore, source: source);
}

CatalogJson? _moduleData(String source, CatalogJson? root, {required bool artist}) => switch (source) {
  MusicSources.wy => _obj(root, const ['result']) ?? root,
  MusicSources.tx => _obj(_obj(root, const ['req', 'new_album', 'new_song', 'singer_list', 'search']), const ['data']) ?? _obj(root, const ['data']) ?? root,
  MusicSources.kw || MusicSources.kg => _obj(root, const ['data']) ?? root,
  MusicSources.mg => _obj(root, [artist ? 'singerResultData' : 'albumResultData']) ?? _obj(root, const ['data']) ?? root,
  _ => root,
};

CatalogJson? _qqSearchCategory(CatalogJson? data, {required bool artist}) =>
    _obj(_obj(data, const ['body']), [artist ? 'singer' : 'album']);

List<CatalogJson> _catalogRows(String source, CatalogJson? root, {required bool artist}) {
  final data = _moduleData(source, root, artist: artist);
  return switch (source) {
    MusicSources.wy => _rows(data, artist ? const ['artists'] : const ['albums', 'hotAlbums']),
    MusicSources.tx => _rows(_qqSearchCategory(data, artist: artist), const ['list']).ifEmpty(
      () => _rows(data, artist ? const ['singerlist', 'singerList', 'list'] : const ['albums', 'albumlist', 'albumList', 'list']),
    ),
    MusicSources.kw => _rows(data, artist ? const ['abslist', 'artistlist', 'list'] : const ['abslist', 'albumlist', 'list']),
    MusicSources.kg => _rows(data, const ['info', 'list', 'lists']),
    MusicSources.mg => _rows(data, artist ? const ['result', 'singers', 'singerList', 'list'] : const ['result', 'albums', 'albumList', 'albumInfoList', 'list']),
    _ => const <CatalogJson>[],
  };
}

CatalogAlbumSummary? _parseAlbum(String source, CatalogJson row, {String? fallbackId}) {
  final data = _obj(row, const ['albumInfo', 'album_info']) ?? row;
  final mid = _text(data, const ['albumMid', 'albumMID', 'album_mid', 'mid']);
  final id = _validCatalogId(_text(data, const ['albumId', 'albumID', 'ALBUMID', 'albumid', 'album_id', 'id'])) ?? mid ?? fallbackId;
  final name = _text(data, const ['albumName', 'albumname', 'album_name', 'ALBUM', 'ALBUMNAME', 'name', 'NAME', 'title']);
  if (id == null || name == null) return null;
  final credits = _credits(data);
  final date = _text(data, const ['publishTime', 'publish_date', 'publicTime', 'pubTime', 'pubtime', 'publish_time', 'RELEASEDATE', 'releaseDate']);
  final parsedDate = source == MusicSources.wy && date != null ? int.tryParse(date) : null;
  return CatalogAlbumSummary(
    id: id, mid: mid, name: name, artistName: _singerName(data, credits) ?? '',
    artistId: _text(credits.firstOrNull, const ['id', 'artistId', 'singerId', 'mid']) ?? _text(data, const ['artistid', 'ARTISTID', 'artistId', 'singerid', 'singerId']),
    picUrl: _cover(data) ?? (source == MusicSources.tx ? _qqCover('T002', mid) : null),
    publishTime: parsedDate == null ? date : _formatUtcDate(parsedDate) ?? date,
    trackCount: _number(data, const ['size', 'song_count', 'songCount', 'trackCount', 'songnum', 'SONGNUM', 'totalCount', 'songcount', 'total']) ?? 0,
    company: _text(data, const ['company', 'company_name', 'COMPANY', 'publishCompany']), source: source,
  );
}

CatalogArtistSummary? _parseArtist(String source, CatalogJson row, {String? fallbackId}) {
  final data = _obj(row, const ['singerInfo', 'singer_info']) ?? row;
  final mid = _text(data, const ['mid', 'singerMid', 'singerMID', 'singer_mid']);
  final id = _validCatalogId(_text(data, const ['artistId', 'artistid', 'ARTISTID', 'singerId', 'singerid', 'singerID', 'singer_id', 'id'])) ?? mid ?? fallbackId;
  final name = _text(data, const ['name', 'NAME', 'artistName', 'artist', 'ARTIST', 'singerName', 'singername', 'singer_name', 'title']);
  if (id == null || name == null) return null;
  final aliasList = _strings(data, 'alias');
  return CatalogArtistSummary(
    id: id, mid: mid, name: name,
    alias: _text(data, const ['alias', 'trans']) ?? (aliasList.isNotEmpty ? aliasList.join('、') : null),
    picUrl: _cover(data) ?? (source == MusicSources.tx ? _qqCover('T001', mid) : null),
    musicCount: _number(data, const ['musicSize', 'MUSICNUM', 'musicNum', 'songCount', 'songcount', 'song_num', 'SONGNUM']) ?? 0,
    albumCount: _number(data, const ['albumSize', 'albumCount', 'albumcount', 'album_num', 'ALBUMNUM']) ?? 0,
    source: source,
  );
}

MusicInfo? _parseTrack(String source, CatalogJson row, CatalogAlbumSummary? album) {
  final hash = source == MusicSources.kg ? _text(row, const ['hash', 'filehash', 'FileHash']) : null;
  if (source == MusicSources.kg && hash == null) return null;
  final id = switch (source) {
    MusicSources.wy => _text(row, const ['id']),
    MusicSources.tx => _text(row, const ['mid', 'songmid', 'songMid']),
    MusicSources.kw => _text(row, const ['id', 'MUSICRID', 'musicrid', 'rid'])?.replaceFirst(RegExp(r'^MUSIC_'), ''),
    MusicSources.kg => _text(row, const ['audio_id', 'audioid', 'Audioid', 'audioId', 'songid']) ?? hash,
    MusicSources.mg => _text(row, const ['songId', 'id']),
    _ => null,
  };
  final filename = _text(row, const ['filename', 'fileName', 'FileName']);
  final name = _text(row, const ['title', 'name', 'SONGNAME', 'songname', 'songName', 'audio_name']) ?? _substringAfter(filename, ' - ');
  if (id == null || id.isEmpty || name == null) return null;
  final singer = _singerName(row, _credits(row)) ?? _nonEmpty(_substringBefore(filename, ' - ')) ?? album?.artistName ?? '';
  final release = _obj(row, const ['al', 'album']) ?? _rows(row, const ['albums']).firstOrNull;
  final albumMid = source == MusicSources.tx ? (_text(release, const ['mid']) ?? _text(row, const ['albumMid', 'albummid']) ?? album?.mid) : null;
  final cover = _cover(release) ?? _cover(row) ?? album?.picUrl ?? (source == MusicSources.tx ? _qqCover('T002', albumMid) : null);
  final qualities = _trackQualities(source, row, hash);
  final file = _obj(row, const ['file']);
  return MusicInfo(
    id: source == MusicSources.kg ? '${id}_$hash' : '${source}_$id', name: name, singer: singer, source: source,
    interval: _trackInterval(source, row),
    meta: MusicMeta(
      songId: id, id: source == MusicSources.tx ? _text(row, const ['id', 'songid', 'songId']) : null,
      albumId: albumMid ?? _text(release, const ['id', 'albumId']) ?? _text(row, const ['albumId', 'albumid', 'ALBUMID', 'album_id']) ?? album?.id,
      albumName: _text(release, const ['name', 'title']) ?? _text(row, const ['albumName', 'albumname', 'ALBUM', 'album', 'remark']) ?? album?.name ?? '',
      albumMid: albumMid, picUrl: cover, hash: hash,
      strMediaMid: source == MusicSources.tx ? (_text(file, const ['media_mid', 'mediaMid']) ?? _text(row, const ['strMediaMid', 'media_mid']) ?? id) : null,
      copyrightId: _text(row, const ['copyrightId']), lrcUrl: _text(row, const ['lrcUrl', 'lyricUrl']),
      mrcUrl: _text(row, const ['mrcUrl']), trcUrl: _text(row, const ['trcUrl']), qualitys: qualities,
      qualityMap: Map<String, Map<String, String?>>.unmodifiable({
        for (final q in qualities) q.type: Map<String, String?>.unmodifiable({'size': _nonEmpty(q.size), 'hash': q.hash}),
      }),
    ),
  );
}

List<QualityItem> _trackQualities(String source, CatalogJson row, String? hash) => switch (source) {
  MusicSources.wy => [
    for (final (f, t) in const [('l', '128k'), ('m', '192k'), ('h', '320k'), ('sq', 'flac'), ('hr', 'flac24bit')])
      if (_obj(row, [f, '${f}Music']) case final q?) QualityItem(type: t, size: _text(q, const ['size']) ?? ''),
  ],
  MusicSources.tx => [
    for (final (f, t) in const [('size_128mp3', '128k'), ('size_320mp3', '320k'), ('size_flac', 'flac'), ('size_hires', 'flac24bit')])
      if (_text(_obj(row, const ['file']) ?? row, [f]) case final s?) if ((int.tryParse(s) ?? 0) > 0) QualityItem(type: t, size: s),
  ],
  MusicSources.kw => _kwQualities(row),
  MusicSources.kg => _kgQualities(row, hash),
  MusicSources.mg => _mgQualities(row),
  _ => const <QualityItem>[],
};

List<QualityItem> _kwQualities(CatalogJson row) {
  final formats = (_text(row, const ['formats', 'FORMATS']) ?? '').toUpperCase().split('|').toSet();
  const pairs = [('MP3128', '128k'), ('MP3192', '192k'), ('MP3H', '320k'), ('ALFLAC', 'flac'), ('HIRFLAC', 'flac24bit')];
  return [for (final (k, type) in pairs) if (formats.contains(k)) QualityItem(type: type)];
}

List<QualityItem> _kgQualities(CatalogJson row, String? hash) {
  final specs = [
    ('128k', hash, const ['filesize', 'FileSize']),
    ('320k', _text(row, const ['320hash', 'hqhash', 'HQFileHash']), const ['320filesize', 'hqfilesize', 'HQFileSize']),
    ('flac', _text(row, const ['sqhash', 'SQFileHash']), const ['sqfilesize', 'SQFileSize']),
    ('flac24bit', _text(row, const ['reshash', 'ResFileHash', 'hash_high']), const ['resfilesize', 'ResFileSize', 'filesize_high']),
  ];
  return [for (final (type, h, keys) in specs) if (h != null) QualityItem(type: type, size: _text(row, keys) ?? '', hash: h)];
}

List<QualityItem> _mgQualities(CatalogJson row) {
  final out = <QualityItem>[];
  for (final item in _rows(row, const ['newRateFormats', 'audioFormats'])) {
    final type = switch (_text(item, const ['formatType'])) {
      'PQ' => '128k', 'HQ' => '320k', 'SQ' => 'flac', 'ZQ' => 'flac24bit', _ => null,
    };
    if (type != null) out.add(QualityItem(type: type, size: _text(item, const ['size', 'androidSize']) ?? ''));
  }
  return distinctCatalogBy(out, (q) => q.type);
}

String? _trackInterval(String source, CatalogJson row) {
  final raw = _text(row, const ['dt', 'duration', 'DURATION', 'Duration', 'interval', 'length']);
  if (raw == null) return null;
  if (raw.contains(':')) return raw;
  final seconds = int.tryParse(raw);
  if (seconds == null || seconds < 0) return null;
  final whole = source == MusicSources.wy ? seconds ~/ 1000 : seconds;
  return '${(whole ~/ 60).toString().padLeft(2, '0')}:${(whole % 60).toString().padLeft(2, '0')}';
}

String? _formatUtcDate(int ms) {
  const dateTimeLimitMs = 8640000000000000;
  if (ms < -dateTimeLimitMs || ms > dateTimeLimitMs) return null;
  final dt = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  return '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
}

String? _qqCover(String kind, String? mid) =>
    (mid != null && RegExp(r'^[A-Za-z0-9]+$').hasMatch(mid))
        ? normalizeCatalogCoverUrl('https://y.gtimg.cn/music/photo_new/${kind}R500x500M000$mid.jpg')
        : null;

String? _cover(CatalogJson? obj) => normalizeCatalogCoverUrl(
  _text(obj, const ['picUrl', 'coverUrl', 'imgurl', 'imgUrl', 'pic', 'PIC', 'ALBUMPIC', 'img', 'hts_img', 'img3', 'img2', 'img1', 'albumPic', 'singerPic']) ??
      _text(_rows(obj, const ['imgItems', 'albumImgs']).firstOrNull, const ['img', 'url']),
);

List<CatalogJson> _credits(CatalogJson row) =>
    _rows(row, const ['ar', 'artists', 'singer', 'singer_list', 'singers', 'singerList', 'singerlist', 'authors', 'Singers']).ifEmpty(
      () => _obj(row, const ['artist', 'singer']) == null ? const [] : [_obj(row, const ['artist', 'singer'])!],
    );

String? _singerName(CatalogJson row, List<CatalogJson> credits) {
  final joined = credits.map((c) => _text(c, const ['name', 'artistName', 'singerName', 'singername', 'singer_name', 'author_name', 'title'])).whereType<String>().join('、');
  return joined.trim().isNotEmpty ? joined : _text(row, const ['singername', 'singerName', 'author_name', 'artist_name', 'author', 'artist', 'ARTIST', 'singer']);
}

String? _validCatalogId(String? value) => value == '0' ? null : value;

CatalogJson? _obj(CatalogJson? map, List<String> keys) {
  if (map == null) return null;
  for (final k in keys) {
    if (map[k] case final Map v) return v.cast<String, Object?>();
  }
  return null;
}

List<CatalogJson> _rows(CatalogJson? map, List<String> keys) {
  if (map == null) return const <CatalogJson>[];
  for (final k in keys) {
    if (map[k] case final List v) {
      final items = v.whereType<Map>().map((e) => e.cast<String, Object?>()).toList(growable: false);
      if (items.isNotEmpty) return items;
    }
  }
  return const <CatalogJson>[];
}

List<String> _strings(CatalogJson? map, String key) => switch (map?[key]) {
  final List v => [for (final item in v) if (item is String && item.trim().isNotEmpty) item.trim()],
  _ => const <String>[],
};

int? _number(CatalogJson? map, List<String> keys) {
  final value = int.tryParse(_text(map, keys) ?? '', radix: 10);
  return value != null && value >= 0 && value <= maxCatalogTotal ? value : null;
}

String? _text(CatalogJson? map, List<String> keys) {
  if (map == null) return null;
  for (final k in keys) {
    final v = map[k];
    if (v == null || v is Map || v is List) continue;
    final s = v.toString().trim();
    if (s.isNotEmpty && s.toLowerCase() != 'null' && s.toLowerCase() != 'undefined') return s;
  }
  return null;
}

String? _nonEmpty(String? v) => v != null && v.trim().isNotEmpty ? v.trim() : null;
String? _substringAfter(String? s, String d) => s == null || !s.contains(d) ? s : s.substring(s.indexOf(d) + d.length);
String? _substringBefore(String? s, String d) => s == null || !s.contains(d) ? null : s.substring(0, s.indexOf(d));

extension _ListFallback<T> on List<T> {
  List<T> ifEmpty(List<T> Function() fallback) => isEmpty ? fallback() : this;
}
