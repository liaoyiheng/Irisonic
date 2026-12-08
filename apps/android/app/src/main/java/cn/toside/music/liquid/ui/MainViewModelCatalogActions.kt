package cn.toside.music.liquid.ui

import android.os.SystemClock
import cn.toside.music.liquid.data.MusicRepository
import cn.toside.music.liquid.data.model.AlbumSummary
import cn.toside.music.liquid.data.model.ArtistSummary
import cn.toside.music.liquid.data.model.DiscoverSpotlightResult
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.MusicSources
import cn.toside.music.liquid.engine.AppLogger
import cn.toside.music.liquid.engine.DISCOVER_REFRESH_INTERVAL_MS
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class DiscoverSpotlightUiState(
    val source: String = MusicSources.WY,
    val result: DiscoverSpotlightResult = DiscoverSpotlightResult(),
    val loading: Boolean = false,
    val error: String? = null,
)

data class AlbumDetailUiState(
    val album: AlbumSummary? = null,
    val description: String? = null,
    val tracks: List<MusicInfo> = emptyList(),
    val loading: Boolean = false,
    val error: String? = null,
)

data class ArtistDetailUiState(
    val artist: ArtistSummary? = null,
    val description: String? = null,
    val hotTracks: List<MusicInfo> = emptyList(),
    val albums: List<AlbumSummary> = emptyList(),
    val loading: Boolean = false,
    val error: String? = null,
)

private const val MAX_DETAIL_BACK_STACK = 12

internal fun pushDetailBackStack(stack: ArrayDeque<DetailRoute>, current: DetailRoute?, next: DetailRoute) {
    if (current == null || current == next) return
    if (stack.size >= MAX_DETAIL_BACK_STACK) stack.removeFirst()
    stack.addLast(current)
}

