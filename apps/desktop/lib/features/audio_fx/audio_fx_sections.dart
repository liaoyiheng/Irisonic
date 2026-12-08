import 'package:material_ui/material_ui.dart';

import '../../core/audio/audio_port.dart';
import '../../core/model/audio_effect_models.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_motion.dart';
import '../../core/theme/liquid_typography.dart';

/// Output device selector row with disconnected/unavailable indicator.
class OutputDeviceSection extends StatelessWidget {
  const OutputDeviceSection({
    super.key,
    required this.devices,
    required this.selectedDeviceId,
    required this.unavailable,
    required this.onSelectDevice,
  });

  final List<OutputDevice> devices;
  final String selectedDeviceId;
  final bool unavailable;
  final ValueChanged<String> onSelectDevice;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    final items = _buildItems(colors);
    final effectiveValue = items.any((item) => item.value == selectedDeviceId)
        ? selectedDeviceId
        : (items.isNotEmpty ? items.first.value : null);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colors.labelPrimary.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: unavailable ? const Color(0xFFFF9F0A) : colors.separator,
          width: 0.75,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.speaker_group_outlined, size: 16, color: colors.labelSecondary),
              const SizedBox(width: 8),
              Text(
                '输出设备',
                style: LiquidTypography.bodyMedium.copyWith(
                  color: colors.labelPrimary,
                ),
              ),
              if (unavailable) ...<Widget>[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFF9F0A).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '设备不可用',
                    style: LiquidTypography.micro.copyWith(
                      color: const Color(0xFFFF9F0A),
                    ),
                  ),
                ),
              ],
              const Spacer(),
              DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  key: const ValueKey<String>('audio_fx_device_dropdown'),
                  value: effectiveValue,
                  isDense: true,
                  dropdownColor: colors.elevatedSurface,
                  style: LiquidTypography.subhead.copyWith(
                    color: colors.labelPrimary,
                  ),
                  items: items,
                  onChanged: (next) {
                    if (next != null) onSelectDevice(next);
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<DropdownMenuItem<String>> _buildItems(LiquidColors colors) {
    final result = <DropdownMenuItem<String>>[
      for (final d in devices)
        DropdownMenuItem<String>(
          value: d.id,
          child: Text(
            d.isDefault ? '${d.description}（默认）' : d.description,
            overflow: TextOverflow.ellipsis,
          ),
        ),
    ];
    final hasSelected = devices.any((d) => d.id == selectedDeviceId);
    if (!hasSelected && selectedDeviceId.isNotEmpty) {
      result.insert(
        0,
        DropdownMenuItem<String>(
          value: selectedDeviceId,
          child: Text(
            '$selectedDeviceId（不可用）',
            style: TextStyle(color: colors.labelSecondary),
          ),
        ),
      );
    }
    if (result.isEmpty) {
      result.add(
        const DropdownMenuItem<String>(
          value: 'auto',
          child: Text('系统默认'),
        ),
      );
    }
    return result;
  }
}

/// Categorized preset selector grid covering built-in and custom presets.
class AudioPresetGridSection extends StatefulWidget {
  const AudioPresetGridSection({
    super.key,
    required this.activePresetId,
    required this.customPresets,
    required this.onSelectPreset,
  });

  final String activePresetId;
  final List<AudioEffectPreset> customPresets;
  final ValueChanged<AudioEffectPreset> onSelectPreset;

  @override
  State<AudioPresetGridSection> createState() => _AudioPresetGridSectionState();
}

class _AudioPresetGridSectionState extends State<AudioPresetGridSection> {
  PresetCategory _category = PresetCategory.scene;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    final presets = _filteredPresets();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(
              '音效预设',
              style: LiquidTypography.bodyMedium.copyWith(
                color: colors.labelPrimary,
              ),
            ),
            const Spacer(),
            _CategoryTabBar(
              selected: _category,
              colors: colors,
              onSelect: (cat) => setState(() => _category = cat),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (presets.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 16),
            alignment: Alignment.center,
            child: Text(
              '暂无自定义预设',
              style: LiquidTypography.caption.copyWith(
                color: colors.labelTertiary,
              ),
            ),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final preset in presets)
                _PresetTile(
                  preset: preset,
                  selected: preset.id == widget.activePresetId,
                  colors: colors,
                  onTap: () => widget.onSelectPreset(preset),
                ),
            ],
          ),
      ],
    );
  }

  List<AudioEffectPreset> _filteredPresets() {
    if (_category == PresetCategory.custom) {
      return widget.customPresets;
    }
    return BuiltInAudioPresets.all
        .where((p) => p.category == _category)
        .toList(growable: false);
  }
}

class _CategoryTabBar extends StatelessWidget {
  const _CategoryTabBar({
    required this.selected,
    required this.colors,
    required this.onSelect,
  });

  final PresetCategory selected;
  final LiquidColors colors;
  final ValueChanged<PresetCategory> onSelect;

