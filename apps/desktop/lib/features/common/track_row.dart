import 'package:material_ui/material_ui.dart';

import '../../core/audio/audio_port.dart';
import '../../core/model/music_info.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_motion.dart';
import '../../core/theme/liquid_typography.dart';
import 'content_services.dart';
import 'cover_art.dart';
import 'track_context_menu.dart';

/// Visual layout modes for [TrackRow].
enum TrackRowVariant { playlist, album, compact }

/// Reusable desktop track row with hover play, active equalizer, and context menu.
class TrackRow extends StatefulWidget {
  const TrackRow({
    super.key,
    required this.track,
    required this.queue,
    required this.index,
    this.variant = TrackRowVariant.playlist,
    this.trackNumber,
    this.showHotDot = false,
    this.showAlbumColumn = true,
    this.onPlay,
  });

  final MusicInfo track;
  final List<MusicInfo> queue;
  final int index;
  final TrackRowVariant variant;
  final int? trackNumber;
  final bool showHotDot;
  final bool showAlbumColumn;
  final VoidCallback? onPlay;

  @override
  State<TrackRow> createState() => _TrackRowState();
}

class _TrackRowState extends State<TrackRow> {
  bool _hovered = false;
  PlaybackCommands? _playback;
  bool _isCurrent = false;
  bool _isPlaying = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextPlayback = ContentScope.maybeOf(context)?.services.playback;
    if (_playback == nextPlayback) return;
    _playback?.snapshot.removeListener(_onSnapshotChanged);
    _playback = nextPlayback;
    _playback?.snapshot.addListener(_onSnapshotChanged);
    _syncPlaybackState(notify: false);
  }

  @override
  void didUpdateWidget(TrackRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.id != widget.track.id ||
        oldWidget.track.source != widget.track.source) {
      _syncPlaybackState(notify: false);
    }
  }

  @override
  void dispose() {
    _playback?.snapshot.removeListener(_onSnapshotChanged);
    super.dispose();
  }

  void _onSnapshotChanged() => _syncPlaybackState(notify: true);

  void _syncPlaybackState({required bool notify}) {
    final snap = _playback?.snapshot.value ?? PlaybackSnapshot.empty;
    final nextCurrent = snap.currentTrack?.id == widget.track.id &&
        snap.currentTrack?.source == widget.track.source;
    final nextPlaying = nextCurrent && snap.isPlaying;
    if (nextCurrent == _isCurrent && nextPlaying == _isPlaying) return;
    _isCurrent = nextCurrent;
    _isPlaying = nextPlaying;
    if (notify && mounted) setState(() {});
  }

  void _triggerPlay(BuildContext context) {
    if (widget.onPlay != null) {
      widget.onPlay!();
      return;
    }
    _playback?.dispatch(
      PlayCommand(
        track: widget.track,
        queue: widget.queue,
        index: widget.index,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    final isCurrent = _isCurrent;
    final bgColor = isCurrent
        ? colors.accent.withValues(alpha: 0.10)
        : (_hovered
              ? colors.labelPrimary.withValues(alpha: 0.05)
              : Colors.transparent);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => _setHovered(true),
      onExit: (_) => _setHovered(false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: () => _triggerPlay(context),
        onSecondaryTapDown: (details) =>
            showTrackContextMenu(context, details.globalPosition, widget.track),
        child: AnimatedContainer(
          duration: LiquidMotion.fast,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: <Widget>[
              _buildLeading(context, colors, isCurrent, _isPlaying),
              const SizedBox(width: 12),
              Expanded(flex: 5, child: _TitleColumn(track: widget.track, colors: colors, isCurrent: isCurrent, showHotDot: widget.showHotDot)),
              if (widget.showAlbumColumn && widget.variant != TrackRowVariant.compact) ...<Widget>[
                const SizedBox(width: 12),
                Expanded(
                  flex: 3,
                  child: Text(
                    widget.track.albumName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: LiquidTypography.subhead.copyWith(color: colors.labelSecondary),
                  ),
                ),
              ],
              const SizedBox(width: 12),
              _TrailingBadges(track: widget.track, colors: colors),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLeading(
    BuildContext context,
    LiquidColors colors,
    bool isCurrent,
    bool isPlaying,
  ) {
    if (widget.variant == TrackRowVariant.album) {
      return _AlbumLeadingCell(
        trackNumber: widget.trackNumber ?? (widget.index + 1),
        isCurrent: isCurrent,
        isPlaying: isPlaying,
        hovered: _hovered,
        colors: colors,
        onPlay: () => _triggerPlay(context),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (widget.variant == TrackRowVariant.compact && widget.trackNumber != null)
          SizedBox(
            width: 24,
            child: Text(
              '${widget.trackNumber}',
              style: LiquidTypography.tabular(
                LiquidTypography.caption.copyWith(
                  color: isCurrent ? colors.accent : colors.labelSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        _SmallCoverButton(
          track: widget.track,
          isCurrent: isCurrent,
          isPlaying: isPlaying,
          hovered: _hovered,
          onPlay: () => _triggerPlay(context),
        ),
      ],
    );
  }

  void _setHovered(bool value) {
    if (_hovered == value) return;
    setState(() => _hovered = value);
  }
}

class _AlbumLeadingCell extends StatelessWidget {
  const _AlbumLeadingCell({
    required this.trackNumber,
    required this.isCurrent,
    required this.isPlaying,
    required this.hovered,
    required this.colors,
    required this.onPlay,
  });

  final int trackNumber;
  final bool isCurrent;
  final bool isPlaying;
  final bool hovered;
  final LiquidColors colors;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    Widget child;
    if (hovered) {
      child = GestureDetector(
        onTap: onPlay,
        child: Icon(Icons.play_arrow_rounded, size: 18, color: colors.accent),
      );
    } else if (isCurrent) {
      child = EqualizerBars(isPlaying: isPlaying, color: colors.accent, size: 15);
    } else {
      child = Text(
        '$trackNumber',
        textAlign: TextAlign.center,
        style: LiquidTypography.tabular(
          LiquidTypography.subhead.copyWith(color: colors.labelSecondary),
        ),
      );
    }
    return SizedBox(width: 32, height: 32, child: Center(child: child));
  }
}

class _SmallCoverButton extends StatelessWidget {
  const _SmallCoverButton({
    required this.track,
    required this.isCurrent,
    required this.isPlaying,
    required this.hovered,
    required this.onPlay,
  });

  final MusicInfo track;
  final bool isCurrent;
  final bool isPlaying;
  final bool hovered;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onPlay,
      child: SizedBox(
        width: 44,
        height: 44,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            CoverArt(url: track.picUrl, track: track, width: 44, height: 44, borderRadius: 8),
            if (isCurrent || hovered)
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: 0.45),
                  child: Center(
                    child: hovered
                        ? const Icon(Icons.play_arrow_rounded, size: 22, color: Colors.white)
                        : EqualizerBars(isPlaying: isPlaying, color: Colors.white, size: 16),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TitleColumn extends StatelessWidget {
  const _TitleColumn({
    required this.track,
    required this.colors,
    required this.isCurrent,
    required this.showHotDot,
  });

  final MusicInfo track;
  final LiquidColors colors;
  final bool isCurrent;
  final bool showHotDot;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            if (showHotDot)
              Container(
                width: 6,
                height: 6,
                margin: const EdgeInsets.only(right: 6),
                decoration: BoxDecoration(color: colors.accent, shape: BoxShape.circle),
              ),
            Expanded(
              child: Text(
                track.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: LiquidTypography.bodyMedium.copyWith(
                  color: isCurrent ? colors.accent : colors.labelPrimary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          track.singer.isEmpty ? '未知艺人' : track.singer,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: LiquidTypography.caption.copyWith(color: colors.labelSecondary),
        ),
      ],
    );
  }
}

class _TrailingBadges extends StatelessWidget {
  const _TrailingBadges({required this.track, required this.colors});

  final MusicInfo track;
  final LiquidColors colors;

  @override
  Widget build(BuildContext context) {
    final badge = MusicSources.shortBadge(track.source);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: colors.secondarySurface,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: colors.separator, width: 0.5),
          ),
          child: Text(
            badge,
            style: LiquidTypography.micro.copyWith(color: colors.labelSecondary),
          ),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: 44,
          child: Text(
            track.interval ?? '--:--',
            textAlign: TextAlign.right,
            style: LiquidTypography.tabular(
              LiquidTypography.caption.copyWith(color: colors.labelSecondary),
            ),
          ),
        ),
      ],
    );
  }
}
