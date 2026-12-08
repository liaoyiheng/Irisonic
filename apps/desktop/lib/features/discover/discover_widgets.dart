import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/model/catalog_models.dart';
import '../../core/model/music_info.dart';
import '../../core/sdk/catalog/catalog_parsers.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_motion.dart';
import '../../core/theme/liquid_typography.dart';
import '../common/cover_art.dart';
import '../common/track_row.dart';

/// Auto-advancing wide Hero Banner carousel for Discover page.
class DiscoverHeroCarousel extends StatefulWidget {
  const DiscoverHeroCarousel({
    super.key,
    required this.albums,
    required this.onSelectAlbum,
  });

  final List<CatalogAlbumSummary> albums;
  final ValueChanged<CatalogAlbumSummary> onSelectAlbum;

  @override
  State<DiscoverHeroCarousel> createState() => _DiscoverHeroCarouselState();
}

class _DiscoverHeroCarouselState extends State<DiscoverHeroCarousel> {
  final PageController _controller = PageController();
  Timer? _autoTimer;
  int _currentIndex = 0;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _restartTimer();
  }

  @override
  void didUpdateWidget(DiscoverHeroCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.albums.length != widget.albums.length) {
      _currentIndex = 0;
      if (_controller.hasClients) _controller.jumpToPage(0);
      _restartTimer();
    }
  }

  @override
  void dispose() {
    _autoTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _restartTimer() {
    _autoTimer?.cancel();
    if (widget.albums.length <= 1) return;
    _autoTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!mounted || _hovered || !_controller.hasClients) return;
      final next = (_currentIndex + 1) % widget.albums.length;
      _controller.animateToPage(
        next,
        duration: LiquidMotion.regular,
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _stepPage(int delta) {
    if (!_controller.hasClients || widget.albums.isEmpty) return;
    final len = widget.albums.length;
    final target = (_currentIndex + delta + len) % len;
    _controller.animateToPage(
      target,
      duration: LiquidMotion.regular,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.albums.isEmpty) return const SizedBox.shrink();
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: SizedBox(
        height: 236,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Stack(
            children: <Widget>[
              PageView.builder(
                controller: _controller,
                itemCount: widget.albums.length,
                onPageChanged: (idx) => setState(() => _currentIndex = idx),
                itemBuilder: (context, idx) => _HeroSlide(
                  album: widget.albums[idx],
                  onTap: () => widget.onSelectAlbum(widget.albums[idx]),
                ),
              ),
              if (_hovered && widget.albums.length > 1) ...<Widget>[
                _CarouselArrow(isLeft: true, onTap: () => _stepPage(-1)),
                _CarouselArrow(isLeft: false, onTap: () => _stepPage(1)),
              ],
              if (widget.albums.length > 1)
                Positioned(
                  right: 18,
                  bottom: 16,
                  child: _PageDots(
                    count: widget.albums.length,
                    current: _currentIndex,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroSlide extends StatelessWidget {
  const _HeroSlide({required this.album, required this.onTap});

  final CatalogAlbumSummary album;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            CoverArt(url: album.picUrl, borderRadius: 20),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    Colors.black.withValues(alpha: 0.10),
                    Colors.black.withValues(alpha: 0.78),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 22,
              right: 96,
              bottom: 18,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.54),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.24),
                        width: 0.75,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      child: Text(
                        '新碟上架 · ${MusicSources.displayName(album.source)}',
                        style: LiquidTypography.micro.copyWith(color: Colors.white),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    album.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: LiquidTypography.sectionTitle.copyWith(color: Colors.white),
                  ),
                  if (album.artistName.isNotEmpty)
                    Text(
                      album.artistName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: LiquidTypography.body.copyWith(
                        color: Colors.white.withValues(alpha: 0.82),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CarouselArrow extends StatelessWidget {
  const _CarouselArrow({required this.isLeft, required this.onTap});

  final bool isLeft;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: isLeft ? 12 : null,
      right: isLeft ? null : 12,
      top: 0,
      bottom: 0,
      child: Center(
        child: GestureDetector(
          onTap: onTap,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.54),
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.24),
                width: 0.75,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Icon(
                isLeft ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
                size: 20,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PageDots extends StatelessWidget {
  const _PageDots({required this.count, required this.current});

  final int count;
  final int current;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (var i = 0; i < count; i++)
          Container(
            width: i == current ? 16 : 6,
            height: 6,
            margin: const EdgeInsets.only(left: 5),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: i == current ? 0.95 : 0.45),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
      ],
    );
  }
}

/// 3-column × 4-row hot chart track grid with `tnum` rankings.
class HotChartGrid extends StatelessWidget {
  const HotChartGrid({super.key, required this.tracks});

  final List<MusicInfo> tracks;

  @override
  Widget build(BuildContext context) {
    final visible = tracks.take(12).toList(growable: false);
    if (visible.isEmpty) return const SizedBox.shrink();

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
                child: _buildColumn(visible, c * rowsPerCol, rowsPerCol),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildColumn(List<MusicInfo> visible, int start, int count) {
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
            trackNumber: i + 1,
            showAlbumColumn: false,
          ),
        ],
      ],
    );
  }
}

/// Vibrant genre and mood color tile grid from SDK `getSongListTags`.
class GenreTileGrid extends StatelessWidget {
  const GenreTileGrid({
    super.key,
    required this.tags,
    required this.selectedTagId,
    required this.onSelectTag,
  });

  final List<SongListTag> tags;
  final String? selectedTagId;
  final ValueChanged<SongListTag> onSelectTag;

  static const List<List<Color>> _palettes = <List<Color>>[
    <Color>[Color(0xFFFA2D48), Color(0xFFFF6B81)],
    <Color>[Color(0xFF3A7BD5), Color(0xFF00D2FF)],
    <Color>[Color(0xFF6A11CB), Color(0xFF2575FC)],
    <Color>[Color(0xFF11998E), Color(0xFF38EF7D)],
    <Color>[Color(0xFFF7971E), Color(0xFFFFD200)],
    <Color>[Color(0xFFE53935), Color(0xFFE35D5B)],
    <Color>[Color(0xFF536976), Color(0xFF292E49)],
    <Color>[Color(0xFF8E2DE2), Color(0xFF4A00E0)],
  ];

  @override
  Widget build(BuildContext context) {
    if (tags.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = (constraints.maxWidth / 172).floor().clamp(2, 5);
        const spacing = 12.0;
        final tileW = (constraints.maxWidth - spacing * (cols - 1)) / cols;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: <Widget>[
            for (var i = 0; i < tags.length; i++)
              _GenreTile(
                tag: tags[i],
                width: tileW,
                palette: _palettes[i % _palettes.length],
                selected: tags[i].id == selectedTagId,
                onTap: () => onSelectTag(tags[i]),
              ),
          ],
        );
      },
    );
  }
}

class _GenreTile extends StatefulWidget {
  const _GenreTile({
    required this.tag,
    required this.width,
    required this.palette,
    required this.selected,
    required this.onTap,
  });

  final SongListTag tag;
  final double width;
  final List<Color> palette;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_GenreTile> createState() => _GenreTileState();
}

class _GenreTileState extends State<_GenreTile> {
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
        child: AnimatedScale(
          scale: _hovered ? 1.02 : 1.0,
          duration: LiquidMotion.fast,
          child: Container(
            width: widget.width,
            height: 76,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: widget.palette,
              ),
              borderRadius: BorderRadius.circular(14),
              border: widget.selected
                  ? Border.all(color: colors.labelPrimary, width: 2)
                  : null,
            ),
            alignment: Alignment.bottomLeft,
            child: Text(
              widget.tag.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: LiquidTypography.trackHeadline.copyWith(color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}
