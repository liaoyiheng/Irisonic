import 'package:material_ui/material_ui.dart';

import '../../core/audio/audio_port.dart';
import '../../core/glass/liquid_buttons.dart';
import '../../core/glass/liquid_glass_surface.dart';
import '../../core/model/catalog_models.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_motion.dart';
import '../../core/theme/liquid_typography.dart';
import '../common/content_route.dart';
import '../common/content_states.dart';
import '../common/cover_art.dart';
import 'library_controller.dart';

/// Library View 1: Up to 6 draggable/reorderable pin cards.
class LibraryPinsView extends StatelessWidget {
  const LibraryPinsView({
    super.key,
    required this.playback,
    this.onNavigate,
    this.padding = const EdgeInsets.fromLTRB(28, 64, 28, 112),
  });

  final PlaybackCommands playback;
  final ValueChanged<ContentRoute>? onNavigate;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final controller = LibraryScope.of(context);
    final colors = LiquidColors.of(context);
    final pins = controller.pins;
    final canAddMore = pins.length < maxLibraryPins;

    return ListView(
      padding: padding,
      children: <Widget>[
        _PinsHeader(
          count: pins.length,
          canAddMore: canAddMore,
          colors: colors,
          onAddPin: () => _showAddPinDialog(context, controller),
        ),
        const SizedBox(height: 18),
        if (pins.isEmpty)
          ContentEmptyView(
            icon: Icons.push_pin_outlined,
            message: '暂无置顶快捷入口',
            subtitle: '最多可置顶 6 项本地歌单、在线歌单或榜单，支持拖拽排序与一键播放。',
            actionLabel: '添加歌单置顶',
            onAction: () => _showAddPinDialog(context, controller),
          )
        else
          _PinsGrid(
            pins: pins,
            controller: controller,
            playback: playback,
            onNavigate: onNavigate,
          ),
      ],
    );
  }

  Future<void> _showAddPinDialog(BuildContext context, LibraryController ctrl) {
    final colors = LiquidColors.of(context);
    final pinnedIds = ctrl.pins
        .where((p) => p.type == LibraryPinType.localPlaylist)
        .map((p) => p.targetId)
        .toSet();
    final available = ctrl.playlists.where((pl) => !pinnedIds.contains(pl.id)).toList();

    return showDialog<void>(
      context: context,
      builder: (dialogCtx) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Material(
            color: Colors.transparent,
            child: LiquidGlassSurface(
              borderRadius: BorderRadius.circular(18),
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('置顶到资料库', style: LiquidTypography.sectionTitle.copyWith(color: colors.labelPrimary)),
                  const SizedBox(height: 6),
                  Text('选择歌单添加到置顶卡片（最多 $maxLibraryPins 项）。', style: LiquidTypography.subhead.copyWith(color: colors.labelSecondary)),
                  const SizedBox(height: 14),
                  if (available.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text('所有本地歌单均已置顶，或请先新建歌单。', style: LiquidTypography.body.copyWith(color: colors.labelSecondary)),
                    )
                  else
                    for (final pl in available.take(6))
                      _PinPickerRow(
                        playlist: pl,
                        colors: colors,
                        onPick: () {
                          ctrl.addPin(LibraryPinItem(
                            id: 'pin_${pl.id}', title: pl.name, subtitle: '${pl.trackCount} 首曲目',
                            coverUrl: pl.effectiveCoverUrl, type: LibraryPinType.localPlaylist,
                            targetId: pl.id, tapAction: PinTapAction.open,
                          ));
                          Navigator.of(dialogCtx).pop();
                        },
                      ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerRight,
                    child: LiquidCapsuleButton(
                      onPressed: () => Navigator.of(dialogCtx).pop(),
                      child: const Text('关闭'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PinsHeader extends StatelessWidget {
  const _PinsHeader({
    required this.count, required this.canAddMore,
    required this.colors, required this.onAddPin,
  });

  final int count;
  final bool canAddMore;
  final LiquidColors colors;
  final VoidCallback onAddPin;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('置顶', style: LiquidTypography.displayHero.copyWith(color: colors.labelPrimary)),
              const SizedBox(height: 4),
              Text(
                '拖拽卡片可调整顺序 · 已置顶 $count / $maxLibraryPins',
                style: LiquidTypography.tabular(LiquidTypography.subhead.copyWith(color: colors.labelSecondary)),
              ),
            ],
          ),
        ),
        LiquidCapsuleButton(
          filledAccent: true,
          onPressed: canAddMore ? onAddPin : null,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.add_rounded, size: 16),
              const SizedBox(width: 4),
              Text(canAddMore ? '置顶歌单' : '已达上限'),
            ],
          ),
        ),
      ],
    );
  }
}

class _PinsGrid extends StatelessWidget {
  const _PinsGrid({
    required this.pins, required this.controller,
    required this.playback, required this.onNavigate,
  });

