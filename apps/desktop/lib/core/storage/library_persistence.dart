part of 'library_repository.dart';

mixin _LibraryPersistence {
  AppDatabase get _db;
  int get _historyLimit;
  DateTime Function() get _clock;

  int get _now => _clock().millisecondsSinceEpoch;

  MusicInfo? getTrack(String id) {
    final rows = _db.select('SELECT wire_json FROM tracks WHERE id = ?', [id]);
    return rows.isEmpty ? null : _trackFromRow(rows.single);
  }

  String _storeTrack(MusicInfo track) {
    _nonBlank(track.id, 'track.id');
    _nonBlank(track.source, 'track.source');
    final wire = jsonEncode(track.toJson());
    _db.execute(
      '''INSERT INTO tracks (id, source, wire_json, updated_at) VALUES (?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET source = excluded.source, wire_json = excluded.wire_json,
      updated_at = excluded.updated_at''',
      [track.id, track.source, wire, _now],
    );
    return wire;
  }

  /// Repeated commits for the most recent track do not create history entries.
  void recordPlay(
    MusicInfo track, {
    DateTime? playedAt,
  }) => _db.runInTransaction(() {
    final mostRecent = _db.select(
      'SELECT track_id FROM history ORDER BY played_at DESC, id DESC LIMIT 1',
    );
    if (mostRecent.isEmpty || mostRecent.single['track_id'] != track.id) {
      _db.execute(
        'INSERT INTO history (track_id, wire_json, played_at) VALUES (?, ?, ?)',
        [
          track.id,
          _storeTrack(track),
          playedAt?.millisecondsSinceEpoch ?? _now,
        ],
      );
    }
    _db.execute(
      '''DELETE FROM history WHERE id IN (
      SELECT id FROM history ORDER BY played_at DESC, id DESC LIMIT -1 OFFSET ?
    )''',
      [_historyLimit],
    );
  });

  List<HistoryEntry> listHistory({int? limit}) {
    if (limit != null) RangeError.checkNotNegative(limit, 'limit');
    return _db
        .select(
          'SELECT * FROM history ORDER BY played_at DESC, id DESC LIMIT ?',
          [limit ?? _historyLimit],
        )
        .map(
          (row) => HistoryEntry(
            id: row['id'] as int,
            track: _trackFromRow(row),
            playedAt: DateTime.fromMillisecondsSinceEpoch(
              row['played_at'] as int,
              isUtc: true,
            ),
          ),
        )
        .toList(growable: false);
  }

  void clearHistory() => _db.execute('DELETE FROM history');

  void saveQueue(PersistedQueue queue) {
    final entries = List<PersistedQueueEntry>.of(queue.entries);
    final ids = entries.map((entry) => entry.entryId).toSet();
    if (ids.length != entries.length) {
      throw ArgumentError('Queue entry IDs must be unique');
    }
    if (queue.activeEntryId != null && !ids.contains(queue.activeEntryId)) {
      throw ArgumentError('Active entry must belong to the queue');
    }
    RangeError.checkNotNegative(queue.positionMs, 'positionMs');
    final context = queue.context;
    final contextJson = context == null
        ? null
        : jsonEncode(_persistentQueueContext(context));
    _db.runInTransaction(() {
      _db.execute('DELETE FROM queue_entries');
      for (final (position, entry) in entries.indexed) {
        _db.execute(
          'INSERT INTO queue_entries (entry_id, track_id, wire_json, position) VALUES (?, ?, ?, ?)',
          [entry.entryId, entry.track.id, _storeTrack(entry.track), position],
        );
      }
      _db.execute(
        '''INSERT INTO queue_state (singleton, active_entry_id, position_ms, mode, context_json)
        VALUES (1, ?, ?, ?, ?) ON CONFLICT(singleton) DO UPDATE SET
        active_entry_id = excluded.active_entry_id, position_ms = excluded.position_ms,
        mode = excluded.mode, context_json = excluded.context_json''',
        [
          queue.activeEntryId,
          queue.positionMs,
          _queueModeToWire(queue.mode),
          contextJson,
        ],
      );
    });
  }

  PersistedQueue? loadQueue() {
    final rows = _db.select('''SELECT s.active_entry_id, s.position_ms, s.mode, s.context_json, e.entry_id, e.wire_json
      FROM queue_state s LEFT JOIN queue_entries e ON 1 = 1
      WHERE s.singleton = 1 ORDER BY e.position, e.entry_id''');
    if (rows.isEmpty) return null;
    final state = rows.first;
    return PersistedQueue(
      entries: List.unmodifiable(
        rows
            .where((row) => row['entry_id'] != null)
            .map(
              (row) => PersistedQueueEntry(
                entryId: row['entry_id'] as int,
                track: _trackFromRow(row),
              ),
            ),
      ),
      activeEntryId: state['active_entry_id'] as int?,
      positionMs: state['position_ms'] as int,
      mode: _queueModeFromWire(state['mode'] as String),
      context: state['context_json'] == null
          ? null
          : _persistentQueueContext(_decodeMap(state['context_json'])),
    );
  }

  DownloadJobRecord? getDownloadJob(String id) {
    final rows = _db.select('SELECT * FROM download_jobs WHERE id = ?', [id]);
    return rows.isEmpty ? null : DownloadJobRecord._fromRow(rows.single);
  }

  List<DownloadJobRecord> listDownloadJobs({DownloadState? state}) {
    final order = 'ORDER BY updated_at DESC, id';
    final rows = state == null
        ? _db.select('SELECT * FROM download_jobs $order')
        : _db.select('SELECT * FROM download_jobs WHERE state = ? $order', [
            state.name,
          ]);
    return rows.map(DownloadJobRecord._fromRow).toList(growable: false);
  }

  DownloadJobRecord upsertDownloadJob(DownloadJobRecord job) =>
      _db.runInTransaction(() {
        _nonBlank(job.id, 'job.id');
        RangeError.checkNotNegative(job.bytes, 'job.bytes');
        RangeError.checkNotNegative(job.totalBytes, 'job.totalBytes');
        _db.execute(
          '''INSERT INTO download_jobs
      (id, track_id, wire_json, quality, state, bytes, total_bytes, local_path, validator, updated_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT(id) DO UPDATE SET
      track_id = excluded.track_id, wire_json = excluded.wire_json, quality = excluded.quality,
      state = excluded.state, bytes = excluded.bytes, total_bytes = excluded.total_bytes,
      local_path = excluded.local_path, validator = excluded.validator, updated_at = excluded.updated_at''',
          [
            job.id,
            job.track.id,
            _storeTrack(job.track),
            job.quality.key,
            job.state.name,
            job.bytes,
            job.totalBytes,
            job.localPath,
            job.validator,
            _now,
          ],
        );
        return getDownloadJob(job.id)!;
      });

  int failInterruptedDownloads() {
    _db.execute(
      '''UPDATE download_jobs SET state = ?, bytes = 0, total_bytes = 0,
      local_path = NULL, validator = NULL, updated_at = ? WHERE state = ?''',
      [DownloadState.failed.name, _now, DownloadState.downloading.name],
    );
    return _db.changedRows;
  }

  AudioEffectSettings? getTrackEq(String trackId) => _trackOverride(
    'track_eq',
    'settings_json',
    trackId,
    AudioEffectSettings.fromJson,
  )?.normalized();

  void setTrackEq(String trackId, AudioEffectSettings? settings) =>
      _putTrackOverride(
        'track_eq',
        'settings_json',
        trackId,
        settings?.normalized().toJson(),
      );

  LyricData? getCustomLyrics(String trackId) => _trackOverride(
    'custom_lyrics',
    'lyric_json',
    trackId,
    LyricData.fromJson,
  );

  void setCustomLyrics(String trackId, LyricData? lyrics) => _putTrackOverride(
    'custom_lyrics',
    'lyric_json',
    trackId,
    lyrics?.toJson(),
  );

  T? _trackOverride<T>(
    String table,
    String column,
    String id,
    T Function(Map<String, Object?>) decode,
  ) {
    final rows = _db.select('SELECT $column FROM $table WHERE track_id = ?', [
      id,
    ]);
    return rows.isEmpty ? null : decode(_decodeMap(rows.single[column]));
  }

  void _putTrackOverride(
    String table,
    String column,
    String id,
    Map<String, Object?>? value,
  ) {
    _nonBlank(id, 'trackId');
    if (value == null) {
      _db.execute('DELETE FROM $table WHERE track_id = ?', [id]);
      return;
    }
    _db.execute(
      '''INSERT INTO $table (track_id, $column, updated_at) VALUES (?, ?, ?)
      ON CONFLICT(track_id) DO UPDATE SET $column = excluded.$column, updated_at = excluded.updated_at''',
      [id, jsonEncode(value), _now],
    );
  }

  List<UserScriptRecord> listUserScripts() => _db
      .select('SELECT * FROM user_scripts ORDER BY created_at, id')
      .map(UserScriptRecord._fromRow)
      .toList(growable: false);

  void upsertUserScript(UserScriptRecord record, {bool activate = false}) =>
      _db.runInTransaction(() {
        _db.execute(
          '''INSERT INTO user_scripts (id, metadata_json, script, content_hash, created_at)
      VALUES (?, ?, ?, ?, ?) ON CONFLICT(id) DO UPDATE SET metadata_json = excluded.metadata_json,
      script = excluded.script, content_hash = excluded.content_hash''',
          [
            _nonBlank(record.id, 'id'),
            jsonEncode(record.metadata),
            record.script,
            record.contentHash,
            record.createdAt,
          ],
        );
        if (activate) _writeSetting(_activeScriptKey, record.id, 1);
      });

  String? get activeScriptId => getSetting<String>(_activeScriptKey);

  void setActiveScript(String? id) => _db.runInTransaction(() {
    if (id == null) {
      _clearActiveScript();
      return;
    }
    if (_db.select('SELECT 1 FROM user_scripts WHERE id = ?', [id]).isEmpty) {
      throw StateError('Cannot activate a missing script');
    }
    _writeSetting(_activeScriptKey, id, 1);
  });

  void deleteUserScript(String id) => _db.runInTransaction(() {
    if (activeScriptId == id) _clearActiveScript();
    _db.execute('DELETE FROM user_scripts WHERE id = ?', [id]);
  });

  void _clearActiveScript() =>
      _db.execute('DELETE FROM settings WHERE key = ?', [_activeScriptKey]);

  T? getSetting<T extends Object>(String key) {
    final rows = _db.select('SELECT value_json FROM settings WHERE key = ?', [
      key,
    ]);
    return rows.isEmpty ? null : _decodeValue<T>(rows.single['value_json']);
  }

  void putSetting(String key, Object? value, {int version = 1}) {
    _nonBlank(key, 'key');
    if (key == _activeScriptKey) {
      throw ArgumentError('Use setActiveScript to change the active script');
    }
    RangeError.checkValueInInterval(version, 1, 0x7fffffff, 'version');
    _rejectSecretKey(key);
    final encoded = jsonEncode(value);
    _rejectNestedSecrets(jsonDecode(encoded));
    _writeEncodedSetting(key, encoded, version);
  }

  void _writeSetting(String key, Object? value, int version) =>
      _writeEncodedSetting(key, jsonEncode(value), version);

  void _writeEncodedSetting(String key, String valueJson, int version) =>
      _db.execute(
        '''
    INSERT INTO settings (key, version, value_json, updated_at) VALUES (?, ?, ?, ?)
    ON CONFLICT(key) DO UPDATE SET version = excluded.version, value_json = excluded.value_json,
    updated_at = excluded.updated_at
  ''',
        [key, version, valueJson, _now],
      );

  T? getCache<T extends Object>(String key) {
    final rows = _db.select(
      'SELECT value_json FROM kv_cache WHERE key = ? AND expires_at > ?',
      [key, _now],
    );
    return rows.isEmpty ? null : _decodeValue<T>(rows.single['value_json']);
  }

  void putCache(String key, Object? value, {required Duration ttl}) {
    if (ttl <= Duration.zero) throw ArgumentError('Cache TTL must be positive');
    _db.execute(
      '''INSERT INTO kv_cache (key, value_json, expires_at) VALUES (?, ?, ?)
      ON CONFLICT(key) DO UPDATE SET value_json = excluded.value_json, expires_at = excluded.expires_at''',
      [
        _nonBlank(key, 'key'),
        jsonEncode(value),
        _clock().add(ttl).millisecondsSinceEpoch,
      ],
    );
  }

  int purgeExpiredCache() {
    _db.execute('DELETE FROM kv_cache WHERE expires_at <= ?', [_now]);
    return _db.changedRows;
  }

  List<String> getDislikeRules() => _db
      .select('SELECT rule FROM dislike_rules ORDER BY position, rule')
      .map((row) => row['rule'] as String)
      .toList(growable: false);

  void setDislikeRules(Iterable<String> rules) => _db.runInTransaction(() {
    clearDislikeRules();
    _appendDislikeRules(rules, 0);
  });

  void addDislikeRules(Iterable<String> rules) => _db.runInTransaction(() {
    final first =
        _db
                .select(
                  'SELECT coalesce(max(position), -1) + 1 AS next FROM dislike_rules',
                )
                .single['next']
            as int;
    _appendDislikeRules(rules, first);
  });

  void clearDislikeRules() => _db.execute('DELETE FROM dislike_rules');

  void _appendDislikeRules(Iterable<String> rules, int first) {
    for (final (offset, rule) in rules.indexed) {
      _db.execute(
        'INSERT INTO dislike_rules (rule, position) VALUES (?, ?) ON CONFLICT(rule) DO NOTHING',
        [_nonBlank(rule, 'rule'), first + offset],
      );
    }
  }
}

