import 'package:flutter/foundation.dart';

import '../model/catalog_models.dart';
import '../model/music_info.dart';

typedef JsonObject = Map<String, Object?>;

/// Imported custom source script metadata and source code.
@immutable
class UserScript {
  const UserScript({
    required this.id,
    required this.name,
    this.description = '',
    this.version = '',
    this.author = '',
    this.homepage = '',
    this.script = '',
    this.enabled = false,
    required this.createdAt,
  });

  final String id;
  final String name;
  final String description;
  final String version;
  final String author;
  final String homepage;
  final String script;
  final bool enabled;
  final int createdAt;

  UserScript copyWith({
    String? id,
    String? name,
    String? description,
    String? version,
    String? author,
    String? homepage,
    String? script,
    bool? enabled,
    int? createdAt,
  }) => UserScript(
    id: id ?? this.id,
    name: name ?? this.name,
    description: description ?? this.description,
    version: version ?? this.version,
    author: author ?? this.author,
    homepage: homepage ?? this.homepage,
    script: script ?? this.script,
    enabled: enabled ?? this.enabled,
    createdAt: createdAt ?? this.createdAt,
  );

  factory UserScript.fromJson(JsonObject json) => UserScript(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '',
    description: json['description'] as String? ?? '',
    version: json['version'] as String? ?? '',
    author: json['author'] as String? ?? '',
    homepage: json['homepage'] as String? ?? '',
    script: json['script'] as String? ?? '',
    enabled: json['enabled'] as bool? ?? false,
    createdAt: (json['createdAt'] as num?)?.toInt() ?? 0,
  );

  JsonObject toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'description': description,
    'version': version,
    'author': author,
    'homepage': homepage,
    'script': script,
    'enabled': enabled,
    'createdAt': createdAt,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UserScript &&
          id == other.id &&
          name == other.name &&
          description == other.description &&
          version == other.version &&
          author == other.author &&
          homepage == other.homepage &&
          script == other.script &&
          enabled == other.enabled &&
          createdAt == other.createdAt;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    description,
    version,
    author,
    homepage,
    script,
    enabled,
    createdAt,
  );
}

/// Runtime initialization state of the active [UserScript].
@immutable
class UserSourceStatus {
  const UserSourceStatus({
    this.activeScriptId,
    this.activeScriptName,
    this.initialized = false,
    this.errorMessage,
    this.supportedSources = const <String, List<String>>{},
  });

  static const UserSourceStatus idle = UserSourceStatus();

  final String? activeScriptId;
  final String? activeScriptName;
  final bool initialized;
  final String? errorMessage;
  final Map<String, List<String>> supportedSources;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UserSourceStatus &&
          activeScriptId == other.activeScriptId &&
          activeScriptName == other.activeScriptName &&
          initialized == other.initialized &&
          errorMessage == other.errorMessage &&
          _sourceMapEquals(supportedSources, other.supportedSources);

  @override
  int get hashCode => Object.hash(
    activeScriptId,
    activeScriptName,
    initialized,
    errorMessage,
    Object.hashAll(
      supportedSources.entries.map(
        (e) => Object.hash(e.key, Object.hashAll(e.value)),
      ),
    ),
  );
}

/// Bridge to the music-catalog SDK (search, playlists, leaderboards, lyrics).
abstract interface class CatalogPort {
  Future<JsonObject> dispatch(String action, [JsonObject params = const {}]);

  Future<void> dispose();
}

/// Bridge to the custom user-source script runtime for resolving stream URLs.
abstract interface class UserSourcePort {
  ValueListenable<UserSourceStatus> get status;

  Future<void> activate(UserScript script);
  Future<void> unload();
  Future<UserSourceStatus> awaitInitialized({Duration? timeout});
  bool supportsAction(String source, String action);
  Future<String?> getMusicUrl(MusicInfo track, String quality);
  Future<LyricData?> getLyricOverride(MusicInfo track);
  Future<String?> getPicOverride(MusicInfo track);
  Future<void> dispose();
}

bool _sourceMapEquals(
  Map<String, List<String>> a,
  Map<String, List<String>> b,
) {
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    final other = b[entry.key];
    if (other == null || !listEquals(entry.value, other)) return false;
  }
  return true;
}
