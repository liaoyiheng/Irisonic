package cn.toside.music.liquid.ui.screens

import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.LocalOverscrollConfiguration
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.data.model.AlbumSummary
import cn.toside.music.liquid.data.model.ArtistSummary
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.MusicSources
import cn.toside.music.liquid.data.pickBestCoverUrl
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.adaptive.*
import cn.toside.music.liquid.ui.components.*
import cn.toside.music.liquid.ui.theme.LiquidTypeScale
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import coil.compose.AsyncImage
import coil.request.ImageRequest

private const val DEFAULT_TOP_SONGS_COUNT = 6

private data class ArtistScreenModel(
    val artist: ArtistSummary,
    val routeArtist: ArtistSummary,
    val avatarUrl: String?,
    val description: String?,
    val hotTracks: List<MusicInfo>,
    val albums: List<AlbumSummary>,
    val loading: Boolean,
    val error: String?,
    val playingIndex: Int,
    val isPlaying: Boolean,
    val queueName: String,
)

@Composable
fun ArtistDetailScreen(vm: MainViewModel, artist: ArtistSummary, bottomClearanceDp: Float, modifier: Modifier = Modifier) {
    val state by vm.artistDetail.collectAsState()
    val matchesRoute = state.artist?.let { it.source == artist.source && it.id == artist.id } == true
    val currentArtist = if (matchesRoute) state.artist ?: artist else artist
    val hotTracks = if (matchesRoute) state.hotTracks else emptyList()
    val albums = if (matchesRoute) state.albums else emptyList()
    val playback = rememberCatalogPlayback(vm)
    val queueName = "歌手: ${currentArtist.name}"
    val avatarUrl = remember(currentArtist.picUrl, albums, hotTracks) {
        pickBestCoverUrl(currentArtist.picUrl)
            ?: pickBestCoverUrl(albums.firstNotNullOfOrNull { it.picUrl }, hotTracks.firstNotNullOfOrNull { it.picUrl })
    }
    val model = ArtistScreenModel(
        artist = currentArtist, routeArtist = artist, avatarUrl = avatarUrl,
        description = if (matchesRoute) state.description else null, hotTracks = hotTracks, albums = albums,
        loading = (state.loading || !matchesRoute) && hotTracks.isEmpty() && albums.isEmpty(),
        error = if (matchesRoute) state.error else null,
        playingIndex = remember(playback, hotTracks, queueName) { resolveCatalogPlayingIndex(playback, hotTracks, queueName) },
        isPlaying = playback.isPlaying, queueName = queueName,
    )
    val colors = LocalLiquidColors.current
    val palette = rememberCoverPalette(avatarUrl, colors.isDark)
    val pageColor = lerp(colors.background, palette.dominant, if (colors.isDark) 0.10f else 0.05f)
    val topGlow = lerp(pageColor, if (colors.isDark) palette.darkVibrant else palette.vibrant, if (colors.isDark) 0.54f else 0.22f)
    val radialColor = lerp(topGlow, palette.vibrant, if (colors.isDark) 0.28f else 0.16f)
    val reportTint = LocalImmersiveTintReporter.current
    SideEffect { reportTint(if (colors.isDark) topGlow else null) }
    DisposableEffect(reportTint) { onDispose { reportTint(null) } }
    ArtistDetailBody(vm, model, pageColor, topGlow, radialColor, bottomClearanceDp.dp + 16.dp, modifier)
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun ArtistDetailBody(
    vm: MainViewModel,
    model: ArtistScreenModel,
    pageColor: Color,
    topGlow: Color,
    radialColor: Color,
    bottomClearance: Dp,
    modifier: Modifier,
) {
    val window = LocalLiquidWindowClass.current
    val topClearance = LocalTopBarClearance.current
    val dock = LocalDockScrollConnection.current
    var showAllSongs by rememberSaveable(model.routeArtist.source, model.routeArtist.id) { mutableStateOf(false) }
    val onPlayAll = { vm.player.playList(model.hotTracks, 0, model.queueName, shuffle = false) }
    val onShuffleAll = { vm.player.playList(model.hotTracks, 0, model.queueName, shuffle = true) }

    BoxWithConstraints(modifier.fillMaxSize().background(pageColor)) {
        val containerWidth = maxWidth
        val layout = detailLayout(containerWidth, maxHeight)
        val isWide = containerWidth >= 600.dp
        val listState = key(model.routeArtist.source, model.routeArtist.id) { rememberLazyListState() }
        val overscroll = rememberDetailOverscroll(listState, layout.fullBleed)
        val pull = remember(overscroll) { { overscroll.pull } }
        val offset = remember(listState) { { if (listState.firstVisibleItemIndex == 0) listState.firstVisibleItemScrollOffset else 0 } }
        val collapsePx = with(LocalDensity.current) { if (layout.horizontal) 196.dp.toPx() else 260.dp.toPx() }
        val revealState = remember(listState, collapsePx) {
            derivedStateOf { if (listState.firstVisibleItemIndex > 0) 1f else (offset() / collapsePx).coerceIn(0f, 1f) }
        }
        val visibleTracks = remember(model.hotTracks, showAllSongs) {
            if (showAllSongs) model.hotTracks else model.hotTracks.take(DEFAULT_TOP_SONGS_COUNT)
        }
        val listModifier = Modifier.fillMaxSize()
            .then(if (dock != null) Modifier.nestedScroll(dock) else Modifier)
            .then(if (layout.fullBleed) Modifier.nestedScroll(overscroll) else Modifier)
        val listContent: @Composable () -> Unit = {
            LazyColumn(state = listState, modifier = listModifier, contentPadding = PaddingValues(bottom = bottomClearance)) {
                item(key = "artist_hero") {
                    ArtistHeroHeader(
                        model, layout, containerWidth, isWide, topClearance, topGlow, radialColor, pageColor,
                        offset, pull, onPlayAll, onShuffleAll,
                    )
                }
                if (model.hotTracks.isEmpty() && model.albums.isEmpty()) {
                    item(key = "artist_status") {
                        CatalogStatusState(model.loading, model.error, "正在加载歌手作品…", "暂无该歌手的曲目或专辑数据") {
                            vm.openArtist(model.routeArtist)
                        }
                    }
                }
                if (model.hotTracks.isNotEmpty()) {
                    artistTopSongsSection(
                        visibleTracks, model.hotTracks.size, showAllSongs, { showAllSongs = !showAllSongs },
                        model.playingIndex, model.isPlaying, layout.margin,
                        { idx -> vm.player.playList(model.hotTracks, idx, model.queueName, shuffle = false) }, vm::openTrackActions,
                    )
                }
                if (model.albums.isNotEmpty()) {
                    artistAlbumsSection(model.albums, window, containerWidth - layout.margin * 2, layout.margin, vm::openAlbum)
                }
            }
        }
        if (layout.fullBleed) {
            CompositionLocalProvider(LocalOverscrollConfiguration provides null, content = listContent)
        } else listContent()
        CatalogFloatingTopBar(
            model.artist.name, MusicSources.displayName(model.artist.source), revealState, pinnedTitleHidden = false,
            margin = layout.margin, topClearance = topClearance, barColor = pageColor, onBack = vm::closeDetail,
            fullBleed = layout.fullBleed,
            actions = { ArtistOverflowMenu(vm, model.artist, model.hotTracks.isNotEmpty(), onPlayAll, onShuffleAll) },
        )
        LiquidScrollEdgeEffect(fromTop = false, tintColor = pageColor, modifier = Modifier.align(Alignment.BottomCenter).navigationBarsPadding())
    }
}

@Composable
private fun ArtistHeroHeader(
    model: ArtistScreenModel,
    layout: DetailLayout,
    containerWidth: Dp,
    isWide: Boolean,
    topClearance: Dp,
    topGlow: Color,
    radialColor: Color,
    pageColor: Color,
    scrollOffset: () -> Int,
    pull: () -> Float,
    onPlayAll: () -> Unit,
    onShuffleAll: () -> Unit,
) {
    val artist = model.artist
    val colors = LocalLiquidColors.current
    val metaLine = remember(artist, model.hotTracks.size, model.albums.size) {
        val songs = maxOf(artist.musicCount, model.hotTracks.size)
        val albumNum = maxOf(artist.albumCount, model.albums.size)
        listOfNotNull(
            artist.alias?.takeIf { it.isNotBlank() }, MusicSources.displayName(artist.source),
            songs.takeIf { it > 0 }?.let { "$it 首歌曲" }, albumNum.takeIf { it > 0 }?.let { "$it 张专辑" },
        ).joinToString(" · ")
    }
    if (layout.fullBleed) {
        val coverHeight = containerWidth.coerceIn(320.dp, 440.dp)
        Column(Modifier.fillMaxWidth()) {
            FullBleedCover(
                model.avatarUrl, artist.name, coverHeight, scrollOffset, pull, pageColor,
                placeholder = { ArtistFullBleedPlaceholder(artist.name, it) },
            )
            Column(
                Modifier.fillMaxWidth().padding(start = layout.margin, end = layout.margin, bottom = 22.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Text(artist.name, style = LiquidTypeScale.title1, color = colors.textPrimary, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
                if (metaLine.isNotBlank()) Text(metaLine, style = LiquidTypeScale.footnote, color = colors.textSecondary, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 6.dp))
                Spacer(Modifier.height(16.dp))
                CatalogDualActionPills(model.hotTracks.isNotEmpty(), onPlayAll, onShuffleAll, Modifier.widthIn(max = 360.dp).fillMaxWidth())
                model.description?.let { CatalogExpandableBio(artist.id, it, TextAlign.Center) }
            }
        }
        return
    }
    val useHorizontal = layout.horizontal || isWide
    Box(
        Modifier.fillMaxWidth()
            .background(Brush.verticalGradient(0f to topGlow, 0.58f to lerp(topGlow, pageColor, 0.62f), 1f to pageColor))
            .background(Brush.radialGradient(listOf(radialColor.copy(alpha = 0.45f), Color.Transparent), radius = 620f)),
    ) {
        Column(
            Modifier.fillMaxWidth().statusBarsPadding().padding(top = topClearance + 72.dp, start = layout.margin, end = layout.margin, bottom = 22.dp),
            horizontalAlignment = if (useHorizontal) Alignment.Start else Alignment.CenterHorizontally,
        ) {
            if (useHorizontal) {
                Row(
                    Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(if (layout.short) 16.dp else 24.dp),
                ) {
                    ArtistPortrait(model.avatarUrl, artist.name, if (layout.short) 104.dp else 160.dp)
                    Column(Modifier.weight(1f)) {
                        Text(artist.name, style = if (layout.short) LiquidTypeScale.title1 else LiquidTypeScale.largeTitle, color = colors.textPrimary, maxLines = 2, overflow = TextOverflow.Ellipsis)
                        if (metaLine.isNotBlank()) Text(metaLine, style = LiquidTypeScale.subhead, color = colors.textSecondary, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 6.dp))
                        Spacer(Modifier.height(if (layout.short) 12.dp else 16.dp))
                        CatalogDualActionPills(model.hotTracks.isNotEmpty(), onPlayAll, onShuffleAll, Modifier.widthIn(max = 360.dp).fillMaxWidth())
                    }
                }
            } else {
                ArtistPortrait(model.avatarUrl, artist.name, 104.dp)
                Spacer(Modifier.height(12.dp))
                Text(artist.name, style = LiquidTypeScale.title1, color = colors.textPrimary, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
                if (metaLine.isNotBlank()) Text(metaLine, style = LiquidTypeScale.footnote, color = colors.textSecondary, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 6.dp))
                Spacer(Modifier.height(14.dp))
                CatalogDualActionPills(model.hotTracks.isNotEmpty(), onPlayAll, onShuffleAll, Modifier.widthIn(max = 360.dp).fillMaxWidth())
            }
            model.description?.let { CatalogExpandableBio(artist.id, it, if (useHorizontal) TextAlign.Start else TextAlign.Center) }
        }
    }
}

@Composable
private fun ArtistFullBleedPlaceholder(name: String, modifier: Modifier) {
    val colors = LocalLiquidColors.current
    val initial = remember(name) { name.trim().firstOrNull()?.uppercaseChar()?.toString() }
    val bgBrush = remember(colors.isDark, colors.accent) {
        if (colors.isDark) Brush.linearGradient(listOf(Color(0xFF3A2838), Color(0xFF1F1D2B)))
        else Brush.linearGradient(listOf(colors.accent.copy(alpha = 0.28f), Color(0xFFE5E5EA)))
    }
    Box(modifier.background(bgBrush), contentAlignment = Alignment.Center) {
        if (initial != null) {
            Text(initial, fontSize = 88.sp, fontWeight = FontWeight.Bold, color = colors.textPrimary.copy(alpha = if (colors.isDark) 0.56f else 0.48f))
        } else {
            Icon(Icons.Rounded.MusicNote, null, Modifier.size(72.dp), tint = colors.textSecondary.copy(alpha = 0.72f))
        }
    }
}

@Composable
private fun ArtistPortrait(url: String?, name: String, size: Dp) {
    val colors = LocalLiquidColors.current
    val context = LocalContext.current
    val request = remember(context, url) {
        if (url.isNullOrBlank()) null else ImageRequest.Builder(context).data(url).crossfade(180).build()
    }
    val initial = remember(name) { name.trim().firstOrNull()?.uppercaseChar()?.toString() }
    val bgBrush = remember(colors.isDark, colors.accent) {
        if (colors.isDark) Brush.linearGradient(listOf(Color(0xFF3A2838), Color(0xFF1F1D2B)))
        else Brush.linearGradient(listOf(colors.accent.copy(alpha = 0.24f), Color(0xFFE5E5EA)))
    }
    Box(
        Modifier.size(size).drawBehind {
            drawCircle(
                color = colors.glassShadow.copy(alpha = if (colors.isDark) 0.56f else 0.24f),
                radius = this.size.minDimension / 2f, center = Offset(this.size.width / 2f, this.size.height / 2f + 12f),
            )
        }.clip(CircleShape).background(bgBrush).border(
            0.8.dp, Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.42f), Color.White.copy(alpha = 0.08f))), CircleShape,
        ),
        contentAlignment = Alignment.Center,
    ) {
        when {
            request != null -> AsyncImage(model = request, contentDescription = name, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
            initial != null -> Text(initial, fontSize = 48.sp, fontWeight = FontWeight.Bold, color = colors.textPrimary.copy(alpha = 0.78f))
            else -> Icon(Icons.Rounded.MusicNote, null, Modifier.size(44.dp), tint = colors.textSecondary)
        }
    }
}

