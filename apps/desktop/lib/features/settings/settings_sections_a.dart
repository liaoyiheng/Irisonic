import 'package:material_ui/material_ui.dart';

import '../../core/glass/liquid_buttons.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_motion.dart';
import '../../core/theme/liquid_typography.dart';
import 'settings_model.dart';

/// Grouped flat surface card used inside scrollable settings panes (no nested blur).
class SettingsGroupCard extends StatelessWidget {
  const SettingsGroupCard({super.key, this.title, required this.children});
  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = LiquidColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (title != null)
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(title!, style: LiquidTypography.caption.copyWith(color: c.labelSecondary)),
          ),
        Container(
          decoration: BoxDecoration(
            color: c.isDark ? const Color(0xFF28282C) : c.elevatedSurface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: c.separator.withValues(alpha: c.isDark ? 0.8 : 0.55),
              width: 0.75,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (int i = 0; i < children.length; i++) ...<Widget>[
                children[i],
                if (i < children.length - 1)
                  Divider(height: 1, thickness: 0.75, indent: 14, endIndent: 14, color: c.separator),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Standard settings row with title, optional subtitle, and trailing control.
class SettingsLabeledRow extends StatelessWidget {
  const SettingsLabeledRow({super.key, required this.title, this.subtitle, required this.trailing});
  final String title;
  final String? subtitle;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final c = LiquidColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: LiquidTypography.bodyMedium.copyWith(color: c.labelPrimary)),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(subtitle!, style: LiquidTypography.caption.copyWith(color: c.labelSecondary)),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          trailing,
        ],
      ),
    );
  }
}

/// Flat pill button for secondary actions inside scrollable settings panes.
class SettingsSecondaryButton extends StatelessWidget {
  const SettingsSecondaryButton({super.key, required this.label, this.icon, this.destructive = false, this.onPressed});
  final String label;
  final IconData? icon;
  final bool destructive;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = LiquidColors.of(context);
    final on = onPressed != null;
    final fg = !on ? c.labelTertiary : (destructive ? c.accent : c.labelPrimary);
    final bg = destructive
        ? c.accent.withValues(alpha: on ? 0.12 : 0.05)
        : c.labelPrimary.withValues(alpha: on ? 0.07 : 0.03);
    return MouseRegion(
      cursor: on ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: onPressed,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: destructive ? c.accent.withValues(alpha: 0.32) : c.separator, width: 0.75),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (icon != null) ...<Widget>[Icon(icon, size: 14, color: fg), const SizedBox(width: 5)],
              Text(label, style: LiquidTypography.caption.copyWith(color: fg)),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _cards(Widget a, Widget b) =>
    Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[a, const SizedBox(height: 16), b]);

Widget _card(String title, List<Widget> items) => SettingsGroupCard(title: title, children: items);

Widget _row(String title, String sub, Widget trailing) =>
    SettingsLabeledRow(title: title, subtitle: sub, trailing: trailing);

Widget _toggle(String title, String sub, bool val, String key, ValueChanged<bool> onChanged) =>
    _row(title, sub, Switch(key: ValueKey<String>(key), value: val, onChanged: onChanged));

Widget _segmented<T>(LiquidColors c, T value, List<(T, String, String)> options, ValueChanged<T> onChanged) => Container(
  padding: const EdgeInsets.all(2),
  decoration: BoxDecoration(color: c.labelPrimary.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(8)),
  child: Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      for (final (opt, label, key) in options)
        MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            key: ValueKey<String>(key),
            onTap: () => onChanged(opt),
            child: AnimatedContainer(
              duration: LiquidMotion.fast,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: opt == value ? c.elevatedSurface : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
                border: opt == value ? Border.all(color: c.separator, width: 0.5) : null,
              ),
              child: Text(
                label,
                style: LiquidTypography.caption.copyWith(
                  color: opt == value ? c.accent : c.labelSecondary,
                  fontWeight: opt == value ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
    ],
  ),
);

