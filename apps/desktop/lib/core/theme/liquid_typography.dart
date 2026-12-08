import 'package:material_ui/material_ui.dart';

/// Desktop typography tokens with macOS-to-Windows font fallback chain.
abstract final class LiquidTypography {
  static const String primaryFontFamily = 'SF Pro Display';

  static const List<String> fontFallback = <String>[
    'SF Pro Display',
    'SF Pro Text',
    'Segoe UI Variable Display',
    'PingFang SC',
    'Microsoft YaHei UI',
  ];

  static const TextStyle displayHero = TextStyle(
    fontFamily: primaryFontFamily,
    fontFamilyFallback: fontFallback,
    fontSize: 32,
    fontWeight: FontWeight.w700,
    height: 1.20,
  );

  static const TextStyle lyricDesktop = TextStyle(
    fontFamily: primaryFontFamily,
    fontFamilyFallback: fontFallback,
    fontSize: 30,
    fontWeight: FontWeight.w800,
    height: 1.22,
    letterSpacing: -0.5,
  );

  static const TextStyle lyricDocked = TextStyle(
    fontFamily: primaryFontFamily,
    fontFamilyFallback: fontFallback,
    fontSize: 22,
    fontWeight: FontWeight.w700,
    height: 1.24,
  );

  static const TextStyle sectionTitle = TextStyle(
    fontFamily: primaryFontFamily,
    fontFamilyFallback: fontFallback,
    fontSize: 20,
    fontWeight: FontWeight.w700,
    height: 1.25,
  );

  static const TextStyle trackHeadline = TextStyle(
    fontFamily: primaryFontFamily,
    fontFamilyFallback: fontFallback,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    height: 1.30,
  );

  static const TextStyle body = TextStyle(
    fontFamily: primaryFontFamily,
    fontFamilyFallback: fontFallback,
    fontSize: 13.5,
    fontWeight: FontWeight.w400,
    height: 1.35,
  );

  static const TextStyle bodyMedium = TextStyle(
    fontFamily: primaryFontFamily,
    fontFamilyFallback: fontFallback,
    fontSize: 13.5,
    fontWeight: FontWeight.w500,
    height: 1.35,
  );

  static const TextStyle subhead = TextStyle(
    fontFamily: primaryFontFamily,
    fontFamilyFallback: fontFallback,
    fontSize: 12.5,
    fontWeight: FontWeight.w400,
    height: 1.35,
  );

  static const TextStyle caption = TextStyle(
    fontFamily: primaryFontFamily,
    fontFamilyFallback: fontFallback,
    fontSize: 11.5,
    fontWeight: FontWeight.w500,
    height: 1.30,
  );

  static const TextStyle micro = TextStyle(
    fontFamily: primaryFontFamily,
    fontFamilyFallback: fontFallback,
    fontSize: 10,
    fontWeight: FontWeight.w600,
    height: 1.20,
  );

  /// Returns [style] with [FontFeature.tabularFigures] enabled for aligned metrics.
  static TextStyle tabular(TextStyle style) {
    final existing = style.fontFeatures;
    if (existing == null || existing.isEmpty) {
      return style.copyWith(
        fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
      );
    }
    if (existing.contains(const FontFeature.tabularFigures())) {
      return style;
    }
    return style.copyWith(
      fontFeatures: <FontFeature>[
        ...existing,
        const FontFeature.tabularFigures(),
      ],
    );
  }
}
