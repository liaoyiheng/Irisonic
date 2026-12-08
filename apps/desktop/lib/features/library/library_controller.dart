import 'dart:math';
import 'package:material_ui/material_ui.dart';
import '../../core/audio/audio_port.dart';
import '../../core/model/catalog_models.dart';
import '../../core/model/music_info.dart';
import '../common/content_route.dart';
import '../shell/shell_nav_state.dart';

/// Sortable columns for the Library Songs table.
enum LibrarySortColumn {
  title('标题'), artist('艺人'), album('专辑'), source('来源'), duration('时长');
  const LibrarySortColumn(this.label);
  final String label;
}

/// Lifecycle state for a local download item.
enum DownloadJobStatus { downloading, paused, completed, failed }

String libraryTrackKey(MusicInfo track) => '${track.source}:${track.id}';

String formatByteSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

int parseIntervalSeconds(String? interval) {
  if (interval == null || interval.trim().isEmpty) return 0;
  var total = 0;
  for (final part in interval.trim().split(':')) {
    final parsed = int.tryParse(part);
    if (parsed == null) return 0;
    total = total * 60 + parsed;
  }
  return total;
}

/// Dispatches ordered or shuffled queue playback to [playback].
void dispatchLibraryPlayback(
  PlaybackCommands playback, List<MusicInfo> tracks, {int index = 0, bool shuffle = false}) {
  if (tracks.isEmpty) return;
  final queue = shuffle ? (List<MusicInfo>.of(tracks)..shuffle(Random())) : tracks;
  final i = shuffle ? 0 : index.clamp(0, queue.length - 1);
  playback.dispatch(PlayCommand(track: queue[i], queue: queue, index: i));
}

/// Pure multi-selection reducer supporting single, Ctrl-toggle, and Shift-range clicks.
({Set<String> selected, int? anchor}) computeLibrarySelection({
  required List<MusicInfo> songs, required int index, required Set<String> current,
  required int? anchor, required bool shiftPressed, required bool ctrlPressed,
}) {
  final key = libraryTrackKey(songs[index]);
  if (shiftPressed && anchor != null) {
    final lo = min(anchor, index).clamp(0, songs.length - 1);
    final hi = max(anchor, index).clamp(0, songs.length - 1);
    return (selected: songs.sublist(lo, hi + 1).map(libraryTrackKey).toSet(), anchor: anchor);
  }
  if (ctrlPressed) {
    final next = Set<String>.of(current);
    if (!next.remove(key)) next.add(key);
    return (selected: next, anchor: index);
  }
  return (selected: <String>{key}, anchor: index);
}

@immutable
class LibraryPinItem {
  const LibraryPinItem({
    required this.id, required this.title, this.subtitle = '', this.coverUrl,
    this.type = LibraryPinType.localPlaylist, required this.targetId,
    this.source, this.tapAction = PinTapAction.open, this.position = 0,
  });
  factory LibraryPinItem.fromPin(LibraryPin p, {int position = 0}) => LibraryPinItem(
    id: p.id, title: p.title, subtitle: p.subtitle, coverUrl: p.coverUrl,
    type: p.type, targetId: p.targetId, source: p.source, tapAction: p.tapAction, position: position,
  );
  final String id, title, subtitle, targetId;
  final String? coverUrl, source;
  final LibraryPinType type;
  final PinTapAction tapAction;
  final int position;
  LibraryPin toLibraryPin() => LibraryPin(
    id: id, title: title, subtitle: subtitle, coverUrl: coverUrl,
    type: type, targetId: targetId, source: source, tapAction: tapAction,
  );
  LibraryPinItem copyWith({
    String? title, String? subtitle, String? coverUrl, LibraryPinType? type,
    String? targetId, String? source, PinTapAction? tapAction, int? position,
  }) => LibraryPinItem(
    id: id, title: title ?? this.title, subtitle: subtitle ?? this.subtitle,
    coverUrl: coverUrl ?? this.coverUrl, type: type ?? this.type,
    targetId: targetId ?? this.targetId, source: source ?? this.source,
    tapAction: tapAction ?? this.tapAction, position: position ?? this.position,
  );
}

