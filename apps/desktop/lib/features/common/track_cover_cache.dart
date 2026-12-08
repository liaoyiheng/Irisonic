import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../../core/model/music_info.dart';
import '../../core/sdk/catalog/catalog_parsers.dart';
import '../../core/sdk/catalog/online_catalog_client.dart';
import '../../core/sdk/catalog_port.dart';

/// Standard browser headers required by music CDNs (notably NetEase 126.net,
/// which returns HTTP 403 for Dart's default `Dart/3.x` User-Agent).
Map<String, String> coverImageHeaders(String url) {
  final lower = url.toLowerCase();
  return <String, String>{
    'User-Agent': OnlineCatalogClient.desktopUserAgent,
    if (lower.contains('126.net') || lower.contains('163.com'))
      'Referer': 'https://music.163.com/'
    else if (lower.contains('gtimg.cn') || lower.contains('qq.com'))
      'Referer': 'https://y.qq.com/',
  };
}

/// Bounded in-memory cache that lazily hydrates missing track covers (such as
/// KuGou leaderboard/playlist tracks whose list APIs omit `picUrl`) via SDK
/// `getPic` with capped concurrency.
class TrackCoverCache extends ChangeNotifier {
  TrackCoverCache(
    this._sdk, {
    this.maxEntries = 400,
    this.maxConcurrent = 3,
  });

  final CatalogPort _sdk;
  final int maxEntries;
  final int maxConcurrent;

  final LinkedHashMap<String, String> _cache = LinkedHashMap<String, String>();
  final Set<String> _queuedKeys = <String>{};
  final ListQueue<_CoverTask> _queue = ListQueue<_CoverTask>();
  int _active = 0;
  bool _disposed = false;

  static String keyOf(MusicInfo track) => '${track.source}:${track.id}';

  /// Returns an immediate normalized cover URL if known, or schedules a lazy
  /// `getPic` lookup for online tracks with missing `picUrl`.
  String? resolve(MusicInfo track) {
    final direct = normalizeCatalogCoverUrl(track.picUrl);
    if (direct != null) return direct;
    if (!MusicSources.online.contains(track.source)) return null;

    final key = keyOf(track);
    final cached = _cache[key];
    if (cached != null) {
      return cached.isEmpty ? null : cached;
    }
    if (!_disposed && _queuedKeys.add(key)) {
      _queue.add(_CoverTask(key: key, track: track));
      _pumpQueue();
    }
    return null;
  }

  /// Reads an already-cached URL without scheduling a new lookup.
  String? peek(MusicInfo track) {
    final direct = normalizeCatalogCoverUrl(track.picUrl);
    if (direct != null) return direct;
    final cached = _cache[keyOf(track)];
    return (cached == null || cached.isEmpty) ? null : cached;
  }

  void _pumpQueue() {
    while (!_disposed && _active < maxConcurrent && _queue.isNotEmpty) {
      final task = _queue.removeFirst();
      _active++;
      unawaited(_runTask(task));
    }
  }

  Future<void> _runTask(_CoverTask task) async {
    var resolved = '';
    try {
      final raw = await _sdk.dispatch('getPic', <String, Object?>{
        'source': task.track.source,
        'musicInfo': task.track.toJson(),
      });
      final rawUrl = raw['url'] as String?;
      resolved = normalizeCatalogCoverUrl(rawUrl) ?? '';
    } catch (_) {
      resolved = '';
    } finally {
      _active--;
      _queuedKeys.remove(task.key);
      if (!_disposed) {
        _store(task.key, resolved);
        if (resolved.isNotEmpty) {
          notifyListeners();
        }
        _pumpQueue();
      }
    }
  }

  void _store(String key, String value) {
    _cache.remove(key);
    _cache[key] = value;
    while (_cache.length > maxEntries) {
      _cache.remove(_cache.keys.first);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _queue.clear();
    _queuedKeys.clear();
    super.dispose();
  }
}

class _CoverTask {
  const _CoverTask({required this.key, required this.track});
  final String key;
  final MusicInfo track;
}
