import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../lyrics/lyric_parser.dart';

/// Morphologies supported by the floating MiniPlayer window (spec §5.1).
enum MiniPlayerMode {
  expanded(Size(300, 560), '展开'),
  fullCover(Size(300, 360), '封面'),
  compact(Size(360, 64), '紧凑');

  const MiniPlayerMode(this.targetSize, this.label);

  /// Target logical window size in dp when switching into this morphology.
  final Size targetSize;

  /// Human-readable Chinese label shown in tooltips and mode pills.
  final String label;

  /// Cycles to the next morphology in order: expanded -> fullCover -> compact.
  MiniPlayerMode get next => switch (this) {
    MiniPlayerMode.expanded => MiniPlayerMode.fullCover,
    MiniPlayerMode.fullCover => MiniPlayerMode.compact,
    MiniPlayerMode.compact => MiniPlayerMode.expanded,
  };
}

/// Active body tab inside the expanded MiniPlayer morphology.
enum MiniPlayerTab {
  lyrics('歌词'),
  queue('队列');

  const MiniPlayerTab(this.label);

  final String label;
}

/// Line layout options for the transparent desktop lyrics window.
enum DesktopLyricsLayout {
  singleLine('单行'),
  dualAlternating('双行'),
  mainWithTranslation('双语');

  const DesktopLyricsLayout(this.label);

  final String label;

  /// Cycles through singleLine -> dualAlternating -> mainWithTranslation.
  DesktopLyricsLayout get next => switch (this) {
    DesktopLyricsLayout.singleLine => DesktopLyricsLayout.dualAlternating,
    DesktopLyricsLayout.dualAlternating =>
      DesktopLyricsLayout.mainWithTranslation,
    DesktopLyricsLayout.mainWithTranslation => DesktopLyricsLayout.singleLine,
  };
}

/// Curated high-contrast color presets for borderless desktop lyrics.
enum DesktopLyricsPreset {
  appleWhite(
    label: 'Apple 白',
    sungColor: Color(0xFFFFFFFF),
    upcomingColor: Color(0xC7E5E5EA),
    strokeColor: Color(0xD9000000),
  ),
  themeRed(
    label: '主题红',
    sungColor: Color(0xFFFF375F),
    upcomingColor: Color(0xD9FFF0F3),
    strokeColor: Color(0xD91A060B),
  ),
  neonCyan(
    label: '霓虹青',
    sungColor: Color(0xFF40F2FF),
    upcomingColor: Color(0xD4E8FDFF),
    strokeColor: Color(0xD9001A22),
  ),
  warmGold(
    label: '暖金',
    sungColor: Color(0xFFFFD166),
    upcomingColor: Color(0xD9FFF6DE),
    strokeColor: Color(0xD9241800),
  );

  const DesktopLyricsPreset({
    required this.label,
    required this.sungColor,
    required this.upcomingColor,
    required this.strokeColor,
  });

  final String label;
  final Color sungColor;
  final Color upcomingColor;
  final Color strokeColor;

  /// Cycles through appleWhite -> themeRed -> neonCyan -> warmGold.
  DesktopLyricsPreset get next => switch (this) {
    DesktopLyricsPreset.appleWhite => DesktopLyricsPreset.themeRed,
    DesktopLyricsPreset.themeRed => DesktopLyricsPreset.neonCyan,
    DesktopLyricsPreset.neonCyan => DesktopLyricsPreset.warmGold,
    DesktopLyricsPreset.warmGold => DesktopLyricsPreset.appleWhite,
  };
}

/// Immutable typography, color, alignment, and layout style for desktop lyrics.
@immutable
class DesktopLyricsStyle {
  const DesktopLyricsStyle({
    double fontSize = defaultFontSize,
    this.fontWeight = FontWeight.w800,
    this.sungColor = const Color(0xFFFFFFFF),
    this.upcomingColor = const Color(0xC7E5E5EA),
    this.strokeColor = const Color(0xD9000000),
    this.textAlign = TextAlign.center,
    this.layout = DesktopLyricsLayout.mainWithTranslation,
  }) : fontSize = fontSize < minFontSize
           ? minFontSize
           : (fontSize > maxFontSize ? maxFontSize : fontSize);

  static const double minFontSize = 20.0;
  static const double maxFontSize = 48.0;
  static const double defaultFontSize = 30.0;

