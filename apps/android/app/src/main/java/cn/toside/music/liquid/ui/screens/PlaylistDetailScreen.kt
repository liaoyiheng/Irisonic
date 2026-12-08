package cn.toside.music.liquid.ui.screens

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.LocalOverscrollConfiguration
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.BookmarkAdd
import androidx.compose.material.icons.rounded.DeleteOutline
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.MoreHoriz
import androidx.compose.material.icons.rounded.Share
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import cn.toside.music.liquid.cloud.CloudShareTarget
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.PlaylistIds
import cn.toside.music.liquid.data.model.UserPlaylist
import cn.toside.music.liquid.ui.DetailRoute
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.OnlineDetailUiState
import cn.toside.music.liquid.ui.downloadTracks
import cn.toside.music.liquid.ui.adaptive.LiquidWidthSizeClass
import cn.toside.music.liquid.ui.adaptive.LocalDockScrollConnection
import cn.toside.music.liquid.ui.adaptive.LocalImmersiveTintReporter
import cn.toside.music.liquid.ui.adaptive.LocalLiquidWindowClass
import cn.toside.music.liquid.ui.adaptive.LocalTopBarClearance
import cn.toside.music.liquid.ui.components.GlassCircleIconButton
import cn.toside.music.liquid.ui.components.LiquidGlassVariant
import cn.toside.music.liquid.ui.components.LiquidPopoverItem
import cn.toside.music.liquid.ui.components.LiquidPopoverMenu
import cn.toside.music.liquid.ui.components.LiquidScrollEdgeEffect
import cn.toside.music.liquid.ui.components.rememberCoverPalette
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.map

private data class DetailPlaybackState(
    val currentTrackId: String?,
    val currentTrackSource: String?,
    val queueIndex: Int,
    val queueSourceName: String,
    val isPlaying: Boolean,
    val isBuffering: Boolean,
)

private val DetailNavHeight = 62.dp
private val DetailNavButtonSize = 40.dp
private val DetailEdgeHeight = 28.dp

