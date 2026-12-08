import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/audio/audio_port.dart';
import '../core/audio/player_controller.dart';
import '../core/backup/lxmc_codec.dart';
import '../core/download/download_manager.dart';
import '../core/model/audio_effect_models.dart';
import '../core/model/music_info.dart';
import '../core/storage/app_database.dart';
import '../core/storage/dpapi_credential_store.dart';
import '../core/storage/library_repository.dart';
import '../core/sync/lx_sync_client.dart';
import '../features/audio_fx/audio_fx_controller.dart';
import '../features/library/library_controller.dart';

/// Transactional [SyncLibraryPort] backed by SQLite [AppDatabase] & [LibraryRepository].
class SqliteSyncLibraryAdapter implements SyncLibraryPort {
  SqliteSyncLibraryAdapter(this._db, this._repo, {this.onMutated});

  final AppDatabase _db;
  final LibraryRepository _repo;
  final VoidCallback? onMutated;

  @override
  Future<BackupPlaylistSnapshot> readPlaylists() async => _readSnapshotSync();

  @override
  Future<String> readDislikeRules() async => _repo.getDislikeRules().join('\n');

  @override
  Future<void> updatePlaylists(
    BackupPlaylistSnapshot Function(BackupPlaylistSnapshot) update,
  ) async {
    _db.runInTransaction(() {
      final current = _readSnapshotSync();
      final next = update(current);
      _applySnapshotSync(next);
    });
    onMutated?.call();
  }

  @override
  Future<void> updateDislikeRules(String Function(String) update) async {
    _db.runInTransaction(() {
      final current = _repo.getDislikeRules().join('\n');
      final next = update(current);
      final lines = next
          .split(RegExp(r'\r?\n'))
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .toList(growable: false);
      _repo.setDislikeRules(lines);
    });
    onMutated?.call();
  }

  BackupPlaylistSnapshot _readSnapshotSync() {
    final playlists = _repo.listPlaylists();
    final userList = <ParsedPlaylist>[];
    for (final pl in playlists) {
      if (pl.isBuiltIn) continue;
      userList.add(
        ParsedPlaylist(
          id: pl.id,
          name: pl.name,
          source: pl.source,
          sourceListId: pl.sourceListId,
          locationUpdateTime: pl.updatedAt,
          tracks: _repo.listPlaylistTracks(pl.id),
        ),
      );
    }
    return BackupPlaylistSnapshot(
      defaultList: _repo.listPlaylistTracks(PlaylistIds.defaultList),
      loveList: _repo.listPlaylistTracks(PlaylistIds.love),
      userList: userList,
    );
  }

  void _applySnapshotSync(BackupPlaylistSnapshot next) {
    _repo.overwritePlaylistTracks(PlaylistIds.defaultList, next.defaultList);
    _repo.overwritePlaylistTracks(PlaylistIds.love, next.loveList);
    final existingCustom = _repo
        .listPlaylists()
        .where((p) => !p.isBuiltIn)
        .map((p) => p.id)
        .toSet();
    final targetIds = next.userList.map((p) => p.id).toSet();
    for (final obsolete in existingCustom.difference(targetIds)) {
      _repo.deletePlaylist(obsolete);
    }
    for (final item in next.userList) {
      if (existingCustom.contains(item.id)) {
        _repo.renamePlaylist(item.id, item.name);
      } else {
        _repo.createPlaylist(
          item.id,
          item.name,
          source: item.source,
          sourceListId: item.sourceListId,
        );
      }
      _repo.overwritePlaylistTracks(item.id, item.tracks);
    }
  }
}

/// Windows DPAPI-backed [SyncCredentialPort] scoped by normalized base URL & serverId.
class DpapiSyncCredentialAdapter implements SyncCredentialPort {
  DpapiSyncCredentialAdapter(this._store);

  final DpapiCredentialStore _store;

  @override
  Future<SyncCredential?> load(String baseUrl, String serverId) async {
    final raw = _store.read(baseUrl, serverId);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, Object?>) return null;
      final clientId = decoded['clientId'];
      final key = decoded['key'];
      if (clientId is! String || key is! String) return null;
      final cred = SyncCredential(clientId: clientId, key: key);
      return cred.isValid ? cred : null;
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> save(
    String baseUrl,
    String serverId,
    SyncCredential credential,
  ) async {
    _store.write(
      baseUrl,
      serverId,
      jsonEncode(<String, String>{
        'clientId': credential.clientId,
        'key': credential.key,
      }),
    );
  }

