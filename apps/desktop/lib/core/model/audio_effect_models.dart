import 'package:flutter/foundation.dart';

const List<int> eqBandFrequenciesHz = <int>[31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];
const List<String> eqBandLabels = <String>['31', '62', '125', '250', '500', '1K', '2K', '4K', '8K', '16K'];
const double eqMinDb = -12.0;
const double eqMaxDb = 12.0;
const int _eqBandCount = 10;

enum PresetCategory {
  scene('SCENE'),
  genre('GENRE'),
  custom('CUSTOM');

  const PresetCategory(this.wireName);
  final String wireName;

  static PresetCategory fromWire(String? value) {
    final upper = value?.toUpperCase();
    for (final entry in PresetCategory.values) {
      if (entry.wireName == upper || entry.name.toUpperCase() == upper) {
        return entry;
      }
    }
    return PresetCategory.scene;
  }
}

enum DesktopEnhancerMode { off, wide, headphones }

@immutable
class AudioEffectPreset {
  const AudioEffectPreset({
    required this.id,
    required this.name,
    required this.category,
    required this.bandGainsDb,
    this.bassBoost = 0.0,
    this.vocalClarity = 0.0,
    this.spatialWidth = 0.0,
    this.isBuiltIn = true,
  });

  final String id;
  final String name;
  final PresetCategory category;
  final List<double> bandGainsDb;
  final double bassBoost;
  final double vocalClarity;
  final double spatialWidth;
  final bool isBuiltIn;

  factory AudioEffectPreset.fromJson(Map<String, Object?> json) =>
      AudioEffectPreset(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        category: PresetCategory.fromWire(json['category'] as String?),
        bandGainsDb: _parseDoubles(json['bandGainsDb']),
        bassBoost: (json['bassBoost'] as num?)?.toDouble() ?? 0.0,
        vocalClarity: (json['vocalClarity'] as num?)?.toDouble() ?? 0.0,
        spatialWidth: (json['spatialWidth'] as num?)?.toDouble() ?? 0.0,
        isBuiltIn: json['isBuiltIn'] as bool? ?? true,
      );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'category': category.wireName,
    'bandGainsDb': bandGainsDb,
    'bassBoost': bassBoost,
    'vocalClarity': vocalClarity,
    'spatialWidth': spatialWidth,
    'isBuiltIn': isBuiltIn,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AudioEffectPreset &&
          id == other.id &&
          name == other.name &&
          category == other.category &&
          listEquals(bandGainsDb, other.bandGainsDb) &&
          bassBoost == other.bassBoost &&
          vocalClarity == other.vocalClarity &&
          spatialWidth == other.spatialWidth &&
          isBuiltIn == other.isBuiltIn;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    category,
    Object.hashAll(bandGainsDb),
    bassBoost,
    vocalClarity,
    spatialWidth,
    isBuiltIn,
  );
}

@immutable
class AudioEffectSettings {
  const AudioEffectSettings({
    this.enabled = false,
    this.activePresetId = 'off',
    this.bandGainsDb = _zeroBands,
    this.bassBoost = 0.0,
    this.vocalClarity = 0.0,
    this.spatialWidth = 0.0,
    this.preampDb = 0.0,
    this.customPresets = const <AudioEffectPreset>[],
  });

  static const List<double> _zeroBands = <double>[0, 0, 0, 0, 0, 0, 0, 0, 0, 0];

  final bool enabled;
  final String activePresetId;
  final List<double> bandGainsDb;
  final double bassBoost;
  final double vocalClarity;
  final double spatialWidth;
  final double preampDb;
  final List<AudioEffectPreset> customPresets;

  AudioEffectSettings copyWith({
    bool? enabled,
    String? activePresetId,
    List<double>? bandGainsDb,
    double? bassBoost,
    double? vocalClarity,
    double? spatialWidth,
    double? preampDb,
    List<AudioEffectPreset>? customPresets,
  }) => AudioEffectSettings(
    enabled: enabled ?? this.enabled,
    activePresetId: activePresetId ?? this.activePresetId,
    bandGainsDb: bandGainsDb ?? this.bandGainsDb,
    bassBoost: bassBoost ?? this.bassBoost,
    vocalClarity: vocalClarity ?? this.vocalClarity,
    spatialWidth: spatialWidth ?? this.spatialWidth,
    preampDb: preampDb ?? this.preampDb,
    customPresets: customPresets ?? this.customPresets,
  );

