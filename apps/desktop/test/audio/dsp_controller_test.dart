import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/core/audio/dsp_controller.dart';
import 'package:irisonic_desktop/core/model/audio_effect_models.dart';

import 'audio_test_fakes.dart';

void main() {
  group('DspController', () {
    late FakeAudioClock clock;
    late FakeAudioPort slotA;
    late FakeAudioPort slotB;
    late DspController dsp;

    setUp(() {
      clock = FakeAudioClock();
      slotA = FakeAudioPort(name: 'A');
      slotB = FakeAudioPort(name: 'B');
      dsp = DspController(
        targets: <FakeAudioPort>[slotA, slotB],
        clock: clock,
        debounceDelay: const Duration(milliseconds: 50),
      );
    });

    tearDown(() async {
      dsp.dispose();
      await slotA.dispose();
      await slotB.dispose();
    });

    test('eq_override_off_bypasses_enabled_global', () async {
      await dsp.onFormatChanged(48000, 2);
      await dsp.updateGlobalSettings(
        const AudioEffectSettings(
          enabled: true,
          bandGainsDb: <double>[4, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        ),
      );

      // Track without override inherits enabled global.
      await dsp.setActiveTrack('track_global');
      expect(dsp.effectiveSettings.value.enabled, isTrue);
      expect(dsp.activeFilterGraph.value, contains('lavfi=['));
      expect(slotA.appliedGraphs.last, contains('equalizer=f=31'));

      // Explicit enabled:false override bypasses enabled global.
      await dsp.setTrackOverride(
        'track_bypass',
        const AudioEffectSettings(enabled: false),
      );
      await dsp.setActiveTrack('track_bypass');

      expect(dsp.settings.value.enabled, isTrue);
      expect(dsp.effectiveSettings.value.enabled, isFalse);
      expect(dsp.activeFilterGraph.value, isNull);
      expect(slotA.appliedGraphs.last, isNull);
      expect(slotB.appliedGraphs.last, isNull);

      // Clearing the override restores global EQ immediately.
      await dsp.setTrackOverride('track_bypass', null);
      expect(dsp.effectiveSettings.value.enabled, isTrue);
      expect(dsp.activeFilterGraph.value, contains('equalizer=f=31'));
    });

    test('debounces interactive drags over 50ms window', () async {
      await dsp.onFormatChanged(44100, 2);
      slotA.appliedGraphs.clear();

      final f1 = dsp.updateGlobalSettings(
        const AudioEffectSettings(
          enabled: true,
          bandGainsDb: <double>[2, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        ),
        debounce: true,
      );
      await clock.advance(const Duration(milliseconds: 20));
      final f2 = dsp.updateGlobalSettings(
        const AudioEffectSettings(
          enabled: true,
          bandGainsDb: <double>[6, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        ),
        debounce: true,
      );

      expect(slotA.appliedGraphs, isEmpty);
      await clock.advance(const Duration(milliseconds: 60));
      await Future.wait(<Future<void>>[f1, f2]);

      expect(slotA.appliedGraphs.length, 1);
      expect(slotA.appliedGraphs.single, contains('g=6.00'));
    });

    test('re-injects filter graph when sample rate or channel count changes', () async {
      await dsp.updateGlobalSettings(
        const AudioEffectSettings(
          enabled: true,
          bandGainsDb: <double>[0, 0, 0, 0, 0, 0, 0, 0, 0, 5],
        ),
      );
      await dsp.setEnhancerMode(DesktopEnhancerMode.headphones);

      // 16kHz mono: 16kHz band >= Nyquist (8kHz) skipped, crossfeed skipped (<2 ch).
      await dsp.onFormatChanged(16000, 1);
      final monoGraph = slotA.appliedGraphs.last!;
      expect(monoGraph, isNot(contains('f=16000:')));
      expect(monoGraph, isNot(contains('crossfeed')));

      // 48kHz stereo: 16kHz band active and crossfeed injected.
      await dsp.onFormatChanged(48000, 2);
      final stereoGraph = slotA.appliedGraphs.last!;
      expect(stereoGraph, contains('equalizer=f=16000:'));
      expect(stereoGraph, contains('crossfeed='));
    });
  });
}
