import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:smtc_windows/smtc_windows.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../audio/audio_port.dart';
import '../theme/irisonic_assets.dart';
import '../window/window_ipc_protocol.dart';
import '../window/window_roles.dart';
import 'win32_window_ffi.dart';

class DesktopMultiWindowTransport implements WindowIpcTransport {
  DesktopMultiWindowTransport(this.controller);

  static const _message = 'irisonic.ipc';
  static const _close = 'irisonic.closeChild';
  static const _timeout = Duration(seconds: 5);
  final WindowController controller;

  static Future<DesktopMultiWindowTransport> fromCurrentEngine() async =>
      DesktopMultiWindowTransport(await WindowController.fromCurrentEngine());

  @override
  String get windowId => controller.windowId;

  Future<WindowController> createChild(WindowRole role) {
    if (role == WindowRole.primary) throw ArgumentError.value(role, 'role');
    return WindowController.create(
      WindowConfiguration(
        hiddenAtLaunch: true,
        arguments: jsonEncode({'role': role.name, 'primaryWindowId': windowId}),
      ),
    ).timeout(_timeout);
  }

  @override
  Future<void> setHandler(WindowIpcHandler? handler) => controller
      .setWindowMethodHandler(
        handler == null
            ? null
            : (call) async {
                if (call.method == _message) {
                  return handler(WindowIpcProtocol.decode(call.arguments));
                }
                if (call.method == _close && controller.arguments.isNotEmpty) {
                  await windowManager.ensureInitialized();
                  await windowManager.setPreventClose(false);
                  await windowManager.close();
                  return WindowIpcProtocol.ack;
                }
                throw const FormatException('Unknown multi-window method');
              },
      )
      .timeout(_timeout);

  @override
  Future<Object?> send(String targetWindowId, WindowIpcEnvelope message) async {
    try {
      return await WindowController.fromWindowId(targetWindowId)
          .invokeMethod<Object?>(_message, message.toMap())
          .timeout(_timeout);
    } on WindowChannelException catch (error) {
      if (error.code == 'CHANNEL_UNREGISTERED' &&
          !await _exists(targetWindowId)) {
        throw WindowIpcTargetClosed(targetWindowId);
      }
      rethrow;
    }
  }

  Future<bool> _exists(String windowId) async =>
      (await WindowController.getAll().timeout(_timeout))
          .any((window) => window.windowId == windowId);

