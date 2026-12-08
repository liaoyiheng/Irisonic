import 'package:material_ui/material_ui.dart';

import '../../core/glass/liquid_buttons.dart';
import '../../core/glass/liquid_glass_surface.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_typography.dart';
import 'shell_nav_state.dart';

/// 44dp custom Tahoe-style frameless title bar with navigation, tools, and window controls.
class FramelessTitlebar extends StatelessWidget {
  const FramelessTitlebar({
    super.key,
    required this.navState,
    required this.isDark,
    required this.onToggleTheme,
    this.onOpenSettings,
    this.onToggleMiniPlayer,
    this.onToggleDesktopLyrics,
    this.onStartWindowDrag,
    this.onMinimize,
    this.onToggleMaximize,
    this.onClose,
  });

  static const double height = 44;

  final ShellNavState navState;
  final bool isDark;
  final VoidCallback onToggleTheme;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onToggleMiniPlayer;
  final VoidCallback? onToggleDesktopLyrics;
  final VoidCallback? onStartWindowDrag;
  final VoidCallback? onMinimize;
  final VoidCallback? onToggleMaximize;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: <Widget>[
            _LeadingControls(navState: navState, colors: colors),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onPanStart: onStartWindowDrag != null
                    ? (_) => onStartWindowDrag!()
                    : null,
                onDoubleTap: onToggleMaximize,
                child: Center(
                  child: Text(
                    navState.titleLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: LiquidTypography.trackHeadline.copyWith(
                      color: colors.labelPrimary,
                    ),
                  ),
                ),
              ),
            ),
            _TrailingControls(
              navState: navState,
              isDark: isDark,
              onToggleTheme: onToggleTheme,
              onOpenSettings: onOpenSettings,
              onToggleMiniPlayer: onToggleMiniPlayer,
              onToggleDesktopLyrics: onToggleDesktopLyrics,
              onMinimize: onMinimize,
              onToggleMaximize: onToggleMaximize,
              onClose: onClose,
            ),
          ],
        ),
      ),
    );
  }
}

class _LeadingControls extends StatelessWidget {
  const _LeadingControls({required this.navState, required this.colors});

  final ShellNavState navState;
  final LiquidColors colors;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        LiquidIconButton(
          icon: Icons.view_sidebar_outlined,
          tooltip: '切换侧边栏',
          active: navState.sidebarOpen,
          onPressed: navState.toggleSidebar,
        ),
        const SizedBox(width: 8),
        _HistoryCapsule(navState: navState, colors: colors),
      ],
    );
  }
}

class _HistoryCapsule extends StatelessWidget {
  const _HistoryCapsule({required this.navState, required this.colors});

  final ShellNavState navState;
  final LiquidColors colors;

  @override
  Widget build(BuildContext context) {
    return LiquidGlassSurface(
      borderRadius: BorderRadius.circular(999),
      showShadow: false,
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          LiquidIconButton(
            icon: Icons.chevron_left_rounded,
            tooltip: '后退',
            size: 28,
            iconSize: 18,
            variant: LiquidGlassVariant.clear,
            onPressed: navState.canGoBack ? navState.goBack : null,
          ),
          Container(width: 1, height: 14, color: colors.separator),
          LiquidIconButton(
            icon: Icons.chevron_right_rounded,
            tooltip: '前进',
            size: 28,
            iconSize: 18,
            variant: LiquidGlassVariant.clear,
            onPressed: navState.canGoForward ? navState.goForward : null,
          ),
        ],
      ),
    );
  }
}

class _TrailingControls extends StatelessWidget {
  const _TrailingControls({
    required this.navState,
    required this.isDark,
    required this.onToggleTheme,
    this.onOpenSettings,
    this.onToggleMiniPlayer,
    this.onToggleDesktopLyrics,
    this.onMinimize,
    this.onToggleMaximize,
    this.onClose,
  });

  final ShellNavState navState;
  final bool isDark;
  final VoidCallback onToggleTheme;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onToggleMiniPlayer;
  final VoidCallback? onToggleDesktopLyrics;
  final VoidCallback? onMinimize;
  final VoidCallback? onToggleMaximize;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    final hasWindowButtons =
        onMinimize != null || onToggleMaximize != null || onClose != null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (onToggleMiniPlayer != null) ...<Widget>[
          LiquidIconButton(
            icon: Icons.picture_in_picture_alt_rounded,
            tooltip: 'MiniPlayer',
            onPressed: onToggleMiniPlayer,
          ),
          const SizedBox(width: 4),
        ],
        if (onToggleDesktopLyrics != null) ...<Widget>[
          LiquidIconButton(
            icon: Icons.subtitles_outlined,
            tooltip: '桌面歌词',
            onPressed: onToggleDesktopLyrics,
          ),
          const SizedBox(width: 4),
        ],
        LiquidIconButton(
          icon: Icons.equalizer_rounded,
          tooltip: '音效与均衡器',
          active: navState.audioFxOpen,
          onPressed: navState.toggleAudioFx,
        ),
        const SizedBox(width: 4),
        LiquidIconButton(
          icon: Icons.lyrics_outlined,
          tooltip: '歌词面板',
          active: navState.dockedTab == DockedPanelTab.lyrics,
          onPressed: () => navState.toggleDockedPanel(DockedPanelTab.lyrics),
        ),
        const SizedBox(width: 4),
        LiquidIconButton(
          icon: Icons.queue_music_rounded,
          tooltip: '播放队列',
          active: navState.dockedTab == DockedPanelTab.queue,
          onPressed: () => navState.toggleDockedPanel(DockedPanelTab.queue),
        ),
        const SizedBox(width: 4),
        LiquidIconButton(
          icon: isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
          tooltip: isDark ? '切换浅色外观' : '切换深色外观',
          onPressed: onToggleTheme,
        ),
        if (onOpenSettings != null) ...<Widget>[
          const SizedBox(width: 4),
          LiquidIconButton(
            icon: Icons.settings_outlined,
            tooltip: '设置',
            onPressed: onOpenSettings,
          ),
        ],
        if (hasWindowButtons) ...<Widget>[
          const SizedBox(width: 6),
          Container(width: 1, height: 14, color: colors.separator),
          const SizedBox(width: 6),
          if (onMinimize != null)
            LiquidIconButton(
              icon: Icons.remove_rounded,
              tooltip: '最小化',
              size: 28,
              iconSize: 16,
              onPressed: onMinimize,
            ),
          if (onToggleMaximize != null)
            LiquidIconButton(
              icon: Icons.crop_square_rounded,
              tooltip: '最大化/还原',
              size: 28,
              iconSize: 14,
              onPressed: onToggleMaximize,
            ),
          if (onClose != null)
            LiquidIconButton(
              icon: Icons.close_rounded,
              tooltip: '关闭窗口',
              size: 28,
              iconSize: 16,
              onPressed: onClose,
            ),
        ],
      ],
    );
  }
}
