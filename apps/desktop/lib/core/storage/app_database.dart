import 'dart:async';

import 'package:sqlite3/sqlite3.dart';

/// Owns one SQLite connection. Use it on the isolate that opened it.
final class AppDatabase {
  AppDatabase._(this._db);

  static const schemaVersion = 1;
  final Database _db;
  int _transactionDepth = 0;

  factory AppDatabase.open(String path) {
    final inMemory = path == ':memory:';
    final db = AppDatabase._(
      inMemory ? sqlite3.openInMemory() : sqlite3.open(path),
    );
    try {
      db.execute('PRAGMA busy_timeout = 5000');
      db.execute('PRAGMA foreign_keys = ON');
      if (!inMemory) db.execute('PRAGMA journal_mode = WAL');
      db.execute('PRAGMA synchronous = NORMAL');
      db.runInTransaction(db._migrate);
      return db;
    } catch (_) {
      db.dispose();
      rethrow;
    }
  }

  int get changedRows => _db.updatedRows;

  void execute(String sql, [List<Object?> parameters = const []]) =>
      _db.execute(sql, parameters);

  ResultSet select(String sql, [List<Object?> parameters = const []]) =>
      _db.select(sql, parameters);

  /// Nested calls use savepoints. The callback must complete synchronously.
  T runInTransaction<T>(T Function() action) {
    final nested = _transactionDepth != 0;
    final savepoint = 'app_transaction_$_transactionDepth';
    execute(nested ? 'SAVEPOINT $savepoint' : 'BEGIN IMMEDIATE');
    _transactionDepth++;
    try {
      final result = action();
      if (result is Future) {
        throw ArgumentError('Transactions must be synchronous');
      }
      execute(nested ? 'RELEASE $savepoint' : 'COMMIT');
      return result;
    } catch (_) {
      if (nested) {
        execute('ROLLBACK TO $savepoint');
        execute('RELEASE $savepoint');
      } else if (!_db.autocommit) {
        execute('ROLLBACK');
      }
      rethrow;
    } finally {
      _transactionDepth--;
    }
  }

  void dispose() => _db.close();

  void _migrate() {
    final version = select('PRAGMA user_version').single['user_version'] as int;
    if (version == schemaVersion) return;
    if (version != 0) {
      throw StateError('Unsupported library schema version: $version');
    }
    execute(_schemaV1);
    final now = DateTime.now().millisecondsSinceEpoch;
    execute(
      '''INSERT INTO playlists (id, name, builtin, position, updated_at)
        VALUES ('default', '默认列表', 1, -2, ?), ('love', '我的收藏', 1, -1, ?)''',
      [now, now],
    );
    execute('PRAGMA user_version = $schemaVersion');
  }
}

const _schemaV1 = '''
CREATE TABLE tracks (
  id TEXT PRIMARY KEY,
  source TEXT NOT NULL,
  wire_json TEXT NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE TABLE playlists (
  id TEXT PRIMARY KEY CHECK (id <> 'temp'),
  name TEXT NOT NULL,
  builtin INTEGER NOT NULL DEFAULT 0,
  source TEXT,
  source_list_id TEXT,
  cover_url TEXT,
  position INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL
);
CREATE TABLE playlist_tracks (
  playlist_id TEXT NOT NULL,
  track_id TEXT NOT NULL,
  position INTEGER NOT NULL,
  wire_json TEXT NOT NULL,
  PRIMARY KEY (playlist_id, track_id),
  FOREIGN KEY (playlist_id) REFERENCES playlists(id) ON DELETE CASCADE
);
CREATE INDEX playlist_tracks_order ON playlist_tracks(playlist_id, position, track_id);
CREATE TABLE folders (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  position INTEGER NOT NULL,
  created_at INTEGER NOT NULL
);
CREATE TABLE folder_items (
  folder_id TEXT NOT NULL,
  playlist_id TEXT NOT NULL UNIQUE CHECK (playlist_id NOT IN ('default', 'love', 'temp')),
  position INTEGER NOT NULL,
  PRIMARY KEY (folder_id, playlist_id),
  FOREIGN KEY (folder_id) REFERENCES folders(id) ON DELETE CASCADE,
  FOREIGN KEY (playlist_id) REFERENCES playlists(id) ON DELETE CASCADE
);
CREATE TABLE pins (
  id TEXT PRIMARY KEY,
  payload_json TEXT NOT NULL,
  position INTEGER NOT NULL
);
CREATE TABLE history (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  track_id TEXT NOT NULL,
  wire_json TEXT NOT NULL,
  played_at INTEGER NOT NULL
);
CREATE INDEX history_recent ON history(played_at DESC);
CREATE TABLE queue_state (
  singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
  active_entry_id INTEGER,
  position_ms INTEGER NOT NULL DEFAULT 0,
  mode TEXT NOT NULL DEFAULT 'order',
  context_json TEXT
);
CREATE TABLE queue_entries (
  entry_id INTEGER PRIMARY KEY,
  track_id TEXT NOT NULL,
  wire_json TEXT NOT NULL,
  position INTEGER NOT NULL
);
CREATE TABLE download_jobs (
  id TEXT PRIMARY KEY,
  track_id TEXT NOT NULL,
  wire_json TEXT NOT NULL,
  quality TEXT NOT NULL,
  state TEXT NOT NULL,
  bytes INTEGER NOT NULL DEFAULT 0,
  total_bytes INTEGER NOT NULL DEFAULT 0,
  local_path TEXT,
  validator TEXT,
  updated_at INTEGER NOT NULL
);
CREATE TABLE track_eq (
  track_id TEXT PRIMARY KEY,
  settings_json TEXT NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE TABLE custom_lyrics (
  track_id TEXT PRIMARY KEY,
  lyric_json TEXT NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE TABLE user_scripts (
  id TEXT PRIMARY KEY,
  metadata_json TEXT NOT NULL,
  script TEXT NOT NULL,
  content_hash TEXT NOT NULL,
  created_at INTEGER NOT NULL
);
CREATE TABLE settings (
  key TEXT PRIMARY KEY,
  version INTEGER NOT NULL DEFAULT 1,
  value_json TEXT NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE TABLE kv_cache (
  key TEXT PRIMARY KEY,
  value_json TEXT NOT NULL,
  expires_at INTEGER NOT NULL
);
CREATE INDEX kv_cache_expiry ON kv_cache(expires_at);
CREATE TABLE dislike_rules (
  rule TEXT PRIMARY KEY,
  position INTEGER NOT NULL
);
''';
