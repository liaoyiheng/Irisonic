import 'dart:async';
import 'dart:io';

import '../async/cancel_token.dart';
import '../model/music_info.dart';
import '../sdk/catalog_port.dart';
import 'audio_clock.dart';
import 'audio_port.dart';

/// Optional hook for resolving completed local downloads before online lookup.
typedef CompletedDownloadLookup =
    Future<ResolvedAudio?> Function(MusicInfo track, CancelToken cancel);

/// Resolves playable URIs for [MusicInfo] tracks using the desktop ladder:
/// local path -> completed download -> active user source -> cross-source SDK fallback.
class TrackUrlResolver {
  TrackUrlResolver({
    required this._userSource,
    this._catalog,
    this._lookupCompletedDownload,
    bool Function(String path)? fileExists,
    this._scriptContentHashProvider,
    this._clock = const AudioClock(),
    this._onLog,
  }) : _fileExists = fileExists ?? _defaultFileExists;

  static const Duration initWaitTimeout = Duration(seconds: 5);
  static const Duration primaryBudget = Duration(seconds: 22);
  static const Duration primaryCandidateTimeout = Duration(seconds: 14);
  static const Duration fallbackBudget = Duration(seconds: 36);
  static const Duration fallbackSearchTimeout = Duration(seconds: 12);
  static const Duration fallbackCandidateTimeout = Duration(seconds: 12);
  static const Duration urlCacheTtl = Duration(minutes: 20);
  static const int maxCandidatesPerSource = 2;
  static const int maxFallbackSources = 3;
  static const int maxFallbackSearchItems = 20;
  static const int maxOtherSourceCacheEntries = 20;

  static const List<String> terminalErrorWords = <String>[
    '所有音源均失败',
    '不支持',
    '未启用',
    '无法获取',
    '版权',
    '付费',
    '不存在',
    '无可用',
  ];

  final UserSourcePort _userSource;
  final CatalogPort? _catalog;
  final CompletedDownloadLookup? _lookupCompletedDownload;
  final bool Function(String path) _fileExists;
  final String Function()? _scriptContentHashProvider;
  final AudioClock _clock;
  final void Function(String message)? _onLog;

  final Map<String, _UrlCacheEntry> _urlCache = <String, _UrlCacheEntry>{};
  final Map<String, List<MusicInfo>> _otherSourceCache =
      <String, List<MusicInfo>>{};

  int get cacheEntryCount => _urlCache.length;

  /// Clears cached URLs for [trackId] (and cross-source aliases for [trackId]).
  void invalidateTrack(String trackId) {
    _urlCache.removeWhere(
      (_, entry) =>
          entry.originalTrackId == trackId || entry.audio.trackId == trackId,
    );
    _otherSourceCache.removeWhere((key, _) => key.endsWith('_$trackId'));
  }

  /// Clears all cached URL and cross-source search entries.
  void clearCache() {
    _urlCache.clear();
    _otherSourceCache.clear();
  }

  /// Computes candidate qualities along `flac24bit -> flac -> 320k -> 128k`
  /// downward only, intersecting script support and track-declared qualities
  /// (allowing `128k` if the track declares no qualities), capped at 2.
  static List<String> selectCandidateQualities({
    required MusicInfo track,
    required AudioQuality preferred,
    required Iterable<String> scriptSupportedQualities,
  }) {
    final supported = scriptSupportedQualities
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
    final advertised = <String>{
      for (final key in track.meta.qualityMap.keys)
        if (key.trim().isNotEmpty) key.trim(),
      for (final item in track.meta.qualitys)
        if (item.type.trim().isNotEmpty) item.type.trim(),
    };
    final allowedByTrack = advertised.isEmpty
        ? const <String>{'128k'}
        : advertised;

    final out = <String>[];
    for (final quality in AudioQuality.fallbackOrder(preferred)) {
      if (supported.isNotEmpty && !supported.contains(quality)) continue;
      if (!allowedByTrack.contains(quality)) continue;
      out.add(quality);
      if (out.length >= maxCandidatesPerSource) break;
    }
    return out;
  }

