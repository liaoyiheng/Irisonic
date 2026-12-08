package cn.toside.music.liquid.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.PageSize
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.MoreHoriz
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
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
import cn.toside.music.liquid.ui.DiscoverSpotlightUiState
import cn.toside.music.liquid.ui.components.CoverArt
import cn.toside.music.liquid.ui.components.PlayingEqualizer
import cn.toside.music.liquid.ui.components.liquidCardPress
import cn.toside.music.liquid.ui.components.liquidRowPress
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.tabularNums

internal fun LazyListScope.discoverSpotlightSections(
    spotlight: DiscoverSpotlightUiState,
    availableWidth: Dp,
    isTablet: Boolean,
    currentTrack: MusicInfo?,
    isPlaying: Boolean,
    onOpenAlbum: (AlbumSummary) -> Unit,
    onOpenArtist: (ArtistSummary) -> Unit,
    onPlayNewSong: (Int) -> Unit,
    onTrackMore: (MusicInfo) -> Unit,
) {
    val result = spotlight.result
    val hasAny = result.newAlbums.isNotEmpty() || result.newSongs.isNotEmpty() || result.hotArtists.isNotEmpty()
    if (spotlight.loading && !hasAny) {
        item("spotlight_loading") { SpotlightLoadingHint() }
        return
    }
    if (!hasAny) return

    if (result.newAlbums.isNotEmpty()) {
        item("spotlight_new_albums_${spotlight.source}") {
            NewAlbumsSpotlightSection(spotlight.source, result.newAlbums, isTablet, onOpenAlbum)
        }
    }
    if (result.newSongs.isNotEmpty()) {
        item("spotlight_new_songs_${spotlight.source}_${result.newSongs.size}") {
            NewSongsSpotlightSection(
                result.newSongs, availableWidth, isTablet, currentTrack, isPlaying, onPlayNewSong, onTrackMore,
            )
        }
    }
    if (result.hotArtists.isNotEmpty()) {
        item("spotlight_hot_artists_${spotlight.source}") {
            HotArtistsSpotlightSection(result.hotArtists, isTablet, onOpenArtist)
        }
    }
}

