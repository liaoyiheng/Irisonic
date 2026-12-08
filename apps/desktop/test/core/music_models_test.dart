import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/core/model/audio_effect_models.dart';
import 'package:irisonic_desktop/core/model/catalog_models.dart';
import 'package:irisonic_desktop/core/model/music_info.dart';

void main() {
  group('MusicSources & PlaylistIds', () {
    test('source lists and display helpers match contract', () {
      expect(MusicSources.online, <String>['wy', 'tx', 'kw', 'kg', 'mg']);
      expect(
        MusicSources.searchSources,
        <String>['all', 'wy', 'tx', 'kw', 'kg', 'mg'],
      );
      expect(MusicSources.displayName(MusicSources.all), '聚合');
      expect(MusicSources.displayName(MusicSources.tx), 'QQ音乐');
      expect(MusicSources.displayName('custom'), 'CUSTOM');
      expect(MusicSources.shortBadge(MusicSources.local), 'LOCAL');
      expect(MusicSources.shortBadge('xyz'), 'XYZ');
      expect(PlaylistIds.defaultList, 'default');
      expect(PlaylistIds.love, 'love');
      expect(PlaylistIds.temp, 'temp');
    });
  });

  group('PlayMode & AudioQuality', () {
    test('PlayMode cycles in order', () {
      expect(PlayMode.order.next(), PlayMode.shuffle);
      expect(PlayMode.shuffle.next(), PlayMode.single);
      expect(PlayMode.single.next(), PlayMode.singleStop);
      expect(PlayMode.singleStop.next(), PlayMode.order);
    });

    test('AudioQuality fromKey and fallbackOrder', () {
      expect(AudioQuality.fromKey('128k'), AudioQuality.q128);
      expect(AudioQuality.fromKey('320k'), AudioQuality.q320);
      expect(AudioQuality.fromKey('flac'), AudioQuality.flac);
      expect(AudioQuality.fromKey('flac24bit'), AudioQuality.flac24);
      expect(AudioQuality.fromKey('unknown'), AudioQuality.flac);
      expect(
        AudioQuality.fallbackOrder(AudioQuality.flac),
        <String>['flac', '320k', '128k'],
      );
      expect(
        AudioQuality.fallbackOrder(AudioQuality.flac24),
        <String>['flac24bit', 'flac', '320k', '128k'],
      );
    });
  });

  group('MusicInfo & MusicMeta', () {
    test('JSON round-trip preserves wire fields and value equality', () {
      const info = MusicInfo(
        id: 'wy_123',
        name: 'Track Name',
        singer: 'Artist',
        source: MusicSources.wy,
        interval: '03:45',
        meta: MusicMeta(
          songId: '123',
          albumName: 'Album',
          picUrl: 'https://example.com/cover.jpg',
          qualitys: <QualityItem>[
            QualityItem(type: '128k', size: '3M'),
            QualityItem(type: 'flac', size: '28M', hash: 'abc'),
          ],
          qualityMap: <String, Map<String, String?>>{
            'flac': <String, String?>{'size': '28M', 'hash': 'abc'},
          },
          albumId: 'alb1',
          copyrightId: 'cp1',
          lrcUrl: 'https://example.com/lrc',
        ),
      );

      final json = info.toJson();
      final decoded = MusicInfo.fromJson(json);

      expect(decoded, info);
      expect(decoded.hashCode, info.hashCode);
      expect((json['meta'] as Map<String, Object?>).containsKey('_qualitys'), isTrue);
      expect(decoded.bestAvailableQuality(AudioQuality.flac24), 'flac');
      expect(decoded.highestQualityBadge(), '无损');
    });

    test('blank picUrl returns null and empty qualitys falls back to preferred', () {
      const info = MusicInfo(
        id: '1',
        name: 'Empty',
        meta: MusicMeta(picUrl: '   '),
      );
      expect(info.picUrl, isNull);
      expect(info.bestAvailableQuality(AudioQuality.q320), '320k');
      expect(info.highestQualityBadge(), 'SQ');
    });
  });

  group('Catalog models & AudioEffectPresets', () {
    test('wire DTOs preserve snake_case keys and pin limits', () {
      const item = SongListItem(
        id: 'pl1',
        name: 'Favorites',
        playCount: '1.2万',
        total: 50,
      );
      final itemJson = item.toJson();
      expect(itemJson['play_count'], '1.2万');
      expect(SongListItem.fromJson(itemJson).playCount, '1.2万');

      const tag = SongListTag(
        id: 't1',
        name: 'Pop',
        parentId: 'p0',
        parentName: 'Genre',
      );
      final tagJson = tag.toJson();
      expect(tagJson['parent_id'], 'p0');
      expect(tagJson['parent_name'], 'Genre');
      expect(SongListTag.fromJson(tagJson).parentId, 'p0');

      const pin = LibraryPin(
        id: 'pin1',
        title: 'Top Hits',
        type: LibraryPinType.leaderboard,
        targetId: 'bd1',
        tapAction: PinTapAction.shuffle,
      );
      final decodedPin = LibraryPin.fromJson(pin.toJson());
      expect(decodedPin.type, LibraryPinType.leaderboard);
      expect(decodedPin.tapAction, PinTapAction.shuffle);
      expect(maxLibraryPins, 6);
    });

    test('BuiltInAudioPresets has 17 presets and AudioEffectSettings normalizes', () {
      expect(BuiltInAudioPresets.all.length, 17);
      final cinema = BuiltInAudioPresets.findById('cinema')!;
      final applied = const AudioEffectSettings().withPreset(cinema);
      expect(applied.enabled, isTrue);
      expect(applied.activePresetId, 'cinema');
      expect(applied.spatialWidth, 0.90);

      final offApplied = applied.withPreset(BuiltInAudioPresets.findById('off')!);
      expect(offApplied.enabled, isFalse);

      final clamped = const AudioEffectSettings(
        bandGainsDb: <double>[20, -25, double.nan],
        bassBoost: 2.0,
        preampDb: 12.0,
      ).normalized();
      expect(clamped.bandGainsDb.length, 10);
      expect(clamped.bandGainsDb[0], 12.0);
      expect(clamped.bandGainsDb[1], -12.0);
      expect(clamped.bandGainsDb[2], 0.0);
      expect(clamped.bassBoost, 1.0);
      expect(clamped.preampDb, 6.0);
    });
  });
}
