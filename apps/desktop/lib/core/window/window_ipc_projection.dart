part of 'window_ipc_protocol.dart';

/// Allowlisted track metadata. The playback resolver never enters this DTO.
@immutable
class ProjectionTrack {
  const ProjectionTrack._({
    required this.id,
    required this.name,
    required this.singer,
    required this.albumName,
    required this.picUrl,
    required this.source,
    required this.interval,
  });

  final String id;
  final String name;
  final String singer;
  final String albumName;
  final String? picUrl;
  final String source;
  final String? interval;

  factory ProjectionTrack.fromTrack(MusicInfo track) => ProjectionTrack._(
    id: track.id,
    name: track.name,
    singer: track.singer,
    albumName: track.albumName,
    picUrl: _publicArtwork(track.picUrl),
    source: track.source,
    interval: track.interval,
  );

  factory ProjectionTrack.fromMap(Map<String, Object?> map) =>
      ProjectionTrack._(
        id: map._field<String>('id'),
        name: map._field<String>('name'),
        singer: map._field<String>('singer'),
        albumName: map._field<String>('albumName'),
        picUrl: _publicArtwork(map._optional<String>('picUrl')),
        source: map._field<String>('source'),
        interval: map._optional<String>('interval'),
      );

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'singer': singer,
    'albumName': albumName,
    'picUrl': picUrl,
    'source': source,
    'interval': interval,
  };

  static String? _publicArtwork(String? raw) {
    if (raw == null) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        uri.host.isEmpty ||
        !const {'http', 'https'}.contains(uri.scheme)) {
      return null;
    }
    return Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: uri.path,
    ).toString();
  }
}

@immutable
class ProjectionLyricSnapshot {
  ProjectionLyricSnapshot({
    required this.text,
    this.translation,
    this.romaji,
    this.nextLineText,
    this.timelineOffsetMs = 0,
    List<LyricWord> words = const [],
  }) : words = List.unmodifiable(words);

  final String text;
  final String? translation;
  final String? romaji;
  final String? nextLineText;
  final int timelineOffsetMs;
  final List<LyricWord> words;

  factory ProjectionLyricSnapshot.fromMap(Map<String, Object?> map) =>
      ProjectionLyricSnapshot(
        text: map._field<String>('text'),
        translation: map._optional<String>('translation'),
        romaji: map._optional<String>('romaji'),
        nextLineText: map._optional<String>('nextLineText'),
        timelineOffsetMs: map._field<int>('timelineOffsetMs'),
        words: map._field<List<Object?>>('words').map(_parseWord).toList(),
      );

  static LyricWord _parseWord(Object? raw) {
    final word = _readMap(raw);
    return LyricWord(
      startMs: word._integer('startMs', min: 0),
      durationMs: word._integer('durationMs', min: 0),
      text: word._field<String>('text'),
    );
  }

  Map<String, Object?> toMap() => {
    'text': text,
    'translation': translation,
    'romaji': romaji,
    'nextLineText': nextLineText,
    'timelineOffsetMs': timelineOffsetMs,
    'words': [
      for (final word in words)
        {
          'startMs': word.startMs,
          'durationMs': word.durationMs,
          'text': word.text,
        },
    ],
  };
}

@immutable
class ProjectionSnapshot {
  const ProjectionSnapshot._({
    required this.revision,
    required this.isPlaying,
    required this.isBuffering,
    required this.positionMs,
    required this.durationMs,
    required this.playMode,
    required this.volumePercent,
    required this.isFavorite,
    required this.currentIndex,
    required this.currentTrack,
    required this.queueWindow,
    required this.lyrics,
    required this.lyricsLocked,
  });

  static const maxQueueWindow = 50;
  final int revision;
  final bool isPlaying;
  final bool isBuffering;
  final int positionMs;
  final int durationMs;
  final PlayMode playMode;
  final int volumePercent;
  final bool isFavorite;

