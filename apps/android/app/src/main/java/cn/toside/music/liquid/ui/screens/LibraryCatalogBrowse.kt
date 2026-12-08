package cn.toside.music.liquid.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.Person
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import cn.toside.music.liquid.data.model.AppSettings
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.MusicSources
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.components.CoverArt
import cn.toside.music.liquid.ui.components.LiquidSegmentedControl
import cn.toside.music.liquid.ui.components.liquidRowPress
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.concentricCornerRadius
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map

internal fun observeRecentLibraryTracks(vm: MainViewModel, playlistIds: List<String>): Flow<List<MusicInfo>> {
    val additions: Flow<List<Pair<MusicInfo, Long>>> = if (playlistIds.isEmpty()) flowOf(emptyList())
    else combine(playlistIds.map(vm.repo::observePlaylistTrackAdditions)) { lists -> lists.flatMap { it } }
    val completedDownloads = vm.downloads.map { records ->
        records.mapNotNull { if (it.isCompleted) it.track to it.updatedAt else null }
    }.distinctUntilChanged()
    return combine(additions, completedDownloads) { saved, downloaded ->
        (saved + downloaded).sortedByDescending { it.second }
            .distinctBy { (track, _) -> track.source to track.id }
            .map { it.first }
    }.flowOn(Dispatchers.Default)
}

private const val RecentTrackPreviewSize = 8

internal enum class LibraryBrowseSection(val title: String) {
    RECENT("最近添加"), ARTISTS("艺人"), ALBUMS("专辑"),
}

internal fun LazyListScope.libraryCatalogItems(
    vm: MainViewModel,
    section: LibraryBrowseSection,
    onSectionChange: (LibraryBrowseSection) -> Unit,
    showAllRecent: Boolean,
    onToggleRecent: () -> Unit,
    tracks: List<MusicInfo>?,
    columns: Int,
    settings: AppSettings,
) {
    item("library_browse_sections") {
        LiquidSegmentedControl(
            items = LibraryBrowseSection.entries.map { it.title },
            selectedIndex = section.ordinal,
            onSelect = { onSectionChange(LibraryBrowseSection.entries[it]) },
            modifier = Modifier.widthIn(max = 440.dp).fillMaxWidth().padding(top = 12.dp, bottom = 8.dp),
        )
    }
    when {
        tracks == null -> item("library_browse_loading") { PageSpinner(compact = true) }
        section == LibraryBrowseSection.RECENT -> libraryRecentItems(vm, tracks, settings, showAllRecent, onToggleRecent)
        else -> libraryCatalogGroups(vm, section, tracks, columns)
    }
}

private fun LazyListScope.libraryRecentItems(
    vm: MainViewModel,
    tracks: List<MusicInfo>,
    settings: AppSettings,
    showAll: Boolean,
    onToggle: () -> Unit,
) {
    val recent = if (showAll) tracks else tracks.take(RecentTrackPreviewSize)
    if (recent.isEmpty()) item("library_recent_empty") { PageMessage("将歌曲加入歌单或完成下载后，可在这里查看最近添加。") }
    if (tracks.size > RecentTrackPreviewSize) item("library_recent_expand") {
        TextButton(onClick = onToggle) { Text(if (showAll) "收起" else "查看全部 ${tracks.size} 首") }
    }
    itemsIndexed(recent, key = { _, track -> "library_recent:${track.source}:${track.id}" }) { index, track ->
        val playback by vm.player.state.collectAsState()
        val isCurrent = playback.currentTrack?.let { it.source == track.source && it.id == track.id } == true
        CatalogLinkedTrackRow(
            vm, track, isCurrent, playback.isPlaying, settings.showAlbumName, settings.showTrackDuration,
            onPlay = {
                if (isCurrent) vm.player.togglePlayPause() else vm.player.playSingleTrack(track, "最近添加")
            },
            showDivider = index < recent.lastIndex,
        )
    }
}

private fun LazyListScope.libraryCatalogGroups(
    vm: MainViewModel,
    section: LibraryBrowseSection,
    tracks: List<MusicInfo>,
    columns: Int,
) {
    val artists = section == LibraryBrowseSection.ARTISTS
    val groups = tracks.mapNotNull { track ->
        val name = (if (artists) track.catalogArtistName else track.catalogAlbumName) ?: return@mapNotNull null
        val identity = if (artists) name.lowercase() else {
            val artist = track.catalogArtistName.orEmpty().lowercase()
            track.catalogAlbumId?.let { "id:$it" } ?: "name:${name.lowercase()}:$artist"
        }
        Triple(track.source to identity, name, track)
    }.distinctBy { it.first }.sortedBy { it.second.lowercase() }
    if (groups.isEmpty()) item("library_catalog_empty") {
        PageMessage("资料库暂无可打开详情的${section.title}。")
    }
    itemsIndexed(groups.chunked(columns), key = { index, _ -> "library_catalog_${section.name}_$index" }) { _, entries ->
        PageGridRow(entries, columns, Modifier.padding(vertical = 4.dp)) { (_, name, track), modifier ->
            LibraryCatalogGroupRow(name, track, isArtist = artists, modifier = modifier) {
                if (artists) vm.openTrackArtist(track) else openCatalogAlbum(vm, track)
            }
        }
    }
}

@Composable
private fun LibraryCatalogGroupRow(name: String, track: MusicInfo, isArtist: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val colors = LocalLiquidColors.current
    val radius = 16.dp
    val inset = 8.dp
    Row(
        modifier.clip(RoundedCornerShape(radius)).background(colors.surfaceElevated)
            .liquidRowPress(cornerRadius = radius, onClick = onClick).padding(inset),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        val artworkSize = Modifier.size(36.dp)
        val artworkRadius = concentricCornerRadius(radius, inset)
        if (isArtist) {
            Box(artworkSize.background(colors.accentSoft, RoundedCornerShape(artworkRadius)), contentAlignment = Alignment.Center) {
                Icon(Icons.Rounded.Person, null, Modifier.size(20.dp), tint = colors.accent)
            }
        } else {
            CoverArt(track.picUrl, artworkSize, cornerRadius = artworkRadius, placeholderSeed = name)
        }
        Column(Modifier.weight(1f)) {
            Text(name, style = MaterialTheme.typography.titleSmall, color = colors.textPrimary,
                maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(MusicSources.displayName(track.source),
                style = MaterialTheme.typography.bodySmall, color = colors.textSecondary, maxLines = 1)
        }
        Icon(Icons.Rounded.ChevronRight, null, Modifier.size(18.dp), tint = colors.textTertiary)
    }
}
