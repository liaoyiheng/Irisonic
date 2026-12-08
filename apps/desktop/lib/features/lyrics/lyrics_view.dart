import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/audio/audio_port.dart';
import '../../core/glass/scroll_edge_effect.dart';
import '../../core/model/catalog_models.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_typography.dart';
import 'lyric_line_tile.dart';
import 'lyric_parser.dart';
import 'lyrics_overlay_controls.dart';
import 'timed_lyric_painter.dart';

export 'lyric_line_tile.dart' show LyricsDisplayMode;
export 'lyrics_overlay_controls.dart' show lyricFontSizePresets;

/// Interactive lyric viewport with sharp active-line sweep, AMLL physics scroll,
/// hover clarity, and `A/文` + font-size controls.
class LyricsView extends StatefulWidget {
  const LyricsView({
    super.key,
    required this.timeline,
    required this.playback,
    this.positionListenable,
    this.mode = LyricsDisplayMode.docked,
    this.fontSize,
    this.showTranslation = true,
    this.showRomanization = false,
    this.onToggleTranslation,
    this.onToggleRomanization,
    this.onFontSizeChanged,
    this.showControlsOverlay = true,
    this.emptyTitle = '暂无同步歌词',
    this.emptySubtitle = '享受纯净音乐时光',
  });

