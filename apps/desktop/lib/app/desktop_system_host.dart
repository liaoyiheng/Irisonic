import 'dart:async';
import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../core/audio/audio_port.dart';
import '../core/system/desktop_system_bridge.dart';
import '../core/system/win32_window_ffi.dart';
import '../core/window/window_ipc_hub.dart';

/// Owns Windows system integrations for the primary window: multi-window IPC,
/// SMTC, system tray, global hotkeys, window close interception, and ordered exit.
class DesktopSystemHost with WindowListener {
  DesktopSystemHost({
    required this.playback,
    required this.shouldCloseToTray,
    required this.onCheckpoint,
    required this.onDisposeAudio,
    required this.onDisposeSdk,
    required this.onDisposeDb,
    this.singleInstanceMutex,
    this.playbackGeneration,
  });

  final PlaybackCommands playback;
  final bool Function() shouldCloseToTray;
  final Future<void> Function() onCheckpoint;
  final Future<void> Function() onDisposeAudio;
  final Future<void> Function() onDisposeSdk;
  final Future<void> Function() onDisposeDb;
  final SingleInstanceMutex? singleInstanceMutex;
  final int Function()? playbackGeneration;

  DesktopMultiWindowTransport? _transport;
  PrimaryWindowIpcHost? _ipcHost;
  SmtcBridge? _smtc;
  GlobalHotkeyBridge? _hotkeys;
  TrayBridge? _tray;
  DesktopShutdownCoordinator? _shutdownCoordinator;

  String? _miniPlayerWindowId;
  String? _desktopLyricsWindowId;
  bool _lyricsLocked = false;
  bool _windowListenerAttached = false;
  bool _exiting = false;
  bool _started = false;

  PrimaryWindowIpcHost? get ipcHost => _ipcHost;
  bool get lyricsLocked => _lyricsLocked;

  Future<void> start({required bool taskbarIsLight}) async {
    if (_started || !Platform.isWindows) return;
    _started = true;

    await _startMultiWindowHost();
    await _startSmtc();
    await _startTray(taskbarIsLight: taskbarIsLight);
    await _startHotkeys();
    await _attachWindowListener();

    _shutdownCoordinator = DesktopShutdownCoordinator(
      unbindHotkeys: () async => _hotkeys?.dispose(),
      closeChildren: () async => _ipcHost?.closeAllChildren(),
      checkpoint: onCheckpoint,
      disposeSmtc: () async => _smtc?.dispose(),
      disposeAudio: onDisposeAudio,
      disposeSdk: onDisposeSdk,
      disposeDb: onDisposeDb,
    );
  }

  Future<void> _startMultiWindowHost() async {
    try {
      final transport = await DesktopMultiWindowTransport.fromCurrentEngine();
      final host = PrimaryWindowIpcHost(
        transport: transport,
        playback: playback,
        playbackGeneration: playbackGeneration,
        onFocusPrimary: focusPrimaryWindow,
        onToggleLyricsLock: toggleLyricsLock,
        onSetMiniPlayerMode: (_) {},
      );
      await host.start();
      _transport = transport;
      _ipcHost = host;
    } catch (error) {
      debugPrint('Multi-window host init skipped: ${error.runtimeType}');
    }
  }

  Future<void> _startSmtc() async {
    try {
      final smtc = SmtcBridge(playback);
      await smtc.start();
      _smtc = smtc;
    } catch (error) {
      debugPrint('SMTC bridge init skipped: ${error.runtimeType}');
    }
  }

  Future<void> _startTray({required bool taskbarIsLight}) async {
    try {
      final tray = TrayBridge(
        onShowPrimary: focusPrimaryWindow,
        onTogglePlayback: () =>
            playback.dispatch(const TogglePlayPauseCommand()),
        onToggleMiniPlayer: toggleMiniPlayer,
        onToggleDesktopLyrics: toggleDesktopLyrics,
        onUnlockLyrics: unlockDesktopLyrics,
        onExit: requestFullExit,
      );
      await tray.start(taskbarIsLight: taskbarIsLight);
      _tray = tray;
    } catch (error) {
      debugPrint('Tray bridge init skipped: ${error.runtimeType}');
    }
  }