  /// Resolves a playable [ResolvedAudio] for [track], or `null` if unavailable.
  /// Throws [CancelledException] if [cancel] is triggered.
  Future<ResolvedAudio?> resolve(
    MusicInfo track, {
    bool isRefresh = false,
    AudioQuality preferredQuality = AudioQuality.flac,
    bool skipLocalDownload = false,
    bool autoFallbackSource = true,
    CancelToken? cancel,
    void Function(String message)? onStatus,
  }) async {
    final token = cancel ?? CancelToken();
    token.throwIfCancelled();

    final local = _tryLocalPath(track, onStatus);
    if (local != null) return local;
    if (track.source == MusicSources.local) return null;

    if (!isRefresh && !skipLocalDownload && _lookupCompletedDownload != null) {
      final downloaded = await _lookupCompletedDownload(track, token);
      token.throwIfCancelled();
      if (downloaded != null) return downloaded;
    }

    if (isRefresh) invalidateTrack(track.id);

    final readyStatus = await _awaitUserSourceInit(token);
    token.throwIfCancelled();
    if (!readyStatus.initialized || readyStatus.activeScriptId == null) {
      return null;
    }

    final scriptNamespace = _scriptNamespace(readyStatus);
    final primary = await _clock.runWithTimeout<ResolvedAudio?>(
      () => _tryResolveOnSource(
        track: track,
        aliasTrackId: track.id,
        preferred: preferredQuality,
        scriptNamespace: scriptNamespace,
        status: readyStatus,
        isRefresh: isRefresh,
        attemptTimeout: primaryCandidateTimeout,
        stopAfterTimeout: true,
        cancel: token,
      ),
      primaryBudget,
      cancel: token,
    );
    token.throwIfCancelled();
    if (primary != null || !autoFallbackSource) return primary;

    return _clock.runWithTimeout<ResolvedAudio?>(
      () => _resolveCrossSourceFallback(
        track: track,
        preferred: preferredQuality,
        scriptNamespace: scriptNamespace,
        status: readyStatus,
        isRefresh: isRefresh,
        cancel: token,
        onStatus: onStatus,
      ),
      fallbackBudget,
      cancel: token,
    );
  }

  ResolvedAudio? _tryLocalPath(
    MusicInfo track,
    void Function(String message)? onStatus,
  ) {
    final filePath = track.meta.filePath?.trim();
    if (filePath == null || filePath.isEmpty) return null;
    if (_fileExists(filePath)) {
      return ResolvedAudio(
        uri: filePath,
        qualityKey: 'local',
        qualityBadge: '本地',
        provider: MusicSources.local,
        trackId: track.id,
      );
    }
    if (track.source == MusicSources.local) {
      onStatus?.call('本地文件不可用，请重新关联本地文件');
    }
    return null;
  }

  Future<UserSourceStatus> _awaitUserSourceInit(CancelToken token) async {
    final current = _userSource.status.value;
    if (current.initialized && current.activeScriptId != null) return current;
    final result = await _clock.runWithTimeout<UserSourceStatus>(
      () => _userSource.awaitInitialized(timeout: initWaitTimeout),
      initWaitTimeout,
      cancel: token,
    );
    return result ?? _userSource.status.value;
  }

  Future<ResolvedAudio?> _resolveCrossSourceFallback({
    required MusicInfo track,
    required AudioQuality preferred,
    required String scriptNamespace,
    required UserSourceStatus status,
    required bool isRefresh,
    required CancelToken cancel,
    void Function(String message)? onStatus,
  }) async {
    onStatus?.call('当前源不可用，正在自动换源...');
    final candidates = await _findAlternateSources(track, cancel);
    cancel.throwIfCancelled();

    var triedSources = 0;
    for (final candidate in candidates) {
      cancel.throwIfCancelled();
      if (triedSources >= maxFallbackSources) break;
      triedSources++;
      onStatus?.call('正在尝试自动换源：${MusicSources.displayName(candidate.source)}...');
      if (isRefresh) invalidateTrack(candidate.id);
      final resolved = await _tryResolveOnSource(
        track: candidate,
        aliasTrackId: track.id,
        preferred: preferred,
        scriptNamespace: scriptNamespace,
        status: status,
        isRefresh: isRefresh,
        attemptTimeout: fallbackCandidateTimeout,
        stopAfterTimeout: false,
        cancel: cancel,
      );
      if (resolved != null) return resolved;
    }
    return null;
  }