private fun LazyListScope.artistTopSongsSection(
    visibleTracks: List<MusicInfo>, totalCount: Int, showAll: Boolean, onToggleAll: () -> Unit,
    playingIndex: Int, isPlaying: Boolean, margin: Dp, onPlayIndex: (Int) -> Unit, onMore: (MusicInfo) -> Unit,
) {
    item(key = "artist_songs_header") {
        val colors = LocalLiquidColors.current
        Row(
            Modifier.fillMaxWidth().padding(start = margin, end = (margin - 8.dp).coerceAtLeast(8.dp), top = 8.dp, bottom = 4.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Text("热门歌曲", style = LiquidTypeScale.title2, color = colors.textPrimary)
            if (totalCount > DEFAULT_TOP_SONGS_COUNT) {
                TextButton(onClick = onToggleAll) {
                    Text(if (showAll) "收起" else "查看全部 ($totalCount)", style = LiquidTypeScale.subhead.copy(fontWeight = FontWeight.SemiBold), color = colors.accent)
                }
            }
        }
    }
    itemsIndexed(visibleTracks, key = { idx, t -> "hot_${t.source}_${t.id}_$idx" }, contentType = { _, _ -> "artist_hot_track" }) { index, track ->
        TrackRow(
            music = track, isCurrent = playingIndex == index, isPlaying = isPlaying, showAlbum = true, showDuration = true,
            onClick = { onPlayIndex(index) }, onMoreClick = { onMore(track) }, onLongClick = { onMore(track) },
            showDivider = index < visibleTracks.lastIndex, modifier = Modifier.padding(horizontal = (margin - 12.dp).coerceAtLeast(0.dp)),
        )
    }
}

private fun LazyListScope.artistAlbumsSection(
    albums: List<AlbumSummary>, window: LiquidWindowClass, availableWidth: Dp, margin: Dp, onOpenAlbum: (AlbumSummary) -> Unit,
) {
    item(key = "artist_albums_header") {
        val colors = LocalLiquidColors.current
        Row(
            Modifier.fillMaxWidth().padding(start = margin, end = margin, top = 24.dp, bottom = 12.dp),
            verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Text("专辑", style = LiquidTypeScale.title2, color = colors.textPrimary)
            Text("${albums.size} 张", style = LiquidTypeScale.footnote, color = colors.textSecondary)
        }
    }
    if (window.widthSizeClass == LiquidWidthSizeClass.Compact) {
        item(key = "artist_albums_carousel") {
            LazyRow(contentPadding = PaddingValues(horizontal = margin), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                items(albums, key = { "${it.source}:${it.id}" }) { album ->
                    ArtistAlbumCard(album, Modifier.width(148.dp)) { onOpenAlbum(album) }
                }
            }
        }
        return
    }
    val columns = window.pageColumns(availableWidth, minCell = 152.dp, maxColumns = 6)
    itemsIndexed(albums.chunked(columns), key = { idx, _ -> "artist_album_row_$idx" }) { _, rowItems ->
        PageGridRow(rowItems, columns, Modifier.padding(horizontal = margin, vertical = 7.dp)) { album, cellModifier ->
            ArtistAlbumCard(album, cellModifier) { onOpenAlbum(album) }
        }
    }
}

@Composable
private fun ArtistAlbumCard(album: AlbumSummary, modifier: Modifier, onClick: () -> Unit) {
    val colors = LocalLiquidColors.current
    val shape = RoundedCornerShape(14.dp)
    val subtitle = remember(album.publishTime, album.trackCount) {
        listOfNotNull(album.publishTime?.takeIf { it.isNotBlank() }, album.trackCount.takeIf { it > 0 }?.let { "$it 首" }).joinToString(" · ")
    }
    Column(modifier.clip(RoundedCornerShape(16.dp)).liquidPress(pressedScale = 0.97f, shape = RoundedCornerShape(16.dp), onClick = onClick).padding(bottom = 4.dp)) {
        Box(Modifier.fillMaxWidth().aspectRatio(1f).border(0.6.dp, Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.30f), Color.Transparent)), shape)) {
            CoverArt(pickBestCoverUrl(album.picUrl), Modifier.fillMaxSize(), cornerRadius = 14.dp, placeholderSeed = album.name)
        }
        Spacer(Modifier.height(8.dp))
        Text(album.name, style = LiquidTypeScale.subhead.copy(fontWeight = FontWeight.Medium), color = colors.textPrimary, maxLines = 2, overflow = TextOverflow.Ellipsis)
        if (subtitle.isNotBlank()) Text(subtitle, style = LiquidTypeScale.caption1, color = colors.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 2.dp))
    }
}

