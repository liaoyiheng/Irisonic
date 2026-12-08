import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/core/audio/eq_graph.dart';
import 'package:irisonic_desktop/core/model/audio_effect_models.dart';

void main() {
  group('EqGraph.build', () {
    test('returns null when disabled or invalid format', () {
      expect(
        EqGraph.build(
          const AudioEffectSettings(enabled: false),
          sampleRateHz: 48000,
          channels: 2,
        ),
        isNull,
      );
      expect(
        EqGraph.build(
          const AudioEffectSettings(enabled: true),
          sampleRateHz: 0,
          channels: 2,
        ),
        isNull,
      );
      expect(
        EqGraph.build(
          const AudioEffectSettings(enabled: true),
          sampleRateHz: 48000,
          channels: 0,
        ),
        isNull,
      );
    });

    test('skips near-zero bands and bands at or above Nyquist', () {
      final settings = AudioEffectSettings(
        enabled: true,
        bandGainsDb: <double>[
          0.005, // skipped (< 0.01)
          4.0,   // 62Hz kept
          0, 0, 0, 0, 0, 0,
          6.0,   // 8000Hz >= 16000/2 -> skipped
          6.0,   // 16000Hz >= 16000/2 -> skipped
        ],
      );

      final graph = EqGraph.build(
        settings,
        sampleRateHz: 16000,
        channels: 2,
      );

      expect(graph, isNotNull);
      expect(graph, startsWith('lavfi=['));
      expect(graph, endsWith(']'));
      // Max positive gain below Nyquist is 4.0 -> headroom cut 4.0 * 0.65 = 2.60
      expect(graph, contains('volume=volume=-2.60dB'));
      expect(graph, isNot(contains('f=31:')));
      expect(graph, contains('equalizer=f=62:t=o:w=1:g=4.00'));
      expect(graph, isNot(contains('f=8000:')));
      expect(graph, isNot(contains('f=16000:')));
      expect(
        graph,
        contains('alimiter=limit=0.89125:attack=1.5:release=80:level=0'),
      );
    });

    test('applies bass, vocal, and air contours with clamping', () {
      const settings = AudioEffectSettings(
        enabled: true,
        bandGainsDb: <double>[10, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        bassBoost: 1.0,
        vocalClarity: 0.5,
        spatialWidth: 0.5,
        preampDb: 2.0,
      );

      final graph = EqGraph.build(
        settings,
        sampleRateHz: 48000,
        channels: 2,
      )!;

      // Band 0 (31Hz): 10 + 5.5 = 15.5 -> clamped to 12.00
      expect(graph, contains('equalizer=f=31:t=o:w=1:g=12.00'));
      // Headroom cut: (12.0 * 0.65) = 7.80 -> inputGain = 2.0 - 7.80 = -5.80
      expect(graph, contains('volume=volume=-5.80dB'));
    });

    test('adds stereo enhancer only when channels >= 2', () {
      const settings = AudioEffectSettings(enabled: true);

      final wideStereo = EqGraph.build(
        settings,
        sampleRateHz: 44100,
        channels: 2,
        enhancerMode: DesktopEnhancerMode.wide,
      );
      expect(wideStereo, contains('extrastereo=m=1.25:c=0'));

      final headphonesStereo = EqGraph.build(
        settings,
        sampleRateHz: 44100,
        channels: 2,
        enhancerMode: DesktopEnhancerMode.headphones,
      );
      expect(
        headphonesStereo,
        contains(
          'crossfeed=strength=0.2:range=0.5:slope=0.5:level_in=0.9:level_out=1',
        ),
      );

      final monoWide = EqGraph.build(
        settings,
        sampleRateHz: 44100,
        channels: 1,
        enhancerMode: DesktopEnhancerMode.wide,
      );
      expect(monoWide, isNot(contains('extrastereo')));
    });
  });
}