  Future<void> _startHotkeys() async {
    try {
      final hotkeys = GlobalHotkeyBridge();
      await hotkeys.register(
        'toggle_mini_player',
        HotKey(
          key: PhysicalKeyboardKey.keyM,
          modifiers: <HotKeyModifier>[
            HotKeyModifier.control,
            HotKeyModifier.shift,
          ],
          scope: HotKeyScope.system,
        ),
        toggleMiniPlayer,
      );
      await hotkeys.register(
        'toggle_desktop_lyrics',
        HotKey(
          key: PhysicalKeyboardKey.keyU,
          modifiers: <HotKeyModifier>[
            HotKeyModifier.control,
            HotKeyModifier.alt,
          ],
          scope: HotKeyScope.system,
        ),
        toggleDesktopLyrics,
      );
      _hotkeys = hotkeys;
    } catch (error) {
      debugPrint('Global hotkey init skipped: ${error.runtimeType}');
    }
  }

  Future<void> _attachWindowListener() async {
    try {
      await windowManager.ensureInitialized();
      await windowManager.setPreventClose(true);
      windowManager.addListener(this);
      _windowListenerAttached = true;
    } catch (error) {
      debugPrint('Window listener attach skipped: ${error.runtimeType}');
    }
  }

  Future<void> focusPrimaryWindow() async {
    if (!Platform.isWindows) return;
    try {
      final minimized = await windowManager.isMinimized();
      if (minimized) await windowManager.restore();
      await windowManager.show();
      await windowManager.focus();
    } catch (error) {
      debugPrint('Focus primary window failed: ${error.runtimeType}');
    }
  }

  Future<void> toggleMiniPlayer() async {
    final transport = _transport;
    if (transport == null) return;
    final currentId = _miniPlayerWindowId;
    if (currentId != null && await _windowExists(currentId)) {
      _miniPlayerWindowId = null;
      await transport.closeWindow(currentId);
      return;
    }
    final created = await transport.createChild(WindowRole.miniPlayer);
    _miniPlayerWindowId = created.windowId;
  }

  Future<void> toggleDesktopLyrics() async {
    final transport = _transport;
    if (transport == null) return;
    final currentId = _desktopLyricsWindowId;
    if (currentId != null && await _windowExists(currentId)) {
      _desktopLyricsWindowId = null;
      await transport.closeWindow(currentId);
      return;
    }
    final created = await transport.createChild(WindowRole.desktopLyrics);
    _desktopLyricsWindowId = created.windowId;
  }

  Future<void> toggleLyricsLock() async {
    _lyricsLocked = !_lyricsLocked;
    await _ipcHost?.publishLyrics(null, locked: _lyricsLocked);
  }

  Future<void> unlockDesktopLyrics() async {
    if (!_lyricsLocked) return;
    _lyricsLocked = false;
    await _ipcHost?.publishLyrics(null, locked: false);
  }

  Future<void> publishLyricsProjection(ProjectionLyricSnapshot? lyrics) async {
    await _ipcHost?.publishLyrics(lyrics, locked: _lyricsLocked);
  }

  Future<void> startWindowDrag() async {
    if (!Platform.isWindows) return;
    await windowManager.startDragging();
  }

  Future<void> minimizeWindow() async {
    if (!Platform.isWindows) return;
    await windowManager.minimize();
  }

  Future<void> toggleMaximizeWindow() async {
    if (!Platform.isWindows) return;
    if (await windowManager.isMaximized()) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
  }

  Future<void> requestWindowClose() async {
    if (!Platform.isWindows) return;
    if (shouldCloseToTray()) {
      await windowManager.hide();
      return;
    }
    await requestFullExit();
  }

  @override
  void onWindowClose() {
    unawaited(requestWindowClose());
  }

  Future<void> requestFullExit() async {
    if (_exiting) return;
    _exiting = true;
    await dispose();
    if (Platform.isWindows) {
      try {
        await windowManager.setPreventClose(false);
        await windowManager.destroy();
      } catch (_) {
        exit(0);
      }
    }
  }

  Future<bool> _windowExists(String windowId) async {
    try {
      final windows = await WindowController.getAll();
      return windows.any((w) => w.windowId == windowId);
    } catch (_) {
      return false;
    }
  }

  Future<void> dispose() async {
    if (_windowListenerAttached) {
      windowManager.removeListener(this);
      _windowListenerAttached = false;
    }
    if (_shutdownCoordinator != null) {
      await _shutdownCoordinator!.shutdown();
    }
    await _tray?.dispose();
    await _ipcHost?.dispose();
    singleInstanceMutex?.dispose();
  }
}
