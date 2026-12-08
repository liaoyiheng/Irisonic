import 'package:material_ui/material_ui.dart';

import '../../core/glass/liquid_buttons.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_motion.dart';
import '../../core/theme/liquid_typography.dart';
import '../common/content_services.dart';
import '../common/cover_art.dart';
import 'floating_window_models.dart';

/// 56dp top bar for expanded MiniPlayer that morphs into a hover toolbar.
class MiniPlayerTopBar extends StatelessWidget {
  const MiniPlayerTopBar({
    super.key,
    required this.viewModel,
    required this.actions,
    required this.hovered,
    required this.activeTab,
    required this.alwaysOnTop,
    required this.showVolumePopover,
    required this.showMoreMenu,
    required this.onSelectTab,
    required this.onToggleAlwaysOnTop,
    required this.onToggleVolumePopover,
    required this.onToggleMoreMenu,
    this.coverImageBuilder,
  });

  final FloatingPlaybackViewModel viewModel;
  final FloatingWindowActions actions;
  final bool hovered, alwaysOnTop, showVolumePopover, showMoreMenu;
  final MiniPlayerTab activeTab;
  final ValueChanged<MiniPlayerTab> onSelectTab;
  final VoidCallback onToggleAlwaysOnTop, onToggleVolumePopover, onToggleMoreMenu;
  final CoverImageBuilder? coverImageBuilder;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    final showToolbar = hovered || showVolumePopover || showMoreMenu;
    return GestureDetector(
      key: MiniPlayerKeys.topBar,
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) => actions.onStartWindowDrag?.call(),
      child: SizedBox(
        height: 56,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: AnimatedSwitcher(
            duration: LiquidMotion.fast,
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: showToolbar ? _buildHoverToolbar(colors) : _buildRestingHeader(colors),
          ),
        ),
      ),
    );
  }

  Widget _buildRestingHeader(LiquidColors colors) => Row(
    key: const ValueKey<String>('top_bar_resting'),
    children: <Widget>[
      CoverArt(url: viewModel.coverUrl, width: 40, height: 40, borderRadius: 8, imageBuilder: coverImageBuilder),
      const SizedBox(width: 10),
      Expanded(child: _titlePair(viewModel.displayTitle, viewModel.displayArtist, colors)),
      if (viewModel.isPlaying)
        const Padding(padding: EdgeInsets.only(left: 6), child: EqualizerBars(isPlaying: true, size: 14)),
    ],
  );

  Widget _buildHoverToolbar(LiquidColors colors) {
    final muted = viewModel.volumePercent <= 0;
    return Row(
      key: const ValueKey<String>('top_bar_toolbar'),
      children: <Widget>[
        LiquidIconButton(key: MiniPlayerKeys.moreButton, icon: Icons.more_horiz_rounded, tooltip: '切换形态与选项', size: 24, iconSize: 16, active: showMoreMenu, onPressed: onToggleMoreMenu),
        const SizedBox(width: 4),
        _buildSegmentedTabs(colors),
        const Spacer(),
        LiquidIconButton(key: MiniPlayerKeys.volumeButton, icon: muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, tooltip: '音量 (${viewModel.volumePercent}%)', size: 24, iconSize: 15, active: showVolumePopover, onPressed: onToggleVolumePopover),
        LiquidIconButton(key: MiniPlayerKeys.pinButton, icon: Icons.push_pin_rounded, tooltip: alwaysOnTop ? '取消置顶' : '窗口置顶', size: 24, iconSize: 14, active: alwaysOnTop, onPressed: onToggleAlwaysOnTop),
        LiquidIconButton(key: MiniPlayerKeys.restoreButton, icon: Icons.open_in_full_rounded, tooltip: '还原主窗口', size: 24, iconSize: 14, onPressed: actions.onRestorePrimary),
        LiquidIconButton(key: MiniPlayerKeys.closeButton, icon: Icons.close_rounded, tooltip: '关闭', size: 24, iconSize: 15, onPressed: actions.onCloseWindow),
      ],
    );
  }

  Widget _buildSegmentedTabs(LiquidColors colors) => Container(
    padding: const EdgeInsets.all(2),
    decoration: BoxDecoration(
      color: colors.labelPrimary.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: colors.separator, width: 0.75),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _tabItem(MiniPlayerTab.lyrics, MiniPlayerKeys.lyricsTab, colors),
        _tabItem(MiniPlayerTab.queue, MiniPlayerKeys.queueTab, colors),
      ],
    ),
  );

  Widget _tabItem(MiniPlayerTab tab, Key itemKey, LiquidColors colors) {
    final selected = activeTab == tab;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        key: itemKey,
        behavior: HitTestBehavior.opaque,
        onTap: () => onSelectTab(tab),
        child: AnimatedContainer(
          duration: LiquidMotion.fast,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(color: selected ? colors.accent.withValues(alpha: 0.22) : Colors.transparent, borderRadius: BorderRadius.circular(999)),
          child: Text(tab.label, style: LiquidTypography.caption.copyWith(color: selected ? colors.accent : colors.labelSecondary, fontWeight: selected ? FontWeight.w700 : FontWeight.w500)),
        ),
      ),
    );
  }
}

