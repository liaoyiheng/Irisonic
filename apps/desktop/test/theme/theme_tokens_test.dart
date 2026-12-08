import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/core/glass/liquid_glass_surface.dart';
import 'package:irisonic_desktop/core/shaders/cover_fluid_background.dart';
import 'package:irisonic_desktop/core/theme/irisonic_theme.dart';
import 'package:irisonic_desktop/core/theme/liquid_colors.dart';
import 'package:irisonic_desktop/core/theme/liquid_motion.dart';
import 'package:irisonic_desktop/core/theme/liquid_typography.dart';

void main() {
  test('concentricRadius computes inner radius and clamps to bounds', () {
    expect(concentricRadius(16, 4), 12.0);
    expect(concentricRadius(10, 8), 6.0);
    expect(concentricRadius(20, 2, min: 10), 18.0);
    expect(concentricRadius(16, -4), 16.0);
  });

  test('LiquidColors light and dark expose distinct tokens and lerp', () {
    expect(LiquidColors.light.isDark, isFalse);
    expect(LiquidColors.dark.isDark, isTrue);
    expect(
      LiquidColors.light.canvasBackground,
      isNot(LiquidColors.dark.canvasBackground),
    );
    expect(LiquidColors.light.accent, isNot(LiquidColors.dark.accent));
    expect(
      LiquidColors.light.labelPrimary,
      isNot(LiquidColors.dark.labelPrimary),
    );

    final copied = LiquidColors.light.copyWith(accent: const Color(0xFF123456));
    expect(copied.accent, const Color(0xFF123456));

    final mid = LiquidColors.light.lerp(LiquidColors.dark, 0.5);
    expect(mid.canvasBackground, isNot(LiquidColors.light.canvasBackground));
  });

  test('LiquidTypography.tabular adds tabular figures feature', () {
    final styled = LiquidTypography.tabular(LiquidTypography.caption);
    expect(styled.fontSize, LiquidTypography.caption.fontSize);
    expect(
      styled.fontFeatures,
      contains(const FontFeature.tabularFigures()),
    );
  });

  testWidgets('LiquidGlassSurface renders across all tiers without throwing', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: IrisonicTheme.light(),
        home: const Scaffold(
          body: Column(
            children: <Widget>[
              LiquidGlassSurface(
                tier: LiquidGlassRenderTier.full,
                child: Text('Full'),
              ),
              LiquidGlassSurface(
                tier: LiquidGlassRenderTier.balanced,
                showShadow: false,
                child: Text('Balanced'),
              ),
              LiquidGlassSurface(
                tier: LiquidGlassRenderTier.matte,
                variant: LiquidGlassVariant.clear,
                brightBackdropGuard: true,
                child: Text('Matte'),
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Full'), findsOneWidget);
    expect(find.text('Balanced'), findsOneWidget);
    expect(find.text('Matte'), findsOneWidget);
  });

  testWidgets('CoverFluidBackground renders cleanly in widget tests', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: IrisonicTheme.dark(),
        home: const SizedBox(
          width: 320,
          height: 240,
          child: CoverFluidBackground(playing: true, lyricScrim: 0.4),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byType(CoverFluidBackground), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        theme: IrisonicTheme.dark(),
        home: const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: SizedBox(
            width: 320,
            height: 240,
            child: CoverFluidBackground(playing: false),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(CoverFluidBackground), findsOneWidget);
  });
}