@Composable
fun PlaylistDetailScreen(
    vm: MainViewModel,
    route: DetailRoute,
    bottomClearanceDp: Float,
    modifier: Modifier = Modifier,
) {
    val playback by remember(vm) {
        vm.player.state.map { st ->
            DetailPlaybackState(
                currentTrackId = st.currentTrack?.id,
                currentTrackSource = st.currentTrack?.source,
                queueIndex = st.queueIndex,
                queueSourceName = st.queueSourceName,
                isPlaying = st.isPlaying,
                isBuffering = st.isResolvingUrl || st.isBuffering,
            )
        }.distinctUntilChanged()
    }.collectAsState(initial = remember(vm) {
        val st = vm.player.state.value
        DetailPlaybackState(
            st.currentTrack?.id, st.currentTrack?.source, st.queueIndex,
            st.queueSourceName, st.isPlaying, st.isResolvingUrl || st.isBuffering,
        )
    })
    val settings by vm.settings.collectAsState()
    val playlists by vm.playlists.collectAsState()
    val downloadedTrackIds by vm.downloadedTrackIds.collectAsState()
    val online by vm.onlineDetail.collectAsState()
    val localId = (route as? DetailRoute.LocalPlaylist)?.playlistId
    val localTracks by remember(vm, localId) {
        if (localId == null) flowOf(emptyList()) else vm.repo.observePlaylistTracks(localId)
    }.collectAsState(initial = emptyList())
    val localPlaylist = remember(playlists, localId) { playlists.firstOrNull { it.id == localId } }
    val tracks = if (localId == null) online.tracks else localTracks
    val content = remember(route, localPlaylist, online, tracks) { detailHeroContent(route, localPlaylist, online, tracks) }
    val playingIndex = remember(playback.currentTrackId, playback.currentTrackSource, playback.queueIndex, playback.queueSourceName, tracks, content.title) {
        currentTrackIndex(playback, tracks, content.title)
    }
    val colors = LocalLiquidColors.current
    val reportTint = LocalImmersiveTintReporter.current
    val palette = rememberCoverPalette(content.coverUrl, colors.isDark)
    val pageColor = lerp(colors.background, palette.dominant, if (colors.isDark) 0.10f else 0.06f)
    val artColor = if (colors.isDark) palette.darkMuted else palette.dominant
    val topColor = lerp(pageColor, artColor, if (colors.isDark) 0.58f else 0.29f)
    val middle = lerp(pageColor, palette.darkVibrant, if (colors.isDark) 0.31f else 0.12f)
    val backdrop = remember(topColor, middle, pageColor) {
        Brush.verticalGradient(0f to topColor, 0.36f to lerp(topColor, middle, 0.45f), 0.68f to middle, 1f to pageColor)
    }
    SideEffect { reportTint(if (colors.isDark) topColor else null) }
    DisposableEffect(reportTint) { onDispose { reportTint(null) } }

    DetailPageLayout(
        route, online, tracks, content, pageColor, backdrop, bottomClearanceDp.dp + 12.dp, modifier,
        hero = { heroModifier, layout, offset, pull ->
            DetailHeroHeader(
                content, layout.horizontal, layout.short, layout.split, tracks.isNotEmpty(),
                { vm.player.playList(tracks, 0, content.title, shuffle = false) },
                { vm.player.playList(tracks, 0, content.title, shuffle = true) },
                offset, pull, heroModifier, fullBleedInset = layout.margin.takeIf { layout.fullBleed },
                fadeTargetColor = pageColor,
                onDownloadAll = { vm.downloadTracks(tracks) },
            )
        },
        trackItems = { inset, width, short ->
            detailTrackItems(
                route, tracks, online, inset,
                DetailTrackColumns(
                    settings.showAlbumName, settings.showTrackDuration,
                    albumColumn = settings.showAlbumName && width >= 500.dp && !short,
                    durationColumn = settings.showTrackDuration && width >= 326.dp,
                ),
                currentTrackIndex = playingIndex,
                isPlaying = playback.isPlaying,
                isBuffering = playback.isBuffering,
                downloadedTrackIds = downloadedTrackIds,
                onPlayTrack = { idx ->
                    if (idx == playingIndex) vm.player.togglePlayPause()
                    else vm.player.playList(tracks, idx, content.title, recordAudition = localId == null)
                },
                onRetry = { retryDetail(vm, route) },
                vm = vm,
            )
        },
        onLoadMore = vm::loadMoreOnlineDetail,
        actions = {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                if (tracks.isNotEmpty()) {
                    DetailNavButton({
                        vm.openCloudShareSheet(
                            CloudShareTarget.Playlist(title = content.title, tracks = tracks, playlistId = localId),
                        )
                    }) {
                        Icon(Icons.Rounded.Share, "分享给亲友", tint = colors.textPrimary)
                    }
                }
                when {
                    localId == null && tracks.isNotEmpty() -> DetailNavButton(vm::collectCurrentOnlineList) {
                        Icon(Icons.Rounded.BookmarkAdd, "收藏歌单", tint = colors.textPrimary)
                    }
                    localPlaylist != null && !localPlaylist.isBuiltIn && localId != PlaylistIds.DEFAULT && localId != PlaylistIds.LOVE ->
                        key(localId) { LocalPlaylistActions(localPlaylist, vm) }
                    tracks.isEmpty() -> Spacer(Modifier.size(DetailNavButtonSize))
                }
            }
        },
        onBack = vm::closeDetail,
    )
}

private fun currentTrackIndex(playback: DetailPlaybackState, tracks: List<MusicInfo>, title: String): Int {
    val id = playback.currentTrackId ?: return -1
    val source = playback.currentTrackSource
    fun matches(track: MusicInfo) = track.id == id && (source == null || track.source == source)
    val queueIndex = playback.queueIndex
    if (playback.queueSourceName == title && queueIndex in tracks.indices && matches(tracks[queueIndex])) {
        return queueIndex
    }
    return tracks.indexOfFirst(::matches)
}