/// Reorderable queue list with zero BackdropFilter inside list rows (§4.3).
class MiniPlayerQueueList extends StatelessWidget {
  const MiniPlayerQueueList({super.key, required this.items, required this.currentIndex, required this.isPlaying, required this.actions, this.coverImageBuilder});

  final List<FloatingQueueItem> items;
  final int currentIndex;
  final bool isPlaying;
  final FloatingWindowActions actions;
  final CoverImageBuilder? coverImageBuilder;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    if (items.isEmpty) {
      return Center(child: Text('播放队列为空', style: LiquidTypography.subhead.copyWith(color: colors.labelSecondary)));
    }
    return ReorderableListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      buildDefaultDragHandles: false,
      itemCount: items.length,
      onReorderItem: (oldIndex, newIndex) => actions.onReorderQueue?.call(oldIndex, newIndex),
      itemBuilder: (context, index) => _buildRow(index, items[index], colors),
    );
  }

  Widget _buildRow(int index, FloatingQueueItem item, LiquidColors colors) {
    final isActive = index == currentIndex;
    return Padding(
      key: ValueKey<String>('mini_queue_${item.id}_$index'),
      padding: const EdgeInsets.only(bottom: 4),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => actions.onSelectQueueIndex?.call(index),
        child: DecoratedBox(
          decoration: BoxDecoration(color: isActive ? colors.accent.withValues(alpha: 0.14) : Colors.transparent, borderRadius: BorderRadius.circular(10)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              children: <Widget>[
                CoverArt(url: item.coverUrl, width: 34, height: 34, borderRadius: 6, imageBuilder: coverImageBuilder),
                const SizedBox(width: 8),
                Expanded(child: _titlePair(item.title, item.artist, colors, highlight: isActive)),
                if (isActive) Padding(padding: const EdgeInsets.only(right: 4), child: EqualizerBars(isPlaying: isPlaying, size: 13)),
                ReorderableDragStartListener(index: index, child: Padding(padding: const EdgeInsets.all(4), child: Icon(Icons.drag_handle_rounded, size: 16, color: colors.labelTertiary))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Interactive slim scrubber isolated in a [RepaintBoundary].
class MiniPlayerScrubber extends StatelessWidget {
  const MiniPlayerScrubber({super.key, required this.positionMs, required this.durationMs, required this.onSeek, this.showTimestamps = true});

  final int positionMs, durationMs;
  final ValueChanged<int>? onSeek;
  final bool showTimestamps;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    final progress = durationMs <= 0 ? 0.0 : (positionMs / durationMs).clamp(0.0, 1.0);
    final timeStyle = LiquidTypography.tabular(LiquidTypography.micro).copyWith(color: colors.labelSecondary);

    final slider = SizedBox(
      height: 14,
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: 2.5,
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4),
          overlayShape: SliderComponentShape.noOverlay,
          activeTrackColor: colors.accent,
          inactiveTrackColor: colors.separator,
          thumbColor: colors.labelPrimary,
        ),
        child: Slider(value: progress, onChanged: onSeek == null || durationMs <= 0 ? null : (r) => onSeek!((r * durationMs).round())),
      ),
    );

    if (!showTimestamps) return RepaintBoundary(child: slider);
    return RepaintBoundary(
      child: Row(
        children: <Widget>[
          Text(_formatMs(positionMs), style: timeStyle),
          const SizedBox(width: 6),
          Expanded(child: slider),
          const SizedBox(width: 6),
          Text(_formatMs(durationMs), style: timeStyle),
        ],
      ),
    );
  }

  static String _formatMs(int ms) {
    final total = (ms / 1000).floor().clamp(0, 359999);
    return '${(total ~/ 60).toString().padLeft(2, '0')}:${(total % 60).toString().padLeft(2, '0')}';
  }
}

/// Full-cover morphology (~300x360dp): 300x300 cover + hover overlay + 60dp bar.
class MiniPlayerFullCoverView extends StatefulWidget {
  const MiniPlayerFullCoverView({super.key, required this.viewModel, required this.actions, required this.alwaysOnTop, required this.onSelectMode, required this.onToggleAlwaysOnTop, this.coverImageBuilder});

  final FloatingPlaybackViewModel viewModel;
  final FloatingWindowActions actions;
  final bool alwaysOnTop;
  final ValueChanged<MiniPlayerMode> onSelectMode;
  final VoidCallback onToggleAlwaysOnTop;
  final CoverImageBuilder? coverImageBuilder;

  @override
  State<MiniPlayerFullCoverView> createState() => _MiniPlayerFullCoverViewState();
}

class _MiniPlayerFullCoverViewState extends State<MiniPlayerFullCoverView> {
  bool _coverHovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(child: _buildCoverArea(colors)),
        Divider(height: 1, thickness: 0.75, color: colors.separator),
        _buildBottomBar(colors),
      ],
    );
  }

  Widget _buildCoverArea(LiquidColors colors) => MouseRegion(
    key: MiniPlayerKeys.fullCoverArea,
    onEnter: (_) => setState(() => _coverHovered = true),
    onExit: (_) => setState(() => _coverHovered = false),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) => widget.actions.onStartWindowDrag?.call(),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          CoverArt(url: widget.viewModel.coverUrl, borderRadius: 0, fit: BoxFit.cover, imageBuilder: widget.coverImageBuilder),
          AnimatedOpacity(
            duration: LiquidMotion.fast,
            opacity: _coverHovered ? 1.0 : 0.0,
            child: IgnorePointer(ignoring: !_coverHovered, child: _buildHoverOverlay(colors)),
          ),
        ],
      ),
    ),
  );

  Widget _buildHoverOverlay(LiquidColors colors) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: <Color>[Color(0x99000000), Color(0x66000000), Color(0xB8000000)]),
    ),
    child: Stack(
      children: <Widget>[
        Positioned(
          top: 8, left: 8, right: 8,
          child: Row(
            children: <Widget>[
              _buildModeCapsule(),
              const Spacer(),
              _overlayBtn(icon: Icons.push_pin_rounded, tooltip: widget.alwaysOnTop ? '取消置顶' : '窗口置顶', active: widget.alwaysOnTop, accent: colors.accent, onTap: widget.onToggleAlwaysOnTop),
              _overlayBtn(icon: Icons.open_in_full_rounded, tooltip: '还原主窗口', accent: colors.accent, onTap: widget.actions.onRestorePrimary),
              _overlayBtn(icon: Icons.close_rounded, tooltip: '关闭', accent: colors.accent, onTap: widget.actions.onCloseWindow),
            ],
          ),
        ),
        Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _overlayBtn(key: MiniPlayerKeys.previous, icon: Icons.skip_previous_rounded, tooltip: '上一首', size: 36, iconSize: 22, accent: colors.accent, onTap: widget.actions.onPrevious),
              const SizedBox(width: 14),
              _overlayBtn(key: MiniPlayerKeys.playPause, icon: widget.viewModel.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, tooltip: widget.viewModel.isPlaying ? '暂停' : '播放', size: 48, iconSize: 30, filled: true, accent: colors.accent, onTap: widget.actions.onTogglePlayPause),
              const SizedBox(width: 14),
              _overlayBtn(key: MiniPlayerKeys.next, icon: Icons.skip_next_rounded, tooltip: '下一首', size: 36, iconSize: 22, accent: colors.accent, onTap: widget.actions.onNext),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _buildModeCapsule() {
    Widget opt(String label, MiniPlayerMode mode) => MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onSelectMode(mode),
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1), child: Text(label, style: LiquidTypography.caption.copyWith(color: Colors.white, fontWeight: FontWeight.w600))),
      ),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(color: const Color(0x88141416), borderRadius: BorderRadius.circular(999), border: Border.all(color: const Color(0x4DFFFFFF), width: 0.75)),
      child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[opt('展开', MiniPlayerMode.expanded), const SizedBox(width: 6), opt('紧凑', MiniPlayerMode.compact)]),
    );
  }

  Widget _overlayBtn({Key? key, required IconData icon, required String tooltip, required Color accent, double size = 26, double iconSize = 15, bool active = false, bool filled = false, VoidCallback? onTap}) => Tooltip(
    message: tooltip,
    child: MouseRegion(
      cursor: onTap != null ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: size, height: size, margin: const EdgeInsets.symmetric(horizontal: 2),
          decoration: BoxDecoration(color: filled ? const Color(0xCCFFFFFF) : const Color(0x55141416), shape: BoxShape.circle),
          alignment: Alignment.center,
          child: Icon(icon, size: iconSize, color: filled ? const Color(0xFF141416) : (active ? accent : Colors.white)),
        ),
      ),
    ),
  );

  Widget _buildBottomBar(LiquidColors colors) => SizedBox(
    height: 59,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(child: _titlePair(widget.viewModel.displayTitle, widget.viewModel.displayArtist, colors)),
              LiquidIconButton(key: MiniPlayerKeys.modeSwitch, icon: Icons.view_stream_rounded, tooltip: '切换形态（紧凑条）', size: 26, iconSize: 16, onPressed: () => widget.onSelectMode(MiniPlayerMode.compact)),
            ],
          ),
          MiniPlayerScrubber(positionMs: widget.viewModel.positionMs, durationMs: widget.viewModel.durationMs, onSeek: widget.actions.onSeek, showTimestamps: false),
        ],
      ),
    ),
  );
}