@immutable
class LibraryPlaylistSummary {
  const LibraryPlaylistSummary({
    required this.id, required this.name, this.isBuiltIn = false, this.folderId,
    this.source, this.sourceListId, this.coverUrl,
    this.tracks = const <MusicInfo>[], this.updatedAt = 0,
  });
  static const Object _unset = Object();
  final String id, name;
  final bool isBuiltIn;
  final String? folderId, source, sourceListId, coverUrl;
  final List<MusicInfo> tracks;
  final int updatedAt;
  int get trackCount => tracks.length;
  String? get effectiveCoverUrl => coverUrl ?? (tracks.isNotEmpty ? tracks.first.picUrl : null);
  LibraryPlaylistSummary copyWith({
    String? name, Object? folderId = _unset, String? coverUrl, List<MusicInfo>? tracks, int? updatedAt,
  }) => LibraryPlaylistSummary(
    id: id, name: name ?? this.name, isBuiltIn: isBuiltIn,
    folderId: identical(folderId, _unset) ? this.folderId : folderId as String?,
    source: source, sourceListId: sourceListId, coverUrl: coverUrl ?? this.coverUrl,
    tracks: tracks ?? this.tracks, updatedAt: updatedAt ?? this.updatedAt,
  );
}

@immutable
class LibraryFolderGroup {
  const LibraryFolderGroup({required this.id, required this.name, this.position = 0, this.isCollapsed = false});
  final String id, name;
  final int position;
  final bool isCollapsed;
  LibraryFolderGroup copyWith({String? name, int? position, bool? isCollapsed}) => LibraryFolderGroup(
    id: id, name: name ?? this.name, position: position ?? this.position, isCollapsed: isCollapsed ?? this.isCollapsed,
  );
}

@immutable
class DownloadedTrackItem {
  const DownloadedTrackItem({
    required this.id, required this.track, required this.filePath, required this.sizeBytes,
    this.quality = 'flac', this.bitrateKbps = 960,
    this.status = DownloadJobStatus.completed, this.progress = 1.0, this.completedAt = 0,
  });
  final String id, filePath, quality;
  final MusicInfo track;
  final int sizeBytes, bitrateKbps, completedAt;
  final DownloadJobStatus status;
  final double progress;
  String get formattedSize => formatByteSize(sizeBytes);
  bool get isActiveJob => status == DownloadJobStatus.downloading || status == DownloadJobStatus.paused;
  String get qualityBadge => switch (quality.toLowerCase()) {
    'flac24bit' => 'Hi-Res', 'flac' => 'FLAC', '320k' => '320k', '128k' => '128k', _ => quality.toUpperCase(),
  };
}

@immutable
class LibraryAlbumGroup {
  const LibraryAlbumGroup({
    required this.id, required this.name, required this.artist,
    this.coverUrl, this.source = MusicSources.wy, required this.tracks,
  });
  final String id, name, artist, source;
  final String? coverUrl;
  final List<MusicInfo> tracks;
}

@immutable
class LibraryArtistGroup {
  const LibraryArtistGroup({required this.name, this.coverUrl, required this.albums, required this.tracks});
  final String name;
  final String? coverUrl;
  final List<LibraryAlbumGroup> albums;
  final List<MusicInfo> tracks;
}

@immutable
class LibrarySnapshot {
  const LibrarySnapshot({
    this.pins = const <LibraryPinItem>[], this.folders = const <LibraryFolderGroup>[],
    this.playlists = const <LibraryPlaylistSummary>[], this.songs = const <MusicInfo>[],
    this.downloads = const <DownloadedTrackItem>[],
    this.sortColumn = LibrarySortColumn.title, this.sortAscending = true,
  });
  static const LibrarySnapshot empty = LibrarySnapshot();
  final List<LibraryPinItem> pins;
  final List<LibraryFolderGroup> folders;
  final List<LibraryPlaylistSummary> playlists;
  final List<MusicInfo> songs;
  final List<DownloadedTrackItem> downloads;
  final LibrarySortColumn sortColumn;
  final bool sortAscending;
  LibrarySnapshot copyWith({
    List<LibraryPinItem>? pins, List<LibraryFolderGroup>? folders,
    List<LibraryPlaylistSummary>? playlists, List<MusicInfo>? songs,
    List<DownloadedTrackItem>? downloads, LibrarySortColumn? sortColumn, bool? sortAscending,
  }) => LibrarySnapshot(
    pins: pins ?? this.pins, folders: folders ?? this.folders, playlists: playlists ?? this.playlists,
    songs: songs ?? this.songs, downloads: downloads ?? this.downloads,
    sortColumn: sortColumn ?? this.sortColumn, sortAscending: sortAscending ?? this.sortAscending,
  );
}