internal class MainViewModelCatalogActions(
    private val repo: MusicRepository,
    private val scope: CoroutineScope,
    private val showToast: (String) -> Unit,
    private val onOpenAlbum: (AlbumSummary) -> Unit,
    private val onOpenArtist: (ArtistSummary) -> Unit,
    private val onClosePlayer: () -> Unit,
) {
    private val _discoverSpotlight = MutableStateFlow(DiscoverSpotlightUiState())
    val discoverSpotlight: StateFlow<DiscoverSpotlightUiState> = _discoverSpotlight.asStateFlow()

    private val _albumDetail = MutableStateFlow(AlbumDetailUiState())
    val albumDetail: StateFlow<AlbumDetailUiState> = _albumDetail.asStateFlow()

    private val _artistDetail = MutableStateFlow(ArtistDetailUiState())
    val artistDetail: StateFlow<ArtistDetailUiState> = _artistDetail.asStateFlow()

    private var spotlightLoadedAt: Long? = null
    private var spotlightJob: Job? = null
    private var albumJob: Job? = null
    private var artistJob: Job? = null
    private var resolveJob: Job? = null

    fun loadDiscoverSpotlight(source: String, force: Boolean = false) {
        val cur = _discoverSpotlight.value
        val sameSource = cur.source == source
        val loadedAt = spotlightLoadedAt.takeIf { sameSource }
        val fresh = loadedAt != null && SystemClock.elapsedRealtime() - loadedAt < DISCOVER_REFRESH_INTERVAL_MS
        if (sameSource && (cur.loading || (!force && fresh && cur.error == null))) return
        val bypassCache = force || (loadedAt != null && !fresh) || (sameSource && cur.error != null)
        spotlightLoadedAt = loadedAt
        spotlightJob?.cancel()
        val preserved = if (sameSource) cur.result else DiscoverSpotlightResult(source = source)
        _discoverSpotlight.value = DiscoverSpotlightUiState(source = source, result = preserved, loading = true)
        spotlightJob = scope.launch {
            try {
                val res = repo.catalog.getDiscoverSpotlight(source, force = bypassCache)
                currentCoroutineContext().ensureActive()
                spotlightLoadedAt = SystemClock.elapsedRealtime()
                _discoverSpotlight.update { if (it.source != source) it else it.copy(result = res, loading = false, error = null) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                currentCoroutineContext().ensureActive()
                AppLogger.warn("CatalogUI", "加载精选聚焦失败 ($source): ${e.message}")
                _discoverSpotlight.update { it.copy(loading = false, error = "加载精选内容失败") }
            }
        }
    }

    fun loadAlbumDetail(album: AlbumSummary) {
        albumJob?.cancel()
        val current = _albumDetail.value
        _albumDetail.value = if (current.album?.let { it.source == album.source && it.id == album.id } == true) {
            current.copy(loading = true, error = null)
        } else AlbumDetailUiState(album = album, loading = true)
        albumJob = scope.launch {
            try {
                val res = repo.catalog.getAlbumDetail(album)
                currentCoroutineContext().ensureActive()
                _albumDetail.update { st ->
                    if (st.album?.let { it.source == album.source && it.id == album.id } != true) st
                    else st.copy(album = res.album, description = res.description, tracks = res.tracks, loading = false, error = null)
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                currentCoroutineContext().ensureActive()
                AppLogger.warn("CatalogUI", "加载专辑详情失败 (${album.source}:${album.id}): ${e.message}")
                _albumDetail.update { st ->
                    if (st.album?.let { it.source == album.source && it.id == album.id } != true) st
                    else st.copy(loading = false, error = "加载专辑失败")
                }
            }
        }
    }

    fun loadArtistDetail(artist: ArtistSummary) {
        artistJob?.cancel()
        val current = _artistDetail.value
        _artistDetail.value = if (current.artist?.let { it.source == artist.source && it.id == artist.id } == true) {
            current.copy(loading = true, error = null)
        } else ArtistDetailUiState(artist = artist, loading = true)
        artistJob = scope.launch {
            try {
                val res = repo.catalog.getArtistDetail(artist)
                currentCoroutineContext().ensureActive()
                _artistDetail.update { st ->
                    if (st.artist?.let { it.source == artist.source && it.id == artist.id } != true) st
                    else st.copy(artist = res.artist, description = res.description, hotTracks = res.hotTracks, albums = res.albums, loading = false, error = null)
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                currentCoroutineContext().ensureActive()
                AppLogger.warn("CatalogUI", "加载歌手详情失败 (${artist.source}:${artist.id}): ${e.message}")
                _artistDetail.update { st ->
                    if (st.artist?.let { it.source == artist.source && it.id == artist.id } != true) st
                    else st.copy(loading = false, error = "加载歌手信息失败")
                }
            }
        }
    }

    fun openTrackAlbum(track: MusicInfo) = resolveAndOpen("专辑", track, { repo.catalog.resolveAlbumForTrack(track) }, onOpenAlbum)
    fun openTrackArtist(track: MusicInfo) = resolveAndOpen("歌手", track, { repo.catalog.resolveArtistForTrack(track) }, onOpenArtist)

    private fun <T> resolveAndOpen(kind: String, track: MusicInfo, resolve: suspend () -> T?, onResolved: (T) -> Unit) {
        resolveJob?.cancel()
        resolveJob = scope.launch {
            val resolved = try {
                resolve()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                currentCoroutineContext().ensureActive()
                AppLogger.warn("CatalogUI", "解析歌曲${kind}失败 (${track.source}:${track.id}): ${e.message}")
                showToast("加载${kind}失败，请重试")
                return@launch
            }
            currentCoroutineContext().ensureActive()
            if (resolved == null) {
                showToast("未找到对应$kind")
                return@launch
            }
            onClosePlayer()
            onResolved(resolved)
        }
    }

    fun collectCurrentAlbum() {
        val state = _albumDetail.value
        val album = state.album ?: return
        if (state.tracks.isEmpty()) {
            showToast("当前专辑暂无可收藏曲目")
            return
        }
        scope.launch {
            val title = album.name.ifBlank { "收藏专辑" }
            repo.createPlaylist(
                name = title, tracks = state.tracks, source = album.source,
                sourceListId = "album:${album.id}", coverUrl = album.picUrl ?: state.tracks.firstNotNullOfOrNull { it.picUrl },
            )
            showToast("已收藏专辑《$title》到资料库 (${state.tracks.size} 首)")
        }
    }

    fun ensureRouteLoaded(route: DetailRoute, onlineActions: MainViewModelOnlineActions) {
        when (route) {
            is DetailRoute.Album -> if (_albumDetail.value.album?.let { it.source == route.album.source && it.id == route.album.id } != true) loadAlbumDetail(route.album)
            is DetailRoute.Artist -> if (_artistDetail.value.artist?.let { it.source == route.artist.source && it.id == route.artist.id } != true) loadArtistDetail(route.artist)
            is DetailRoute.OnlineSongList -> if (onlineActions.onlineDetail.value.let { it.isLeaderboard || it.source != route.item.source || it.sourceListId != route.item.id }) onlineActions.loadOnlineSongListDetail(route.item, page = 1)
            is DetailRoute.Leaderboard -> if (onlineActions.onlineDetail.value.let { !it.isLeaderboard || it.source != route.item.source || it.sourceListId != route.item.bangid }) onlineActions.loadLeaderboardDetail(route.item, page = 1)
            is DetailRoute.LocalPlaylist, DetailRoute.Downloads, is DetailRoute.ShareInbox -> Unit
        }
    }
}
