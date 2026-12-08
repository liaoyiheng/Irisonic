import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:irisonic_desktop/app/bootstrap.dart';
import 'package:irisonic_desktop/app/desktop_runtime_assembly.dart';
import 'package:irisonic_desktop/app/primary_app.dart';
import 'package:irisonic_desktop/core/window/window_roles.dart';
import 'package:irisonic_desktop/features/audio_fx/audio_fx_panel.dart';
import 'package:irisonic_desktop/features/library/library_pins_view.dart';
import 'package:irisonic_desktop/features/settings/settings_dialog.dart';
import 'package:irisonic_desktop/features/shell/floating_playback_bar.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Windows desktop primary runtime boots SQLite + SDK + media_kit + Tahoe shell cleanly',
    (tester) async {
      final tempDir = await Directory.systemTemp.createTemp('irisonic_smoke_');
      final bootstrap = await AppBootstrap.start(
        WindowRole.primary,
        primaryPortsFactory: () => DesktopRuntimeAssembly.openPrimary(
          overrideDataDir: tempDir,
          enableSystemHost: false,
        ),
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await bootstrap.dispose();
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      expect(bootstrap.primaryPorts, isNotNull);
      expect(bootstrap.primaryPorts!.contentServices, isNotNull);
      expect(bootstrap.primaryPorts!.libraryController, isNotNull);
      expect(bootstrap.primaryPorts!.settingsController, isNotNull);
      expect(bootstrap.primaryPorts!.audioFx, isNotNull);

      await tester.pumpWidget(PrimaryApp(bootstrap: bootstrap));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(FloatingPlaybackBar), findsOneWidget);
      expect(find.text('主页'), findsAtLeastNWidgets(1));

      // Switch to Library -> 置顶
      await tester.tap(find.text('置顶'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(LibraryPinsView), findsOneWidget);

      // Open AudioFX panel backed by real DspController + OutputRouter
      await tester.tap(find.byTooltip('音效与均衡器'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(AudioFxPanel), findsOneWidget);

      await tester.tap(find.byTooltip('音效与均衡器'));
      await tester.pump(const Duration(milliseconds: 300));

      // Open Settings modal backed by real SQLite SettingsController
      await tester.tap(find.byTooltip('设置'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(SettingsDialog), findsOneWidget);
      await tester.tap(find.byTooltip('关闭设置'));
      await tester.pump(const Duration(milliseconds: 300));
    },
  );
}