class LibraryBackendDelegates {
  const LibraryBackendDelegates({
    this.onSavePins, this.onSavePlaylist, this.onDeletePlaylist, this.onSaveFolder,
    this.onDeleteFolder, this.onRemoveSongs, this.onRemoveDownload, this.onRevealInExplorer,
  });
  final Future<void> Function(List<LibraryPinItem> pins)? onSavePins;
  final Future<void> Function(LibraryPlaylistSummary playlist)? onSavePlaylist;
  final Future<void> Function(String playlistId)? onDeletePlaylist;
  final Future<void> Function(LibraryFolderGroup folder)? onSaveFolder;
  final Future<void> Function(String folderId)? onDeleteFolder;
  final Future<void> Function(List<MusicInfo> removed)? onRemoveSongs;
  final Future<void> Function(String downloadId)? onRemoveDownload;
  final void Function(String filePath)? onRevealInExplorer;
}

/// Stateful controller powering all Library views with optional SQLite delegates.
class LibraryController extends ChangeNotifier {
  LibraryController({
    LibrarySnapshot? initialSnapshot,
    this.delegates = const LibraryBackendDelegates(),
  }) : _snapshot = initialSnapshot ?? buildSampleSnapshot();

  final LibraryBackendDelegates delegates;
  LibrarySnapshot _snapshot;
  int _idCounter = 1;

  LibrarySnapshot get snapshot => _snapshot;
  List<LibraryPinItem> get pins => _snapshot.pins;
  List<LibraryFolderGroup> get folders => _snapshot.folders;
  List<LibraryPlaylistSummary> get playlists => _snapshot.playlists;
  List<MusicInfo> get songs => _snapshot.songs;
  List<DownloadedTrackItem> get downloads => _snapshot.downloads;
  LibrarySortColumn get sortColumn => _snapshot.sortColumn;
  bool get sortAscending => _snapshot.sortAscending;
  LibraryPlaylistSummary get favoritesPlaylist =>
      _snapshot.playlists.where((l) => l.id == PlaylistIds.love).firstOrNull ??
      const LibraryPlaylistSummary(id: PlaylistIds.love, name: '我喜欢的音乐', isBuiltIn: true);

  void replaceSnapshot(LibrarySnapshot next) {
    _snapshot = next;
    notifyListeners();
  }

