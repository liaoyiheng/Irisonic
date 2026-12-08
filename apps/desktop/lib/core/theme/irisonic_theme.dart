import 'package:material_ui/material_ui.dart';

import 'liquid_colors.dart';
import 'liquid_typography.dart';

/// Material theme factory wiring [LiquidColors] and desktop typography tokens.
abstract final class IrisonicTheme {
  /// Builds the light desktop [ThemeData].
  static ThemeData light() => _build(LiquidColors.light);

  /// Builds the dark desktop [ThemeData].
  static ThemeData dark() => _build(LiquidColors.dark);

  static ThemeData _build(LiquidColors colors) {
    final brightness = colors.isDark ? Brightness.dark : Brightness.light;
    final colorScheme =
        (colors.isDark ? const ColorScheme.dark() : const ColorScheme.light())
            .copyWith(
              primary: colors.accent,
              onPrimary: Colors.white,
              secondary: colors.accent,
              onSecondary: Colors.white,
              surface: colors.canvasBackground,
              onSurface: colors.labelPrimary,
              outline: colors.separator,
            );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colors.canvasBackground,
      dividerColor: colors.separator,
      fontFamily: LiquidTypography.primaryFontFamily,
      fontFamilyFallback: LiquidTypography.fontFallback,
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll<double>(5.0),
        radius: const Radius.circular(3.0),
        interactive: true,
        thumbColor: WidgetStateProperty.resolveWith<Color?>((states) {
          final hovered = states.contains(WidgetState.hovered);
          final dragged = states.contains(WidgetState.dragged);
          final alpha = (hovered || dragged) ? 0.42 : 0.22;
          return colors.labelPrimary.withValues(alpha: alpha);
        }),
      ),
      extensions: <ThemeExtension<dynamic>>[colors],
    );
  }
}
