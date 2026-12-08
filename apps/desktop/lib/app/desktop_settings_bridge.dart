import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../core/backup/lxmc_codec.dart';
import '../core/glass/liquid_glass_surface.dart';
import '../core/model/music_info.dart';
import '../core/sdk/desktop_sdk_wiring.dart';
import '../core/sdk/host_crypto.dart';
import '../core/sdk/user_api_bridge.dart';
import '../core/sdk/user_script_downloader.dart';
import '../core/storage/library_repository.dart';
import '../core/sync/lx_sync_client.dart';
import '../core/system/win32_window_ffi.dart';
import '../features/library/library_controller.dart';
import '../features/settings/settings_model.dart';
import 'desktop_sync_adapters.dart';

/// Hydrates, persists, and wires settings & backup/sync/script callbacks.
abstract final class DesktopSettingsBridge {
  static DesktopSettings hydrate(
    LibraryRepository repo, {
    required String defaultDownloadDir,
    required String defaultCacheDir,
    required List<UserScriptRecord> scripts,
    required String? activeScriptId,
  }) {
    final themeStr = repo.getSetting<String>('themeMode');
    final themeMode = ThemeMode.values
        .where((m) => m.name == themeStr)
        .firstOrNull;
    final isSoftwareSession = Win32WindowFfi.isSoftwareOrRemoteSession();
    LiquidGlassSurface.softwareRendererDetected = isSoftwareSession;
    final tierStr = repo.getSetting<String>('glassTier');
    final glassTier = LiquidGlassTier.values
        .where((t) => t.name == tierStr)
        .firstOrNull;
    final transStr = repo.getSetting<String>('transitionMode');
    final transitionMode = SongTransitionMode.values
        .where((m) => m.name == transStr)
        .firstOrNull;
    final qualityStr = repo.getSetting<String>('preferredQuality');
    final scriptSummaries = scripts
        .map(
          (s) => InstalledScriptSummary(
            id: s.id,
            name: (s.metadata['name'] as String?) ?? s.id,
            version: (s.metadata['version'] as String?) ?? '1.0.0',
            author: (s.metadata['author'] as String?) ?? '未知作者',
            enabled: s.id == activeScriptId,
          ),
        )
        .toList(growable: false);

    return DesktopSettings(
      themeMode: themeMode ?? ThemeMode.dark,
      closeToTray: repo.getSetting<bool>('closeToTray') ?? true,
      launchMinimized: repo.getSetting<bool>('launchMinimized') ?? false,
      defaultSource: repo.getSetting<String>('defaultSource') ?? MusicSources.all,
      preferredQuality: qualityStr != null
          ? AudioQuality.fromKey(qualityStr)
          : AudioQuality.flac,
      autoFallbackSource: repo.getSetting<bool>('autoFallbackSource') ?? true,
      transitionMode: transitionMode ?? SongTransitionMode.crossfade,
      crossfadeSeconds: repo.getSetting<int>('crossfadeSeconds') ?? 4,
      sequentialAlbumBypass:
          repo.getSetting<bool>('sequentialAlbumBypass') ?? true,
      selectedOutputDeviceId:
          repo.getSetting<String>('preferredOutputDeviceId') ?? 'auto',
      glassTier: glassTier ??
          (isSoftwareSession
              ? LiquidGlassTier.matte
              : LiquidGlassTier.balanced),
      reducedMotion: repo.getSetting<bool>('reducedMotion') ?? false,
      desktopLyricsFontSize:
          (repo.getSetting<num>('desktopLyricsFontSize') ?? 30.0).toDouble(),
      desktopLyricsDualLine:
          repo.getSetting<bool>('desktopLyricsDualLine') ?? true,
      desktopLyricsColorPreset: DesktopLyricsColorPreset.fromId(
        repo.getSetting<String>('desktopLyricsColorPreset'),
      ),
      scripts: scriptSummaries,
      activeScriptId: activeScriptId,
      downloadDir: repo.getSetting<String>('downloadDir') ?? defaultDownloadDir,
      cacheDir: repo.getSetting<String>('cacheDir') ?? defaultCacheDir,
      syncServerUrl: repo.getSetting<String>('syncServerUrl') ?? '',
    );
  }

  static void persist(LibraryRepository repo, DesktopSettings s) {
    repo.putSetting('themeMode', s.themeMode.name);
    repo.putSetting('closeToTray', s.closeToTray);
    repo.putSetting('launchMinimized', s.launchMinimized);
    repo.putSetting('defaultSource', s.defaultSource);
    repo.putSetting('preferredQuality', s.preferredQuality.key);
    repo.putSetting('autoFallbackSource', s.autoFallbackSource);
    repo.putSetting('transitionMode', s.transitionMode.name);
    repo.putSetting('crossfadeSeconds', s.crossfadeSeconds);
    repo.putSetting('sequentialAlbumBypass', s.sequentialAlbumBypass);
    repo.putSetting('glassTier', s.glassTier.name);
    repo.putSetting('reducedMotion', s.reducedMotion);
    repo.putSetting('desktopLyricsFontSize', s.desktopLyricsFontSize);
    repo.putSetting('desktopLyricsDualLine', s.desktopLyricsDualLine);
    repo.putSetting('desktopLyricsColorPreset', s.desktopLyricsColorPreset.id);
    repo.putSetting('downloadDir', s.downloadDir);
    repo.putSetting('cacheDir', s.cacheDir);
    repo.putSetting('syncServerUrl', s.syncServerUrl);
  }