  Future<List<MusicInfo>> _findAlternateSources(
    MusicInfo track,
    CancelToken cancel,
  ) async {
    final cacheKey = '${track.source}_${track.id}';
    final cached = _otherSourceCache[cacheKey];
    if (cached != null) return _filterSupportedAlternates(track, cached);
    if (_catalog == null) return const <MusicInfo>[];

    final query = track.singer.trim().isEmpty
        ? track.name.trim()
        : '${track.name.trim()} ${track.singer.trim()}';
    if (query.isEmpty) return const <MusicInfo>[];

    try {
      final raw = await _clock.runWithTimeout<JsonObject>(
        () => _catalog.dispatch('searchMusic', <String, Object?>{
          'source': MusicSources.all,
          'keyword': query,
          'page': 1,
          'limit': maxFallbackSearchItems,
        }),
        fallbackSearchTimeout,
        cancel: cancel,
      );
      cancel.throwIfCancelled();
      final matches = _decodeAndFilterSearchMatches(track, raw);
      if (matches.isNotEmpty && !cancel.isCancelled) {
        _otherSourceCache[cacheKey] = matches;
        if (_otherSourceCache.length > maxOtherSourceCacheEntries) {
          _otherSourceCache.remove(_otherSourceCache.keys.first);
        }
      }
      return _filterSupportedAlternates(track, matches);
    } on CancelledException {
      rethrow;
    } on Object catch (error) {
      _onLog?.call('Cross-source search failed for ${track.id}: $error');
      return const <MusicInfo>[];
    }
  }

  List<MusicInfo> _decodeAndFilterSearchMatches(
    MusicInfo original,
    JsonObject? raw,
  ) {
    final rawList = raw?['list'];
    if (rawList is! List) return const <MusicInfo>[];
    final targetName = original.name.trim().toLowerCase();
    final out = <MusicInfo>[];
    for (final item in rawList) {
      if (out.length >= maxFallbackSearchItems) break;
      if (item is! Map) continue;
      final candidate = MusicInfo.fromJson(
        item.map((k, v) => MapEntry(k.toString(), v)),
      );
      if (candidate.id.isEmpty || candidate.source == original.source) continue;
      if (targetName.isNotEmpty &&
          candidate.name.trim().toLowerCase() != targetName) {
        continue;
      }
      out.add(candidate);
    }
    return out;
  }

  List<MusicInfo> _filterSupportedAlternates(
    MusicInfo original,
    List<MusicInfo> candidates,
  ) {
    final seenSources = <String>{original.source};
    final out = <MusicInfo>[];
    for (final candidate in candidates) {
      if (!seenSources.add(candidate.source)) continue;
      if (!_userSource.supportsAction(candidate.source, 'musicUrl')) continue;
      out.add(candidate);
      if (out.length >= maxFallbackSources) break;
    }
    return out;
  }

  Future<ResolvedAudio?> _tryResolveOnSource({
    required MusicInfo track,
    required String aliasTrackId,
    required AudioQuality preferred,
    required String scriptNamespace,
    required UserSourceStatus status,
    required bool isRefresh,
    required Duration attemptTimeout,
    required bool stopAfterTimeout,
    required CancelToken cancel,
  }) async {
    final supported = status.supportedSources[track.source] ?? const <String>[];
    final qualities = selectCandidateQualities(
      track: track,
      preferred: preferred,
      scriptSupportedQualities: supported,
    );
    if (qualities.isEmpty) return null;

    if (!isRefresh) {
      final firstCached = _readCache(scriptNamespace, aliasTrackId, qualities.first);
      if (firstCached != null) return firstCached;
    }
    if (!_userSource.supportsAction(track.source, 'musicUrl')) return null;

    for (final quality in qualities) {
      cancel.throwIfCancelled();
      if (!isRefresh && quality != qualities.first) {
        final cached = _readCache(scriptNamespace, aliasTrackId, quality);
        if (cached != null) return cached;
      }

      final attempt = await _attemptCandidate(
        track: track,
        quality: quality,
        timeout: attemptTimeout,
        cancel: cancel,
      );
      if (attempt.terminalStop) return null;
      if (attempt.timedOut && stopAfterTimeout) return null;
      final url = attempt.url;
      if (url == null) continue;

      cancel.throwIfCancelled();
      final resolved = ResolvedAudio(
        uri: url,
        qualityKey: quality,
        qualityBadge: AudioQuality.fromKey(quality).badge,
        provider: track.source,
        trackId: track.id,
      );
      if (!cancel.isCancelled) {
        _writeCache(scriptNamespace, aliasTrackId, track.id, quality, resolved);
      }
      return resolved;
    }
    return null;
  }

