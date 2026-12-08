import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/audio/audio_port.dart';
import '../../core/glass/liquid_buttons.dart';
import '../../core/glass/liquid_glass_surface.dart';
import '../../core/model/music_info.dart';
import '../../core/theme/liquid_colors.dart';
import '../../core/theme/liquid_motion.dart';
import '../../core/theme/liquid_typography.dart';
import '../common/content_states.dart';
import '../common/cover_art.dart';
import '../common/track_context_menu.dart';
import '../common/track_row.dart';
import 'library_controller.dart';

/// Library View 4: Frozen frosted sortable table with Ctrl/Shift multi-select & Delete.
class LibrarySongsView extends StatefulWidget {
  const LibrarySongsView({super.key, required this.playback, this.padding = const EdgeInsets.fromLTRB(28, 64, 28, 112)});
  final PlaybackCommands playback;
  final EdgeInsets padding;
  @override
  State<LibrarySongsView> createState() => _LibrarySongsViewState();
}

class _LibrarySongsViewState extends State<LibrarySongsView> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'library_songs_table');
  final Set<String> _selectedKeys = <String>{};
  int? _anchorIndex;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _onRowTap(List<MusicInfo> songs, int index) {
    _focusNode.requestFocus();
    final kb = HardwareKeyboard.instance;
    final next = computeLibrarySelection(
      songs: songs, index: index, current: _selectedKeys, anchor: _anchorIndex,
      shiftPressed: kb.isShiftPressed, ctrlPressed: kb.isControlPressed || kb.isMetaPressed,
    );
    setState(() {
      _selectedKeys..clear()..addAll(next.selected);
      _anchorIndex = next.anchor;
    });
  }

  Future<void> _confirmRemove(BuildContext context, LibraryController ctrl) async {
    if (_selectedKeys.isEmpty) return;
    final ok = await _showConfirmDialog(
      context, title: '移除所选歌曲', message: '确定要从资料库中移除已选中的 ${_selectedKeys.length} 首歌曲吗？', confirmLabel: '移除',
    );
    if (!ok || !mounted) return;
    ctrl.removeSongs(Set<String>.of(_selectedKeys));
    setState(() {
      _selectedKeys.clear();
      _anchorIndex = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = LibraryScope.of(context);
    final songs = ctrl.sortedSongs;
    final live = songs.map(libraryTrackKey).toSet();
    _selectedKeys.removeWhere((k) => !live.contains(k));
    final count = _selectedKeys.length;
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{const SingleActivator(LogicalKeyboardKey.delete): () => _confirmRemove(context, ctrl)},
      child: Focus(focusNode: _focusNode, child: Padding(
        padding: EdgeInsets.fromLTRB(widget.padding.left, widget.padding.top, widget.padding.right, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[
          _ViewHeader(
            title: '歌曲',
            subtitle: count > 0 ? '共 ${songs.length} 首 · 已选 $count 首' : '共 ${songs.length} 首曲目',
            trailing: count > 0
                ? LiquidCapsuleButton(filledAccent: true, onPressed: () => _confirmRemove(context, ctrl), child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[const Icon(Icons.delete_outline_rounded, size: 16), const SizedBox(width: 4), Text('移除 ($count)')]))
                : null,
          ),
          const SizedBox(height: 14),
          _SongsTableHeader(active: ctrl.sortColumn, ascending: ctrl.sortAscending, onSort: ctrl.setSort),
          const SizedBox(height: 6),
          Expanded(
            child: songs.isEmpty
                ? const ContentEmptyView(icon: Icons.music_note_outlined, message: '曲库为空', subtitle: '从在线搜索收藏或导入本地音乐后，可在此排序与批量管理。')
                : ListView.builder(
                    padding: EdgeInsets.only(bottom: widget.padding.bottom),
                    itemCount: songs.length,
                    itemBuilder: (context, i) => _SongTableRow(
                      track: songs[i], selected: _selectedKeys.contains(libraryTrackKey(songs[i])),
                      onTap: () => _onRowTap(songs, i), onDoubleTap: () => dispatchLibraryPlayback(widget.playback, songs, index: i),
                    ),
                  ),
          ),
        ]),
      )),
    );
  }
}

