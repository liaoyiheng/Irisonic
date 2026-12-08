import 'package:material_ui/material_ui.dart';

import '../../core/glass/liquid_glass_surface.dart';
import '../../core/model/music_info.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_motion.dart';
import '../../core/theme/liquid_typography.dart';

/// Capsule pill selector for switching LX Music catalog sources.
class SourceCapsuleBar extends StatelessWidget {
  const SourceCapsuleBar({
    super.key,
    required this.selectedSource,
    required this.onSelect,
    this.sources = defaultSources,
  });

  static const List<String> defaultSources = <String>[
    MusicSources.all,
    MusicSources.kw,
    MusicSources.kg,
    MusicSources.tx,
    MusicSources.wy,
    MusicSources.mg,
  ];

  final String selectedSource;
  final ValueChanged<String> onSelect;
  final List<String> sources;

  @override
  Widget build(BuildContext context) {
    return LiquidGlassSurface(
      tier: LiquidGlassRenderTier.matte,
      borderRadius: BorderRadius.circular(999),
      showShadow: false,
      padding: const EdgeInsets.all(3),
      child: Wrap(
        spacing: 2,
        runSpacing: 2,
        children: <Widget>[
          for (final source in sources)
            _SourceChip(
              source: source,
              selected: selectedSource == source,
              onTap: () => onSelect(source),
            ),
        ],
      ),
    );
  }
}

class _SourceChip extends StatefulWidget {
  const _SourceChip({
    required this.source,
    required this.selected,
    required this.onTap,
  });

  final String source;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_SourceChip> createState() => _SourceChipState();
}

class _SourceChipState extends State<_SourceChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    final bgColor = widget.selected
        ? colors.accent
        : (_hovered
              ? colors.labelPrimary.withValues(alpha: 0.08)
              : Colors.transparent);
    final textColor = widget.selected ? Colors.white : colors.labelSecondary;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: LiquidMotion.fast,
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            MusicSources.displayName(widget.source),
            style: LiquidTypography.caption.copyWith(
              color: textColor,
              fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}