  @override
  Future<void> clear(String baseUrl, String serverId) async {
    _store.delete(baseUrl, serverId);
  }
}

/// Bridges [AudioFxPanel] controls to [PlayerController.dsp] & [PlayerController.outputRouter].
class PlayerAudioFxAdapter implements AudioFxController {
  PlayerAudioFxAdapter({
    required this._player,
    this._repository,
  }) : _perSongEnabled = ValueNotifier<bool>(false) {
    _player.snapshot.addListener(_onTrackChanged);
  }

  final PlayerController _player;
  final LibraryRepository? _repository;
  final ValueNotifier<bool> _perSongEnabled;

  @override
  ValueListenable<AudioEffectSettings> get settings =>
      _player.effectiveDspSettings;

  @override
  ValueListenable<DesktopEnhancerMode> get enhancerMode => _player.enhancerMode;

  @override
  ValueListenable<bool> get perSongEnabled => _perSongEnabled;

  @override
  ValueListenable<List<OutputDevice>> get devices => _player.outputDevices;

  @override
  ValueListenable<String> get selectedDeviceId => _player.preferredOutputId;

  @override
  ValueListenable<bool> get selectedDeviceUnavailable =>
      _player.preferredOutputUnavailable;

  void _onTrackChanged() {
    final trackId = _player.snapshot.value.currentTrack?.id;
    final override = trackId == null ? null : _repository?.getTrackEq(trackId);
    _perSongEnabled.value = override != null;
  }

  @override
  Future<void> updateSettings(AudioEffectSettings next) async {
    final trackId = _player.snapshot.value.currentTrack?.id;
    if (_perSongEnabled.value && trackId != null) {
      _repository?.setTrackEq(trackId, next);
      await _player.dsp.setTrackOverride(trackId, next);
    } else {
      _repository?.putSetting('audioEffectGlobal', next.normalized().toJson());
      await _player.dsp.updateGlobalSettings(next);
    }
  }

  @override
  Future<void> setEnhancerMode(DesktopEnhancerMode mode) async {
    _repository?.putSetting('audioEnhancerMode', mode.name);
    await _player.dsp.setEnhancerMode(mode);
  }

  @override
  Future<void> setPerSongEnabled(bool enabled) async {
    final trackId = _player.snapshot.value.currentTrack?.id;
    _perSongEnabled.value = enabled && trackId != null;
    if (trackId == null) return;
    if (enabled) {
      final current = _player.effectiveDspSettings.value;
      _repository?.setTrackEq(trackId, current);
      await _player.dsp.setTrackOverride(trackId, current);
    } else {
      _repository?.setTrackEq(trackId, null);
      await _player.dsp.setTrackOverride(trackId, null);
    }
  }

  @override
  Future<void> selectDevice(String deviceId) async {
    _repository?.putSetting('preferredOutputDeviceId', deviceId);
    await _player.selectOutput(deviceId);
  }

  @override
  Future<void> resetToZero() async {
    final current = settings.value;
    await updateSettings(
      current.copyWith(
        bandGainsDb: List<double>.filled(eqBandFrequenciesHz.length, 0.0),
        preampDb: 0.0,
        bassBoost: 0.0,
        vocalClarity: 0.0,
        spatialWidth: 0.0,
      ),
    );
  }

  @override
  Future<void> refreshDevices() async {
    await _player.outputRouter.refreshOutputs();
  }

  void dispose() {
    _player.snapshot.removeListener(_onTrackChanged);
    _perSongEnabled.dispose();
  }
}

