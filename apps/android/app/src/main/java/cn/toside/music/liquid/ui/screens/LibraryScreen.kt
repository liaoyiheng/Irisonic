package cn.toside.music.liquid.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.DeleteOutline
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material.icons.rounded.Headphones
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.WarningAmber
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.data.model.PlaylistIds
import cn.toside.music.liquid.data.model.UserApiStatus
import cn.toside.music.liquid.data.model.UserPlaylist
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.adaptive.LiquidWidthSizeClass
import cn.toside.music.liquid.ui.adaptive.LocalTopBarClearance
import cn.toside.music.liquid.ui.assignPlaylistToFolder
import cn.toside.music.liquid.ui.components.CoverArt
import cn.toside.music.liquid.ui.components.EditorialHeroHeader
import cn.toside.music.liquid.ui.components.GlassCircleIconButton
import cn.toside.music.liquid.ui.components.LiquidPopoverItem
import cn.toside.music.liquid.ui.components.MainTab
import cn.toside.music.liquid.ui.components.TrackRow
import cn.toside.music.liquid.ui.components.liquidCardPress
import cn.toside.music.liquid.ui.components.liquidRowPress
import cn.toside.music.liquid.ui.createPlaylistFolder
import cn.toside.music.liquid.ui.deletePlaylistFolder
import cn.toside.music.liquid.ui.executeLibraryPin
import cn.toside.music.liquid.ui.renamePlaylistFolder
import cn.toside.music.liquid.ui.toggleLibraryPin
import cn.toside.music.liquid.ui.unpinLibraryItem
import cn.toside.music.liquid.ui.updateLibraryPinTapAction
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.concentricCornerRadius
import cn.toside.music.liquid.ui.theme.concentricRoundedShape

private val LibraryCardRadius = 18.dp
private val LibraryShortcutInset = 12.dp
private val LibraryPosterRadius = 22.dp
private val LibraryPosterInset = 16.dp
private val PlaylistBadgeInset = 8.dp
private val PlaylistFilterRadius = 16.dp

