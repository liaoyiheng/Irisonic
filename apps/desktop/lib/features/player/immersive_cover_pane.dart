import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/audio/audio_port.dart';
import '../../core/glass/liquid_buttons.dart';
import '../../core/glass/liquid_glass_surface.dart';
import '../../core/model/music_info.dart';
import '../../core/sdk/catalog/catalog_parsers.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_motion.dart';
import '../../core/theme/liquid_typography.dart';
import '../common/content_services.dart';
import '../common/track_cover_cache.dart';

/// Optional custom builder for cover artwork (e.g. deterministic test stubs).
typedef ImmersiveCoverBuilder = Widget Function(
  BuildContext context,
  String url,
  double size,
);

/// Left/center cover artwork, track metadata, scrubber, and 5-key transport
/// shared across all three stages of [ImmersivePlayer].
class ImmersiveCoverPane extends StatelessWidget {
  const ImmersiveCoverPane({
    super.key,
    required this.snapshot,
    required this.playback,
    required this.compactLayout,
    this.coverBuilder,
  });

  final PlaybackSnapshot snapshot;
  final PlaybackCommands playback;
  final bool compactLayout;
  final ImmersiveCoverBuilder? coverBuilder;

  @override
  Widget build(BuildContext context) {
    final track = snapshot.currentTrack;
    final colors = LiquidColors.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxCover = math.min(
          constraints.maxHeight * (compactLayout ? 0.40 : 0.46),
          compactLayout ? 360.0 : 440.0,
        );
        final coverSize = math
            .min(maxCover, constraints.maxWidth - 32)
            .clamp(120.0, 440.0)
            .toDouble();

        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _SpringCoverArtwork(
              url: track?.picUrl,
              track: track,
              size: coverSize,
              isPlaying: snapshot.isPlaying,
              coverBuilder: coverBuilder,
            ),
            const SizedBox(height: 22),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: math.max(coverSize, 280)),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _TrackHeadlineRow(
                    track: track,
                    isFavorite: snapshot.isFavorite,
                    colors: colors,
                    onToggleFavorite: () =>
                        playback.dispatch(const ToggleFavoriteCommand()),
                  ),
                  const SizedBox(height: 14),
                  _ImmersiveScrubber(
                    positionMs: snapshot.positionMs,
                    durationMs: snapshot.durationMs,
                    qualityBadge: _resolveQualityBadge(snapshot, track),
                    onSeek: (ms) =>
                        playback.dispatch(SeekCommand(positionMs: ms)),
                  ),
                  const SizedBox(height: 12),
                  _ImmersiveTransportRow(
                    snapshot: snapshot,
                    playback: playback,
                    colors: colors,
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  String _resolveQualityBadge(PlaybackSnapshot snap, MusicInfo? track) {
    if (snap.qualityBadge.trim().isNotEmpty) return snap.qualityBadge;
    return track?.highestQualityBadge() ?? 'SQ';
  }
}

class _SpringCoverArtwork extends StatefulWidget {
  const _SpringCoverArtwork({
    required this.url,
    this.track,
    required this.size,
    required this.isPlaying,
    this.coverBuilder,
  });

  final String? url;
  final MusicInfo? track;
  final double size;
  final bool isPlaying;
  final ImmersiveCoverBuilder? coverBuilder;

  @override
  State<_SpringCoverArtwork> createState() => _SpringCoverArtworkState();
}

class _SpringCoverArtworkState extends State<_SpringCoverArtwork>
    with SingleTickerProviderStateMixin {
  static const double _pausedScale = 0.86;
  static const double _playingScale = 1.0;

  late final AnimationController _scaleController;

  @override
  void initState() {
    super.initState();
    _scaleController = AnimationController.unbounded(
      vsync: this,
      value: widget.isPlaying ? _playingScale : _pausedScale,
    );
  }

  @override
  void didUpdateWidget(_SpringCoverArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying) {
      final target = widget.isPlaying ? _playingScale : _pausedScale;
      final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (disableAnim) {
        _scaleController.value = target;
      } else {
        final sim = SpringSimulation(
          LiquidMotion.springBouncy,
          _scaleController.value,
          target,
          0.0,
        );
        _scaleController.animateWith(sim);
      }
    }
  }

