import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:irisonic_desktop/core/theme/irisonic_theme.dart';
import 'package:irisonic_desktop/features/settings/desktop_shortcuts.dart';
import 'package:irisonic_desktop/features/settings/settings_dialog.dart';
import 'package:irisonic_desktop/features/settings/settings_model.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget buildSettingsApp({
    required SettingsController controller,
    SettingsActionCallbacks callbacks = const SettingsActionCallbacks(),
    SettingsTab initialTab = SettingsTab.general,
  }) {
    return MaterialApp(
      theme: IrisonicTheme.dark(),
      home: Scaffold(
        body: Center(
          child: SettingsDialog(
            controller: controller,
            callbacks: callbacks,
            initialTab: initialTab,
          ),
        ),
      ),
    );
  }

  void setDesktopViewport(WidgetTester tester, [Size size = const Size(1200, 800)]) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> sendCombo(
    WidgetTester tester,
    LogicalKeyboardKey key, {
    bool ctrl = false,
    bool shift = false,
    bool alt = false,
  }) async {
    if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    if (alt) await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);

    await tester.sendKeyDownEvent(key);
    await tester.sendKeyUpEvent(key);

    if (alt) await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
  }

  group('SettingsDialog', () {
    testWidgets('renders 760x540 modal with 200dp rail and switches all 8 tabs', (
      tester,
    ) async {
      setDesktopViewport(tester);
      final controller = SettingsController(
        initial: const DesktopSettings(
          availableOutputDevices: <OutputDevice>[
            OutputDevice(id: 'auto', description: '系统默认', isDefault: true),
            OutputDevice(id: 'wasapi/dac', description: 'USB Hi-Fi DAC'),
          ],
          cacheSizeBytes: 128 * 1024 * 1024,
        ),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(buildSettingsApp(controller: controller));
      await tester.pumpAndSettle();

      final containerSize = tester.getSize(
        find.byKey(const ValueKey<String>('settings_dialog_container')),
      );
      expect(containerSize, const Size(760, 540));

      final railSize = tester.getSize(
        find.byKey(const ValueKey<String>('settings_nav_rail')),
      );
      expect(railSize.width, 200);

      for (final tab in SettingsTab.values) {
        final tabFinder = find.byKey(ValueKey<String>('settings_tab_${tab.name}'));
        await tester.ensureVisible(tabFinder);
        await tester.tap(tabFinder);
        await tester.pumpAndSettle();

        final paneTitle = tester.widget<Text>(
          find.byKey(const ValueKey<String>('settings_active_pane_title')),
        );
        expect(paneTitle.data, tab.label);
      }

      // On the last tab (About), verify version and engine badges.
      expect(find.text('Irisonic Desktop'), findsOneWidget);
      expect(find.text('0.1.0+1'), findsOneWidget);
      expect(find.text('Flutter 3.50'), findsOneWidget);
      expect(find.text('libmpv WASAPI'), findsOneWidget);
      expect(find.text('QuickJS-NG 0.11.0'), findsOneWidget);
      expect(find.text('SQLite 3'), findsOneWidget);

      // Verify all 14 shortcut entries render on the Shortcuts tab.
      await tester.tap(find.byKey(const ValueKey<String>('settings_tab_shortcuts')));
      await tester.pumpAndSettle();
      expect(kDesktopShortcutEntries, hasLength(14));
      expect(find.text('播放/暂停（输入框自动放行）'), findsOneWidget);
      expect(find.text('历史后退前进 / 关闭浮层与全屏'), findsOneWidget);
    });

    testWidgets('modifies themeMode, quality, crossfadeSeconds, and glassTier', (
      tester,
    ) async {
      setDesktopViewport(tester);
      final controller = SettingsController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(buildSettingsApp(controller: controller));
      await tester.pumpAndSettle();

      // Tab 1: theme mode -> dark
      await tester.tap(find.byKey(const ValueKey<String>('settings_theme_dark')));
      await tester.pumpAndSettle();
      expect(controller.settings.themeMode, ThemeMode.dark);

      // Tab 2: quality -> flac24, crossfade slider drag
      await tester.tap(find.byKey(const ValueKey<String>('settings_tab_playback')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('settings_quality_flac24')));
      await tester.pumpAndSettle();
      expect(controller.settings.preferredQuality, AudioQuality.flac24);

      final sliderFinder = find.byKey(
        const ValueKey<String>('settings_crossfade_slider'),
      );
      await tester.ensureVisible(sliderFinder);
      await tester.drag(sliderFinder, const Offset(200, 0));
      await tester.pumpAndSettle();
      expect(controller.settings.crossfadeSeconds, greaterThan(4));
      expect(controller.settings.crossfadeSeconds, lessThanOrEqualTo(12));

      // Tab 3: WASAPI exclusive note & toggle
      await tester.tap(find.byKey(const ValueKey<String>('settings_tab_audioOutput')));
      await tester.pumpAndSettle();
      expect(find.textContaining('旁路双槽淡入淡出'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('settings_wasapi_switch')));
      await tester.pumpAndSettle();
      expect(controller.settings.exclusiveWasapi, isTrue);

      // Tab 4: glass tier -> matte & lyrics color preset -> neonCyan
      await tester.tap(find.byKey(const ValueKey<String>('settings_tab_appearance')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('settings_glass_tier_matte')));
      await tester.pumpAndSettle();
      expect(controller.settings.glassTier, LiquidGlassTier.matte);

      final cyanChip = find.byKey(
        const ValueKey<String>('settings_lyrics_color_neonCyan'),
      );
      await tester.ensureVisible(cyanChip);
      await tester.tap(cyanChip);
      await tester.pumpAndSettle();
      expect(
        controller.settings.desktopLyricsColorPreset,
        DesktopLyricsColorPreset.neonCyan,
      );
    });

    testWidgets('invokes script, audioFx, backup, cache, and sync callbacks', (
      tester,
    ) async {
      setDesktopViewport(tester);
      final events = <String>[];
      final controller = SettingsController(
        initial: const DesktopSettings(
          scripts: <InstalledScriptSummary>[
            InstalledScriptSummary(
              id: 's1',
              name: 'LX Source Alpha',
              version: '2.1.0',
              author: 'Community',
            ),
            InstalledScriptSummary(
              id: 's2',
              name: 'LX Source Beta',
              version: '1.3.0',
              author: 'Dev',
            ),
          ],
          activeScriptId: 's1',
          syncServerUrl: 'http://192.168.1.20:9527',
        ),
      );
      addTearDown(controller.dispose);

      final callbacks = SettingsActionCallbacks(
        onOpenAudioFx: () => events.add('open_audio_fx'),
        onImportScript: () => events.add('import_script'),
        onSelectScript: (id) => events.add('select_script:$id'),
        onDeleteScript: (id) => events.add('delete_script:$id'),
        onPickDownloadDir: () => events.add('pick_download_dir'),
        onClearCache: () => events.add('clear_cache'),
        onImportBackup: () => events.add('import_backup'),
        onExportBackup: () => events.add('export_backup'),
        onConnectSync: (url, code) => events.add('connect_sync:$url:$code'),
        onDisconnectSync: () => events.add('disconnect_sync'),
      );

      await tester.pumpWidget(
        buildSettingsApp(
          controller: controller,
          callbacks: callbacks,
          initialTab: SettingsTab.audioOutput,
        ),
      );
      await tester.pumpAndSettle();

      // Open Audio FX button
      final openFxBtn = find.byKey(
        const ValueKey<String>('settings_open_audio_fx_button'),
      );
      await tester.ensureVisible(openFxBtn);
      await tester.tap(openFxBtn);
      await tester.pump();
      expect(events, contains('open_audio_fx'));

      // Tab 5: Scripts
      await tester.tap(find.byKey(const ValueKey<String>('settings_tab_sourcesScripts')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('settings_import_script_button')));
      await tester.tap(find.byKey(const ValueKey<String>('settings_script_item_s2')));
      await tester.tap(find.byKey(const ValueKey<String>('settings_delete_script_s1')));
      await tester.pump();
      expect(
        events,
        containsAll(<String>[
          'import_script',
          'select_script:s2',
          'delete_script:s1',
        ]),
      );
      expect(controller.settings.activeScriptId, 's2');

      // Tab 6: Downloads, Backup & Sync
      await tester.tap(find.byKey(const ValueKey<String>('settings_tab_downloadsCache')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('settings_pick_download_dir_button')));
      await tester.tap(find.byKey(const ValueKey<String>('settings_clear_cache_button')));
      await tester.tap(find.byKey(const ValueKey<String>('settings_import_backup_button')));
      await tester.tap(find.byKey(const ValueKey<String>('settings_export_backup_button')));

      final codeField = find.byKey(const ValueKey<String>('settings_sync_code_field'));
      await tester.ensureVisible(codeField);
      await tester.enterText(codeField, '884422');
      final connectBtn = find.byKey(const ValueKey<String>('settings_sync_connect_button'));
      await tester.ensureVisible(connectBtn);
      await tester.tap(connectBtn);
      await tester.pump();

      expect(
        events,
        containsAll(<String>[
          'pick_download_dir',
          'clear_cache',
          'import_backup',
          'export_backup',
          'connect_sync:http://192.168.1.20:9527:884422',
        ]),
      );

      // Simulate connected state and invoke disconnect
      controller.setSyncState(connected: true, statusText: '已连接同步服务');
      await tester.pumpAndSettle();
      final disconnectBtn = find.byKey(
        const ValueKey<String>('settings_sync_disconnect_button'),
      );
      await tester.ensureVisible(disconnectBtn);
      await tester.tap(disconnectBtn);
      await tester.pump();
      expect(events, contains('disconnect_sync'));
    });

    testWidgets('showIrisonicSettingsDialog opens modal and closes via close button', (
      tester,
    ) async {
      setDesktopViewport(tester);
      final controller = SettingsController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: IrisonicTheme.dark(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showIrisonicSettingsDialog(
                    context,
                    controller: controller,
                  ),
                  child: const Text('Open Settings'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Settings'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('settings_dialog_container')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey<String>('settings_close_button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('settings_dialog_container')),
        findsNothing,
      );
    });
  });

  group('DesktopShortcutsScope', () {
    testWidgets('dispatches all global shortcuts when no text field is focused', (
      tester,
    ) async {
      setDesktopViewport(tester);
      final fired = <String>[];

      final handlers = DesktopShortcutHandlers(
        onTogglePlayPause: () => fired.add('play_pause'),
        onToggleFullscreen: () => fired.add('fullscreen'),
        onToggleMiniPlayer: () => fired.add('mini_player'),
        onToggleDesktopLyrics: () => fired.add('desktop_lyrics'),
        onToggleAudioFx: () => fired.add('audio_fx'),
        onLocateCurrentTrack: () => fired.add('locate'),
        onFocusSearch: () => fired.add('search'),
        onShowTrackInfo: () => fired.add('track_info'),
        onRevealInExplorer: () => fired.add('reveal'),
        onOpenSettings: () => fired.add('settings'),
        onRemoveSelected: () => fired.add('remove'),
        onPreviousTrack: () => fired.add('prev'),
        onNextTrack: () => fired.add('next'),
        onSeekBackward: () => fired.add('seek_back'),
        onSeekForward: () => fired.add('seek_fwd'),
        onVolumeUp: () => fired.add('vol_up'),
        onVolumeDown: () => fired.add('vol_down'),
        onToggleMute: () => fired.add('mute'),
        onNavigateBack: () => fired.add('nav_back'),
        onNavigateForward: () => fired.add('nav_fwd'),
        onDismissOverlay: () => fired.add('esc'),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: IrisonicTheme.dark(),
          home: DesktopShortcutsScope(
            handlers: handlers,
            child: const Scaffold(body: SizedBox.expand()),
          ),
        ),
      );
      await tester.pump();

      await sendCombo(tester, LogicalKeyboardKey.space);
      await sendCombo(tester, LogicalKeyboardKey.comma, ctrl: true);
      await sendCombo(tester, LogicalKeyboardKey.keyE, ctrl: true, alt: true);
      await sendCombo(tester, LogicalKeyboardKey.keyM, ctrl: true, shift: true);
      await sendCombo(tester, LogicalKeyboardKey.keyU, ctrl: true, alt: true);
      await sendCombo(tester, LogicalKeyboardKey.arrowLeft, ctrl: true);
      await sendCombo(tester, LogicalKeyboardKey.arrowRight, ctrl: true);
      await sendCombo(tester, LogicalKeyboardKey.arrowLeft, ctrl: true, shift: true);
      await sendCombo(tester, LogicalKeyboardKey.arrowRight, ctrl: true, shift: true);
      await sendCombo(tester, LogicalKeyboardKey.arrowUp, ctrl: true);
      await sendCombo(tester, LogicalKeyboardKey.arrowDown, ctrl: true);
      await sendCombo(tester, LogicalKeyboardKey.keyM);
      await sendCombo(tester, LogicalKeyboardKey.delete);
      await sendCombo(tester, LogicalKeyboardKey.keyF, ctrl: true, shift: true);
      await sendCombo(tester, LogicalKeyboardKey.keyL, ctrl: true);
      await sendCombo(tester, LogicalKeyboardKey.keyF, ctrl: true);
      await sendCombo(tester, LogicalKeyboardKey.keyI, ctrl: true);
      await sendCombo(tester, LogicalKeyboardKey.keyR, ctrl: true, shift: true);
      await sendCombo(tester, LogicalKeyboardKey.arrowLeft, alt: true);
      await sendCombo(tester, LogicalKeyboardKey.arrowRight, alt: true);
      await sendCombo(tester, LogicalKeyboardKey.escape);

      expect(fired, <String>[
        'play_pause',
        'settings',
        'audio_fx',
        'mini_player',
        'desktop_lyrics',
        'prev',
        'next',
        'seek_back',
        'seek_fwd',
        'vol_up',
        'vol_down',
        'mute',
        'remove',
        'fullscreen',
        'locate',
        'search',
        'track_info',
        'reveal',
        'nav_back',
        'nav_fwd',
        'esc',
      ]);
    });

    testWidgets('passes Space, M, and Delete through while typing in focused TextField', (
      tester,
    ) async {
      setDesktopViewport(tester);
      final fired = <String>[];
      final textController = TextEditingController();
      addTearDown(textController.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: IrisonicTheme.dark(),
          home: DesktopShortcutsScope(
            handlers: DesktopShortcutHandlers(
              onTogglePlayPause: () => fired.add('play_pause'),
              onToggleMute: () => fired.add('mute'),
              onRemoveSelected: () => fired.add('remove'),
              onOpenSettings: () => fired.add('settings'),
              onDismissOverlay: () => fired.add('esc'),
            ),
            child: Scaffold(
              body: Center(
                child: TextField(
                  key: const ValueKey<String>('shortcut_guard_input'),
                  controller: textController,
                ),
              ),
            ),
          ),
        ),
      );

      final inputFinder = find.byKey(const ValueKey<String>('shortcut_guard_input'));
      await tester.tap(inputFinder);
      await tester.pump();

      expect(isEditableTextFocused(), isTrue);

      await sendCombo(tester, LogicalKeyboardKey.space);
      await sendCombo(tester, LogicalKeyboardKey.keyM);
      await sendCombo(tester, LogicalKeyboardKey.delete);
      expect(fired, isEmpty);

      // Modifier shortcuts and Esc still dispatch cleanly.
      await sendCombo(tester, LogicalKeyboardKey.comma, ctrl: true);
      await sendCombo(tester, LogicalKeyboardKey.escape);
      expect(fired, <String>['settings', 'esc']);
    });
  });
}