  final LyricTimeline timeline;
  final PlaybackCommands playback;
  final ValueListenable<int>? positionListenable;
  final LyricsDisplayMode mode;
  final double? fontSize;
  final bool showTranslation;
  final bool showRomanization;
  final VoidCallback? onToggleTranslation;
  final VoidCallback? onToggleRomanization;
  final ValueChanged<double>? onFontSizeChanged;
  final bool showControlsOverlay;
  final String emptyTitle;
  final String emptySubtitle;

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView> with TickerProviderStateMixin {
  static const Duration _browsingResumeDelay = Duration(milliseconds: 3200);

  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<int> _effectivePositionMs = ValueNotifier<int>(0);
  final ValueNotifier<int> _activeIndex = ValueNotifier<int>(-1);
  final ValueNotifier<bool> _browsing = ValueNotifier<bool>(false);
  final Map<int, GlobalKey> _itemKeys = <int, GlobalKey>{};

  late final Ticker _clockTicker;
  late AnimationController _scrollSpringController;

  int _basePositionMs = 0;
  int _sampledElapsedMs = 0;
  int _lastScrollTargetIndex = -1;
  bool _isPlaying = false;
  bool _pointerInside = false;
  bool _localShowTranslation = true;
  bool _localShowRomanization = false;
  double? _localFontSize;
  bool _controlsOpen = false;
  Timer? _browsingTimer;

  bool get _effectiveShowTranslation => widget.onToggleTranslation != null
      ? widget.showTranslation
      : _localShowTranslation;

  bool get _effectiveShowRomanization => widget.onToggleRomanization != null
      ? widget.showRomanization
      : _localShowRomanization;

  double get _effectiveFontSize =>
      widget.fontSize ??
      _localFontSize ??
      (widget.mode == LyricsDisplayMode.immersive ? 30.0 : 22.0);

  @override
  void initState() {
    super.initState();
    _localShowTranslation = widget.showTranslation;
    _localShowRomanization = widget.showRomanization;
    _clockTicker = createTicker(_onClockTick);
    _scrollSpringController = AnimationController.unbounded(vsync: this)
      ..addListener(_onSpringScrollTick);

    widget.playback.snapshot.addListener(_onSnapshotChanged);
    widget.positionListenable?.addListener(_onExternalPositionChanged);
    _syncFromSources(initial: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncClockTicker();
  }

  @override
  void didUpdateWidget(LyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playback != widget.playback) {
      oldWidget.playback.snapshot.removeListener(_onSnapshotChanged);
      widget.playback.snapshot.addListener(_onSnapshotChanged);
    }
    if (oldWidget.positionListenable != widget.positionListenable) {
      oldWidget.positionListenable?.removeListener(_onExternalPositionChanged);
      widget.positionListenable?.addListener(_onExternalPositionChanged);
    }
    if (oldWidget.timeline != widget.timeline) {
      _itemKeys.clear();
      _lastScrollTargetIndex = -1;
      _syncActiveLine(allowSpring: false);
    }
  }

  @override
  void dispose() {
    _browsingTimer?.cancel();
    widget.playback.snapshot.removeListener(_onSnapshotChanged);
    widget.positionListenable?.removeListener(_onExternalPositionChanged);
    _clockTicker.dispose();
    _scrollSpringController.dispose();
    _scrollController.dispose();
    _effectivePositionMs.dispose();
    _activeIndex.dispose();
    _browsing.dispose();
    super.dispose();
  }

  void _onSnapshotChanged() {
    final snap = widget.playback.snapshot.value;
    final playChanged = snap.isPlaying != _isPlaying;
    _isPlaying = snap.isPlaying;
    if (widget.positionListenable == null) {
      _updateBasePosition(snap.positionMs);
    }
    if (playChanged) {
      _syncClockTicker();
      if (mounted) setState(() {});
    }
  }

  void _onExternalPositionChanged() {
    final pos = widget.positionListenable?.value ?? 0;
    _updateBasePosition(pos);
  }

  void _syncFromSources({bool initial = false}) {
    final snap = widget.playback.snapshot.value;
    _isPlaying = snap.isPlaying;
    final pos = widget.positionListenable?.value ?? snap.positionMs;
    _updateBasePosition(pos, allowSpring: !initial);
  }

  void _updateBasePosition(int posMs, {bool allowSpring = true}) {
    _basePositionMs = posMs;
    _sampledElapsedMs = DateTime.now().millisecondsSinceEpoch;
    _effectivePositionMs.value = posMs;
    _syncActiveLine(allowSpring: allowSpring);
  }

  void _syncClockTicker() {
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final shouldRun = _isPlaying && !disableAnim && widget.timeline.isNotEmpty;
    if (shouldRun && !_clockTicker.isActive) {
      _sampledElapsedMs = DateTime.now().millisecondsSinceEpoch;
      _clockTicker.start();
    } else if (!shouldRun && _clockTicker.isActive) {
      _clockTicker.stop();
    }
  }

  void _onClockTick(Duration _) {
    if (!_isPlaying) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final lead = (nowMs - _sampledElapsedMs).clamp(0, lyricClockMaxLeadMs);
    final extrapolated = _basePositionMs + lead;
    if (extrapolated != _effectivePositionMs.value) {
      _effectivePositionMs.value = extrapolated;
      _syncActiveLine(allowSpring: true);
    }
  }

  void _syncActiveLine({required bool allowSpring}) {
    final nextIndex = widget.timeline.lineIndexAt(_effectivePositionMs.value);
    if (nextIndex == _activeIndex.value) return;
    _activeIndex.value = nextIndex;
    if (!_browsing.value && nextIndex >= 0) {
      _scheduleScrollToLine(nextIndex, animate: allowSpring);
    }
  }

  void _scheduleScrollToLine(int index, {required bool animate}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients || _browsing.value) return;
      final targetOffset = _estimateTargetOffset(index);
      if (targetOffset == null) return;

      final clamped = targetOffset.clamp(
        0.0,
        _scrollController.position.maxScrollExtent,
      );
      if (!animate || (_lastScrollTargetIndex - index).abs() > 2) {
        _scrollSpringController.stop();
        _scrollController.jumpTo(clamped);
      } else {
        _animateScrollSpring(clamped, index);
      }
      _lastScrollTargetIndex = index;
    });
  }

  double? _estimateTargetOffset(int index) {
    final key = _itemKeys[index];
    final itemContext = key?.currentContext;
    final viewportHeight = _scrollController.position.viewportDimension;
    final anchorY = viewportHeight * 0.28;

    if (itemContext != null) {
      final box = itemContext.findRenderObject() as RenderBox?;
      final listBox = context.findRenderObject() as RenderBox?;
      if (box != null && listBox != null && box.hasSize) {
        final itemTop = box.localToGlobal(Offset.zero, ancestor: listBox).dy;
        return _scrollController.offset + (itemTop - anchorY);
      }
    }

    const fallbackExtent = 58.0;
    return (index * fallbackExtent) - anchorY + (viewportHeight * 0.28);
  }

  void _animateScrollSpring(double targetOffset, int index) {
    final intervalMs = _intervalForLine(index);
    final stiffness = (220.0 - (intervalMs / 100.0)).clamp(170.0, 220.0);
    final damping = 2.2 * math.sqrt(stiffness);
    final spring = SpringDescription(
      mass: 0.9,
      stiffness: stiffness,
      damping: damping,
    );
    final sim = SpringSimulation(
      spring,
      _scrollController.offset,
      targetOffset,
      0.0,
    );
    _scrollSpringController.animateWith(sim);
  }

  void _onSpringScrollTick() {
    if (!_scrollController.hasClients || _browsing.value) return;
    final maxExtent = _scrollController.position.maxScrollExtent;
    _scrollController.jumpTo(_scrollSpringController.value.clamp(0.0, maxExtent));
  }

  int _intervalForLine(int index) {
    final lines = widget.timeline.lines;
    if (index <= 0 || index >= lines.length) return 2400;
    return (lines[index].timeMs - lines[index - 1].timeMs).clamp(400, 6000);
  }

  void _onUserScrollActivity() {
    _scrollSpringController.stop();
    _browsing.value = true;
    _browsingTimer?.cancel();
    _browsingTimer = Timer(_browsingResumeDelay, () {
      if (!mounted) return;
      _browsing.value = _pointerInside;
      if (!_pointerInside && _activeIndex.value >= 0) {
        _scheduleScrollToLine(_activeIndex.value, animate: true);
      }
    });
  }

  void _handleLineTap(LyricLine line) {
    _browsingTimer?.cancel();
    _browsing.value = false;
    widget.playback.dispatch(SeekCommand(positionMs: line.timeMs));
  }

  void _handleToggleTranslation() {
    if (widget.onToggleTranslation != null) {
      widget.onToggleTranslation!();
    } else {
      setState(() => _localShowTranslation = !_localShowTranslation);
    }
  }

  void _handleToggleRomanization() {
    if (widget.onToggleRomanization != null) {
      widget.onToggleRomanization!();
    } else {
      setState(() => _localShowRomanization = !_localShowRomanization);
    }
  }

  void _handleFontSizeChanged(double size) {
    if (widget.onFontSizeChanged != null) {
      widget.onFontSizeChanged!(size);
    } else {
      setState(() => _localFontSize = size);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: widget.timeline.isEmpty
          ? _buildEmptyState(context)
          : _buildViewport(context),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final colors = LiquidColors.of(context);
    final isDarkText = widget.mode == LyricsDisplayMode.docked && !colors.isDark;
    final fgPrimary = isDarkText ? colors.labelPrimary : Colors.white;
    final fgSecondary = isDarkText
        ? colors.labelSecondary
        : Colors.white.withValues(alpha: 0.68);

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.lyrics_outlined, size: 36, color: fgSecondary),
            const SizedBox(height: 12),
            Text(
              widget.emptyTitle,
              textAlign: TextAlign.center,
              style: LiquidTypography.trackHeadline.copyWith(color: fgPrimary),
            ),
            const SizedBox(height: 6),
            Text(
              widget.emptySubtitle,
              textAlign: TextAlign.center,
              style: LiquidTypography.subhead.copyWith(color: fgSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildViewport(BuildContext context) {
    final colors = LiquidColors.of(context);
    final isLightDocked =
        widget.mode == LyricsDisplayMode.docked && !colors.isDark;
    final fadeColor = widget.mode == LyricsDisplayMode.docked
        ? colors.canvasBackground
        : colors.immersiveBackground;

    final rawList = _buildListView(isLightDocked);
    final edgeWrapped = widget.mode == LyricsDisplayMode.immersive
        ? ShaderMask(
            shaderCallback: (bounds) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                Colors.transparent,
                Colors.white,
                Colors.white,
                Colors.transparent,
              ],
              stops: <double>[0.0, 0.08, 0.88, 1.0],
            ).createShader(bounds),
            blendMode: BlendMode.dstIn,
            child: rawList,
          )
        : ScrollEdgeEffect(
            topFadeHeight: 28,
            bottomFadeHeight: 36,
            fadeColor: fadeColor,
            child: rawList,
          );

    final list = MouseRegion(
      onEnter: (_) {
        _pointerInside = true;
        _browsing.value = true;
      },
      onExit: (_) {
        _pointerInside = false;
        if (_browsingTimer?.isActive != true) {
          _browsing.value = false;
        }
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification is UserScrollNotification ||
              (notification is ScrollUpdateNotification &&
                  notification.dragDetails != null)) {
            _onUserScrollActivity();
          }
          return false;
        },
        child: edgeWrapped,
      ),
    );

    if (!widget.showControlsOverlay) return list;

    return Stack(
      children: <Widget>[
        list,
        Positioned(
          left: 8,
          bottom: 8,
          child: LyricsOverlayControl(
            timeline: widget.timeline,
            isLightSurface: isLightDocked,
            isOpen: _controlsOpen,
            showTranslation: _effectiveShowTranslation,
            showRomanization: _effectiveShowRomanization,
            fontSize: _effectiveFontSize,
            onToggleOpen: () => setState(() => _controlsOpen = !_controlsOpen),
            onToggleTranslation: _handleToggleTranslation,
            onToggleRomanization: _handleToggleRomanization,
            onSelectFontSize: _handleFontSizeChanged,
          ),
        ),
      ],
    );
  }

  Widget _buildListView(bool isLightDocked) {
    final lines = widget.timeline.lines;
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : 480.0;
        final topPad = height * 0.24;
        final bottomPad = height * 0.42;

        return ListView.builder(
          controller: _scrollController,
          padding: EdgeInsets.fromLTRB(4, topPad, 8, bottomPad),
          itemCount: lines.length,
          itemBuilder: (context, index) =>
              _buildLineItem(lines, index, isLightDocked),
        );
      },
    );
  }

  Widget _buildLineItem(
    List<LyricLine> lines,
    int index,
    bool isLightDocked,
  ) {
    final line = lines[index];
    final key = _itemKeys.putIfAbsent(index, GlobalKey.new);
    final showDots = hasInterludeBefore(lines, index);
    final tile = LyricLineTile(
      key: key,
      index: index,
      line: line,
      fontSize: _effectiveFontSize,
      mode: widget.mode,
      isPlaying: _isPlaying,
      showTranslation: _effectiveShowTranslation,
      showRomanization: _effectiveShowRomanization,
      activeIndexListenable: _activeIndex,
      browsingListenable: _browsing,
      positionListenable: _effectivePositionMs,
      isCredit: LyricParser.isCreditLine(index, line.text),
      onTap: () => _handleLineTap(line),
    );

    if (!showDots) return tile;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        ValueListenableBuilder<int>(
          valueListenable: _activeIndex,
          builder: (context, active, _) {
            final dotsActive =
                (index == 0 && active == -1) || (index > 0 && active == index - 1);
            return InterludeDotsTile(
              isActive: dotsActive,
              isPlaying: _isPlaying,
              isLightSurface: isLightDocked,
            );
          },
        ),
        tile,
      ],
    );
  }
}