const _activeScriptKey = 'activeScriptId';
final _keySeparators = RegExp('[^a-z0-9]');

String _normalizeKey(String key) =>
    key.toLowerCase().replaceAll(_keySeparators, '');

void _rejectSecretKey(String key) {
  final normalized = _normalizeKey(key);
  const suffixes = {
    'authkey',
    'authcode',
    'authorizationcode',
    'authorization',
    'token',
    'password',
    'passphrase',
    'apikey',
    'privatekey',
    'secret',
    'credential',
    'credentials',
    'pairingcode',
  };
  if (suffixes.any(normalized.endsWith)) {
    throw ArgumentError('Credentials must be stored in the credential store');
  }
}

void _rejectNestedSecrets(Object? value) {
  if (value is List) {
    for (final item in value) {
      _rejectNestedSecrets(item);
    }
  } else if (value is Map<String, Object?>) {
    for (final entry in value.entries) {
      _rejectSecretKey(entry.key);
      _rejectNestedSecrets(entry.value);
    }
  }
}

T? _decodeValue<T extends Object>(Object? value) {
  final decoded = jsonDecode(value as String);
  if (decoded is T?) return decoded;
  throw FormatException('Stored value does not match $T');
}

Map<String, Object?> _persistentQueueContext(Map<String, Object?> value) => {
  for (final entry in value.entries)
    if (!_isTransientUrl(entry.key))
      entry.key: _persistentQueueValue(entry.value),
};

Object? _persistentQueueValue(Object? value) => switch (value) {
  Map<String, Object?> map => _persistentQueueContext(map),
  List<Object?> list => list.map(_persistentQueueValue).toList(growable: false),
  _ => value,
};

bool _isTransientUrl(String key) => const {
  'streamurl',
  'streamuri',
  'signedurl',
  'audiourl',
  'playurl',
  'playbackurl',
  'resolvedurl',
}.contains(_normalizeKey(key));

String _queueModeToWire(PlayMode mode) => switch (mode) {
  PlayMode.order => 'ORDER',
  PlayMode.shuffle => 'SHUFFLE',
  PlayMode.single => 'SINGLE',
  PlayMode.singleStop => 'SINGLE_STOP',
};

PlayMode _queueModeFromWire(String mode) => switch (mode.toUpperCase()) {
  'SHUFFLE' => PlayMode.shuffle,
  'SINGLE' => PlayMode.single,
  'SINGLE_STOP' => PlayMode.singleStop,
  _ => PlayMode.order,
};
