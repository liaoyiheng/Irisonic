import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../core/audio/audio_port.dart';
import '../core/model/catalog_models.dart';
import '../core/system/win32_window_ffi.dart';
import '../core/theme/irisonic_theme.dart';
import '../core/window/window_ipc_hub.dart';
import '../features/desktop_lyrics/desktop_lyrics_window.dart';
import '../features/lyrics/lyric_parser.dart';
import '../features/mini_player/floating_window_models.dart';
import '../features/mini_player/mini_player_window.dart';
import 'bootstrap.dart';

/// Projection-only root application for secondary desktop windows (MiniPlayer
/// and borderless click-through Desktop Lyrics). Owns zero primary ports.
class SecondaryApp extends StatelessWidget {
  const SecondaryApp({
    super.key,
    required this.bootstrap,
    this.ipcClient,
  });

  final AppBootstrap bootstrap;
  final SecondaryWindowIpcClient? ipcClient;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Irisonic',
      debugShowCheckedModeBanner: false,
      theme: IrisonicTheme.dark(),
      home: _SecondaryProjectionHost(
        role: bootstrap.role,
        ipcClient: ipcClient,
      ),
    );
  }
}

class _SecondaryProjectionHost extends StatefulWidget {
  const _SecondaryProjectionHost({
    required this.role,
    this.ipcClient,
  });

  final WindowRole role;
  final SecondaryWindowIpcClient? ipcClient;

  @override
  State<_SecondaryProjectionHost> createState() =>
      _SecondaryProjectionHostState();
}

class _SecondaryProjectionHostState extends State<_SecondaryProjectionHost> {
  final ValueNotifier<int> _positionMs = ValueNotifier<int>(0);
  bool _lastLocked = false;

  @override
  void initState() {
    super.initState();
    widget.ipcClient?.snapshot.addListener(_onSnapshotChanged);
  }

  @override
  void dispose() {
    widget.ipcClient?.snapshot.removeListener(_onSnapshotChanged);
    _positionMs.dispose();
    super.dispose();
  }

  void _onSnapshotChanged() {
    final snap = widget.ipcClient?.snapshot.value;
    if (snap == null) return;
    _positionMs.value = snap.positionMs;
    if (widget.role == WindowRole.desktopLyrics &&
        snap.lyricsLocked != _lastLocked) {
      _lastLocked = snap.lyricsLocked;
      _applyLyricsClickThrough(snap.lyricsLocked);
    }
  }

  void _send(String op, [Map<String, Object?> args = const {}]) {
    final client = widget.ipcClient;
    if (client == null) return;
    unawaited(
      client.sendCommand(op, args).catchError(
        (Object err) {
          debugPrint('Secondary IPC command $op failed: ${err.runtimeType}');
          return const CommandAck(ok: false, revision: 0);
        },
      ),
    );
  }

  void _applyLyricsClickThrough(bool enabled) {
    if (!Platform.isWindows) return;
    unawaited(windowManager.setIgnoreMouseEvents(enabled));
    final hwnd = Win32WindowFfi.activeWindowHandle();
    if (hwnd != 0) {
      Win32WindowFfi.setLyricsClickThrough(hwnd, enabled: enabled);
    }
  }

  FloatingWindowActions _buildActions() {
    return FloatingWindowActions(
      onTogglePlayPause: () => _send('togglePlayPause'),
      onNext: () => _send('next'),
      onPrevious: () => _send('previous'),
      onSeek: (ms) => _send('seek', <String, Object?>{'positionMs': ms}),
      onVolumeChanged: (vol) =>
          _send('setVolume', <String, Object?>{'volumePercent': vol}),
      onSelectQueueIndex: (index) =>
          _send('playAtIndex', <String, Object?>{'index': index}),
      onRestorePrimary: () => _send('focusPrimary'),
      onCloseWindow: () => _send('closeWindow'),
      onToggleAlwaysOnTop: (enabled) {
        if (!Platform.isWindows) return;
        unawaited(windowManager.setAlwaysOnTop(enabled));
      },
      onRequestWindowSize: (size) {
        if (!Platform.isWindows) return;
        unawaited(windowManager.setSize(size));
      },
      onToggleClickThrough: (locked) {
        _lastLocked = locked;
        _applyLyricsClickThrough(locked);
        _send('toggleLyricsLock');
      },
      onStartWindowDrag: () {
        if (!Platform.isWindows) return;
        unawaited(windowManager.startDragging());
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final client = widget.ipcClient;
    if (client == null) {
      return _buildWindow(FloatingPlaybackViewModel.empty, locked: false);
    }
    return ValueListenableBuilder<ProjectionSnapshot>(
      valueListenable: client.snapshot,
      builder: (context, snapshot, _) {
        final vm = projectionToFloatingViewModel(snapshot);
        return _buildWindow(vm, locked: snapshot.lyricsLocked);
      },
    );
  }

  Widget _buildWindow(FloatingPlaybackViewModel vm, {required bool locked}) {
    final actions = _buildActions();
    if (widget.role == WindowRole.desktopLyrics) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopLyricsWindow(
          viewModel: vm,
          actions: actions,
          initialLocked: locked,
          positionListenable: _positionMs,
        ),
      );
    }
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: MiniPlayerWindow(
        viewModel: vm,
        actions: actions,
        onModeChanged: (mode) =>
            _send('setMiniPlayerMode', <String, Object?>{'mode': mode.name}),
      ),
    );
  }
}

/// Converts a sanitized IPC [ProjectionSnapshot] into a [FloatingPlaybackViewModel].
FloatingPlaybackViewModel projectionToFloatingViewModel(
  ProjectionSnapshot snapshot,
) {
  final track = snapshot.currentTrack;
  final queueItems = snapshot.queueWindow
      .map(
        (item) => FloatingQueueItem(
          id: item.id,
          title: item.name,
          artist: item.singer,
          coverUrl: item.picUrl,
          durationLabel: item.interval ?? '',
        ),
      )
      .toList(growable: false);

  final lyricSnap = snapshot.lyrics;
  final timeline = lyricSnap == null || lyricSnap.text.trim().isEmpty
      ? LyricTimeline.empty
      : LyricTimeline(
          lines: <LyricLine>[
            LyricLine(
              timeMs: lyricSnap.timelineOffsetMs,
              text: lyricSnap.text,
              translation: lyricSnap.translation,
              romaji: lyricSnap.romaji,
              words: lyricSnap.words,
            ),
            if (lyricSnap.nextLineText != null &&
                lyricSnap.nextLineText!.trim().isNotEmpty)
              LyricLine(
                timeMs: lyricSnap.timelineOffsetMs + 5000,
                text: lyricSnap.nextLineText!,
              ),
          ],
        );

  return FloatingPlaybackViewModel(
    title: track?.name ?? '',
    artist: track?.singer ?? '',
    coverUrl: track?.picUrl,
    isPlaying: snapshot.isPlaying,
    positionMs: snapshot.positionMs,
    durationMs: snapshot.durationMs,
    volumePercent: snapshot.volumePercent,
    isFavorite: snapshot.isFavorite,
    timeline: timeline,
    queueItems: queueItems,
    currentIndex: snapshot.currentIndex,
  );
}