  static const List<(PresetCategory, String)> _tabs = <(PresetCategory, String)>[
    (PresetCategory.scene, '场景氛围'),
    (PresetCategory.genre, '经典曲风'),
    (PresetCategory.custom, '我的预设'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: colors.labelPrimary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (final (cat, label) in _tabs)
            GestureDetector(
              onTap: () => onSelect(cat),
              child: AnimatedContainer(
                duration: LiquidMotion.fast,
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: selected == cat
                      ? colors.elevatedSurface
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  label,
                  style: LiquidTypography.caption.copyWith(
                    color: selected == cat
                        ? colors.labelPrimary
                        : colors.labelSecondary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PresetTile extends StatelessWidget {
  const _PresetTile({
    required this.preset,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final AudioEffectPreset preset;
  final bool selected;
  final LiquidColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: LiquidMotion.fast,
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? colors.accent.withValues(alpha: 0.18)
                : colors.labelPrimary.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? colors.accent : colors.separator,
              width: 0.75,
            ),
          ),
          child: Text(
            preset.name,
            style: LiquidTypography.caption.copyWith(
              color: selected ? colors.accent : colors.labelPrimary,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

/// Three 0–100% enhancer sliders (Bass / Vocal / Spatial) and desktop enhancer
/// mode selector (`off` / `wide` / `headphones`).
class AudioEnhancerSection extends StatelessWidget {
  const AudioEnhancerSection({
    super.key,
    required this.settings,
    required this.enhancerMode,
    required this.onChanged,
    this.onEnhancerModeChanged,
  });

  final AudioEffectSettings settings;
  final DesktopEnhancerMode enhancerMode;
  final ValueChanged<AudioEffectSettings> onChanged;
  final ValueChanged<DesktopEnhancerMode>? onEnhancerModeChanged;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.labelPrimary.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.separator, width: 0.75),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                '声音增强器',
                style: LiquidTypography.bodyMedium.copyWith(
                  color: colors.labelPrimary,
                ),
              ),
              const Spacer(),
              _EnhancerModeBar(
                mode: enhancerMode,
                colors: colors,
                onChanged: onEnhancerModeChanged,
              ),
            ],
          ),
          const SizedBox(height: 8),
          _EnhancerSliderRow(
            key: const ValueKey<String>('enhancer_bass_slider'),
            label: '低音增强 (Bass)',
            value: settings.bassBoost,
            enabled: settings.enabled,
            colors: colors,
            onChanged: (v) => onChanged(
              settings.copyWith(
                enabled: true,
                activePresetId: 'custom',
                bassBoost: v,
              ),
            ),
          ),
          _EnhancerSliderRow(
            key: const ValueKey<String>('enhancer_vocal_slider'),
            label: '人声清晰 (Vocal)',
            value: settings.vocalClarity,
            enabled: settings.enabled,
            colors: colors,
            onChanged: (v) => onChanged(
              settings.copyWith(
                enabled: true,
                activePresetId: 'custom',
                vocalClarity: v,
              ),
            ),
          ),
          _EnhancerSliderRow(
            key: const ValueKey<String>('enhancer_spatial_slider'),
            label: '空间宽度 (Spatial)',
            value: settings.spatialWidth,
            enabled: settings.enabled,
            colors: colors,
            onChanged: (v) => onChanged(
              settings.copyWith(
                enabled: true,
                activePresetId: 'custom',
                spatialWidth: v,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EnhancerModeBar extends StatelessWidget {
  const _EnhancerModeBar({
    required this.mode,
    required this.colors,
    this.onChanged,
  });

  final DesktopEnhancerMode mode;
  final LiquidColors colors;
  final ValueChanged<DesktopEnhancerMode>? onChanged;

  static const List<(DesktopEnhancerMode, String)> _modes =
      <(DesktopEnhancerMode, String)>[
        (DesktopEnhancerMode.off, '关闭'),
        (DesktopEnhancerMode.wide, '宽广'),
        (DesktopEnhancerMode.headphones, '耳机'),
      ];

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: colors.labelPrimary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (final (m, label) in _modes)
            GestureDetector(
              onTap: onChanged != null ? () => onChanged!(m) : null,
              child: AnimatedContainer(
                duration: LiquidMotion.fast,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: mode == m
                      ? colors.elevatedSurface
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  label,
                  style: LiquidTypography.micro.copyWith(
                    color: mode == m
                        ? colors.accent
                        : colors.labelSecondary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _EnhancerSliderRow extends StatelessWidget {
  const _EnhancerSliderRow({
    super.key,
    required this.label,
    required this.value,
    required this.enabled,
    required this.colors,
    required this.onChanged,
  });

  final String label;
  final double value;
  final bool enabled;
  final LiquidColors colors;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final clamped = value.clamp(0.0, 1.0);
    final pct = (clamped * 100).round();

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 124,
            child: Text(
              label,
              style: LiquidTypography.subhead.copyWith(
                color: colors.labelPrimary,
              ),
            ),
          ),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3.5,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: SliderComponentShape.noOverlay,
                activeTrackColor: enabled ? colors.accent : colors.labelTertiary,
                inactiveTrackColor: colors.separator,
                thumbColor: Colors.white,
              ),
              child: Slider(
                value: clamped,
                onChanged: onChanged,
              ),
            ),
          ),
          SizedBox(
            width: 40,
            child: Text(
              '$pct%',
              textAlign: TextAlign.end,
              style: LiquidTypography.tabular(
                LiquidTypography.caption,
              ).copyWith(color: colors.labelSecondary),
            ),
          ),
        ],
      ),
    );
  }
}
