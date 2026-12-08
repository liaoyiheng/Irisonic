import 'package:material_ui/material_ui.dart';

import '../../core/glass/liquid_buttons.dart';
import '../../core/glass/liquid_glass_surface.dart';
import '../../core/model/music_info.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_typography.dart';
import 'cover_art.dart';

/// Displays the Liquid Glass right-click track context menu near [globalPosition].
Future<void> showTrackContextMenu(
  BuildContext context,
  Offset globalPosition,
  MusicInfo track,
) {
  final screenSize = MediaQuery.sizeOf(context);
  const menuWidth = 236.0;
  const menuHeight = 296.0;
  final left = globalPosition.dx.clamp(12.0, (screenSize.width - menuWidth - 12).clamp(12.0, double.infinity));
  final top = globalPosition.dy.clamp(12.0, (screenSize.height - menuHeight - 12).clamp(12.0, double.infinity));

  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭曲目菜单',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 140),
    pageBuilder: (dialogContext, _, _) => Stack(
      children: <Widget>[
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => Navigator.of(dialogContext).pop(),
            onSecondaryTap: () => Navigator.of(dialogContext).pop(),
          ),
        ),
        Positioned(
          left: left,
          top: top,
          width: menuWidth,
          child: _TrackContextMenuCard(
            track: track,
            onShowInfo: () {
              Navigator.of(dialogContext).pop();
              showTrackInfoDialog(context, track);
            },
          ),
        ),
      ],
    ),
  );
}

/// Shows a Liquid Glass metadata dialog for [track].
Future<void> showTrackInfoDialog(BuildContext context, MusicInfo track) {
  final colors = LiquidColors.of(context);
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => Center(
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
                Row(
                  children: <Widget>[
                    CoverArt(url: track.picUrl, width: 56, height: 56, borderRadius: 10),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            track.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: LiquidTypography.trackHeadline.copyWith(color: colors.labelPrimary),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            track.singer.isEmpty ? '未知艺人' : track.singer,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: LiquidTypography.subhead.copyWith(color: colors.labelSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Divider(height: 1, thickness: 0.75, color: colors.separator),
                const SizedBox(height: 12),
                _InfoRow(label: '专辑', value: track.albumName.isEmpty ? '未知专辑' : track.albumName, colors: colors),
                _InfoRow(label: '音源', value: MusicSources.displayName(track.source), colors: colors),
                _InfoRow(label: '时长', value: track.interval ?? '--:--', colors: colors, tabular: true),
                _InfoRow(label: '音质', value: track.highestQualityBadge(), colors: colors),
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerRight,
                  child: LiquidCapsuleButton(
                    filledAccent: true,
                    onPressed: () => Navigator.of(dialogContext).pop(),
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

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    required this.colors,
    this.tabular = false,
  });

  final String label;
  final String value;
  final LiquidColors colors;
  final bool tabular;

  @override
  Widget build(BuildContext context) {
    final valueStyle = LiquidTypography.body.copyWith(color: colors.labelPrimary);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 56,
            child: Text(label, style: LiquidTypography.caption.copyWith(color: colors.labelSecondary)),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tabular ? LiquidTypography.tabular(valueStyle) : valueStyle,
            ),
          ),
        ],
      ),
    );
  }
}

class _TrackContextMenuCard extends StatelessWidget {
  const _TrackContextMenuCard({
    required this.track,
    required this.onShowInfo,
  });

  final MusicInfo track;
  final VoidCallback onShowInfo;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return Material(
      color: Colors.transparent,
      child: LiquidGlassSurface(
        borderRadius: BorderRadius.circular(14),
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _MenuHeader(track: track, colors: colors),
            Divider(height: 8, thickness: 0.75, color: colors.separator),
            const _ContextMenuItem(icon: Icons.queue_play_next_rounded, label: '下一首播放'),
            const _ContextMenuItem(icon: Icons.playlist_add_rounded, label: '加入队列'),
            Divider(height: 8, thickness: 0.75, color: colors.separator),
            const _ContextMenuItem(icon: Icons.favorite_border_rounded, label: '收藏到歌单'),
            const _ContextMenuItem(icon: Icons.swap_horiz_rounded, label: '换源'),
            Divider(height: 8, thickness: 0.75, color: colors.separator),
            _ContextMenuItem(
              icon: Icons.info_outline_rounded,
              label: '显示简介',
              onTap: onShowInfo,
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuHeader extends StatelessWidget {
  const _MenuHeader({required this.track, required this.colors});

  final MusicInfo track;
  final LiquidColors colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
      child: Row(
        children: <Widget>[
          CoverArt(url: track.picUrl, width: 36, height: 36, borderRadius: 7),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  track.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LiquidTypography.bodyMedium.copyWith(color: colors.labelPrimary),
                ),
                Text(
                  track.singer.isEmpty ? '未知艺人' : track.singer,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LiquidTypography.caption.copyWith(color: colors.labelSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ContextMenuItem extends StatefulWidget {
  const _ContextMenuItem({
    required this.icon,
    required this.label,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  State<_ContextMenuItem> createState() => _ContextMenuItemState();
}

class _ContextMenuItemState extends State<_ContextMenuItem> {
  bool _hovered = false;

  bool get _enabled => widget.onTap != null;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    final fgColor = _enabled ? colors.labelPrimary : colors.labelTertiary;
    final bgColor = (_enabled && _hovered)
        ? colors.labelPrimary.withValues(alpha: 0.08)
        : Colors.transparent;

    return MouseRegion(
      cursor: _enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: <Widget>[
              Icon(widget.icon, size: 16, color: fgColor),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.label,
                  style: LiquidTypography.body.copyWith(color: fgColor),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