class _SongsTableHeader extends StatelessWidget {
  const _SongsTableHeader({required this.active, required this.ascending, required this.onSort});
  final LibrarySortColumn active;
  final bool ascending;
  final ValueChanged<LibrarySortColumn> onSort;
  @override
  Widget build(BuildContext context) {
    final c = LiquidColors.of(context);
    return LiquidGlassSurface(
      showShadow: false, borderRadius: BorderRadius.circular(10), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(children: <Widget>[
        Expanded(flex: 4, child: _btn(LibrarySortColumn.title, c)),
        Expanded(flex: 3, child: _btn(LibrarySortColumn.artist, c)),
        Expanded(flex: 3, child: _btn(LibrarySortColumn.album, c)),
        SizedBox(width: 68, child: _btn(LibrarySortColumn.source, c)),
        SizedBox(width: 64, child: _btn(LibrarySortColumn.duration, c, right: true)),
      ]),
    );
  }
  Widget _btn(LibrarySortColumn col, LiquidColors c, {bool right = false}) {
    final isSel = col == active;
    final fg = isSel ? c.accent : c.labelSecondary;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => onSort(col), child: Row(
        mainAxisAlignment: right ? MainAxisAlignment.end : MainAxisAlignment.start,
        children: <Widget>[Text(col.label, style: LiquidTypography.caption.copyWith(color: fg)), if (isSel) Icon(ascending ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, size: 13, color: fg)],
      )),
    );
  }
}

class _SongTableRow extends StatefulWidget {
  const _SongTableRow({required this.track, required this.selected, required this.onTap, required this.onDoubleTap});
  final MusicInfo track;
  final bool selected;
  final VoidCallback onTap, onDoubleTap;
  @override
  State<_SongTableRow> createState() => _SongTableRowState();
}

class _SongTableRowState extends State<_SongTableRow> {
  bool _hovered = false;
  DateTime? _lastTapAt;

  void _handleTap() {
    widget.onTap();
    final now = DateTime.now();
    if (_lastTapAt != null && now.difference(_lastTapAt!) < const Duration(milliseconds: 350)) {
      _lastTapAt = null;
      widget.onDoubleTap();
      return;
    }
    _lastTapAt = now;
  }

  @override
  Widget build(BuildContext context) {
    final c = LiquidColors.of(context);
    final bg = widget.selected ? c.accent.withValues(alpha: 0.16) : (_hovered ? c.labelPrimary.withValues(alpha: 0.05) : Colors.transparent);
    final sub = LiquidTypography.subhead.copyWith(color: c.labelSecondary);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque, onTap: _handleTap,
        onSecondaryTapDown: (d) => showTrackContextMenu(context, d.globalPosition, widget.track),
        child: AnimatedContainer(
          duration: LiquidMotion.fast,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
          child: Row(children: <Widget>[
            Expanded(flex: 4, child: _ellip(widget.track.name, LiquidTypography.bodyMedium.copyWith(color: widget.selected ? c.accent : c.labelPrimary))),
            Expanded(flex: 3, child: _ellip(widget.track.singer.isEmpty ? '未知艺人' : widget.track.singer, sub)),
            Expanded(flex: 3, child: _ellip(widget.track.albumName.isEmpty ? '—' : widget.track.albumName, sub)),
            SizedBox(width: 68, child: Text(MusicSources.shortBadge(widget.track.source), style: LiquidTypography.micro.copyWith(color: c.labelTertiary))),
            SizedBox(width: 64, child: Text(widget.track.interval ?? '--:--', textAlign: TextAlign.right, style: LiquidTypography.tabular(LiquidTypography.caption.copyWith(color: c.labelSecondary)))),
          ]),
        ),
      ),
    );
  }

  Widget _ellip(String text, TextStyle style) => Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
}

/// Library View 5: Downloaded offline files with tnum size/quality & Explorer reveal.
class LibraryDownloadedView extends StatelessWidget {
  const LibraryDownloadedView({super.key, required this.playback, this.padding = const EdgeInsets.fromLTRB(28, 64, 28, 112)});
  final PlaybackCommands playback;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final ctrl = LibraryScope.of(context);
    final items = ctrl.downloads;
    final totalBytes = items.fold<int>(0, (sum, item) => sum + item.sizeBytes);
    return ListView(padding: padding, children: <Widget>[
      _ViewHeader(title: '已下载', subtitle: '共 ${items.length} 个本地文件 · 总计 ${formatByteSize(totalBytes)}'),
      const SizedBox(height: 18),
      if (items.isEmpty)
        const ContentEmptyView(icon: Icons.download_done_rounded, message: '暂无已下载曲目', subtitle: '下载完成的无损与高品质音频将展示在此处，支持一键定位资源管理器。')
      else
        for (var i = 0; i < items.length; i++)
          _DownloadedRow(
            item: items[i],
            onPlay: () => dispatchLibraryPlayback(playback, items.map((e) => e.track).toList(), index: i),
            onReveal: () => ctrl.revealInExplorer(items[i].filePath),
            onRemove: () async {
              final ok = await _showConfirmDialog(context, title: '移除下载记录', message: '确定要移除「${items[i].track.name}」的下载项吗？', confirmLabel: '移除');
              if (ok) ctrl.removeDownload(items[i].id);
            },
          ),
    ]);
  }
}