  @override
  void dispose() {
    _scaleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shadowAlpha = widget.isPlaying ? 0.44 : 0.24;
    return AnimatedBuilder(
      animation: _scaleController,
      builder: (context, child) => Transform.scale(
        scale: _scaleController.value,
        child: child,
      ),
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.18),
            width: 0.75,
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: shadowAlpha),
              blurRadius: widget.isPlaying ? 36 : 18,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: _buildImage(),
        ),
      ),
    );
  }

  Widget _buildImage() {
    final direct = normalizeCatalogCoverUrl(widget.url ?? widget.track?.picUrl);
    if (direct != null) return _buildNetworkOrCustom(direct);
    final track = widget.track;
    final cache = track != null
        ? ContentScope.maybeOf(context)?.services.coverCache
        : null;
    if (cache == null) return _CoverFallback(size: widget.size);
    return ListenableBuilder(
      listenable: cache,
      builder: (_, _) {
        final hydrated = cache.resolve(track!);
        return hydrated == null
            ? _CoverFallback(size: widget.size)
            : _buildNetworkOrCustom(hydrated);
      },
    );
  }

  Widget _buildNetworkOrCustom(String normalizedUrl) {
    if (widget.coverBuilder != null) {
      return widget.coverBuilder!(context, normalizedUrl, widget.size);
    }
    return Image.network(
      normalizedUrl,
      headers: coverImageHeaders(normalizedUrl),
      width: widget.size,
      height: widget.size,
      fit: BoxFit.cover,
      cacheWidth: 800,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, _, _) => _CoverFallback(size: widget.size),
    );
  }
}

class _CoverFallback extends StatelessWidget {
  const _CoverFallback({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFF33294D), Color(0xFF1A1A22)],
        ),
      ),
      child: Center(
        child: Icon(
          Icons.music_note_rounded,
          size: math.max(36, size * 0.22),
          color: Colors.white.withValues(alpha: 0.35),
        ),
      ),
    );
  }
}

class _TrackHeadlineRow extends StatelessWidget {
  const _TrackHeadlineRow({
    required this.track,
    required this.isFavorite,
    required this.colors,
    required this.onToggleFavorite,
  });

  final MusicInfo? track;
  final bool isFavorite;
  final LiquidColors colors;
  final VoidCallback onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final title = track?.name.isNotEmpty == true ? track!.name : '未在播放';
    final singer = track?.singer.isNotEmpty == true
        ? track!.singer
        : '选择一首歌曲开始聆听';

    return Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: LiquidTypography.sectionTitle.copyWith(
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                singer,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: LiquidTypography.body.copyWith(
                  color: Colors.white.withValues(alpha: 0.72),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        LiquidIconButton(
          icon: isFavorite
              ? Icons.favorite_rounded
              : Icons.favorite_border_rounded,
          tooltip: isFavorite ? '取消喜爱' : '喜爱歌曲',
          active: isFavorite,
          size: 34,
          iconSize: 19,
          variant: LiquidGlassVariant.clear,
          onPressed: track != null ? onToggleFavorite : null,
        ),
      ],
    );
  }
}

class _ImmersiveScrubber extends StatefulWidget {
  const _ImmersiveScrubber({
    required this.positionMs,
    required this.durationMs,
    required this.qualityBadge,
    required this.onSeek,
  });

  final int positionMs;
  final int durationMs;
  final String qualityBadge;
  final ValueChanged<int> onSeek;

  @override
  State<_ImmersiveScrubber> createState() => _ImmersiveScrubberState();
}

class _ImmersiveScrubberState extends State<_ImmersiveScrubber> {
  bool _hovered = false;
  double? _dragRatio;

