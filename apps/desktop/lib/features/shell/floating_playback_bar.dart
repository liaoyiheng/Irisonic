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
import 'shell_nav_state.dart';

/// Center-floating Liquid Glass playback pill at the bottom of [DesktopShell].
class FloatingPlaybackBar extends StatelessWidget {
  const FloatingPlaybackBar({
    super.key,
    required this.playback,
    required this.navState,
  });

  static const double height = 62;
  static const double maxWidth = 740;
  static const double outerRadius = 20;

  final PlaybackCommands playback;
  final ShellNavState navState;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: maxWidth,
          minHeight: height,
          maxHeight: height,
        ),
        child: LiquidGlassSurface(
          borderRadius: BorderRadius.circular(outerRadius),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: ValueListenableBuilder<PlaybackSnapshot>(
            valueListenable: playback.snapshot,
            builder: (context, snapshot, _) => Row(
              children: <Widget>[
                _TransportCluster(snapshot: snapshot, playback: playback),
                const SizedBox(width: 12),
                Expanded(
                  child: _TrackProgressCluster(
                    snapshot: snapshot,
                    playback: playback,
                    onOpenImmersive: () =>
                        navState.setImmersivePlayerOpen(true),
                  ),
                ),
                const SizedBox(width: 12),
                _UtilityCluster(
                  snapshot: snapshot,
                  playback: playback,
                  navState: navState,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TransportCluster extends StatelessWidget {
  const _TransportCluster({required this.snapshot, required this.playback});

  final PlaybackSnapshot snapshot;
  final PlaybackCommands playback;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        LiquidIconButton(
          icon: Icons.shuffle_rounded,
          tooltip: '随机模式',
          size: 28,
          iconSize: 16,
          active: snapshot.playMode == PlayMode.shuffle,
          onPressed: () => playback.dispatch(const CyclePlayModeCommand()),
        ),
        LiquidIconButton(
          icon: Icons.skip_previous_rounded,
          tooltip: '上一首',
          size: 28,
          iconSize: 18,
          onPressed: () => playback.dispatch(const PreviousTrackCommand()),
        ),
        LiquidIconButton(
          icon: snapshot.isPlaying
              ? Icons.pause_rounded
              : Icons.play_arrow_rounded,
          tooltip: snapshot.isPlaying ? '暂停' : '播放',
          size: 34,
          iconSize: 22,
          active: snapshot.isPlaying,
          onPressed: () => playback.dispatch(const TogglePlayPauseCommand()),
        ),
        LiquidIconButton(
          icon: Icons.skip_next_rounded,
          tooltip: '下一首',
          size: 28,
          iconSize: 18,
          onPressed: () => playback.dispatch(const NextTrackCommand()),
        ),
        LiquidIconButton(
          icon: snapshot.playMode == PlayMode.single
              ? Icons.repeat_one_rounded
              : Icons.repeat_rounded,
          tooltip: snapshot.playMode.label,
          size: 28,
          iconSize: 16,
          active: snapshot.playMode != PlayMode.order,
          onPressed: () => playback.dispatch(const CyclePlayModeCommand()),
        ),
      ],
    );
  }
}

class _TrackProgressCluster extends StatelessWidget {
  const _TrackProgressCluster({
    required this.snapshot,
    required this.playback,
    required this.onOpenImmersive,
  });

  final PlaybackSnapshot snapshot;
  final PlaybackCommands playback;
  final VoidCallback onOpenImmersive;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    final track = snapshot.currentTrack;
    final title = track?.name ?? '未播放曲目';
    final artist = (track != null && track.singer.isNotEmpty)
        ? track.singer
        : 'Irisonic';
    final duration = snapshot.durationMs > 0 ? snapshot.durationMs : 1;
    final progress = (snapshot.positionMs / duration).clamp(0.0, 1.0);
    final timeStyle = LiquidTypography.tabular(
      LiquidTypography.micro,
    ).copyWith(color: colors.labelTertiary);

    return Row(
      children: <Widget>[
        Tooltip(
          message: '展开沉浸播放视图',
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: onOpenImmersive,
              child: _CoverArtChip(colors: colors, track: track),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onOpenImmersive,
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '$title — $artist',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: LiquidTypography.caption.copyWith(
                          color: colors.labelPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${_formatMs(snapshot.positionMs)} / ${_formatMs(snapshot.durationMs)}',
                      style: timeStyle,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 2),
              _buildSlider(context, progress, colors),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSlider(
    BuildContext context,
    double progress,
    LiquidColors colors,
  ) {
    return SizedBox(
      height: 16,
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: 3,
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4),
          overlayShape: SliderComponentShape.noOverlay,
          activeTrackColor: colors.accent,
          inactiveTrackColor: colors.separator,
          thumbColor: colors.labelPrimary,
        ),
        child: Slider(
          value: progress,
          onChanged: (ratio) {
            final target = (ratio * snapshot.durationMs).round();
            playback.dispatch(SeekCommand(positionMs: target));
          },
        ),
      ),
    );
  }

  static String _formatMs(int ms) {
    final totalSeconds = (ms / 1000).floor().clamp(0, 359999);
    final minutes = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }
}

class _CoverArtChip extends StatelessWidget {
  const _CoverArtChip({required this.colors, this.track});

  final LiquidColors colors;
  final MusicInfo? track;

  @override
  Widget build(BuildContext context) {
    final direct = normalizeCatalogCoverUrl(track?.picUrl);
    if (direct != null || track == null) {
      return _buildChip(direct);
    }
    final cache = ContentScope.maybeOf(context)?.services.coverCache;
    if (cache == null) return _buildChip(null);
    return ListenableBuilder(
      listenable: cache,
      builder: (_, _) => _buildChip(cache.resolve(track!)),
    );
  }

  Widget _buildChip(String? url) {
    final radius = concentricRadius(FloatingPlaybackBar.outerRadius, 11);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[
              colors.accent.withValues(alpha: 0.72),
              colors.tertiarySurface,
            ],
          ),
        ),
        alignment: Alignment.center,
        child: url != null && url.isNotEmpty
            ? Image.network(
                url,
                headers: coverImageHeaders(url),
                width: 40,
                height: 40,
                cacheWidth: 96,
                cacheHeight: 96,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const Icon(
                  Icons.music_note_rounded,
                  size: 18,
                  color: Colors.white,
                ),
              )
            : const Icon(
                Icons.music_note_rounded,
                size: 18,
                color: Colors.white,
              ),
      ),
    );
  }
}

