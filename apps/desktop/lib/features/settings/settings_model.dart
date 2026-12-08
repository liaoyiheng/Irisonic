import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/audio/audio_port.dart';
import '../../core/glass/liquid_glass_surface.dart';
import '../../core/model/music_info.dart';

export '../../core/audio/audio_port.dart' show OutputDevice;
export '../../core/glass/liquid_glass_surface.dart' show LiquidGlassRenderTier;
export '../../core/model/music_info.dart'
    show AudioQuality, MusicSources, SongTransitionMode;

/// Public alias aligning settings state with [LiquidGlassSurface] tiers.
typedef LiquidGlassTier = LiquidGlassRenderTier;

/// Display metadata for the three Liquid Glass rendering tiers.
extension LiquidGlassTierDisplay on LiquidGlassRenderTier {
  String get label => switch (this) {
    LiquidGlassRenderTier.full => '完整光学',
    LiquidGlassRenderTier.balanced => '均衡',
    LiquidGlassRenderTier.matte => '低功耗磨砂',
  };

  String get subtitle => switch (this) {
    LiquidGlassRenderTier.full => '20σ 实时毛玻璃与折射高光，完整 Tahoe 质感',
    LiquidGlassRenderTier.balanced => '12σ 轻度模糊，兼顾通透感与核显功耗',
    LiquidGlassRenderTier.matte => '纯磨砂无背景采样，最低 GPU 占用',
  };
}

/// Navigation tabs in the desktop settings modal (spec §5.2).
enum SettingsTab {
  general('常规', Icons.tune_rounded),
  playback('播放与过渡', Icons.play_circle_outline_rounded),
  audioOutput('音效与输出', Icons.graphic_eq_rounded),
  appearance('外观与歌词', Icons.auto_awesome_outlined),
  sourcesScripts('音源与脚本管理', Icons.extension_outlined),
  downloadsCache('下载与缓存路径', Icons.folder_outlined),
  shortcuts('快捷键一览', Icons.keyboard_alt_outlined),
  about('关于', Icons.info_outline_rounded);

  const SettingsTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Color presets for the desktop floating lyrics overlay.
enum DesktopLyricsColorPreset {
  appleWhite('apple_white', 'Apple 白', Color(0xFFFFFFFF)),
  accentRed('accent_red', '主题红', Color(0xFFFA2D48)),
  neonCyan('neon_cyan', '霓虹青', Color(0xFF32D7EE)),
  warmGold('warm_gold', '暖金', Color(0xFFFFD166));

  const DesktopLyricsColorPreset(this.id, this.label, this.swatchColor);
  final String id;
  final String label;
  final Color swatchColor;

  static DesktopLyricsColorPreset fromId(String? id) {
    for (final preset in DesktopLyricsColorPreset.values) {
      if (preset.id == id) return preset;
    }
    return DesktopLyricsColorPreset.appleWhite;
  }
}

/// Summary descriptor for an installed custom LX user API script.
@immutable
class InstalledScriptSummary {
  const InstalledScriptSummary({
    required this.id,
    required this.name,
    this.version = '1.0.0',
    this.author = '未知作者',
    this.enabled = true,
  });

  final String id;
  final String name;
  final String version;
  final String author;
  final bool enabled;

  InstalledScriptSummary copyWith({
    String? id,
    String? name,
    String? version,
    String? author,
    bool? enabled,
  }) => InstalledScriptSummary(
    id: id ?? this.id,
    name: name ?? this.name,
    version: version ?? this.version,
    author: author ?? this.author,
    enabled: enabled ?? this.enabled,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is InstalledScriptSummary &&
          id == other.id &&
          name == other.name &&
          version == other.version &&
          author == other.author &&
          enabled == other.enabled;

  @override
  int get hashCode => Object.hash(id, name, version, author, enabled);
}

const Object _sentinel = Object();

/// Immutable snapshot of all Irisonic Desktop user preferences.
@immutable
class DesktopSettings {
  const DesktopSettings({
    this.themeMode = ThemeMode.system,
    this.closeToTray = true,
    this.launchMinimized = false,
    this.defaultSource = MusicSources.wy,
    this.preferredQuality = AudioQuality.flac,
    this.autoFallbackSource = true,
    this.transitionMode = SongTransitionMode.crossfade,
    this.crossfadeSeconds = 4,
    this.sequentialAlbumBypass = true,
    this.availableOutputDevices = defaultOutputDevices,
    this.selectedOutputDeviceId = 'auto',
    this.exclusiveWasapi = false,
    this.normalizeVolume = false,
    this.eqEnabled = false,
    this.glassTier = LiquidGlassTier.full,
    this.reducedMotion = false,
    this.desktopLyricsFontSize = 30.0,
    this.desktopLyricsDualLine = true,
    this.desktopLyricsColorPreset = DesktopLyricsColorPreset.appleWhite,
    this.scripts = const <InstalledScriptSummary>[],
    this.activeScriptId,
    this.downloadDir = r'C:\Users\Music\Irisonic',
    this.cacheDir = r'C:\Users\AppData\Local\Irisonic\cache',
    this.cacheSizeBytes = 0,
    this.syncServerUrl = '',
    this.syncConnected = false,
    this.syncStatusText = '未连接',
  });

