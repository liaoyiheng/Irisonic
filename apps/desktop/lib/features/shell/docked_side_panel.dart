import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/audio/audio_port.dart';
import '../../core/glass/liquid_buttons.dart';
import '../../core/glass/liquid_glass_surface.dart';
import '../../core/model/music_info.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_motion.dart';
import '../../core/theme/liquid_typography.dart';
import '../lyrics/lyric_parser.dart';
import '../lyrics/lyrics_view.dart';
import '../player/immersive_player.dart';
import 'shell_nav_state.dart';

/// 328dp right slide-in Liquid Glass drawer hosting lyrics and queue tabs.
class DockedSidePanel extends StatefulWidget {
  const DockedSidePanel({
    super.key,
    required this.navState,
    required this.playback,
    this.lyricLoader,
  });

  static const double width = 328;

  final ShellNavState navState;
  final PlaybackCommands playback;
  final LyricLoader? lyricLoader;

  @override
  State<DockedSidePanel> createState() => _DockedSidePanelState();
}

class _DockedSidePanelState extends State<DockedSidePanel> {
  LyricTimeline _timeline = LyricTimeline.empty;
  String? _loadedTrackKey;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    widget.playback.snapshot.addListener(_onSnapshotChanged);
    unawaited(_syncLyrics(widget.playback.snapshot.value.currentTrack));
  }

  @override
  void didUpdateWidget(DockedSidePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playback != widget.playback) {
      oldWidget.playback.snapshot.removeListener(_onSnapshotChanged);
      widget.playback.snapshot.addListener(_onSnapshotChanged);
      unawaited(_syncLyrics(widget.playback.snapshot.value.currentTrack));
    }
  }

  @override
  void dispose() {
    widget.playback.snapshot.removeListener(_onSnapshotChanged);
    super.dispose();
  }

  void _onSnapshotChanged() {
    unawaited(_syncLyrics(widget.playback.snapshot.value.currentTrack));
  }

  Future<void> _syncLyrics(MusicInfo? track) async {
    final key = track == null ? null : '${track.source}:${track.id}';
    if (key == _loadedTrackKey) return;
    _loadedTrackKey = key;
    final gen = ++_generation;

    final loader = widget.lyricLoader;
    if (track == null || loader == null) {
      if (mounted) setState(() => _timeline = LyricTimeline.empty);
      return;
    }
    try {
      final data = await loader(track);
      if (!mounted || gen != _generation) return;
      setState(() {
        _timeline = data == null ? LyricTimeline.empty : LyricParser.parse(data);
      });
    } catch (_) {
      if (mounted && gen == _generation) {
        setState(() => _timeline = LyricTimeline.empty);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    final activeTab = widget.navState.dockedTab ?? DockedPanelTab.lyrics;

    return SizedBox(
      width: DockedSidePanel.width,
      child: LiquidGlassSurface(
        borderRadius: BorderRadius.circular(18),
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _DrawerHeader(
              activeTab: activeTab,
              colors: colors,
              onSelectTab: widget.navState.selectDockedTab,
              onClose: widget.navState.closeDockedPanel,
            ),
            const SizedBox(height: 12),
            Divider(height: 1, thickness: 0.75, color: colors.separator),
            const SizedBox(height: 12),
            Expanded(
              child: ValueListenableBuilder<PlaybackSnapshot>(
                valueListenable: widget.playback.snapshot,
                builder: (context, snapshot, _) {
                  if (activeTab == DockedPanelTab.lyrics) {
                    if (snapshot.currentTrack != null && _timeline.isNotEmpty) {
                      return LyricsView(
                        timeline: _timeline,
                        playback: widget.playback,
                        fontSize: 18,
                      );
                    }
                    return _LyricsProjectionBody(
                      snapshot: snapshot,
                      colors: colors,
                    );
                  }
                  return _QueueProjectionBody(
                    snapshot: snapshot,
                    colors: colors,
                    onSelectIndex: (index) => widget.playback.dispatch(
                      PlayCommand(queue: snapshot.queue, index: index),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DrawerHeader extends StatelessWidget {
  const _DrawerHeader({
    required this.activeTab,
    required this.colors,
    required this.onSelectTab,
    required this.onClose,
  });

  final DockedPanelTab activeTab;
  final LiquidColors colors;
  final ValueChanged<DockedPanelTab> onSelectTab;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: colors.labelPrimary.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: _SegmentButton(
                    label: '歌词',
                    selected: activeTab == DockedPanelTab.lyrics,
                    colors: colors,
                    onTap: () => onSelectTab(DockedPanelTab.lyrics),
                  ),
                ),
                Expanded(
                  child: _SegmentButton(
                    label: '队列',
                    selected: activeTab == DockedPanelTab.queue,
                    colors: colors,
                    onTap: () => onSelectTab(DockedPanelTab.queue),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        LiquidIconButton(
          icon: Icons.close_rounded,
          tooltip: '关闭面板',
          size: 28,
          iconSize: 16,
          onPressed: onClose,
        ),
      ],
    );
  }
}

class _SegmentButton extends StatelessWidget {
  const _SegmentButton({
    required this.label,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final LiquidColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: LiquidMotion.fast,
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            color: selected ? colors.elevatedSurface : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: LiquidTypography.caption.copyWith(
              color: selected ? colors.labelPrimary : colors.labelSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _LyricsProjectionBody extends StatelessWidget {
  const _LyricsProjectionBody({required this.snapshot, required this.colors});

  final PlaybackSnapshot snapshot;
  final LiquidColors colors;

  @override
  Widget build(BuildContext context) {
    final track = snapshot.currentTrack;
    final headline = track != null ? track.name : '暂无正在播放的曲目';
    final detail = track != null
        ? '${track.singer} · 实时歌词将在音轨就绪后同步显示'
        : '从左侧曲库或搜索选择一首歌曲开始播放';

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.lyrics_outlined, size: 36, color: colors.labelTertiary),
            const SizedBox(height: 12),
            Text(
              headline,
              textAlign: TextAlign.center,
              style: LiquidTypography.trackHeadline.copyWith(
                color: colors.labelPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              detail,
              textAlign: TextAlign.center,
              style: LiquidTypography.subhead.copyWith(
                color: colors.labelSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QueueProjectionBody extends StatelessWidget {
  const _QueueProjectionBody({
    required this.snapshot,
    required this.colors,
    required this.onSelectIndex,
  });

  final PlaybackSnapshot snapshot;
  final LiquidColors colors;
  final ValueChanged<int> onSelectIndex;

  @override
  Widget build(BuildContext context) {
    if (snapshot.queue.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.queue_music_rounded,
              size: 36,
              color: colors.labelTertiary,
            ),
            const SizedBox(height: 12),
            Text(
              '播放队列为空',
              style: LiquidTypography.trackHeadline.copyWith(
                color: colors.labelPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '当前共有 0 首待播曲目',
              style: LiquidTypography.subhead.copyWith(
                color: colors.labelSecondary,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      itemCount: snapshot.queue.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (context, index) {
        final item = snapshot.queue[index];
        final isCurrent = index == snapshot.currentIndex;
        return MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onSelectIndex(index),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: isCurrent
                    ? colors.accent.withValues(alpha: 0.14)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: LiquidTypography.bodyMedium.copyWith(
                            color: isCurrent
                                ? colors.accent
                                : colors.labelPrimary,
                          ),
                        ),
                        Text(
                          item.singer,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: LiquidTypography.caption.copyWith(
                            color: colors.labelSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