  Future<({String? url, bool timedOut, bool terminalStop})> _attemptCandidate({
    required MusicInfo track,
    required String quality,
    required Duration timeout,
    required CancelToken cancel,
  }) async {
    try {
      var didTimeout = true;
      final url = await _clock.runWithTimeout<String?>(
        () async {
          final result = await _userSource.getMusicUrl(track, quality);
          didTimeout = false;
          return result;
        },
        timeout,
        cancel: cancel,
      );
      cancel.throwIfCancelled();
      if (didTimeout) {
        return (url: null, timedOut: true, terminalStop: false);
      }
      if (url == null || !_isHttpUrl(url)) {
        return (url: null, timedOut: false, terminalStop: false);
      }
      return (url: url, timedOut: false, terminalStop: false);
    } on CancelledException {
      rethrow;
    } on Object catch (error) {
      final message = error.toString();
      _onLog?.call('Resolve failed for ${track.id}/$quality');
      final isTerminal = terminalErrorWords.any(message.contains);
      return (url: null, timedOut: false, terminalStop: isTerminal);
    }
  }

  String _scriptNamespace(UserSourceStatus status) {
    final scriptId = status.activeScriptId ?? '';
    final contentHash = _scriptContentHashProvider?.call() ?? '';
    return '$scriptId:$contentHash';
  }

  ResolvedAudio? _readCache(
    String scriptNamespace,
    String trackId,
    String quality,
  ) {
    final key = _cacheKey(scriptNamespace, trackId, quality);
    final entry = _urlCache[key];
    if (entry == null) return null;
    if (!_clock.now().isBefore(entry.expiresAt)) {
      _urlCache.remove(key);
      return null;
    }
    return entry.audio;
  }

  void _writeCache(
    String scriptNamespace,
    String aliasTrackId,
    String candidateTrackId,
    String quality,
    ResolvedAudio audio,
  ) {
    final expiresAt = _clock.now().add(urlCacheTtl);
    final entry = _UrlCacheEntry(
      originalTrackId: aliasTrackId,
      audio: audio,
      expiresAt: expiresAt,
    );
    _urlCache[_cacheKey(scriptNamespace, candidateTrackId, quality)] = entry;
    if (aliasTrackId != candidateTrackId) {
      _urlCache[_cacheKey(scriptNamespace, aliasTrackId, quality)] = entry;
    }
  }

  static String _cacheKey(
    String scriptNamespace,
    String trackId,
    String quality,
  ) => '$scriptNamespace|$trackId|$quality';

  static bool _isHttpUrl(String url) {
    final lower = url.toLowerCase();
    return lower.startsWith('https://') || lower.startsWith('http://');
  }

  static bool _defaultFileExists(String path) {
    if (path.toLowerCase().startsWith('file://')) {
      final uri = Uri.tryParse(path);
      return uri != null && File.fromUri(uri).existsSync();
    }
    return File(path).existsSync();
  }
}

class _UrlCacheEntry {
  const _UrlCacheEntry({
    required this.originalTrackId,
    required this.audio,
    required this.expiresAt,
  });

  final String originalTrackId;
  final ResolvedAudio audio;
  final DateTime expiresAt;
}