  final double fontSize;
  final FontWeight fontWeight;
  final Color sungColor;
  final Color upcomingColor;
  final Color strokeColor;
  final TextAlign textAlign;
  final DesktopLyricsLayout layout;

  /// Creates a style initialized from a curated [DesktopLyricsPreset].
  factory DesktopLyricsStyle.fromPreset(
    DesktopLyricsPreset preset, {
    double fontSize = defaultFontSize,
    FontWeight fontWeight = FontWeight.w800,
    TextAlign textAlign = TextAlign.center,
    DesktopLyricsLayout layout = DesktopLyricsLayout.mainWithTranslation,
  }) {
    return DesktopLyricsStyle(
      fontSize: fontSize,
      fontWeight: fontWeight,
      sungColor: preset.sungColor,
      upcomingColor: preset.upcomingColor,
      strokeColor: preset.strokeColor,
      textAlign: textAlign,
      layout: layout,
    );
  }

  /// Returns a copy with colors replaced from [preset].
  DesktopLyricsStyle applyPreset(DesktopLyricsPreset preset) {
    return copyWith(
      sungColor: preset.sungColor,
      upcomingColor: preset.upcomingColor,
      strokeColor: preset.strokeColor,
    );
  }

  DesktopLyricsStyle copyWith({
    double? fontSize,
    FontWeight? fontWeight,
    Color? sungColor,
    Color? upcomingColor,
    Color? strokeColor,
    TextAlign? textAlign,
    DesktopLyricsLayout? layout,
  }) {
    return DesktopLyricsStyle(
      fontSize: fontSize ?? this.fontSize,
      fontWeight: fontWeight ?? this.fontWeight,
      sungColor: sungColor ?? this.sungColor,
      upcomingColor: upcomingColor ?? this.upcomingColor,
      strokeColor: strokeColor ?? this.strokeColor,
      textAlign: textAlign ?? this.textAlign,
      layout: layout ?? this.layout,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DesktopLyricsStyle &&
          fontSize == other.fontSize &&
          fontWeight == other.fontWeight &&
          sungColor == other.sungColor &&
          upcomingColor == other.upcomingColor &&
          strokeColor == other.strokeColor &&
          textAlign == other.textAlign &&
          layout == other.layout;

  @override
  int get hashCode => Object.hash(
    fontSize,
    fontWeight,
    sungColor,
    upcomingColor,
    strokeColor,
    textAlign,
    layout,
  );
}

/// Sanitized queue track entry projected to floating windows.
@immutable
class FloatingQueueItem {
  const FloatingQueueItem({
    required this.id,
    required this.title,
    required this.artist,
    this.coverUrl,
    this.durationLabel = '',
  });

  final String id;
  final String title;
  final String artist;
  final String? coverUrl;
  final String durationLabel;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FloatingQueueItem &&
          id == other.id &&
          title == other.title &&
          artist == other.artist &&
          coverUrl == other.coverUrl &&
          durationLabel == other.durationLabel;

  @override
  int get hashCode => Object.hash(id, title, artist, coverUrl, durationLabel);
}

/// Immutable sanitized playback projection for MiniPlayer and Desktop Lyrics.
@immutable
class FloatingPlaybackViewModel {
  const FloatingPlaybackViewModel({
    this.title = '',
    this.artist = '',
    this.coverUrl,
    this.isPlaying = false,
    this.positionMs = 0,
    this.durationMs = 0,
    int volumePercent = 80,
    this.isFavorite = false,
    this.timeline = LyricTimeline.empty,
    this.queueItems = const <FloatingQueueItem>[],
    this.currentIndex = -1,
  }) : volumePercent = volumePercent < 0
           ? 0
           : (volumePercent > 100 ? 100 : volumePercent);

  static const FloatingPlaybackViewModel empty = FloatingPlaybackViewModel();
  static const Object _unset = Object();

  final String title;
  final String artist;
  final String? coverUrl;
  final bool isPlaying;
  final int positionMs;
  final int durationMs;
  final int volumePercent;
  final bool isFavorite;
  final LyricTimeline timeline;
  final List<FloatingQueueItem> queueItems;
  final int currentIndex;

  String get displayTitle => title.trim().isEmpty ? '未播放曲目' : title.trim();

  String get displayArtist => artist.trim().isEmpty ? 'Irisonic' : artist.trim();

  double get progress =>
      durationMs <= 0 ? 0.0 : (positionMs / durationMs).clamp(0.0, 1.0);

  FloatingPlaybackViewModel copyWith({
    String? title,
    String? artist,
    Object? coverUrl = _unset,
    bool? isPlaying,
    int? positionMs,
    int? durationMs,
    int? volumePercent,
    bool? isFavorite,
    LyricTimeline? timeline,
    List<FloatingQueueItem>? queueItems,
    int? currentIndex,
  }) {
    return FloatingPlaybackViewModel(
      title: title ?? this.title,
      artist: artist ?? this.artist,
      coverUrl: identical(coverUrl, _unset)
          ? this.coverUrl
          : coverUrl as String?,
      isPlaying: isPlaying ?? this.isPlaying,
      positionMs: positionMs ?? this.positionMs,
      durationMs: durationMs ?? this.durationMs,
      volumePercent: volumePercent ?? this.volumePercent,
      isFavorite: isFavorite ?? this.isFavorite,
      timeline: timeline ?? this.timeline,
      queueItems: queueItems ?? this.queueItems,
      currentIndex: currentIndex ?? this.currentIndex,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FloatingPlaybackViewModel &&
          title == other.title &&
          artist == other.artist &&
          coverUrl == other.coverUrl &&
          isPlaying == other.isPlaying &&
          positionMs == other.positionMs &&
          durationMs == other.durationMs &&
          volumePercent == other.volumePercent &&
          isFavorite == other.isFavorite &&
          timeline == other.timeline &&
          listEquals(queueItems, other.queueItems) &&
          currentIndex == other.currentIndex;

  @override
  int get hashCode => Object.hash(
    title,
    artist,
    coverUrl,
    isPlaying,
    positionMs,
    durationMs,
    volumePercent,
    isFavorite,
    timeline,
    Object.hashAll(queueItems),
    currentIndex,
  );
}

/// Callback contract linking floating window chrome to host window/IPC layers.
@immutable
class FloatingWindowActions {
  const FloatingWindowActions({
    this.onTogglePlayPause,
    this.onNext,
    this.onPrevious,
    this.onSeek,
    this.onVolumeChanged,
    this.onSelectQueueIndex,
    this.onReorderQueue,
    this.onRestorePrimary,
    this.onCloseWindow,
    this.onToggleAlwaysOnTop,
    this.onRequestWindowSize,
    this.onToggleClickThrough,
    this.onStartWindowDrag,
  });

  final VoidCallback? onTogglePlayPause;
  final VoidCallback? onNext;
  final VoidCallback? onPrevious;
  final ValueChanged<int>? onSeek;
  final ValueChanged<int>? onVolumeChanged;
  final ValueChanged<int>? onSelectQueueIndex;
  final void Function(int oldIndex, int newIndex)? onReorderQueue;
  final VoidCallback? onRestorePrimary;
  final VoidCallback? onCloseWindow;
  final ValueChanged<bool>? onToggleAlwaysOnTop;
  final ValueChanged<Size>? onRequestWindowSize;
  final ValueChanged<bool>? onToggleClickThrough;
  final VoidCallback? onStartWindowDrag;
}

/// Shared keys exposed for deterministic interaction and widget testing.
abstract final class MiniPlayerKeys {
  static const Key topBar = ValueKey<String>('mini_player_top_bar');
  static const Key lyricsTab = ValueKey<String>('mini_player_tab_lyrics');
  static const Key queueTab = ValueKey<String>('mini_player_tab_queue');
  static const Key modeSwitch = ValueKey<String>('mini_player_mode_switch');
  static const Key expandButton = ValueKey<String>('mini_player_expand_button');
  static const Key moreButton = ValueKey<String>('mini_player_more_button');
  static const Key volumeButton = ValueKey<String>('mini_player_volume_button');
  static const Key pinButton = ValueKey<String>('mini_player_pin_button');
  static const Key restoreButton = ValueKey<String>('mini_player_restore_btn');
  static const Key closeButton = ValueKey<String>('mini_player_close_button');
  static const Key playPause = ValueKey<String>('mini_player_play_pause');
  static const Key previous = ValueKey<String>('mini_player_previous');
  static const Key next = ValueKey<String>('mini_player_next');
  static const Key fullCoverArea = ValueKey<String>('mini_player_full_cover');
  static const Key compactStrip = ValueKey<String>('mini_player_compact_strip');
}
