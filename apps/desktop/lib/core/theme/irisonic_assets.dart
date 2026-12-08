/// Typed asset paths for Irisonic Desktop brand and system tray icons.
abstract final class IrisonicAssets {
  static const String brandDark256 = 'assets/brand/brand_icon_dark_256.png';
  static const String brandDark512 = 'assets/brand/brand_icon_dark_512.png';
  static const String brandLight256 = 'assets/brand/brand_icon_light_256.png';
  static const String brandLight512 = 'assets/brand/brand_icon_light_512.png';

  static const String trayDarkTaskbar = 'assets/tray/tray_dark_taskbar.ico';
  static const String trayLightTaskbar = 'assets/tray/tray_light_taskbar.ico';
  static const String trayColor = 'assets/tray/tray_color.ico';
  static const String trayDefault = 'assets/tray/irisonic.ico';

  static const String musicSdkBundle = 'assets/sdk/music-sdk-bundle.js';
  static const String userApiPreload = 'assets/sdk/user-api-preload.js';
  static const String coverFluidShader = 'assets/shaders/cover_fluid.frag';

  static String brandIcon({required bool isDark, bool large = false}) {
    if (isDark) {
      return large ? brandDark512 : brandDark256;
    }
    return large ? brandLight512 : brandLight256;
  }

  static String trayIcon({
    required bool taskbarIsLight,
    bool preferColor = false,
  }) {
    if (preferColor) return trayColor;
    return taskbarIsLight ? trayLightTaskbar : trayDarkTaskbar;
  }
}
