import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/bootstrap.dart';
import '../../core/audio/audio_port.dart';
import '../../core/glass/liquid_buttons.dart';
import '../../core/glass/liquid_glass_surface.dart';
import '../../core/glass/scroll_edge_effect.dart';
import '../../core/model/audio_effect_models.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_motion.dart';
import '../../core/theme/liquid_typography.dart';
import '../audio_fx/audio_fx_panel.dart';
import '../common/content_page_builder.dart';
import '../common/content_route.dart';
import '../common/content_services.dart';
import '../library/library_controller.dart';
import '../library/library_page_router.dart';
import '../player/immersive_player.dart';
import '../settings/desktop_shortcuts.dart';
import '../settings/settings_dialog.dart';
import '../settings/settings_model.dart';
import 'docked_side_panel.dart';
import 'floating_playback_bar.dart';
import 'frameless_titlebar.dart';
import 'glass_sidebar.dart';
import 'shell_nav_state.dart';

/// Three-zone macOS 26 Tahoe desktop shell with collapsible sidebar, content/library
/// routing, shortcuts, immersive player, EQ panel, settings modal, and right drawer.
class DesktopShell extends StatefulWidget {
  const DesktopShell({super.key, required this.bootstrap});

  final AppBootstrap bootstrap;

  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell> {
  final ShellNavState _navState = ShellNavState();
  SettingsController? _fallbackSettings;
  AudioEffectSettings _fallbackEq = const AudioEffectSettings();
  DesktopEnhancerMode _fallbackEnhancer = DesktopEnhancerMode.off;
  bool _fallbackPerSong = false;
  int _lastNonZeroVolume = 80;

  PrimaryRuntimePorts get _ports => widget.bootstrap.primaryPorts!;
  PlaybackCommands get _playback => _ports.playback;
  SettingsController get _settingsController =>
      _ports.settingsController ?? (_fallbackSettings ??= SettingsController());

  @override
  void initState() {
    super.initState();
    _ports.settingsController?.addListener(_syncThemeFromSettings);
  }

  @override
  void dispose() {
    _ports.settingsController?.removeListener(_syncThemeFromSettings);
    _fallbackSettings?.dispose();
    _navState.dispose();
    super.dispose();
  }

  void _syncThemeFromSettings() {
    final mode = _ports.settingsController?.settings.themeMode;
    if (mode != null && widget.bootstrap.themeMode.value != mode) {
      widget.bootstrap.themeMode.value = mode;
    }
  }

  void _openSettings() {
    final c = _ports.settingsCallbacks;
    unawaited(
      showIrisonicSettingsDialog(
        context,
        controller: _settingsController,
        callbacks: SettingsActionCallbacks(
          onImportScript: c.onImportScript,
          onImportOnlineScript: c.onImportOnlineScript,
          onDeleteScript: c.onDeleteScript,
          onSelectScript: c.onSelectScript,
          onPickDownloadDir: c.onPickDownloadDir,
          onPickCacheDir: c.onPickCacheDir,
          onClearCache: c.onClearCache,
          onImportBackup: c.onImportBackup,
          onExportBackup: c.onExportBackup,
          onConnectSync: c.onConnectSync,
          onDisconnectSync: c.onDisconnectSync,
          onOpenAudioFx: () {
            Navigator.of(context).maybePop();
            _navState.toggleAudioFx();
          },
        ),
      ),
    );
  }

  void _stepSeek(int deltaMs) {
    final snap = _playback.snapshot.value;
    final maxMs = snap.durationMs > 0 ? snap.durationMs : 1 << 30;
    final target = (snap.positionMs + deltaMs).clamp(0, maxMs);
    _playback.dispatch(SeekCommand(positionMs: target));
  }

  void _stepVolume(int delta) {
    final next = (_playback.snapshot.value.volumePercent + delta).clamp(0, 100);
    if (next > 0) _lastNonZeroVolume = next;
    _playback.dispatch(SetVolumeCommand(volumePercent: next));
  }

  void _toggleMute() {
    final current = _playback.snapshot.value.volumePercent;
    if (current > 0) _lastNonZeroVolume = current;
    final next = current > 0 ? 0 : _lastNonZeroVolume;
    _playback.dispatch(SetVolumeCommand(volumePercent: next));
  }

  DesktopShortcutHandlers _buildShortcutHandlers() => DesktopShortcutHandlers(
    onTogglePlayPause: () => _playback.dispatch(const TogglePlayPauseCommand()),
    onToggleFullscreen: () =>
        _navState.setImmersivePlayerOpen(!_navState.immersivePlayerOpen),
    onToggleMiniPlayer: _ports.onToggleMiniPlayer,
    onToggleDesktopLyrics:
        _ports.onToggleDesktopLyrics ??
        () => _navState.toggleDockedPanel(DockedPanelTab.lyrics),
    onToggleAudioFx: _navState.toggleAudioFx,
    onLocateCurrentTrack: () => _navState.selectDockedTab(DockedPanelTab.queue),
    onFocusSearch: () => _navState.go(ShellDestination.search),
    onRevealInExplorer: _ports.onRevealTrackInExplorer,
    onOpenSettings: _openSettings,
    onPreviousTrack: () => _playback.dispatch(const PreviousTrackCommand()),
    onNextTrack: () => _playback.dispatch(const NextTrackCommand()),
    onSeekBackward: () => _stepSeek(-10000),
    onSeekForward: () => _stepSeek(10000),
    onVolumeUp: () => _stepVolume(5),
    onVolumeDown: () => _stepVolume(-5),
    onToggleMute: _toggleMute,
    onNavigateBack: _navState.goBack,
    onNavigateForward: _navState.goForward,
    onDismissOverlay: () {
      if (_navState.audioFxOpen) {
        _navState.closeAudioFx();
      } else if (_navState.immersivePlayerOpen) {
        _navState.setImmersivePlayerOpen(false);
      } else if (_navState.dockedTab != null) {
        _navState.closeDockedPanel();
      }
    },
  );

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    Widget content = ListenableBuilder(
      listenable: _navState,
      builder: (context, _) {
        final hasModalOverlay =
            _navState.immersivePlayerOpen || _navState.audioFxOpen;
        return Scaffold(
          backgroundColor: colors.canvasBackground,
          body: Stack(
            children: <Widget>[
              ExcludeSemantics(
                excluding: hasModalOverlay,
                child: Row(
                  children: <Widget>[
                    _AnimatedPaneSlot(
                      open: _navState.sidebarOpen,
                      width: GlassSidebar.width + 10,
                      padding: const EdgeInsets.fromLTRB(10, 10, 0, 10),
                      alignment: Alignment.centerLeft,
                      builder: (_) => GlassSidebar(
                        navState: _navState,
                        isDark: colors.isDark,
                        onToggleTheme: widget.bootstrap.toggleThemeMode,
                      ),
                    ),
                    Expanded(
                      child: _CenterViewport(
                        navState: _navState,
                        ports: _ports,
                        isDark: colors.isDark,
                        onToggleTheme: widget.bootstrap.toggleThemeMode,
                        onOpenSettings: _openSettings,
                      ),
                    ),
                    _AnimatedPaneSlot(
                      open: _navState.dockedTab != null,
                      width: DockedSidePanel.width + 10,
                      padding: const EdgeInsets.fromLTRB(0, 10, 10, 10),
                      alignment: Alignment.centerRight,
                      builder: (_) => DockedSidePanel(
                        navState: _navState,
                        playback: _playback,
                        lyricLoader: _ports.lyricLoader,
                      ),
                    ),
                  ],
                ),
              ),
              _AnimatedOverlaySlot(
                visible: _navState.immersivePlayerOpen,
                slideUp: true,
                builder: (_) => Semantics(
                  scopesRoute: true,
                  explicitChildNodes: true,
                  child: ImmersivePlayer(
                    playback: _playback,
                    loadLyric: _ports.lyricLoader ?? (_) async => null,
                    onClose: () => _navState.setImmersivePlayerOpen(false),
                    onOpenAudioFx: _navState.toggleAudioFx,
                    onOpenMiniPlayer: _ports.onToggleMiniPlayer,
                  ),
                ),
              ),
              _AnimatedOverlaySlot(
                visible: _navState.audioFxOpen,
                slideUp: false,
                builder: (_) => _buildAudioFxOverlay(colors.isDark),
              ),
            ],
          ),
        );
      },
    );

    final libraryCtrl = _ports.libraryController;
    if (libraryCtrl != null) {
      content = LibraryScope(controller: libraryCtrl, child: content);
    }
    final contentServices = _ports.contentServices;
    if (contentServices != null) {
      content = ContentScope(
        services: contentServices,
        onNavigate: _navState.pushRoute,
        currentRoute: _navState.currentRoute,
        child: content,
      );
    }
    return ListenableBuilder(
      listenable: _settingsController,
      builder: (context, child) => LiquidGlassTierScope(
        tier: _settingsController.settings.glassTier,
        child: child!,
      ),
      child: DesktopShortcutsScope(
        handlers: _buildShortcutHandlers(),
        child: content,
      ),
    );
  }

