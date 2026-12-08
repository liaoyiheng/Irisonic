import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/core/glass/liquid_glass_surface.dart';
import 'package:irisonic_desktop/core/model/catalog_models.dart';
import 'package:irisonic_desktop/core/model/music_info.dart';
import 'package:irisonic_desktop/core/sdk/catalog_port.dart';
import 'package:irisonic_desktop/core/theme/irisonic_theme.dart';
import 'package:irisonic_desktop/features/common/track_cover_cache.dart';
import 'package:material_ui/material_ui.dart';

class _FakeCatalogPort implements CatalogPort {
  _FakeCatalogPort(this._handler);

  final Future<JsonObject> Function(String method, JsonObject args) _handler;
  int calls = 0;

  @override
  Future<JsonObject> dispatch(String method, [JsonObject args = const {}]) {
    calls++;
    return _handler(method, args);
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  test('catalog models coerce numeric tag IDs and string pagination totals', () {
    final tags = SongListTagsResult.fromJson(<String, Object?>{
      'hotTag': <Object?>[
        <String, Object?>{'id': 3270, 'name': '门店音乐', 'source': 'tx'},
        <String, Object?>{'id': 12, 'parent_id': 1, 'name': '经典', 'source': 'kg'},
      ],
      'tags': <Object?>[
        <String, Object?>{
          'name': '语种',
          'list': <Object?>[
            <String, Object?>{'id': 1001, 'parent_id': 10, 'name': '华语'},
          ],
        },
      ],
    });
    expect(tags.hotTag.map((t) => t.id), <String>['3270', '12']);
    expect(tags.hotTag[1].parentId, '1');
    expect(tags.tags.single.list.single.id, '1001');

    final page = SongListPageResult.fromJson(<String, Object?>{
      'total': '240',
      'page': '2',
      'limit': '36',
      'source': 'kw',
      'list': <Object?>[
        <String, Object?>{
          'id': 998877,
          'name': '校园热歌',
          'total': '50',
          'play_count': 12345,
          'source': 'kw',
        },
      ],
    });
    expect(page.total, 240);
    expect(page.page, 2);
    expect(page.limit, 36);
    expect(page.list.single.id, '998877');
    expect(page.list.single.total, 50);
    expect(page.list.single.playCount, '12345');
  });

  test('coverImageHeaders attaches browser User-Agent and source Referer', () {
    final wy = coverImageHeaders('https://p1.music.126.net/abc/123.jpg');
    expect(wy['User-Agent'], contains('Mozilla/5.0'));
    expect(wy['Referer'], 'https://music.163.com/');

    final tx = coverImageHeaders('https://y.gtimg.cn/music/photo_new/T002.jpg');
    expect(tx['User-Agent'], contains('Mozilla/5.0'));
    expect(tx['Referer'], 'https://y.qq.com/');

    final kg = coverImageHeaders('https://imge.kugou.com/stdmusic/400/a.jpg');
    expect(kg['User-Agent'], contains('Mozilla/5.0'));
    expect(kg.containsKey('Referer'), isFalse);
  });

  test('TrackCoverCache lazily resolves missing KuGou covers and caches results', () async {
    final fakeSdk = _FakeCatalogPort((method, args) async {
      expect(method, 'getPic');
      expect(args['source'], MusicSources.kg);
      return <String, Object?>{
        'url': 'http://imge.kugou.com/stdmusic/480/20261112/test.jpg',
      };
    });
    final cache = TrackCoverCache(fakeSdk);
    addTearDown(cache.dispose);

    const track = MusicInfo(
      id: '100_HASH',
      name: '慌啥子嘛',
      singer: '赵本山',
      source: MusicSources.kg,
      meta: MusicMeta(songId: '100', hash: 'HASH'),
    );

    var notifications = 0;
    cache.addListener(() => notifications++);

    expect(cache.resolve(track), isNull);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(notifications, 1);
    expect(
      cache.resolve(track),
      'https://imge.kugou.com/stdmusic/480/20261112/test.jpg',
    );
    expect(fakeSdk.calls, 1);
  });

  testWidgets('LiquidGlassSurface omits BackdropFilter when softwareRendererDetected', (
    tester,
  ) async {
    final previous = LiquidGlassSurface.softwareRendererDetected;
    LiquidGlassSurface.softwareRendererDetected = true;
    addTearDown(() => LiquidGlassSurface.softwareRendererDetected = previous);

    await tester.pumpWidget(
      MaterialApp(
        theme: IrisonicTheme.light(),
        home: const Scaffold(
          body: LiquidGlassSurface(
            tier: LiquidGlassRenderTier.full,
            child: Text('Adaptive'),
          ),
        ),
      ),
    );

    expect(find.text('Adaptive'), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);
  });
}