  @override
  Widget build(BuildContext context) {
    final duration = widget.durationMs > 0 ? widget.durationMs : 1;
    final currentRatio = _dragRatio ??
        (widget.positionMs / duration).clamp(0.0, 1.0);
    final displayedMs = _dragRatio != null
        ? (_dragRatio! * widget.durationMs).round()
        : widget.positionMs;
    final remainingMs = math.max(0, widget.durationMs - displayedMs);
    final trackHeight = (_hovered || _dragRatio != null) ? 8.0 : 4.0;
    final timeStyle = LiquidTypography.tabular(
      LiquidTypography.caption,
    ).copyWith(color: Colors.white.withValues(alpha: 0.65));

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: LayoutBuilder(
            builder: (context, constraints) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => _seekFromLocal(d.localPosition.dx, constraints.maxWidth),
              onHorizontalDragStart: (d) =>
                  _dragFromLocal(d.localPosition.dx, constraints.maxWidth),
              onHorizontalDragUpdate: (d) =>
                  _dragFromLocal(d.localPosition.dx, constraints.maxWidth),
              onHorizontalDragEnd: (_) => _commitDrag(),
              child: Container(
                height: 20,
                alignment: Alignment.center,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  height: trackHeight,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.20),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  clipBehavior: Clip.antiAlias,
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: currentRatio.clamp(0.0, 1.0),
                    child: Container(color: Colors.white),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: <Widget>[
            Text(_formatMs(displayedMs), style: timeStyle),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                widget.qualityBadge,
                style: LiquidTypography.micro.copyWith(
                  color: Colors.white.withValues(alpha: 0.88),
                ),
              ),
            ),
            const Spacer(),
            Text('-${_formatMs(remainingMs)}', style: timeStyle),
          ],
        ),
      ],
    );
  }

  void _dragFromLocal(double dx, double width) {
    if (width <= 0) return;
    setState(() => _dragRatio = (dx / width).clamp(0.0, 1.0));
  }

  void _seekFromLocal(double dx, double width) {
    if (width <= 0 || widget.durationMs <= 0) return;
    final ratio = (dx / width).clamp(0.0, 1.0);
    widget.onSeek((ratio * widget.durationMs).round());
  }

  void _commitDrag() {
    final ratio = _dragRatio;
    setState(() => _dragRatio = null);
    if (ratio != null && widget.durationMs > 0) {
      widget.onSeek((ratio * widget.durationMs).round());
    }
  }

  static String _formatMs(int ms) {
    final total = (ms / 1000).floor().clamp(0, 359999);
    final m = (total ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}

class _ImmersiveTransportRow extends StatelessWidget {
  const _ImmersiveTransportRow({
    required this.snapshot,
    required this.playback,
    required this.colors,
  });

  final PlaybackSnapshot snapshot;
  final PlaybackCommands playback;
  final LiquidColors colors;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: <Widget>[
        LiquidIconButton(
          icon: Icons.shuffle_rounded,
          tooltip: '随机播放',
          size: 36,
          iconSize: 19,
          active: snapshot.playMode == PlayMode.shuffle,
          variant: LiquidGlassVariant.clear,
          onPressed: () => playback.dispatch(const CyclePlayModeCommand()),
        ),
        LiquidIconButton(
          icon: Icons.skip_previous_rounded,
          tooltip: '上一首',
          size: 42,
          iconSize: 28,
          variant: LiquidGlassVariant.clear,
          onPressed: () => playback.dispatch(const PreviousTrackCommand()),
        ),
        LiquidIconButton(
          icon: snapshot.isPlaying
              ? Icons.pause_rounded
              : Icons.play_arrow_rounded,
          tooltip: snapshot.isPlaying ? '暂停' : '播放',
          size: 54,
          iconSize: 34,
          active: false,
          variant: LiquidGlassVariant.clear,
          onPressed: () => playback.dispatch(const TogglePlayPauseCommand()),
        ),
        LiquidIconButton(
          icon: Icons.skip_next_rounded,
          tooltip: '下一首',
          size: 42,
          iconSize: 28,
          variant: LiquidGlassVariant.clear,
          onPressed: () => playback.dispatch(const NextTrackCommand()),
        ),
        LiquidIconButton(
          icon: snapshot.playMode == PlayMode.single
              ? Icons.repeat_one_rounded
              : Icons.repeat_rounded,
          tooltip: snapshot.playMode.label,
          size: 36,
          iconSize: 19,
          active: snapshot.playMode != PlayMode.order,
          variant: LiquidGlassVariant.clear,
          onPressed: () => playback.dispatch(const CyclePlayModeCommand()),
        ),
      ],
    );
  }
}
