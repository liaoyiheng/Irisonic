import 'package:material_ui/material_ui.dart';

import '../../core/async/cancel_token.dart';
import '../../core/audio/audio_port.dart';
import '../../core/model/catalog_models.dart';
import '../../core/model/music_info.dart';
import '../../core/sdk/catalog/catalog_parsers.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_motion.dart';
import '../../core/theme/liquid_typography.dart';
import '../common/content_route.dart';
import '../common/content_sdk_queries.dart';
import '../common/content_services.dart';
import '../common/content_states.dart';
import '../common/cover_art.dart';
import '../common/shelf_section.dart';
import '../common/source_capsule_bar.dart';
import '../shell/shell_nav_state.dart';

/// Home page featuring LX multi-source switcher, quick resume, and media shelves.
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  ContentServices? _services;
  CancelToken? _cancelToken;
  int _loadGeneration = 0;
  bool _loading = true;
  String? _error;
  CatalogSpotlight _spotlight = const CatalogSpotlight();
  List<SongListItem> _playlists = const <SongListItem>[];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextServices = ContentScope.of(context).services;
    if (_services == nextServices) return;
    _services?.selectedSource.removeListener(_onSourceChanged);
    _services = nextServices;
    _services!.selectedSource.addListener(_onSourceChanged);
    _loadData();
  }

  @override
  void dispose() {
    _services?.selectedSource.removeListener(_onSourceChanged);
    _cancelToken?.cancel();
    super.dispose();
  }

  void _onSourceChanged() {
    if (mounted) _loadData();
  }

  Future<void> _loadData() async {
    final services = _services;
    if (services == null) return;
    _cancelToken?.cancel();
    final token = CancelToken();
    _cancelToken = token;
    final gen = ++_loadGeneration;
    final source = services.selectedSource.value;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final spotlightFuture = services.catalog
          .discoverSpotlight(source, cancelToken: token)
          .catchError((Object _) => CatalogSpotlight(source: source));
      final playlistsFuture = ContentSdkQueries.fetchSongListPage(
        services.sdk,
        source,
        cancelToken: token,
      ).catchError((Object _) => SongListPageResult(source: source));

      final results = await Future.wait<Object>(<Future<Object>>[
        spotlightFuture,
        playlistsFuture,
      ]);
      if (!mounted || token.isCancelled || gen != _loadGeneration) return;

      final spotlight = results[0] as CatalogSpotlight;
      final songListPage = results[1] as SongListPageResult;
      setState(() {
        _spotlight = spotlight;
        _playlists = songListPage.list;
        _loading = false;
      });
    } on CancelledException {
      return;
    } on Exception catch (err) {
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _loading = false;
        _error = '加载主页内容失败：$err';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = ContentScope.of(context);
    final colors = LiquidColors.of(context);
    return ListView(
      padding: contentPagePadding,
      children: <Widget>[
        _HomeTopBar(
          colors: colors,
          selectedSource: scope.services.selectedSource,
        ),
        const SizedBox(height: 20),
        _QuickResumeStrip(playback: scope.services.playback),
        if (_loading)
          const ContentLoadingView(message: '正在获取主页推荐...')
        else if (_error != null)
          ContentErrorView(message: _error!, onRetry: _loadData)
        else
          ..._buildContentShelves(scope),
      ],
    );
  }

  List<Widget> _buildContentShelves(ContentScope scope) {
    final hasAny = _playlists.isNotEmpty || _spotlight.isNotEmpty;
    if (!hasAny) {
      return <Widget>[
        ContentEmptyView(
          message: '暂无推荐内容',
          subtitle: '请切换上方音源或稍后重试',
          actionLabel: '重新加载',
          onAction: _loadData,
        ),
      ];
    }

    final editorialAlbums = _spotlight.newAlbums.take(8).toList(growable: false);
    final editorialTracks = _spotlight.newSongs.take(8).toList(growable: false);

    return <Widget>[
      if (editorialAlbums.isNotEmpty || editorialTracks.isNotEmpty) ...<Widget>[
        _buildEditorialShelf(scope, editorialAlbums, editorialTracks),
        const SizedBox(height: 28),
      ],
      if (_playlists.isNotEmpty) ...<Widget>[
        _buildPlaylistShelf(scope),
        const SizedBox(height: 28),
      ],
      if (_spotlight.newAlbums.isNotEmpty) ...<Widget>[
        _buildAlbumShelf(scope),
        const SizedBox(height: 28),
      ],
      if (_spotlight.hotArtists.isNotEmpty) _buildArtistShelf(scope),
    ];
  }

  Widget _buildEditorialShelf(
    ContentScope scope,
    List<CatalogAlbumSummary> albums,
    List<MusicInfo> tracks,
  ) {
    final useAlbums = albums.isNotEmpty;
    return ShelfSection(
      title: '精选推荐',
      height: 196,
      itemCount: useAlbums ? albums.length : tracks.length,
      onHeaderTap: () => scope.onNavigate(
        const DestinationRoute(ShellDestination.discover),
      ),
      itemBuilder: (context, index) {
        if (useAlbums) {
          final album = albums[index];
          return EditorialMediaCard(
            eyebrow: '专辑精选 · ${MusicSources.displayName(album.source)}',
            title: album.name,
            subtitle: album.artistName.isEmpty ? '热门专辑' : album.artistName,
            imageUrl: album.picUrl,
            onTap: () => scope.onNavigate(AlbumDetailRoute(album)),
          );
        }
        final track = tracks[index];
        return EditorialMediaCard(
          eyebrow: '新歌速递 · ${MusicSources.displayName(track.source)}',
          title: track.name,
          subtitle: track.singer,
          imageUrl: track.picUrl,
          onTap: () => scope.services.playback.dispatch(
            PlayCommand(track: track, queue: tracks, index: index),
          ),
        );
      },
    );
  }

  Widget _buildPlaylistShelf(ContentScope scope) {
    return ShelfSection(
      title: '热门歌单',
      height: 226,
      itemCount: _playlists.length,
      onHeaderTap: () => scope.onNavigate(
        const DestinationRoute(ShellDestination.discover),
      ),
      itemBuilder: (context, index) {
        final item = _playlists[index];
        return SquareMediaTile(
          title: item.name,
          subtitle: item.author.isEmpty
              ? MusicSources.displayName(item.source)
              : item.author,
          imageUrl: item.img,
          badge: MusicSources.shortBadge(item.source),
          onTap: () => scope.onNavigate(PlaylistDetailRoute.fromItem(item)),
        );
      },
    );
  }

  Widget _buildAlbumShelf(ContentScope scope) {
    final albums = _spotlight.newAlbums;
    return ShelfSection(
      title: '最新专辑',
      height: 226,
      itemCount: albums.length,
      itemBuilder: (context, index) {
        final album = albums[index];
        return SquareMediaTile(
          title: album.name,
          subtitle: album.artistName.isEmpty
              ? MusicSources.displayName(album.source)
              : album.artistName,
          imageUrl: album.picUrl,
          badge: MusicSources.shortBadge(album.source),
          onTap: () => scope.onNavigate(AlbumDetailRoute(album)),
        );
      },
    );
  }

  Widget _buildArtistShelf(ContentScope scope) {
    final artists = _spotlight.hotArtists;
    return ShelfSection(
      title: '热门艺人',
      height: 204,
      itemCount: artists.length,
      itemBuilder: (context, index) {
        final artist = artists[index];
        return SquareMediaTile(
          size: 148,
          circular: true,
          title: artist.name,
          subtitle: MusicSources.displayName(artist.source),
          imageUrl: artist.picUrl,
          onTap: () => scope.onNavigate(ArtistDetailRoute(artist)),
        );
      },
    );
  }
}

