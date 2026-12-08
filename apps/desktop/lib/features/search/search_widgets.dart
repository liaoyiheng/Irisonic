import 'package:material_ui/material_ui.dart';

import '../../core/audio/audio_port.dart';
import '../../core/glass/liquid_buttons.dart';
import '../../core/model/catalog_models.dart';
import '../../core/model/music_info.dart';
import '../../core/sdk/catalog/catalog_parsers.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_motion.dart';
import '../../core/theme/liquid_typography.dart';
import '../common/content_route.dart';
import '../common/content_services.dart';
import '../common/cover_art.dart';
import '../common/track_row.dart';

/// Top segmented control switching between `在线音乐` and `资料库`.
class SearchModeSegment extends StatelessWidget {
  const SearchModeSegment({
    super.key,
    required this.onlineMode,
    required this.onChanged,
  });

  final bool onlineMode;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.tertiarySurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.separator, width: 0.75),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _SegmentButton(
            label: '在线音乐',
            selected: onlineMode,
            colors: colors,
            onTap: () => onChanged(true),
          ),
          _SegmentButton(
            label: '资料库',
            selected: !onlineMode,
            colors: colors,
            onTap: () => onChanged(false),
          ),
        ],
      ),
    );
  }
}

class _SegmentButton extends StatelessWidget {
  const _SegmentButton({
    required this.label,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final LiquidColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: LiquidMotion.fast,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? colors.accent : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            label,
            style: LiquidTypography.caption.copyWith(
              color: selected ? Colors.white : colors.labelSecondary,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

/// Empty-query view displaying recent searches, hot keywords, and category tiles.
class SearchDiscoveryBody extends StatelessWidget {
  const SearchDiscoveryBody({
    super.key,
    required this.recentQueries,
    required this.hotKeywords,
    required this.onSelectKeyword,
    required this.onClearRecent,
  });

  final List<String> recentQueries;
  final List<String> hotKeywords;
  final ValueChanged<String> onSelectKeyword;
  final VoidCallback onClearRecent;

  static const List<(String, List<Color>)> _categories = <(String, List<Color>)>[
    ('流行热歌', <Color>[Color(0xFFFA2D48), Color(0xFFFF6B81)]),
    ('华语经典', <Color>[Color(0xFF3A7BD5), Color(0xFF00D2FF)]),
    ('欧美精选', <Color>[Color(0xFF6A11CB), Color(0xFF2575FC)]),
    ('轻音乐', <Color>[Color(0xFF11998E), Color(0xFF38EF7D)]),
    ('电子节奏', <Color>[Color(0xFF8E2DE2), Color(0xFF4A00E0)]),
    ('说唱潮流', <Color>[Color(0xFFF7971E), Color(0xFFFFD200)]),
    ('民谣吉他', <Color>[Color(0xFF2193B0), Color(0xFF6DD5ED)]),
    ('影视原声', <Color>[Color(0xFF536976), Color(0xFF292E49)]),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (recentQueries.isNotEmpty) ...<Widget>[
          Row(
            children: <Widget>[
              Text(
                '最近搜索',
                style: LiquidTypography.sectionTitle.copyWith(color: colors.labelPrimary),
              ),
              const Spacer(),
              LiquidCapsuleButton(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                onPressed: onClearRecent,
                child: const Text('清空'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _KeywordChips(items: recentQueries, onTap: onSelectKeyword, colors: colors),
          const SizedBox(height: 24),
        ],
        if (hotKeywords.isNotEmpty) ...<Widget>[
          Text(
            '热门搜索',
            style: LiquidTypography.sectionTitle.copyWith(color: colors.labelPrimary),
          ),
          const SizedBox(height: 10),
          _KeywordChips(items: hotKeywords, onTap: onSelectKeyword, colors: colors),
          const SizedBox(height: 24),
        ],
        Text(
          '浏览分类',
          style: LiquidTypography.sectionTitle.copyWith(color: colors.labelPrimary),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = (constraints.maxWidth / 172).floor().clamp(2, 4);
            const spacing = 12.0;
            final tileW = (constraints.maxWidth - spacing * (cols - 1)) / cols;
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: <Widget>[
                for (final (label, palette) in _categories)
                  _CategoryTile(
                    label: label,
                    width: tileW,
                    palette: palette,
                    onTap: () => onSelectKeyword(label),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _KeywordChips extends StatelessWidget {
  const _KeywordChips({
    required this.items,
    required this.onTap,
    required this.colors,
  });

  final List<String> items;
  final ValueChanged<String> onTap;
  final LiquidColors colors;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: <Widget>[
        for (final word in items)
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => onTap(word),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.secondarySurface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: colors.separator, width: 0.75),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Text(
                    word,
                    style: LiquidTypography.caption.copyWith(color: colors.labelPrimary),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.label,
    required this.width,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final double width;
  final List<Color> palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: width,
          height: 76,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: palette,
            ),
            borderRadius: BorderRadius.circular(14),
          ),
          alignment: Alignment.bottomLeft,
          child: Text(
            label,
            style: LiquidTypography.trackHeadline.copyWith(color: Colors.white),
          ),
        ),
      ),
    );
  }
}

/// Top Result card + 4 hot songs row in search results.
class SearchTopSummarySection extends StatelessWidget {
  const SearchTopSummarySection({
    super.key,
    required this.tracks,
    required this.albums,
    required this.artists,
    required this.playlists,
  });

  final List<MusicInfo> tracks;
  final List<CatalogAlbumSummary> albums;
  final List<CatalogArtistSummary> artists;
  final List<SongListItem> playlists;

  @override
  Widget build(BuildContext context) {
    final hotTracks = tracks.take(4).toList(growable: false);
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 720;
        final topCard = _TopResultCard(
          tracks: tracks,
          albums: albums,
          artists: artists,
          playlists: playlists,
        );
        final hotList = _HotSongsColumn(tracks: hotTracks, allTracks: tracks);

        if (!wide) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              topCard,
              if (hotTracks.isNotEmpty) ...<Widget>[
                const SizedBox(height: 20),
                hotList,
              ],
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(flex: 4, child: topCard),
            if (hotTracks.isNotEmpty) ...<Widget>[
              const SizedBox(width: 20),
              Expanded(flex: 6, child: hotList),
            ],
          ],
        );
      },
    );
  }
}

class _TopResultCard extends StatelessWidget {
  const _TopResultCard({
    required this.tracks,
    required this.albums,
    required this.artists,
    required this.playlists,
  });

  final List<MusicInfo> tracks;
  final List<CatalogAlbumSummary> albums;
  final List<CatalogArtistSummary> artists;
  final List<SongListItem> playlists;

  @override
  Widget build(BuildContext context) {
    final scope = ContentScope.of(context);
    final colors = LiquidColors.of(context);
    final resolved = _resolveTopTarget(scope);
    if (resolved == null) return const SizedBox.shrink();

    final (title, subtitle, typeLabel, imageUrl, circular, onTap) = resolved;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '最佳匹配',
          style: LiquidTypography.sectionTitle.copyWith(color: colors.labelPrimary),
        ),
        const SizedBox(height: 12),
        MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: colors.secondarySurface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: colors.separator, width: 0.75),
              ),
              child: Row(
                children: <Widget>[
                  CoverArt(
                    url: imageUrl,
                    width: 88,
                    height: 88,
                    borderRadius: circular ? 44 : 14,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: colors.accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            typeLabel,
                            style: LiquidTypography.micro.copyWith(color: colors.accent),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: LiquidTypography.sectionTitle.copyWith(color: colors.labelPrimary),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: LiquidTypography.subhead.copyWith(color: colors.labelSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  (String, String, String, String?, bool, VoidCallback)? _resolveTopTarget(
    ContentScope scope,
  ) {
    if (artists.isNotEmpty) {
      final a = artists.first;
      return (a.name, MusicSources.displayName(a.source), '艺人', a.picUrl, true, () => scope.onNavigate(ArtistDetailRoute(a)));
    }
    if (albums.isNotEmpty) {
      final al = albums.first;
      return (al.name, al.artistName, '专辑', al.picUrl, false, () => scope.onNavigate(AlbumDetailRoute(al)));
    }
    if (tracks.isNotEmpty) {
      final t = tracks.first;
      return (t.name, t.singer, '歌曲', t.picUrl, false, () => scope.services.playback.dispatch(PlayCommand(track: t, queue: tracks, index: 0)));
    }
    if (playlists.isNotEmpty) {
      final p = playlists.first;
      return (p.name, p.author, '歌单', p.img, false, () => scope.onNavigate(PlaylistDetailRoute.fromItem(p)));
    }
    return null;
  }
}

class _HotSongsColumn extends StatelessWidget {
  const _HotSongsColumn({required this.tracks, required this.allTracks});

  final List<MusicInfo> tracks;
  final List<MusicInfo> allTracks;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '热门歌曲',
          style: LiquidTypography.sectionTitle.copyWith(color: colors.labelPrimary),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < tracks.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(height: 4),
          TrackRow(
            track: tracks[i],
            queue: allTracks,
            index: i,
            variant: TrackRowVariant.compact,
            showAlbumColumn: false,
          ),
        ],
      ],
    );
  }
}
