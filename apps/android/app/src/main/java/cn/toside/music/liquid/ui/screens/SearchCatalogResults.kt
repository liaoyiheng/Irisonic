package cn.toside.music.liquid.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.data.model.AlbumSummary
import cn.toside.music.liquid.data.model.ArtistSummary
import cn.toside.music.liquid.data.model.MusicSources
import cn.toside.music.liquid.ui.components.CoverArt
import cn.toside.music.liquid.ui.components.liquidCardPress
import cn.toside.music.liquid.ui.components.liquidRowPress
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.tabularNums

internal fun LazyListScope.searchAlbumResultItems(
    albums: List<AlbumSummary>,
    columns: Int,
    onOpenAlbum: (AlbumSummary) -> Unit,
) {
    itemsIndexed(albums.chunked(columns), key = { idx, _ -> "search_album_row_$idx" }) { _, entries ->
        PageGridRow(entries, columns, Modifier.padding(vertical = 7.dp)) { album, cellModifier ->
            SearchAlbumPosterCard(album, { onOpenAlbum(album) }, cellModifier)
        }
    }
}

internal fun LazyListScope.searchArtistResultItems(
    artists: List<ArtistSummary>,
    columns: Int,
    onOpenArtist: (ArtistSummary) -> Unit,
) {
    if (columns >= 3) {
        itemsIndexed(artists.chunked(columns), key = { idx, _ -> "search_artist_grid_row_$idx" }) { _, entries ->
            PageGridRow(entries, columns, Modifier.padding(vertical = 8.dp)) { artist, cellModifier ->
                SearchArtistGridCard(artist, { onOpenArtist(artist) }, cellModifier)
            }
        }
        return
    }
    itemsIndexed(artists, key = { idx, artist -> "search_artist_${artist.source}_${artist.id}_$idx" }) { idx, artist ->
        SearchArtistListRow(artist, showDivider = idx < artists.lastIndex, onClick = { onOpenArtist(artist) })
    }
}