  static const int minCrossfadeSeconds = 1;
  static const int maxCrossfadeSeconds = 12;
  static const double minLyricsFontSize = 20.0;
  static const double maxLyricsFontSize = 48.0;

  static const List<OutputDevice> defaultOutputDevices = <OutputDevice>[
    OutputDevice(id: 'auto', description: '系统默认', isDefault: true),
  ];

  // General
  final ThemeMode themeMode;
  final bool closeToTray;
  final bool launchMinimized;
  final String defaultSource;

  // Playback & Transition
  final AudioQuality preferredQuality;
  final bool autoFallbackSource;
  final SongTransitionMode transitionMode;
  final int crossfadeSeconds;
  final bool sequentialAlbumBypass;

  // Audio & Output
  final List<OutputDevice> availableOutputDevices;
  final String selectedOutputDeviceId;
  final bool exclusiveWasapi;
  final bool normalizeVolume;
  final bool eqEnabled;

  // Appearance & Lyrics
  final LiquidGlassTier glassTier;
  final bool reducedMotion;
  final double desktopLyricsFontSize;
  final bool desktopLyricsDualLine;
  final DesktopLyricsColorPreset desktopLyricsColorPreset;

  // Sources & Scripts
  final List<InstalledScriptSummary> scripts;
  final String? activeScriptId;

  // Download, Cache & Sync
  final String downloadDir;
  final String cacheDir;
  final int cacheSizeBytes;
  final String syncServerUrl;
  final bool syncConnected;
  final String syncStatusText;

