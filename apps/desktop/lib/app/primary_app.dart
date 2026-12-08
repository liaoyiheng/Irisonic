import 'package:material_ui/material_ui.dart';

import '../core/theme/irisonic_theme.dart';
import '../features/shell/desktop_shell.dart';
import 'bootstrap.dart';

/// Root Material application for the primary desktop window.
class PrimaryApp extends StatelessWidget {
  const PrimaryApp({super.key, required this.bootstrap});

  final AppBootstrap bootstrap;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: bootstrap.themeMode,
      builder: (context, mode, _) {
        return MaterialApp(
          title: 'Irisonic',
          debugShowCheckedModeBanner: false,
          theme: IrisonicTheme.light(),
          darkTheme: IrisonicTheme.dark(),
          themeMode: mode,
          home: DesktopShell(bootstrap: bootstrap),
        );
      },
    );
  }
}
