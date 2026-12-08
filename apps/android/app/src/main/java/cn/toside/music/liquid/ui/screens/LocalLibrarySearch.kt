package cn.toside.music.liquid.ui.screens

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import cn.toside.music.liquid.data.model.AppSettings
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.MusicSources
import cn.toside.music.liquid.data.model.SongListItem
import cn.toside.music.liquid.data.model.UserPlaylist
import cn.toside.music.liquid.player.PlayerUiState
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.adaptive.LocalTopBarClearance
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.flowOn

@Composable
internal fun LocalLibrarySearch(
    vm: MainViewModel,
    query: String,
    bottomClearanceDp: Float,
    header: @Composable () -> Unit,
) {
    StandardPage { availableWidth, window ->
        Column(Modifier.fillMaxSize().padding(top = LocalTopBarClearance.current + 8.dp)) {
            header()
            if (query.isNotBlank()) {
                LocalLibraryResults(vm, query, window.pageColumns(availableWidth), bottomClearanceDp)
            }
        }
    }
}

private data class LibraryMatches(val tracks: List<MusicInfo>, val playlists: List<UserPlaylist>)

@Composable
private fun LocalLibraryResults(vm: MainViewModel, query: String, columns: Int, bottomClearanceDp: Float) {
    val playlists by vm.playlists.collectAsState()
    val playlistIds = remember(playlists) { playlists.map { it.id } }
    val libraryTracks = remember(vm, playlistIds) { observeLibraryTracks(vm, playlistIds) }
    val matchesFlow = remember(vm, query, playlists, libraryTracks) {
        combine(libraryTracks, vm.downloads) { savedTracks, downloads ->
            val downloadedTracks = downloads.asSequence().filter { it.isCompleted }.map { it.track }
            LibraryMatches(
                tracks = (savedTracks.asSequence() + downloadedTracks)
                    .filter { it.matchesLibraryQuery(query) }
                    .distinctBy { it.source to it.id }
                    .toList(),
                playlists = playlists.filter { it.name.contains(query, ignoreCase = true) },
            )
        }.flowOn(Dispatchers.Default)
    }
    val results = key(query) { matchesFlow.collectAsState(initial = null).value }
    val playerState by vm.player.state.collectAsState()
    val settings by vm.settings.collectAsState()
    LazyColumn(contentPadding = PaddingValues(top = 8.dp, bottom = bottomClearanceDp.dp + 16.dp)) {
        when {
            results == null -> item("loading") { PageSpinner() }
            results.tracks.isEmpty() && results.playlists.isEmpty() -> item("empty") {
                PageMessage("资料库中没有匹配结果")
            }
            else -> {
                libraryPlaylistItems(results.playlists, columns, vm::openLocalPlaylist)
                libraryTrackItems(vm, query, results.tracks, playerState, settings)
            }
        }
    }
}

private fun observeLibraryTracks(vm: MainViewModel, playlistIds: List<String>): Flow<List<MusicInfo>> =
    if (playlistIds.isEmpty()) flowOf(emptyList())
    else combine(playlistIds.map(vm.repo::observePlaylistTracks)) { lists -> lists.flatMap { it } }

private fun MusicInfo.matchesLibraryQuery(query: String): Boolean =
    name.contains(query, ignoreCase = true) || singer.contains(query, ignoreCase = true) ||
        albumName.contains(query, ignoreCase = true)

private fun LazyListScope.libraryPlaylistItems(playlists: List<UserPlaylist>, columns: Int, open: (String) -> Unit) {
    if (playlists.isEmpty()) return
    item("library_playlist_heading") { LibraryResultHeading("歌单") }
    itemsIndexed(playlists.chunked(columns), key = { index, _ -> "library_playlists_$index" }) { _, entries ->
        PageGridRow(entries, columns, Modifier.padding(vertical = 7.dp)) { playlist, modifier ->
            SongListPosterCard(
                item = SongListItem(id = playlist.id, name = playlist.name, img = playlist.coverUrl, source = MusicSources.LOCAL),
                onClick = { open(playlist.id) },
                modifier = modifier,
            )
        }
    }
}

private fun LazyListScope.libraryTrackItems(
    vm: MainViewModel,
    query: String,
    tracks: List<MusicInfo>,
    playerState: PlayerUiState,
    settings: AppSettings,
) {
    if (tracks.isEmpty()) return
    item("library_track_heading") { LibraryResultHeading("歌曲") }
    itemsIndexed(tracks, key = { _, track -> "library_track_${track.source}_${track.id}" }) { index, track ->
        val current = playerState.currentTrack
        val isCurrent = current != null && current.id == track.id && current.source == track.source
        CatalogLinkedTrackRow(
            vm = vm,
            track = track,
            trackNumber = index + 1,
            isCurrent = isCurrent,
            isPlaying = playerState.isPlaying,
            showAlbum = settings.showAlbumName,
            showDuration = settings.showTrackDuration,
            onPlay = {
                if (isCurrent) vm.player.togglePlayPause()
                else vm.player.playSingleTrack(track, "资料库搜索: $query")
            },
            showDivider = index < tracks.lastIndex,
        )
    }
}

@Composable
private fun LibraryResultHeading(title: String) {
    Text(
        title,
        style = MaterialTheme.typography.titleMedium,
        color = LocalLiquidColors.current.textPrimary,
        modifier = Modifier.padding(vertical = 12.dp),
    )
}