  final List<LibraryPinItem> pins;
  final LibraryController controller;
  final PlaybackCommands playback;
  final ValueChanged<ContentRoute>? onNavigate;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 960 ? 3 : (constraints.maxWidth >= 600 ? 2 : 1);
        const gap = 14.0;
        final cardWidth = (constraints.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: <Widget>[
            for (var i = 0; i < pins.length; i++)
              SizedBox(
                width: cardWidth,
                child: _DraggablePinCard(
                  key: ValueKey<String>('pin_card_${pins[i].id}'),
                  pin: pins[i],
                  index: i,
                  total: pins.length,
                  onTap: () => controller.triggerPin(pins[i], playback: playback, onNavigate: onNavigate),
                  onCycleAction: () {
                    final next = PinTapAction.values[(pins[i].tapAction.index + 1) % PinTapAction.values.length];
                    controller.updatePinAction(pins[i].id, next);
                  },
                  onUnpin: () => controller.removePin(pins[i].id),
                  onReorder: controller.reorderPins,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _DraggablePinCard extends StatefulWidget {
  const _DraggablePinCard({
    super.key, required this.pin, required this.index, required this.total,
    required this.onTap, required this.onCycleAction,
    required this.onUnpin, required this.onReorder,
  });

  final LibraryPinItem pin;
  final int index, total;
  final VoidCallback onTap, onCycleAction, onUnpin;
  final void Function(int from, int to) onReorder;

  @override
  State<_DraggablePinCard> createState() => _DraggablePinCardState();
}

class _DraggablePinCardState extends State<_DraggablePinCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return DragTarget<int>(
      onWillAcceptWithDetails: (d) => d.data != widget.index,
      onAcceptWithDetails: (d) => widget.onReorder(d.data, widget.index),
      builder: (context, candidates, _) {
        final card = _buildCardBody(colors, dropHighlighted: candidates.isNotEmpty);
        return Draggable<int>(
          data: widget.index,
          feedback: Material(
            color: Colors.transparent,
            child: Opacity(opacity: 0.88, child: SizedBox(width: 280, child: card)),
          ),
          childWhenDragging: Opacity(opacity: 0.35, child: card),
          child: card,
        );
      },
    );
  }

  Widget _buildCardBody(LiquidColors colors, {required bool dropHighlighted}) {
    final borderColor = dropHighlighted
        ? colors.accent
        : (_hovered ? colors.labelPrimary.withValues(alpha: 0.22) : colors.separator);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: LiquidMotion.fast,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: colors.secondarySurface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderColor, width: dropHighlighted ? 1.5 : 0.75),
          ),
          child: Row(
            children: <Widget>[
              CoverArt(
                url: widget.pin.coverUrl, width: 56, height: 56, borderRadius: 10,
                placeholderIcon: _iconForType(widget.pin.type),
              ),
              const SizedBox(width: 12),
              Expanded(child: _buildTextMeta(colors)),
              const SizedBox(width: 6),
              _buildControls(colors),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTextMeta(LiquidColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          widget.pin.title, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: LiquidTypography.trackHeadline.copyWith(color: colors.labelPrimary),
        ),
        const SizedBox(height: 2),
        Text(
          widget.pin.subtitle.isEmpty ? _typeLabel(widget.pin.type) : widget.pin.subtitle,
          maxLines: 1, overflow: TextOverflow.ellipsis,
          style: LiquidTypography.caption.copyWith(color: colors.labelSecondary),
        ),
        const SizedBox(height: 8),
        Row(
          children: <Widget>[
            GestureDetector(
              onTap: widget.onCycleAction,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: colors.accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  _shortActionLabel(widget.pin.tapAction),
                  style: LiquidTypography.micro.copyWith(color: colors.accent),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(_typeLabel(widget.pin.type), style: LiquidTypography.micro.copyWith(color: colors.labelTertiary)),
          ],
        ),
      ],
    );
  }

  Widget _buildControls(LiquidColors colors) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            LiquidIconButton(
              icon: Icons.chevron_left_rounded, tooltip: '前移', size: 24, iconSize: 15,
              onPressed: widget.index > 0 ? () => widget.onReorder(widget.index, widget.index - 1) : null,
            ),
            LiquidIconButton(
              icon: Icons.chevron_right_rounded, tooltip: '后移', size: 24, iconSize: 15,
              onPressed: widget.index < widget.total - 1
                  ? () => widget.onReorder(widget.index, widget.index + 1)
                  : null,
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.drag_indicator_rounded, size: 15, color: colors.labelTertiary),
            LiquidIconButton(
              icon: Icons.close_rounded, tooltip: '取消置顶', size: 24, iconSize: 14,
              onPressed: widget.onUnpin,
            ),
          ],
        ),
      ],
    );
  }

  IconData _iconForType(LibraryPinType type) => switch (type) {
    LibraryPinType.localPlaylist => Icons.queue_music_rounded,
    LibraryPinType.onlinePlaylist => Icons.cloud_queue_rounded,
    LibraryPinType.leaderboard => Icons.leaderboard_rounded,
  };

  String _typeLabel(LibraryPinType type) => switch (type) {
    LibraryPinType.localPlaylist => '本地歌单',
    LibraryPinType.onlinePlaylist => '在线歌单',
    LibraryPinType.leaderboard => '排行榜',
  };

  String _shortActionLabel(PinTapAction action) => switch (action) {
    PinTapAction.open => '打开',
    PinTapAction.play => '播放',
    PinTapAction.shuffle => '随机',
  };
}

class _PinPickerRow extends StatelessWidget {
  const _PinPickerRow({required this.playlist, required this.colors, required this.onPick});

  final LibraryPlaylistSummary playlist;
  final LiquidColors colors;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onPick,
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: colors.secondarySurface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: colors.separator, width: 0.5),
        ),
        child: Row(
          children: <Widget>[
            Icon(Icons.queue_music_rounded, size: 18, color: colors.accent),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                playlist.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: LiquidTypography.bodyMedium.copyWith(color: colors.labelPrimary),
              ),
            ),
            Text(
              '${playlist.trackCount} 首',
              style: LiquidTypography.tabular(LiquidTypography.caption.copyWith(color: colors.labelSecondary)),
            ),
          ],
        ),
      ),
    );
  }
}
