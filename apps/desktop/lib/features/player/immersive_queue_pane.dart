import 'package:material_ui/material_ui.dart';

import '../../core/audio/audio_port.dart';
import '../../core/glass/liquid_buttons.dart';
import '../../core/model/music_info.dart';
import '../../core/sdk/catalog/catalog_parsers.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_typography.dart';
import '../common/content_services.dart';
import '../common/track_cover_cache.dart';
import 'immersive_cover_pane.dart';

/// Right-hand Up Next & History queue pane for [ImmersivePlayer] Stage 3.
class ImmersiveQueuePane extends StatefulWidget {
  const ImmersiveQueuePane({
    super.key,
    required this.snapshot,
    required this.playback,
    this.history = const <MusicInfo>[],
    this.autoPlayEnabled = true,
    this.crossfadeEnabled = false,
    this.onToggleAutoPlay,
    this.onToggleCrossfade,
    this.onRemoveAt,
    this.onReorder,
    this.coverBuilder,
  });

  final PlaybackSnapshot snapshot;
  final PlaybackCommands playback;
  final List<MusicInfo> history;
  final bool autoPlayEnabled;
  final bool crossfadeEnabled;
  final VoidCallback? onToggleAutoPlay;
  final VoidCallback? onToggleCrossfade;
  final ValueChanged<int>? onRemoveAt;
  final void Function(int oldIndex, int newIndex)? onReorder;
  final ImmersiveCoverBuilder? coverBuilder;

  @override
  State<ImmersiveQueuePane> createState() => _ImmersiveQueuePaneState();
}

class _ImmersiveQueuePaneState extends State<ImmersiveQueuePane> {
  bool _showHistory = false;
  bool _localAutoPlay = true;
  bool _localCrossfade = false;

  @override
  void initState() {
    super.initState();
    _localAutoPlay = widget.autoPlayEnabled;
    _localCrossfade = widget.crossfadeEnabled;
  }

  bool get _autoPlay =>
      widget.onToggleAutoPlay != null ? widget.autoPlayEnabled : _localAutoPlay;

  bool get _crossfade =>
      widget.onToggleCrossfade != null ? widget.crossfadeEnabled : _localCrossfade;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildHeader(colors),
        const SizedBox(height: 12),
        Expanded(
          child: _showHistory
              ? _buildHistoryList(colors)
              : _buildQueueList(colors),
        ),
      ],
    );
  }

  Widget _buildHeader(LiquidColors colors) {
    return Row(
      children: <Widget>[
        Text(
          _showHistory ? '播放历史' : '继续播放',
          style: LiquidTypography.sectionTitle.copyWith(color: Colors.white),
        ),
        const SizedBox(width: 10),
        _QueueModePill(
          icon: Icons.all_inclusive_rounded,
          label: '自动连播',
          active: _autoPlay,
          colors: colors,
          onTap: () {
            if (widget.onToggleAutoPlay != null) {
              widget.onToggleAutoPlay!();
            } else {
              setState(() => _localAutoPlay = !_localAutoPlay);
            }
          },
        ),
        const SizedBox(width: 6),
        _QueueModePill(
          icon: Icons.waves_rounded,
          label: '淡入淡出',
          active: _crossfade,
          colors: colors,
          onTap: () {
            if (widget.onToggleCrossfade != null) {
              widget.onToggleCrossfade!();
            } else {
              setState(() => _localCrossfade = !_localCrossfade);
            }
          },
        ),
        const Spacer(),
        LiquidIconButton(
          icon: _showHistory ? Icons.queue_music_rounded : Icons.history_rounded,
          tooltip: _showHistory ? '返回队列' : '播放历史',
          active: _showHistory,
          size: 32,
          iconSize: 18,
          onPressed: () => setState(() => _showHistory = !_showHistory),
        ),
      ],
    );
  }

  Widget _buildQueueList(LiquidColors colors) {
    final queue = widget.snapshot.queue;
    if (queue.isEmpty) {
      return Center(
        child: Text(
          '播放队列为空',
          style: LiquidTypography.body.copyWith(
            color: Colors.white.withValues(alpha: 0.56),
          ),
        ),
      );
    }

    return ListView.separated(
      itemCount: queue.length,
      separatorBuilder: (_, _) => const SizedBox(height: 4),
      itemBuilder: (context, index) {
        final track = queue[index];
        final isCurrent = index == widget.snapshot.currentIndex;
        return _QueueTrackRow(
          track: track,
          isCurrent: isCurrent,
          colors: colors,
          coverBuilder: widget.coverBuilder,
          onTap: () => widget.playback.dispatch(
            PlayCommand(track: track, queue: queue, index: index),
          ),
          onRemove: widget.onRemoveAt != null
              ? () => widget.onRemoveAt!(index)
              : null,
        );
      },
    );
  }

  Widget _buildHistoryList(LiquidColors colors) {
    if (widget.history.isEmpty) {
      return Center(
        child: Text(
          '暂无播放历史',
          style: LiquidTypography.body.copyWith(
            color: Colors.white.withValues(alpha: 0.56),
          ),
        ),
      );
    }
    return ListView.separated(
      itemCount: widget.history.length,
      separatorBuilder: (_, _) => const SizedBox(height: 4),
      itemBuilder: (context, index) {
        final track = widget.history[index];
        return _QueueTrackRow(
          track: track,
          isCurrent: false,
          colors: colors,
          coverBuilder: widget.coverBuilder,
          onTap: () => widget.playback.dispatch(PlayCommand(track: track)),
        );
      },
    );
  }
}