Widget _sliderRow(
  LiquidColors c,
  String key,
  String title,
  String valueLabel,
  double value,
  double min,
  double max,
  int divisions,
  ValueChanged<double> onChanged, {
  bool enabled = true,
}) => Padding(
  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      Row(
        children: <Widget>[
          Text(title, style: LiquidTypography.bodyMedium.copyWith(color: enabled ? c.labelPrimary : c.labelTertiary)),
          const Spacer(),
          Text(valueLabel, style: LiquidTypography.tabular(LiquidTypography.bodyMedium).copyWith(color: enabled ? c.accent : c.labelTertiary)),
        ],
      ),
      Slider(
        key: ValueKey<String>(key),
        value: value,
        min: min,
        max: max,
        divisions: divisions,
        activeColor: enabled ? c.accent : c.labelTertiary,
        onChanged: enabled ? onChanged : null,
      ),
    ],
  ),
);

Widget _choiceChip(
  LiquidColors c,
  String key,
  String label,
  bool selected,
  VoidCallback onTap, {
  Widget? leading,
  String? badge,
  double radius = 999,
}) => MouseRegion(
  cursor: SystemMouseCursors.click,
  child: GestureDetector(
    key: ValueKey<String>(key),
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: selected ? c.accent.withValues(alpha: 0.14) : c.labelPrimary.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: selected ? c.accent : c.separator, width: selected ? 1.0 : 0.75),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (leading != null) ...<Widget>[leading, const SizedBox(width: 6)],
          Text(
            label,
            style: LiquidTypography.caption.copyWith(
              color: selected ? c.accent : c.labelPrimary,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
          if (badge != null) ...<Widget>[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: (selected ? c.accent : c.labelSecondary).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(badge, style: LiquidTypography.micro.copyWith(color: selected ? c.accent : c.labelSecondary)),
            ),
          ],
        ],
      ),
    ),
  ),
);