@Composable
fun LibraryScreen(
    vm: MainViewModel,
    bottomClearanceDp: Float,
) {
    val playlists by vm.playlists.collectAsState()
    val downloads by vm.downloads.collectAsState()
    val apiStatus by vm.userApiStatus.collectAsState()
    val settings by vm.settings.collectAsState()
    val playlistIds = remember(playlists) { playlists.map { it.id } }
    val libraryTracks by remember(vm, playlistIds) { observeRecentLibraryTracks(vm, playlistIds) }
        .collectAsState(initial = null)
    var browseSection by rememberSaveable { mutableStateOf(LibraryBrowseSection.RECENT) }
    var showAllRecent by rememberSaveable { mutableStateOf(false) }
    val pins = settings.libraryPins
    val folders = settings.playlistFolders
    val shortcuts = libraryShortcuts(playlists)
    val customLists = remember(playlists) { playlists.filterNot { it.isBuiltIn } }
    val customById = remember(customLists) { customLists.associateBy { it.id } }
    val rootLists = remember(customLists, folders) {
        val assignedIds = folders.flatMap { it.playlistIds }.toSet()
        customLists.filterNot { it.id in assignedIds }
    }
    var showCreateDialog by rememberSaveable { mutableStateOf(false) }
    var showCreateFolder by rememberSaveable { mutableStateOf(false) }
    var renamePlaylistId by rememberSaveable { mutableStateOf<String?>(null) }
    var movePlaylistId by rememberSaveable { mutableStateOf<String?>(null) }
    var renameFolderId by rememberSaveable { mutableStateOf<String?>(null) }
    var deleteFolderId by rememberSaveable { mutableStateOf<String?>(null) }
    var expandedFolderIds by rememberSaveable { mutableStateOf(arrayListOf<String>()) }
    val playlistCard: @Composable (UserPlaylist, Modifier) -> Unit = { playlist, modifier ->
        UserPlaylistCard(
            playlist, onClick = { vm.openLocalPlaylist(playlist.id) },
            menuItems = listOf(
                libraryPinAction(playlist.id, playlist.name, playlist, pins, vm::toggleLibraryPin),
                LiquidPopoverItem("move", "移动到文件夹", icon = Icons.Rounded.Folder) { movePlaylistId = playlist.id },
                LiquidPopoverItem("rename", "重命名", icon = Icons.Rounded.Edit) { renamePlaylistId = playlist.id },
                LiquidPopoverItem("delete", "删除歌单", icon = Icons.Rounded.DeleteOutline, destructive = true, showDividerAbove = true) {
                    vm.deletePlaylist(playlist.id)
                },
            ),
            modifier = modifier,
        )
    }

    StandardPage { availableWidth, window ->
        val columns = window.pageColumns(availableWidth)
        val shortcutColumns = window.pageColumns(availableWidth, minCell = 128.dp, maxColumns = 2)
        val useWideShortcuts = availableWidth >= 520.dp
        val pinColumns = if (window.widthSizeClass == LiquidWidthSizeClass.Compact) 2 else 3
        LazyColumn(
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(top = LocalTopBarClearance.current + 8.dp, bottom = bottomClearanceDp.dp + 16.dp),
        ) {
            item("heading") {
                LibraryHeading(apiStatus, availableWidth < 320.dp) { vm.selectTab(MainTab.SETTINGS) }
            }
            item("downloads-banner") {
                LibraryDownloadsBanner(downloads, vm::openDownloads, Modifier.padding(top = 6.dp, bottom = 4.dp))
            }
            itemsIndexed(shortcuts.chunked(shortcutColumns), key = { index, _ -> "shortcut_$index" }) { _, entries ->
                PageGridRow(entries, shortcutColumns, Modifier.padding(vertical = 6.dp)) { shortcut, cellModifier ->
                    val open = { vm.openLocalPlaylist(shortcut.id) }
                    val actions = listOf(libraryPinAction(shortcut.id, shortcut.title, shortcut.playlist, pins, vm::toggleLibraryPin))
                    key(shortcut.id) {
                        if (useWideShortcuts) LibraryShortcutRow(shortcut, actions, open, cellModifier)
                        else LibraryFeaturePosterCard(shortcut, actions, open, cellModifier)
                    }
                }
            }
            if (pins.isNotEmpty()) item("library-pins") {
                LibraryPinsSection(pins, pinColumns, vm::executeLibraryPin, vm::updateLibraryPinTapAction, vm::unpinLibraryItem)
            }
            libraryCatalogItems(
                vm = vm, section = browseSection, onSectionChange = { browseSection = it },
                showAllRecent = showAllRecent, onToggleRecent = { showAllRecent = !showAllRecent },
                tracks = libraryTracks, columns = columns, settings = settings,
            )
            item("my-playlists-heading") {
                MyPlaylistsHeading(onCreatePlaylist = { showCreateDialog = true }, onCreateFolder = { showCreateFolder = true })
            }
            PlaylistFoldersSection(
                folders, customById, columns, expandedFolderIds,
                onToggleFolder = { id ->
                    expandedFolderIds = ArrayList(
                        if (id in expandedFolderIds) expandedFolderIds - id else expandedFolderIds + id,
                    )
                },
                onRenameFolder = { renameFolderId = it.id },
                onDeleteFolder = { deleteFolderId = it.id },
                playlistCard = playlistCard,
            )
            if (customLists.isEmpty() && folders.isEmpty()) item("empty") {
                PageMessage("还没有自建歌单。你也可以在发现页收藏在线歌单，或在设置中导入洛雪备份。")
            }
            itemsIndexed(rootLists.chunked(columns), key = { index, _ -> "playlists_$index" }) { _, entries ->
                PageGridRow(entries, columns, Modifier.padding(vertical = 7.dp)) { playlist, cellModifier ->
                    key(playlist.id) { playlistCard(playlist, cellModifier) }
                }
            }
        }
    }

    if (showCreateDialog) {
        LibraryNameDialog("新建歌单", "创建", "输入歌单名称", onDismiss = { showCreateDialog = false }) { vm.createPlaylist(it) }
    }
    customById[renamePlaylistId]?.let { playlist ->
        key(playlist.id) {
            LibraryNameDialog("重命名歌单", "保存", "输入歌单名称", playlist.name, { renamePlaylistId = null }) {
                vm.renamePlaylist(playlist.id, it)
            }
        }
    }
    if (showCreateFolder) CreateFolderDialog({ showCreateFolder = false }, vm::createPlaylistFolder)
    folders.firstOrNull { it.id == renameFolderId }?.let { folder ->
        RenameFolderDialog(folder, { renameFolderId = null }) { vm.renamePlaylistFolder(folder.id, it) }
    }
    folders.firstOrNull { it.id == deleteFolderId }?.let { folder ->
        DeleteFolderDialog(folder, { deleteFolderId = null }) {
            vm.deletePlaylistFolder(folder.id)
            expandedFolderIds = ArrayList(expandedFolderIds - folder.id)
        }
    }
    customById[movePlaylistId]?.let { playlist ->
        MovePlaylistToFolderDialog(playlist, folders, { movePlaylistId = null }) { folderId ->
            vm.assignPlaylistToFolder(playlist.id, folderId)
        }
    }
}