class _QueueModePill extends StatelessWidget {
  const _QueueModePill({
    required this.icon,
    required this.label,
    required this.active,
    required this.colors,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final LiquidColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = active ? Colors.white : Colors.white.withValues(alpha: 0.65);
    final bg = active
        ? colors.accent.withValues(alpha: 0.35)
        : Colors.white.withValues(alpha: 0.10);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: active
                  ? colors.accent.withValues(alpha: 0.65)
                  : Colors.white.withValues(alpha: 0.14),
              width: 0.75,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 13, color: fg),
              const SizedBox(width: 4),
              Text(label, style: LiquidTypography.caption.copyWith(color: fg)),
            ],
          ),
        ),
      ),
    );
  }
}

class _QueueTrackRow extends StatefulWidget {
  const _QueueTrackRow({
    required this.track,
    required this.isCurrent,
    required this.colors,
    required this.onTap,
    this.onRemove,
    this.coverBuilder,
  });

  final MusicInfo track;
  final bool isCurrent;
  final LiquidColors colors;
  final VoidCallback onTap;
  final VoidCallback? onRemove;
  final ImmersiveCoverBuilder? coverBuilder;

  @override
  State<_QueueTrackRow> createState() => _QueueTrackRowState();
}

class _QueueTrackRowState extends State<_QueueTrackRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final bg = widget.isCurrent
        ? Colors.white.withValues(alpha: 0.16)
        : (_hovered
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.transparent);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: <Widget>[
              _SmallThumb(
                track: widget.track,
                coverBuilder: widget.coverBuilder,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      widget.track.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: LiquidTypography.bodyMedium.copyWith(
                        color: widget.isCurrent
                            ? widget.colors.accent
                            : Colors.white,
                      ),
                    ),
                    Text(
                      widget.track.singer,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: LiquidTypography.caption.copyWith(
                        color: Colors.white.withValues(alpha: 0.65),
                      ),
                    ),
                  ],
                ),
              ),
              if (_hovered && widget.onRemove != null)
                LiquidIconButton(
                  icon: Icons.close_rounded,
                  tooltip: '从队列移除',
                  size: 26,
                  iconSize: 15,
                  onPressed: widget.onRemove,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SmallThumb extends StatelessWidget {
  const _SmallThumb({required this.track, this.coverBuilder});
  final MusicInfo track;
  final ImmersiveCoverBuilder? coverBuilder;

  @override
  Widget build(BuildContext context) {
    final direct = normalizeCatalogCoverUrl(track.picUrl);
    if (direct != null) return _buildThumb(context, direct);
    final cache = ContentScope.maybeOf(context)?.services.coverCache;
    if (cache == null) return _buildThumb(context, null);
    return ListenableBuilder(
      listenable: cache,
      builder: (ctx, _) => _buildThumb(ctx, cache.resolve(track)),
    );
  }

  Widget _buildThumb(BuildContext context, String? normalized) {
    Widget child;
    if (normalized == null || normalized.isEmpty) {
      child = const Icon(
        Icons.music_note_rounded,
        size: 16,
        color: Colors.white54,
      );
    } else if (coverBuilder != null) {
      child = coverBuilder!(context, normalized, 38);
    } else {
      child = Image.network(
        normalized,
        headers: coverImageHeaders(normalized),
        width: 38,
        height: 38,
        fit: BoxFit.cover,
        cacheWidth: 96,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => const Icon(
          Icons.music_note_rounded,
          size: 16,
          color: Colors.white54,
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 38,
        height: 38,
        color: Colors.white.withValues(alpha: 0.10),
        alignment: Alignment.center,
        child: child,
      ),
    );
  }
}
