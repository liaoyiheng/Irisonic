import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/async/cancel_token.dart';
import '../../core/glass/liquid_buttons.dart';
import '../../core/glass/liquid_glass_surface.dart';
import '../../core/model/catalog_models.dart';
import '../../core/model/music_info.dart';
import '../../core/sdk/catalog/catalog_parsers.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_typography.dart';
import '../common/content_route.dart';
import '../common/content_sdk_queries.dart';
import '../common/content_services.dart';
import '../common/content_states.dart';
import '../common/shelf_section.dart';
import '../common/source_capsule_bar.dart';
import '../common/track_row.dart';
import 'search_widgets.dart';

/// Multi-source search page with debounced query, stale-response guard, and mode switch.
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final TextEditingController _queryController = TextEditingController();
  final List<String> _recentQueries = <String>[];

  ContentServices? _services;
  Timer? _debounceTimer;
  CancelToken? _hotToken;
  CancelToken? _searchToken;
  int _searchGeneration = 0;

  bool _onlineMode = true;
  bool _loading = false;
  String? _error;
  String _activeQuery = '';

  List<String> _hotKeywords = const <String>[];
  List<MusicInfo> _tracks = const <MusicInfo>[];
  List<CatalogAlbumSummary> _albums = const <CatalogAlbumSummary>[];
  List<CatalogArtistSummary> _artists = const <CatalogArtistSummary>[];
  List<SongListItem> _playlists = const <SongListItem>[];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextServices = ContentScope.of(context).services;
    if (_services == nextServices) return;
    _services?.selectedSource.removeListener(_onSourceChanged);
    _services = nextServices;
    _services!.selectedSource.addListener(_onSourceChanged);
    _loadHotSearch();
  }

  @override
  void dispose() {
    _services?.selectedSource.removeListener(_onSourceChanged);
    _debounceTimer?.cancel();
    _hotToken?.cancel();
    _searchToken?.cancel();
    _queryController.dispose();
    super.dispose();
  }

  void _onSourceChanged() {
    if (!mounted) return;
    _loadHotSearch();
    if (_activeQuery.isNotEmpty) {
      _executeSearch(_activeQuery);
    }
  }

  Future<void> _loadHotSearch() async {
    final services = _services;
    if (services == null) return;
    _hotToken?.cancel();
    final token = CancelToken();
    _hotToken = token;
    final source = services.selectedSource.value;
    try {
      final words = await ContentSdkQueries.fetchHotSearch(
        services.sdk,
        source,
        cancelToken: token,
      );
      if (!mounted || token.isCancelled) return;
      setState(() => _hotKeywords = words.take(16).toList(growable: false));
    } on CancelledException {
      return;
    } on Exception {
      if (!mounted || token.isCancelled) return;
    }
  }

  void _onQueryChanged(String value) {
    _debounceTimer?.cancel();
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      _cancelActiveSearch();
      setState(() {
        _activeQuery = '';
        _loading = false;
        _error = null;
      });
      return;
    }
    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) _executeSearch(trimmed);
    });
  }

  void _submitImmediate(String value) {
    _debounceTimer?.cancel();
    final trimmed = value.trim();
    if (trimmed.isEmpty) return;
    _executeSearch(trimmed);
  }

  void _applyKeyword(String keyword) {
    _queryController.text = keyword;
    _queryController.selection = TextSelection.fromPosition(
      TextPosition(offset: keyword.length),
    );
    _submitImmediate(keyword);
  }

  void _cancelActiveSearch() {
    _searchGeneration++;
    _searchToken?.cancel();
    _searchToken = null;
  }

  Future<void> _executeSearch(String query) async {
    final services = _services;
    if (services == null) return;
    _cancelActiveSearch();
    final gen = _searchGeneration;
    final token = CancelToken();
    _searchToken = token;
    final source = services.selectedSource.value;

    _recordRecent(query);
    setState(() {
      _activeQuery = query;
      _loading = true;
      _error = null;
    });

    try {
      final tracksFuture = ContentSdkQueries.searchTracks(
        services.sdk,
        source,
        query,
        cancelToken: token,
      ).catchError((Object _) => SearchMusicResult(source: source));
      final albumsFuture = services.catalog
          .searchAlbums(source, query, limit: 15, cancelToken: token)
          .catchError((Object _) => CatalogSearchPage<CatalogAlbumSummary>(source: source));
      final artistsFuture = services.catalog
          .searchArtists(source, query, limit: 15, cancelToken: token)
          .catchError((Object _) => CatalogSearchPage<CatalogArtistSummary>(source: source));
      final playlistsFuture = ContentSdkQueries.searchSongLists(
        services.sdk,
        source,
        query,
        cancelToken: token,
      ).catchError((Object _) => SongListPageResult(source: source));

      final results = await Future.wait<Object>(<Future<Object>>[
        tracksFuture,
        albumsFuture,
        artistsFuture,
        playlistsFuture,
      ]);

      if (!mounted || token.isCancelled || gen != _searchGeneration) return;

      final tracksRes = results[0] as SearchMusicResult;
      final albumsRes = results[1] as CatalogSearchPage<CatalogAlbumSummary>;
      final artistsRes = results[2] as CatalogSearchPage<CatalogArtistSummary>;
      final playlistsRes = results[3] as SongListPageResult;

      setState(() {
        _tracks = tracksRes.list;
        _albums = albumsRes.list;
        _artists = artistsRes.list;
        _playlists = playlistsRes.list;
        _loading = false;
      });
    } on CancelledException {
      return;
    } on Exception catch (err) {
      if (!mounted || gen != _searchGeneration) return;
      setState(() {
        _loading = false;
        _error = '搜索失败：$err';
      });
    }
  }

  void _recordRecent(String query) {
    _recentQueries.remove(query);
    _recentQueries.insert(0, query);
    if (_recentQueries.length > 10) {
      _recentQueries.removeRange(10, _recentQueries.length);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = ContentScope.of(context);
    final colors = LiquidColors.of(context);
    return CustomScrollView(
      slivers: <Widget>[
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(28, 60, 28, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _buildTopHeader(colors),
                const SizedBox(height: 16),
                if (!_onlineMode)
                  const ContentEmptyView(
                    icon: Icons.library_music_outlined,
                    message: '资料库将在 Wave D4 接入',
                    subtitle: '请切换至「在线音乐」检索全网曲库、专辑与艺人',
                  )
                else ...<Widget>[
                  _buildSearchControls(scope, colors),
                  const SizedBox(height: 24),
                  _buildOnlineHeaderAndShelves(scope, colors),
                ],
              ],
            ),
          ),
        ),
        if (_onlineMode && _activeQuery.isNotEmpty && !_loading && _error == null && _tracks.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(28, 0, 28, 108),
            sliver: SliverList.builder(
              itemCount: _tracks.length,
              itemBuilder: (context, index) => TrackRow(
                track: _tracks[index],
                queue: _tracks,
                index: index,
                variant: TrackRowVariant.playlist,
              ),
            ),
          )
        else
          const SliverPadding(
            padding: EdgeInsets.only(bottom: 108),
            sliver: SliverToBoxAdapter(child: SizedBox.shrink()),
          ),
      ],
    );
  }

  Widget _buildTopHeader(LiquidColors colors) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      runSpacing: 12,
      children: <Widget>[
        Text(
          '搜索',
          style: LiquidTypography.displayHero.copyWith(color: colors.labelPrimary),
        ),
        SearchModeSegment(
          onlineMode: _onlineMode,
          onChanged: (next) => setState(() => _onlineMode = next),
        ),
      ],
    );
  }

  Widget _buildSearchControls(ContentScope scope, LiquidColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        LiquidGlassSurface(
          tier: LiquidGlassRenderTier.matte,
          showShadow: false,
          borderRadius: BorderRadius.circular(14),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          child: Row(
            children: <Widget>[
              Icon(Icons.search_rounded, size: 18, color: colors.labelSecondary),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _queryController,
                  onChanged: _onQueryChanged,
                  onSubmitted: _submitImmediate,
                  style: LiquidTypography.body.copyWith(color: colors.labelPrimary),
                  decoration: InputDecoration(
                    hintText: '搜索歌曲、专辑、艺人或歌单...',
                    hintStyle: LiquidTypography.body.copyWith(color: colors.labelTertiary),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
              if (_queryController.text.isNotEmpty)
                LiquidIconButton(
                  icon: Icons.close_rounded,
                  tooltip: '清除搜索',
                  size: 26,
                  iconSize: 15,
                  onPressed: () {
                    _queryController.clear();
                    _onQueryChanged('');
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        ValueListenableBuilder<String>(
          valueListenable: scope.services.selectedSource,
          builder: (context, active, _) => SourceCapsuleBar(
            selectedSource: active,
            onSelect: (next) {
              if (scope.services.selectedSource.value != next) {
                scope.services.selectedSource.value = next;
              }
            },
          ),
        ),
      ],
    );
  }

  Widget _buildOnlineHeaderAndShelves(ContentScope scope, LiquidColors colors) {
    if (_activeQuery.isEmpty) {
      return SearchDiscoveryBody(
        recentQueries: _recentQueries,
        hotKeywords: _hotKeywords,
        onSelectKeyword: _applyKeyword,
        onClearRecent: () => setState(() => _recentQueries.clear()),
      );
    }
    if (_loading) return const ContentLoadingView(message: '正在搜索在线曲库...');
    if (_error != null) {
      return ContentErrorView(
        message: _error!,
        onRetry: () => _executeSearch(_activeQuery),
      );
    }

    final hasResults = _tracks.isNotEmpty ||
        _albums.isNotEmpty ||
        _artists.isNotEmpty ||
        _playlists.isNotEmpty;
    if (!hasResults) {
      return ContentEmptyView(
        icon: Icons.search_off_rounded,
        message: '未找到“$_activeQuery”相关结果',
        subtitle: '可尝试更换关键词或切换音源',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SearchTopSummarySection(
          tracks: _tracks,
          albums: _albums,
          artists: _artists,
          playlists: _playlists,
        ),
        if (_albums.isNotEmpty) ...<Widget>[
          const SizedBox(height: 26),
          _buildAlbumShelf(scope),
        ],
        if (_artists.isNotEmpty) ...<Widget>[
          const SizedBox(height: 26),
          _buildArtistShelf(scope),
        ],
        if (_playlists.isNotEmpty) ...<Widget>[
          const SizedBox(height: 26),
          _buildPlaylistShelf(scope),
        ],
        if (_tracks.isNotEmpty) ...<Widget>[
          const SizedBox(height: 26),
          Text(
            '歌曲',
            style: LiquidTypography.sectionTitle.copyWith(color: colors.labelPrimary),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _buildAlbumShelf(ContentScope scope) {
    return ShelfSection(
      title: '专辑',
      height: 226,
      itemCount: _albums.length,
      itemBuilder: (context, index) {
        final album = _albums[index];
        return SquareMediaTile(
          title: album.name,
          subtitle: album.artistName.isEmpty
              ? MusicSources.displayName(album.source)
              : album.artistName,
          imageUrl: album.picUrl,
          onTap: () => scope.onNavigate(AlbumDetailRoute(album)),
        );
      },
    );
  }

  Widget _buildArtistShelf(ContentScope scope) {
    return ShelfSection(
      title: '艺人',
      height: 204,
      itemCount: _artists.length,
      itemBuilder: (context, index) {
        final artist = _artists[index];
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

  Widget _buildPlaylistShelf(ContentScope scope) {
    return ShelfSection(
      title: '歌单',
      height: 226,
      itemCount: _playlists.length,
      itemBuilder: (context, index) {
        final item = _playlists[index];
        return SquareMediaTile(
          title: item.name,
          subtitle: item.author.isEmpty ? '在线歌单' : item.author,
          imageUrl: item.img,
          onTap: () => scope.onNavigate(PlaylistDetailRoute.fromItem(item)),
        );
      },
    );
  }
}
