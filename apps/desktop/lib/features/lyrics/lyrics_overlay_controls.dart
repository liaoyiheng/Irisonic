import 'package:material_ui/material_ui.dart';

import '../../core/glass/liquid_glass_surface.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_typography.dart';
import 'lyric_parser.dart';

/// Font size presets for desktop lyric views.
const List<(String label, double size)> lyricFontSizePresets =
    <(String, double)>[
      ('小', 18.0),
      ('标准', 22.0),
      ('大', 26.0),
      ('特大', 30.0),
    ];

/// Floating `A/文` trigger and popover for translation, romanization, and font size.
class LyricsOverlayControl extends StatelessWidget {
  const LyricsOverlayControl({
    super.key,
    required this.timeline,
    required this.isLightSurface,
    required this.isOpen,
    required this.showTranslation,
    required this.showRomanization,
    required this.fontSize,
    required this.onToggleOpen,
    required this.onToggleTranslation,
    required this.onToggleRomanization,
    required this.onSelectFontSize,
  });

  final LyricTimeline timeline;
  final bool isLightSurface;
  final bool isOpen;
  final bool showTranslation;
  final bool showRomanization;
  final double fontSize;
  final VoidCallback onToggleOpen;
  final VoidCallback onToggleTranslation;
  final VoidCallback onToggleRomanization;
  final ValueChanged<double> onSelectFontSize;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    final active =
        (timeline.hasTranslation && showTranslation) ||
        (timeline.hasRomanization && showRomanization);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (isOpen)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: LyricsOptionsPopover(
              hasTranslation: timeline.hasTranslation,
              hasRomanization: timeline.hasRomanization,
              showTranslation: showTranslation,
              showRomanization: showRomanization,
              fontSize: fontSize,
              colors: colors,
              onToggleTranslation: onToggleTranslation,
              onToggleRomanization: onToggleRomanization,
              onSelectFontSize: onSelectFontSize,
            ),
          ),
        Tooltip(
          message: '翻译与字号 (A/文)',
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: onToggleOpen,
              child: LiquidGlassSurface(
                borderRadius: BorderRadius.circular(999),
                variant: LiquidGlassVariant.clear,
                brightBackdropGuard: !isLightSurface,
                showShadow: false,
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                child: Text(
                  'A/文',
                  style: LiquidTypography.caption.copyWith(
                    color: active
                        ? colors.accent
                        : (isLightSurface ? colors.labelPrimary : Colors.white),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Popover menu for lyric font size, translation, and romanization toggles.
class LyricsOptionsPopover extends StatelessWidget {
  const LyricsOptionsPopover({
    super.key,
    required this.hasTranslation,
    required this.hasRomanization,
    required this.showTranslation,
    required this.showRomanization,
    required this.fontSize,
    required this.colors,
    required this.onToggleTranslation,
    required this.onToggleRomanization,
    required this.onSelectFontSize,
  });

  final bool hasTranslation;
  final bool hasRomanization;
  final bool showTranslation;
  final bool showRomanization;
  final double fontSize;
  final LiquidColors colors;
  final VoidCallback onToggleTranslation;
  final VoidCallback onToggleRomanization;
  final ValueChanged<double> onSelectFontSize;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 224,
      child: LiquidGlassSurface(
        borderRadius: BorderRadius.circular(14),
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              '歌词字号',
              style: LiquidTypography.caption.copyWith(
                color: colors.labelSecondary,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: <Widget>[
                for (final (label, size) in lyricFontSizePresets)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: _FontSizeChip(
                        label: label,
                        selected: (fontSize - size).abs() < 1.5,
                        colors: colors,
                        onTap: () => onSelectFontSize(size),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Divider(height: 1, color: colors.separator),
            const SizedBox(height: 6),
            _LyricOptionToggleRow(
              label: '显示翻译',
              enabled: hasTranslation,
              selected: showTranslation,
              colors: colors,
              onTap: onToggleTranslation,
            ),
            _LyricOptionToggleRow(
              label: '显示音译',
              enabled: hasRomanization,
              selected: showRomanization,
              colors: colors,
              onTap: onToggleRomanization,
            ),
          ],
        ),
      ),
    );
  }
}

class _FontSizeChip extends StatelessWidget {
  const _FontSizeChip({
    required this.label,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final LiquidColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? colors.accent.withValues(alpha: 0.22)
              : colors.labelPrimary.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? colors.accent : colors.separator,
            width: 0.75,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: LiquidTypography.caption.copyWith(
            color: selected ? colors.accent : colors.labelPrimary,
          ),
        ),
      ),
    );
  }
}

class _LyricOptionToggleRow extends StatelessWidget {
  const _LyricOptionToggleRow({
    required this.label,
    required this.enabled,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final bool enabled;
  final bool selected;
  final LiquidColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = enabled ? colors.labelPrimary : colors.labelTertiary;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                enabled ? label : '$label（暂无）',
                style: LiquidTypography.body.copyWith(color: fg),
              ),
            ),
            if (enabled && selected)
              Icon(Icons.check_rounded, size: 16, color: colors.accent),
          ],
        ),
      ),
    );
  }
}
