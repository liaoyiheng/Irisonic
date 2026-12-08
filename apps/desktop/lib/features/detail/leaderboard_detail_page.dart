import 'package:material_ui/material_ui.dart';

import '../../core/async/cancel_token.dart';
import '../../core/model/catalog_models.dart';
import '../../core/model/music_info.dart';
import '../common/content_route.dart';
import '../common/content_sdk_queries.dart';
import '../common/content_services.dart';
import 'playlist_detail_page.dart';

/// Leaderboard detail page reusing [TrackCollectionDetailBody].
class LeaderboardDetailPage extends StatefulWidget {
  const LeaderboardDetailPage({super.key, required this.route});

  final LeaderboardDetailRoute route;

  @override
  State<LeaderboardDetailPage> createState() => _LeaderboardDetailPageState();
}

class _LeaderboardDetailPageState extends State<LeaderboardDetailPage> {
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
  void didUpdateWidget(LeaderboardDetailPage oldWidget) {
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
      final board = widget.route.board;
      final bangid = board.bangid.isNotEmpty ? board.bangid : board.id;
      final result = await ContentSdkQueries.fetchLeaderboardDetail(
        services.sdk,
        widget.route.effectiveSource,
        bangid,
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
        _error = '加载排行榜失败：$err';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final board = widget.route.board;
    final info = _detail.info;
    final title = (info.name?.isNotEmpty == true) ? info.name! : board.name;
    final cover = (info.img?.isNotEmpty == true) ? info.img : board.coverImg;
    final srcName = MusicSources.displayName(widget.route.effectiveSource);

    return TrackCollectionDetailBody(
      eyebrow: '排行榜 · $srcName${_detail.list.isNotEmpty ? ' · ${_detail.list.length} 首' : ''}',
      title: title,
      subtitle: info.author,
      description: info.desc,
      coverUrl: cover,
      tracks: _detail.list,
      loading: _loading,
      error: _error,
      onRetry: _load,
    );
  }
}