/// Compact strip morphology (~360x64dp): 44x44 cover + hover transport + 2.5dp bar.
class MiniPlayerCompactStrip extends StatefulWidget {
  const MiniPlayerCompactStrip({super.key, required this.viewModel, required this.actions, required this.onExpand, this.coverImageBuilder});

  final FloatingPlaybackViewModel viewModel;
  final FloatingWindowActions actions;
  final VoidCallback onExpand;
  final CoverImageBuilder? coverImageBuilder;

  @override
  State<MiniPlayerCompactStrip> createState() => _MiniPlayerCompactStripState();
}

class _MiniPlayerCompactStripState extends State<MiniPlayerCompactStrip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return MouseRegion(
      key: MiniPlayerKeys.compactStrip,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (_) => widget.actions.onStartWindowDrag?.call(),
        child: Column(
          children: <Widget>[
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: <Widget>[
                    CoverArt(url: widget.viewModel.coverUrl, width: 44, height: 44, borderRadius: 10, imageBuilder: widget.coverImageBuilder),
                    const SizedBox(width: 10),
                    Expanded(child: _titlePair(widget.viewModel.displayTitle, widget.viewModel.displayArtist, colors)),
                    const SizedBox(width: 6),
                    _buildRightControls(),
                  ],
                ),
              ),
            ),
            _buildBottomProgressLine(colors),
          ],
        ),
      ),
    );
  }

  Widget _buildRightControls() {
    final expandBtn = LiquidIconButton(key: MiniPlayerKeys.expandButton, icon: Icons.unfold_more_rounded, tooltip: '展开迷你播放器', size: 26, iconSize: 16, onPressed: widget.onExpand);
    if (!_hovered) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (widget.viewModel.isPlaying) const Padding(padding: EdgeInsets.only(right: 6), child: EqualizerBars(isPlaying: true, size: 14)),
          expandBtn,
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        LiquidIconButton(key: MiniPlayerKeys.previous, icon: Icons.skip_previous_rounded, tooltip: '上一首', size: 26, iconSize: 17, onPressed: widget.actions.onPrevious),
        LiquidIconButton(key: MiniPlayerKeys.playPause, icon: widget.viewModel.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, tooltip: widget.viewModel.isPlaying ? '暂停' : '播放', size: 30, iconSize: 20, active: widget.viewModel.isPlaying, onPressed: widget.actions.onTogglePlayPause),
        LiquidIconButton(key: MiniPlayerKeys.next, icon: Icons.skip_next_rounded, tooltip: '下一首', size: 26, iconSize: 17, onPressed: widget.actions.onNext),
        expandBtn,
      ],
    );
  }

  Widget _buildBottomProgressLine(LiquidColors colors) => RepaintBoundary(
    child: LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite ? constraints.maxWidth : 360.0;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) {
            if (width <= 0 || widget.viewModel.durationMs <= 0) return;
            widget.actions.onSeek?.call(((d.localPosition.dx / width).clamp(0.0, 1.0) * widget.viewModel.durationMs).round());
          },
          child: SizedBox(
            height: 2.5,
            width: double.infinity,
            child: Stack(
              children: <Widget>[
                Positioned.fill(child: ColoredBox(color: colors.separator)),
                FractionallySizedBox(widthFactor: widget.viewModel.progress, heightFactor: 1.0, child: ColoredBox(color: colors.accent)),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Widget _titlePair(String title, String artist, LiquidColors colors, {bool highlight = false}) => Column(
  mainAxisAlignment: MainAxisAlignment.center,
  crossAxisAlignment: CrossAxisAlignment.start,
  children: <Widget>[
    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: LiquidTypography.bodyMedium.copyWith(color: highlight ? colors.accent : colors.labelPrimary)),
    Text(artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: LiquidTypography.caption.copyWith(color: colors.labelSecondary)),
  ],
);
