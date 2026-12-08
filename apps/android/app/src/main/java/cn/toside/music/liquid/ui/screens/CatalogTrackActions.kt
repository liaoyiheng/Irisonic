package cn.toside.music.liquid.ui.screens

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Album
import androidx.compose.material.icons.rounded.Person
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.MusicSources
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.components.LiquidPopoverItem

internal fun catalogTrackActionItems(
    vm: MainViewModel,
    track: MusicInfo,
    close: () -> Unit,
): List<LiquidPopoverItem> {
    if (track.source !in MusicSources.ONLINE) return emptyList()
    return buildList {
        if (track.singer.isNotBlank()) {
            add(
                LiquidPopoverItem(
                    id = "view_artist",
                    title = "查看歌手",
                    subtitle = track.singer,
                    icon = Icons.Rounded.Person,
                    showDividerAbove = true,
                ) {
                    close()
                    vm.openTrackArtist(track)
                },
            )
        }
        if (track.albumName.isNotBlank()) {
            add(
                LiquidPopoverItem(
                    id = "view_album",
                    title = "查看专辑",
                    subtitle = track.albumName,
                    icon = Icons.Rounded.Album,
                    showDividerAbove = track.singer.isBlank(),
                ) {
                    close()
                    vm.openTrackAlbum(track)
                },
            )
        }
    }
}