  DesktopSettings copyWith({
    ThemeMode? themeMode,
    bool? closeToTray,
    bool? launchMinimized,
    String? defaultSource,
    AudioQuality? preferredQuality,
    bool? autoFallbackSource,
    SongTransitionMode? transitionMode,
    int? crossfadeSeconds,
    bool? sequentialAlbumBypass,
    List<OutputDevice>? availableOutputDevices,
    String? selectedOutputDeviceId,
    bool? exclusiveWasapi,
    bool? normalizeVolume,
    bool? eqEnabled,
    LiquidGlassTier? glassTier,
    bool? reducedMotion,
    double? desktopLyricsFontSize,
    bool? desktopLyricsDualLine,
    DesktopLyricsColorPreset? desktopLyricsColorPreset,
    List<InstalledScriptSummary>? scripts,
    Object? activeScriptId = _sentinel,
    String? downloadDir,
    String? cacheDir,
    int? cacheSizeBytes,
    String? syncServerUrl,
    bool? syncConnected,
    String? syncStatusText,
  }) => DesktopSettings(
    themeMode: themeMode ?? this.themeMode,
    closeToTray: closeToTray ?? this.closeToTray,
    launchMinimized: launchMinimized ?? this.launchMinimized,
    defaultSource: defaultSource ?? this.defaultSource,
    preferredQuality: preferredQuality ?? this.preferredQuality,
    autoFallbackSource: autoFallbackSource ?? this.autoFallbackSource,
    transitionMode: transitionMode ?? this.transitionMode,
    crossfadeSeconds: (crossfadeSeconds ?? this.crossfadeSeconds).clamp(
      minCrossfadeSeconds,
      maxCrossfadeSeconds,
    ),
    sequentialAlbumBypass: sequentialAlbumBypass ?? this.sequentialAlbumBypass,
    availableOutputDevices:
        availableOutputDevices ?? this.availableOutputDevices,
    selectedOutputDeviceId:
        selectedOutputDeviceId ?? this.selectedOutputDeviceId,
    exclusiveWasapi: exclusiveWasapi ?? this.exclusiveWasapi,
    normalizeVolume: normalizeVolume ?? this.normalizeVolume,
    eqEnabled: eqEnabled ?? this.eqEnabled,
    glassTier: glassTier ?? this.glassTier,
    reducedMotion: reducedMotion ?? this.reducedMotion,
    desktopLyricsFontSize: (desktopLyricsFontSize ?? this.desktopLyricsFontSize)
        .clamp(minLyricsFontSize, maxLyricsFontSize)
        .toDouble(),
    desktopLyricsDualLine: desktopLyricsDualLine ?? this.desktopLyricsDualLine,
    desktopLyricsColorPreset:
        desktopLyricsColorPreset ?? this.desktopLyricsColorPreset,
    scripts: scripts ?? this.scripts,
    activeScriptId: identical(activeScriptId, _sentinel)
        ? this.activeScriptId
        : activeScriptId as String?,
    downloadDir: downloadDir ?? this.downloadDir,
    cacheDir: cacheDir ?? this.cacheDir,
    cacheSizeBytes: (cacheSizeBytes ?? this.cacheSizeBytes).clamp(0, 1 << 50),
    syncServerUrl: syncServerUrl ?? this.syncServerUrl,
    syncConnected: syncConnected ?? this.syncConnected,
    syncStatusText: syncStatusText ?? this.syncStatusText,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DesktopSettings &&
          themeMode == other.themeMode &&
          closeToTray == other.closeToTray &&
          launchMinimized == other.launchMinimized &&
          defaultSource == other.defaultSource &&
          preferredQuality == other.preferredQuality &&
          autoFallbackSource == other.autoFallbackSource &&
          transitionMode == other.transitionMode &&
          crossfadeSeconds == other.crossfadeSeconds &&
          sequentialAlbumBypass == other.sequentialAlbumBypass &&
          listEquals(availableOutputDevices, other.availableOutputDevices) &&
          selectedOutputDeviceId == other.selectedOutputDeviceId &&
          exclusiveWasapi == other.exclusiveWasapi &&
          normalizeVolume == other.normalizeVolume &&
          eqEnabled == other.eqEnabled &&
          glassTier == other.glassTier &&
          reducedMotion == other.reducedMotion &&
          desktopLyricsFontSize == other.desktopLyricsFontSize &&
          desktopLyricsDualLine == other.desktopLyricsDualLine &&
          desktopLyricsColorPreset == other.desktopLyricsColorPreset &&
          listEquals(scripts, other.scripts) &&
          activeScriptId == other.activeScriptId &&
          downloadDir == other.downloadDir &&
          cacheDir == other.cacheDir &&
          cacheSizeBytes == other.cacheSizeBytes &&
          syncServerUrl == other.syncServerUrl &&
          syncConnected == other.syncConnected &&
          syncStatusText == other.syncStatusText;

  @override
  int get hashCode => Object.hashAll(<Object?>[
    themeMode,
    closeToTray,
    launchMinimized,
    defaultSource,
    preferredQuality,
    autoFallbackSource,
    transitionMode,
    crossfadeSeconds,
    sequentialAlbumBypass,
    Object.hashAll(availableOutputDevices),
    selectedOutputDeviceId,
    exclusiveWasapi,
    normalizeVolume,
    eqEnabled,
    glassTier,
    reducedMotion,
    desktopLyricsFontSize,
    desktopLyricsDualLine,
    desktopLyricsColorPreset,
    Object.hashAll(scripts),
    activeScriptId,
    downloadDir,
    cacheDir,
    cacheSizeBytes,
    syncServerUrl,
    syncConnected,
    syncStatusText,
  ]);
}

/// Optional host-level action callbacks wired into the settings dialog.
@immutable
class SettingsActionCallbacks {
  const SettingsActionCallbacks({
    this.onImportScript,
    this.onImportOnlineScript,
    this.onDeleteScript,
    this.onSelectScript,
    this.onPickDownloadDir,
    this.onPickCacheDir,
    this.onClearCache,
    this.onImportBackup,
    this.onExportBackup,
    this.onConnectSync,
    this.onDisconnectSync,
    this.onOpenAudioFx,
  });

  final VoidCallback? onImportScript;
  final Future<void> Function(String url)? onImportOnlineScript;
  final ValueChanged<String>? onDeleteScript;
  final ValueChanged<String>? onSelectScript;
  final VoidCallback? onPickDownloadDir;
  final VoidCallback? onPickCacheDir;
  final VoidCallback? onClearCache;
  final VoidCallback? onImportBackup;
  final VoidCallback? onExportBackup;
  final void Function(String serverUrl, String pairingCode)? onConnectSync;
  final VoidCallback? onDisconnectSync;
  final VoidCallback? onOpenAudioFx;
}

/// Reactive state controller managing [DesktopSettings] updates.
class SettingsController extends ChangeNotifier {
  SettingsController({DesktopSettings initial = const DesktopSettings()})
    : _settings = initial;