  AudioEffectSettings normalized() => AudioEffectSettings(
    enabled: enabled,
    activePresetId: activePresetId,
    bandGainsDb: List<double>.unmodifiable(
      List<double>.generate(
        _eqBandCount,
        (index) => _clampControl(
          index < bandGainsDb.length ? bandGainsDb[index] : 0.0,
          eqMinDb,
          eqMaxDb,
        ),
      ),
    ),
    bassBoost: _clampControl(bassBoost, 0.0, 1.0),
    vocalClarity: _clampControl(vocalClarity, 0.0, 1.0),
    spatialWidth: _clampControl(spatialWidth, 0.0, 1.0),
    preampDb: _clampControl(preampDb, -12.0, 6.0),
    customPresets: customPresets,
  );

  AudioEffectSettings withPreset(AudioEffectPreset preset) => copyWith(
    enabled: preset.id != 'off',
    activePresetId: preset.id,
    bandGainsDb: preset.bandGainsDb,
    bassBoost: preset.bassBoost,
    vocalClarity: preset.vocalClarity,
    spatialWidth: preset.spatialWidth,
  ).normalized();

  factory AudioEffectSettings.fromJson(Map<String, Object?> json) {
    final rawCustom = json['customPresets'];
    return AudioEffectSettings(
      enabled: json['enabled'] as bool? ?? false,
      activePresetId: json['activePresetId'] as String? ?? 'off',
      bandGainsDb: _parseDoubles(json['bandGainsDb']),
      bassBoost: (json['bassBoost'] as num?)?.toDouble() ?? 0.0,
      vocalClarity: (json['vocalClarity'] as num?)?.toDouble() ?? 0.0,
      spatialWidth: (json['spatialWidth'] as num?)?.toDouble() ?? 0.0,
      preampDb: (json['preampDb'] as num?)?.toDouble() ?? 0.0,
      customPresets: rawCustom is List
          ? List<AudioEffectPreset>.unmodifiable(
              rawCustom
                  .whereType<Map<String, Object?>>()
                  .map(AudioEffectPreset.fromJson),
            )
          : const <AudioEffectPreset>[],
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'enabled': enabled,
    'activePresetId': activePresetId,
    'bandGainsDb': bandGainsDb,
    'bassBoost': bassBoost,
    'vocalClarity': vocalClarity,
    'spatialWidth': spatialWidth,
    'preampDb': preampDb,
    'customPresets': customPresets.map((p) => p.toJson()).toList(growable: false),
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AudioEffectSettings &&
          enabled == other.enabled &&
          activePresetId == other.activePresetId &&
          listEquals(bandGainsDb, other.bandGainsDb) &&
          bassBoost == other.bassBoost &&
          vocalClarity == other.vocalClarity &&
          spatialWidth == other.spatialWidth &&
          preampDb == other.preampDb &&
          listEquals(customPresets, other.customPresets);

  @override
  int get hashCode => Object.hash(
    enabled,
    activePresetId,
    Object.hashAll(bandGainsDb),
    bassBoost,
    vocalClarity,
    spatialWidth,
    preampDb,
    Object.hashAll(customPresets),
  );
}

abstract final class BuiltInAudioPresets {
  static const PresetCategory _scene = PresetCategory.scene;
  static const PresetCategory _genre = PresetCategory.genre;

  static const List<AudioEffectPreset> all = <AudioEffectPreset>[
    AudioEffectPreset(
      id: 'off', name: '原声关闭', category: _scene,
      bandGainsDb: <double>[0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    ),
    AudioEffectPreset(
      id: 'cinema', name: '影院环绕', category: _scene,
      bandGainsDb: <double>[2, 2.5, 1, -0.75, -1, -0.25, 0.75, 1.25, 0.5, -0.75],
      bassBoost: 0.35, vocalClarity: 0.20, spatialWidth: 0.90,
    ),
    AudioEffectPreset(
      id: 'live', name: 'Live 现场', category: _scene,
      bandGainsDb: <double>[-1, 0, 0.75, -0.5, -0.75, 0.5, 1.5, 1.75, 1, 0.25],
      vocalClarity: 0.15, spatialWidth: 0.70,
    ),
    AudioEffectPreset(
      id: 'late_night', name: '深夜柔听', category: _scene,
      bandGainsDb: <double>[-4, -3.5, -2, -0.75, 0.5, 1.5, 0.75, -0.75, -2.25, -3.25],
      vocalClarity: 0.15,
    ),
    AudioEffectPreset(
      id: 'clear_vocal', name: '清澈人声', category: _scene,
      bandGainsDb: <double>[-2.5, -2, -1.25, -1.25, -0.5, 0.75, 1.5, 1.75, 0.75, -0.5],
      vocalClarity: 0.75, spatialWidth: 0.10,
    ),
    AudioEffectPreset(
      id: 'vinyl_warm', name: '黑胶暖声', category: _scene,
      bandGainsDb: <double>[-0.5, 0.75, 1.75, -0.5, 0.25, -0.25, -0.75, -1.5, -2.5, -3.5],
      bassBoost: 0.10,
    ),
    AudioEffectPreset(
      id: 'pop', name: '流行', category: _genre,
      bandGainsDb: <double>[0.75, 1.25, 0.75, -0.75, -0.75, 0, 0.75, 1.5, 1, 0.25],
      vocalClarity: 0.25, spatialWidth: 0.25,
    ),
    AudioEffectPreset(
      id: 'rock', name: '摇滚', category: _genre,
      bandGainsDb: <double>[0.5, 1.75, 1.5, -1, -1.5, -0.75, 0.75, 2.25, 1.5, 0.5],
      bassBoost: 0.15, spatialWidth: 0.30,
    ),
    AudioEffectPreset(
      id: 'electronic', name: '电子 / EDM', category: _genre,
      bandGainsDb: <double>[2.75, 2.75, 1.25, -1.25, -1.5, -0.75, 0, 0.75, 1.75, 1.75],
      bassBoost: 0.25, spatialWidth: 0.65,
    ),
    AudioEffectPreset(
      id: 'hip_hop', name: '说唱 / Hip-Hop', category: _genre,
      bandGainsDb: <double>[2.5, 2.25, 0.75, -1.25, -0.75, 0.75, 1.5, 0.75, -0.5, -1.5],
      bassBoost: 0.35, vocalClarity: 0.35,
    ),
    AudioEffectPreset(
      id: 'classical', name: '古典', category: _genre,
      bandGainsDb: <double>[0, 0, -0.5, -0.5, 0, 0, 0.25, 0.75, 1.5, 1],
      spatialWidth: 0.45,
    ),
    AudioEffectPreset(
      id: 'jazz', name: '爵士', category: _genre,
      bandGainsDb: <double>[-0.5, 0.75, 1.5, -0.5, -0.5, 0, 0.5, 1, 1.5, 0.5],
      spatialWidth: 0.35,
    ),
    AudioEffectPreset(
      id: 'rnb', name: 'R&B', category: _genre,
      bandGainsDb: <double>[1, 1.75, 1, -0.75, -0.75, 0, 0.75, 0.5, -0.25, -0.25],
      bassBoost: 0.25, vocalClarity: 0.25, spatialWidth: 0.20,
    ),
    AudioEffectPreset(
      id: 'acg', name: 'ACG / 轻音乐', category: _genre,
      bandGainsDb: <double>[-0.75, -0.25, 0, -0.75, -0.75, 0, 1.25, 1.75, 1.25, 1.25],
      vocalClarity: 0.25, spatialWidth: 0.50,
    ),
    AudioEffectPreset(
      id: 'bass_boost', name: '低音增强', category: _genre,
      bandGainsDb: <double>[1.75, 2.25, 1.75, -0.75, -0.75, -0.25, 0, 0, 0, 0],
      bassBoost: 0.50,
    ),
    AudioEffectPreset(
      id: 'treble_boost', name: '高音增强', category: _genre,
      bandGainsDb: <double>[-0.75, -0.75, -0.75, -0.5, 0, 0.25, 1, 1.75, 2.5, 2.75],
    ),
    AudioEffectPreset(
      id: 'acoustic', name: '原声吉他', category: _genre,
      bandGainsDb: <double>[-2.25, -1.25, -0.25, -0.5, 0.5, 0.5, 1.25, 1.75, 1, -0.25],
      vocalClarity: 0.10, spatialWidth: 0.15,
    ),
  ];

  static AudioEffectPreset? findById(String id) {
    for (final preset in all) {
      if (preset.id == id) return preset;
    }
    return null;
  }
}

double _clampControl(double value, double min, double max) =>
    value.isNaN ? 0.0 : value.clamp(min, max).toDouble();

List<double> _parseDoubles(Object? raw) => raw is List
    ? List<double>.unmodifiable(raw.map((e) => (e as num?)?.toDouble() ?? 0.0))
    : AudioEffectSettings._zeroBands;
