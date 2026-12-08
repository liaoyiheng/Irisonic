import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../core/audio/audio_port.dart';
import '../core/sdk/catalog_port.dart';
import '../core/window/window_roles.dart';
import '../features/audio_fx/audio_fx_controller.dart';
import '../features/common/content_services.dart';
import '../features/library/library_controller.dart';
import '../features/player/immersive_player.dart';
import '../features/settings/settings_model.dart';

/// Holds runtime service ports owned exclusively by the primary window.
class PrimaryRuntimePorts {
  const PrimaryRuntimePorts({
    required this.playback,
    this.audio,
    this.catalog,
    this.userSource,
    this.contentServices,
    this.libraryController,
    this.settingsController,
    this.settingsCallbacks = const SettingsActionCallbacks(),
    this.audioFx,
    this.lyricLoader,
    this.onToggleMiniPlayer,
    this.onToggleDesktopLyrics,
    this.onRevealTrackInExplorer,
    this.onRequestWindowDrag,
    this.onRequestMinimize,
    this.onRequestToggleMaximize,
    this.onRequestClose,
    this.extraDispose,
  });

  final PlaybackCommands playback;
  final AudioPort? audio;
  final CatalogPort? catalog;
  final UserSourcePort? userSource;
  final ContentServices? contentServices;
  final LibraryController? libraryController;
  final SettingsController? settingsController;
  final SettingsActionCallbacks settingsCallbacks;
  final AudioFxController? audioFx;
  final LyricLoader? lyricLoader;
  final VoidCallback? onToggleMiniPlayer;
  final VoidCallback? onToggleDesktopLyrics;
  final VoidCallback? onRevealTrackInExplorer;
  final VoidCallback? onRequestWindowDrag;
  final VoidCallback? onRequestMinimize;
  final VoidCallback? onRequestToggleMaximize;
  final VoidCallback? onRequestClose;
  final Future<void> Function()? extraDispose;

  /// Disposes attached ports safely in reverse ownership order.
  Future<void> dispose() async {
    await _safeDispose('extra', extraDispose);
    await _safeDispose('playback', playback.dispose);
    await _safeDispose('audio', audio?.dispose);
    await _safeDispose('userSource', userSource?.dispose);
    await _safeDispose('catalog', catalog?.dispose);
  }

  static Future<void> _safeDispose(
    String name,
    Future<void> Function()? disposeFn,
  ) async {
    if (disposeFn == null) return;
    try {
      await disposeFn();
    } catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'irisonic_desktop',
          context: ErrorDescription('disposing $name runtime port'),
        ),
      );
    }
  }
}

typedef PrimaryPortsFactory = Future<PrimaryRuntimePorts> Function();

/// Local in-memory [PlaybackCommands] implementation for Wave D1 shell preview & tests.
class InMemoryPlaybackCommands implements PlaybackCommands {
  InMemoryPlaybackCommands({
    PlaybackSnapshot initial = PlaybackSnapshot.empty,
  }) : _snapshot = ValueNotifier<PlaybackSnapshot>(initial);

  final ValueNotifier<PlaybackSnapshot> _snapshot;
  bool _disposed = false;

  @override
  ValueListenable<PlaybackSnapshot> get snapshot => _snapshot;

  @override
  Future<CommandAck> dispatch(PlaybackCommand command) async {
    final current = _snapshot.value;
    if (_disposed) {
      return CommandAck(
        requestId: command.requestId,
        ok: false,
        revision: current.revision,
        error: 'PlaybackCommands has been disposed',
      );
    }

    final next = _applyCommand(current, command);
    _snapshot.value = next;
    return CommandAck(
      requestId: command.requestId,
      ok: true,
      revision: next.revision,
    );
  }