  DesktopSettings _settings;

  DesktopSettings get settings => _settings;

  void update(DesktopSettings next) {
    if (_settings == next) return;
    _settings = next;
    notifyListeners();
  }

  void setThemeMode(ThemeMode mode) =>
      update(_settings.copyWith(themeMode: mode));

  void setCloseToTray(bool value) =>
      update(_settings.copyWith(closeToTray: value));

  void setLaunchMinimized(bool value) =>
      update(_settings.copyWith(launchMinimized: value));

  void setDefaultSource(String source) =>
      update(_settings.copyWith(defaultSource: source));

  void setPreferredQuality(AudioQuality quality) =>
      update(_settings.copyWith(preferredQuality: quality));

  void setAutoFallbackSource(bool value) =>
      update(_settings.copyWith(autoFallbackSource: value));

  void setTransitionMode(SongTransitionMode mode) =>
      update(_settings.copyWith(transitionMode: mode));

  void setCrossfadeSeconds(int seconds) =>
      update(_settings.copyWith(crossfadeSeconds: seconds));

  void setSequentialAlbumBypass(bool value) =>
      update(_settings.copyWith(sequentialAlbumBypass: value));

  void setOutputDevices(List<OutputDevice> devices) => update(
    _settings.copyWith(
      availableOutputDevices: List<OutputDevice>.unmodifiable(devices),
    ),
  );

  void setSelectedOutputDeviceId(String deviceId) =>
      update(_settings.copyWith(selectedOutputDeviceId: deviceId));

  void setExclusiveWasapi(bool value) =>
      update(_settings.copyWith(exclusiveWasapi: value));

  void setNormalizeVolume(bool value) =>
      update(_settings.copyWith(normalizeVolume: value));

  void setEqEnabled(bool value) =>
      update(_settings.copyWith(eqEnabled: value));

  void setGlassTier(LiquidGlassTier tier) =>
      update(_settings.copyWith(glassTier: tier));

  void setReducedMotion(bool value) =>
      update(_settings.copyWith(reducedMotion: value));

  void setDesktopLyricsFontSize(double size) =>
      update(_settings.copyWith(desktopLyricsFontSize: size));

  void setDesktopLyricsDualLine(bool value) =>
      update(_settings.copyWith(desktopLyricsDualLine: value));

  void setDesktopLyricsColorPreset(DesktopLyricsColorPreset preset) =>
      update(_settings.copyWith(desktopLyricsColorPreset: preset));

  void setScripts(
    List<InstalledScriptSummary> scripts, {
    Object? activeScriptId = _sentinel,
  }) {
    final immutableList = List<InstalledScriptSummary>.unmodifiable(scripts);
    update(
      _settings.copyWith(
        scripts: immutableList,
        activeScriptId: activeScriptId,
      ),
    );
  }

  void setActiveScriptId(String? scriptId) =>
      update(_settings.copyWith(activeScriptId: scriptId));

  void removeScript(String scriptId) {
    final remaining = _settings.scripts
        .where((s) => s.id != scriptId)
        .toList(growable: false);
    final nextActive = _settings.activeScriptId == scriptId
        ? (remaining.isNotEmpty ? remaining.first.id : null)
        : _settings.activeScriptId;
    update(
      _settings.copyWith(scripts: remaining, activeScriptId: nextActive),
    );
  }

  void setDownloadDir(String path) =>
      update(_settings.copyWith(downloadDir: path));

  void setCacheDir(String path) => update(_settings.copyWith(cacheDir: path));

  void setCacheSizeBytes(int bytes) =>
      update(_settings.copyWith(cacheSizeBytes: bytes));

  void setSyncState({
    String? serverUrl,
    bool? connected,
    String? statusText,
  }) => update(
    _settings.copyWith(
      syncServerUrl: serverUrl,
      syncConnected: connected,
      syncStatusText: statusText,
    ),
  );
}

/// Formats byte counts into compact human-readable storage strings.
String formatByteSize(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = <String>['B', 'KB', 'MB', 'GB'];
  double value = bytes.toDouble();
  int unitIndex = 0;
  while (value >= 1024 && unitIndex < units.length - 1) {
    value /= 1024;
    unitIndex++;
  }
  if (unitIndex == 0) return '${value.round()} B';
  return '${value.toStringAsFixed(value >= 100 ? 0 : 1)} ${units[unitIndex]}';
}