  Widget _buildAudioFxOverlay(bool isDark) {
    final fx = _ports.audioFx;
    return Stack(
      children: <Widget>[
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _navState.closeAudioFx,
          child: ColoredBox(
            color: isDark ? const Color(0x5A000000) : const Color(0x2E000000),
          ),
        ),
        Center(
            child: fx != null
                ? ListenableBuilder(
                    listenable: Listenable.merge(<Listenable>[
                      fx.settings,
                      fx.enhancerMode,
                      fx.perSongEnabled,
                      fx.devices,
                      fx.selectedDeviceId,
                      fx.selectedDeviceUnavailable,
                    ]),
                    builder: (context, _) => AudioFxPanel(
                      settings: fx.settings.value,
                      onChanged: (next) => unawaited(fx.updateSettings(next)),
                      perSongEnabled: fx.perSongEnabled.value,
                      onPerSongChanged: (v) =>
                          unawaited(fx.setPerSongEnabled(v)),
                      devices: fx.devices.value,
                      selectedDeviceId: fx.selectedDeviceId.value,
                      selectedDeviceUnavailable:
                          fx.selectedDeviceUnavailable.value,
                      onSelectDevice: (id) => unawaited(fx.selectDevice(id)),
                      enhancerMode: fx.enhancerMode.value,
                      onEnhancerModeChanged: (m) =>
                          unawaited(fx.setEnhancerMode(m)),
                      onReset: () => unawaited(fx.resetToZero()),
                      onClose: _navState.closeAudioFx,
                    ),
                  )
                : AudioFxPanel(
                    settings: _fallbackEq,
                    onChanged: (next) => setState(() => _fallbackEq = next),
                    perSongEnabled: _fallbackPerSong,
                    onPerSongChanged: (v) =>
                        setState(() => _fallbackPerSong = v),
                    devices: DesktopSettings.defaultOutputDevices,
                    selectedDeviceId: 'auto',
                    onSelectDevice: (_) {},
                    enhancerMode: _fallbackEnhancer,
                    onEnhancerModeChanged: (m) =>
                        setState(() => _fallbackEnhancer = m),
                    onReset: () => setState(
                      () => _fallbackEq = _fallbackEq.copyWith(
                        bandGainsDb: List<double>.filled(
                          eqBandFrequenciesHz.length,
                          0.0,
                        ),
                      ),
                    ),
                    onClose: _navState.closeAudioFx,
                  ),
          ),
        ],
      );
  }
}