@Composable
private fun ArtistOverflowMenu(vm: MainViewModel, artist: ArtistSummary, hasSongs: Boolean, onPlayAll: () -> Unit, onShuffleAll: () -> Unit) {
    val clipboard = LocalClipboardManager.current
    var expanded by remember { mutableStateOf(false) }
    val items = buildList {
        if (hasSongs) {
            add(LiquidPopoverItem("play_hot", "播放热门歌曲", icon = Icons.Rounded.PlayArrow) { onPlayAll() })
            add(LiquidPopoverItem("shuffle_hot", "随机播放", icon = Icons.Rounded.Shuffle) { onShuffleAll() })
        }
        add(LiquidPopoverItem("copy_artist", "复制歌手名", icon = Icons.Rounded.ContentCopy, showDividerAbove = hasSongs) {
            clipboard.setText(AnnotatedString(artist.name))
            vm.showToast("已复制歌手名「${artist.name}」")
        })
    }
    Box {
        GlassCircleIconButton({ expanded = true }, size = 40.dp, variant = LiquidGlassVariant.Regular, refractionEnabled = true) {
            Icon(Icons.Rounded.MoreHoriz, "歌手操作", tint = LocalLiquidColors.current.textPrimary)
        }
        LiquidPopoverMenu(expanded, { expanded = false }, width = 196.dp, items = items)
    }
}