  PlaybackSnapshot _applyCommand(
    PlaybackSnapshot current,
    PlaybackCommand command,
  ) {
    final nextRevision = current.revision + 1;
    return switch (command) {
      PlayCommand() => _applyPlay(current, command, nextRevision),
      PauseCommand() => current.copyWith(
        revision: nextRevision,
        isPlaying: false,
      ),
      TogglePlayPauseCommand() => current.copyWith(
        revision: nextRevision,
        isPlaying: !current.isPlaying,
      ),
      NextTrackCommand() => _applyStep(current, 1, nextRevision),
      PreviousTrackCommand() => _applyStep(current, -1, nextRevision),
      SeekCommand(:final positionMs) => current.copyWith(
        revision: nextRevision,
        positionMs: _clampPosition(positionMs, current.durationMs),
      ),
      SetVolumeCommand(:final volumePercent) => current.copyWith(
        revision: nextRevision,
        volumePercent: volumePercent.clamp(0, 100),
      ),
      CyclePlayModeCommand() => current.copyWith(
        revision: nextRevision,
        playMode: current.playMode.next(),
      ),
      ToggleFavoriteCommand() => current.copyWith(
        revision: nextRevision,
        isFavorite: !current.isFavorite,
      ),
    };
  }

  PlaybackSnapshot _applyPlay(
    PlaybackSnapshot current,
    PlayCommand command,
    int revision,
  ) {
    final queue = command.queue ?? current.queue;
    var index = command.index ?? current.currentIndex;
    var track = command.track ?? current.currentTrack;

    if (track != null && queue.isNotEmpty) {
      final matched = queue.indexWhere((item) => item.id == track!.id);
      if (matched >= 0) index = matched;
    } else if (track == null && index >= 0 && index < queue.length) {
      track = queue[index];
    }

    return current.copyWith(
      revision: revision,
      queue: queue,
      currentIndex: index,
      currentTrack: track,
      isPlaying: true,
    );
  }

  PlaybackSnapshot _applyStep(
    PlaybackSnapshot current,
    int delta,
    int revision,
  ) {
    if (current.queue.isEmpty) {
      return current.copyWith(revision: revision, positionMs: 0);
    }
    final length = current.queue.length;
    final baseIndex = current.currentIndex < 0 ? 0 : current.currentIndex;
    final nextIndex = (baseIndex + delta + length) % length;
    return current.copyWith(
      revision: revision,
      currentIndex: nextIndex,
      currentTrack: current.queue[nextIndex],
      positionMs: 0,
    );
  }

  int _clampPosition(int positionMs, int durationMs) {
    if (positionMs <= 0) return 0;
    if (durationMs > 0 && positionMs > durationMs) return durationMs;
    return positionMs;
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _snapshot.dispose();
  }
}

/// Application bootstrap coordinating window role isolation and runtime ports.
class AppBootstrap {
  AppBootstrap._({
    required this.role,
    required this.primaryPorts,
    required this.themeMode,
    this.primaryWindowId,
  });

  final WindowRole role;

  /// Non-null only when [role] is [WindowRole.primary].
  final PrimaryRuntimePorts? primaryPorts;
  final ValueNotifier<ThemeMode> themeMode;

  /// Primary window ID provided to secondary projection windows.
  final String? primaryWindowId;

  /// Starts the application for [role], opening primary ports only for primary.
  static Future<AppBootstrap> start(
    WindowRole role, {
    PrimaryPortsFactory? primaryPortsFactory,
    ThemeMode initialThemeMode = ThemeMode.dark,
    String? primaryWindowId,
  }) async {
    PrimaryRuntimePorts? ports;
    if (role == WindowRole.primary) {
      ports = primaryPortsFactory != null
          ? await primaryPortsFactory()
          : PrimaryRuntimePorts(playback: InMemoryPlaybackCommands());
    }
    final effectiveTheme =
        ports?.settingsController?.settings.themeMode ?? initialThemeMode;
    return AppBootstrap._(
      role: role,
      primaryPorts: ports,
      themeMode: ValueNotifier<ThemeMode>(effectiveTheme),
      primaryWindowId: primaryWindowId,
    );
  }

  /// Toggles between light and dark desktop theme modes.
  void toggleThemeMode() {
    final next = themeMode.value == ThemeMode.dark
        ? ThemeMode.light
        : ThemeMode.dark;
    themeMode.value = next;
    primaryPorts?.settingsController?.setThemeMode(next);
  }

  /// Releases primary runtime ports (if owned) and theme state.
  Future<void> dispose() async {
    await primaryPorts?.dispose();
    themeMode.dispose();
  }
}
