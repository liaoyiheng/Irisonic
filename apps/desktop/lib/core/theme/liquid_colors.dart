import 'package:material_ui/material_ui.dart';

/// Semantic color tokens derived from the macOS 26 Tahoe Liquid Glass palette.
@immutable
class LiquidColors extends ThemeExtension<LiquidColors> {
  const LiquidColors({
    required this.isDark,
    required this.canvasBackground,
    required this.immersiveBackground,
    required this.secondarySurface,
    required this.tertiarySurface,
    required this.elevatedSurface,
    required this.labelPrimary,
    required this.labelSecondary,
    required this.labelTertiary,
    required this.separator,
    required this.accent,
    required this.glassTintRegular,
    required this.glassTintClear,
    required this.glassRimTop,
    required this.glassRimBottom,
    required this.glassShadow,
  });

  final bool isDark;
  final Color canvasBackground;
  final Color immersiveBackground;
  final Color secondarySurface;
  final Color tertiarySurface;
  final Color elevatedSurface;
  final Color labelPrimary;
  final Color labelSecondary;
  final Color labelTertiary;
  final Color separator;
  final Color accent;
  final Color glassTintRegular;
  final Color glassTintClear;
  final Color glassRimTop;
  final Color glassRimBottom;
  final Color glassShadow;

  /// Light mode Liquid Glass semantic palette.
  static const LiquidColors light = LiquidColors(
    isDark: false,
    canvasBackground: Color(0xFFFFFFFF),
    immersiveBackground: Color(0xFF141416),
    secondarySurface: Color(0xFFF5F5F7),
    tertiarySurface: Color(0xFFFFFFFF),
    elevatedSurface: Color(0xFFFFFFFF),
    labelPrimary: Color(0xFF000000),
    labelSecondary: Color(0x993C3C43),
    labelTertiary: Color(0x4D3C3C43),
    separator: Color(0x293C3C43),
    accent: Color(0xFFFA2D48),
    glassTintRegular: Color(0xADFFFFFF),
    glassTintClear: Color(0x2EFFFFFF),
    glassRimTop: Color(0x6BFFFFFF),
    glassRimBottom: Color(0x1AFFFFFF),
    glassShadow: Color(0x24000000),
  );

  /// Dark mode Liquid Glass semantic palette.
  static const LiquidColors dark = LiquidColors(
    isDark: true,
    canvasBackground: Color(0xFF1C1C1E),
    immersiveBackground: Color(0xFF000000),
    secondarySurface: Color(0xFF232325),
    tertiarySurface: Color(0xFF2C2C2E),
    elevatedSurface: Color(0xFF242426),
    labelPrimary: Color(0xFFFFFFFF),
    labelSecondary: Color(0x99EBEBF5),
    labelTertiary: Color(0x4DEBEBF5),
    separator: Color(0x1FFFFFFF),
    accent: Color(0xFFFF375F),
    glassTintRegular: Color(0xAD262629),
    glassTintClear: Color(0x24FFFFFF),
    glassRimTop: Color(0x38FFFFFF),
    glassRimBottom: Color(0x1AFFFFFF),
    glassShadow: Color(0x5C000000),
  );

  /// Resolves the nearest [LiquidColors] from [context], falling back by brightness.
  static LiquidColors of(BuildContext context) {
    final extension = Theme.of(context).extension<LiquidColors>();
    if (extension != null) return extension;
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }

  @override
  LiquidColors copyWith({
    bool? isDark,
    Color? canvasBackground,
    Color? immersiveBackground,
    Color? secondarySurface,
    Color? tertiarySurface,
    Color? elevatedSurface,
    Color? labelPrimary,
    Color? labelSecondary,
    Color? labelTertiary,
    Color? separator,
    Color? accent,
    Color? glassTintRegular,
    Color? glassTintClear,
    Color? glassRimTop,
    Color? glassRimBottom,
    Color? glassShadow,
  }) {
    return LiquidColors(
      isDark: isDark ?? this.isDark,
      canvasBackground: canvasBackground ?? this.canvasBackground,
      immersiveBackground: immersiveBackground ?? this.immersiveBackground,
      secondarySurface: secondarySurface ?? this.secondarySurface,
      tertiarySurface: tertiarySurface ?? this.tertiarySurface,
      elevatedSurface: elevatedSurface ?? this.elevatedSurface,
      labelPrimary: labelPrimary ?? this.labelPrimary,
      labelSecondary: labelSecondary ?? this.labelSecondary,
      labelTertiary: labelTertiary ?? this.labelTertiary,
      separator: separator ?? this.separator,
      accent: accent ?? this.accent,
      glassTintRegular: glassTintRegular ?? this.glassTintRegular,
      glassTintClear: glassTintClear ?? this.glassTintClear,
      glassRimTop: glassRimTop ?? this.glassRimTop,
      glassRimBottom: glassRimBottom ?? this.glassRimBottom,
      glassShadow: glassShadow ?? this.glassShadow,
    );
  }

  @override
  LiquidColors lerp(covariant ThemeExtension<LiquidColors>? other, double t) {
    if (other is! LiquidColors) return this;
    return LiquidColors(
      isDark: t < 0.5 ? isDark : other.isDark,
      canvasBackground:
          Color.lerp(canvasBackground, other.canvasBackground, t) ??
          canvasBackground,
      immersiveBackground:
          Color.lerp(immersiveBackground, other.immersiveBackground, t) ??
          immersiveBackground,
      secondarySurface:
          Color.lerp(secondarySurface, other.secondarySurface, t) ??
          secondarySurface,
      tertiarySurface:
          Color.lerp(tertiarySurface, other.tertiarySurface, t) ??
          tertiarySurface,
      elevatedSurface:
          Color.lerp(elevatedSurface, other.elevatedSurface, t) ??
          elevatedSurface,
      labelPrimary:
          Color.lerp(labelPrimary, other.labelPrimary, t) ?? labelPrimary,
      labelSecondary:
          Color.lerp(labelSecondary, other.labelSecondary, t) ?? labelSecondary,
      labelTertiary:
          Color.lerp(labelTertiary, other.labelTertiary, t) ?? labelTertiary,
      separator: Color.lerp(separator, other.separator, t) ?? separator,
      accent: Color.lerp(accent, other.accent, t) ?? accent,
      glassTintRegular:
          Color.lerp(glassTintRegular, other.glassTintRegular, t) ??
          glassTintRegular,
      glassTintClear:
          Color.lerp(glassTintClear, other.glassTintClear, t) ?? glassTintClear,
      glassRimTop: Color.lerp(glassRimTop, other.glassRimTop, t) ?? glassRimTop,
      glassRimBottom:
          Color.lerp(glassRimBottom, other.glassRimBottom, t) ?? glassRimBottom,
      glassShadow: Color.lerp(glassShadow, other.glassShadow, t) ?? glassShadow,
    );
  }
}