@Composable
private fun LibraryHeading(apiStatus: UserApiStatus, narrow: Boolean, onOpenSettings: () -> Unit) {
    val colors = LocalLiquidColors.current
    val statusLabel = when {
        apiStatus.initialized -> apiStatus.activeScriptName ?: "音源就绪"
        apiStatus.activeScriptId == null -> "导入音源"
        apiStatus.errorMessage.isNullOrBlank() || apiStatus.errorMessage == "正在初始化..." -> "音源初始化中"
        else -> "音源异常"
    }
    PageHeading("资料库") {
        TextButton(onClick = onOpenSettings) {
            Icon(
                imageVector = if (apiStatus.initialized) Icons.Rounded.CheckCircle else Icons.Rounded.WarningAmber,
                contentDescription = null,
                tint = if (apiStatus.initialized) colors.success else colors.accent,
                modifier = Modifier.size(16.dp),
            )
            Spacer(Modifier.width(6.dp))
            Text(
                text = statusLabel,
                modifier = Modifier.widthIn(max = if (narrow) 90.dp else 176.dp),
                color = colors.textSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

private data class LibraryShortcut(
    val id: String,
    val title: String,
    val playlist: UserPlaylist?,
    val icon: ImageVector,
    val gradient: List<Color>,
)

private fun libraryShortcuts(playlists: List<UserPlaylist>): List<LibraryShortcut> = listOf(
    LibraryShortcut(PlaylistIds.DEFAULT, "试听列表", playlists.firstOrNull { it.id == PlaylistIds.DEFAULT },
        Icons.Rounded.Headphones, listOf(Color(0xFFFA243C), Color(0xFFFF6E7F))),
    LibraryShortcut(PlaylistIds.LOVE, "我的收藏", playlists.firstOrNull { it.id == PlaylistIds.LOVE },
        Icons.Rounded.Favorite, listOf(Color(0xFF5E5CE6), Color(0xFFBF5AF2))),
)

@Composable
private fun LibraryShortcutRow(
    shortcut: LibraryShortcut,
    menuItems: List<LiquidPopoverItem>,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = LocalLiquidColors.current
    val shape = RoundedCornerShape(LibraryCardRadius)
    val thumbnailRadius = concentricCornerRadius(LibraryCardRadius, LibraryShortcutInset)
    Row(
        modifier = modifier
            .clip(shape)
            .background(colors.surfaceElevated)
            .liquidRowPress(cornerRadius = LibraryCardRadius, onClick = onClick)
            .padding(LibraryShortcutInset),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (shortcut.playlist?.coverUrl.isNullOrBlank()) {
            Box(
                modifier = Modifier.size(52.dp).clip(concentricRoundedShape(LibraryCardRadius, LibraryShortcutInset))
                    .background(Brush.linearGradient(shortcut.gradient)),
                contentAlignment = Alignment.Center,
            ) {
                Icon(shortcut.icon, contentDescription = null, tint = Color.White)
            }
        } else {
            CoverArt(shortcut.playlist?.coverUrl, cornerRadius = thumbnailRadius, modifier = Modifier.size(52.dp))
        }
        Column(Modifier.weight(1f)) {
            Text(shortcut.title, style = MaterialTheme.typography.titleMedium, color = colors.textPrimary)
            Text("${shortcut.playlist?.trackCount ?: 0} 首歌曲", color = colors.textSecondary, style = MaterialTheme.typography.bodySmall)
        }
        LibraryMoreMenu(menuItems, "${shortcut.title}的选项")
    }
}

@Composable
private fun LibraryFeaturePosterCard(
    shortcut: LibraryShortcut,
    menuItems: List<LiquidPopoverItem>,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val coverUrl = shortcut.playlist?.coverUrl
    val gradient = shortcut.gradient
    val shape = RoundedCornerShape(LibraryPosterRadius)
    Box(
        modifier = modifier
            .height(152.dp)
            .clip(shape)
            .background(Brush.linearGradient(gradient))
            .liquidCardPress(shape = shape, onClick = onClick),
    ) {
        if (!coverUrl.isNullOrBlank()) {
            CoverArt(
                url = coverUrl,
                cornerRadius = 0.dp,
                modifier = Modifier.fillMaxSize(),
            )
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(
                        Brush.verticalGradient(
                            0.0f to gradient[0].copy(alpha = 0.42f),
                            0.65f to Color(0x990C0C14),
                            1.0f to Color(0xD80A0A12),
                        )
                    )
            )
        } else {
            // Editorial decorative emblem in top-right (never clipped awkwardly)
            Icon(
                imageVector = shortcut.icon,
                contentDescription = null,
                tint = Color.White.copy(alpha = 0.22f),
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .padding(top = 42.dp, end = 14.dp)
                    .size(54.dp),
            )
        }

        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(LibraryPosterInset),
            verticalArrangement = Arrangement.SpaceBetween,
        ) {
            Box(
                modifier = Modifier
                    .size(34.dp)
                    .clip(concentricRoundedShape(LibraryPosterRadius, LibraryPosterInset))
                    .background(Color.White.copy(alpha = 0.24f)),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = shortcut.icon,
                    contentDescription = null,
                    tint = Color.White,
                    modifier = Modifier.size(18.dp),
                )
            }

            Column {
                Text(
                    text = shortcut.title,
                    fontSize = 18.sp,
                    fontWeight = FontWeight.ExtraBold,
                    color = Color.White,
                    maxLines = 1,
                )
                Text(
                    text = "${shortcut.playlist?.trackCount ?: 0} 首歌曲",
                    fontSize = 12.sp,
                    color = Color.White.copy(alpha = 0.85f),
                )
            }
        }
        LibraryMoreMenu(menuItems, "${shortcut.title}的选项", Modifier.align(Alignment.TopEnd), onArtwork = true)
    }
}

@Composable
private fun UserPlaylistCard(
    playlist: UserPlaylist,
    onClick: () -> Unit,
    menuItems: List<LiquidPopoverItem>,
    modifier: Modifier = Modifier,
) {
    val colors = LocalLiquidColors.current

    Column(
        modifier = modifier.liquidCardPress(onClick = onClick),
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .aspectRatio(1f),
        ) {
            CoverArt(
                url = playlist.coverUrl,
                cornerRadius = LibraryCardRadius,
                placeholderSeed = playlist.id,
                modifier = Modifier.fillMaxSize(),
            )

            LibraryMoreMenu(
                menuItems, "${playlist.name}的选项",
                Modifier.align(Alignment.TopEnd).padding(8.dp), onArtwork = true,
            )

            Box(
                modifier = Modifier
                    .align(Alignment.BottomEnd)
                    .padding(PlaylistBadgeInset)
                    .clip(concentricRoundedShape(LibraryCardRadius, PlaylistBadgeInset))
                    .background(Color(0x88000000))
                    .padding(horizontal = 8.dp, vertical = 3.dp),
            ) {
                Text(
                    text = "${playlist.trackCount} 首",
                    fontSize = 10.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = Color.White,
                )
            }
        }

        Spacer(Modifier.height(8.dp))
        Text(
            text = playlist.name,
            style = MaterialTheme.typography.titleMedium,
            fontSize = 14.5.sp,
            color = colors.textPrimary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
fun LocalPlaylistDetailScreen(
    playlistId: String,
    vm: MainViewModel,
    bottomClearanceDp: Float,
) {
    val colors = LocalLiquidColors.current
    val playlists by vm.playlists.collectAsState()
    val playlist = playlists.firstOrNull { it.id == playlistId }
    val tracks by remember(playlistId) { vm.repo.observePlaylistTracks(playlistId) }
        .collectAsState(initial = emptyList())
    val playerState by vm.player.state.collectAsState()
    val settings by vm.settings.collectAsState()

    var filterText by remember { mutableStateOf("") }
    val filteredTracks = remember(tracks, filterText) {
        if (filterText.isBlank()) tracks
        else {
            val q = filterText.trim().lowercase()
            tracks.filter {
                it.name.lowercase().contains(q) ||
                    it.singer.lowercase().contains(q) ||
                    it.albumName.lowercase().contains(q)
            }
        }
    }

    val title = playlist?.name ?: when (playlistId) {
        PlaylistIds.DEFAULT -> "试听列表"
        PlaylistIds.LOVE -> "我的收藏"
        else -> "歌单详情"
    }
    val heroCover = playlist?.coverUrl ?: tracks.firstNotNullOfOrNull { it.picUrl }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(colors.background),
    ) {
        LazyColumn(
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(bottom = bottomClearanceDp.dp),
        ) {
            item {
                EditorialHeroHeader(
                    title = title,
                    eyebrow = if (playlist?.isBuiltIn == true) "LX LIBRARY" else "PERSONAL PLAYLIST",
                    subtitle = "${tracks.size} 首歌曲",
                    coverUrl = heroCover,
                    onPlayAll = {
                        if (filteredTracks.isNotEmpty()) {
                            vm.player.playList(filteredTracks, 0, title, shuffle = false)
                        }
                    },
                    onShuffleAll = {
                        if (filteredTracks.isNotEmpty()) {
                            vm.player.playList(filteredTracks, 0, title, shuffle = true)
                        }
                    },
                )
            }

            if (tracks.size >= 6) {
                item {
                    OutlinedTextField(
                        value = filterText,
                        onValueChange = { filterText = it },
                        placeholder = { Text("在歌单内搜索歌曲或歌手...", fontSize = 14.sp) },
                        leadingIcon = { Icon(Icons.Rounded.Search, null, tint = colors.textTertiary) },
                        singleLine = true,
                        shape = RoundedCornerShape(PlaylistFilterRadius),
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 16.dp, vertical = 6.dp),
                    )
                }
            }

            if (filteredTracks.isEmpty()) {
                item {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 56.dp, horizontal = 32.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        Text(
                            text = if (tracks.isEmpty()) "歌单还是空的" else "未找到匹配歌曲",
                            style = MaterialTheme.typography.titleMedium,
                            color = colors.textSecondary,
                        )
                        Spacer(Modifier.height(6.dp))
                        Text(
                            text = "去「发现」或「搜索」添加喜欢的曲目吧",
                            style = MaterialTheme.typography.bodyMedium,
                            color = colors.textTertiary,
                        )
                    }
                }
            } else {
                itemsIndexed(filteredTracks, key = { _, t -> t.id }) { idx, track ->
                    TrackRow(
                        music = track,
                        index = idx,
                        isCurrent = playerState.currentTrack?.id == track.id,
                        isPlaying = playerState.isPlaying,
                        showAlbum = settings.showAlbumName,
                        showDuration = settings.showTrackDuration,
                        onClick = { vm.player.playList(filteredTracks, idx, title) },
                        onMoreClick = { vm.openTrackActions(track) },
                    )
                    if (idx < filteredTracks.lastIndex) {
                        HorizontalDivider(
                            color = colors.separator,
                            thickness = 0.5.dp,
                            modifier = Modifier.padding(start = 76.dp, end = 16.dp),
                        )
                    }
                }
            }
        }

        // Floating Liquid Glass Back Button
        GlassCircleIconButton(
            onClick = { vm.closeDetail() },
            modifier = Modifier
                .align(Alignment.TopStart)
                .statusBarsPadding()
                .padding(start = 16.dp, top = 10.dp),
        ) {
            Icon(
                imageVector = Icons.AutoMirrored.Rounded.ArrowBack,
                contentDescription = "返回",
                tint = colors.textPrimary,
                modifier = Modifier.size(21.dp),
            )
        }
    }
}
