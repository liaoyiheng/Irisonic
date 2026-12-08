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
import '../common/cover_art.dart';
import '../common/shelf_section.dart';
import '../common/track_row.dart';
import 'detail_hero.dart';

/// Artist detail page with hero banner, multi-column hot songs, and album shelves.
class ArtistDetailPage extends StatefulWidget {
  const ArtistDetailPage({super.key, required this.route});

  final ArtistDetailRoute route;

  @override
  State<ArtistDetailPage> createState() => _ArtistDetailPageState();
}

class _ArtistDetailPageState extends State<ArtistDetailPage> {
  ContentServices? _services;
  CancelToken? _cancelToken;
  int _loadGeneration = 0;

  bool _loading = true;
  String? _error;
  CatalogArtistDetail? _detail;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextServices = ContentScope.of(context).services;
    if (_services == nextServices) return;
    _services = nextServices;
    _load();
  }

  @override
  void didUpdateWidget(ArtistDetailPage oldWidget) {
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
    });

    try {
      final detail = await services.catalog.artistDetail(
        widget.route.seed,
        cancelToken: token,
      );
      if (!mounted || token.isCancelled || gen != _loadGeneration) return;
      setState(() {
        _detail = detail;
        _loading = false;
      });
    } on CancelledException {
      return;
    } on Exception catch (err) {
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _loading = false;
        _error = '加载艺人详情失败：$err';
      });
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
    final artist = _detail?.artist ?? widget.route.seed;
    final tracks = _detail?.hotTracks ?? const <MusicInfo>[];

    return ListView(
      padding: contentPagePadding,
      children: <Widget>[
        _ArtistHeroBanner(
          artist: artist,
          colors: colors,
          hasTracks: tracks.isNotEmpty,
          onPlayAll: () => _playTracks(tracks, shuffle: false),
          onShuffleAll: () => _playTracks(tracks, shuffle: true),
        ),
        const SizedBox(height: 24),
        if (_loading)
          const ContentLoadingView(message: '正在加载艺人作品...')
        else if (_error != null)
          ContentErrorView(message: _error!, onRetry: _load)
        else
          ..._buildSections(scope, colors),
      ],
    );
  }

  List<Widget> _buildSections(ContentScope scope, LiquidColors colors) {
    final tracks = _detail?.hotTracks ?? const <MusicInfo>[];
    final albums = _detail?.albums ?? const <CatalogAlbumSummary>[];
    final desc = _detail?.description?.trim() ?? '';

    if (tracks.isEmpty && albums.isEmpty && desc.isEmpty) {
      return <Widget>[const ContentEmptyView(message: '暂无艺人作品信息')];
    }

    final featuredAlbums = albums
        .where((a) => a.trackCount == 0 || a.trackCount >= 4)
        .toList(growable: false);
    final singlesAndEps = albums
        .where((a) => a.trackCount > 0 && a.trackCount < 4)
        .toList(growable: false);

    return <Widget>[
      if (tracks.isNotEmpty) ...<Widget>[
        Text(
          '热门歌曲',
          style: LiquidTypography.sectionTitle.copyWith(color: colors.labelPrimary),
        ),
        const SizedBox(height: 12),
        _ArtistHotTrackGrid(tracks: tracks),
        const SizedBox(height: 28),
      ],
      if (featuredAlbums.isNotEmpty) ...<Widget>[
        _buildAlbumShelf(scope, '精选专辑', featuredAlbums),
        const SizedBox(height: 28),
      ],
      if (singlesAndEps.isNotEmpty) ...<Widget>[
        _buildAlbumShelf(scope, '单曲与 EP', singlesAndEps),
        const SizedBox(height: 28),
      ],
      if (desc.isNotEmpty) ...<Widget>[
        Text(
          '艺人简介',
          style: LiquidTypography.sectionTitle.copyWith(color: colors.labelPrimary),
        ),
        const SizedBox(height: 8),
        Text(
          desc,
          style: LiquidTypography.body.copyWith(color: colors.labelSecondary),
        ),
      ],
    ];
  }

  Widget _buildAlbumShelf(
    ContentScope scope,
    String title,
    List<CatalogAlbumSummary> items,
  ) {
    return ShelfSection(
      title: title,
      height: 226,
      itemCount: items.length,
      itemBuilder: (context, index) {
        final album = items[index];
        return SquareMediaTile(
          title: album.name,
          subtitle: album.publishTime ?? MusicSources.displayName(album.source),
          imageUrl: album.picUrl,
          onTap: () => scope.onNavigate(AlbumDetailRoute(album)),
        );
      },
    );
  }
}

class _ArtistHeroBanner extends StatelessWidget {
  const _ArtistHeroBanner({
    required this.artist,
    required this.colors,
    required this.hasTracks,
    required this.onPlayAll,
    required this.onShuffleAll,
  });

  final CatalogArtistSummary artist;
  final LiquidColors colors;
  final bool hasTracks;
  final VoidCallback onPlayAll;
  final VoidCallback onShuffleAll;

  @override
  Widget build(BuildContext context) {
    final metaParts = <String>[
      MusicSources.displayName(artist.source),
      if (artist.albumCount > 0) '${artist.albumCount} 张专辑',
      if (artist.musicCount > 0) '${artist.musicCount} 首歌曲',
    ];

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            colors.accent.withValues(alpha: 0.16),
            colors.secondarySurface,
          ],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.separator, width: 0.75),
      ),
      child: Row(
        children: <Widget>[
          CoverArt(
            url: artist.picUrl,
            width: 132,
            height: 132,
            borderRadius: 66,
            placeholderIcon: Icons.person_rounded,
          ),
          const SizedBox(width: 24),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  metaParts.join(' · '),
                  style: LiquidTypography.tabular(
                    LiquidTypography.caption.copyWith(color: colors.labelSecondary),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  artist.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LiquidTypography.displayHero.copyWith(color: colors.labelPrimary),
                ),
                if (artist.alias != null && artist.alias!.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    artist.alias!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: LiquidTypography.subhead.copyWith(color: colors.labelSecondary),
                  ),
                ],
                const SizedBox(height: 16),
                DetailActionRow(
                  hasTracks: hasTracks,
                  onPlayAll: onPlayAll,
                  onShuffleAll: onShuffleAll,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ArtistHotTrackGrid extends StatelessWidget {
  const _ArtistHotTrackGrid({required this.tracks});

  final List<MusicInfo> tracks;

  @override
  Widget build(BuildContext context) {
    final visible = tracks.take(12).toList(growable: false);
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 900
            ? 3
            : (constraints.maxWidth >= 560 ? 2 : 1);
        final rowsPerCol = (visible.length / cols).ceil();
        const gap = 14.0;
        final colWidth = (constraints.maxWidth - gap * (cols - 1)) / cols;

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            for (var c = 0; c < cols; c++) ...<Widget>[
              if (c > 0) const SizedBox(width: gap),
              SizedBox(
                width: colWidth,
                child: _buildCol(visible, c * rowsPerCol, rowsPerCol),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildCol(List<MusicInfo> visible, int start, int count) {
    final end = (start + count).clamp(0, visible.length);
    return Column(
      children: <Widget>[
        for (var i = start; i < end; i++) ...<Widget>[
          if (i > start) const SizedBox(height: 4),
          TrackRow(
            track: visible[i],
            queue: visible,
            index: i,
            variant: TrackRowVariant.compact,
            showAlbumColumn: false,
          ),
        ],
      ],
    );
  }
}