@Composable
private fun SearchAlbumPosterCard(album: AlbumSummary, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val colors = LocalLiquidColors.current
    val artShape = RoundedCornerShape(16.dp)
    val subtitle = remember(album.artistName, album.publishTime) { formatAlbumMeta(album.artistName, album.publishTime) }
    Column(modifier.liquidCardPress(shape = artShape, onClick = onClick)) {
        Box(Modifier.fillMaxWidth().aspectRatio(1f)) {
            CoverArt(
                url = album.picUrl,
                cornerRadius = 16.dp,
                placeholderSeed = "album_${album.source}_${album.id}",
                contentDescription = album.name,
                decodeSizePx = 380,
                modifier = Modifier.fillMaxSize().border(0.6.dp, colors.glassBorder, artShape),
            )
            SourceMiniBadge(
                source = album.source,
                darkOverlay = true,
                modifier = Modifier.align(Alignment.BottomEnd).padding(7.dp),
            )
        }
        Spacer(Modifier.height(8.dp))
        Text(
            text = album.name,
            style = MaterialTheme.typography.titleMedium,
            fontSize = 14.sp,
            lineHeight = 19.sp,
            fontWeight = FontWeight.SemiBold,
            color = colors.textPrimary,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
        )
        if (subtitle.isNotBlank()) {
            Spacer(Modifier.height(2.dp))
            Text(
                text = subtitle,
                style = MaterialTheme.typography.bodyMedium.tabularNums(),
                fontSize = 12.sp,
                lineHeight = 16.sp,
                color = colors.textSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
private fun SearchArtistListRow(artist: ArtistSummary, showDivider: Boolean, onClick: () -> Unit) {
    val colors = LocalLiquidColors.current
    val rimColor = if (colors.isDark) colors.glassRimTop.copy(alpha = 0.24f) else colors.glassBorder
    val metaLine = remember(artist.alias, artist.musicCount, artist.albumCount) { formatArtistMeta(artist) }
    Column(Modifier.fillMaxWidth()) {
        Row(
            modifier = Modifier.fillMaxWidth().liquidRowPress(cornerRadius = 12.dp, onClick = onClick)
                .padding(horizontal = 4.dp, vertical = 9.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(Modifier.size(56.dp).clip(CircleShape).border(0.75.dp, rimColor, CircleShape)) {
                CoverArt(
                    url = artist.picUrl,
                    cornerRadius = 28.dp,
                    placeholderSeed = "artist_${artist.source}_${artist.id}",
                    contentDescription = artist.name,
                    decodeSizePx = 180,
                    modifier = Modifier.fillMaxSize(),
                )
            }
            Spacer(Modifier.width(14.dp))
            Column(Modifier.weight(1f)) {
                Text(
                    text = artist.name,
                    fontSize = 16.sp,
                    lineHeight = 21.sp,
                    fontWeight = FontWeight.Bold,
                    color = colors.textPrimary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                if (metaLine.isNotBlank()) {
                    Spacer(Modifier.height(2.dp))
                    Text(
                        text = metaLine,
                        style = MaterialTheme.typography.bodyMedium.tabularNums(),
                        fontSize = 12.5.sp,
                        lineHeight = 17.sp,
                        color = colors.textSecondary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
            Spacer(Modifier.width(8.dp))
            SourceMiniBadge(artist.source, darkOverlay = false)
            Spacer(Modifier.width(4.dp))
            Icon(Icons.Rounded.ChevronRight, null, tint = colors.textTertiary, modifier = Modifier.size(20.dp))
        }
        if (showDivider) {
            HorizontalDivider(color = colors.separator, thickness = 0.5.dp, modifier = Modifier.padding(start = 74.dp))
        }
    }
}

@Composable
private fun SearchArtistGridCard(artist: ArtistSummary, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val colors = LocalLiquidColors.current
    val rimColor = if (colors.isDark) colors.glassRimTop.copy(alpha = 0.24f) else colors.glassBorder
    val metaLine = remember(artist.alias, artist.musicCount, artist.albumCount) { formatArtistMeta(artist) }
    Column(
        modifier = modifier.liquidCardPress(shape = RoundedCornerShape(18.dp), onClick = onClick).padding(vertical = 4.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box(Modifier.fillMaxWidth(0.82f).aspectRatio(1f)) {
            Box(Modifier.fillMaxSize().clip(CircleShape).border(0.75.dp, rimColor, CircleShape)) {
                CoverArt(
                    url = artist.picUrl,
                    cornerRadius = 999.dp,
                    placeholderSeed = "artist_${artist.source}_${artist.id}",
                    contentDescription = artist.name,
                    decodeSizePx = 300,
                    modifier = Modifier.fillMaxSize(),
                )
            }
            SourceMiniBadge(artist.source, darkOverlay = true, modifier = Modifier.align(Alignment.BottomEnd))
        }
        Spacer(Modifier.height(10.dp))
        Text(
            text = artist.name,
            fontSize = 14.5.sp,
            lineHeight = 19.sp,
            fontWeight = FontWeight.SemiBold,
            color = colors.textPrimary,
            textAlign = TextAlign.Center,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.fillMaxWidth(),
        )
        if (metaLine.isNotBlank()) {
            Spacer(Modifier.height(2.dp))
            Text(
                text = metaLine,
                style = MaterialTheme.typography.bodyMedium.tabularNums(),
                fontSize = 12.sp,
                lineHeight = 16.sp,
                color = colors.textSecondary,
                textAlign = TextAlign.Center,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.fillMaxWidth(),
            )
        }
    }
}

@Composable
private fun SourceMiniBadge(source: String, darkOverlay: Boolean, modifier: Modifier = Modifier) {
    val colors = LocalLiquidColors.current
    Box(
        modifier = modifier
            .clip(CircleShape)
            .background(if (darkOverlay) Color(0x94000000) else colors.chipBackground)
            .padding(horizontal = if (darkOverlay) 7.dp else 8.dp, vertical = if (darkOverlay) 2.dp else 3.dp),
    ) {
        Text(
            text = MusicSources.displayName(source),
            fontSize = if (darkOverlay) 10.sp else 11.sp,
            fontWeight = FontWeight.SemiBold,
            color = if (darkOverlay) Color.White else colors.textSecondary,
            maxLines = 1,
        )
    }
}

private fun formatAlbumMeta(artistName: String, publishTime: String?): String = buildList {
    artistName.trim().takeIf { it.isNotBlank() }?.let(::add)
    publishTime?.trim()?.takeIf { it.isNotBlank() }?.let { raw ->
        add(raw.take(4).takeIf { it.all(Char::isDigit) } ?: raw)
    }
}.joinToString(" · ")

private fun formatArtistMeta(artist: ArtistSummary): String = buildList {
    artist.alias?.trim()?.takeIf { it.isNotBlank() }?.let(::add)
    if (artist.musicCount > 0) add("${artist.musicCount} 首歌曲")
    if (artist.albumCount > 0) add("${artist.albumCount} 张专辑")
}.joinToString(" · ")