private fun retryDetail(vm: MainViewModel, route: DetailRoute) {
    when (route) {
        is DetailRoute.OnlineSongList -> vm.openOnlineSongList(route.item)
        is DetailRoute.Leaderboard -> vm.openLeaderboard(route.item)
        is DetailRoute.LocalPlaylist, DetailRoute.Downloads, is DetailRoute.ShareInbox,
        is DetailRoute.Album, is DetailRoute.Artist -> Unit
    }
}

internal data class DetailLayout(val short: Boolean, val split: Boolean, val horizontal: Boolean, val margin: Dp, val leftWidth: Dp) {
    val fullBleed get() = !split && !short && !horizontal
}

@Composable
internal fun detailLayout(width: Dp, height: Dp): DetailLayout {
    val window = LocalLiquidWindowClass.current
    val compact = window.widthSizeClass == LiquidWidthSizeClass.Compact
    val short = window.isCompactHeight || height < 480.dp
    val split = if (short) width >= 610.dp && !compact else window.prefersTwoPaneDetail && width >= 660.dp
    val horizontal = !split && width >= 420.dp && (!compact || short)
    val margin = when {
        width < 460.dp || short -> 16.dp
        horizontal || split -> window.horizontalMargin.coerceIn(20.dp, 32.dp)
        else -> 20.dp
    }
    val leftWidth = if (short) (width * 0.34f).coerceIn(212.dp, 244.dp) else (width * 0.37f).coerceIn(246.dp, 340.dp)
    return DetailLayout(short, split, horizontal, margin, leftWidth)
}

