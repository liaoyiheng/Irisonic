import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/audio/audio_port.dart';
import '../../core/glass/liquid_buttons.dart';
import '../../core/glass/liquid_glass_surface.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_motion.dart';
import '../../core/theme/liquid_typography.dart';
import '../common/content_services.dart';
import '../lyrics/lyrics_view.dart';
import 'floating_window_models.dart';
import 'mini_player_views.dart';

export 'floating_window_models.dart' show MiniPlayerKeys;

/// Floating MiniPlayer window supporting Expanded, Full Cover, and Compact Strip
/// morphologies inside a rounded Liquid Glass container (spec §5.1).
class MiniPlayerWindow extends StatefulWidget {
  const MiniPlayerWindow({
    super.key,
    required this.viewModel,
    this.actions = const FloatingWindowActions(),
    this.initialMode = MiniPlayerMode.expanded,
    this.initialTab = MiniPlayerTab.lyrics,
    this.initialAlwaysOnTop = true,
    this.glassTier = LiquidGlassRenderTier.full,
    this.onModeChanged,
    this.coverImageBuilder,
  });

  final FloatingPlaybackViewModel viewModel;
  final FloatingWindowActions actions;
  final MiniPlayerMode initialMode;
  final MiniPlayerTab initialTab;
  final bool initialAlwaysOnTop;
  final LiquidGlassRenderTier glassTier;
  final ValueChanged<MiniPlayerMode>? onModeChanged;
  final CoverImageBuilder? coverImageBuilder;

  @override
  State<MiniPlayerWindow> createState() => _MiniPlayerWindowState();
}

class _MiniPlayerWindowState extends State<MiniPlayerWindow> {
  late MiniPlayerMode _mode;
  late MiniPlayerTab _tab;
  late bool _alwaysOnTop;
  bool _topBarHovered = false;
  bool _showVolumePopover = false;
  bool _showMoreMenu = false;

