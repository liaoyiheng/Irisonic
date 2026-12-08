import 'package:material_ui/material_ui.dart';

import '../../core/async/cancel_token.dart';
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
import 'discover_widgets.dart';

/// Discover page with Hero Banner carousel, 3x4 chart grid, and genre tiles.
class DiscoverPage extends StatefulWidget {
  const DiscoverPage({super.key});

  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<DiscoverPage> {
  ContentServices? _services;
  CancelToken? _cancelToken;
  int _loadGeneration = 0;

  bool _loading = true;
  String? _error;
  List<CatalogAlbumSummary> _heroAlbums = const <CatalogAlbumSummary>[];
  List<LeaderboardItem> _boards = const <LeaderboardItem>[];
  LeaderboardItem? _activeBoard;
  List<MusicInfo> _chartTracks = const <MusicInfo>[];
  List<SongListTag> _tags = const <SongListTag>[];
  String? _selectedTagId;
  List<SongListItem> _tagPlaylists = const <SongListItem>[];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextServices = ContentScope.of(context).services;
    if (_services == nextServices) return;
    _services?.selectedSource.removeListener(_onSourceChanged);
    _services = nextServices;
    _services!.selectedSource.addListener(_onSourceChanged);
    _loadDiscover();
  }

  @override
  void dispose() {
    _services?.selectedSource.removeListener(_onSourceChanged);
    _cancelToken?.cancel();
    super.dispose();
  }

  void _onSourceChanged() {
    if (mounted) _loadDiscover();
  }