@Composable
private fun DetailPageLayout(
    route: DetailRoute,
    online: OnlineDetailUiState,
    tracks: List<MusicInfo>,
    content: DetailHeroContent,
    pageColor: Color,
    backdrop: Brush,
    bottomClearance: Dp,
    modifier: Modifier,
    hero: @Composable (Modifier, DetailLayout, () -> Int, () -> Float) -> Unit,
    trackItems: LazyListScope.(Dp, Dp, Boolean) -> Unit,
    onLoadMore: () -> Unit,
    actions: @Composable () -> Unit,
    onBack: () -> Unit,
) {
    val top = LocalTopBarClearance.current
    val dock = LocalDockScrollConnection.current
    BoxWithConstraints(modifier.fillMaxSize()) {
        val layout = detailLayout(maxWidth, maxHeight)
        val fullBleed = layout.fullBleed
        Box(Modifier.matchParentSize().background(pageColor))
        val list = key(route, layout.split) { rememberLazyListState() }
        val overscroll = rememberDetailOverscroll(list, fullBleed)
        val pull = remember(overscroll) { { overscroll.pull } }
        val offset = remember(list) { { if (list.firstVisibleItemIndex == 0) list.firstVisibleItemScrollOffset else 0 } }
        val collapseDistance = with(LocalDensity.current) { if (layout.horizontal) 196.dp.toPx() else 260.dp.toPx() }
        val revealState = remember(list, collapseDistance) {
            derivedStateOf { if (list.firstVisibleItemIndex > 0) 1f else (offset() / collapseDistance).coerceIn(0f, 1f) }
        }
        DetailPagination(route, online, tracks.size, layout.split, list, onLoadMore)

        val scrolling = Modifier.fillMaxSize()
            .then(if (dock != null) Modifier.nestedScroll(dock) else Modifier)
            .then(if (fullBleed) Modifier.nestedScroll(overscroll) else Modifier)
        val trackList: @Composable (Modifier) -> Unit = { listModifier ->
            DetailScrollingTracks(listModifier, scrolling, list, layout, bottomClearance, hero = {
                if (fullBleed) {
                    hero(Modifier, layout, offset, pull)
                } else Column(Modifier.fillMaxWidth().background(backdrop)) {
                    Spacer(Modifier.statusBarsPadding().height(top + DetailNavHeight))
                    hero(Modifier.padding(horizontal = layout.margin), layout, offset, pull)
                }
            }, trackItems = trackItems)
        }
        if (layout.split) {
            Box(Modifier.matchParentSize().background(backdrop))
            Row(
                Modifier.fillMaxSize().statusBarsPadding().padding(top = top + DetailNavHeight).padding(horizontal = layout.margin),
                horizontalArrangement = Arrangement.spacedBy(if (layout.short) 16.dp else 24.dp),
            ) {
                hero(
                    Modifier.width(layout.leftWidth).fillMaxHeight().verticalScroll(rememberScrollState())
                        .padding(top = DetailEdgeHeight, bottom = bottomClearance),
                    layout, { 0 }, { 0f },
                )
                trackList(Modifier.weight(1f).fillMaxHeight())
            }
        } else trackList(Modifier.fillMaxSize())
        DetailTopBar(content, layout, top, revealState, pageColor, onBack, actions)
        LiquidScrollEdgeEffect(
            fromTop = false,
            tintColor = pageColor,
            modifier = Modifier.align(Alignment.BottomCenter).navigationBarsPadding(),
        )
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun DetailScrollingTracks(
    modifier: Modifier,
    scrolling: Modifier,
    list: LazyListState,
    layout: DetailLayout,
    bottomClearance: Dp,
    hero: @Composable () -> Unit,
    trackItems: LazyListScope.(Dp, Dp, Boolean) -> Unit,
) {
    BoxWithConstraints(modifier) {
        val inset = if (layout.split) 0.dp else layout.margin
        val rowWidth = maxWidth - inset * 2
        val listContent: @Composable () -> Unit = {
            LazyColumn(
                state = list,
                modifier = scrolling,
                contentPadding = PaddingValues(top = if (layout.split) DetailEdgeHeight else 0.dp, bottom = bottomClearance),
            ) {
                if (!layout.split) item(key = "detail_hero") { hero() }
                trackItems(inset, rowWidth, layout.short)
            }
        }
        if (layout.fullBleed) {
            CompositionLocalProvider(LocalOverscrollConfiguration provides null, content = listContent)
        } else listContent()
    }
}

@Composable
private fun DetailPagination(route: DetailRoute, online: OnlineDetailUiState, count: Int, split: Boolean, list: LazyListState, load: () -> Unit) {
    val threshold = count + if (split) -2 else -1
    val nearEnd by remember(list, threshold) {
        derivedStateOf { (list.layoutInfo.visibleItemsInfo.lastOrNull()?.index ?: -1) >= threshold }
    }
    val canLoad = route !is DetailRoute.LocalPlaylist && route !is DetailRoute.Downloads && count > 0 && online.hasMore &&
        !online.loading && !online.loadingMore && online.error == null
    LaunchedEffect(route, nearEnd, canLoad, online.page) { if (nearEnd && canLoad) load() }
}

@Composable
private fun DetailTopBar(
    content: DetailHeroContent, layout: DetailLayout, top: Dp, revealState: androidx.compose.runtime.State<Float>, color: Color,
    onBack: () -> Unit, actions: @Composable () -> Unit,
) {
    val colors = LocalLiquidColors.current
    val statusBarHeight = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val protectionBrush = remember(color, colors.isDark, statusBarHeight) {
        if (statusBarHeight <= 0.dp) null else {
            val protectionHeight = statusBarHeight + 18.dp
            val protection = color.copy(alpha = if (colors.isDark) 0.60f else 0.55f)
            Brush.verticalGradient(
                0f to protection, statusBarHeight / protectionHeight to protection, 1f to protection.copy(alpha = 0f),
            )
        }
    }
    Column(Modifier.fillMaxWidth()) {
        Box(Modifier.fillMaxWidth()) {
            if (layout.fullBleed && protectionBrush != null) {
                // The activity keeps system icons matched to the page theme over any artwork.
                Box(Modifier.fillMaxWidth().height(statusBarHeight + 18.dp)
                    .graphicsLayer { alpha = (1f - revealState.value).coerceIn(0f, 1f) }
                    .background(protectionBrush))
            }
            Box(Modifier.matchParentSize().graphicsLayer { alpha = if (layout.split) 1f else revealState.value }.background(color))
            Row(
                Modifier.fillMaxWidth().statusBarsPadding().padding(top = top).height(DetailNavHeight)
                    .padding(horizontal = layout.margin),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                DetailNavButton(onBack) { Icon(Icons.AutoMirrored.Rounded.ArrowBack, "返回", tint = colors.textPrimary) }
                Column(
                    modifier = Modifier.weight(1f).padding(horizontal = 12.dp).graphicsLayer {
                        alpha = if (layout.split) 0f else ((revealState.value - 0.25f) / 0.75f).coerceIn(0f, 1f)
                    },
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text(content.title, style = MaterialTheme.typography.titleMedium, color = colors.textPrimary,
                        maxLines = 1, overflow = TextOverflow.Ellipsis)
                    if (content.subtitle.isNotBlank() && !layout.short) {
                        Text(content.subtitle, style = MaterialTheme.typography.labelSmall, color = colors.textSecondary,
                            maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
                actions()
            }
        }
        LiquidScrollEdgeEffect(
            isTop = true, visibleAlpha = 1f, tintColor = color,
            modifier = Modifier.graphicsLayer { alpha = if (layout.split) 1f else revealState.value },
        )
    }
}

@Composable
private fun DetailNavButton(onClick: () -> Unit, icon: @Composable () -> Unit) {
    GlassCircleIconButton(onClick, size = DetailNavButtonSize, variant = LiquidGlassVariant.Regular, refractionEnabled = true) { icon() }
}

private enum class PlaylistDialog { Rename, Delete }

@Composable
private fun LocalPlaylistActions(playlist: UserPlaylist, vm: MainViewModel) {
    var expanded by remember { mutableStateOf(false) }
    var dialog by remember { mutableStateOf<PlaylistDialog?>(null) }
    Box {
        DetailNavButton({ expanded = true }) {
            Icon(Icons.Rounded.MoreHoriz, "歌单操作", tint = LocalLiquidColors.current.textPrimary)
        }
        LiquidPopoverMenu(expanded, { expanded = false }, width = 184.dp, items = listOf(
            LiquidPopoverItem("rename", "重命名歌单", icon = Icons.Rounded.Edit) { dialog = PlaylistDialog.Rename },
            LiquidPopoverItem("delete", "删除歌单", icon = Icons.Rounded.DeleteOutline, destructive = true, showDividerAbove = true) {
                dialog = PlaylistDialog.Delete
            },
        ))
    }
    dialog?.let { PlaylistActionDialog(playlist, it, vm) { dialog = null } }
}

@Composable
private fun PlaylistActionDialog(playlist: UserPlaylist, dialog: PlaylistDialog, vm: MainViewModel, onDismiss: () -> Unit) {
    val colors = LocalLiquidColors.current
    val rename = dialog == PlaylistDialog.Rename
    var name by remember(playlist.id, playlist.name) { mutableStateOf(playlist.name) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(if (rename) "重命名歌单" else "删除歌单", fontWeight = FontWeight.Bold) },
        text = {
            if (rename) OutlinedTextField(name, { name = it }, modifier = Modifier.fillMaxWidth(), singleLine = true,
                placeholder = { Text("输入新的歌单名称") })
            else Text("确定要删除歌单「${playlist.name}」吗？歌单内的曲目列表将被移除，此操作不可撤销。", color = colors.textSecondary)
        },
        confirmButton = {
            TextButton(enabled = !rename || name.isNotBlank(), onClick = {
                onDismiss()
                if (rename) vm.renamePlaylist(playlist.id, name.trim()) else vm.deletePlaylist(playlist.id)
            }) {
                Text(if (rename) "保存" else "删除", color = if (rename) colors.accent else colors.destructive, fontWeight = FontWeight.Bold)
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("取消") } },
    )
}