Widget _dropdown(LiquidColors c, String key, String value, List<(String, String)> items, ValueChanged<String> onChanged) =>
    DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        key: ValueKey<String>(key),
        value: value,
        isDense: true,
        dropdownColor: c.elevatedSurface,
        style: LiquidTypography.subhead.copyWith(color: c.labelPrimary),
        items: <DropdownMenuItem<String>>[
          for (final (id, text) in items) DropdownMenuItem<String>(value: id, child: Text(text, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (next) {
          if (next != null) onChanged(next);
        },
      ),
    );

/// Tab 1: General application preferences.
class GeneralSettingsSection extends StatelessWidget {
  const GeneralSettingsSection({super.key, required this.controller});
  final SettingsController controller;

  @override
  Widget build(BuildContext context) {
    final c = LiquidColors.of(context);
    final s = controller.settings;
    final src = MusicSources.online.contains(s.defaultSource) ? s.defaultSource : MusicSources.wy;
    return _cards(
      _card('外观与音源', <Widget>[
        _row(
          '主题模式',
          '跟随 Windows 系统浅深色或手动指定',
          _segmented<ThemeMode>(
            c,
            s.themeMode,
            const <(ThemeMode, String, String)>[
              (ThemeMode.system, '跟随系统', 'settings_theme_system'),
              (ThemeMode.light, '浅色', 'settings_theme_light'),
              (ThemeMode.dark, '深色', 'settings_theme_dark'),
            ],
            controller.setThemeMode,
          ),
        ),
        _row(
          '默认音乐音源',
          '主页推荐与快速搜索的初始平台',
          _dropdown(
            c,
            'settings_default_source_dropdown',
            src,
            <(String, String)>[for (final id in MusicSources.online) (id, MusicSources.displayName(id))],
            controller.setDefaultSource,
          ),
        ),
      ]),
      _card('窗口与系统托盘', <Widget>[
        _toggle('关闭主窗口时最小化到系统托盘', '保持后台播放与 SMTC 媒体控制不中断', s.closeToTray, 'settings_close_to_tray_switch', controller.setCloseToTray),
        _toggle('启动时自动最小化到托盘', '静默驻留任务栏托盘，按需唤醒主窗口', s.launchMinimized, 'settings_launch_minimized_switch', controller.setLaunchMinimized),
      ]),
    );
  }
}

/// Tab 2: Playback quality and crossfade transition settings.
class PlaybackSettingsSection extends StatelessWidget {
  const PlaybackSettingsSection({super.key, required this.controller});
  final SettingsController controller;

  @override
  Widget build(BuildContext context) {
    final c = LiquidColors.of(context);
    final s = controller.settings;
    final crossfadeOn = s.transitionMode == SongTransitionMode.crossfade;
    return _cards(
      _card('流媒体音质与解析', <Widget>[
        Padding(
          padding: const EdgeInsets.all(14),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final q in AudioQuality.values)
                _choiceChip(c, 'settings_quality_${q.name}', q.label, q == s.preferredQuality, () => controller.setPreferredQuality(q), badge: q.badge, radius: 10),
            ],
          ),
        ),
        _toggle('主音源不可用时自动跨源回退', '版权受限或解析超时时自动尝试其他可用音源', s.autoFallbackSource, 'settings_auto_fallback_switch', controller.setAutoFallbackSource),
      ]),
      _card('切歌过渡与淡入淡出', <Widget>[
        _toggle(
          '启用双槽平滑淡入淡出 (Crossfade)',
          '相邻曲目以等功率曲线自然衔接',
          crossfadeOn,
          'settings_crossfade_switch',
          (on) => controller.setTransitionMode(on ? SongTransitionMode.crossfade : SongTransitionMode.off),
        ),
        _sliderRow(c, 'settings_crossfade_slider', '淡入淡出时长', '${s.crossfadeSeconds} 秒', s.crossfadeSeconds.toDouble(), DesktopSettings.minCrossfadeSeconds.toDouble(), DesktopSettings.maxCrossfadeSeconds.toDouble(), DesktopSettings.maxCrossfadeSeconds - DesktopSettings.minCrossfadeSeconds, (v) => controller.setCrossfadeSeconds(v.round()), enabled: crossfadeOn),
        _toggle('同专辑连续曲目直切 (Gapless 旁路)', '连贯专辑或现场录音曲目自动跳过淡入淡出', s.sequentialAlbumBypass, 'settings_album_bypass_switch', controller.setSequentialAlbumBypass),
      ]),
    );
  }
}

/// Tab 3: Audio output device, WASAPI exclusive mode, and EQ quick entry.
class AudioOutputSettingsSection extends StatelessWidget {
  const AudioOutputSettingsSection({super.key, required this.controller, required this.callbacks});
  final SettingsController controller;
  final SettingsActionCallbacks callbacks;

  @override
  Widget build(BuildContext context) {
    final c = LiquidColors.of(context);
    final s = controller.settings;
    final devices = s.availableOutputDevices.isEmpty ? DesktopSettings.defaultOutputDevices : s.availableOutputDevices;
    final selectedId = devices.any((d) => d.id == s.selectedOutputDeviceId) ? s.selectedOutputDeviceId : devices.first.id;
    return _cards(
      _card('音频输出路由', <Widget>[
        _row(
          '输出设备',
          '通过 libmpv WASAPI 输出至指定扬声器或 DAC',
          _dropdown(
            c,
            'settings_output_device_dropdown',
            selectedId,
            <(String, String)>[for (final d in devices) (d.id, d.isDefault ? '${d.description}（默认）' : d.description)],
            controller.setSelectedOutputDeviceId,
          ),
        ),
        _toggle('WASAPI 独占模式', '独占模式直通声卡硬件，启用后将自动旁路双槽淡入淡出 (Crossfade)', s.exclusiveWasapi, 'settings_wasapi_switch', controller.setExclusiveWasapi),
      ]),
      _card('响度与图形均衡器', <Widget>[
        _toggle('响度均衡 (音量标准化)', '平滑不同曲目与音源之间的音量落差', s.normalizeVolume, 'settings_normalize_switch', controller.setNormalizeVolume),
        _toggle('启用 10 段图形均衡器', '含 22 组内置场景预设与每首歌独立记忆 (Per-Song EQ)', s.eqEnabled, 'settings_eq_enabled_switch', controller.setEqEnabled),
        _row(
          '均衡器与音效面板',
          '快捷调出 31Hz–16kHz 曲线推子与空间增强 (Ctrl+Alt+E)',
          LiquidCapsuleButton(
            key: const ValueKey<String>('settings_open_audio_fx_button'),
            filledAccent: true,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            onPressed: callbacks.onOpenAudioFx,
            child: const Text('打开音效浮层'),
          ),
        ),
      ]),
    );
  }
}

