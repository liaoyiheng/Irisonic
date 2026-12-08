import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../theme/liquid_colors.dart';

/// Optical material density for Liquid Glass surfaces.
enum LiquidGlassVariant { regular, clear }

/// Rendering quality tier for Liquid Glass surfaces.
enum LiquidGlassRenderTier { full, balanced, matte }

/// Propagates the user's selected [LiquidGlassRenderTier] down the widget tree.
class LiquidGlassTierScope extends InheritedWidget {
  const LiquidGlassTierScope({
    super.key,
    required this.tier,
    required super.child,
  });

  final LiquidGlassRenderTier tier;

  static LiquidGlassRenderTier? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LiquidGlassTierScope>()?.tier;

  static LiquidGlassRenderTier of(BuildContext context) =>
      maybeOf(context) ?? LiquidGlassRenderTier.full;

  @override
  bool updateShouldNotify(LiquidGlassTierScope oldWidget) =>
      tier != oldWidget.tier;
}

/// Frosted Liquid Glass container with Fresnel rim highlight and tier fallback.
class LiquidGlassSurface extends StatelessWidget {
  const LiquidGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(16)),
    this.variant = LiquidGlassVariant.regular,
    this.tier,
    this.padding,
    this.showShadow = true,
    this.brightBackdropGuard = false,
  });

  /// Automatically disables live CPU-bound [BackdropFilter] readback passes on
  /// software/WARP/RDP sessions while preserving optical frosted gradients and
  /// Fresnel rim highlights for smooth 60fps desktop animations.
  static bool softwareRendererDetected = false;

  final Widget child;
  final BorderRadius borderRadius;
  final LiquidGlassVariant variant;
  final LiquidGlassRenderTier? tier;
  final EdgeInsetsGeometry? padding;
  final bool showShadow;
  final bool brightBackdropGuard;

  static const Color _brightGuardColor = Color(0x59000000);

  @override
  Widget build(BuildContext context) {
    final requestedTier = tier ?? LiquidGlassTierScope.of(context);
    final useLiveBlur =
        !softwareRendererDetected &&
        requestedTier != LiquidGlassRenderTier.matte;
    final effectiveTier = useLiveBlur
        ? requestedTier
        : LiquidGlassRenderTier.matte;
    final colors = LiquidColors.of(context);
    final content = _buildSurfaceBody(colors, effectiveTier);
    final clipped = ClipRRect(
      borderRadius: borderRadius,
      child: useLiveBlur
          ? RepaintBoundary(
              child: BackdropFilter(
                filter: _buildBackdropFilter(effectiveTier),
                child: content,
              ),
            )
          : content,
    );

    if (!showShadow) return clipped;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: colors.glassShadow.withValues(
              alpha: useLiveBlur ? colors.glassShadow.a : (colors.isDark ? 0.28 : 0.10),
            ),
            blurRadius: useLiveBlur ? 22 : 14,
            offset: Offset(0, useLiveBlur ? 8 : 5),
          ),
        ],
      ),
      child: clipped,
    );
  }

  ImageFilter _buildBackdropFilter(LiquidGlassRenderTier effectiveTier) {
    final sigma = effectiveTier == LiquidGlassRenderTier.balanced ? 10.0 : 16.0;
    return ImageFilter.blur(sigmaX: sigma, sigmaY: sigma);
  }

  BoxDecoration _resolveSurfaceDecoration(
    LiquidColors colors,
    LiquidGlassRenderTier effectiveTier,
  ) {
    if (effectiveTier == LiquidGlassRenderTier.matte) {
      final top = colors.isDark
          ? const Color(0xF52C2C30)
          : const Color(0xFAFFFFFF);
      final bottom = colors.isDark
          ? const Color(0xF2222226)
          : const Color(0xF7F5F6F9);
      return BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[top, bottom],
        ),
        borderRadius: borderRadius,
      );
    }
    final baseTint = variant == LiquidGlassVariant.clear
        ? colors.glassTintClear
        : colors.glassTintRegular;
    final tint = (variant == LiquidGlassVariant.clear && brightBackdropGuard)
        ? Color.alphaBlend(_brightGuardColor, baseTint)
        : baseTint;
    return BoxDecoration(color: tint, borderRadius: borderRadius);
  }

  Widget _buildSurfaceBody(
    LiquidColors colors,
    LiquidGlassRenderTier effectiveTier,
  ) {
    final padded = padding != null
        ? Padding(padding: padding!, child: child)
        : child;
    return DecoratedBox(
      decoration: _resolveSurfaceDecoration(colors, effectiveTier),
      child: CustomPaint(
        foregroundPainter: _FresnelRimPainter(
          borderRadius: borderRadius,
          topColor: effectiveTier == LiquidGlassRenderTier.matte
              ? (colors.isDark
                    ? colors.glassRimTop
                    : colors.separator.withValues(alpha: 0.45))
              : colors.glassRimTop,
          bottomColor: effectiveTier == LiquidGlassRenderTier.matte
              ? colors.separator.withValues(alpha: 0.35)
              : colors.glassRimBottom,
        ),
        child: padded,
      ),
    );
  }
}

class _FresnelRimPainter extends CustomPainter {
  const _FresnelRimPainter({
    required this.borderRadius,
    required this.topColor,
    required this.bottomColor,
  });

  final BorderRadius borderRadius;
  final Color topColor;
  final Color bottomColor;

  static const double _strokeWidth = 0.75;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final rrect = borderRadius.toRRect(rect).deflate(_strokeWidth * 0.5);
    final shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: <Color>[topColor, bottomColor],
    ).createShader(rect);

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _strokeWidth
      ..shader = shader;

    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant _FresnelRimPainter oldDelegate) {
    return borderRadius != oldDelegate.borderRadius ||
        topColor != oldDelegate.topColor ||
        bottomColor != oldDelegate.bottomColor;
  }
}
