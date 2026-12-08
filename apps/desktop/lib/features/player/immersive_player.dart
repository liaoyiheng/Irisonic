import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/audio/audio_port.dart';
import '../../core/model/catalog_models.dart';
import '../../core/model/music_info.dart';
import '../../core/shaders/cover_fluid_background.dart';
import '../../core/theme/irisonic_theme.dart';
import '../../core/theme/liquid_motion.dart';
import '../lyrics/lyric_parser.dart';
import '../lyrics/lyrics_view.dart';
import 'immersive_chrome.dart';
import 'immersive_cover_pane.dart';
import 'immersive_queue_pane.dart';

export 'immersive_chrome.dart' show ImmersivePlayerStage;
export 'immersive_cover_pane.dart' show ImmersiveCoverBuilder;

/// Loads lyrics for a given [track] asynchronously.
typedef LyricLoader = Future<LyricData?> Function(MusicInfo track);

/// Three-state full-window immersive player sharing a single cover & lyrics tree.
class ImmersivePlayer extends StatefulWidget {
  const ImmersivePlayer({
    super.key,
    required this.playback,
    required this.loadLyric,
    required this.onClose,
    this.onOpenAudioFx,
    this.onOpenMiniPlayer,
    this.initialStage = ImmersivePlayerStage.cover,
    this.coverBuilder,
  });

  final PlaybackCommands playback;
  final LyricLoader loadLyric;
  final VoidCallback onClose;
  final VoidCallback? onOpenAudioFx;
  final VoidCallback? onOpenMiniPlayer;
  final ImmersivePlayerStage initialStage;
  final ImmersiveCoverBuilder? coverBuilder;

  @override
  State<ImmersivePlayer> createState() => _ImmersivePlayerState();
}

class _ImmersivePlayerState extends State<ImmersivePlayer> {
  static const Duration _chromeIdleTimeout = Duration(milliseconds: 2500);

  late ImmersivePlayerStage _stage;
  LyricTimeline _timeline = LyricTimeline.empty;
  String? _loadedTrackKey;
  int _lyricGeneration = 0;

  bool _chromeVisible = true;
  bool _showTranslation = true;
  bool _showRomanization = false;
  double _lyricFontSize = 30.0;
  Timer? _idleTimer;

  @override
  void initState() {
    super.initState();
    _stage = widget.initialStage;
    widget.playback.snapshot.addListener(_onPlaybackChanged);
    _syncTrackLyrics(widget.playback.snapshot.value.currentTrack);
    _armIdleTimer();
  }

