import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/async/cancel_token.dart';
import '../../core/audio/audio_port.dart';
import '../../core/model/catalog_models.dart';
import '../../core/model/music_info.dart';
import '../../core/theme/liquid_colors.dart';
import '../common/content_route.dart';
import '../common/content_sdk_queries.dart';
import '../common/content_services.dart';
import '../common/content_states.dart';
import '../common/track_row.dart';
import 'detail_hero.dart';

/// Online playlist detail page with 44dp small covers and live track filtering.
class PlaylistDetailPage extends StatefulWidget {
  const PlaylistDetailPage({super.key, required this.route});

  final PlaylistDetailRoute route;

  @override
  State<PlaylistDetailPage> createState() => _PlaylistDetailPageState();
}

class _PlaylistDetailPageState extends State<PlaylistDetailPage> {
  ContentServices? _services;
  CancelToken? _cancelToken;
  int _loadGeneration = 0;

  bool _loading = true;
  String? _error;
  SongListDetailResult _detail = const SongListDetailResult();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextServices = ContentScope.of(context).services;
    if (_services == nextServices) return;
    _services = nextServices;
    _load();
  }

  @override
  void didUpdateWidget(PlaylistDetailPage oldWidget) {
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
      final result = await ContentSdkQueries.fetchSongListDetail(
        services.sdk,
        widget.route.source,
        widget.route.id,
        cancelToken: token,
      );
      if (!mounted || token.isCancelled || gen != _loadGeneration) return;
      setState(() {
        _detail = result;
        _loading = false;
      });
    } on CancelledException {
      return;
    } on Exception catch (err) {
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _loading = false;
        _error = '加载歌单详情失败：$err';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = _detail.info;
    final title = (info.name?.isNotEmpty == true) ? info.name! : widget.route.name;
    final author = (info.author?.isNotEmpty == true) ? info.author : widget.route.author;
    final cover = (info.img?.isNotEmpty == true) ? info.img : widget.route.coverUrl;
    final desc = (info.desc?.isNotEmpty == true) ? info.desc : widget.route.description;
    final playCount = (info.playCount?.isNotEmpty == true)
        ? info.playCount
        : widget.route.playCount;

    return TrackCollectionDetailBody(
      eyebrow: _buildEyebrow(widget.route.source, playCount, _detail.list.length),
      title: title,
      subtitle: author,
      description: desc,
      coverUrl: cover,
      tracks: _detail.list,
      loading: _loading,
      error: _error,
      onRetry: _load,
    );
  }

  String _buildEyebrow(String source, String? playCount, int trackCount) {
    final parts = <String>[
      '歌单',
      MusicSources.displayName(source),
      if (playCount != null && playCount.isNotEmpty) '播放 $playCount',
      if (trackCount > 0) '$trackCount 首',
    ];
    return parts.join(' · ');
  }
}

/// Shared lazy-list detail body for both playlists and leaderboards.
class TrackCollectionDetailBody extends StatefulWidget {
  const TrackCollectionDetailBody({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.coverUrl,
    required this.tracks,
    required this.loading,
    required this.onRetry,
    this.subtitle,
    this.description,
    this.error,
  });

  final String eyebrow;
  final String title;
  final String? subtitle;
  final String? description;
  final String? coverUrl;
  final List<MusicInfo> tracks;
  final bool loading;
  final String? error;
  final VoidCallback onRetry;

  @override
  State<TrackCollectionDetailBody> createState() =>
      _TrackCollectionDetailBodyState();
}

class _TrackCollectionDetailBodyState extends State<TrackCollectionDetailBody> {
  final TextEditingController _filterController = TextEditingController();
  String _filter = '';

  @override
  void dispose() {
    _filterController.dispose();
    super.dispose();
  }

  List<MusicInfo> get _filteredTracks {
    final q = _filter.trim().toLowerCase();
    if (q.isEmpty) return widget.tracks;
    return widget.tracks
        .where((t) =>
            t.name.toLowerCase().contains(q) ||
            t.singer.toLowerCase().contains(q) ||
            t.albumName.toLowerCase().contains(q))
        .toList(growable: false);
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
    final colors = LiquidColors.of(context);
    final filtered = _filteredTracks;

    return CustomScrollView(
      slivers: <Widget>[
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(28, 60, 28, 16),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                DetailHorizontalHero(
                  eyebrow: widget.eyebrow,
                  title: widget.title,
                  subtitle: widget.subtitle,
                  description: widget.description,
                  coverUrl: widget.coverUrl,
                  hasTracks: filtered.isNotEmpty,
                  onPlayAll: () => _playTracks(filtered, shuffle: false),
                  onShuffleAll: () => _playTracks(filtered, shuffle: true),
                ),
                const SizedBox(height: 20),
                DetailFilterField(
                  controller: _filterController,
                  onChanged: (v) => setState(() => _filter = v),
                ),
                const SizedBox(height: 10),
                Divider(height: 1, thickness: 0.5, color: colors.separator),
              ],
            ),
          ),
        ),
        ..._buildListSlivers(filtered),
      ],
    );
  }

  List<Widget> _buildListSlivers(List<MusicInfo> filtered) {
    if (widget.loading) {
      return <Widget>[
        const SliverPadding(
          padding: EdgeInsets.fromLTRB(28, 0, 28, 108),
          sliver: SliverToBoxAdapter(
            child: ContentLoadingView(message: '正在加载曲目列表...'),
          ),
        ),
      ];
    }
    if (widget.error != null) {
      return <Widget>[
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(28, 0, 28, 108),
          sliver: SliverToBoxAdapter(
            child: ContentErrorView(message: widget.error!, onRetry: widget.onRetry),
          ),
        ),
      ];
    }
    if (filtered.isEmpty) {
      return <Widget>[
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(28, 0, 28, 108),
          sliver: SliverToBoxAdapter(
            child: ContentEmptyView(
              message: _filter.trim().isEmpty ? '列表暂无曲目' : '未匹配到筛选曲目',
            ),
          ),
        ),
      ];
    }

    return <Widget>[
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(28, 4, 28, 108),
        sliver: SliverList.builder(
          itemCount: filtered.length,
          itemBuilder: (context, index) => TrackRow(
            track: filtered[index],
            queue: filtered,
            index: index,
            variant: TrackRowVariant.playlist,
          ),
        ),
      ),
    ];
  }
}