class _AnimatedOverlaySlot extends StatelessWidget {
  const _AnimatedOverlaySlot({
    required this.visible,
    required this.slideUp,
    required this.builder,
  });

  final bool visible;
  final bool slideUp;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: visible ? 1.0 : 0.0),
        duration: slideUp ? LiquidMotion.regular : LiquidMotion.fast,
        curve: Curves.easeOutCubic,
        builder: (context, t, _) {
          if (t <= 0.001 && !visible) return const SizedBox.shrink();
          final child = IgnorePointer(
            ignoring: !visible,
            child: ExcludeSemantics(excluding: !visible, child: builder(context)),
          );
          if (slideUp) {
            return Opacity(
              opacity: t.clamp(0.0, 1.0),
              child: FractionalTranslation(
                translation: Offset(0, (1.0 - t) * 0.06),
                child: child,
              ),
            );
          }
          return Opacity(
            opacity: t.clamp(0.0, 1.0),
            child: Transform.scale(
              scale: 0.96 + 0.04 * t,
              child: child,
            ),
          );
        },
      ),
    );
  }
}

class _AnimatedPaneSlot extends StatelessWidget {
  const _AnimatedPaneSlot({
    required this.open,
    required this.width,
    required this.padding,
    required this.alignment,
    required this.builder,
  });

