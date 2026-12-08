package cn.toside.music.liquid.ui.screens

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.DownloadDone
import androidx.compose.material.icons.rounded.MoreHoriz
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.ui.DetailRoute
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.OnlineDetailUiState
import cn.toside.music.liquid.ui.components.CoverArt
import cn.toside.music.liquid.ui.components.LocalPopoverHeader
import cn.toside.music.liquid.ui.components.PlayingEqualizer
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.tabularNums

private val TrackCoverSize = 44.dp
private val TrackRankWidth = 30.dp
private val TrackRankGap = 8.dp
private val TrackSidePadding = 8.dp
private val TrackColumnGap = 10.dp
private val TrackDurationWidth = 52.dp
private val TrackMoreSize = 48.dp

internal data class DetailTrackColumns(
    val showAlbum: Boolean,
    val showDuration: Boolean,
    val albumColumn: Boolean,
    val durationColumn: Boolean,
)

internal fun LazyListScope.detailTrackItems(
    route: DetailRoute,
    tracks: List<MusicInfo>,
    online: OnlineDetailUiState,
    horizontalPadding: Dp,
    columns: DetailTrackColumns,
    currentTrackIndex: Int,
    isPlaying: Boolean,
    onPlayTrack: (Int) -> Unit,
    onRetry: () -> Unit,
    vm: MainViewModel,
    albumMode: Boolean = false,
    isBuffering: Boolean = false,
    downloadedTrackIds: Set<String> = emptySet(),
) {
    val isOnline = route !is DetailRoute.LocalPlaylist && route !is DetailRoute.Downloads
    val isChart = route is DetailRoute.Leaderboard
    val isAlbum = albumMode && !isChart
    val hasTrackNumber = isChart || isAlbum
    val numberInset = if (hasTrackNumber) TrackRankWidth + TrackRankGap else 0.dp
    val coverInset = if (isAlbum) 0.dp else TrackCoverSize + TrackColumnGap
    if (tracks.isEmpty()) {
        item(key = "detail_status") {
            DetailTrackStatus(isOnline, online.loading, isChart, online.error, onRetry)
        }
        return
    }
    item(key = "detail_tracks_header") {
        DetailTrackHeading(tracks.size, isChart, columns, horizontalPadding)
    }
    itemsIndexed(
        items = tracks,
        key = { index, track -> "${track.source}:${track.id}:$index" },
        contentType = { _, _ -> "track_row" },
    ) { index, track ->
        var menuOpen by remember(route, track) { mutableStateOf(false) }
        val isCurrent = currentTrackIndex == index
        DetailTrackRow(
            vm = vm, track = track, trackNumber = if (hasTrackNumber) index + 1 else null,
            albumMode = isAlbum, isCurrent = isCurrent, isPlaying = isPlaying,
            isBuffering = isCurrent && isBuffering,
            isDownloaded = track.id in downloadedTrackIds,
            columns = columns, modifier = Modifier.padding(horizontal = horizontalPadding),
            onClick = { onPlayTrack(index) }, onMore = { menuOpen = true },
        ) {
            if (menuOpen) {
                CompositionLocalProvider(LocalPopoverHeader provides { DetailTrackPreview(vm, track) }) {
                    DetailTrackActionPopover(vm, track) { menuOpen = false }
                }
            }
        }
        if (index < tracks.lastIndex) {
            val leading = TrackSidePadding + numberInset + coverInset
            HorizontalDivider(
                modifier = Modifier.padding(start = horizontalPadding + leading, end = horizontalPadding + TrackSidePadding),
                color = LocalLiquidColors.current.divider,
                thickness = 0.5.dp,
            )
        }
    }
    if (isOnline && (online.loadingMore || online.error != null)) {
        item(key = "detail_pagination_status") {
            DetailTrackStatus(true, online.loadingMore, isChart, online.error, vm::loadMoreOnlineDetail, isPagination = true)
        }
    }
}

