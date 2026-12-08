import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/async/cancel_token.dart';
import '../../core/audio/audio_port.dart';
import '../../core/model/music_info.dart';
import '../../core/sdk/catalog/catalog_parsers.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_typography.dart';
import '../common/content_route.dart';
import '../common/content_services.dart';
import '../common/content_states.dart';
import '../common/shelf_section.dart';
import '../common/track_row.dart';
import 'detail_hero.dart';

/// Album detail page with `tnum` track numbers (no per-row covers) and release footer.
class AlbumDetailPage extends StatefulWidget {
  const AlbumDetailPage({super.key, required this.route});

  final AlbumDetailRoute route;

  @override
  State<AlbumDetailPage> createState() => _AlbumDetailPageState();
}

class _AlbumDetailPageState extends State<AlbumDetailPage> {
  ContentServices? _services;
  CancelToken? _cancelToken;
  int _loadGeneration = 0;

  bool _loading = true;
  String? _error;
  CatalogAlbumDetail? _detail;
  List<CatalogAlbumSummary> _moreAlbums = const <CatalogAlbumSummary>[];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextServices = ContentScope.of(context).services;
    if (_services == nextServices) return;
    _services = nextServices;
    _load();
  }

  @override
  void didUpdateWidget(AlbumDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.route != widget.route) _load();
  }

  @override
  void dispose() {
    _cancelToken?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final services = _services;
    if (services == null) return;
    _cancelToken?.cancel();
    final token = CancelToken();
    _cancelToken = token;
    final gen = ++_loadGeneration;

    setState(() {
      _loading = true;
      _error = null;
      _moreAlbums = const <CatalogAlbumSummary>[];
    });

    try {
      final detail = await services.catalog.albumDetail(
        widget.route.seed,
        cancelToken: token,
      );
      if (!mounted || token.isCancelled || gen != _loadGeneration) return;
      setState(() {
        _detail = detail;
        _loading = false;
      });
      _loadMoreByArtist(detail.album, token, gen);
    } on CancelledException {
      return;
    } on Exception catch (err) {
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _loading = false;
        _error = '加载专辑详情失败：$err';
      });
    }
  }

  Future<void> _loadMoreByArtist(
    CatalogAlbumSummary album,
    CancelToken token,
    int gen,
  ) async {
    final services = _services;
    final artist = album.artistName.trim();
    if (services == null || artist.isEmpty) return;
    try {
      final page = await services.catalog.searchAlbums(
        album.source,
        artist,
        limit: 10,
        cancelToken: token,
      );
      if (!mounted || token.isCancelled || gen != _loadGeneration) return;
      final others = page.list
          .where((a) => a.id != album.id && a.name != album.name)
          .take(8)
          .toList(growable: false);
      setState(() => _moreAlbums = others);
    } on CancelledException {
      return;
    } on Exception {
      if (!mounted || token.isCancelled) return;
    }
  }

  void _playTracks(List<MusicInfo> tracks, {required bool shuffle}) {
    if (tracks.isEmpty) return;
    final playback = ContentScope.of(context).services.playback;
    final queue = List<MusicInfo>.of(tracks);
    if (shuffle) queue.shuffle(Random());
    playback.dispatch(PlayCommand(track: queue.first, queue: queue, index: 0));
  }

  @override
  Widget build(BuildContext context) {
    final scope = ContentScope.of(context);
    final colors = LiquidColors.of(context);
    final album = _detail?.album ?? widget.route.seed;
    final tracks = _detail?.tracks ?? const <MusicInfo>[];

    return CustomScrollView(
      slivers: <Widget>[
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(28, 60, 28, 16),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                DetailHorizontalHero(
                  eyebrow: _buildEyebrow(album, tracks),
                  title: album.name,
                  subtitle: album.artistName,
                  description: _detail?.description,
                  coverUrl: album.picUrl,
                  hasTracks: tracks.isNotEmpty,
                  onPlayAll: () => _playTracks(tracks, shuffle: false),
                  onShuffleAll: () => _playTracks(tracks, shuffle: true),
                  onSubtitleTap: album.artistName.isEmpty
                      ? null
                      : () => _openArtist(scope, album),
                ),
                const SizedBox(height: 18),
                Divider(height: 1, thickness: 0.5, color: colors.separator),
              ],
            ),
          ),
        ),
        ..._buildBodySlivers(scope, colors, album, tracks),
      ],
    );
  }

  void _openArtist(ContentScope scope, CatalogAlbumSummary album) {
    final id = album.artistId?.isNotEmpty == true
        ? album.artistId!
        : CatalogSyntheticId.fromName(album.artistName);
    scope.onNavigate(
      ArtistDetailRoute(
        CatalogArtistSummary(
          id: id,
          name: album.artistName,
          source: album.source,
        ),
      ),
    );
  }

  String _buildEyebrow(CatalogAlbumSummary album, List<MusicInfo> tracks) {
    final hasLossless = tracks.any((t) {
      final badge = t.highestQualityBadge();
      return badge == '无损' || badge == 'Hi-Res';
    });
    final parts = <String>[
      MusicSources.displayName(album.source),
      if (album.publishTime != null && album.publishTime!.isNotEmpty)
        album.publishTime!,
      if (hasLossless) '无损',
    ];
    return parts.join(' · ');
  }

  List<Widget> _buildBodySlivers(
    ContentScope scope,
    LiquidColors colors,
    CatalogAlbumSummary album,
    List<MusicInfo> tracks,
  ) {
    if (_loading) {
      return <Widget>[
        const SliverPadding(
          padding: EdgeInsets.fromLTRB(28, 0, 28, 108),
          sliver: SliverToBoxAdapter(
            child: ContentLoadingView(message: '正在加载专辑曲目...'),
          ),
        ),
      ];
    }
    if (_error != null) {
      return <Widget>[
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(28, 0, 28, 108),
          sliver: SliverToBoxAdapter(
            child: ContentErrorView(message: _error!, onRetry: _load),
          ),
        ),
      ];
    }

    return <Widget>[
      if (tracks.isEmpty)
        const SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: 28),
          sliver: SliverToBoxAdapter(child: ContentEmptyView(message: '专辑暂无曲目')),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          sliver: SliverList.builder(
            itemCount: tracks.length,
            itemBuilder: (context, index) => TrackRow(
              track: tracks[index],
              queue: tracks,
              index: index,
              variant: TrackRowVariant.album,
              trackNumber: index + 1,
              showHotDot: index < 2,
              showAlbumColumn: false,
            ),
          ),
        ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(28, 24, 28, 108),
        sliver: SliverToBoxAdapter(
          child: _buildFooter(scope, colors, album, tracks.length),
        ),
      ),
    ];
  }

  Widget _buildFooter(
    ContentScope scope,
    LiquidColors colors,
    CatalogAlbumSummary album,
    int trackCount,
  ) {
    final releaseInfo = <String>[
      if (album.publishTime != null && album.publishTime!.isNotEmpty)
        '发行日期：${album.publishTime}',
      if (trackCount > 0) '共 $trackCount 首歌曲',
      if (album.company != null && album.company!.isNotEmpty) album.company!,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (releaseInfo.isNotEmpty) ...<Widget>[
          Divider(height: 1, thickness: 0.5, color: colors.separator),
          const SizedBox(height: 16),
          Text(
            releaseInfo.join('  ·  '),
            style: LiquidTypography.tabular(
              LiquidTypography.caption.copyWith(color: colors.labelSecondary),
            ),
          ),
        ],
        if (_moreAlbums.isNotEmpty) ...<Widget>[
          const SizedBox(height: 28),
          ShelfSection(
            title: '更多 ${album.artistName} 作品',
            height: 226,
            itemCount: _moreAlbums.length,
            itemBuilder: (context, index) {
              final other = _moreAlbums[index];
              return SquareMediaTile(
                title: other.name,
                subtitle: other.publishTime ?? MusicSources.displayName(other.source),
                imageUrl: other.picUrl,
                onTap: () => scope.onNavigate(AlbumDetailRoute(other)),
              );
            },
          ),
        ],
      ],
    );
  }
}