class _HomeTopBar extends StatelessWidget {
  const _HomeTopBar({
    required this.colors,
    required this.selectedSource,
  });

  final LiquidColors colors;
  final ValueNotifier<String> selectedSource;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      runSpacing: 12,
      children: <Widget>[
        Text(
          '主页',
          style: LiquidTypography.displayHero.copyWith(color: colors.labelPrimary),
        ),
        ValueListenableBuilder<String>(
          valueListenable: selectedSource,
          builder: (context, active, _) => SourceCapsuleBar(
            selectedSource: active,
            onSelect: (next) {
              if (selectedSource.value != next) {
                selectedSource.value = next;
              }
            },
          ),
        ),
      ],
    );
  }
}

class _QuickResumeStrip extends StatelessWidget {
  const _QuickResumeStrip({required this.playback});

  final PlaybackCommands playback;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<PlaybackSnapshot>(
      valueListenable: playback.snapshot,
      builder: (context, snapshot, _) {
        final tracks = _collectResumeTracks(snapshot);
        if (tracks.isEmpty) return const SizedBox.shrink();
        final colors = LiquidColors.of(context);
        return Padding(
          padding: const EdgeInsets.only(bottom: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '快速续播',
                style: LiquidTypography.sectionTitle.copyWith(
                  color: colors.labelPrimary,
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 68,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: tracks.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (context, index) {
                    final track = tracks[index];
                    final isCurrent = snapshot.currentTrack?.id == track.id &&
                        snapshot.currentTrack?.source == track.source;
                    return _QuickResumeCard(
                      track: track,
                      isCurrent: isCurrent,
                      isPlaying: isCurrent && snapshot.isPlaying,
                      onTap: () => playback.dispatch(
                        PlayCommand(track: track, queue: tracks, index: index),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  List<MusicInfo> _collectResumeTracks(PlaybackSnapshot snapshot) {
    final seen = <String>{};
    final result = <MusicInfo>[];
    void addTrack(MusicInfo? track) {
      if (track == null || track.id.isEmpty) return;
      if (seen.add('${track.source}:${track.id}')) {
        result.add(track);
      }
    }

    addTrack(snapshot.currentTrack);
    for (final item in snapshot.queue) {
      if (result.length >= 10) break;
      addTrack(item);
    }
    return result;
  }
}

class _QuickResumeCard extends StatefulWidget {
  const _QuickResumeCard({
    required this.track,
    required this.isCurrent,
    required this.isPlaying,
    required this.onTap,
  });

  final MusicInfo track;
  final bool isCurrent;
  final bool isPlaying;
  final VoidCallback onTap;

  @override
  State<_QuickResumeCard> createState() => _QuickResumeCardState();
}

class _QuickResumeCardState extends State<_QuickResumeCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: LiquidMotion.fast,
          width: 248,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: widget.isCurrent
                ? colors.accent.withValues(alpha: 0.12)
                : (_hovered
                      ? colors.tertiarySurface
                      : colors.secondarySurface),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: widget.isCurrent ? colors.accent.withValues(alpha: 0.4) : colors.separator,
              width: 0.75,
            ),
          ),
          child: Row(
            children: <Widget>[
              CoverArt(url: widget.track.picUrl, width: 50, height: 50, borderRadius: 8),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      widget.track.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: LiquidTypography.bodyMedium.copyWith(
                        color: widget.isCurrent ? colors.accent : colors.labelPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.track.singer.isEmpty ? '未知艺人' : widget.track.singer,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: LiquidTypography.caption.copyWith(color: colors.labelSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              if (widget.isCurrent)
                EqualizerBars(isPlaying: widget.isPlaying, color: colors.accent, size: 14)
              else
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.elevatedSurface.withValues(alpha: 0.9),
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.separator, width: 0.75),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(5),
                    child: Icon(Icons.play_arrow_rounded, size: 15, color: colors.labelPrimary),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
