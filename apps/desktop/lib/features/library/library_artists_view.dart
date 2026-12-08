import 'package:material_ui/material_ui.dart';

import '../../core/audio/audio_port.dart';
import '../../core/glass/liquid_buttons.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_motion.dart';
import '../../core/theme/liquid_typography.dart';
import '../common/content_states.dart';
import '../common/cover_art.dart';
import '../common/track_row.dart';
import 'library_controller.dart';

/// Library View 3: 250dp Artist master list + right inline albums & tracks detail.
class LibraryArtistsView extends StatefulWidget {
  const LibraryArtistsView({
    super.key,
    required this.playback,
    this.padding = const EdgeInsets.fromLTRB(28, 64, 28, 112),
  });

  static const double masterPaneWidth = 250.0;

  final PlaybackCommands playback;
  final EdgeInsets padding;

  @override
  State<LibraryArtistsView> createState() => _LibraryArtistsViewState();
}

class _LibraryArtistsViewState extends State<LibraryArtistsView> {
  String? _selectedArtistName;

  @override
  Widget build(BuildContext context) {
    final controller = LibraryScope.of(context);
    final colors = LiquidColors.of(context);
    final artists = controller.deriveArtists();

    if (artists.isEmpty) {
      return Padding(
        padding: widget.padding,
        child: const ContentEmptyView(
          icon: Icons.person_outline_rounded,
          message: '资料库暂无艺人',
          subtitle: '添加或收藏歌曲后，将自动按艺人归类并展示完整专辑曲目。',
        ),
      );
    }

    final selected = artists.firstWhere(
      (a) => a.name == _selectedArtistName,
      orElse: () => artists.first,
    );

    return Row(
      children: <Widget>[
        SizedBox(
          width: LibraryArtistsView.masterPaneWidth,
          child: _ArtistMasterList(
            artists: artists,
            selectedName: selected.name,
            topPadding: widget.padding.top,
            bottomPadding: widget.padding.bottom,
            onSelect: (name) => setState(() => _selectedArtistName = name),
          ),
        ),
        Container(width: 1, color: colors.separator),
        Expanded(
          child: _ArtistInlineDetail(
            artist: selected,
            playback: widget.playback,
            padding: widget.padding,
          ),
        ),
      ],
    );
  }
}

class _ArtistMasterList extends StatelessWidget {
  const _ArtistMasterList({
    required this.artists, required this.selectedName,
    required this.topPadding, required this.bottomPadding, required this.onSelect,
  });

  final List<LibraryArtistGroup> artists;
  final String selectedName;
  final double topPadding, bottomPadding;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(12, topPadding, 12, bottomPadding),
      itemCount: artists.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text('艺人', style: LiquidTypography.sectionTitle.copyWith(color: colors.labelPrimary)),
                ),
                Text(
                  '${artists.length}',
                  style: LiquidTypography.tabular(LiquidTypography.caption.copyWith(color: colors.labelSecondary)),
                ),
              ],
            ),
          );
        }
        final artist = artists[index - 1];
        return _ArtistMasterTile(
          artist: artist,
          selected: artist.name == selectedName,
          onTap: () => onSelect(artist.name),
        );
      },
    );
  }
}

class _ArtistMasterTile extends StatefulWidget {
  const _ArtistMasterTile({required this.artist, required this.selected, required this.onTap});

  final LibraryArtistGroup artist;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_ArtistMasterTile> createState() => _ArtistMasterTileState();
}