  @override
  Future<void> closeWindow(String targetWindowId) async {
    if (targetWindowId == windowId) throw ArgumentError.value(targetWindowId);
    if (!await _exists(targetWindowId)) return;
    final target = WindowController.fromWindowId(targetWindowId);
    try {
      await target.invokeMethod<Object?>(_close).timeout(_timeout);
    } on WindowChannelException {
      if (await _exists(targetWindowId)) rethrow;
      return;
    }
    final elapsed = Stopwatch()..start();
    while (await _exists(targetWindowId)) {
      if (elapsed.elapsed >= _timeout) {
        throw TimeoutException('Child window did not close');
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }
}

typedef DesktopAction = FutureOr<void> Function();

/// Owned by the primary engine. Snapshot writes are serialized and coalesced.
class SmtcBridge {
  SmtcBridge(this.playback);

  final PlaybackCommands playback;
  static SmtcBridge? _owner;
  SMTCWindows? _smtc;
  StreamSubscription<PressedButton>? _buttons;
  Future<void>? _starting;
  Future<void>? _writing;
  Future<void>? _disposing;
  PlaybackSnapshot? _pending;
  PlaybackSnapshot? _published;
  bool _disposed = false;

  Future<void> start() {
    if (!Platform.isWindows) return Future.value();
    if (_disposed) throw StateError('SMTC bridge disposed');
    return _starting ??= _start();
  }

  Future<void> _start() async {
    if (_owner != null) {
      throw StateError('SMTC already has a primary engine owner');
    }
    _owner = this;
    try {
      await SMTCWindows.initialize();
      final smtc = _smtc = SMTCWindows();
      await smtc.setIsStopEnabled(true);
      _buttons = smtc.buttonPressStream.listen(
        (button) => unawaited(_handleButton(button)),
        onError: (Object error, StackTrace stack) =>
            _log('SMTC button stream', error),
      );
      playback.snapshot.addListener(_queueSnapshot);
      _queueSnapshot();
      await _writing;
    } catch (_) {
      await _release();
      rethrow;
    }
  }

  void _queueSnapshot() {
    if (_disposed) return;
    _pending = playback.snapshot.value;
    _writing ??= Future<void>.microtask(_writeSnapshots);
  }

  Future<void> _writeSnapshots() async {
    try {
      while (!_disposed && _pending != null) {
        final snapshot = _pending!;
        _pending = null;
        await _publish(snapshot);
      }
    } finally {
      _writing = null;
    }
  }

  Future<void> _publish(PlaybackSnapshot snapshot) async {
    final smtc = _smtc!;
    final previous = _published;
    final track = snapshot.currentTrack;
    try {
      if (previous == null || previous.currentTrack != track) {
        if (track == null) {
          await smtc.clearMetadata();
        } else {
          await smtc.updateMetadata(
            MusicMetadata(
              title: track.name,
              artist: track.singer,
              album: track.albumName,
              thumbnail: track.picUrl,
            ),
          );
        }
      }
      final status = track == null
          ? PlaybackStatus.closed
          : switch (snapshot) {
              PlaybackSnapshot(isBuffering: true) => PlaybackStatus.changing,
              PlaybackSnapshot(isPlaying: true) => PlaybackStatus.playing,
              _ => PlaybackStatus.paused,
            };
      if (smtc.status != status) await smtc.setPlaybackStatus(status);
      if (previous == null || previous.durationMs != snapshot.durationMs) {
        await smtc.setTimeline(
          PlaybackTimeline(
            startTimeMs: 0,
            endTimeMs: snapshot.durationMs,
            positionMs: snapshot.positionMs,
            minSeekTimeMs: 0,
            maxSeekTimeMs: snapshot.durationMs,
          ),
        );
      } else if (previous.positionMs != snapshot.positionMs) {
        await smtc.setPosition(Duration(milliseconds: snapshot.positionMs));
      }
      _published = snapshot;
    } catch (error) {
      _log('updating SMTC', error);
    }
  }

  Future<void> _handleButton(PressedButton button) async {
    if (_disposed) return;
    final command = switch (button) {
      PressedButton.play when !playback.snapshot.value.isPlaying =>
        const TogglePlayPauseCommand(),
      PressedButton.pause || PressedButton.stop => const PauseCommand(),
      PressedButton.previous => const PreviousTrackCommand(),
      PressedButton.next => const NextTrackCommand(),
      _ => null,
    };
    if (command == null) return;
    try {
      final ack = await playback.dispatch(command);
      // The playback bus exposes pause and seek, but has no StopCommand.
      if (ack.ok && button == PressedButton.stop && !_disposed) {
        await playback.dispatch(const SeekCommand(positionMs: 0));
      }
    } catch (error) {
      _log('dispatching SMTC button', error);
    }
  }

  Future<void> dispose() => _disposing ??= _dispose();

  Future<void> _dispose() async {
    _disposed = true;
    try {
      await _starting;
      await _writing;
    } finally {
      if (identical(_owner, this)) await _release();
    }
  }

  Future<void> _release() async {
    playback.snapshot.removeListener(_queueSnapshot);
    try {
      await _buttons?.cancel();
    } finally {
      try {
        await _smtc?.dispose();
      } finally {
        _owner = null;
      }
    }
  }
}

class GlobalHotkeyBridge {
  static final _mediaKeys = {
    LogicalKeyboardKey.mediaPlay,
    LogicalKeyboardKey.mediaPause,
    LogicalKeyboardKey.mediaPlayPause,
    LogicalKeyboardKey.mediaStop,
    LogicalKeyboardKey.mediaTrackNext,
    LogicalKeyboardKey.mediaTrackPrevious,
    LogicalKeyboardKey.mediaFastForward,
    LogicalKeyboardKey.mediaRewind,
  };

  final _registered = <String, HotKey>{};
  final _conflicts = <String, String>{};
  final _registering = <String, Future<void>>{};
  Future<void>? _disposing;
  Map<String, String> get conflicts => Map.unmodifiable(_conflicts);

  Future<void> register(
    String actionId,
    HotKey hotkey,
    DesktopAction onPressed,
  ) {
    if (_disposing != null) throw StateError('Global hotkey bridge disposed');
    return _registering.putIfAbsent(
      actionId,
      () => Future<void>.microtask(() async {
        try {
          await _register(actionId, hotkey, onPressed);
        } finally {
          _registering.remove(actionId);
        }
      }),
    );
  }

  Future<void> _register(
    String actionId,
    HotKey hotkey,
    DesktopAction onPressed,
  ) async {
    _conflicts.remove(actionId);
    try {
      if (_mediaKeys.contains(hotkey.logicalKey)) {
        _conflicts[actionId] = '该媒体键由系统媒体控件处理';
        return;
      }
      final old = _registered[actionId];
      if (old != null) {
        await hotKeyManager.unregister(old);
        _registered.remove(actionId);
      }
      final conflict = _windowsRegistrationError(hotkey);
      if (conflict != null) {
        _conflicts[actionId] = '无法注册快捷键（Win32 $conflict）';
        return;
      }
      final global = HotKey(
        key: hotkey.key,
        modifiers: hotkey.modifiers ?? const [],
        scope: HotKeyScope.system,
      );
      await hotKeyManager.register(
        global,
        keyDownHandler: (_) {
          if (_disposing == null) {
            unawaited(_invoke('global hotkey $actionId', onPressed));
          }
        },
      );
      _registered[actionId] = global;
    } catch (error) {
      _conflicts[actionId] = error is PlatformException
          ? error.message ?? error.code
          : error.toString();
    }
  }

  int? _windowsRegistrationError(HotKey hotkey) {
    if (!Platform.isWindows) return null;
    final logicalKey = hotkey.logicalKey;
    final virtualKey = kWindowsToLogicalKey.keys.firstWhere(
      (key) => kWindowsToLogicalKey[key] == logicalKey,
      orElse: () => 0,
    );
    if (virtualKey == 0) return 87; // ERROR_INVALID_PARAMETER
    var modifiers = 0;
    for (final modifier in hotkey.modifiers ?? const <HotKeyModifier>[]) {
      modifiers |= switch (modifier) {
        HotKeyModifier.alt => 1,
        HotKeyModifier.control => 2,
        HotKeyModifier.shift => 4,
        HotKeyModifier.meta => 8,
        _ => 0,
      };
    }
    return Win32WindowFfi.hotkeyRegistrationError(virtualKey, modifiers);
  }

  Future<void> dispose() => _disposing ??= _dispose();

  Future<void> _dispose() async {
    await Future.wait(_registering.values.toList());
    await Future.wait(_registered.values.map(hotKeyManager.unregister));
    _registered.clear();
  }
}

class TrayBridge with TrayListener {
  TrayBridge({
    required this.onShowPrimary,
    required this.onTogglePlayback,
    required this.onToggleMiniPlayer,
    required this.onToggleDesktopLyrics,
    required this.onUnlockLyrics,
    required this.onExit,
  });

  final DesktopAction onShowPrimary;
  final DesktopAction onTogglePlayback;
  final DesktopAction onToggleMiniPlayer;
  final DesktopAction onToggleDesktopLyrics;
  final DesktopAction onUnlockLyrics;
  final DesktopAction onExit;
  Future<void>? _starting;
  Future<void>? _disposing;

  Future<void> start({required bool taskbarIsLight}) {
    if (_disposing != null) throw StateError('Tray bridge disposed');
    return _starting ??= _start(taskbarIsLight);
  }

  Future<void> _start(bool taskbarIsLight) async {
    await setTaskbarBrightness(taskbarIsLight: taskbarIsLight);
    await trayManager.setToolTip('Irisonic');
    await trayManager.setContextMenu(
      Menu(
        items: [
          _item('显示主窗口', onShowPrimary),
          _item('播放/暂停', onTogglePlayback),
          _item('MiniPlayer', onToggleMiniPlayer),
          _item('桌面歌词', onToggleDesktopLyrics),
          _item('解锁歌词', onUnlockLyrics),
          MenuItem.separator(),
          _item('退出', onExit),
        ],
      ),
    );
    trayManager.addListener(this);
  }

  Future<void> setTaskbarBrightness({required bool taskbarIsLight}) =>
      trayManager.setIcon(
        IrisonicAssets.trayIcon(taskbarIsLight: taskbarIsLight),
      );

  MenuItem _item(String label, DesktopAction action) => MenuItem(
    label: label,
    onClick: (_) {
      if (_disposing == null) unawaited(_invoke(label, action));
    },
  );

  @override
  void onTrayIconMouseUp() {
    if (_disposing == null) {
      unawaited(_invoke('show primary from tray', onShowPrimary));
    }
  }

  @override
  void onTrayIconRightMouseUp() {
    if (_disposing == null) {
      unawaited(_invoke('open tray menu', trayManager.popUpContextMenu));
    }
  }

  Future<void> dispose() => _disposing ??= _dispose();

  Future<void> _dispose() async {
    if (_starting == null) return;
    try {
      await _starting;
    } finally {
      trayManager.removeListener(this);
      await trayManager.destroy();
    }
  }
}

/// A single exit attempt always advances through each step, even after errors.
class DesktopShutdownCoordinator {
  DesktopShutdownCoordinator({
    required DesktopAction unbindHotkeys,
    required DesktopAction closeChildren,
    required DesktopAction checkpoint,
    required DesktopAction disposeSmtc,
    required DesktopAction disposeAudio,
    required DesktopAction disposeSdk,
    required DesktopAction disposeDb,
  }) : _steps = {
         'hotkeys': unbindHotkeys,
         'children': closeChildren,
         'checkpoint': checkpoint,
         'SMTC': disposeSmtc,
         'audio': disposeAudio,
         'SDK': disposeSdk,
         'DB': disposeDb,
       };

  final Map<String, DesktopAction> _steps;
  Future<Map<String, Object>>? _shutdown;

  Future<Map<String, Object>> shutdown() =>
      _shutdown ??= Future<Map<String, Object>>.microtask(_run);

  Future<Map<String, Object>> _run() async {
    final failures = <String, Object>{};
    for (final step in _steps.entries) {
      try {
        await step.value();
      } catch (error) {
        failures[step.key] = error;
      }
    }
    return Map.unmodifiable(failures);
  }
}

Future<void> _invoke(String operation, DesktopAction action) async {
  try {
    await action();
  } catch (error) {
    _log(operation, error);
  }
}

void _log(String operation, Object error) =>
    debugPrint('$operation failed: ${error.runtimeType}');
