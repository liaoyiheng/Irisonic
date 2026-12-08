import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/core/audio/audio_port.dart';
import 'package:irisonic_desktop/core/model/audio_effect_models.dart';
import 'package:irisonic_desktop/core/theme/irisonic_theme.dart';
import 'package:irisonic_desktop/features/audio_fx/audio_fx_panel.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const testDevices = <OutputDevice>[
    OutputDevice(id: 'auto', description: '系统默认', isDefault: true),
    OutputDevice(id: 'wasapi/usb', description: 'USB DAC'),
  ];

  Widget buildHarness({
    required AudioEffectSettings initialSettings,
    required ValueChanged<AudioEffectSettings> onSettingsChanged,
    bool perSong = false,
    ValueChanged<bool>? onPerSongChanged,
    String selectedDevice = 'auto',
    bool unavailable = false,
  }) {
    return MaterialApp(
      theme: IrisonicTheme.dark(),
      home: Scaffold(
        body: Center(
          child: StatefulBuilder(
            builder: (context, setState) {
              return AudioFxPanel(
                settings: initialSettings,
                onChanged: (next) {
                  onSettingsChanged(next);
                  setState(() => initialSettings = next);
                },
                perSongEnabled: perSong,
                onPerSongChanged: (v) {
                  onPerSongChanged?.call(v);
                  setState(() => perSong = v);
                },
                devices: testDevices,
                selectedDeviceId: selectedDevice,
                selectedDeviceUnavailable: unavailable,
                onSelectDevice: (_) {},
              );
            },
          ),
        ),
      ),
    );
  }

  testWidgets('dragging a fader emits clamped +/-12dB settings', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    AudioEffectSettings latest = const AudioEffectSettings(enabled: true);

    await tester.pumpWidget(
      buildHarness(
        initialSettings: latest,
        onSettingsChanged: (next) => latest = next,
      ),
    );
    await tester.pumpAndSettle();

    final fader31 = find.byKey(const ValueKey<String>('eq_fader_31'));
    expect(fader31, findsOneWidget);

    await tester.drag(fader31, const Offset(0, -300));
    await tester.pump();
    expect(latest.bandGainsDb[0], closeTo(12.0, 0.01));

    await tester.drag(fader31, const Offset(0, 400));
    await tester.pump();
    expect(latest.bandGainsDb[0], closeTo(-12.0, 0.01));
  });

  testWidgets('selecting a preset applies its gains and reset zeroes bands', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    AudioEffectSettings latest = const AudioEffectSettings(enabled: true);

    await tester.pumpWidget(
      buildHarness(
        initialSettings: latest,
        onSettingsChanged: (next) => latest = next,
      ),
    );
    await tester.pumpAndSettle();

    final cinemaPreset = BuiltInAudioPresets.findById('cinema')!;
    await tester.tap(find.text(cinemaPreset.name));
    await tester.pump();

    expect(latest.activePresetId, 'cinema');
    expect(latest.bandGainsDb, cinemaPreset.bandGainsDb);
    expect(latest.spatialWidth, cinemaPreset.spatialWidth);

    await tester.tap(find.byKey(const ValueKey<String>('audio_fx_reset_button')));
    await tester.pump();

    expect(latest.bandGainsDb, List<double>.filled(10, 0.0));
    expect(latest.bassBoost, 0.0);
    expect(latest.vocalClarity, 0.0);
    expect(latest.spatialWidth, 0.0);
  });

  testWidgets('soft limiter indicator lights up only when positive gain engages limiter', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      buildHarness(
        initialSettings: const AudioEffectSettings(enabled: true),
        onSettingsChanged: (_) {},
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('软限幅待命'), findsOneWidget);
    expect(find.text('软限幅激活'), findsNothing);

    await tester.pumpWidget(
      buildHarness(
        initialSettings: const AudioEffectSettings(
          enabled: true,
          bandGainsDb: <double>[8, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        ),
        onSettingsChanged: (_) {},
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('软限幅激活'), findsOneWidget);
  });
}