  late final ValueNotifier<int> _positionNotifier;
  late final _FloatingPlaybackCommands _playbackAdapter;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _tab = widget.initialTab;
    _alwaysOnTop = widget.initialAlwaysOnTop;
    _positionNotifier = ValueNotifier<int>(widget.viewModel.positionMs);
    _playbackAdapter = _FloatingPlaybackCommands(
      initial: _toSnapshot(widget.viewModel),
      actionsProvider: () => widget.actions,
    );
  }

  @override
  void didUpdateWidget(MiniPlayerWindow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel.positionMs != widget.viewModel.positionMs) {
      _positionNotifier.value = widget.viewModel.positionMs;
    }
    if (oldWidget.viewModel != widget.viewModel) {
      _playbackAdapter.updateSnapshot(_toSnapshot(widget.viewModel));
    }
  }

  @override
  void dispose() {
    _positionNotifier.dispose();
    _playbackAdapter.dispose();
    super.dispose();
  }

  PlaybackSnapshot _toSnapshot(FloatingPlaybackViewModel vm) {
    return PlaybackSnapshot(
      positionMs: vm.positionMs,
      durationMs: vm.durationMs,
      isPlaying: vm.isPlaying,
      volumePercent: vm.volumePercent,
      isFavorite: vm.isFavorite,
      currentIndex: vm.currentIndex,
    );
  }

  void _selectMode(MiniPlayerMode nextMode) {
    if (_mode == nextMode) {
      if (_showMoreMenu) setState(() => _showMoreMenu = false);
      return;
    }
    setState(() {
      _mode = nextMode;
      _showVolumePopover = false;
      _showMoreMenu = false;
      _topBarHovered = false;
    });
    widget.actions.onRequestWindowSize?.call(nextMode.targetSize);
    widget.onModeChanged?.call(nextMode);
  }

  void _toggleAlwaysOnTop() {
    final next = !_alwaysOnTop;
    setState(() => _alwaysOnTop = next);
    widget.actions.onToggleAlwaysOnTop?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    return LiquidGlassSurface(
      borderRadius: BorderRadius.circular(18),
      variant: LiquidGlassVariant.regular,
      tier: widget.glassTier,
      child: Material(
        type: MaterialType.transparency,
        child: AnimatedSwitcher(
          duration: LiquidMotion.fast,
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: switch (_mode) {
            MiniPlayerMode.expanded => _buildExpandedLayout(context),
            MiniPlayerMode.fullCover => KeyedSubtree(
              key: const ValueKey<MiniPlayerMode>(MiniPlayerMode.fullCover),
              child: MiniPlayerFullCoverView(
                viewModel: widget.viewModel,
                actions: widget.actions,
                alwaysOnTop: _alwaysOnTop,
                onSelectMode: _selectMode,
                onToggleAlwaysOnTop: _toggleAlwaysOnTop,
                coverImageBuilder: widget.coverImageBuilder,
              ),
            ),
            MiniPlayerMode.compact => KeyedSubtree(
              key: const ValueKey<MiniPlayerMode>(MiniPlayerMode.compact),
              child: MiniPlayerCompactStrip(
                viewModel: widget.viewModel,
                actions: widget.actions,
                onExpand: () => _selectMode(MiniPlayerMode.expanded),
                coverImageBuilder: widget.coverImageBuilder,
              ),
            ),
          },
        ),
      ),
    );
  }

  Widget _buildExpandedLayout(BuildContext context) {
    final colors = LiquidColors.of(context);
    return Column(
      key: const ValueKey<MiniPlayerMode>(MiniPlayerMode.expanded),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        MouseRegion(
          onEnter: (_) => setState(() => _topBarHovered = true),
          onExit: (_) => setState(() => _topBarHovered = false),
          child: MiniPlayerTopBar(
            viewModel: widget.viewModel,
            actions: widget.actions,
            hovered: _topBarHovered,
            activeTab: _tab,
            alwaysOnTop: _alwaysOnTop,
            showVolumePopover: _showVolumePopover,
            showMoreMenu: _showMoreMenu,
            onSelectTab: (tab) => setState(() => _tab = tab),
            onToggleAlwaysOnTop: _toggleAlwaysOnTop,
            onToggleVolumePopover: () => setState(() {
              _showVolumePopover = !_showVolumePopover;
              if (_showVolumePopover) _showMoreMenu = false;
            }),
            onToggleMoreMenu: () => setState(() {
              _showMoreMenu = !_showMoreMenu;
              if (_showMoreMenu) _showVolumePopover = false;
            }),
            coverImageBuilder: widget.coverImageBuilder,
          ),
        ),
        Divider(height: 1, thickness: 0.75, color: colors.separator),
        Expanded(child: _buildExpandedBody(colors)),
        Divider(height: 1, thickness: 0.75, color: colors.separator),
        _buildExpandedBottomBar(colors),
      ],
    );
  }

  Widget _buildExpandedBody(LiquidColors colors) {
    final mainContent = _tab == MiniPlayerTab.lyrics
        ? RepaintBoundary(
            child: LyricsView(
              timeline: widget.viewModel.timeline,
              playback: _playbackAdapter,
              positionListenable: _positionNotifier,
              mode: LyricsDisplayMode.docked,
              fontSize: 18,
              showControlsOverlay: true,
            ),
          )
        : MiniPlayerQueueList(
            items: widget.viewModel.queueItems,
            currentIndex: widget.viewModel.currentIndex,
            isPlaying: widget.viewModel.isPlaying,
            actions: widget.actions,
            coverImageBuilder: widget.coverImageBuilder,
          );

    return Stack(
      children: <Widget>[
        Positioned.fill(child: mainContent),
        if (_showVolumePopover)
          Positioned(top: 8, right: 10, child: _buildVolumePopover(colors)),
        if (_showMoreMenu)
          Positioned(top: 8, left: 10, child: _buildMoreMenu(colors)),
      ],
    );
  }

  Widget _buildVolumePopover(LiquidColors colors) {
    return Container(
      width: 176,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: colors.elevatedSurface.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.separator, width: 0.75),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.volume_down_rounded, size: 16, color: colors.labelSecondary),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2.5,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4.5),
                overlayShape: SliderComponentShape.noOverlay,
                activeTrackColor: colors.accent,
                inactiveTrackColor: colors.separator,
                thumbColor: colors.labelPrimary,
              ),
              child: Slider(
                value: widget.viewModel.volumePercent / 100.0,
                onChanged: (ratio) {
                  widget.actions.onVolumeChanged?.call((ratio * 100).round());
                },
              ),
            ),
          ),
          Text(
            '${widget.viewModel.volumePercent}',
            style: LiquidTypography.tabular(
              LiquidTypography.micro,
            ).copyWith(color: colors.labelSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildMoreMenu(LiquidColors colors) {
    return Container(
      width: 136,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: colors.elevatedSurface.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.separator, width: 0.75),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (final mode in MiniPlayerMode.values)
            _ModeMenuTile(
              mode: mode,
              selected: mode == _mode,
              colors: colors,
              onTap: () => _selectMode(mode),
            ),
        ],
      ),
    );
  }

  Widget _buildExpandedBottomBar(LiquidColors colors) {
    return SizedBox(
      height: 64,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            MiniPlayerScrubber(
              positionMs: widget.viewModel.positionMs,
              durationMs: widget.viewModel.durationMs,
              onSeek: widget.actions.onSeek,
            ),
            Row(
              children: <Widget>[
                LiquidIconButton(
                  icon: _tab == MiniPlayerTab.lyrics
                      ? Icons.queue_music_rounded
                      : Icons.lyrics_outlined,
                  tooltip: _tab == MiniPlayerTab.lyrics ? '切换到队列' : '切换到歌词',
                  size: 26,
                  iconSize: 16,
                  onPressed: () => setState(() {
                    _tab = _tab == MiniPlayerTab.lyrics
                        ? MiniPlayerTab.queue
                        : MiniPlayerTab.lyrics;
                  }),
                ),
                const Spacer(),
                LiquidIconButton(
                  key: MiniPlayerKeys.previous,
                  icon: Icons.skip_previous_rounded,
                  tooltip: '上一首',
                  size: 28,
                  iconSize: 18,
                  onPressed: widget.actions.onPrevious,
                ),
                const SizedBox(width: 4),
                LiquidIconButton(
                  key: MiniPlayerKeys.playPause,
                  icon: widget.viewModel.isPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  tooltip: widget.viewModel.isPlaying ? '暂停' : '播放',
                  size: 32,
                  iconSize: 21,
                  active: widget.viewModel.isPlaying,
                  onPressed: widget.actions.onTogglePlayPause,
                ),
                const SizedBox(width: 4),
                LiquidIconButton(
                  key: MiniPlayerKeys.next,
                  icon: Icons.skip_next_rounded,
                  tooltip: '下一首',
                  size: 28,
                  iconSize: 18,
                  onPressed: widget.actions.onNext,
                ),
                const Spacer(),
                _buildModePill(colors),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModePill(LiquidColors colors) {
    final nextMode = _mode.next;
    return Tooltip(
      message: '切换形态（${nextMode.label}）',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          key: MiniPlayerKeys.modeSwitch,
          behavior: HitTestBehavior.opaque,
          onTap: () => _selectMode(nextMode),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: colors.labelPrimary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              nextMode.label,
              style: LiquidTypography.caption.copyWith(
                color: colors.labelPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeMenuTile extends StatelessWidget {
  const _ModeMenuTile({
    required this.mode,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final MiniPlayerMode mode;
  final bool selected;
  final LiquidColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                mode.label,
                style: LiquidTypography.body.copyWith(
                  color: selected ? colors.accent : colors.labelPrimary,
                ),
              ),
            ),
            if (selected)
              Icon(Icons.check_rounded, size: 15, color: colors.accent),
          ],
        ),
      ),
    );
  }
}

class _FloatingPlaybackCommands implements PlaybackCommands {
  _FloatingPlaybackCommands({
    required PlaybackSnapshot initial,
    required this.actionsProvider,
  }) : _snapshot = ValueNotifier<PlaybackSnapshot>(initial);

  final ValueNotifier<PlaybackSnapshot> _snapshot;
  final FloatingWindowActions Function() actionsProvider;

  @override
  ValueListenable<PlaybackSnapshot> get snapshot => _snapshot;

  void updateSnapshot(PlaybackSnapshot next) {
    if (_snapshot.value == next) return;
    _snapshot.value = next;
  }

  @override
  Future<CommandAck> dispatch(PlaybackCommand command) async {
    final actions = actionsProvider();
    switch (command) {
      case SeekCommand(:final positionMs):
        actions.onSeek?.call(positionMs);
        _snapshot.value = _snapshot.value.copyWith(positionMs: positionMs);
      case TogglePlayPauseCommand():
        actions.onTogglePlayPause?.call();
      case NextTrackCommand():
        actions.onNext?.call();
      case PreviousTrackCommand():
        actions.onPrevious?.call();
      case SetVolumeCommand(:final volumePercent):
        actions.onVolumeChanged?.call(volumePercent);
      case PlayCommand():
      case PauseCommand():
      case CyclePlayModeCommand():
      case ToggleFavoriteCommand():
        break;
    }
    return CommandAck(
      requestId: command.requestId,
      ok: true,
      revision: _snapshot.value.revision,
    );
  }

  @override
  Future<void> dispose() async {
    _snapshot.dispose();
  }
}
