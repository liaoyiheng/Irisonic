import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/core/async/cancel_token.dart';
import 'package:irisonic_desktop/core/audio/audio_port.dart';
import 'package:irisonic_desktop/core/audio/track_url_resolver.dart';
import 'package:irisonic_desktop/core/model/music_info.dart';
import 'package:irisonic_desktop/core/sdk/catalog_port.dart';

import 'audio_test_fakes.dart';

void main() {
  group('TrackUrlResolver', () {
    late FakeAudioClock clock;
    late FakeUserSourcePort userSource;
    late FakeCatalogPort catalog;
    late String scriptContentHash;
    late TrackUrlResolver resolver;

    setUp(() {
      clock = FakeAudioClock();
      userSource = FakeUserSourcePort();
      catalog = FakeCatalogPort();
      scriptContentHash = 'hash_v1';
      resolver = TrackUrlResolver(
        userSource: userSource,
        catalog: catalog,
        fileExists: (path) => path == r'C:\Music\local.flac',
        scriptContentHashProvider: () => scriptContentHash,
        clock: clock,
      );
    });

    tearDown(() async {
      await userSource.dispose();
    });

    test('prefers valid local filePath and completed download hook before online lookup', () async {
      final localTrack = makeTestTrack(
        'local_1',
        source: MusicSources.local,
        filePath: r'C:\Music\local.flac',
      );
      final localResolved = await resolver.resolve(localTrack);
      expect(localResolved?.provider, MusicSources.local);
      expect(localResolved?.uri, r'C:\Music\local.flac');
      expect(userSource.requestedUrls, isEmpty);

      var hookCalls = 0;
      final hookResolver = TrackUrlResolver(
        userSource: userSource,
        lookupCompletedDownload: (track, _) async {
          hookCalls++;
          return ResolvedAudio(
            uri: r'D:\Downloads\wy_1.flac',
            qualityKey: 'flac',
            qualityBadge: '本地·无损',
            provider: MusicSources.local,
            trackId: track.id,
          );
        },
        fileExists: (_) => false,
        clock: clock,
      );

      final wyTrack = makeTestTrack('wy_1');
      final fromDownload = await hookResolver.resolve(wyTrack);
      expect(fromDownload?.uri, r'D:\Downloads\wy_1.flac');
      expect(hookCalls, 1);

      // Refresh skips completed download hook and calls user source.
      final refreshed = await hookResolver.resolve(wyTrack, isRefresh: true);
      expect(refreshed?.uri, 'https://cdn.example.com/wy_1/flac.mp3');
      expect(hookCalls, 1);
    });

    test('quality downgrade intersection is downward only, capped at 2, and allows 128k if track declares none', () async {
      final track = makeTestTrack(
        'wy_1',
        qualitys: const <QualityItem>[
          QualityItem(type: '128k'),
          QualityItem(type: '320k'),
          QualityItem(type: 'flac'),
        ],
      );

      // Preferred 320k must never upgrade to flac; tries [320k, 128k].
      userSource.onGetMusicUrl = (_, quality) async =>
          quality == '320k' ? null : 'https://cdn.example.com/$quality.mp3';
      final downgraded = await resolver.resolve(
        track,
        preferredQuality: AudioQuality.q320,
        autoFallbackSource: false,
      );
      expect(downgraded?.qualityKey, '128k');
      expect(userSource.requestedUrls, <(String, String, String)>[
        ('wy_1', 'wy', '320k'),
        ('wy_1', 'wy', '128k'),
      ]);

      // Track declaring [flac, 320k, 128k] with preferred flac caps at 2 candidates.
      userSource.requestedUrls.clear();
      userSource.onGetMusicUrl = (_, _) async => null;
      await resolver.resolve(
        track,
        preferredQuality: AudioQuality.flac,
        autoFallbackSource: false,
      );
      expect(userSource.requestedUrls, <(String, String, String)>[
        ('wy_1', 'wy', 'flac'),
        ('wy_1', 'wy', '320k'),
      ]);

      // Track declaring no qualities allows 128k fallback.
      userSource.requestedUrls.clear();
      userSource.onGetMusicUrl = (_, quality) async =>
          'https://cdn.example.com/$quality.mp3';
      final undeclared = makeTestTrack(
        'wy_empty_q',
        qualitys: const <QualityItem>[],
      );
      final resUndeclared = await resolver.resolve(
        undeclared,
        preferredQuality: AudioQuality.flac,
        autoFallbackSource: false,
      );
      expect(resUndeclared?.qualityKey, '128k');
      expect(userSource.requestedUrls, <(String, String, String)>[
        ('wy_empty_q', 'wy', '128k'),
      ]);
    });

    test('terminal error word stops primary source immediately without trying second candidate', () async {
      final track = makeTestTrack('wy_vip');
      userSource.onGetMusicUrl = (_, _) async =>
          throw Exception('该歌曲为付费版权资源');

      final res = await resolver.resolve(
        track,
        preferredQuality: AudioQuality.flac,
        autoFallbackSource: false,
      );
      expect(res, isNull);
      expect(userSource.requestedUrls.length, 1);
      expect(userSource.requestedUrls.single.$3, 'flac');
    });

    test('stops primary source immediately after 14s candidate timeout', () async {
      final track = makeTestTrack('wy_slow');
      final never = Completer<String?>();
      userSource.onGetMusicUrl = (_, _) => never.future;

      final future = resolver.resolve(
        track,
        preferredQuality: AudioQuality.flac,
        autoFallbackSource: false,
      );
      await clock.advance(const Duration(seconds: 15));

      expect(await future, isNull);
      expect(userSource.requestedUrls.length, 1);
    });

    test('cache is keyed by activeScriptId + contentHash, expires after 20m, clears on refresh, and is never written when cancelled', () async {
      final track = makeTestTrack('wy_cache');
      final first = await resolver.resolve(track);
      expect(first?.uri, 'https://cdn.example.com/wy_cache/flac.mp3');
      expect(userSource.requestedUrls.length, 1);

      // Second resolve within 20m hits cache.
      await clock.advance(const Duration(minutes: 10));
      final second = await resolver.resolve(track);
      expect(second, first);
      expect(userSource.requestedUrls.length, 1);

      // Changing contentHash invalidates cache namespace even with same script id.
      scriptContentHash = 'hash_v2';
      await resolver.resolve(track);
      expect(userSource.requestedUrls.length, 2);

      // Changing activeScriptId invalidates cache namespace.
      userSource.currentStatus = const UserSourceStatus(
        activeScriptId: 'script_2',
        initialized: true,
        supportedSources: <String, List<String>>{
          MusicSources.wy: <String>['flac', '320k', '128k'],
        },
      );
      await resolver.resolve(track);
      expect(userSource.requestedUrls.length, 3);

      // Refresh clears entry and re-queries.
      await resolver.resolve(track, isRefresh: true);
      expect(userSource.requestedUrls.length, 4);

      // Past 20m TTL expires entry.
      await clock.advance(const Duration(minutes: 21));
      await resolver.resolve(track);
      expect(userSource.requestedUrls.length, 5);

      // Cancelled request never writes cache even if underlying future resolves later.
      resolver.clearCache();
      final pendingUrl = Completer<String?>();
      userSource.onGetMusicUrl = (_, _) => pendingUrl.future;
      final cancel = CancelToken();
      final cancelledFuture = resolver.resolve(
        track,
        cancel: cancel,
        autoFallbackSource: false,
      );
      await Future<void>.delayed(Duration.zero);
      cancel.cancel();
      await expectLater(cancelledFuture, throwsA(isA<CancelledException>()));

      pendingUrl.complete('https://cdn.example.com/late_cancelled.mp3');
      await Future<void>.delayed(Duration.zero);
      expect(resolver.cacheEntryCount, 0);
    });

    test('cross-source fallback caps at 3 alternate sources and caches alias with real candidate identity', () async {
      final track = makeTestTrack('wy_fail', name: 'Midnight', singer: 'Echo');
      catalog.onDispatch = (action, params) async {
        expect(action, 'searchMusic');
        return <String, Object?>{
          'list': <Object?>[
            makeTestTrack('tx_1', name: 'Midnight', source: MusicSources.tx).toJson(),
            makeTestTrack('kw_1', name: 'Midnight', source: MusicSources.kw).toJson(),
            makeTestTrack('kg_1', name: 'Midnight', source: MusicSources.kg).toJson(),
            makeTestTrack('mg_1', name: 'Midnight', source: MusicSources.mg).toJson(),
          ],
        };
      };

      // Primary wy fails; tx & kw fail; kg succeeds (3rd alternate); mg must NOT be tried.
      userSource.onGetMusicUrl = (candidate, quality) async {
        if (candidate.source == MusicSources.kg) {
          return 'https://cdn.example.com/kg_win.mp3';
        }
        return null;
      };

      final resolved = await resolver.resolve(
        track,
        preferredQuality: AudioQuality.flac,
        autoFallbackSource: true,
      );
      expect(resolved, isNotNull);
      expect(resolved!.provider, MusicSources.kg);
      expect(resolved.trackId, 'kg_1');
      expect(resolved.qualityKey, '128k');

      final triedAlternateSources = userSource.requestedUrls
          .where((entry) => entry.$2 != MusicSources.wy)
          .map((entry) => entry.$2)
          .toSet();
      expect(triedAlternateSources, <String>{
        MusicSources.tx,
        MusicSources.kw,
        MusicSources.kg,
      });
      expect(triedAlternateSources.contains(MusicSources.mg), isFalse);

      // Alias cache returns the same fallback ResolvedAudio without hitting userSource again.
      userSource.requestedUrls.clear();
      final cachedAlias = await resolver.resolve(
        track,
        preferredQuality: AudioQuality.q128,
      );
      expect(cachedAlias, resolved);
      expect(userSource.requestedUrls, isEmpty);
    });
  });
}
