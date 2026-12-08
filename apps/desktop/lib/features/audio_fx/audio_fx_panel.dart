import 'package:material_ui/material_ui.dart';

import '../../core/audio/audio_port.dart';
import '../../core/glass/liquid_buttons.dart';
import '../../core/glass/liquid_glass_surface.dart';
import '../../core/model/audio_effect_models.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_typography.dart';
import 'audio_fx_controller.dart';
import 'audio_fx_sections.dart';
import 'eq_curve_faders.dart';

export 'audio_fx_controller.dart'
    show AudioFxController, computeEffectiveBandGains, isSoftLimiterEngaged;

/// Controlled Liquid Glass floating EQ & audio effects panel.
class AudioFxPanel extends StatelessWidget {
  const AudioFxPanel({
    super.key,
    required this.settings,
    required this.onChanged,
    required this.perSongEnabled,
    required this.onPerSongChanged,
    required this.devices,
    required this.selectedDeviceId,
    required this.onSelectDevice,
    this.selectedDeviceUnavailable = false,
    this.enhancerMode = DesktopEnhancerMode.off,
    this.onEnhancerModeChanged,
    this.onReset,
    this.onClose,
  });

  final AudioEffectSettings settings;
  final ValueChanged<AudioEffectSettings> onChanged;
  final bool perSongEnabled;
  final ValueChanged<bool> onPerSongChanged;
  final List<OutputDevice> devices;
  final String selectedDeviceId;
  final ValueChanged<String> onSelectDevice;
  final bool selectedDeviceUnavailable;
  final DesktopEnhancerMode enhancerMode;
  final ValueChanged<DesktopEnhancerMode>? onEnhancerModeChanged;
  final VoidCallback? onReset;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    final normalized = settings.normalized();
    final effectiveGains = computeEffectiveBandGains(normalized);
    final limiterEngaged = isSoftLimiterEngaged(normalized);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520, maxHeight: 680),
      child: LiquidGlassSurface(
        borderRadius: BorderRadius.circular(20),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _PanelHeader(
              enabled: normalized.enabled,
              colors: colors,
              onToggleMaster: (enabled) => _toggleMaster(normalized, enabled),
              onReset: () => _handleReset(normalized),
              onClose: onClose,
            ),
            const SizedBox(height: 10),
            _PerSongRow(
              enabled: perSongEnabled,
              colors: colors,
              onChanged: onPerSongChanged,
            ),
            const SizedBox(height: 10),
            Divider(height: 1, color: colors.separator),
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    OutputDeviceSection(
                      devices: devices,
                      selectedDeviceId: selectedDeviceId,
                      unavailable: selectedDeviceUnavailable,
                      onSelectDevice: onSelectDevice,
                    ),
                    const SizedBox(height: 14),
                    AudioPresetGridSection(
                      activePresetId: normalized.activePresetId,
                      customPresets: normalized.customPresets,
                      onSelectPreset: (preset) =>
                          onChanged(normalized.withPreset(preset)),
                    ),
                    const SizedBox(height: 14),
                    EqualizerCurveSection(
                      bandGainsDb: normalized.bandGainsDb,
                      effectiveGainsDb: effectiveGains,
                      enabled: normalized.enabled,
                      limiterEngaged: limiterEngaged,
                      onBandChanged: (band, gain) =>
                          _updateBand(normalized, band, gain),
                    ),
                    const SizedBox(height: 14),
                    AudioEnhancerSection(
                      settings: normalized,
                      enhancerMode: enhancerMode,
                      onChanged: onChanged,
                      onEnhancerModeChanged: onEnhancerModeChanged,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _toggleMaster(AudioEffectSettings current, bool enabled) {
    final nextPreset = !enabled
        ? 'off'
        : (current.activePresetId == 'off'
              ? 'custom'
              : current.activePresetId);
    onChanged(
      current.copyWith(enabled: enabled, activePresetId: nextPreset),
    );
  }

  void _handleReset(AudioEffectSettings current) {
    onChanged(
      current
          .copyWith(
            activePresetId: 'custom',
            bandGainsDb: List<double>.filled(eqBandFrequenciesHz.length, 0.0),
            bassBoost: 0.0,
            vocalClarity: 0.0,
            spatialWidth: 0.0,
            preampDb: 0.0,
          )
          .normalized(),
    );
    onReset?.call();
  }

  void _updateBand(AudioEffectSettings current, int index, double gainDb) {
    final nextBands = List<double>.of(current.bandGainsDb);
    nextBands[index] = gainDb.clamp(eqMinDb, eqMaxDb).toDouble();
    onChanged(
      current
          .copyWith(
            enabled: true,
            activePresetId: 'custom',
            bandGainsDb: nextBands,
          )
          .normalized(),
    );
  }
}

class _PanelHeader extends StatelessWidget {
  const _PanelHeader({
    required this.enabled,
    required this.colors,
    required this.onToggleMaster,
    required this.onReset,
    this.onClose,
  });

  final bool enabled;
  final LiquidColors colors;
  final ValueChanged<bool> onToggleMaster;
  final VoidCallback onReset;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Icon(Icons.equalizer_rounded, size: 20, color: colors.accent),
        const SizedBox(width: 8),
        Text(
          '均衡器与音效',
          style: LiquidTypography.sectionTitle.copyWith(
            color: colors.labelPrimary,
          ),
        ),
        const Spacer(),
        LiquidCapsuleButton(
          key: const ValueKey<String>('audio_fx_reset_button'),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          onPressed: onReset,
          child: Text(
            '归零',
            style: LiquidTypography.caption.copyWith(color: colors.labelPrimary),
          ),
        ),
        const SizedBox(width: 8),
        Switch(
          key: const ValueKey<String>('audio_fx_master_switch'),
          value: enabled,
          onChanged: onToggleMaster,
        ),
        if (onClose != null) ...<Widget>[
          const SizedBox(width: 4),
          LiquidIconButton(
            icon: Icons.close_rounded,
            tooltip: '关闭音效面板',
            size: 28,
            iconSize: 16,
            onPressed: onClose,
          ),
        ],
      ],
    );
  }
}

