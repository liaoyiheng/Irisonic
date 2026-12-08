package cn.toside.music.liquid.ui.screens

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import cn.toside.music.liquid.data.model.AlbumSummary
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.MusicSources
import cn.toside.music.liquid.engine.extractPrimaryArtistName
import cn.toside.music.liquid.engine.normalizeCatalogCoverUrl
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.tabularNums

internal val MusicInfo.catalogArtistName: String?
    get() = extractPrimaryArtistName(singer).takeIf { source in MusicSources.ONLINE && it.isNotBlank() }

internal val MusicInfo.catalogAlbumName: String?
    get() = albumName.trim().takeIf { source in MusicSources.ONLINE && it.isNotBlank() }

private fun String?.catalogId(): String? = this?.trim()?.takeUnless {
    it.isBlank() || it == "0" || it.equals("null", ignoreCase = true) || it.startsWith("name:")
}

internal val MusicInfo.catalogAlbumId: String?
    get() = meta.albumMid.catalogId() ?: meta.albumId.catalogId()

internal fun openCatalogAlbum(vm: MainViewModel, track: MusicInfo) {
    val albumId = track.catalogAlbumId
    val name = track.catalogAlbumName ?: return
    if (albumId == null) {
        vm.openTrackAlbum(track)
    } else {
        vm.openAlbum(
            AlbumSummary(
                id = track.meta.albumId.catalogId() ?: albumId,
                mid = track.meta.albumMid.catalogId(),
                name = name,
                artistName = track.catalogArtistName.orEmpty(),
                picUrl = normalizeCatalogCoverUrl(track.picUrl),
                source = track.source,
            ),
        )
    }
}

@Composable
internal fun TrackCatalogMetadata(
    track: MusicInfo,
    vm: MainViewModel,
    showAlbum: Boolean,
    showDuration: Boolean = false,
) {
    val typography = MaterialTheme.typography
    val secondaryColor = LocalLiquidColors.current.textSecondary
    val album = track.albumName.takeIf { showAlbum && it.isNotBlank() }
    val duration = track.interval?.takeIf { showDuration && it.isNotBlank() }
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        val artist = track.catalogArtistName
        CatalogLinkedLabel(
            track.singer.ifBlank { "未知艺人" }, typography.bodySmall, secondaryColor,
            modifier = Modifier.weight(1f, fill = false),
            actionLabel = artist?.let { "查看艺人：$it" },
            onOpen = { vm.openTrackArtist(track) },
        )
        if (album != null) {
            Text("·", style = typography.bodySmall, color = secondaryColor)
            CatalogLinkedLabel(
                album, typography.bodySmall, secondaryColor, modifier = Modifier.weight(1f, fill = false),
                actionLabel = track.catalogAlbumName?.let { "查看专辑：$it" },
                onOpen = { openCatalogAlbum(vm, track) },
            )
        }
        if (duration != null) {
            Text("· $duration", style = typography.bodySmall.tabularNums(), color = secondaryColor, maxLines = 1)
        }
    }
}

@Composable
internal fun CatalogLinkedLabel(
    text: String,
    style: TextStyle,
    secondaryColor: Color,
    modifier: Modifier = Modifier,
    actionLabel: String? = null,
    onOpen: () -> Unit,
) {
    val linked = actionLabel != null
    Text(
        text = text,
        modifier = if (linked) modifier.clickable(onClickLabel = actionLabel, onClick = onOpen) else modifier,
        style = style,
        textDecoration = if (linked) TextDecoration.Underline else null,
        color = if (linked) LocalLiquidColors.current.accent else secondaryColor,
        maxLines = 1,
        overflow = TextOverflow.Ellipsis,
    )
}