class _DownloadedRow extends StatelessWidget {
  const _DownloadedRow({required this.item, required this.onPlay, required this.onReveal, required this.onRemove});
  final DownloadedTrackItem item;
  final VoidCallback onPlay, onReveal, onRemove;
  @override
  Widget build(BuildContext context) {
    final c = LiquidColors.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: c.secondarySurface, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.separator, width: 0.6)),
      child: Column(children: <Widget>[
        Row(children: <Widget>[
          Expanded(child: GestureDetector(
            behavior: HitTestBehavior.opaque, onDoubleTap: onPlay,
            child: Row(children: <Widget>[
              CoverArt(url: item.track.picUrl, width: 42, height: 42, borderRadius: 8),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                Text(item.track.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: LiquidTypography.bodyMedium.copyWith(color: c.labelPrimary)),
                Text(item.track.singer.isEmpty ? '未知艺人' : item.track.singer, maxLines: 1, overflow: TextOverflow.ellipsis, style: LiquidTypography.caption.copyWith(color: c.labelSecondary)),
              ])),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(color: c.accent.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(6)),
                child: Text(item.qualityBadge, style: LiquidTypography.micro.copyWith(color: c.accent)),
              ),
              const SizedBox(width: 10),
              SizedBox(width: 72, child: Text(item.formattedSize, textAlign: TextAlign.right, style: LiquidTypography.tabular(LiquidTypography.caption.copyWith(color: c.labelSecondary)))),
            ]),
          )),
          const SizedBox(width: 8),
          LiquidIconButton(icon: Icons.folder_open_rounded, tooltip: '在资源管理器中显示', onPressed: onReveal),
          LiquidIconButton(icon: Icons.delete_outline_rounded, tooltip: '移除下载', onPressed: onRemove),
        ]),
        if (item.isActiveJob) ...<Widget>[
          const SizedBox(height: 8),
          Row(children: <Widget>[
            Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: item.progress.clamp(0.0, 1.0), minHeight: 4, backgroundColor: c.separator, color: c.accent))),
            const SizedBox(width: 10),
            Text('${(item.progress * 100).round()}%', style: LiquidTypography.tabular(LiquidTypography.micro.copyWith(color: c.labelSecondary))),
          ]),
        ],
      ]),
    );
  }
}

/// Library View 6: All Playlists with collapsible folder sections and creation dialogs.
class LibraryAllPlaylistsView extends StatelessWidget {
  const LibraryAllPlaylistsView({super.key, required this.playback, this.padding = const EdgeInsets.fromLTRB(28, 64, 28, 112)});
  final PlaybackCommands playback;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final ctrl = LibraryScope.of(context);
    final colors = LiquidColors.of(context);
    final rootLists = ctrl.playlists.where((p) => p.folderId == null).toList();
    Future<void> prompt(String title, String hint, ValueChanged<String> onCreate) async {
      final name = await _showNameDialog(context, title: title, hint: hint);
      if (name != null && name.trim().isNotEmpty) onCreate(name);
    }
    return ListView(padding: padding, children: <Widget>[
      _ViewHeader(
        title: '全部歌单',
        subtitle: '${ctrl.folders.length} 个文件夹 · ${ctrl.playlists.length} 个歌单',
        trailing: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
          _FlatSecondaryPill(label: '新建文件夹', colors: colors, onTap: () => prompt('新建文件夹', '输入文件夹名称', ctrl.createFolder)),
          const SizedBox(width: 8),
          LiquidCapsuleButton(filledAccent: true, onPressed: () => prompt('新建歌单', '输入歌单名称', ctrl.createPlaylist), child: const Text('新建歌单')),
        ]),
      ),
      const SizedBox(height: 18),
      for (final folder in ctrl.folders) ...<Widget>[
        _FolderSection(folder: folder, playback: playback, playlists: ctrl.playlists.where((p) => p.folderId == folder.id).toList(), onToggle: () => ctrl.toggleFolderCollapsed(folder.id), onDelete: () => ctrl.deleteFolder(folder.id)),
        const SizedBox(height: 14),
      ],
      if (rootLists.isEmpty && ctrl.folders.isEmpty)
        const ContentEmptyView(icon: Icons.queue_music_rounded, message: '暂无歌单', subtitle: '点击右上角“新建歌单”或“新建文件夹”整理你的私人曲库。')
      else
        Wrap(spacing: 16, runSpacing: 16, children: <Widget>[for (final pl in rootLists) _PlaylistTileCard(playlist: pl, playback: playback)]),
    ]);
  }
}