@Composable
private fun DetailTrackHeading(count: Int, isChart: Boolean, columns: DetailTrackColumns, horizontalPadding: Dp) {
    Row(
        modifier = Modifier.fillMaxWidth().padding(horizontal = horizontalPadding + TrackSidePadding, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(TrackColumnGap),
    ) {
        DetailTrackColumnLabel(if (isChart) "榜单排行 · $count 首" else "曲目列表 · $count 首", Modifier.weight(1f))
        if (columns.albumColumn) DetailTrackColumnLabel("专辑", Modifier.weight(0.47f))
        if (columns.durationColumn) DetailTrackColumnLabel("时长", Modifier.width(TrackDurationWidth), isDuration = true)
        if (columns.albumColumn || columns.durationColumn) Spacer(Modifier.width(TrackMoreSize))
    }
}

@Composable
internal fun CatalogLinkedTrackRow(
    vm: MainViewModel,
    track: MusicInfo,
    isCurrent: Boolean,
    isPlaying: Boolean,
    showAlbum: Boolean,
    showDuration: Boolean,
    onPlay: () -> Unit,
    showDivider: Boolean,
    trackNumber: Int? = null,
) {
    DetailTrackRow(
        vm = vm, track = track, trackNumber = trackNumber, albumMode = false, highlightRank = false,
        isCurrent = isCurrent, isPlaying = isPlaying, isBuffering = false, isDownloaded = false,
        columns = DetailTrackColumns(showAlbum, showDuration, albumColumn = false, durationColumn = false),
        modifier = Modifier, onClick = onPlay, onMore = { vm.openTrackActions(track) }, menu = {},
    )
    if (showDivider) {
        val rankInset = if (trackNumber != null) TrackRankWidth + TrackRankGap else 0.dp
        HorizontalDivider(
            modifier = Modifier.padding(start = TrackSidePadding + rankInset + TrackCoverSize + TrackColumnGap, end = TrackSidePadding),
            color = LocalLiquidColors.current.divider,
            thickness = 0.5.dp,
        )
    }
}

@Composable
private fun DetailTrackColumnLabel(text: String, modifier: Modifier, isDuration: Boolean = false) {
    val typography = MaterialTheme.typography
    Text(
        text, modifier, color = LocalLiquidColors.current.textSecondary,
        style = if (isDuration) typography.labelMedium.tabularNums() else typography.labelMedium,
        textAlign = if (isDuration) TextAlign.End else TextAlign.Start, maxLines = 1, overflow = TextOverflow.Ellipsis,
    )
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun DetailTrackRow(
    vm: MainViewModel,
    track: MusicInfo,
    trackNumber: Int?,
    albumMode: Boolean,
    isCurrent: Boolean,
    isPlaying: Boolean,
    isBuffering: Boolean,
    isDownloaded: Boolean,
    columns: DetailTrackColumns,
    modifier: Modifier,
    onClick: () -> Unit,
    onMore: () -> Unit,
    highlightRank: Boolean = !albumMode,
    menu: @Composable () -> Unit,
) {
    val colors = LocalLiquidColors.current
    val rowColor = if (isCurrent) colors.accentSoft else Color.Transparent
    val playbackSemantics = if (isCurrent) Modifier.semantics {
        stateDescription = when {
            isBuffering -> "正在缓冲"
            isPlaying -> "正在播放"
            else -> "已暂停"
        }
    } else Modifier
    val inlineEqualizer = trackNumber != null && isCurrent
    Row(
        modifier = modifier.fillMaxWidth()
            .clip(RoundedCornerShape(10.dp))
            .background(rowColor)
            .combinedClickable(onClick = onClick, onLongClick = onMore)
            .then(playbackSemantics)
            .padding(horizontal = TrackSidePadding, vertical = 5.dp),
        horizontalArrangement = Arrangement.spacedBy(TrackColumnGap),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically) {
            if (trackNumber != null) {
                if (inlineEqualizer) {
                    Box(Modifier.width(TrackRankWidth), contentAlignment = Alignment.Center) {
                        if (isBuffering) CircularProgressIndicator(Modifier.size(14.dp), color = colors.accent, strokeWidth = 2.dp)
                        else PlayingEqualizer(isPlaying = isPlaying, color = colors.accent)
                    }
                } else {
                    DetailTrackNumber(trackNumber, highlighted = highlightRank && trackNumber <= 3)
                }
                Spacer(Modifier.width(TrackRankGap))
            }
            if (!albumMode) {
                DetailTrackArtwork(track, isCurrent && !inlineEqualizer, isPlaying, isBuffering)
                Spacer(Modifier.width(TrackColumnGap))
            }
            DetailTrackText(vm, track, isCurrent, columns, Modifier.weight(1f), isDownloaded)
        }
        if (columns.albumColumn) {
            CatalogLinkedLabel(
                text = track.albumName.ifBlank { "–" },
                style = MaterialTheme.typography.labelMedium,
                secondaryColor = colors.textSecondary,
                modifier = Modifier.weight(0.47f),
                actionLabel = track.catalogAlbumName?.let { "查看专辑：$it" },
                onOpen = { openCatalogAlbum(vm, track) },
            )
        }
        if (columns.durationColumn) {
            DetailTrackColumnLabel(track.interval.orEmpty().ifBlank { "–" }, Modifier.width(TrackDurationWidth), isDuration = true)
        }
        Box {
            Box(Modifier.size(TrackMoreSize).clip(RoundedCornerShape(24.dp)).clickable(onClick = onMore), contentAlignment = Alignment.Center) {
                Icon(Icons.Rounded.MoreHoriz, "曲目操作：${track.name}", Modifier.size(22.dp), tint = colors.textSecondary)
            }
            menu()
        }
    }
}

@Composable
private fun DetailTrackNumber(number: Int, highlighted: Boolean) {
    val colors = LocalLiquidColors.current
    Text(
        number.toString(), Modifier.width(TrackRankWidth), style = MaterialTheme.typography.labelMedium.tabularNums(),
        fontWeight = if (highlighted) FontWeight.Bold else FontWeight.Normal,
        color = if (highlighted) colors.accent else colors.textSecondary, textAlign = TextAlign.Center, maxLines = 1,
    )
}

@Composable
private fun DetailTrackArtwork(track: MusicInfo, showIndicator: Boolean, isPlaying: Boolean, isBuffering: Boolean) {
    Box(Modifier.size(TrackCoverSize).clip(RoundedCornerShape(7.dp)), contentAlignment = Alignment.Center) {
        CoverArt(
            track.picUrl, Modifier.matchParentSize(), cornerRadius = 7.dp,
            placeholderSeed = track.name, decodeSizePx = 160, crossfade = false,
        )
        if (showIndicator) {
            Box(Modifier.matchParentSize().background(Color.Black.copy(alpha = 0.48f)))
            if (isBuffering) CircularProgressIndicator(Modifier.size(16.dp), color = Color.White, strokeWidth = 2.dp)
            else PlayingEqualizer(isPlaying = isPlaying, color = Color.White)
        }
    }
}

@Composable
private fun DetailTrackText(
    vm: MainViewModel,
    track: MusicInfo,
    isCurrent: Boolean,
    columns: DetailTrackColumns,
    modifier: Modifier,
    isDownloaded: Boolean = false,
) {
    val colors = LocalLiquidColors.current
    val typography = MaterialTheme.typography
    Column(modifier) {
        Text(
            text = track.name,
            style = typography.bodyLarge,
            fontWeight = if (isCurrent) FontWeight.Bold else FontWeight.SemiBold,
            color = if (isCurrent) colors.accent else colors.textPrimary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            if (isDownloaded) {
                Icon(
                    imageVector = Icons.Rounded.DownloadDone,
                    contentDescription = "已下载",
                    tint = colors.accent.copy(alpha = 0.78f),
                    modifier = Modifier.size(13.dp),
                )
            }
            TrackCatalogMetadata(
                track, vm,
                showAlbum = columns.showAlbum && !columns.albumColumn,
                showDuration = columns.showDuration && !columns.durationColumn,
            )
        }
    }
}

@Composable
private fun DetailTrackPreview(vm: MainViewModel, track: MusicInfo) {
    Row(
        modifier = Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        CoverArt(track.picUrl, Modifier.size(40.dp), cornerRadius = 7.dp, placeholderSeed = track.name)
        DetailTrackText(vm, track, false, DetailTrackColumns(false, false, false, false), Modifier.weight(1f))
    }
}

@Composable
private fun DetailTrackStatus(
    isOnline: Boolean,
    loading: Boolean,
    isChart: Boolean,
    error: String?,
    onRetry: () -> Unit,
    isPagination: Boolean = false,
) {
    val colors = LocalLiquidColors.current
    val message = when {
        loading && isOnline && isPagination -> "正在加载更多歌曲…"
        loading && isOnline && isChart -> "正在同步官方榜单…"
        loading && isOnline -> "正在加载精选曲目…"
        isOnline && error != null && isPagination -> "加载更多歌曲失败"
        isOnline && error != null -> "加载内容失败"
        isOnline -> "暂无可展示曲目"
        else -> "歌单还是空的"
    }
    Column(
        Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = if (isPagination) 16.dp else 26.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        if (loading && isOnline) CircularProgressIndicator(Modifier.size(24.dp), color = colors.accent, strokeWidth = 2.dp)
        Text(message, style = MaterialTheme.typography.bodyMedium, color = colors.textSecondary, textAlign = TextAlign.Center)
        if (isOnline && !loading && error != null) {
            if (!isPagination) Text(error, style = MaterialTheme.typography.bodySmall,
                color = colors.textSecondary, textAlign = TextAlign.Center)
            TextButton(onClick = onRetry) {
                Icon(Icons.Rounded.Refresh, null, tint = colors.accent, modifier = Modifier.size(17.dp))
                Spacer(Modifier.width(6.dp))
                Text("重试", color = colors.accent, fontWeight = FontWeight.SemiBold)
            }
        }
    }
}
