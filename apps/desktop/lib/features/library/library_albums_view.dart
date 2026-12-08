import 'package:material_ui/material_ui.dart';

import '../../core/audio/audio_port.dart';
import '../../core/sdk/catalog/catalog_parsers.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_motion.dart';
import '../../core/theme/liquid_typography.dart';
import '../common/content_route.dart';
import '../common/content_states.dart';
import '../common/cover_art.dart';
import 'library_controller.dart';

/// Library View 2: Responsive 4–6 column grid for Recently Added & Albums.
class LibraryAlbumsView extends StatelessWidget {
  const LibraryAlbumsView({
    super.key,
    required this.playback,
    this.isRecentlyAdded = false,
    this.onNavigate,
    this.padding = const EdgeInsets.fromLTRB(28, 64, 28, 112),
  });

  final PlaybackCommands playback;
  final bool isRecentlyAdded;
  final ValueChanged<ContentRoute>? onNavigate;
  final EdgeInsets padding;

  /// Responsive 4–6 column breakpoint rule by available content width.
  static int columnCountForWidth(double width) {
    if (width >= 1120) return 6;
    if (width >= 840) return 5;
    return 4;
  }

  @override
  Widget build(BuildContext context) {
    final controller = LibraryScope.of(context);
    final colors = LiquidColors.of(context);
    final albums = controller.deriveAlbums(sortByRecent: isRecentlyAdded);
    final title = isRecentlyAdded ? '最近添加' : '专辑';
    final subtitle = isRecentlyAdded
        ? '按最近收藏与入库顺序排列 · 共 ${albums.length} 张专辑'
        : '按专辑名称整理 · 共 ${albums.length} 张专辑';

    if (albums.isEmpty) {
      return ListView(
        padding: padding,
        children: <Widget>[
          _AlbumsHeader(title: title, subtitle: subtitle, colors: colors),
          const SizedBox(height: 24),
          ContentEmptyView(
            icon: isRecentlyAdded
                ? Icons.schedule_rounded
                : Icons.album_outlined,
            message: isRecentlyAdded ? '最近暂无新增内容' : '资料库暂无专辑',
            subtitle: '收藏歌曲或导入本地曲目后，将自动按专辑封面整理展示。',
          ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final innerWidth = (constraints.maxWidth - padding.horizontal).clamp(
          320.0,
          double.infinity,
        );
        final columns = columnCountForWidth(innerWidth);
        return CustomScrollView(
          slivers: <Widget>[
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                padding.left,
                padding.top,
                padding.right,
                18,
              ),
              sliver: SliverToBoxAdapter(
                child: _AlbumsHeader(
                  title: title,
                  subtitle: subtitle,
                  colors: colors,
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                padding.left,
                0,
                padding.right,
                padding.bottom,
              ),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisSpacing: 20,
                  crossAxisSpacing: 16,
                  childAspectRatio: 0.76,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) => _AlbumGridCard(
                    album: albums[index],
                    onOpen: () => _openAlbum(albums[index]),
                    onPlay: () => _playAlbum(albums[index]),
                  ),
                  childCount: albums.length,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  void _openAlbum(LibraryAlbumGroup album) {
    if (onNavigate != null) {
      onNavigate!(
        AlbumDetailRoute(
          CatalogAlbumSummary(
            id: album.id,
            name: album.name,
            artistName: album.artist,
            picUrl: album.coverUrl,
            trackCount: album.tracks.length,
            source: album.source,
          ),
        ),
      );
      return;
    }
    _playAlbum(album);
  }

  void _playAlbum(LibraryAlbumGroup album) {
    if (album.tracks.isEmpty) return;
    playback.dispatch(
      PlayCommand(
        track: album.tracks.first,
        queue: album.tracks,
        index: 0,
      ),
    );
  }
}

class _AlbumsHeader extends StatelessWidget {
  const _AlbumsHeader({
    required this.title,
    required this.subtitle,
    required this.colors,
  });

  final String title;
  final String subtitle;
  final LiquidColors colors;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          title,
          style: LiquidTypography.displayHero.copyWith(
            color: colors.labelPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: LiquidTypography.tabular(
            LiquidTypography.subhead.copyWith(color: colors.labelSecondary),
          ),
        ),
      ],
    );
  }
}

class _AlbumGridCard extends StatefulWidget {
  const _AlbumGridCard({
    required this.album,
    required this.onOpen,
    required this.onPlay,
  });

  final LibraryAlbumGroup album;
  final VoidCallback onOpen;
  final VoidCallback onPlay;

  @override
  State<_AlbumGridCard> createState() => _AlbumGridCardState();
}

class _AlbumGridCardState extends State<_AlbumGridCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onOpen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            AspectRatio(
              aspectRatio: 1,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: colors.separator, width: 0.6),
                    ),
                    child: CoverArt(
                      url: widget.album.coverUrl,
                      borderRadius: 12,
                      placeholderIcon: Icons.album_rounded,
                    ),
                  ),
                  AnimatedOpacity(
                    opacity: _hovered ? 1.0 : 0.0,
                    duration: LiquidMotion.fast,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        color: Colors.black.withValues(alpha: 0.22),
                      ),
                      child: Align(
                        alignment: Alignment.bottomRight,
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: _CardPlayButton(
                            accent: colors.accent,
                            onTap: widget.onPlay,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              widget.album.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: LiquidTypography.bodyMedium.copyWith(
                color: colors.labelPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    widget.album.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: LiquidTypography.caption.copyWith(
                      color: colors.labelSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '${widget.album.tracks.length} 首',
                  style: LiquidTypography.tabular(
                    LiquidTypography.micro.copyWith(
                      color: colors.labelTertiary,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CardPlayButton extends StatelessWidget {
  const _CardPlayButton({required this.accent, required this.onTap});

  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Tooltip(
        message: '立即播放专辑',
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: accent,
            shape: BoxShape.circle,
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.28),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: const Icon(
            Icons.play_arrow_rounded,
            size: 20,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}