/// Hydrates a [LibrarySnapshot] from persisted SQLite tables.
LibrarySnapshot buildLibrarySnapshotFromRepository(LibraryRepository repo) {
  final storedFolders = repo.listFolders();
  final playlistToFolder = <String, String>{};
  final folders = <LibraryFolderGroup>[];
  for (final folder in storedFolders) {
    folders.add(
      LibraryFolderGroup(
        id: folder.id,
        name: folder.name,
        position: folder.position,
      ),
    );
    for (final plId in folder.playlistIds) {
      playlistToFolder[plId] = folder.id;
    }
  }

  final playlists = <LibraryPlaylistSummary>[];
  final allSongsMap = <String, MusicInfo>{};
  for (final pl in repo.listPlaylists()) {
    final tracks = repo.listPlaylistTracks(pl.id);
    for (final track in tracks) {
      allSongsMap['${track.source}:${track.id}'] = track;
    }
    playlists.add(
      LibraryPlaylistSummary(
        id: pl.id,
        name: pl.name,
        isBuiltIn: pl.isBuiltIn,
        folderId: playlistToFolder[pl.id],
        source: pl.source,
        sourceListId: pl.sourceListId,
        coverUrl: pl.coverUrl,
        tracks: tracks,
        updatedAt: pl.updatedAt,
      ),
    );
  }

  final pins = repo
      .listPins()
      .indexed
      .map((entry) => LibraryPinItem.fromPin(entry.$2, position: entry.$1))
      .toList(growable: false);

  final downloads = repo
      .listDownloadJobs()
      .map(
        (job) => DownloadedTrackItem(
          id: job.id,
          track: job.track,
          filePath: job.localPath ?? '',
          sizeBytes: job.totalBytes > 0 ? job.totalBytes : job.bytes,
          quality: job.quality.key,
          status: switch (job.state) {
            DownloadState.queued || DownloadState.downloading =>
              DownloadJobStatus.downloading,
            DownloadState.complete => DownloadJobStatus.completed,
            DownloadState.failed => DownloadJobStatus.failed,
          },
          progress: job.totalBytes > 0
              ? (job.bytes / job.totalBytes).clamp(0.0, 1.0)
              : (job.state == DownloadState.complete ? 1.0 : 0.0),
          completedAt: job.updatedAt,
        ),
      )
      .toList(growable: false);

  return LibrarySnapshot(
    pins: pins,
    folders: folders,
    playlists: playlists,
    songs: allSongsMap.values.toList(growable: false),
    downloads: downloads,
  );
}

/// Builds SQLite + Explorer persistence callbacks for [LibraryController].
LibraryBackendDelegates buildLibraryDelegates(
  LibraryRepository repo,
  DownloadManager downloads,
) {
  return LibraryBackendDelegates(
    onSavePins: (pins) async {
      final existing = repo.listPins().map((p) => p.id).toSet();
      final nextIds = pins.map((p) => p.id).toSet();
      for (final removed in existing.difference(nextIds)) {
        repo.removePin(removed);
      }
      for (final pin in pins) {
        repo.upsertPin(pin.toLibraryPin());
      }
      if (pins.isNotEmpty) {
        repo.reorderPins(pins.map((p) => p.id).toList(growable: false));
      }
    },
    onSavePlaylist: (playlist) async {
      final existing = repo.listPlaylists().any((p) => p.id == playlist.id);
      if (!playlist.isBuiltIn) {
        if (existing) {
          repo.renamePlaylist(playlist.id, playlist.name);
        } else {
          repo.createPlaylist(
            playlist.id,
            playlist.name,
            source: playlist.source,
            sourceListId: playlist.sourceListId,
            coverUrl: playlist.coverUrl,
          );
        }
        repo.movePlaylistToFolder(playlist.id, playlist.folderId);
      }
      repo.overwritePlaylistTracks(playlist.id, playlist.tracks);
    },
    onDeletePlaylist: (id) async => repo.deletePlaylist(id),
    onSaveFolder: (folder) async {
      final exists = repo.listFolders().any((f) => f.id == folder.id);
      if (exists) {
        repo.renameFolder(folder.id, folder.name);
      } else {
        repo.createFolder(folder.id, folder.name);
      }
    },
    onDeleteFolder: (id) async => repo.deleteFolder(id),
    onRemoveSongs: (removed) async {
      for (final pl in repo.listPlaylists()) {
        for (final track in removed) {
          repo.removePlaylistTrack(pl.id, track.id);
        }
      }
    },
    onRevealInExplorer: (filePath) {
      if (filePath.trim().isEmpty || !Platform.isWindows) return;
      downloads.revealInExplorer(filePath);
    },
  );
}