  @override
  void didUpdateWidget(ImmersivePlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playback != widget.playback) {
      oldWidget.playback.snapshot.removeListener(_onPlaybackChanged);
      widget.playback.snapshot.addListener(_onPlaybackChanged);
      _syncTrackLyrics(widget.playback.snapshot.value.currentTrack);
    }
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    widget.playback.snapshot.removeListener(_onPlaybackChanged);
    super.dispose();
  }

  void _onPlaybackChanged() {
    _syncTrackLyrics(widget.playback.snapshot.value.currentTrack);
  }

  Future<void> _syncTrackLyrics(MusicInfo? track) async {
    final key = track == null ? null : '${track.source}:${track.id}';
    if (key == _loadedTrackKey) return;
    _loadedTrackKey = key;
    final generation = ++_lyricGeneration;

    if (track == null) {
      if (mounted) setState(() => _timeline = LyricTimeline.empty);
      return;
    }

    try {
      final data = await widget.loadLyric(track);
      if (!mounted || generation != _lyricGeneration) return;
      final parsed = data == null
          ? LyricTimeline.empty
          : LyricParser.parse(data);
      setState(() => _timeline = parsed);
    } catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'irisonic_desktop',
          context: ErrorDescription('loading lyrics for ${track.id}'),
        ),
      );
      if (mounted && generation == _lyricGeneration) {
        setState(() => _timeline = LyricTimeline.empty);
      }
    }
  }

  void _armIdleTimer() {
    _idleTimer?.cancel();
    if (_stage != ImmersivePlayerStage.cover) {
      if (!_chromeVisible) setState(() => _chromeVisible = true);
      return;
    }
    _idleTimer = Timer(_chromeIdleTimeout, () {
      if (mounted && _stage == ImmersivePlayerStage.cover) {
        setState(() => _chromeVisible = false);
      }
    });
  }

  void _onPointerActivity() {
    if (!_chromeVisible) {
      setState(() => _chromeVisible = true);
    }
    _armIdleTimer();
  }

  void _selectStage(ImmersivePlayerStage next) {
    if (_stage == next) return;
    setState(() {
      _stage = next;
      _chromeVisible = true;
    });
    _armIdleTimer();
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: IrisonicTheme.dark(),
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
        },
        child: Focus(
          autofocus: true,
          child: MouseRegion(
            onHover: (_) => _onPointerActivity(),
            onEnter: (_) => _onPointerActivity(),
            child: ValueListenableBuilder<PlaybackSnapshot>(
              valueListenable: widget.playback.snapshot,
              builder: (context, snapshot, _) => _buildScaffold(snapshot),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildScaffold(PlaybackSnapshot snapshot) {
    final isSplit = _stage != ImmersivePlayerStage.cover;
    final showChrome = _chromeVisible || isSplit;

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        CoverFluidBackground(
          playing: snapshot.isPlaying,
          lyricScrim: _stage == ImmersivePlayerStage.lyrics ? 0.35 : 0.0,
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(32, 68, 32, 64),
            child: _buildStageLayout(snapshot),
          ),
        ),
        ImmersiveChrome(
          visible: showChrome,
          stage: _stage,
          snapshot: snapshot,
          playback: widget.playback,
          hasTranslation: _timeline.hasTranslation,
          hasRomanization: _timeline.hasRomanization,
          showTranslation: _showTranslation,
          showRomanization: _showRomanization,
          lyricFontSize: _lyricFontSize,
          onClose: widget.onClose,
          onSelectStage: _selectStage,
          onToggleTranslation: () =>
              setState(() => _showTranslation = !_showTranslation),
          onToggleRomanization: () =>
              setState(() => _showRomanization = !_showRomanization),
          onFontSizeChanged: (size) => setState(() => _lyricFontSize = size),
          onOpenAudioFx: widget.onOpenAudioFx,
          onOpenMiniPlayer: widget.onOpenMiniPlayer,
        ),
      ],
    );
  }

  Widget _buildStageLayout(PlaybackSnapshot snapshot) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isSplit = _stage != ImmersivePlayerStage.cover;
        final canTwoPane = constraints.maxWidth >= 680;
        final leftWidth = (isSplit && canTwoPane)
            ? (constraints.maxWidth * 0.42).clamp(300.0, 480.0)
            : constraints.maxWidth;
        final targetRightWidth = canTwoPane
            ? (constraints.maxWidth - (constraints.maxWidth * 0.42).clamp(300.0, 480.0))
                  .clamp(240.0, 900.0)
            : 0.0;

        if (isSplit && !canTwoPane) {
          return _buildRightStageStack(snapshot);
        }

        return Row(
          children: <Widget>[
            AnimatedContainer(
              duration: LiquidMotion.regular,
              curve: Curves.easeOutCubic,
              width: leftWidth,
              alignment: Alignment.center,
              child: ImmersiveCoverPane(
                snapshot: snapshot,
                playback: widget.playback,
                compactLayout: isSplit,
                coverBuilder: widget.coverBuilder,
              ),
            ),
            Expanded(
              child: IgnorePointer(
                ignoring: !isSplit,
                child: AnimatedOpacity(
                  opacity: isSplit ? 1.0 : 0.0,
                  duration: LiquidMotion.fast,
                  child: ClipRect(
                    child: OverflowBox(
                      alignment: Alignment.centerLeft,
                      minWidth: targetRightWidth,
                      maxWidth: targetRightWidth,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 28),
                        child: _buildRightStageStack(snapshot),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildRightStageStack(PlaybackSnapshot snapshot) {
    return IndexedStack(
      index: _stage == ImmersivePlayerStage.queue ? 1 : 0,
      children: <Widget>[
        LyricsView(
          timeline: _timeline,
          playback: widget.playback,
          mode: LyricsDisplayMode.immersive,
          fontSize: _lyricFontSize,
          showTranslation: _showTranslation,
          showRomanization: _showRomanization,
          showControlsOverlay: false,
        ),
        ImmersiveQueuePane(
          snapshot: snapshot,
          playback: widget.playback,
          coverBuilder: widget.coverBuilder,
        ),
      ],
    );
  }
}