class _ArtistMasterTileState extends State<_ArtistMasterTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    final bgColor = widget.selected
        ? colors.accent.withValues(alpha: 0.14)
        : (_hovered ? colors.labelPrimary.withValues(alpha: 0.06) : Colors.transparent);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: LiquidMotion.fast,
          margin: const EdgeInsets.only(bottom: 4),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(color: bgColor, borderRadius: BorderRadius.circular(10)),
          child: Row(
            children: <Widget>[
              CoverArt(url: widget.artist.coverUrl, width: 38, height: 38, borderRadius: 19, placeholderIcon: Icons.person_rounded),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      widget.artist.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: LiquidTypography.bodyMedium.copyWith(
                        color: widget.selected ? colors.accent : colors.labelPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${widget.artist.albums.length} 专辑 · ${widget.artist.tracks.length} 首',
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: LiquidTypography.tabular(LiquidTypography.micro.copyWith(color: colors.labelSecondary)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ArtistInlineDetail extends StatelessWidget {
  const _ArtistInlineDetail({required this.artist, required this.playback, required this.padding});

  final LibraryArtistGroup artist;
  final PlaybackCommands playback;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final colors = LiquidColors.of(context);
    return ListView(
      padding: padding,
      children: <Widget>[
        _ArtistDetailHeader(
          artist: artist,
          colors: colors,
          onPlayAll: () => dispatchLibraryPlayback(playback, artist.tracks),
          onShuffleAll: () => dispatchLibraryPlayback(playback, artist.tracks, shuffle: true),
        ),
        const SizedBox(height: 24),
        for (final album in artist.albums) ...<Widget>[
          _ArtistAlbumSection(album: album, playback: playback, colors: colors),
          const SizedBox(height: 22),
        ],
      ],
    );
  }
}

class _ArtistDetailHeader extends StatelessWidget {
  const _ArtistDetailHeader({
    required this.artist, required this.colors,
    required this.onPlayAll, required this.onShuffleAll,
  });

  final LibraryArtistGroup artist;
  final LiquidColors colors;
  final VoidCallback onPlayAll, onShuffleAll;

  @override
  Widget build(BuildContext context) {
    final hasTracks = artist.tracks.isNotEmpty;
    return Row(
      children: <Widget>[
        CoverArt(url: artist.coverUrl, width: 68, height: 68, borderRadius: 34, placeholderIcon: Icons.person_rounded),
        const SizedBox(width: 18),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                artist.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: LiquidTypography.displayHero.copyWith(color: colors.labelPrimary),
              ),
              const SizedBox(height: 4),
              Text(
                '${artist.albums.length} 张专辑 · ${artist.tracks.length} 首歌曲',
                style: LiquidTypography.tabular(LiquidTypography.subhead.copyWith(color: colors.labelSecondary)),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: 112,
          child: LiquidCapsuleButton(
            filledAccent: true,
            onPressed: hasTracks ? onPlayAll : null,
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[Icon(Icons.play_arrow_rounded, size: 18), SizedBox(width: 4), Text('播放')],
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 112,
          child: _SecondaryActionPill(
            icon: Icons.shuffle_rounded, label: '随机', colors: colors,
            onPressed: hasTracks ? onShuffleAll : null,
          ),
        ),
      ],
    );
  }
}

class _ArtistAlbumSection extends StatelessWidget {
  const _ArtistAlbumSection({required this.album, required this.playback, required this.colors});

  final LibraryAlbumGroup album;
  final PlaybackCommands playback;
  final LiquidColors colors;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            CoverArt(url: album.coverUrl, width: 64, height: 64, borderRadius: 10, placeholderIcon: Icons.album_rounded),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    album.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: LiquidTypography.sectionTitle.copyWith(color: colors.labelPrimary),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${album.tracks.length} 首曲目',
                    style: LiquidTypography.tabular(LiquidTypography.caption.copyWith(color: colors.labelSecondary)),
                  ),
                ],
              ),
            ),
            LiquidIconButton(
              icon: Icons.play_arrow_rounded, tooltip: '播放专辑',
              onPressed: album.tracks.isEmpty ? null : () => dispatchLibraryPlayback(playback, album.tracks),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Divider(height: 1, thickness: 0.75, color: colors.separator),
        const SizedBox(height: 6),
        for (var i = 0; i < album.tracks.length; i++)
          TrackRow(
            track: album.tracks[i],
            queue: album.tracks,
            index: i,
            variant: TrackRowVariant.album,
            trackNumber: i + 1,
            showAlbumColumn: false,
            onPlay: () => dispatchLibraryPlayback(playback, album.tracks, index: i),
          ),
      ],
    );
  }
}

class _SecondaryActionPill extends StatelessWidget {
  const _SecondaryActionPill({
    required this.icon, required this.label, required this.colors, required this.onPressed,
  });

  final IconData icon;
  final String label;
  final LiquidColors colors;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final fg = enabled ? colors.labelPrimary : colors.labelTertiary;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: onPressed,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: colors.secondarySurface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: colors.separator, width: 0.75),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(icon, size: 16, color: fg),
              const SizedBox(width: 5),
              Text(label, style: LiquidTypography.bodyMedium.copyWith(color: fg)),
            ],
          ),
        ),
      ),
    );
  }
}