class _UtilityCluster extends StatelessWidget {
  const _UtilityCluster({
    required this.snapshot,
    required this.playback,
    required this.navState,
  });

  final PlaybackSnapshot snapshot;
  final PlaybackCommands playback;
  final ShellNavState navState;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _DockBadgeButton(
          label: '词',
          tooltip: '切换歌词面板',
          active: navState.dockedTab == DockedPanelTab.lyrics,
          onPressed: () => navState.toggleDockedPanel(DockedPanelTab.lyrics),
        ),
        const SizedBox(width: 4),
        _DockBadgeButton(
          label: '队',
          tooltip: '切换播放队列',
          active: navState.dockedTab == DockedPanelTab.queue,
          onPressed: () => navState.toggleDockedPanel(DockedPanelTab.queue),
        ),
        const SizedBox(width: 2),
        LiquidIconButton(
          icon: snapshot.volumePercent == 0
              ? Icons.volume_off_rounded
              : Icons.volume_up_rounded,
          tooltip: '音量 ${snapshot.volumePercent}%',
          size: 28,
          iconSize: 16,
          onPressed: () {
            final next = snapshot.volumePercent == 0 ? 80 : 0;
            playback.dispatch(SetVolumeCommand(volumePercent: next));
          },
        ),
      ],
    );
  }
}

class _DockBadgeButton extends StatelessWidget {
  const _DockBadgeButton({
    required this.label,
    required this.tooltip,
    required this.active,
    required this.onPressed,
  });

  final String label;
  final String tooltip;
  final bool active;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    final bg = active
        ? colors.accent.withValues(alpha: 0.16)
        : Colors.transparent;
    final fg = active ? colors.accent : colors.labelSecondary;

    return Tooltip(
      message: tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPressed,
          child: AnimatedContainer(
            duration: LiquidMotion.fast,
            width: 26,
            height: 26,
            decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: Text(
              label,
              style: LiquidTypography.caption.copyWith(color: fg),
            ),
          ),
        ),
      ),
    );
  }
}