class _FolderSection extends StatelessWidget {
  const _FolderSection({required this.folder, required this.playlists, required this.playback, required this.onToggle, required this.onDelete});
  final LibraryFolderGroup folder;
  final List<LibraryPlaylistSummary> playlists;
  final PlaybackCommands playback;
  final VoidCallback onToggle, onDelete;

  @override
  Widget build(BuildContext context) {
    final c = LiquidColors.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: c.secondarySurface, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.separator, width: 0.6)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        Row(children: <Widget>[
          GestureDetector(
            behavior: HitTestBehavior.opaque, onTap: onToggle,
            child: Row(children: <Widget>[
              Icon(folder.isCollapsed ? Icons.chevron_right_rounded : Icons.expand_more_rounded, size: 18, color: c.labelSecondary),
              const SizedBox(width: 6),
              Icon(Icons.folder_rounded, size: 18, color: c.accent),
              const SizedBox(width: 8),
              Text(folder.name, style: LiquidTypography.trackHeadline.copyWith(color: c.labelPrimary)),
              const SizedBox(width: 8),
              Text('${playlists.length} 个歌单', style: LiquidTypography.tabular(LiquidTypography.caption.copyWith(color: c.labelSecondary))),
            ]),
          ),
          const Spacer(),
          LiquidIconButton(icon: Icons.delete_outline_rounded, tooltip: '删除文件夹', size: 26, iconSize: 15, onPressed: onDelete),
        ]),
        if (!folder.isCollapsed && playlists.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          Wrap(spacing: 14, runSpacing: 14, children: <Widget>[
            for (final pl in playlists) _PlaylistTileCard(playlist: pl, playback: playback),
          ]),
        ],
      ]),
    );
  }
}

class _PlaylistTileCard extends StatelessWidget {
  const _PlaylistTileCard({required this.playlist, required this.playback});
  final LibraryPlaylistSummary playlist;
  final PlaybackCommands playback;
  @override
  Widget build(BuildContext context) {
    final c = LiquidColors.of(context);
    return GestureDetector(
      onTap: playlist.tracks.isEmpty ? null : () => dispatchLibraryPlayback(playback, playlist.tracks),
      child: SizedBox(width: 156, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        CoverArt(url: playlist.effectiveCoverUrl, width: 156, height: 156, borderRadius: 12, placeholderIcon: playlist.id == PlaylistIds.love ? Icons.favorite_rounded : Icons.queue_music_rounded),
        const SizedBox(height: 8),
        Text(playlist.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: LiquidTypography.bodyMedium.copyWith(color: c.labelPrimary)),
        Text('${playlist.trackCount} 首曲目', style: LiquidTypography.tabular(LiquidTypography.caption.copyWith(color: c.labelSecondary))),
      ])),
    );
  }
}