  Future<void> _loadDiscover() async {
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
      _selectedTagId = null;
      _tagPlaylists = const <SongListItem>[];
    });

    try {
      final spotlightFuture = services.catalog
          .discoverSpotlight(source, cancelToken: token)
          .catchError((Object _) => CatalogSpotlight(source: source));
      final boardsFuture = ContentSdkQueries.fetchLeaderboards(
        services.sdk,
        source,
        cancelToken: token,
      ).catchError((Object _) => const <LeaderboardItem>[]);
      final tagsFuture = ContentSdkQueries.fetchSongListTags(
        services.sdk,
        source,
        cancelToken: token,
      ).catchError((Object _) => const SongListTagsResult());

      final results = await Future.wait<Object>(<Future<Object>>[
        spotlightFuture,
        boardsFuture,
        tagsFuture,
      ]);
      if (!mounted || token.isCancelled || gen != _loadGeneration) return;

      final spotlight = results[0] as CatalogSpotlight;
      final boards = results[1] as List<LeaderboardItem>;
      final tagsResult = results[2] as SongListTagsResult;
      final flattenedTags = _flattenTags(tagsResult);
      final firstBoard = boards.isNotEmpty ? boards.first : null;

      List<MusicInfo> chartTracks = const <MusicInfo>[];
      if (firstBoard != null) {
        final detail = await ContentSdkQueries.fetchLeaderboardDetail(
          services.sdk,
          firstBoard.source,
          firstBoard.bangid.isNotEmpty ? firstBoard.bangid : firstBoard.id,
          cancelToken: token,
        ).catchError((Object _) => const SongListDetailResult());
        chartTracks = detail.list;
      }
      if (!mounted || token.isCancelled || gen != _loadGeneration) return;

      setState(() {
        _heroAlbums = spotlight.newAlbums.take(6).toList(growable: false);
        _boards = boards;
        _activeBoard = firstBoard;
        _chartTracks = chartTracks;
        _tags = flattenedTags;
        _loading = false;
      });
    } on CancelledException {
      return;
    } on Exception catch (err) {
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _loading = false;
        _error = '加载新发现内容失败：$err';
      });
    }
  }

  Future<void> _selectBoard(LeaderboardItem board) async {
    final services = _services;
    if (services == null || _activeBoard?.id == board.id && _activeBoard?.source == board.source) {
      return;
    }
    final token = _cancelToken ?? CancelToken();
    final gen = _loadGeneration;
    setState(() => _activeBoard = board);
    final detail = await ContentSdkQueries.fetchLeaderboardDetail(
      services.sdk,
      board.source,
      board.bangid.isNotEmpty ? board.bangid : board.id,
      cancelToken: token,
    ).catchError((Object _) => const SongListDetailResult());
    if (!mounted || token.isCancelled || gen != _loadGeneration) return;
    setState(() => _chartTracks = detail.list);
  }

  Future<void> _selectTag(SongListTag tag) async {
    final services = _services;
    if (services == null) return;
    final token = _cancelToken ?? CancelToken();
    final gen = _loadGeneration;
    final source = tag.source?.isNotEmpty == true
        ? tag.source!
        : (services.selectedSource.value == MusicSources.all
              ? MusicSources.wy
              : services.selectedSource.value);
    setState(() => _selectedTagId = tag.id);
    final page = await ContentSdkQueries.fetchSongListPage(
      services.sdk,
      source,
      tagId: tag.id,
      cancelToken: token,
    ).catchError((Object _) => SongListPageResult(source: source));
    if (!mounted || token.isCancelled || gen != _loadGeneration) return;
    setState(() => _tagPlaylists = page.list);
  }

  List<SongListTag> _flattenTags(SongListTagsResult result) {
    final out = <SongListTag>[...result.hotTag];
    final seen = out.map((t) => t.id).toSet();
    for (final group in result.tags) {
      for (final tag in group.list) {
        if (seen.add(tag.id)) out.add(tag);
      }
    }
    return out.take(15).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final scope = ContentScope.of(context);
    final colors = LiquidColors.of(context);
    return ListView(
      padding: contentPagePadding,
      children: <Widget>[
        _buildTopHeader(scope, colors),
        const SizedBox(height: 20),
        if (_loading)
          const ContentLoadingView(message: '正在加载精选与榜单...')
        else if (_error != null)
          ContentErrorView(message: _error!, onRetry: _loadDiscover)
        else
          ..._buildBody(scope, colors),
      ],
    );
  }

  Widget _buildTopHeader(ContentScope scope, LiquidColors colors) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      runSpacing: 12,
      children: <Widget>[
        Text(
          '新发现',
          style: LiquidTypography.displayHero.copyWith(color: colors.labelPrimary),
        ),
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

  List<Widget> _buildBody(ContentScope scope, LiquidColors colors) {
    final hasAny = _heroAlbums.isNotEmpty || _boards.isNotEmpty || _tags.isNotEmpty;
    if (!hasAny) {
      return <Widget>[
        ContentEmptyView(
          message: '暂无发现内容',
          actionLabel: '重新加载',
          onAction: _loadDiscover,
        ),
      ];
    }

    return <Widget>[
      if (_heroAlbums.isNotEmpty) ...<Widget>[
        DiscoverHeroCarousel(
          albums: _heroAlbums,
          onSelectAlbum: (album) => scope.onNavigate(AlbumDetailRoute(album)),
        ),
        const SizedBox(height: 28),
      ],
      if (_boards.isNotEmpty) ...<Widget>[
        _buildChartSectionHeader(scope, colors),
        const SizedBox(height: 10),
        _buildBoardChips(colors),
        const SizedBox(height: 12),
        HotChartGrid(tracks: _chartTracks),
        const SizedBox(height: 28),
      ],
      if (_tags.isNotEmpty) ...<Widget>[
        Text(
          '流派与心情',
          style: LiquidTypography.sectionTitle.copyWith(color: colors.labelPrimary),
        ),
        const SizedBox(height: 12),
        GenreTileGrid(
          tags: _tags,
          selectedTagId: _selectedTagId,
          onSelectTag: _selectTag,
        ),
      ],
      if (_tagPlaylists.isNotEmpty) ...<Widget>[
        const SizedBox(height: 24),
        ShelfSection(
          title: '标签歌单',
          height: 226,
          itemCount: _tagPlaylists.length,
          itemBuilder: (context, index) {
            final item = _tagPlaylists[index];
            return SquareMediaTile(
              title: item.name,
              subtitle: item.author.isEmpty ? '精选歌单' : item.author,
              imageUrl: item.img,
              onTap: () => scope.onNavigate(PlaylistDetailRoute.fromItem(item)),
            );
          },
        ),
      ],
    ];
  }

  Widget _buildChartSectionHeader(ContentScope scope, LiquidColors colors) {
    final board = _activeBoard;
    return Row(
      children: <Widget>[
        Text(
          '热门排行榜',
          style: LiquidTypography.sectionTitle.copyWith(color: colors.labelPrimary),
        ),
        const Spacer(),
        if (board != null)
          GestureDetector(
            onTap: () => scope.onNavigate(
              LeaderboardDetailRoute(source: board.source, board: board),
            ),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    '查看完整榜单',
                    style: LiquidTypography.subhead.copyWith(color: colors.accent),
                  ),
                  Icon(Icons.chevron_right_rounded, size: 18, color: colors.accent),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildBoardChips(LiquidColors colors) {
    return SizedBox(
      height: 32,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _boards.length.clamp(0, 10),
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final board = _boards[index];
          final active = _activeBoard?.id == board.id &&
              _activeBoard?.source == board.source;
          return GestureDetector(
            onTap: () => _selectBoard(board),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: active ? colors.accent : colors.secondarySurface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: active ? colors.accent : colors.separator,
                    width: 0.75,
                  ),
                ),
                child: Text(
                  board.name,
                  style: LiquidTypography.caption.copyWith(
                    color: active ? Colors.white : colors.labelPrimary,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
