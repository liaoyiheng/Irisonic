import 'package:material_ui/material_ui.dart';

import '../../core/glass/liquid_buttons.dart';
import '../../core/glass/liquid_glass_surface.dart';
import '../../core/theme/irisonic_assets.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_motion.dart';
import '../../core/theme/liquid_typography.dart';
import 'shell_nav_state.dart';

/// 240dp macOS 26 Tahoe Liquid Glass navigation sidebar.
class GlassSidebar extends StatefulWidget {
  const GlassSidebar({
    super.key,
    required this.navState,
    required this.isDark,
    required this.onToggleTheme,
  });

  static const double width = 240;

  final ShellNavState navState;
  final bool isDark;
  final VoidCallback onToggleTheme;

  @override
  State<GlassSidebar> createState() => _GlassSidebarState();
}

class _GlassSidebarState extends State<GlassSidebar> {
  static const List<ShellDestination> _primaryItems = <ShellDestination>[
    ShellDestination.search,
    ShellDestination.home,
    ShellDestination.discover,
  ];

  static const List<ShellDestination> _libraryItems = <ShellDestination>[
    ShellDestination.pins,
    ShellDestination.recentlyAdded,
    ShellDestination.artists,
    ShellDestination.albums,
    ShellDestination.songs,
    ShellDestination.downloaded,
  ];

  static const List<ShellDestination> _playlistItems = <ShellDestination>[
    ShellDestination.allPlaylists,
    ShellDestination.favorites,
  ];

  bool _libraryExpanded = true;
  bool _playlistsExpanded = true;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return SizedBox(
      width: GlassSidebar.width,
      child: LiquidGlassSurface(
        borderRadius: BorderRadius.circular(18),
        padding: const EdgeInsets.fromLTRB(10, 14, 10, 10),
        child: Column(
          children: <Widget>[
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: <Widget>[
                  for (final item in _primaryItems)
                    _SidebarNavItem(
                      destination: item,
                      selected: widget.navState.current == item,
                      onTap: () => widget.navState.go(item),
                    ),
                  const SizedBox(height: 12),
                  _CollapsibleSection(
                    title: '资料库',
                    expanded: _libraryExpanded,
                    onToggle: () =>
                        setState(() => _libraryExpanded = !_libraryExpanded),
                    items: _libraryItems,
                    current: widget.navState.current,
                    onSelect: widget.navState.go,
                  ),
                  const SizedBox(height: 12),
                  _CollapsibleSection(
                    title: '播放列表',
                    expanded: _playlistsExpanded,
                    onToggle: () => setState(
                      () => _playlistsExpanded = !_playlistsExpanded,
                    ),
                    items: _playlistItems,
                    current: widget.navState.current,
                    onSelect: widget.navState.go,
                  ),
                ],
              ),
            ),
            _SidebarFooter(
              colors: colors,
              isDark: widget.isDark,
              onToggleTheme: widget.onToggleTheme,
            ),
          ],
        ),
      ),
    );
  }
}

class _CollapsibleSection extends StatelessWidget {
  const _CollapsibleSection({
    required this.title,
    required this.expanded,
    required this.onToggle,
    required this.items,
    required this.current,
    required this.onSelect,
  });

  final String title;
  final bool expanded;
  final VoidCallback onToggle;
  final List<ShellDestination> items;
  final ShellDestination current;
  final ValueChanged<ShellDestination> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onToggle,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    title,
                    style: LiquidTypography.caption.copyWith(
                      color: colors.labelSecondary,
                    ),
                  ),
                ),
                AnimatedRotation(
                  turns: expanded ? 0.25 : 0.0,
                  duration: LiquidMotion.fast,
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 15,
                    color: colors.labelTertiary,
                  ),
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: LiquidMotion.fast,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: expanded
              ? Column(
                  children: <Widget>[
                    for (final item in items)
                      _SidebarNavItem(
                        destination: item,
                        selected: current == item,
                        onTap: () => onSelect(item),
                      ),
                  ],
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

class _SidebarNavItem extends StatefulWidget {
  const _SidebarNavItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final ShellDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_SidebarNavItem> createState() => _SidebarNavItemState();
}

class _SidebarNavItemState extends State<_SidebarNavItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    final bgColor = widget.selected
        ? colors.accent.withValues(alpha: 0.16)
        : (_hovered
              ? colors.labelPrimary.withValues(alpha: 0.06)
              : Colors.transparent);
    final fgColor = widget.selected ? colors.accent : colors.labelPrimary;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: LiquidMotion.fast,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: <Widget>[
                AnimatedScale(
                  scale: widget.selected ? 1.08 : (_hovered ? 1.04 : 1.0),
                  duration: LiquidMotion.fast,
                  curve: Curves.easeOutCubic,
                  child: Icon(widget.destination.icon, size: 17, color: fgColor),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.destination.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: LiquidTypography.bodyMedium.copyWith(color: fgColor),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarFooter extends StatelessWidget {
  const _SidebarFooter({
    required this.colors,
    required this.isDark,
    required this.onToggleTheme,
  });

  final LiquidColors colors;
  final bool isDark;
  final VoidCallback onToggleTheme;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Divider(height: 12, thickness: 0.75, color: colors.separator),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: Image.asset(
                  IrisonicAssets.brandIcon(isDark: isDark),
                  width: 20,
                  height: 20,
                  cacheWidth: 64,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (_, _, _) => Icon(
                    Icons.graphic_eq_rounded,
                    size: 16,
                    color: colors.accent,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Irisonic Desktop',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LiquidTypography.caption.copyWith(
                    color: colors.labelSecondary,
                  ),
                ),
              ),
              LiquidIconButton(
                icon: isDark
                    ? Icons.light_mode_outlined
                    : Icons.dark_mode_outlined,
                tooltip: '切换主题',
                size: 28,
                iconSize: 15,
                onPressed: onToggleTheme,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