/// Tab 4: Liquid Glass optical tier, motion, and desktop lyrics appearance.
class AppearanceLyricsSettingsSection extends StatelessWidget {
  const AppearanceLyricsSettingsSection({super.key, required this.controller});
  final SettingsController controller;

  @override
  Widget build(BuildContext context) {
    final c = LiquidColors.of(context);
    final s = controller.settings;
    return _cards(
      _card('Liquid Glass 光学渲染档位', <Widget>[
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: <Widget>[
              for (final tier in LiquidGlassTier.values) ...<Widget>[
                Expanded(child: _tierCard(tier, s.glassTier == tier, c)),
                if (tier != LiquidGlassTier.values.last) const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        _toggle('减弱动态效果 (Reduced Motion)', '缩短弹簧转场并降低流体背景帧率', s.reducedMotion, 'settings_reduced_motion_switch', controller.setReducedMotion),
      ]),
      _card('桌面悬浮歌词', <Widget>[
        _sliderRow(c, 'settings_lyrics_font_slider', '歌词字号', '${s.desktopLyricsFontSize.round()} sp', s.desktopLyricsFontSize, DesktopSettings.minLyricsFontSize, DesktopSettings.maxLyricsFontSize, 28, controller.setDesktopLyricsFontSize),
        _toggle('双行歌词与翻译显示', '同时展示当前主句与翻译/下一句预告', s.desktopLyricsDualLine, 'settings_lyrics_dual_line_switch', controller.setDesktopLyricsDualLine),
        Padding(padding: const EdgeInsets.all(14), child: _colorPresets(s.desktopLyricsColorPreset, c)),
      ]),
    );
  }

  Widget _tierCard(LiquidGlassTier tier, bool selected, LiquidColors c) => MouseRegion(
    cursor: SystemMouseCursors.click,
    child: GestureDetector(
      key: ValueKey<String>('settings_glass_tier_${tier.name}'),
      onTap: () => controller.setGlassTier(tier),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: selected ? c.accent.withValues(alpha: 0.14) : c.labelPrimary.withValues(alpha: 0.03),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: selected ? c.accent : c.separator, width: selected ? 1.2 : 0.75),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(tier.label, style: LiquidTypography.bodyMedium.copyWith(color: selected ? c.accent : c.labelPrimary)),
            const SizedBox(height: 4),
            Text(tier.subtitle, style: LiquidTypography.micro.copyWith(color: c.labelSecondary, height: 1.35), maxLines: 3, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    ),
  );

  Widget _colorPresets(DesktopLyricsColorPreset selected, LiquidColors c) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      Text('歌词配色预设', style: LiquidTypography.bodyMedium.copyWith(color: c.labelPrimary)),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          for (final p in DesktopLyricsColorPreset.values)
            _choiceChip(
              c,
              'settings_lyrics_color_${p.name}',
              p.label,
              p == selected,
              () => controller.setDesktopLyricsColorPreset(p),
              leading: Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(color: p.swatchColor, shape: BoxShape.circle, border: Border.all(color: c.separator, width: 0.75)),
              ),
            ),
        ],
      ),
    ],
  );
}
