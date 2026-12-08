import 'dart:async';
import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter_acrylic/flutter_acrylic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'app/bootstrap.dart';
import 'app/desktop_runtime_assembly.dart';
import 'app/primary_app.dart';
import 'app/secondary_app.dart';
import 'core/a11y/guarded_semantics_binding.dart';
import 'core/system/win32_window_ffi.dart';
import 'core/window/window_ipc_hub.dart';
import 'features/mini_player/floating_window_models.dart';

Future<void> main(List<String> args) async {
  IrisonicWidgetsBinding.ensureInitialized();
  final launch = await _resolveLaunchConfig(args);

  if (launch.role == WindowRole.primary) {
    await _launchPrimary();
  } else {
    await _launchSecondary(launch);
  }
}

Future<WindowLaunchConfig> _resolveLaunchConfig(List<String> args) async {
  String? windowArguments;
  if (Platform.isWindows) {
    try {
      final controller = await WindowController.fromCurrentEngine();
      windowArguments = controller.arguments;
    } catch (error) {
      debugPrint('WindowController lookup skipped: ${error.runtimeType}');
    }
  }
  return parseWindowLaunchConfig(windowArguments: windowArguments, args: args);
}

Future<void> _launchPrimary() async {
  SingleInstanceMutex? mutex;
  if (Platform.isWindows) {
    mutex = SingleInstanceMutex.acquire();
    if (!mutex.isPrimary) {
      Win32WindowFfi.focusExistingPrimary();
      exit(0);
    }
    await _configurePrimaryWindow();
  }

  final bootstrap = await AppBootstrap.start(
    WindowRole.primary,
    primaryPortsFactory: () => DesktopRuntimeAssembly.openPrimary(
      singleInstanceMutex: mutex,
    ),
  );
  runApp(PrimaryApp(bootstrap: bootstrap));
}

Future<void> _launchSecondary(WindowLaunchConfig launch) async {
  SecondaryWindowIpcClient? ipcClient;
  if (Platform.isWindows) {
    await _configureSecondaryWindow(launch.role);
    final primaryId = launch.primaryWindowId;
    if (primaryId != null && primaryId.isNotEmpty) {
      try {
        final transport = await DesktopMultiWindowTransport.fromCurrentEngine();
        final client = SecondaryWindowIpcClient(
          transport: transport,
          primaryWindowId: primaryId,
          role: launch.role,
        );
        await client.connect();
        ipcClient = client;
      } catch (error) {
        debugPrint('Secondary IPC connect failed: ${error.runtimeType}');
      }
    }
  }

  final bootstrap = await AppBootstrap.start(
    launch.role,
    primaryWindowId: launch.primaryWindowId,
  );
  runApp(SecondaryApp(bootstrap: bootstrap, ipcClient: ipcClient));
}

Future<void> _configurePrimaryWindow() async {
  await windowManager.ensureInitialized();
  const options = WindowOptions(
    title: 'Irisonic',
    size: Size(1280, 800),
    minimumSize: Size(900, 600),
    center: true,
    backgroundColor: Color(0xFF1C1C1E),
    titleBarStyle: TitleBarStyle.hidden,
    windowButtonVisibility: false,
  );
  await windowManager.waitUntilReadyToShow(options, () async {
    await windowManager.show();
    await windowManager.focus();
  });
}

Future<void> _configureSecondaryWindow(WindowRole role) async {
  await windowManager.ensureInitialized();
  final isLyrics = role == WindowRole.desktopLyrics;
  final size = isLyrics
      ? const Size(760, 148)
      : MiniPlayerMode.expanded.targetSize;
  try {
    await Window.initialize();
    await Window.setEffect(effect: WindowEffect.transparent);
  } catch (error) {
    debugPrint('Secondary window acrylic fallback: ${error.runtimeType}');
  }
  final options = WindowOptions(
    size: size,
    center: true,
    alwaysOnTop: true,
    skipTaskbar: isLyrics,
    backgroundColor: Colors.transparent,
    titleBarStyle: TitleBarStyle.hidden,
    windowButtonVisibility: false,
  );
  await windowManager.waitUntilReadyToShow(options, () async {
    await windowManager.setAsFrameless();
    await windowManager.show();
    if (!isLyrics) await windowManager.focus();
  });
}
