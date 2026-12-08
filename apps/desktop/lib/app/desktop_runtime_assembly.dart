import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/audio/audio_port.dart';
import '../core/audio/player_controller.dart';
import '../core/download/download_manager.dart';
import '../core/model/audio_effect_models.dart';
import '../core/model/catalog_models.dart';
import '../core/model/music_info.dart';
import '../core/sdk/desktop_sdk_wiring.dart';
import '../core/storage/app_database.dart';
import '../core/storage/dpapi_credential_store.dart';
import '../core/storage/library_repository.dart';
import '../core/sync/lx_sync_client.dart';
import '../core/system/win32_window_ffi.dart';
import '../features/common/content_services.dart';
import '../features/library/library_controller.dart';
import '../features/settings/settings_model.dart';
import 'bootstrap.dart';
import 'desktop_settings_bridge.dart';
import 'desktop_sync_adapters.dart';
import 'desktop_system_host.dart';

/// Full Wave D2–D5 primary desktop runtime assembler.
abstract final class DesktopRuntimeAssembly {
  /// Opens and wires all primary desktop services (SQLite, Downloads, QuickJS SDK,
  /// media_kit PlayerController, AudioFX, LX Sync, Multi-Window IPC, SMTC, Tray).
  static Future<PrimaryRuntimePorts> openPrimary({
    SingleInstanceMutex? singleInstanceMutex,
    Directory? overrideDataDir,
    bool enableSystemHost = true,
    PlayerController? overridePlayer,
    DesktopSdkRuntime? overrideSdkRuntime,
  }) async {
    final dataDir = overrideDataDir ?? await _resolveDataDir();
    final downloadDir = Directory(p.join(dataDir.path, 'downloads'));
    final cacheDir = Directory(p.join(dataDir.path, 'cache'));
    await downloadDir.create(recursive: true);
    await cacheDir.create(recursive: true);

    final db = AppDatabase.open(p.join(dataDir.path, 'irisonic.db'));
    final repo = LibraryRepository(db);
    final downloads = await DownloadManager.start(repo, downloadDir);
    final sdkRuntime = overrideSdkRuntime ?? DesktopSdkRuntime();

    String activeScriptHash() {
      final id = repo.activeScriptId;
      if (id == null) return '';
      final match = repo.listUserScripts().where((s) => s.id == id).firstOrNull;
      return match?.contentHash ?? '';
    }

    final savedSettings = DesktopSettingsBridge.hydrate(
      repo,
      defaultDownloadDir: downloadDir.path,
      defaultCacheDir: cacheDir.path,
      scripts: repo.listUserScripts(),
      activeScriptId: repo.activeScriptId,
    );
    final settingsController = SettingsController(initial: savedSettings);
    final libraryController = LibraryController(
      initialSnapshot: buildLibrarySnapshotFromRepository(repo),
      delegates: buildLibraryDelegates(repo, downloads),
    );

    final player =
        overridePlayer ??
        PlayerController.fromSdkRuntime(
          sdkRuntime,
          lookupCompletedDownload: (track, _) async {
            final job = repo
                .listDownloadJobs(state: DownloadState.complete)
                .where((j) => j.track.id == track.id && j.localPath != null)
                .firstOrNull;
            if (job == null) return null;
            return ResolvedAudio(
              uri: job.localPath!,
              qualityKey: job.quality.key,
              qualityBadge: job.quality.badge,
              provider: MusicSources.local,
              trackId: track.id,
            );
          },
          scriptContentHashProvider: activeScriptHash,
          initialTransitionMode: savedSettings.transitionMode,
          initialCrossfadeSeconds: savedSettings.crossfadeSeconds,
          initialPreferredQuality: savedSettings.preferredQuality,
          initialAutoFallbackSource: savedSettings.autoFallbackSource,
          isFavoriteLookup: (trackId) async => repo
              .listPlaylistTracks(PlaylistIds.love)
              .any((t) => t.id == trackId),
          onToggleFavorite: (trackId, nextFavorite) async {
            final track = repo.getTrack(trackId);
            if (track == null) return;
            final exists = repo
                .listPlaylistTracks(PlaylistIds.love)
                .any((t) => t.id == trackId);
            if (exists != nextFavorite) {
              repo.toggleFavorite(track);
              libraryController.replaceSnapshot(
                buildLibrarySnapshotFromRepository(repo),
              );
            }
          },
          onTrackCommitted: (track, _) => repo.recordPlay(track),
        );

    final audioFx = PlayerAudioFxAdapter(player: player, repository: repo);
    await _restorePersistedAudioFx(repo, player);
    unawaited(_activateSavedScript(repo, sdkRuntime));

    final syncLibrary = SqliteSyncLibraryAdapter(
      db,
      repo,
      onMutated: () => libraryController.replaceSnapshot(
        buildLibrarySnapshotFromRepository(repo),
      ),
    );
    final credFile = File(p.join(dataDir.path, 'credentials.dpapi.json'));
    final syncClient = Platform.isWindows
        ? LxSyncClient(
            library: syncLibrary,
            credentials: DpapiSyncCredentialAdapter(
              DpapiCredentialStore(credFile),
            ),
            deviceName: Platform.localHostname.trim().isEmpty
                ? 'Irisonic Desktop'
                : Platform.localHostname.trim(),
          )
        : null;

    StreamSubscription<SyncPhase>? syncSub;
    if (syncClient != null) {
      syncSub = syncClient.phases.listen((phase) {
        final connected =
            phase == SyncPhase.connected || phase == SyncPhase.synced;
        settingsController.setSyncState(
          connected: connected,
          statusText: DesktopSettingsBridge.syncPhaseLabel(
            phase,
            syncClient.lastError,
          ),
        );
      });
    }

    void onSettingsChanged() {
      final s = settingsController.settings;
      DesktopSettingsBridge.persist(repo, s);
      unawaited(player.setTransitionMode(s.transitionMode));
      unawaited(player.setCrossfadeSeconds(s.crossfadeSeconds));
      player.setPreferredQuality(s.preferredQuality);
      player.setAutoFallbackSource(s.autoFallbackSource);
      if (s.selectedOutputDeviceId != player.preferredOutputId.value) {
        unawaited(player.selectOutput(s.selectedOutputDeviceId));
      }
    }

    settingsController.addListener(onSettingsChanged);

    void onDevicesChanged() {
      settingsController.setOutputDevices(player.outputDevices.value);
      settingsController.setSelectedOutputDeviceId(
        player.preferredOutputId.value,
      );
    }

    player.outputDevices.addListener(onDevicesChanged);
    unawaited(player.outputRouter.refreshOutputs());

    DesktopSystemHost? systemHost;
    var dbDisposed = false;
    var sdkDisposed = false;
    var audioDisposed = false;

    Future<void> disposeAudioOnce() async {
      if (audioDisposed) return;
      audioDisposed = true;
      await player.dispose();
    }

    Future<void> disposeSdkOnce() async {
      if (sdkDisposed) return;
      sdkDisposed = true;
      await sdkRuntime.dispose();
    }

    Future<void> disposeDbOnce() async {
      if (dbDisposed) return;
      dbDisposed = true;
      db.dispose();
    }

    if (enableSystemHost && Platform.isWindows) {
      systemHost = DesktopSystemHost(
        playback: player,
        singleInstanceMutex: singleInstanceMutex,
        playbackGeneration: () => player.playGeneration,
        shouldCloseToTray: () => settingsController.settings.closeToTray,
        onCheckpoint: () async => _checkpointPlayback(repo, player),
        onDisposeAudio: disposeAudioOnce,
        onDisposeSdk: disposeSdkOnce,
        onDisposeDb: disposeDbOnce,
      );
      await systemHost.start(
        taskbarIsLight: savedSettings.themeMode == ThemeMode.light,
      );
    }

    final selectedSource = ValueNotifier<String>(savedSettings.defaultSource);
    final contentServices = ContentServices(
      catalog: sdkRuntime.catalog,
      sdk: sdkRuntime.sdk,
      playback: player,
      selectedSource: selectedSource,
    );

    final callbacks = DesktopSettingsBridge.buildCallbacks(
      repo: repo,
      sdkRuntime: sdkRuntime,
      syncLibrary: syncLibrary,
      syncClient: syncClient,
      settingsController: settingsController,
      libraryController: libraryController,
      cacheDir: cacheDir,
    );

    return PrimaryRuntimePorts(
      playback: player,
      catalog: sdkRuntime.sdk,
      userSource: sdkRuntime.userApi,
      contentServices: contentServices,
      libraryController: libraryController,
      settingsController: settingsController,
      settingsCallbacks: callbacks,
      audioFx: audioFx,
      lyricLoader: (track) =>
          _loadTrackLyric(track, repo: repo, sdkRuntime: sdkRuntime),
      onToggleMiniPlayer: systemHost == null
          ? null
          : () => unawaited(systemHost!.toggleMiniPlayer()),
      onToggleDesktopLyrics: systemHost == null
          ? null
          : () => unawaited(systemHost!.toggleDesktopLyrics()),
      onRevealTrackInExplorer: () {
        final track = player.snapshot.value.currentTrack;
        if (track == null) return;
        final job = repo
            .listDownloadJobs(state: DownloadState.complete)
            .where((j) => j.track.id == track.id && j.localPath != null)
            .firstOrNull;
        if (job?.localPath != null) {
          unawaited(downloads.revealInExplorer(job!.localPath!));
        }
      },
      onRequestWindowDrag: systemHost == null
          ? null
          : () => unawaited(systemHost!.startWindowDrag()),
      onRequestMinimize: systemHost == null
          ? null
          : () => unawaited(systemHost!.minimizeWindow()),
      onRequestToggleMaximize: systemHost == null
          ? null
          : () => unawaited(systemHost!.toggleMaximizeWindow()),
      onRequestClose: systemHost == null
          ? null
          : () => unawaited(systemHost!.requestWindowClose()),
      extraDispose: () async {
        settingsController.removeListener(onSettingsChanged);
        player.outputDevices.removeListener(onDevicesChanged);
        await syncSub?.cancel();
        await syncClient?.dispose();
        audioFx.dispose();
        contentServices.coverCache.dispose();
        selectedSource.dispose();
        libraryController.dispose();
        settingsController.dispose();
        if (systemHost != null) {
          await systemHost.dispose();
        } else {
          await _checkpointPlayback(repo, player);
          await disposeAudioOnce();
          await disposeSdkOnce();
          await disposeDbOnce();
        }
      },
    );
  }