  final bool open;
  final double width;
  final EdgeInsetsGeometry padding;
  final Alignment alignment;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: open ? 1.0 : 0.0),
      duration: LiquidMotion.regular,
      curve: Curves.easeOutCubic,
      builder: (context, factor, _) {
        if (factor <= 0.001 && !open) return const SizedBox.shrink();
        return SizedBox(
          width: width * factor,
          child: ClipRect(
            child: OverflowBox(
              alignment: alignment,
              minWidth: width,
              maxWidth: width,
              child: ExcludeSemantics(
                excluding: !open,
                child: Padding(padding: padding, child: builder(context)),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CenterViewport extends StatelessWidget {
  const _CenterViewport({
    required this.navState,
    required this.ports,
    required this.isDark,
    required this.onToggleTheme,
    required this.onOpenSettings,
  });

  final ShellNavState navState;
  final PrimaryRuntimePorts ports;
  final bool isDark;
  final VoidCallback onToggleTheme;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: ScrollEdgeEffect(
            topFadeHeight: 56,
            bottomFadeHeight: 96,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.018),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
              child: _buildViewportContent(),
            ),
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: FramelessTitlebar(
            navState: navState,
            isDark: isDark,
            onToggleTheme: onToggleTheme,
            onOpenSettings: onOpenSettings,
            onToggleMiniPlayer: ports.onToggleMiniPlayer,
            onToggleDesktopLyrics: ports.onToggleDesktopLyrics,
            onStartWindowDrag: ports.onRequestWindowDrag,
            onMinimize: ports.onRequestMinimize,
            onToggleMaximize: ports.onRequestToggleMaximize,
            onClose: ports.onRequestClose,
          ),
        ),
        Positioned(
          left: 20,
          right: 20,
          bottom: 16,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: FloatingPlaybackBar(
              playback: ports.playback,
              navState: navState,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildViewportContent() {
    final route = navState.currentRoute;
    Widget page;
    if (ports.contentServices != null) {
      final contentPage = buildContentPage(route);
      if (contentPage != null) {
        page = contentPage;
      } else if (route is DestinationRoute) {
        page =
            buildLibraryPage(
              route.destination,
              playback: ports.playback,
              onNavigate: navState.pushRoute,
              controller: ports.libraryController,
            ) ??
            _FallbackDestinationCanvas(
              destination: navState.current,
              navState: navState,
              playback: ports.playback,
            );
      } else {
        page = _FallbackDestinationCanvas(
          destination: navState.current,
          navState: navState,
          playback: ports.playback,
        );
      }
    } else if (route is DestinationRoute) {
      page =
          buildLibraryPage(
            route.destination,
            playback: ports.playback,
            onNavigate: navState.pushRoute,
            controller: ports.libraryController,
          ) ??
          _FallbackDestinationCanvas(
            destination: navState.current,
            navState: navState,
            playback: ports.playback,
          );
    } else {
      page = _FallbackDestinationCanvas(
        destination: navState.current,
        navState: navState,
        playback: ports.playback,
      );
    }
    return KeyedSubtree(
      key: ValueKey<Object>(route),
      child: Semantics(container: true, explicitChildNodes: true, child: page),
    );
  }
}

class _FallbackDestinationCanvas extends StatelessWidget {
  const _FallbackDestinationCanvas({
    required this.destination,
    required this.navState,
    required this.playback,
  });

  final ShellDestination destination;
  final ShellNavState navState;
  final PlaybackCommands playback;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 60, 28, 108),
      children: <Widget>[
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: colors.secondarySurface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: colors.separator, width: 0.75),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: colors.accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                ),
                alignment: Alignment.center,
                child: Icon(destination.icon, size: 28, color: colors.accent),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      destination.label,
                      style: LiquidTypography.displayHero.copyWith(
                        color: colors.labelPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      destination.subtitle,
                      style: LiquidTypography.body.copyWith(
                        color: colors.labelSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              LiquidCapsuleButton(
                filledAccent: true,
                onPressed: () =>
                    playback.dispatch(const TogglePlayPauseCommand()),
                child: const Text('试播控制'),
              ),
              const SizedBox(width: 8),
              LiquidCapsuleButton(
                onPressed: () =>
                    navState.toggleDockedPanel(DockedPanelTab.queue),
                child: const Text('查看队列'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
