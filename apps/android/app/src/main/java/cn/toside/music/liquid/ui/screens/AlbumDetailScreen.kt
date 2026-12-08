package cn.toside.music.liquid.ui.screens

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.LocalOverscrollConfiguration
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import cn.toside.music.liquid.data.model.*
import cn.toside.music.liquid.data.pickBestCoverUrl
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.adaptive.*
import cn.toside.music.liquid.ui.components.*
import cn.toside.music.liquid.ui.downloadTracks
import cn.toside.music.liquid.ui.theme.LiquidTypeScale
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.tabularNums
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map

internal data class CatalogPlaybackSlice(
    val currentTrackId: String?, val currentTrackSource: String?, val queueIndex: Int,
    val queueSourceName: String, val isPlaying: Boolean, val isBuffering: Boolean,
)

private data class AlbumScreenModel(
    val album: AlbumSummary, val routeAlbum: AlbumSummary, val coverUrl: String?,
    val description: String?, val tracks: List<MusicInfo>, val loading: Boolean, val error: String?,
    val playingIndex: Int, val playback: CatalogPlaybackSlice, val downloadedIds: Set<String>, val queueName: String,
)

private val CatalogNavHeight = 62.dp
private val AlbumTrackNumberWidth = 32.dp
private val AlbumTrackGap = 10.dp

@Composable
internal fun rememberCatalogPlayback(vm: MainViewModel): CatalogPlaybackSlice {
    val initial = remember(vm) {
        val st = vm.player.state.value
        CatalogPlaybackSlice(st.currentTrack?.id, st.currentTrack?.source, st.queueIndex, st.queueSourceName, st.isPlaying, st.isResolvingUrl || st.isBuffering)
    }
    return remember(vm) {
        vm.player.state.map { st ->
            CatalogPlaybackSlice(st.currentTrack?.id, st.currentTrack?.source, st.queueIndex, st.queueSourceName, st.isPlaying, st.isResolvingUrl || st.isBuffering)
        }.distinctUntilChanged()
    }.collectAsState(initial = initial).value
}

internal fun resolveCatalogPlayingIndex(playback: CatalogPlaybackSlice, tracks: List<MusicInfo>, queueName: String): Int {
    val id = playback.currentTrackId ?: return -1
    val src = playback.currentTrackSource
    if (playback.queueSourceName == queueName) {
        val indexed = tracks.getOrNull(playback.queueIndex)
        if (indexed != null && indexed.id == id && indexed.source == src) return playback.queueIndex
    }
    return tracks.indexOfFirst { it.id == id && it.source == src }
}

@Composable
fun AlbumDetailScreen(vm: MainViewModel, album: AlbumSummary, bottomClearanceDp: Float, modifier: Modifier = Modifier) {
    val state by vm.albumDetail.collectAsState()
    val matchesRoute = state.album?.let { it.source == album.source && it.id == album.id } == true
    val currentAlbum = if (matchesRoute) state.album ?: album else album
    val tracks = if (matchesRoute) state.tracks else emptyList()
    val playback = rememberCatalogPlayback(vm)
    val downloadedIds by vm.downloadedTrackIds.collectAsState()
    val queueName = "专辑: ${currentAlbum.name}"
    val coverUrl = remember(currentAlbum.picUrl, tracks) {
        pickBestCoverUrl(currentAlbum.picUrl) ?: pickBestCoverUrl(tracks.firstNotNullOfOrNull { it.picUrl })
    }
    val model = AlbumScreenModel(
        currentAlbum, album, coverUrl, if (matchesRoute) state.description else null, tracks,
        (state.loading || !matchesRoute) && tracks.isEmpty(), if (matchesRoute) state.error else null,
        remember(playback, tracks, queueName) { resolveCatalogPlayingIndex(playback, tracks, queueName) },
        playback, downloadedIds, queueName,
    )
    val colors = LocalLiquidColors.current
    val palette = rememberCoverPalette(coverUrl, colors.isDark)
    val pageColor = lerp(colors.background, palette.dominant, if (colors.isDark) 0.10f else 0.05f)
    val topGlow = lerp(pageColor, if (colors.isDark) palette.darkVibrant else palette.dominant, if (colors.isDark) 0.56f else 0.24f)
    val backdrop = remember(topGlow, pageColor) { Brush.verticalGradient(0f to topGlow, 0.44f to lerp(topGlow, pageColor, 0.55f), 1f to pageColor) }
    val reportTint = LocalImmersiveTintReporter.current
    SideEffect { reportTint(if (colors.isDark) topGlow else null) }
    DisposableEffect(reportTint) { onDispose { reportTint(null) } }
    AlbumDetailBody(vm, model, pageColor, backdrop, bottomClearanceDp.dp + 16.dp, modifier)
}