  static SettingsActionCallbacks buildCallbacks({
    required LibraryRepository repo,
    required DesktopSdkRuntime sdkRuntime,
    required SqliteSyncLibraryAdapter syncLibrary,
    required LxSyncClient? syncClient,
    required SettingsController settingsController,
    required LibraryController libraryController,
    required Directory cacheDir,
  }) {
    return SettingsActionCallbacks(
      onImportScript: () =>
          unawaited(_importUserScript(repo, settingsController)),
      onImportOnlineScript: (url) => _importOnlineUserScript(
        url,
        repo,
        sdkRuntime,
        settingsController,
      ),
      onDeleteScript: (id) {
        repo.deleteUserScript(id);
        if (settingsController.settings.activeScriptId == id) {
          unawaited(sdkRuntime.userApi.unload());
        }
        settingsController.removeScript(id);
      },
      onSelectScript: (id) => unawaited(
        _selectUserScript(id, repo, sdkRuntime, settingsController),
      ),
      onPickDownloadDir: () => unawaited(() async {
        final picked = await getDirectoryPath(confirmButtonText: '选择下载目录');
        if (picked != null && picked.isNotEmpty) {
          settingsController.setDownloadDir(picked);
        }
      }()),
      onPickCacheDir: () => unawaited(() async {
        final picked = await getDirectoryPath(confirmButtonText: '选择缓存目录');
        if (picked != null && picked.isNotEmpty) {
          settingsController.setCacheDir(picked);
        }
      }()),
      onClearCache: () => unawaited(() async {
        repo.purgeExpiredCache();
        if (cacheDir.existsSync()) {
          for (final entry in cacheDir.listSync()) {
            try {
              entry.deleteSync(recursive: true);
            } catch (error) {
              debugPrint('Skip locked cache entry: ${error.runtimeType}');
            }
          }
        }
        settingsController.setCacheSizeBytes(0);
      }()),
      onImportBackup: () =>
          unawaited(_importLxmcBackup(repo, syncLibrary, libraryController)),
      onExportBackup: () => unawaited(_exportLxmcBackup(syncLibrary)),
      onConnectSync: (url, code) {
        if (syncClient == null) return;
        settingsController.setSyncState(
          serverUrl: url,
          connected: false,
          statusText: '正在连接…',
        );
        unawaited(
          syncClient.connect(url, pairingCode: code).catchError((Object err) {
            settingsController.setSyncState(
              connected: false,
              statusText: '连接失败：$err',
            );
          }),
        );
      },
      onDisconnectSync: () {
        if (syncClient == null) return;
        unawaited(syncClient.disconnect());
        settingsController.setSyncState(connected: false, statusText: '已断开');
      },
    );
  }

  static Future<void> activateScriptRecord(
    UserScriptRecord rec,
    DesktopSdkRuntime runtime,
  ) async {
    final parsed = UserApiBridge.parseScriptHeader(
      rec.script,
      fallbackName: rec.metadata['name'] as String? ?? '自定义音源',
    );
    final script = parsed.copyWith(
      id: rec.id,
      enabled: true,
      createdAt: rec.createdAt,
    );
    await runtime.userApi.activate(script);
  }

  static Future<void> _importUserScript(
    LibraryRepository repo,
    SettingsController settingsController,
  ) async {
    final file = await openFile(
      acceptedTypeGroups: const <XTypeGroup>[
        XTypeGroup(label: 'LX User Script', extensions: <String>['js']),
      ],
    );
    if (file == null) return;
    final raw = await file.readAsString();
    final record = _buildUserScriptRecord(
      raw,
      p.basenameWithoutExtension(file.name),
    );
    _saveUserScript(record, repo, settingsController);
  }

  static Future<void> _importOnlineUserScript(
    String url,
    LibraryRepository repo,
    DesktopSdkRuntime sdkRuntime,
    SettingsController settingsController,
  ) async {
    final download = await downloadUserScript(url);
    final record = _buildUserScriptRecord(download.raw, download.fallbackName);
    final previousId = repo.activeScriptId;
    final previous = repo
        .listUserScripts()
        .where((script) => script.id == previousId)
        .firstOrNull;
    // Keep the persisted selection until the downloaded script initializes.
    try {
      await activateScriptRecord(record, sdkRuntime);
      final status = await sdkRuntime.userApi.awaitInitialized();
      final error = status.errorMessage;
      if (error != null) throw FormatException('脚本激活失败：$error');
      if (!status.initialized || status.activeScriptId != record.id) {
        throw const FormatException('脚本初始化未完成');
      }
      _saveUserScript(record, repo, settingsController, activate: true);
    } catch (_) {
      if (previous == null) {
        await sdkRuntime.userApi.unload();
      } else {
        await activateScriptRecord(previous, sdkRuntime);
      }
      rethrow;
    }
  }

