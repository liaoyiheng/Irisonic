import 'package:material_ui/material_ui.dart';

import '../theme/liquid_colors.dart';
import '../theme/liquid_motion.dart';
import '../theme/liquid_typography.dart';
import 'liquid_glass_surface.dart';

/// Circular desktop icon button with hover highlight and 1.04x press scale.
class LiquidIconButton extends StatefulWidget {
  const LiquidIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.active = false,
    this.size = 32,
    this.iconSize = 18,
    this.variant = LiquidGlassVariant.regular,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool active;
  final double size;
  final double iconSize;
  final LiquidGlassVariant variant;

  @override
  State<LiquidIconButton> createState() => _LiquidIconButtonState();
}

class _LiquidIconButtonState extends State<LiquidIconButton> {
  bool _hovered = false;
  bool _pressed = false;

  bool get _enabled => widget.onPressed != null;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    final iconColor = _resolveIconColor(colors);
    final bgColor = _resolveBackground(colors);
    final scale = (_enabled && _pressed) ? 1.04 : 1.0;

    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: _enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => _setHovered(true),
        onExit: (_) => _setHovered(false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: _enabled ? (_) => _setPressed(true) : null,
          onTapUp: _enabled ? (_) => _setPressed(false) : null,
          onTapCancel: _enabled ? () => _setPressed(false) : null,
          onTap: widget.onPressed,
          child: AnimatedScale(
            scale: scale,
            duration: LiquidMotion.fast,
            curve: Curves.easeOutCubic,
            child: AnimatedContainer(
              duration: LiquidMotion.fast,
              width: widget.size,
              height: widget.size,
              decoration: BoxDecoration(
                color: bgColor,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(widget.icon, size: widget.iconSize, color: iconColor),
            ),
          ),
        ),
      ),
    );
  }

  Color _resolveIconColor(LiquidColors colors) {
    if (!_enabled) return colors.labelTertiary;
    if (widget.active) return colors.accent;
    return colors.labelPrimary;
  }

  Color _resolveBackground(LiquidColors colors) {
    if (!_enabled) return Colors.transparent;
    if (widget.active) {
      return colors.accent.withValues(alpha: _hovered ? 0.20 : 0.14);
    }
    if (!_hovered && !_pressed) return Colors.transparent;
    if (widget.variant == LiquidGlassVariant.clear) {
      return colors.glassTintClear;
    }
    final alpha = _pressed ? 0.14 : 0.08;
    return colors.labelPrimary.withValues(alpha: alpha);
  }

  void _setHovered(bool value) {
    if (_hovered == value) return;
    setState(() => _hovered = value);
  }

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }
}

/// Pill-shaped capsule button supporting accent-filled or Liquid Glass modes.
class LiquidCapsuleButton extends StatefulWidget {
  const LiquidCapsuleButton({
    super.key,
    required this.child,
    this.onPressed,
    this.filledAccent = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
  });

  final Widget child;
  final VoidCallback? onPressed;
  final bool filledAccent;
  final EdgeInsetsGeometry padding;

  @override
  State<LiquidCapsuleButton> createState() => _LiquidCapsuleButtonState();
}

class _LiquidCapsuleButtonState extends State<LiquidCapsuleButton> {
  static const BorderRadius _pillRadius = BorderRadius.all(Radius.circular(999));

  bool _hovered = false;
  bool _pressed = false;

  bool get _enabled => widget.onPressed != null;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    final scale = (_enabled && _pressed) ? 0.98 : 1.0;

    return MouseRegion(
      cursor: _enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => _setHovered(true),
      onExit: (_) => _setHovered(false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: _enabled ? (_) => _setPressed(true) : null,
        onTapUp: _enabled ? (_) => _setPressed(false) : null,
        onTapCancel: _enabled ? () => _setPressed(false) : null,
        onTap: widget.onPressed,
        child: AnimatedScale(
          scale: scale,
          duration: LiquidMotion.fast,
          curve: Curves.easeOutCubic,
          child: widget.filledAccent
              ? _buildAccentCapsule(colors)
              : _buildGlassCapsule(colors),
        ),
      ),
    );
  }

  Widget _buildAccentCapsule(LiquidColors colors) {
    final bgColor = _enabled
        ? colors.accent.withValues(alpha: _hovered ? 0.90 : 1.0)
        : colors.accent.withValues(alpha: 0.45);
    return DecoratedBox(
      decoration: BoxDecoration(color: bgColor, borderRadius: _pillRadius),
      child: Padding(
        padding: widget.padding,
        child: DefaultTextStyle.merge(
          style: LiquidTypography.bodyMedium.copyWith(color: Colors.white),
          child: IconTheme.merge(
            data: const IconThemeData(color: Colors.white, size: 16),
            child: widget.child,
          ),
        ),
      ),
    );
  }

  Widget _buildGlassCapsule(LiquidColors colors) {
    final textColor = _enabled ? colors.labelPrimary : colors.labelTertiary;
    final hoverOverlay = (_enabled && _hovered)
        ? colors.labelPrimary.withValues(alpha: 0.06)
        : Colors.transparent;

    return LiquidGlassSurface(
      tier: LiquidGlassRenderTier.matte,
      borderRadius: _pillRadius,
      showShadow: false,
      child: DecoratedBox(
        decoration: BoxDecoration(color: hoverOverlay, borderRadius: _pillRadius),
        child: Padding(
          padding: widget.padding,
          child: DefaultTextStyle.merge(
            style: LiquidTypography.bodyMedium.copyWith(color: textColor),
            child: IconTheme.merge(
              data: IconThemeData(color: textColor, size: 16),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }

  void _setHovered(bool value) {
    if (_hovered == value) return;
    setState(() => _hovered = value);
  }

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }
}