/// Library View 7: Built-in Favorites (`我喜欢的音乐`) hero header + track list.
class LibraryFavoritesView extends StatelessWidget {
  const LibraryFavoritesView({super.key, required this.playback, this.padding = const EdgeInsets.fromLTRB(28, 64, 28, 112)});
  final PlaybackCommands playback;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) {
    final c = LiquidColors.of(context);
    final tracks = LibraryScope.of(context).favoritesPlaylist.tracks;
    return ListView(padding: padding, children: <Widget>[
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: <Widget>[
        Container(
          width: 140, height: 140, alignment: Alignment.center,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: <Color>[c.accent, c.accent.withValues(alpha: 0.65)])),
          child: const Icon(Icons.favorite_rounded, size: 54, color: Colors.white),
        ),
        const SizedBox(width: 22),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
          Text('我喜欢的音乐', style: LiquidTypography.displayHero.copyWith(color: c.labelPrimary)),
          const SizedBox(height: 6),
          Text('红心精选 · 共 ${tracks.length} 首曲目', style: LiquidTypography.tabular(LiquidTypography.subhead.copyWith(color: c.labelSecondary))),
          const SizedBox(height: 14),
          Row(children: <Widget>[
            SizedBox(width: 118, child: LiquidCapsuleButton(filledAccent: true, onPressed: tracks.isEmpty ? null : () => dispatchLibraryPlayback(playback, tracks), child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: <Widget>[Icon(Icons.play_arrow_rounded, size: 18), SizedBox(width: 4), Text('播放')]))),
            const SizedBox(width: 10),
            SizedBox(width: 118, child: _FlatSecondaryPill(icon: Icons.shuffle_rounded, label: '随机', colors: c, onTap: tracks.isEmpty ? null : () => dispatchLibraryPlayback(playback, tracks, shuffle: true))),
          ]),
        ])),
      ]),
      const SizedBox(height: 22),
      if (tracks.isEmpty)
        const ContentEmptyView(icon: Icons.favorite_border_rounded, message: '还没有喜欢的歌曲', subtitle: '在播放器或曲目列表中点亮红心即可收藏至此。')
      else
        for (var i = 0; i < tracks.length; i++)
          TrackRow(track: tracks[i], queue: tracks, index: i, onPlay: () => dispatchLibraryPlayback(playback, tracks, index: i)),
    ]);
  }
}

class _ViewHeader extends StatelessWidget {
  const _ViewHeader({required this.title, required this.subtitle, this.trailing});
  final String title, subtitle;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final c = LiquidColors.of(context);
    return Row(children: <Widget>[
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        Text(title, style: LiquidTypography.displayHero.copyWith(color: c.labelPrimary)),
        const SizedBox(height: 4),
        Text(subtitle, style: LiquidTypography.tabular(LiquidTypography.subhead.copyWith(color: c.labelSecondary))),
      ])),
      ?trailing,
    ]);
  }
}

class _FlatSecondaryPill extends StatelessWidget {
  const _FlatSecondaryPill({this.icon, required this.label, required this.colors, required this.onTap});
  final IconData? icon;
  final String label;
  final LiquidColors colors;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final fg = onTap != null ? colors.labelPrimary : colors.labelTertiary;
    return MouseRegion(
      cursor: onTap != null ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(onTap: onTap, child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(color: colors.secondarySurface, borderRadius: BorderRadius.circular(999), border: Border.all(color: colors.separator, width: 0.75)),
        child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: <Widget>[
          if (icon != null) ...<Widget>[Icon(icon, size: 16, color: fg), const SizedBox(width: 5)],
          Text(label, style: LiquidTypography.bodyMedium.copyWith(color: fg)),
        ]),
      )),
    );
  }
}

Future<bool> _showConfirmDialog(BuildContext context, {required String title, required String message, required String confirmLabel}) async {
  final c = LiquidColors.of(context);
  final res = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
    backgroundColor: c.elevatedSurface,
    title: Text(title, style: LiquidTypography.sectionTitle.copyWith(color: c.labelPrimary)),
    content: Text(message, style: LiquidTypography.body.copyWith(color: c.labelSecondary)),
    actions: <Widget>[
      TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
      TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(confirmLabel, style: TextStyle(color: c.accent))),
    ],
  ));
  return res ?? false;
}

Future<String?> _showNameDialog(BuildContext context, {required String title, required String hint}) =>
    showDialog<String>(context: context, builder: (_) => _NameInputDialog(title: title, hint: hint));

class _NameInputDialog extends StatefulWidget {
  const _NameInputDialog({required this.title, required this.hint});
  final String title, hint;
  @override
  State<_NameInputDialog> createState() => _NameInputDialogState();
}

class _NameInputDialogState extends State<_NameInputDialog> {
  final TextEditingController _input = TextEditingController();
  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final c = LiquidColors.of(context);
    return AlertDialog(
      backgroundColor: c.elevatedSurface,
      title: Text(widget.title, style: LiquidTypography.sectionTitle.copyWith(color: c.labelPrimary)),
      content: TextField(controller: _input, autofocus: true, style: LiquidTypography.body.copyWith(color: c.labelPrimary), decoration: InputDecoration(hintText: widget.hint), onSubmitted: (v) => Navigator.of(context).pop(v)),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        TextButton(onPressed: () => Navigator.of(context).pop(_input.text), child: Text('创建', style: TextStyle(color: c.accent))),
      ],
    );
  }
}
