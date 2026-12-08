import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/core/async/cancel_token.dart';
import 'package:irisonic_desktop/core/model/music_info.dart';
import 'package:irisonic_desktop/core/sdk/catalog/catalog_parsers.dart';
import 'package:irisonic_desktop/core/sdk/catalog/online_catalog_client.dart';

void main() {
  group('OnlineCatalogClient & catalog_parsers', () {
    test('catalog_all_keeps_equal_name_from_distinct_sources', () async {
      final albumOrder = <String>[];
      final artistOrder = <String>[];

      final client = OnlineCatalogClient(
        fetch: (req, {cancelToken}) async {
          final isArtist = req.url.contains('singer') ||
              req.formFields?['type'] == '100' ||
              req.url.contains('ft=artist') ||
              (req.url.contains('search_all.do') &&
                  req.url.contains('%22singer%22%3A1')) ||
              (req.jsonBody?['req'] as Map?)?['param']?['search_type'] == 9;
          if (isArtist) {
            artistOrder.add(req.source);
            return switch (req.source) {
              'wy' => jsonEncode({'code': 200, 'result': {'artistCount': 0x7fffffff, 'artists': [{'id': '101', 'name': 'Shared Name'}]}}),
              'tx' => jsonEncode({'code': 0, 'req': {'code': 0, 'data': {'meta': {'sum': 50}, 'body': {'singer': {'list': [{'singerID': 202, 'singerMID': 'tx_mid', 'singerName': 'Shared Name'}]}}}}}),
              'kw' => "{'TOTAL': '1', 'abslist': [{'ARTISTID': '303', 'ARTIST': 'Shared Name'}]}",
              'kg' => jsonEncode({'status': 1, 'data': {'total': 1, 'info': [{'singerid': 404, 'singername': 'Shared Name'}]}}),
              'mg' => jsonEncode({'code': '000000', 'singerResultData': {'totalCount': 1, 'result': [{'id': '505', 'name': 'Shared Name'}]}}),
              _ => null,
            };
          }
          albumOrder.add(req.source);
          return switch (req.source) {
            'wy' => jsonEncode({'code': 200, 'result': {'albumCount': 0x7fffffff, 'albums': [{'id': 'a1', 'name': 'Greatest Hits', 'publishTime': 1704067200000}]}}),
            'tx' => jsonEncode({'code': 0, 'req': {'code': 0, 'data': {'meta': {'sum': 10}, 'body': {'album': {'list': [{'albumID': 20, 'albumMID': 'tx_alb_mid', 'albumName': 'Greatest Hits'}]}}}}}),
            'kw' => "{'TOTAL': '1', 'abslist': [{'ALBUMID': '30', 'NAME': 'Greatest Hits'}]}",
            'kg' => jsonEncode({'status': 1, 'data': {'total': 1, 'info': [{'albumid': 40, 'albumname': 'Greatest Hits', 'imgurl': 'http://imge.kugou.com/stdmusic/{size}/cover.jpg'}]}}),
            'mg' => jsonEncode({'code': '000000', 'albumResultData': {'totalCount': 1, 'result': [{'id': '50', 'name': 'Greatest Hits'}]}}),
            _ => null,
          };
        },
      );

      final albums = await client.searchAlbums('all', 'Greatest');
      expect(albumOrder, equals(const ['wy', 'tx', 'kw', 'kg', 'mg']));
      expect(albums.source, 'all');
      expect(albums.total, maxCatalogTotal);
      expect(albums.hasMore, isTrue);
      expect(albums.list.map((a) => '${a.source}:${a.name}').toList(), const [
        'wy:Greatest Hits',
        'tx:Greatest Hits',
        'kw:Greatest Hits',
        'kg:Greatest Hits',
        'mg:Greatest Hits',
      ]);
      expect(albums.list[0].publishTime, '2024-01-01');
      expect(albums.list[3].picUrl, 'https://imge.kugou.com/stdmusic/400/cover.jpg');

      final artists = await client.searchArtists('all', 'Shared');
      expect(artistOrder, equals(const ['wy', 'tx', 'kw', 'kg', 'mg']));
      expect(artists.list.map((a) => '${a.source}:${a.id}').toList(), const [
        'wy:101',
        'tx:202',
        'kw:303',
        'kg:404',
        'mg:505',
      ]);
    });

    test('kw single-quote payload parsing and 0-based pn request', () async {
      CatalogHttpRequest? captured;
      final client = OnlineCatalogClient(
        fetch: (req, {cancelToken}) async {
          captured = req;
          if (req.url.contains('ft=album')) {
            return "﻿{'TOTAL': '2', 'abslist': [{'ALBUMID': '901', 'ALBUM': 'It\\'s \"Live\"', 'ARTIST': 'Kuwo Singer', 'PIC': 'http://img.kuwo.cn/a.jpg'}]}";
          }
          return "{'name': 'It\\'s \"Live\"', 'musiclist': [{'MUSICRID': 'MUSIC_77', 'SONGNAME': 'Track One', 'ARTIST': 'Kuwo Singer', 'DURATION': '205', 'FORMATS': 'MP3128|ALFLAC'}]}";
        },
      );

      final page = await client.searchAlbums('kw', 'Live', page: 2, limit: 15);
      expect(Uri.parse(captured!.url).queryParameters['pn'], '1');
      expect(Uri.parse(captured!.url).queryParameters['ft'], 'album');
      expect(page.total, 2);
      expect(page.hasMore, isFalse);
      expect(page.list.single.id, '901');
      expect(page.list.single.name, 'It\'s "Live"');
      expect(page.list.single.picUrl, 'https://img.kuwo.cn/a.jpg');

      final detail = await client.albumDetail(page.list.single);
      expect(detail.tracks.single.id, 'kw_77');
      expect(detail.tracks.single.interval, '03:25');
      expect(detail.tracks.single.meta.qualitys.map((q) => q.type), ['128k', 'flac']);
    });

    test('tx MID-first priority and exact key casing', () async {
      final captured = <CatalogHttpRequest>[];
      final client = OnlineCatalogClient(
        fetch: (req, {cancelToken}) async {
          captured.add(req);
          final mod = (req.jsonBody?['req'] as Map?)?['module'];
          if (mod == 'music.search.SearchCgiService') {
            return jsonEncode({
              'code': 0,
              'req': {
                'code': 0,
                'data': {
                  'meta': {'sum': 1},
                  'body': {
                    'album': {
                      'list': [
                        {'albumID': 88, 'albumMID': 'alb_mid_01', 'albumName': 'Fantasy'},
                      ],
                    },
                  },
                },
              },
            });
          }
          if (mod == 'music.musichallAlbum.AlbumSongList') {
            return jsonEncode({
              'code': 0,
              'req': {
                'code': 0,
                'data': {
                  'songList': [
                    {
                      'songInfo': {
                        'id': 1234,
                        'mid': 'song_mid_9',
                        'title': 'Track TX',
                        'singer': [{'id': 9, 'mid': 's_mid_9', 'name': 'Singer TX'}],
                        'album': {'id': 88, 'mid': 'alb_mid_01', 'name': 'Fantasy'},
                        'file': {'media_mid': 'media_9', 'size_128mp3': 1024},
                      },
                    },
                  ],
                },
              },
            });
          }
          return jsonEncode({'code': 0, 'req': {'code': 0, 'data': {}}});
        },
      );

      final search = await client.searchAlbums('tx', 'Fantasy');
      final searchReq = captured.single.jsonBody!;
      expect(searchReq['comm'], equals({'ct': 24, 'cv': 0, 'uin': 0}));
      expect(captured.single.headers['Referer'], 'https://y.qq.com/');
      expect(search.list.single.mid, 'alb_mid_01');

      captured.clear();
      final albDetail = await client.albumDetail(search.list.single);
      expect(albDetail.tracks.single.id, 'tx_song_mid_9');
      expect(albDetail.tracks.single.meta.albumMid, 'alb_mid_01');
      final albParams = captured.map((r) => (r.jsonBody!['req']! as Map)['param'] as Map).toList();
      expect(albParams[0]['albumMid'], 'alb_mid_01');
      expect(albParams[0].containsKey('albumId'), isFalse);
      expect(albParams[1]['albumMid'], 'alb_mid_01');

      captured.clear();
      await client.artistDetail(
        const CatalogArtistSeed(id: '999', mid: 'singer_mid_7', name: 'Jay', source: 'tx'),
      );
      final reqs = captured.map((r) => r.jsonBody!['req']! as Map).toList();
      expect(reqs[0]['method'], 'get_singer_detail_info');
      expect((reqs[0]['param'] as Map).containsKey('singermid'), isTrue);
      expect((reqs[0]['param'] as Map)['singermid'], 'singer_mid_7');
      expect(reqs[1]['method'], 'GetSingerSongList');
      expect((reqs[1]['param'] as Map)['singerMid'], 'singer_mid_7');
      expect(reqs[2]['method'], 'GetAlbumList');
      expect((reqs[2]['param'] as Map)['singerMid'], 'singer_mid_7');
    });

    test('synthetic name:<lowercase> ID is never sent to remote detail URL', () async {
      var httpCalls = 0;
      final sdkQueries = <String>[];
      final synthAlbumId = CatalogSyntheticId.fromName('  My Album  ');
      final synthArtistId = CatalogSyntheticId.fromName('Jay Chou');
      expect(synthAlbumId, 'name:my album');
      expect(CatalogSyntheticId.isSynthetic(synthAlbumId), isTrue);
      expect(CatalogSyntheticId.remoteId(synthAlbumId), isNull);

      final client = OnlineCatalogClient(
        fetch: (req, {cancelToken}) async {
          httpCalls++;
          return null;
        },
        sdkSearch: (source, keyword, page, limit) async {
          sdkQueries.add('$source:$keyword');
          return const [
            MusicInfo(
              id: 'wy_1',
              name: 'Song A',
              singer: 'Jay Chou / Guest',
              source: 'wy',
              meta: MusicMeta(albumName: 'My Album', albumId: '456'),
            ),
            MusicInfo(
              id: 'wy_2',
              name: 'Other Song',
              singer: 'Someone Else',
              source: 'wy',
              meta: MusicMeta(albumName: 'Other Album', albumId: '789'),
            ),
          ];
        },
      );

      final alb = await client.albumDetail(
        CatalogAlbumSeed(id: synthAlbumId, name: 'My Album', artistName: 'Jay Chou', source: 'wy'),
      );
      expect(httpCalls, 0);
      expect(alb.tracks.map((t) => t.id), ['wy_1']);

      final art = await client.artistDetail(
        CatalogArtistSeed(id: synthArtistId, name: 'Jay Chou', source: 'wy'),
      );
      expect(httpCalls, 0);
      expect(art.hotTracks.map((t) => t.id), ['wy_1']);
      expect(art.albums.single.id, '456');
      expect(sdkQueries, ['wy:My Album', 'wy:Jay Chou']);
    });

    test('spotlight 15m TTL cache and concurrent in-flight coalescing', () async {
      var now = DateTime.utc(2026, 11, 26, 12, 0, 0);
      var httpCalls = 0;
      final gate = Completer<void>();

      final client = OnlineCatalogClient(
        now: () => now,
        fetch: (req, {cancelToken}) async {
          httpCalls++;
          await gate.future;
          return jsonEncode({
            'columnInfo': {
              'contents': [
                for (var i = 0; i < 22; i++)
                  {'songId': '$i', 'name': 'Song $i', 'albumName': 'Album $i', 'singer': 'Singer $i'},
              ],
            },
          });
        },
      );

      final f1 = client.discoverSpotlight('mg');
      final f2 = client.discoverSpotlight('mg');
      gate.complete();
      final results = await Future.wait([f1, f2]);
      expect(httpCalls, 1);
      expect(results[0].newAlbums.length, 18);
      expect(results[0].hotArtists.length, 18);
      expect(results[1].newSongs.length, 18);

      now = now.add(const Duration(minutes: 14, seconds: 59));
      await client.discoverSpotlight('mg');
      expect(httpCalls, 1);

      now = now.add(const Duration(seconds: 1));
      await client.discoverSpotlight('mg');
      expect(httpCalls, 2);
    });

    test('user cancellation is independent of single-source timeout fallback', () async {
      var sdkCalled = false;
      final client = OnlineCatalogClient(
        requestTimeout: const Duration(seconds: 1),
        directTimeout: const Duration(milliseconds: 25),
        fetch: (req, {cancelToken}) async {
          if (req.source == 'wy') {
            await Future<void>.delayed(const Duration(milliseconds: 120));
            return jsonEncode({'code': 200, 'result': {'albums': []}});
          }
          if (req.source == 'tx') {
            return jsonEncode({
              'code': 0,
              'req': {
                'code': 0,
                'data': {'meta': {'sum': 1}, 'body': {'album': {'list': [{'albumID': 1, 'albumMID': 'm1', 'albumName': 'Fast'}]}}},
              },
            });
          }
          return null;
        },
        sdkSearch: (source, keyword, page, limit) async {
          sdkCalled = true;
          return [
            MusicInfo(id: '${source}_1', name: 'T', singer: 'S', source: source, meta: const MusicMeta(albumName: 'Fallback Alb', albumId: 'fb1')),
          ];
        },
      );

      // Direct timeout on single source triggers SDK fallback instead of throwing.
      final single = await client.searchAlbums('wy', 'Fallback');
      expect(sdkCalled, isTrue);
      expect(single.list.single.id, 'fb1');

      // User cancellation during in-flight fetch throws CancelledException and does NOT fall back.
      sdkCalled = false;
      final token = CancelToken();
      final pending = client.searchAlbums('wy', 'CancelMe', cancelToken: token);
      Future<void>.delayed(const Duration(milliseconds: 5), token.cancel);
      await expectLater(pending, throwsA(isA<CancelledException>()));
      expect(sdkCalled, isFalse);
    });

    test('spotlight fallback leaderboard IDs and mg search fallback', () async {
      final leaderboardCalls = <String>[];
      final searchCalls = <String>[];
      final client = OnlineCatalogClient(
        fetch: (req, {cancelToken}) async => null,
        sdkLeaderboard: (source, bangId) async {
          leaderboardCalls.add('$source:$bangId');
          if (source == 'mg') return const [];
          return [MusicInfo(id: '${source}_1', name: 'Hit', singer: 'Star', source: source, meta: const MusicMeta(albumName: 'Chart Alb'))];
        },
        sdkSearch: (source, keyword, page, limit) async {
          searchCalls.add('$source:$keyword');
          return [const MusicInfo(id: 'mg_1', name: 'MG New', singer: 'MG Star', source: 'mg', meta: MusicMeta(albumName: 'MG Alb'))];
        },
      );

      final all = await client.discoverSpotlight('all');
      expect(leaderboardCalls, unorderedEquals(const ['wy:3779629', 'tx:27', 'kw:17', 'kg:31308', 'mg:27553319']));
      expect(searchCalls, const ['mg:新歌']);
      expect(all.newSongs.map((t) => t.id).toList(), const ['wy_1', 'tx_1', 'kw_1', 'kg_1', 'mg_1']);
      expect(all.newAlbums.length, 5);
      expect(all.hotArtists.length, 5);
    });
  });
}