class _PerSongRow extends StatelessWidget {
  const _PerSongRow({
    required this.enabled,
    required this.colors,
    required this.onChanged,
  });

  final bool enabled;
  final LiquidColors colors;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            '为此歌曲记住均衡器',
            style: LiquidTypography.body.copyWith(color: colors.labelPrimary),
          ),
        ),
        Switch(
          key: const ValueKey<String>('audio_fx_per_song_switch'),
          value: enabled,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

/// Convenience adapter binding an [AudioFxController] to [AudioFxPanel].
class BoundAudioFxPanel extends StatelessWidget {
  const BoundAudioFxPanel({
    super.key,
    required this.controller,
    this.onClose,
  });

  final AudioFxController controller;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final listenable = Listenable.merge(<Listenable>[
      controller.settings,
      controller.enhancerMode,
      controller.perSongEnabled,
      controller.devices,
      controller.selectedDeviceId,
      controller.selectedDeviceUnavailable,
    ]);

    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) => AudioFxPanel(
        settings: controller.settings.value,
        onChanged: controller.updateSettings,
        perSongEnabled: controller.perSongEnabled.value,
        onPerSongChanged: controller.setPerSongEnabled,
        devices: controller.devices.value,
        selectedDeviceId: controller.selectedDeviceId.value,
        selectedDeviceUnavailable: controller.selectedDeviceUnavailable.value,
        onSelectDevice: controller.selectDevice,
        enhancerMode: controller.enhancerMode.value,
        onEnhancerModeChanged: controller.setEnhancerMode,
        onReset: controller.resetToZero,
        onClose: onClose,
      ),
    );
  }
}