  static Future<Directory> _resolveDataDir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, 'Irisonic'));
    await dir.create(recursive: true);
    return dir;
  }

  static Future<void> _restorePersistedAudioFx(
    LibraryRepository repo,
    PlayerController player,
  ) async {
    final rawEq = repo.getSetting<Map<String, Object?>>('audioEffectGlobal');
    if (rawEq != null) {
      await player.dsp.updateGlobalSettings(
        AudioEffectSettings.fromJson(rawEq),
      );
    }
    final rawEnhancer = repo.getSetting<String>('audioEnhancerMode');
    final mode = DesktopEnhancerMode.values
        .where((m) => m.name == rawEnhancer)
        .firstOrNull;
    if (mode != null) {
      await player.dsp.setEnhancerMode(mode);
    }
  }

  static Future<void> _activateSavedScript(
    LibraryRepository repo,
    DesktopSdkRuntime runtime,
  ) async {
    final activeId = repo.activeScriptId;
    if (activeId == null) return;
    final rec = repo
        .listUserScripts()
        .where((s) => s.id == activeId)
        .firstOrNull;
    if (rec == null) return;
    try {
      await DesktopSettingsBridge.activateScriptRecord(rec, runtime);
    } catch (error) {
      debugPrint('Failed to restore active user script: ${error.runtimeType}');
    }
  }

  static bool _hasLyricContent(LyricData? data) =>
      data != null &&
      (data.lyric.trim().isNotEmpty || data.lxlyric.trim().isNotEmpty);

  static Future<LyricData?> _loadTrackLyric(
    MusicInfo track, {
    required LibraryRepository repo,
    required DesktopSdkRuntime sdkRuntime,
  }) async {
    final custom = repo.getCustomLyrics(track.id);
    if (_hasLyricContent(custom)) return custom;
    if (sdkRuntime.userApi.supportsAction(track.source, 'lyric')) {
      try {
        final override = await sdkRuntime.userApi.getLyricOverride(track);
        if (_hasLyricContent(override)) return override;
      } catch (error) {
        debugPrint('User API lyric override failed: ${error.runtimeType}');
      }
    }
    try {
      final raw = await sdkRuntime.sdk.dispatch('getLyric', <String, Object?>{
        'source': track.source,
        'musicInfo': track.toJson(),
      });
      final lyric = LyricData.fromJson(raw);
      return _hasLyricContent(lyric) ? lyric : null;
    } catch (error) {
      debugPrint('SDK lyric fetch failed: ${error.runtimeType}');
      return null;
    }
  }

  static Future<void> _checkpointPlayback(
    LibraryRepository repo,
    PlayerController player,
  ) async {
    final snap = player.snapshot.value;
    final entries = snap.queue.indexed
        .map((e) => PersistedQueueEntry(entryId: e.$1 + 1, track: e.$2))
        .toList(growable: false);
    final activeEntryId =
        snap.currentIndex >= 0 && snap.currentIndex < entries.length
        ? entries[snap.currentIndex].entryId
        : null;
    repo.saveQueue(
      PersistedQueue(
        entries: entries,
        activeEntryId: activeEntryId,
        positionMs: snap.positionMs.clamp(0, 1 << 30),
        mode: snap.playMode,
      ),
    );
  }
}