@Composable
private fun SpotlightLoadingHint() {
    val colors = LocalLiquidColors.current
    Row(
        modifier = Modifier.fillMaxWidth().padding(top = 18.dp, bottom = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        CircularProgressIndicator(Modifier.size(15.dp), color = colors.accent, strokeWidth = 2.dp)
        Text("正在加载新碟、热门新歌与艺人…", fontSize = 13.sp, color = colors.textSecondary)
    }
}

@Composable
private fun SpotlightSectionHeader(
    title: String,
    subtitle: String? = null,
    trailing: (@Composable () -> Unit)? = null,
) {
    val colors = LocalLiquidColors.current
    Row(
        modifier = Modifier.fillMaxWidth().padding(top = 22.dp, bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(
            modifier = Modifier.weight(1f),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text(title, style = MaterialTheme.typography.titleLarge, color = colors.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (!subtitle.isNullOrBlank()) {
                Text(subtitle, fontSize = 12.5.sp, fontWeight = FontWeight.Medium, color = colors.textTertiary, maxLines = 1)
            }
        }
        trailing?.invoke()
    }
}

@Composable
private fun NewAlbumsSpotlightSection(
    source: String,
    albums: List<AlbumSummary>,
    isTablet: Boolean,
    onOpenAlbum: (AlbumSummary) -> Unit,
) {
    val cardWidth = if (isTablet) 168.dp else 148.dp
    Column(Modifier.fillMaxWidth()) {
        SpotlightSectionHeader("新碟上架", MusicSources.displayName(source))
        LazyRow(horizontalArrangement = Arrangement.spacedBy(14.dp), modifier = Modifier.fillMaxWidth()) {
            itemsIndexed(albums, key = { idx, album -> "spot_album_${album.source}_${album.id}_$idx" }) { _, album ->
                NewAlbumSpotlightCard(album, cardWidth) { onOpenAlbum(album) }
            }
        }
    }
}

@Composable
private fun NewAlbumSpotlightCard(album: AlbumSummary, cardWidth: Dp, onClick: () -> Unit) {
    val colors = LocalLiquidColors.current
    val artShape = RoundedCornerShape(14.dp)
    val publishDate = album.publishTime?.trim().orEmpty()
    Column(Modifier.width(cardWidth).liquidCardPress(shape = artShape, onClick = onClick)) {
        CoverArt(
            url = album.picUrl,
            cornerRadius = 14.dp,
            placeholderSeed = "album_${album.source}_${album.id}",
            contentDescription = album.name,
            decodeSizePx = 360,
            modifier = Modifier.size(cardWidth).border(0.6.dp, colors.glassBorder, artShape),
        )
        Spacer(Modifier.height(8.dp))
        Text(
            album.name, fontSize = 14.sp, lineHeight = 18.sp, fontWeight = FontWeight.SemiBold,
            color = colors.textPrimary, maxLines = 2, overflow = TextOverflow.Ellipsis,
        )
        if (album.artistName.isNotBlank()) {
            Spacer(Modifier.height(2.dp))
            Text(
                album.artistName, fontSize = 12.5.sp, lineHeight = 16.sp,
                color = colors.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis,
            )
        }
        if (publishDate.isNotBlank()) {
            Spacer(Modifier.height(1.dp))
            Text(
                publishDate, style = MaterialTheme.typography.labelSmall.tabularNums(), fontSize = 11.5.sp,
                fontWeight = FontWeight.Normal, color = colors.textTertiary, maxLines = 1, overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
private fun NewSongsSpotlightSection(
    songs: List<MusicInfo>,
    availableWidth: Dp,
    isTablet: Boolean,
    currentTrack: MusicInfo?,
    isPlaying: Boolean,
    onPlayNewSong: (Int) -> Unit,
    onTrackMore: (MusicInfo) -> Unit,
) {
    val colors = LocalLiquidColors.current
    val columns = remember(songs) { songs.chunked(3) }
    val safeWidth = availableWidth.coerceAtLeast(1.dp)
    val columnWidth = when {
        columns.size == 1 -> if (isTablet) safeWidth.coerceAtMost(360.dp) else safeWidth
        isTablet -> 320.dp.coerceAtMost(safeWidth)
        else -> (safeWidth * 0.86f).coerceIn(220.dp, 360.dp).coerceAtMost(safeWidth)
    }
    val pagerState = rememberPagerState(pageCount = { columns.size })

    Column(Modifier.fillMaxWidth()) {
        SpotlightSectionHeader(
            title = "热门新歌",
            trailing = {
                TextButton(onClick = { onPlayNewSong(0) }, contentPadding = PaddingValues(horizontal = 8.dp, vertical = 2.dp)) {
                    Text("播放全部", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = colors.accent)
                }
            },
        )
        HorizontalPager(
            state = pagerState,
            pageSize = PageSize.Fixed(columnWidth),
            pageSpacing = 14.dp,
            modifier = Modifier.fillMaxWidth(),
        ) { colIdx ->
            val chunk = columns[colIdx]
            Column(Modifier.fillMaxWidth()) {
                chunk.forEachIndexed { rowIdx, track ->
                    val globalIndex = colIdx * 3 + rowIdx
                    val isCurrent = currentTrack != null && track.id == currentTrack.id && track.source == currentTrack.source
                    SpotlightNewSongRow(
                        track, isCurrent, isPlaying, rowIdx < chunk.lastIndex,
                        onPlay = { onPlayNewSong(globalIndex) },
                        onMore = { onTrackMore(track) },
                    )
                }
            }
        }
    }
}

@Composable
private fun SpotlightNewSongRow(
    track: MusicInfo,
    isCurrent: Boolean,
    isPlaying: Boolean,
    showDivider: Boolean,
    onPlay: () -> Unit,
    onMore: () -> Unit,
) {
    val colors = LocalLiquidColors.current
    val artShape = RoundedCornerShape(10.dp)
    Column(Modifier.fillMaxWidth()) {
        Row(
            modifier = Modifier.fillMaxWidth().liquidRowPress(cornerRadius = 10.dp, onClick = onPlay).padding(vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(Modifier.size(48.dp), contentAlignment = Alignment.Center) {
                CoverArt(
                    url = track.picUrl,
                    cornerRadius = 10.dp,
                    placeholderSeed = "song_${track.source}_${track.id}",
                    contentDescription = track.name,
                    decodeSizePx = 160,
                    crossfade = false,
                    modifier = Modifier.fillMaxSize().border(0.5.dp, colors.glassBorder, artShape),
                )
                if (isCurrent) {
                    Box(Modifier.fillMaxSize().background(Color(0x66000000), artShape), contentAlignment = Alignment.Center) {
                        PlayingEqualizer(isPlaying = isPlaying, color = Color.White)
                    }
                }
            }
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Text(
                    track.name, fontSize = 15.sp, lineHeight = 20.sp,
                    fontWeight = if (isCurrent) FontWeight.SemiBold else FontWeight.Medium,
                    color = if (isCurrent) colors.accent else colors.textPrimary,
                    maxLines = 1, overflow = TextOverflow.Ellipsis,
                )
                Spacer(Modifier.height(2.dp))
                Text(
                    track.singer.ifBlank { "未知歌手" }, fontSize = 13.sp, lineHeight = 17.sp,
                    color = colors.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis,
                )
            }
            IconButton(onClick = onMore, modifier = Modifier.size(34.dp)) {
                Icon(Icons.Rounded.MoreHoriz, "更多操作", tint = colors.textSecondary, modifier = Modifier.size(20.dp))
            }
        }
        if (showDivider) {
            HorizontalDivider(color = colors.separator, thickness = 0.5.dp, modifier = Modifier.padding(start = 60.dp))
        }
    }
}

@Composable
private fun HotArtistsSpotlightSection(
    artists: List<ArtistSummary>,
    isTablet: Boolean,
    onOpenArtist: (ArtistSummary) -> Unit,
) {
    val avatarSize = if (isTablet) 108.dp else 92.dp
    Column(Modifier.fillMaxWidth()) {
        SpotlightSectionHeader("热门艺人")
        LazyRow(horizontalArrangement = Arrangement.spacedBy(16.dp), modifier = Modifier.fillMaxWidth()) {
            itemsIndexed(artists, key = { idx, artist -> "spot_artist_${artist.source}_${artist.id}_$idx" }) { _, artist ->
                HotArtistSpotlightCard(artist, avatarSize) { onOpenArtist(artist) }
            }
        }
    }
}

@Composable
private fun HotArtistSpotlightCard(artist: ArtistSummary, avatarSize: Dp, onClick: () -> Unit) {
    val colors = LocalLiquidColors.current
    val rimColor = if (colors.isDark) colors.glassRimTop.copy(alpha = 0.24f) else colors.glassBorder
    val subInfo = remember(artist.alias, artist.musicCount, artist.albumCount) {
        artist.alias?.trim()?.takeIf { it.isNotBlank() }
            ?: artist.musicCount.takeIf { it > 0 }?.let { "$it 首作品" }
            ?: artist.albumCount.takeIf { it > 0 }?.let { "$it 张专辑" }
    }
    Column(
        modifier = Modifier.width(avatarSize + 6.dp).liquidCardPress(shape = RoundedCornerShape(16.dp), onClick = onClick),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box(Modifier.size(avatarSize).clip(CircleShape).border(0.75.dp, rimColor, CircleShape)) {
            CoverArt(
                url = artist.picUrl,
                cornerRadius = avatarSize / 2,
                placeholderSeed = "artist_${artist.source}_${artist.id}",
                contentDescription = artist.name,
                decodeSizePx = 280,
                modifier = Modifier.fillMaxSize(),
            )
        }
        Spacer(Modifier.height(8.dp))
        Text(
            artist.name, fontSize = 13.5.sp, lineHeight = 17.sp, fontWeight = FontWeight.SemiBold,
            color = colors.textPrimary, textAlign = TextAlign.Center, maxLines = 1, overflow = TextOverflow.Ellipsis,
            modifier = Modifier.fillMaxWidth(),
        )
        if (!subInfo.isNullOrBlank()) {
            Spacer(Modifier.height(1.dp))
            Text(
                subInfo, fontSize = 11.5.sp, lineHeight = 15.sp, color = colors.textTertiary,
                textAlign = TextAlign.Center, maxLines = 1, overflow = TextOverflow.Ellipsis,
                modifier = Modifier.fillMaxWidth(),
            )
        }
    }
}