  static UserScriptRecord _buildUserScriptRecord(
    String raw,
    String fallbackName,
  ) {
    final parsed = UserApiBridge.parseScriptHeader(
      raw,
      fallbackName: fallbackName,
    );
    return UserScriptRecord(
      id: parsed.id,
      metadata: <String, Object?>{
        'name': parsed.name,
        'version': parsed.version,
        'author': parsed.author,
        'description': parsed.description,
      },
      script: raw,
      contentHash: HostCrypto.md5Hex(raw),
      createdAt: parsed.createdAt,
    );
  }

  static void _saveUserScript(
    UserScriptRecord record,
    LibraryRepository repo,
    SettingsController settingsController, {
    bool activate = false,
  }) {
    repo.upsertUserScript(record, activate: activate);
    final activeId = activate
        ? record.id
        : settingsController.settings.activeScriptId;
    final updatedScripts = <InstalledScriptSummary>[
      for (final script in settingsController.settings.scripts)
        if (script.id != record.id)
          script.copyWith(enabled: script.id == activeId),
      InstalledScriptSummary(
        id: record.id,
        name: record.metadata['name'] as String,
        version: record.metadata['version'] as String,
        author: record.metadata['author'] as String,
        enabled: record.id == activeId,
      ),
    ];
    settingsController.setScripts(updatedScripts, activeScriptId: activeId);
  }

  static Future<void> _selectUserScript(
    String id,
    LibraryRepository repo,
    DesktopSdkRuntime sdkRuntime,
    SettingsController settingsController,
  ) async {
    final rec = repo.listUserScripts().where((s) => s.id == id).firstOrNull;
    if (rec == null) return;
    repo.setActiveScript(id);
    settingsController.setActiveScriptId(id);
    await activateScriptRecord(rec, sdkRuntime);
  }

  static Future<void> _importLxmcBackup(
    LibraryRepository repo,
    SqliteSyncLibraryAdapter syncLibrary,
    LibraryController libraryController,
  ) async {
    final file = await openFile(
      acceptedTypeGroups: const <XTypeGroup>[
        XTypeGroup(
          label: 'LX Music Backup',
          extensions: <String>['lxmc', 'json'],
        ),
      ],
    );
    if (file == null) return;
    final bytes = await file.readAsBytes();
    final parsed = decodeBackup(bytes);
    await syncLibrary.updatePlaylists((current) {
      var nextDefault = current.defaultList;
      var nextLove = current.loveList;
      final userMap = <String, ParsedPlaylist>{
        for (final pl in current.userList) pl.id: pl,
      };
      for (final pl in parsed.playlists) {
        if (pl.id == PlaylistIds.defaultList) {
          nextDefault = pl.tracks;
        } else if (pl.id == PlaylistIds.love) {
          nextLove = pl.tracks;
        } else {
          userMap[pl.id] = pl;
        }
      }
      return BackupPlaylistSnapshot(
        defaultList: nextDefault,
        loveList: nextLove,
        userList: userMap.values.toList(growable: false),
      );
    });
    if (parsed.dislikeRules != null) {
      await syncLibrary.updateDislikeRules((_) => parsed.dislikeRules!);
    }
    libraryController.replaceSnapshot(buildLibrarySnapshotFromRepository(repo));
  }

  static Future<void> _exportLxmcBackup(
    SqliteSyncLibraryAdapter syncLibrary,
  ) async {
    final target = await getSaveLocation(
      suggestedName: 'irisonic_backup.lxmc',
      acceptedTypeGroups: const <XTypeGroup>[
        XTypeGroup(label: 'LX Music Backup', extensions: <String>['lxmc']),
      ],
    );
    if (target == null) return;
    final snapshot = await syncLibrary.readPlaylists();
    final bytes = encodePlaylistBackup(snapshot, gzip: true);
    await File(target.path).writeAsBytes(bytes, flush: true);
  }

  static String syncPhaseLabel(SyncPhase phase, String? lastError) {
    return switch (phase) {
      SyncPhase.idle => '未连接',
      SyncPhase.hello || SyncPhase.auth => '正在鉴权…',
      SyncPhase.socket => '正在建立同步通道…',
      SyncPhase.connected => '已连接',
      SyncPhase.synced => '已同步',
      SyncPhase.error =>
        lastError == null || lastError.isEmpty ? '同步异常' : '同步异常：$lastError',
    };
  }
}