  bool addPin(LibraryPinItem item) {
    if (_snapshot.pins.length >= maxLibraryPins) return false;
    if (_snapshot.pins.any((p) => p.id == item.id || (p.type == item.type && p.targetId == item.targetId))) return false;
    _commitPins(<LibraryPinItem>[..._snapshot.pins, item]);
    return true;
  }
  void removePin(String pinId) => _commitPins(_snapshot.pins.where((p) => p.id != pinId).toList());
  void reorderPins(int fromIndex, int toIndex) {
    final list = _snapshot.pins;
    if (fromIndex < 0 || fromIndex >= list.length || toIndex < 0 || toIndex >= list.length || fromIndex == toIndex) return;
    final mutable = List<LibraryPinItem>.of(list);
    mutable.insert(toIndex, mutable.removeAt(fromIndex));
    _commitPins(mutable);
  }
  void updatePinAction(String pinId, PinTapAction action) =>
      _commitPins(_snapshot.pins.map((p) => p.id == pinId ? p.copyWith(tapAction: action) : p).toList());
  void triggerPin(LibraryPinItem pin, {required PlaybackCommands playback, ValueChanged<ContentRoute>? onNavigate}) {
    if (pin.tapAction == PinTapAction.open) {
      _openPinRoute(pin, onNavigate);
      return;
    }
    final tracks = _resolveTracksForPin(pin);
    if (tracks.isEmpty) {
      _openPinRoute(pin, onNavigate);
      return;
    }
    dispatchLibraryPlayback(playback, tracks, shuffle: pin.tapAction == PinTapAction.shuffle);
  }
  LibraryPlaylistSummary createPlaylist(String name, {String? folderId}) {
    final created = LibraryPlaylistSummary(
      id: 'pl_${DateTime.now().microsecondsSinceEpoch}_${_idCounter++}',
      name: name.trim().isEmpty ? '未命名歌单' : name.trim(),
      folderId: folderId, updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    _snapshot = _snapshot.copyWith(playlists: List<LibraryPlaylistSummary>.unmodifiable(<LibraryPlaylistSummary>[..._snapshot.playlists, created]));
    notifyListeners();
    delegates.onSavePlaylist?.call(created);
    return created;
  }
  void renamePlaylist(String id, String name) {
    if (name.trim().isNotEmpty) _mutatePlaylist(id, (p) => p.copyWith(name: name.trim()));
  }
  void deletePlaylist(String playlistId) {
    final target = _snapshot.playlists.where((p) => p.id == playlistId).firstOrNull;
    if (target == null || target.isBuiltIn) return;
    _snapshot = _snapshot.copyWith(
      playlists: List<LibraryPlaylistSummary>.unmodifiable(_snapshot.playlists.where((p) => p.id != playlistId)),
      pins: List<LibraryPinItem>.unmodifiable(_snapshot.pins.where((pin) => !(pin.type == LibraryPinType.localPlaylist && pin.targetId == playlistId))),
    );
    notifyListeners();
    delegates.onDeletePlaylist?.call(playlistId);
  }
  void movePlaylistToFolder(String playlistId, String? folderId) =>
      _mutatePlaylist(playlistId, (p) => p.isBuiltIn ? null : p.copyWith(folderId: folderId));
  LibraryFolderGroup createFolder(String name) {
    final folder = LibraryFolderGroup(
      id: 'fld_${DateTime.now().microsecondsSinceEpoch}_${_idCounter++}',
      name: name.trim().isEmpty ? '未命名文件夹' : name.trim(), position: _snapshot.folders.length,
    );
    _snapshot = _snapshot.copyWith(folders: List<LibraryFolderGroup>.unmodifiable(<LibraryFolderGroup>[..._snapshot.folders, folder]));
    notifyListeners();
    delegates.onSaveFolder?.call(folder);
    return folder;
  }
  void renameFolder(String id, String name) {
    if (name.trim().isNotEmpty) _mutateFolder(id, (f) => f.copyWith(name: name.trim()), persist: true);
  }
  void deleteFolder(String folderId) {
    _snapshot = _snapshot.copyWith(
      folders: List<LibraryFolderGroup>.unmodifiable(_snapshot.folders.where((f) => f.id != folderId)),
      playlists: List<LibraryPlaylistSummary>.unmodifiable(_snapshot.playlists.map((p) => p.folderId == folderId ? p.copyWith(folderId: null) : p)),
    );
    notifyListeners();
    delegates.onDeleteFolder?.call(folderId);
  }
  void toggleFolderCollapsed(String folderId) => _mutateFolder(folderId, (f) => f.copyWith(isCollapsed: !f.isCollapsed));
  void addTrackToPlaylist(String playlistId, MusicInfo track) {
    final key = libraryTrackKey(track);
    _mutatePlaylist(playlistId, (p) => p.tracks.any((t) => libraryTrackKey(t) == key) ? null : p.copyWith(tracks: List<MusicInfo>.unmodifiable(<MusicInfo>[track, ...p.tracks])));
  }
  void removeTrackFromPlaylist(String playlistId, String trackId, String source) => _mutatePlaylist(
    playlistId, (p) => p.copyWith(tracks: List<MusicInfo>.unmodifiable(p.tracks.where((t) => !(t.id == trackId && t.source == source)))),
  );
  bool isFavorite(MusicInfo track) => favoritesPlaylist.tracks.any((t) => libraryTrackKey(t) == libraryTrackKey(track));
  void toggleFavorite(MusicInfo track) => isFavorite(track)
      ? removeTrackFromPlaylist(PlaylistIds.love, track.id, track.source)
      : addTrackToPlaylist(PlaylistIds.love, track);
  void setSort(LibrarySortColumn column) {
    _snapshot = _snapshot.copyWith(sortColumn: column, sortAscending: _snapshot.sortColumn == column ? !_snapshot.sortAscending : true);
    notifyListeners();
  }
  List<MusicInfo> get sortedSongs {
    final list = List<MusicInfo>.of(_snapshot.songs);
    final dir = _snapshot.sortAscending ? 1 : -1;
    list.sort((a, b) => dir * switch (_snapshot.sortColumn) {
      LibrarySortColumn.title => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      LibrarySortColumn.artist => a.singer.toLowerCase().compareTo(b.singer.toLowerCase()),
      LibrarySortColumn.album => a.albumName.toLowerCase().compareTo(b.albumName.toLowerCase()),
      LibrarySortColumn.source => a.source.compareTo(b.source),
      LibrarySortColumn.duration => parseIntervalSeconds(a.interval).compareTo(parseIntervalSeconds(b.interval)),
    });
    return list;
  }
  void removeSongs(Set<String> trackKeys) {
    if (trackKeys.isEmpty) return;
    final removed = <MusicInfo>[];
    final kept = <MusicInfo>[];
    for (final s in _snapshot.songs) {
      (trackKeys.contains(libraryTrackKey(s)) ? removed : kept).add(s);
    }
    if (removed.isEmpty) return;
    _snapshot = _snapshot.copyWith(songs: List<MusicInfo>.unmodifiable(kept));
    notifyListeners();
    delegates.onRemoveSongs?.call(removed);
  }
  void removeDownload(String downloadId) {
    _snapshot = _snapshot.copyWith(downloads: List<DownloadedTrackItem>.unmodifiable(_snapshot.downloads.where((d) => d.id != downloadId)));
    notifyListeners();
    delegates.onRemoveDownload?.call(downloadId);
  }
  void revealInExplorer(String filePath) => delegates.onRevealInExplorer?.call(filePath);

  List<LibraryAlbumGroup> deriveAlbums({bool sortByRecent = false}) {
    final groups = _groupTracksByAlbum(_snapshot.songs, fallbackAlbum: '未知专辑');
    if (!sortByRecent) groups.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return groups;
  }

  List<LibraryArtistGroup> deriveArtists() {
    final byArtist = <String, List<MusicInfo>>{};
    for (final t in _snapshot.songs) {
      byArtist.putIfAbsent(t.singer.trim().isEmpty ? '未知艺人' : t.singer.trim(), () => <MusicInfo>[]).add(t);
    }
    final result = <LibraryArtistGroup>[
      for (final e in byArtist.entries)
        LibraryArtistGroup(
          name: e.key, coverUrl: e.value.first.picUrl, tracks: List<MusicInfo>.unmodifiable(e.value),
          albums: List<LibraryAlbumGroup>.unmodifiable(_groupTracksByAlbum(e.value, fallbackAlbum: '单曲', fixedArtist: e.key)),
        ),
    ];
    result.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return result;
  }

  List<LibraryAlbumGroup> _groupTracksByAlbum(List<MusicInfo> input, {required String fallbackAlbum, String? fixedArtist}) {
    final buckets = <String, List<MusicInfo>>{};
    for (final t in input) {
      final alb = t.albumName.trim().isEmpty ? fallbackAlbum : t.albumName.trim();
      final art = fixedArtist ?? (t.singer.trim().isEmpty ? '未知艺人' : t.singer.trim());
      buckets.putIfAbsent('${alb.toLowerCase()}::${art.toLowerCase()}', () => <MusicInfo>[]).add(t);
    }
    return <LibraryAlbumGroup>[
      for (final list in buckets.values)
        LibraryAlbumGroup(
          id: list.first.meta.albumId ?? 'name:${list.first.albumName.toLowerCase()}',
          name: list.first.albumName.trim().isEmpty ? fallbackAlbum : list.first.albumName.trim(),
          artist: fixedArtist ?? (list.first.singer.trim().isEmpty ? '未知艺人' : list.first.singer.trim()),
          coverUrl: list.first.picUrl, source: list.first.source, tracks: List<MusicInfo>.unmodifiable(list),
        ),
    ];
  }

  void _commitPins(List<LibraryPinItem> raw) {
    final reindexed = List<LibraryPinItem>.unmodifiable(<LibraryPinItem>[
      for (var i = 0; i < raw.length; i++) raw[i].copyWith(position: i),
    ]);
    _snapshot = _snapshot.copyWith(pins: reindexed);
    notifyListeners();
    delegates.onSavePins?.call(reindexed);
  }

  void _mutatePlaylist(String id, LibraryPlaylistSummary? Function(LibraryPlaylistSummary) update) {
    LibraryPlaylistSummary? modified;
    final next = _snapshot.playlists.map((p) {
      if (p.id != id) return p;
      final res = update(p);
      if (res == null) return p;
      return modified = res.copyWith(updatedAt: DateTime.now().millisecondsSinceEpoch);
    }).toList();
    if (modified == null) return;
    _snapshot = _snapshot.copyWith(playlists: List<LibraryPlaylistSummary>.unmodifiable(next));
    notifyListeners();
    delegates.onSavePlaylist?.call(modified!);
  }

  void _mutateFolder(String id, LibraryFolderGroup Function(LibraryFolderGroup) update, {bool persist = false}) {
    LibraryFolderGroup? modified;
    final next = _snapshot.folders.map((f) => f.id == id ? (modified = update(f)) : f).toList();
    if (modified == null) return;
    _snapshot = _snapshot.copyWith(folders: List<LibraryFolderGroup>.unmodifiable(next));
    notifyListeners();
    if (persist) delegates.onSaveFolder?.call(modified!);
  }

  void _openPinRoute(LibraryPinItem pin, ValueChanged<ContentRoute>? onNavigate) {
    if (onNavigate == null) return;
    final src = pin.source ?? MusicSources.wy;
    onNavigate(switch (pin.type) {
      LibraryPinType.onlinePlaylist => PlaylistDetailRoute(source: src, id: pin.targetId, name: pin.title, coverUrl: pin.coverUrl),
      LibraryPinType.leaderboard => LeaderboardDetailRoute(
        source: src, board: LeaderboardItem(id: pin.targetId, name: pin.title, bangid: pin.targetId, coverImg: pin.coverUrl, source: src),
      ),
      LibraryPinType.localPlaylist => DestinationRoute(
        pin.targetId == PlaylistIds.love ? ShellDestination.favorites : ShellDestination.allPlaylists,
      ),
    });
  }

  List<MusicInfo> _resolveTracksForPin(LibraryPinItem pin) {
    if (pin.type == LibraryPinType.localPlaylist) {
      final list = _snapshot.playlists.where((p) => p.id == pin.targetId).firstOrNull;
      if (list != null) return list.tracks;
    }
    return _snapshot.songs;
  }

  static LibrarySnapshot buildSampleSnapshot() {
    const tracks = <MusicInfo>[
      MusicInfo(id: 'lib_1', name: '夜曲', singer: '周杰伦', source: MusicSources.wy, interval: '03:46', meta: MusicMeta(albumId: 'alb_nov', albumName: '十一月的萧邦', qualitys: <QualityItem>[QualityItem(type: 'flac', size: '32.4 MB')])),
      MusicInfo(id: 'lib_2', name: '发如雪', singer: '周杰伦', source: MusicSources.wy, interval: '04:59', meta: MusicMeta(albumId: 'alb_nov', albumName: '十一月的萧邦', qualitys: <QualityItem>[QualityItem(type: 'flac', size: '38.1 MB')])),
      MusicInfo(id: 'lib_3', name: 'Starlight Glass', singer: 'Aurora', source: MusicSources.tx, interval: '04:12', meta: MusicMeta(albumId: 'alb_glass', albumName: 'Midnight Glass', qualitys: <QualityItem>[QualityItem(type: '320k', size: '9.8 MB')])),
    ];
    return LibrarySnapshot(
      pins: const <LibraryPinItem>[LibraryPinItem(id: 'pin_love', title: '我喜欢的音乐', subtitle: '内置红心歌单', type: LibraryPinType.localPlaylist, targetId: PlaylistIds.love, tapAction: PinTapAction.play)],
      folders: const <LibraryFolderGroup>[LibraryFolderGroup(id: 'fld_focus', name: '专注与氛围')],
      playlists: <LibraryPlaylistSummary>[
        LibraryPlaylistSummary(id: PlaylistIds.love, name: '我喜欢的音乐', isBuiltIn: true, tracks: <MusicInfo>[tracks[0], tracks[2]]),
        LibraryPlaylistSummary(id: 'pl_night', name: '深夜编码电台', folderId: 'fld_focus', tracks: <MusicInfo>[tracks[2]]),
      ],
      songs: tracks,
      downloads: <DownloadedTrackItem>[
        DownloadedTrackItem(id: 'dl_1', track: tracks[0], filePath: r'D:\Music\Irisonic\夜曲.flac', sizeBytes: 33973862, quality: 'flac', bitrateKbps: 980),
      ],
    );
  }
}

/// Inherited notifier exposing [LibraryController] to all Library views.
class LibraryScope extends InheritedNotifier<LibraryController> {
  const LibraryScope({super.key, required LibraryController controller, required super.child}) : super(notifier: controller);
  static LibraryController of(BuildContext context) {
    final controller = maybeOf(context);
    assert(controller != null, 'No LibraryScope found in widget tree');
    return controller!;
  }
  static LibraryController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LibraryScope>()?.notifier;
}
