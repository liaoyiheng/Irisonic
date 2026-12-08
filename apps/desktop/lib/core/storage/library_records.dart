part of 'library_repository.dart';

final class StoredPlaylist extends UserPlaylist {
  const StoredPlaylist({
    required super.id,
    required super.name,
    super.isBuiltIn,
    super.source,
    super.sourceListId,
    super.coverUrl,
    super.trackCount,
    super.position,
    super.updatedAt,
  });

  factory StoredPlaylist._fromRow(Row row) => StoredPlaylist(
    id: row['id'] as String,
    name: row['name'] as String,
    isBuiltIn: row['builtin'] == 1,
    source: row['source'] as String?,
    sourceListId: row['source_list_id'] as String?,
    coverUrl: row['cover_url'] as String?,
    trackCount: row['track_count'] as int,
    position: row['position'] as int,
    updatedAt: row['updated_at'] as int,
  );
}

@immutable
final class StoredFolder {
  const StoredFolder({
    required this.id,
    required this.name,
    required this.position,
    required this.createdAt,
    required this.playlistIds,
  });

  final String id;
  final String name;
  final int position;
  final int createdAt;
  final List<String> playlistIds;
}

@immutable
final class HistoryEntry {
  const HistoryEntry({
    required this.id,
    required this.track,
    required this.playedAt,
  });

  final int id;
  final MusicInfo track;
  final DateTime playedAt;
}

@immutable
final class PersistedQueue {
  const PersistedQueue({
    required this.entries,
    this.activeEntryId,
    this.positionMs = 0,
    this.mode = PlayMode.order,
    this.context,
  });

  // Playback and signed audio URLs are session state, not part of a checkpoint.
  final List<PersistedQueueEntry> entries;
  final int? activeEntryId;
  final int positionMs;
  final PlayMode mode;
  final Map<String, Object?>? context;
}

@immutable
final class PersistedQueueEntry {
  const PersistedQueueEntry({required this.entryId, required this.track});

  final int entryId;
  final MusicInfo track;
}

enum DownloadState { queued, downloading, complete, failed }

@immutable
final class DownloadJobRecord {
  const DownloadJobRecord({
    required this.id,
    required this.track,
    required this.quality,
    this.state = DownloadState.queued,
    this.bytes = 0,
    this.totalBytes = 0,
    this.localPath,
    this.validator,
    this.updatedAt = 0,
  });

  final String id;
  final MusicInfo track;
  final AudioQuality quality;
  final DownloadState state;
  final int bytes;
  final int totalBytes;
  final String? localPath;
  final String? validator;
  final int updatedAt;

  factory DownloadJobRecord._fromRow(Row row) => DownloadJobRecord(
    id: row['id'] as String,
    track: _trackFromRow(row),
    quality: AudioQuality.fromKey(row['quality'] as String),
    state: DownloadState.values.byName(row['state'] as String),
    bytes: row['bytes'] as int,
    totalBytes: row['total_bytes'] as int,
    localPath: row['local_path'] as String?,
    validator: row['validator'] as String?,
    updatedAt: row['updated_at'] as int,
  );
}

@immutable
final class UserScriptRecord {
  const UserScriptRecord({
    required this.id,
    required this.metadata,
    required this.script,
    required this.contentHash,
    required this.createdAt,
  });

  final String id;
  final Map<String, Object?> metadata;
  final String script;
  final String contentHash;
  final int createdAt;

  factory UserScriptRecord._fromRow(Row row) => UserScriptRecord(
    id: row['id'] as String,
    metadata: _decodeMap(row['metadata_json']),
    script: row['script'] as String,
    contentHash: row['content_hash'] as String,
    createdAt: row['created_at'] as int,
  );
}