  /// Index in the primary engine's full queue.
  final int currentIndex;
  final ProjectionTrack? currentTrack;
  final List<ProjectionTrack> queueWindow;
  final ProjectionLyricSnapshot? lyrics;
  final bool lyricsLocked;

  factory ProjectionSnapshot.fromPlayback(
    PlaybackSnapshot snap, {
    ProjectionLyricSnapshot? lyrics,
    bool lyricsLocked = false,
  }) {
    final track = snap.currentTrack;
    final maxStart = (snap.queue.length - maxQueueWindow).clamp(
      0,
      snap.queue.length,
    );
    final start = (snap.currentIndex - maxQueueWindow ~/ 2).clamp(0, maxStart);
    return ProjectionSnapshot._(
      revision: snap.revision,
      positionMs: snap.positionMs,
      durationMs: snap.durationMs,
      isPlaying: snap.isPlaying,
      isBuffering: snap.isBuffering,
      playMode: snap.playMode,
      volumePercent: snap.volumePercent,
      isFavorite: snap.isFavorite,
      currentIndex: snap.currentIndex,
      currentTrack: track == null ? null : ProjectionTrack.fromTrack(track),
      queueWindow: List.unmodifiable(
        snap.queue
            .skip(start)
            .take(maxQueueWindow)
            .map(ProjectionTrack.fromTrack),
      ),
      lyrics: lyrics,
      lyricsLocked: lyricsLocked,
    );
  }

  factory ProjectionSnapshot.fromMap(Map<String, Object?> map) {
    final queue = map._field<List<Object?>>('queueWindow');
    if (queue.length > maxQueueWindow) {
      throw const FormatException('IPC queue window too large');
    }
    final mode = map._string('playMode');
    final playMode = PlayMode.values.where((m) => m.name == mode).firstOrNull;
    if (playMode == null) throw const FormatException('Invalid IPC play mode');
    return ProjectionSnapshot._(
      revision: map._integer('revision', min: 0),
      positionMs: map._integer('positionMs', min: 0),
      durationMs: map._integer('durationMs', min: 0),
      isPlaying: map._field<bool>('isPlaying'),
      isBuffering: map._field<bool>('isBuffering'),
      playMode: playMode,
      volumePercent: map._integer('volumePercent', min: 0, max: 100),
      isFavorite: map._field<bool>('isFavorite'),
      currentIndex: map._integer('currentIndex', min: -1),
      currentTrack: _readOptional(map['currentTrack'], ProjectionTrack.fromMap),
      queueWindow: List.unmodifiable(
        queue.map((item) => ProjectionTrack.fromMap(_readMap(item))),
      ),
      lyrics: _readOptional(map['lyrics'], ProjectionLyricSnapshot.fromMap),
      lyricsLocked: map._field<bool>('lyricsLocked'),
    );
  }

  ProjectionSnapshot withClock(WindowClock frame) => ProjectionSnapshot._(
    revision: revision,
    isPlaying: frame.playing,
    isBuffering: isBuffering,
    positionMs: frame.positionMs,
    durationMs: frame.durationMs,
    playMode: playMode,
    volumePercent: volumePercent,
    isFavorite: isFavorite,
    currentIndex: currentIndex,
    currentTrack: currentTrack,
    queueWindow: queueWindow,
    lyrics: lyrics,
    lyricsLocked: lyricsLocked,
  );

  Map<String, Object?> toMap() => {
    'revision': revision,
    'isPlaying': isPlaying,
    'isBuffering': isBuffering,
    'positionMs': positionMs,
    'durationMs': durationMs,
    'playMode': playMode.name,
    'volumePercent': volumePercent,
    'isFavorite': isFavorite,
    'currentIndex': currentIndex,
    'currentTrack': currentTrack?.toMap(),
    'queueWindow': queueWindow
        .map((track) => track.toMap())
        .toList(growable: false),
    'lyrics': lyrics?.toMap(),
    'lyricsLocked': lyricsLocked,
  };
}

T? _readOptional<T>(Object? raw, T Function(Map<String, Object?>) read) =>
    raw == null ? null : read(_readMap(raw));