@Composable
private fun AlbumDetailBody(
    vm: MainViewModel, model: AlbumScreenModel, pageColor: Color, backdrop: Brush, bottomClearance: Dp, modifier: Modifier,
) {
    val topClearance = LocalTopBarClearance.current
    val dock = LocalDockScrollConnection.current
    val onOpenArtist = {
        if (model.album.artistName.isNotBlank()) {
            vm.openArtist(ArtistSummary(id = model.album.artistId ?: "name:${model.album.artistName}", name = model.album.artistName, source = model.album.source))
        }
    }
    val onPlayAll = { vm.player.playList(model.tracks, 0, model.queueName, shuffle = false) }
    val onShuffleAll = { vm.player.playList(model.tracks, 0, model.queueName, shuffle = true) }

    BoxWithConstraints(modifier.fillMaxSize().background(pageColor)) {
        val containerWidth = maxWidth
        val layout = detailLayout(containerWidth, maxHeight)
        val listState = key(model.routeAlbum.source, model.routeAlbum.id, layout.split) { rememberLazyListState() }
        val overscroll = rememberDetailOverscroll(listState, layout.fullBleed)
        val pull = remember(overscroll) { { overscroll.pull } }
        val offset = remember(listState) { { if (listState.firstVisibleItemIndex == 0) listState.firstVisibleItemScrollOffset else 0 } }
        val collapsePx = with(LocalDensity.current) { if (layout.horizontal) 196.dp.toPx() else 260.dp.toPx() }
        val revealState = remember(listState, collapsePx) {
            derivedStateOf { if (listState.firstVisibleItemIndex > 0) 1f else (offset() / collapsePx).coerceIn(0f, 1f) }
        }
        val scrollHook = Modifier
            .then(if (dock != null) Modifier.nestedScroll(dock) else Modifier)
            .then(if (layout.fullBleed) Modifier.nestedScroll(overscroll) else Modifier)
        if (layout.split) {
            Box(Modifier.matchParentSize().background(backdrop))
            Row(
                Modifier.fillMaxSize().statusBarsPadding().padding(top = topClearance + CatalogNavHeight).padding(horizontal = layout.margin),
                horizontalArrangement = Arrangement.spacedBy(if (layout.short) 16.dp else 28.dp),
            ) {
                AlbumHeroSection(
                    model, layout, containerWidth, topClearance, pageColor, backdrop, { 0 }, { 0f },
                    onOpenArtist, onPlayAll, onShuffleAll,
                    Modifier.width(layout.leftWidth).fillMaxHeight().verticalScroll(rememberScrollState()).padding(top = 12.dp, bottom = bottomClearance),
                )
                AlbumTrackLazyList(listState, Modifier.weight(1f).fillMaxHeight().then(scrollHook), bottomClearance, 0.dp, false, model, vm, null)
            }
        } else {
            AlbumTrackLazyList(listState, Modifier.fillMaxSize().then(scrollHook), bottomClearance, layout.margin, layout.fullBleed, model, vm) {
                AlbumHeroSection(model, layout, containerWidth, topClearance, pageColor, backdrop, offset, pull, onOpenArtist, onPlayAll, onShuffleAll)
            }
        }
        CatalogFloatingTopBar(
            model.album.name, model.album.artistName, revealState, pinnedTitleHidden = layout.split,
            margin = layout.margin, topClearance = topClearance, barColor = pageColor, onBack = vm::closeDetail,
            fullBleed = layout.fullBleed,
            actions = { AlbumOverflowMenu(vm, model.album, model.tracks, onOpenArtist) },
        )
        LiquidScrollEdgeEffect(fromTop = false, tintColor = pageColor, modifier = Modifier.align(Alignment.BottomCenter).navigationBarsPadding())
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun AlbumTrackLazyList(
    listState: LazyListState, modifier: Modifier, bottomClearance: Dp, horizontalPadding: Dp,
    fullBleed: Boolean, model: AlbumScreenModel, vm: MainViewModel, heroItem: (@Composable () -> Unit)?,
) {
    val listContent: @Composable () -> Unit = {
        LazyColumn(state = listState, modifier = modifier, contentPadding = PaddingValues(bottom = bottomClearance)) {
            if (heroItem != null) item(key = "album_hero") { heroItem() }
            if (model.tracks.isEmpty()) {
                item(key = "album_status") {
                    CatalogStatusState(model.loading, model.error, "正在加载专辑曲目…", "暂无可展示的专辑曲目") { vm.openAlbum(model.routeAlbum) }
                }
                return@LazyColumn
            }
            albumTrackListItems(model, horizontalPadding, vm)
            item(key = "album_colophon") { AlbumFooterColophon(model.album, model.tracks.size, horizontalPadding) }
        }
    }
    if (fullBleed) {
        CompositionLocalProvider(LocalOverscrollConfiguration provides null, content = listContent)
    } else listContent()
}

private fun LazyListScope.albumTrackListItems(model: AlbumScreenModel, horizontalPadding: Dp, vm: MainViewModel) {
    itemsIndexed(model.tracks, key = { idx, t -> "${t.source}:${t.id}:$idx" }, contentType = { _, _ -> "album_track_row" }) { index, track ->
        var menuOpen by remember(model.album.id, track) { mutableStateOf(false) }
        val isCurrent = model.playingIndex == index
        val showCollabArtist = track.singer.isNotBlank() && !track.singer.trim().equals(model.album.artistName.trim(), ignoreCase = true)
        AlbumTrackRow(
            index, track, showCollabArtist, isCurrent, model.playback.isPlaying, isCurrent && model.playback.isBuffering,
            track.id in model.downloadedIds, Modifier.padding(horizontal = horizontalPadding),
            onClick = { vm.player.playList(model.tracks, index, model.queueName, shuffle = false) }, onMore = { menuOpen = true },
        ) {
            if (menuOpen) {
                CompositionLocalProvider(LocalPopoverHeader provides { CatalogTrackMenuHeader(track) }) {
                    DetailTrackActionPopover(vm, track) { menuOpen = false }
                }
            }
        }
        if (index < model.tracks.lastIndex) {
            HorizontalDivider(
                modifier = Modifier.padding(start = horizontalPadding + AlbumTrackNumberWidth + AlbumTrackGap + 6.dp, end = horizontalPadding + 8.dp),
                color = LocalLiquidColors.current.divider, thickness = 0.5.dp,
            )
        }
    }
}

@Composable
private fun AlbumHeroSection(
    model: AlbumScreenModel,
    layout: DetailLayout,
    containerWidth: Dp,
    topClearance: Dp,
    pageColor: Color,
    backdrop: Brush,
    scrollOffset: () -> Int,
    pull: () -> Float,
    onOpenArtist: () -> Unit,
    onPlayAll: () -> Unit,
    onShuffleAll: () -> Unit,
    modifier: Modifier = Modifier,
) {
    when {
        layout.fullBleed -> {
            val coverHeight = containerWidth.coerceIn(320.dp, 440.dp)
            Column(modifier.fillMaxWidth()) {
                FullBleedCover(model.coverUrl, model.album.name, coverHeight, scrollOffset, pull, pageColor)
                AlbumHeroDetails(
                    model, alignStart = false, onOpenArtist = onOpenArtist, onPlayAll = onPlayAll, onShuffleAll = onShuffleAll,
                    modifier = Modifier.fillMaxWidth().padding(start = layout.margin, end = layout.margin, bottom = 20.dp),
                )
            }
        }
        layout.split -> {
            val coverSize = if (layout.short) 120.dp else 220.dp
            Column(modifier, horizontalAlignment = Alignment.Start) {
                AlbumCoverCard(model.coverUrl, model.album.name, coverSize)
                Spacer(Modifier.height(if (layout.short) 12.dp else 18.dp))
                AlbumHeroDetails(model, alignStart = true, onOpenArtist, onPlayAll, onShuffleAll, Modifier.fillMaxWidth())
            }
        }
        layout.horizontal -> {
            val coverSize = if (layout.short) 120.dp else (containerWidth * 0.33f).coerceIn(146.dp, 204.dp)
            Box(modifier.fillMaxWidth().background(backdrop)) {
                Row(
                    Modifier.fillMaxWidth().statusBarsPadding()
                        .padding(top = topClearance + CatalogNavHeight + 8.dp, start = layout.margin, end = layout.margin, bottom = 20.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(if (layout.short) 16.dp else 24.dp),
                ) {
                    AlbumCoverCard(model.coverUrl, model.album.name, coverSize)
                    AlbumHeroDetails(model, alignStart = true, onOpenArtist, onPlayAll, onShuffleAll, Modifier.weight(1f))
                }
            }
        }
        else -> {
            Box(modifier.fillMaxWidth().background(backdrop)) {
                Column(
                    Modifier.fillMaxWidth().statusBarsPadding()
                        .padding(top = topClearance + CatalogNavHeight + 8.dp, start = layout.margin, end = layout.margin, bottom = 20.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    AlbumCoverCard(model.coverUrl, model.album.name, 120.dp)
                    Spacer(Modifier.height(12.dp))
                    AlbumHeroDetails(model, alignStart = false, onOpenArtist, onPlayAll, onShuffleAll, Modifier.fillMaxWidth())
                }
            }
        }
    }
}

@Composable
private fun AlbumCoverCard(coverUrl: String?, albumName: String, coverSize: Dp) {
    val colors = LocalLiquidColors.current
    val coverShape = RoundedCornerShape(20.dp)
    Box(
        Modifier.size(coverSize).drawBehind {
            drawRoundRect(
                color = colors.glassShadow.copy(alpha = if (colors.isDark) 0.55f else 0.24f),
                topLeft = Offset(12f, 22f), size = Size(size.width - 24f, size.height - 10f), cornerRadius = CornerRadius(24.dp.toPx()),
            )
        }.border(0.6.dp, Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.34f), Color.Transparent)), coverShape),
    ) { CoverArt(coverUrl, Modifier.fillMaxSize(), cornerRadius = 20.dp, placeholderSeed = albumName) }
}

@Composable
private fun AlbumHeroDetails(
    model: AlbumScreenModel, alignStart: Boolean, onOpenArtist: () -> Unit,
    onPlayAll: () -> Unit, onShuffleAll: () -> Unit, modifier: Modifier = Modifier,
) {
    val album = model.album
    val colors = LocalLiquidColors.current
    val alignment = if (alignStart) Alignment.Start else Alignment.CenterHorizontally
    val textAlign = if (alignStart) TextAlign.Start else TextAlign.Center
    val metaText = remember(album, model.tracks.size) {
        val count = maxOf(album.trackCount, model.tracks.size)
        listOfNotNull(
            MusicSources.displayName(album.source), album.publishTime?.takeIf { it.isNotBlank() },
            album.company?.takeIf { it.isNotBlank() }, count.takeIf { it > 0 }?.let { "$it 首" },
        ).joinToString(" · ")
    }
    Column(modifier = modifier, horizontalAlignment = alignment) {
        Text(album.name, style = LiquidTypeScale.title2, color = colors.textPrimary, textAlign = textAlign, maxLines = 2, overflow = TextOverflow.Ellipsis)
        if (album.artistName.isNotBlank()) {
            Spacer(Modifier.height(4.dp))
            Text(
                album.artistName, style = LiquidTypeScale.title3.copy(fontWeight = FontWeight.SemiBold), color = colors.accent,
                textAlign = textAlign, maxLines = 1, overflow = TextOverflow.Ellipsis,
                modifier = Modifier.clip(RoundedCornerShape(8.dp))
                    .semantics { role = Role.Button; contentDescription = "查看歌手：${album.artistName}" }
                    .liquidPress(pressedScale = 0.96f, shape = RoundedCornerShape(8.dp), onClick = onOpenArtist)
                    .padding(horizontal = 6.dp, vertical = 2.dp),
            )
        }
        if (metaText.isNotBlank()) {
            Text(metaText, style = LiquidTypeScale.caption1.copy(fontWeight = FontWeight.Medium), color = colors.textSecondary, textAlign = textAlign, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 4.dp))
        }
        Spacer(Modifier.height(16.dp))
        CatalogDualActionPills(model.tracks.isNotEmpty(), onPlayAll, onShuffleAll, Modifier.widthIn(max = 360.dp).fillMaxWidth())
        model.description?.let { CatalogExpandableBio(album.id, it, textAlign) }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun AlbumTrackRow(
    index: Int, track: MusicInfo, showCollabArtist: Boolean, isCurrent: Boolean, isPlaying: Boolean,
    isBuffering: Boolean, isDownloaded: Boolean, modifier: Modifier, onClick: () -> Unit, onMore: () -> Unit,
    menu: @Composable () -> Unit,
) {
    val colors = LocalLiquidColors.current
    Row(
        modifier = modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp))
            .background(if (isCurrent) colors.accentSoft else Color.Transparent)
            .combinedClickable(onClick = onClick, onLongClick = onMore)
            .padding(start = 6.dp, end = 2.dp, top = 9.dp, bottom = 9.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.width(AlbumTrackNumberWidth), contentAlignment = Alignment.Center) {
            when {
                isCurrent && isBuffering -> CircularProgressIndicator(Modifier.size(14.dp), color = colors.accent, strokeWidth = 2.dp)
                isCurrent -> PlayingEqualizer(isPlaying = isPlaying, color = colors.accent)
                else -> Text("${index + 1}", style = LiquidTypeScale.subhead.tabularNums(), color = colors.textSecondary, maxLines = 1)
            }
        }
        Spacer(Modifier.width(AlbumTrackGap))
        Column(Modifier.weight(1f)) {
            Text(track.name, style = LiquidTypeScale.body.copy(fontWeight = if (isCurrent) FontWeight.Bold else FontWeight.Medium), color = if (isCurrent) colors.accent else colors.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (showCollabArtist) Text(track.singer, style = LiquidTypeScale.footnote, color = colors.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        if (isDownloaded) Icon(Icons.Rounded.DownloadDone, "已下载", tint = colors.accent.copy(alpha = 0.80f), modifier = Modifier.padding(start = 6.dp).size(15.dp))
        track.interval?.takeIf { it.isNotBlank() }?.let {
            Text(it, style = LiquidTypeScale.footnote.tabularNums(), color = colors.textSecondary, modifier = Modifier.padding(start = 8.dp), maxLines = 1)
        }
        Box {
            Box(Modifier.size(40.dp).clip(RoundedCornerShape(20.dp)).clickable(onClick = onMore), contentAlignment = Alignment.Center) {
                Icon(Icons.Rounded.MoreHoriz, "曲目操作：${track.name}", Modifier.size(20.dp), tint = colors.textSecondary)
            }
            menu()
        }
    }
}

@Composable
private fun AlbumFooterColophon(album: AlbumSummary, trackCount: Int, horizontalPadding: Dp) {
    val colors = LocalLiquidColors.current
    Column(Modifier.fillMaxWidth().padding(horizontal = horizontalPadding + 8.dp, vertical = 20.dp)) {
        HorizontalDivider(color = colors.divider, thickness = 0.5.dp)
        Spacer(Modifier.height(16.dp))
        album.publishTime?.takeIf { it.isNotBlank() }?.let { Text(it, style = LiquidTypeScale.footnote, color = colors.textSecondary) }
        Text("$trackCount 首歌曲", style = LiquidTypeScale.footnote.tabularNums(), color = colors.textSecondary)
        val publisher = listOfNotNull(album.company?.takeIf { it.isNotBlank() }, MusicSources.displayName(album.source)).joinToString(" · ")
        if (publisher.isNotBlank()) Text(publisher, style = LiquidTypeScale.caption1, color = colors.textTertiary, modifier = Modifier.padding(top = 2.dp))
    }
}

@Composable
private fun AlbumOverflowMenu(vm: MainViewModel, album: AlbumSummary, tracks: List<MusicInfo>, onOpenArtist: () -> Unit) {
    var expanded by remember { mutableStateOf(false) }
    val items = buildList {
        add(LiquidPopoverItem("collect_album", "收藏专辑为歌单", icon = Icons.Rounded.BookmarkAdd) { vm.collectCurrentAlbum() })
        if (album.artistName.isNotBlank()) add(LiquidPopoverItem("album_artist", "查看歌手", subtitle = album.artistName, icon = Icons.Rounded.Person) { onOpenArtist() })
        add(LiquidPopoverItem("download_album", "下载整张专辑", icon = Icons.Rounded.Download, showDividerAbove = true) { vm.downloadTracks(tracks) })
    }
    Box {
        GlassCircleIconButton({ expanded = true }, size = 40.dp, variant = LiquidGlassVariant.Regular, refractionEnabled = true) {
            Icon(Icons.Rounded.MoreHoriz, "专辑操作", tint = LocalLiquidColors.current.textPrimary)
        }
        LiquidPopoverMenu(expanded, { expanded = false }, width = 206.dp, items = items)
    }
}

@Composable
internal fun CatalogFloatingTopBar(
    title: String, subtitle: String, revealState: State<Float>, pinnedTitleHidden: Boolean,
    margin: Dp, topClearance: Dp, barColor: Color, onBack: () -> Unit,
    fullBleed: Boolean = false, actions: @Composable () -> Unit,
) {
    val colors = LocalLiquidColors.current
    val statusBarHeight = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val protectionBrush = remember(barColor, colors.isDark, statusBarHeight) {
        if (statusBarHeight <= 0.dp) null else {
            val protectionHeight = statusBarHeight + 18.dp
            val protection = barColor.copy(alpha = if (colors.isDark) 0.60f else 0.55f)
            Brush.verticalGradient(
                0f to protection, statusBarHeight / protectionHeight to protection, 1f to protection.copy(alpha = 0f),
            )
        }
    }
    Column(Modifier.fillMaxWidth()) {
        Box(Modifier.fillMaxWidth()) {
            if (fullBleed && protectionBrush != null) {
                // Keep system status bar icons legible over any full-bleed artwork.
                Box(
                    Modifier.fillMaxWidth().height(statusBarHeight + 18.dp)
                        .graphicsLayer { alpha = (1f - revealState.value).coerceIn(0f, 1f) }
                        .background(protectionBrush),
                )
            }
            Box(Modifier.matchParentSize().graphicsLayer { alpha = if (pinnedTitleHidden) 1f else revealState.value }.background(barColor))
            Row(Modifier.fillMaxWidth().statusBarsPadding().padding(top = topClearance).height(CatalogNavHeight).padding(horizontal = margin), verticalAlignment = Alignment.CenterVertically) {
                GlassCircleIconButton(onBack, size = 40.dp, variant = LiquidGlassVariant.Regular, refractionEnabled = true) {
                    Icon(Icons.AutoMirrored.Rounded.ArrowBack, "返回", tint = colors.textPrimary)
                }
                Column(
                    Modifier.weight(1f).padding(horizontal = 12.dp).graphicsLayer { alpha = if (pinnedTitleHidden) 0f else ((revealState.value - 0.25f) / 0.75f).coerceIn(0f, 1f) },
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text(title, style = LiquidTypeScale.headline, color = colors.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    if (subtitle.isNotBlank()) Text(subtitle, style = LiquidTypeScale.caption2, color = colors.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                actions()
            }
        }
        LiquidScrollEdgeEffect(isTop = true, visibleAlpha = 1f, tintColor = barColor, modifier = Modifier.graphicsLayer { alpha = if (pinnedTitleHidden) 1f else revealState.value })
    }
}

@Composable
internal fun CatalogDualActionPills(enabled: Boolean, onPlayAll: () -> Unit, onShuffleAll: () -> Unit, modifier: Modifier = Modifier) {
    val colors = LocalLiquidColors.current
    Row(modifier = modifier, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        GlassCapsuleButton(onPlayAll, Modifier.weight(1f), height = 48.dp, enabled = enabled, prominent = true) {
            Icon(Icons.Rounded.PlayArrow, null, Modifier.size(21.dp), tint = Color.White)
            Spacer(Modifier.width(6.dp))
            Text("播放", style = LiquidTypeScale.headline.copy(fontWeight = FontWeight.Bold), color = Color.White, maxLines = 1)
        }
        GlassCapsuleButton(onShuffleAll, Modifier.weight(1f), height = 48.dp, enabled = enabled, prominent = false, variant = LiquidGlassVariant.Regular, refractionEnabled = true) {
            Icon(Icons.Rounded.Shuffle, null, Modifier.size(19.dp), tint = colors.accent)
            Spacer(Modifier.width(6.dp))
            Text("随机播放", style = LiquidTypeScale.headline.copy(fontWeight = FontWeight.Bold), color = colors.accent, maxLines = 1)
        }
    }
}

@Composable
private fun CatalogTrackMenuHeader(track: MusicInfo) {
    val colors = LocalLiquidColors.current
    Row(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
        CoverArt(track.picUrl, Modifier.size(40.dp), cornerRadius = 7.dp, placeholderSeed = track.name)
        Column(Modifier.weight(1f)) {
            Text(track.name, style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.SemiBold, color = colors.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(track.singer.ifBlank { "未知艺人" }, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}
