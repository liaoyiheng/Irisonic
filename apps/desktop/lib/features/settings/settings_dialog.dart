import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/glass/liquid_buttons.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_motion.dart';
import '../../core/theme/liquid_typography.dart';
import 'settings_model.dart';
import 'settings_sections_a.dart';
import 'settings_sections_b.dart';

/// Opens the Irisonic Desktop settings modal (`760×540dp`) over the current route.
Future<void> showIrisonicSettingsDialog(
  BuildContext context, {
  required SettingsController controller,
  SettingsActionCallbacks callbacks = const SettingsActionCallbacks(),
  SettingsTab initialTab = SettingsTab.general,
}) {
  final isDark = LiquidColors.of(context).isDark;
  final duration = controller.settings.reducedMotion
      ? const Duration(milliseconds: 80)
      : LiquidMotion.fast;

  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭设置',
    barrierColor: isDark ? const Color(0x66000000) : const Color(0x2E000000),
    transitionDuration: duration,
    pageBuilder: (dialogContext, _, _) => Center(
      child: SettingsDialog(
        controller: controller,
        callbacks: callbacks,
        initialTab: initialTab,
      ),
    ),
    transitionBuilder: (_, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// macOS 26 Tahoe Liquid Glass settings modal (`760×540dp`, `200dp` left rail).
class SettingsDialog extends StatefulWidget {
  const SettingsDialog({
    super.key,
    required this.controller,
    this.callbacks = const SettingsActionCallbacks(),
    this.initialTab = SettingsTab.general,
  });

  static const double modalWidth = 760.0;
  static const double modalHeight = 540.0;
  static const double railWidth = 200.0;

  final SettingsController controller;
  final SettingsActionCallbacks callbacks;
  final SettingsTab initialTab;

  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog> {
  late SettingsTab _activeTab;

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab;
  }

  @override
  Widget build(BuildContext context) {
    final viewport = MediaQuery.sizeOf(context);
    final clampedWidth = math.min(
      SettingsDialog.modalWidth,
      math.max(320.0, viewport.width - 32.0),
    );
    final clampedHeight = math.min(
      SettingsDialog.modalHeight,
      math.max(280.0, viewport.height - 32.0),
    );
    final railWidth = clampedWidth < 480.0
        ? math.min(148.0, clampedWidth * 0.36)
        : SettingsDialog.railWidth;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final colors = LiquidColors.of(context);
        final sheetBg = colors.isDark
            ? const Color(0xFF1F1F22)
            : const Color(0xFFF7F7FA);

        return Material(
          type: MaterialType.transparency,
          child: SizedBox(
            key: const ValueKey<String>('settings_dialog_container'),
            width: clampedWidth,
            height: clampedHeight,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: sheetBg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: colors.isDark
                      ? colors.glassRimTop
                      : colors.separator.withValues(alpha: 0.6),
                  width: 0.75,
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: colors.isDark ? 0.45 : 0.16,
                    ),
                    blurRadius: 28,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _SettingsNavRail(
                      width: railWidth,
                      activeTab: _activeTab,
                      colors: colors,
                      onSelectTab: (tab) => setState(() => _activeTab = tab),
                    ),
                    VerticalDivider(
                      width: 1,
                      thickness: 0.75,
                      color: colors.separator,
                    ),
                    Expanded(
                      child: _SettingsDetailPane(
                        activeTab: _activeTab,
                        controller: widget.controller,
                        callbacks: widget.callbacks,
                        colors: colors,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SettingsNavRail extends StatelessWidget {
  const _SettingsNavRail({
    required this.width,
    required this.activeTab,
    required this.colors,
    required this.onSelectTab,
  });

  final double width;
  final SettingsTab activeTab;
  final LiquidColors colors;
  final ValueChanged<SettingsTab> onSelectTab;

  @override
  Widget build(BuildContext context) {
    final railTint = colors.isDark
        ? const Color(0xFF26262A)
        : const Color(0xFFF0F1F5);

    return Container(
      key: const ValueKey<String>('settings_nav_rail'),
      width: width,
      color: railTint,
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              children: <Widget>[
                Text(
                  '设置',
                  style: LiquidTypography.sectionTitle.copyWith(
                    color: colors.labelPrimary,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: colors.labelPrimary.withValues(alpha: 0.07),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    'Ctrl+,',
                    style: LiquidTypography.tabular(LiquidTypography.micro)
                        .copyWith(color: colors.labelSecondary),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: ListView(
              children: <Widget>[
                for (final tab in SettingsTab.values)
                  _NavRailTabItem(
                    key: ValueKey<String>('settings_tab_${tab.name}'),
                    tab: tab,
                    selected: tab == activeTab,
                    colors: colors,
                    onTap: () => onSelectTab(tab),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NavRailTabItem extends StatefulWidget {
  const _NavRailTabItem({
    super.key,
    required this.tab,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final SettingsTab tab;
  final bool selected;
  final LiquidColors colors;
  final VoidCallback onTap;

  @override
  State<_NavRailTabItem> createState() => _NavRailTabItemState();
}

class _NavRailTabItemState extends State<_NavRailTabItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final bgColor = widget.selected
        ? colors.accent.withValues(alpha: 0.15)
        : (_hovered
              ? colors.labelPrimary.withValues(alpha: 0.05)
              : Colors.transparent);
    final fgColor = widget.selected ? colors.accent : colors.labelPrimary;

    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: LiquidMotion.fast,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  widget.tab.icon,
                  size: 16,
                  color: widget.selected ? colors.accent : colors.labelSecondary,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    widget.tab.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: LiquidTypography.bodyMedium.copyWith(
                      color: fgColor,
                      fontWeight: widget.selected
                          ? FontWeight.w600
                          : FontWeight.w500,
                    ),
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

class _SettingsDetailPane extends StatelessWidget {
  const _SettingsDetailPane({
    required this.activeTab,
    required this.controller,
    required this.callbacks,
    required this.colors,
  });

  final SettingsTab activeTab;
  final SettingsController controller;
  final SettingsActionCallbacks callbacks;
  final LiquidColors colors;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 14, 14, 12),
          child: Row(
            children: <Widget>[
              Icon(activeTab.icon, size: 19, color: colors.accent),
              const SizedBox(width: 8),
              Text(
                activeTab.label,
                key: const ValueKey<String>('settings_active_pane_title'),
                style: LiquidTypography.trackHeadline.copyWith(
                  color: colors.labelPrimary,
                  fontSize: 16,
                ),
              ),
              const Spacer(),
              LiquidIconButton(
                key: const ValueKey<String>('settings_close_button'),
                icon: Icons.close_rounded,
                tooltip: '关闭设置',
                size: 28,
                iconSize: 16,
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ],
          ),
        ),
        Divider(height: 1, thickness: 0.75, color: colors.separator),
        Expanded(
          child: AnimatedSwitcher(
            duration: LiquidMotion.fast,
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.02),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: SingleChildScrollView(
              key: ValueKey<String>('settings_scroll_${activeTab.name}'),
              padding: const EdgeInsets.fromLTRB(22, 16, 22, 22),
              child: _buildActiveSection(),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActiveSection() => switch (activeTab) {
    SettingsTab.general => GeneralSettingsSection(controller: controller),
    SettingsTab.playback => PlaybackSettingsSection(controller: controller),
    SettingsTab.audioOutput => AudioOutputSettingsSection(
      controller: controller,
      callbacks: callbacks,
    ),
    SettingsTab.appearance => AppearanceLyricsSettingsSection(
      controller: controller,
    ),
    SettingsTab.sourcesScripts => SourcesScriptsSettingsSection(
      controller: controller,
      callbacks: callbacks,
    ),
    SettingsTab.downloadsCache => DownloadsCacheSettingsSection(
      controller: controller,
      callbacks: callbacks,
    ),
    SettingsTab.shortcuts => const ShortcutsOverviewSection(),
    SettingsTab.about => const AboutSettingsSection(),
  };
}