private val BioLineBreak = Regex("<br\\s*/?>", RegexOption.IGNORE_CASE)
private val BioHtmlTag = Regex("<[^>]+>")
private val BioBlankLines = Regex("\\n{3,}")

private fun sanitizeCatalogBio(raw: String): String = raw.replace(BioLineBreak, "\n").replace(BioHtmlTag, "")
    .replace("&nbsp;", " ").replace("&amp;", "&").replace("&quot;", "\"")
    .lineSequence().joinToString("\n") { it.trim() }.trim().replace(BioBlankLines, "\n\n")

@Composable
internal fun CatalogExpandableBio(keyId: String, rawText: String, textAlign: TextAlign) {
    val plain = remember(rawText) { sanitizeCatalogBio(rawText) }
    if (plain.isBlank()) return
    val colors = LocalLiquidColors.current
    var expanded by rememberSaveable(keyId, plain) { mutableStateOf(false) }
    var overflows by remember(plain) { mutableStateOf(false) }
    Spacer(Modifier.height(14.dp))
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).clickable(enabled = overflows || expanded) { expanded = !expanded }.animateContentSize()) {
        Text(
            plain, style = LiquidTypeScale.footnote, color = colors.textSecondary, textAlign = textAlign,
            maxLines = if (expanded) Int.MAX_VALUE else 3, overflow = TextOverflow.Ellipsis,
            onTextLayout = { if (!expanded) overflows = it.hasVisualOverflow },
        )
        if (overflows || expanded) {
            Row(Modifier.align(Alignment.End).padding(top = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(if (expanded) "收起" else "展开简介", style = LiquidTypeScale.caption1.copy(fontWeight = FontWeight.SemiBold), color = colors.accent)
                Icon(if (expanded) Icons.Rounded.ExpandLess else Icons.Rounded.ExpandMore, null, Modifier.size(16.dp), tint = colors.accent)
            }
        }
    }
}

@Composable
internal fun CatalogStatusState(loading: Boolean, error: String?, loadingText: String, emptyText: String, onRetry: () -> Unit) {
    val colors = LocalLiquidColors.current
    Column(Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 40.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        if (loading) {
            CircularProgressIndicator(Modifier.size(26.dp), color = colors.accent, strokeWidth = 2.2.dp)
            Text(loadingText, style = MaterialTheme.typography.bodyMedium, color = colors.textSecondary)
        } else if (error != null) {
            Text("加载失败", style = LiquidTypeScale.headline, color = colors.textPrimary)
            Text(error, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary, textAlign = TextAlign.Center)
            TextButton(onClick = onRetry) {
                Icon(Icons.Rounded.Refresh, null, tint = colors.accent, modifier = Modifier.size(17.dp))
                Spacer(Modifier.width(6.dp))
                Text("重试", color = colors.accent, fontWeight = FontWeight.SemiBold)
            }
        } else {
            Text(emptyText, style = MaterialTheme.typography.bodyMedium, color = colors.textSecondary, textAlign = TextAlign.Center)
        }
    }
}
