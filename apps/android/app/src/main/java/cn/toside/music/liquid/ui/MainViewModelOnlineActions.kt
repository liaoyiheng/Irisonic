package cn.toside.music.liquid.ui

import android.os.SystemClock
import cn.toside.music.liquid.data.MusicRepository
import cn.toside.music.liquid.data.model.AlbumSummary
import cn.toside.music.liquid.data.model.AppSettings
import cn.toside.music.liquid.data.model.ArtistSummary
import cn.toside.music.liquid.data.model.LeaderboardItem
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.MusicSources
import cn.toside.music.liquid.data.model.SongListDetailResult
import cn.toside.music.liquid.data.model.SongListItem
import cn.toside.music.liquid.data.model.SongListSort
import cn.toside.music.liquid.data.model.SongListTagsResult
import cn.toside.music.liquid.engine.AppLogger
import cn.toside.music.liquid.engine.DISCOVER_REFRESH_INTERVAL_MS
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class DiscoverUiState(
    val source: String = MusicSources.WY,
    val sorts: List<SongListSort> = emptyList(),
    val selectedSortId: String = "",
    val tags: SongListTagsResult = SongListTagsResult(),
    val selectedTagId: String = "",
    val selectedTagName: String = "全部风格",
    val items: List<SongListItem> = emptyList(),
    val page: Int = 1,
    val hasMore: Boolean = true,
    val loading: Boolean = false,
    val loadingMore: Boolean = false,
    val error: String? = null,
    val loadedAt: Long? = null,
)

data class ChartsUiState(
    val source: String = MusicSources.WY,
    val boards: List<LeaderboardItem> = emptyList(),
    val loading: Boolean = false,
    val error: String? = null,
)

data class SearchUiState(
    val query: String = "",
    val committedQuery: String = "",
    val source: String = MusicSources.ALL,
    val modeIndex: Int = 0, // 0 = 歌曲, 1 = 专辑, 2 = 歌手, 3 = 歌单
    val tips: List<String> = emptyList(),
    val hotKeywords: List<String> = emptyList(),
    val musicResults: List<MusicInfo> = emptyList(),
    val albumResults: List<AlbumSummary> = emptyList(),
    val artistResults: List<ArtistSummary> = emptyList(),
    val songListResults: List<SongListItem> = emptyList(),
    val page: Int = 1,
    val hasMore: Boolean = false,
    val loading: Boolean = false,
    val loadingMore: Boolean = false,
    val error: String? = null,
)

data class OnlineDetailUiState(
    val title: String = "",
    val author: String = "",
    val coverUrl: String? = null,
    val description: String? = null,
    val playCount: String? = null,
    val source: String = MusicSources.WY,
    val sourceListId: String = "",
    val isLeaderboard: Boolean = false,
    val tracks: List<MusicInfo> = emptyList(),
    val page: Int = 1,
    val total: Int = 0,
    val hasMore: Boolean = false,
    val loading: Boolean = false,
    val loadingMore: Boolean = false,
    val error: String? = null,
)

internal class MainViewModelOnlineActions(
    private val repo: MusicRepository,
    private val scope: CoroutineScope,
    private val settings: StateFlow<AppSettings>,
    private val detailRoute: StateFlow<DetailRoute?>,
    private val showToast: (String) -> Unit,
) {
    private val _discover = MutableStateFlow(DiscoverUiState())
    val discover: StateFlow<DiscoverUiState> = _discover.asStateFlow()

    private val _charts = MutableStateFlow(ChartsUiState())
    val charts: StateFlow<ChartsUiState> = _charts.asStateFlow()

    private val _search = MutableStateFlow(SearchUiState())
    val search: StateFlow<SearchUiState> = _search.asStateFlow()

    private val _onlineDetail = MutableStateFlow(OnlineDetailUiState())
    val onlineDetail: StateFlow<OnlineDetailUiState> = _onlineDetail.asStateFlow()

    private var discoverJob: Job? = null
    private var discoverTagsJob: Job? = null
    private var chartsJob: Job? = null
    private var searchJob: Job? = null
    private var tipsJob: Job? = null
    private var detailJob: Job? = null

    // ---- Discover ----
    fun refreshDiscover(force: Boolean) {
        val state = _discover.value
        if (state.loading || (!force && state.loadingMore)) return
        val fresh = state.loadedAt?.let { SystemClock.elapsedRealtime() - it < DISCOVER_REFRESH_INTERVAL_MS } == true
        if (force || !fresh || state.error != null) loadDiscover()
    }

    fun selectDiscoverSource(source: String) {
        val state = _discover.value
        if (state.source == source) {
            if (state.error != null) refreshDiscover(force = true)
            return
        }
        loadDiscover(source = source, sortId = "", tagId = "", tagName = "全部风格")
    }

    fun selectDiscoverSort(sortId: String) {
        val d = _discover.value
        loadDiscover(source = d.source, sortId = sortId, tagId = d.selectedTagId, tagName = d.selectedTagName, reset = true)
    }

    fun selectDiscoverTag(tagId: String, tagName: String) {
        val d = _discover.value
        loadDiscover(source = d.source, sortId = d.selectedSortId, tagId = tagId, tagName = tagName, reset = true)
    }

    fun loadDiscover(
        source: String = _discover.value.source,
        sortId: String = _discover.value.selectedSortId,
        tagId: String = _discover.value.selectedTagId,
        tagName: String = _discover.value.selectedTagName,
        reset: Boolean = true,
    ) {
        val previous = _discover.value
        if (!reset && (previous.loading || previous.loadingMore || !previous.hasMore || previous.error != null)) return
        discoverJob?.cancel()
        if (!reset) {
            _discover.value = previous.copy(loadingMore = true)
            discoverJob = scope.launch {
                loadDiscoverPage(source, sortId, tagId, previous.page + 1)
            }
            return
        }

        discoverTagsJob?.cancel()
        val sameSource = previous.source == source
        val sameFilter = sameSource && previous.selectedSortId == sortId && previous.selectedTagId == tagId
        val base = if (sameFilter) previous else DiscoverUiState(
            source = source,
            sorts = if (sameSource) previous.sorts else emptyList(),
            tags = if (sameSource) previous.tags else SongListTagsResult(),
        )
        _discover.value = base.copy(
            selectedSortId = sortId,
            selectedTagId = tagId,
            selectedTagName = tagName,
            loading = true,
            loadingMore = false,
            error = null,
        )
        discoverJob = scope.launch {
            val sorts = onlineRequest("getSongListSorts source=$source") { repo.sdk.getSongListSorts(source) }
                .getOrNull() ?: _discover.value.sorts
            val effectiveSort = sortId.ifBlank { sorts.firstOrNull()?.id.orEmpty() }
            _discover.update { it.copy(sorts = sorts, selectedSortId = effectiveSort) }
            discoverTagsJob = scope.launch {
                onlineRequest("getSongListTags source=$source") { repo.sdk.getSongListTags(source) }
                    .onSuccess { tags -> _discover.update { it.copy(tags = tags) } }
            }
            loadDiscoverPage(source, effectiveSort, tagId, page = 1)
        }
    }

    private suspend fun loadDiscoverPage(source: String, sortId: String, tagId: String, page: Int) {
        val firstPage = page == 1
        onlineRequest("getSongList source=$source sort=$sortId tag=$tagId page=$page") {
            repo.sdk.getSongList(source, sortId, tagId, page)
        }.onSuccess { result ->
            val loadedAt = if (firstPage) SystemClock.elapsedRealtime() else null
            _discover.update {
                val items = (if (firstPage) result.list else it.items + result.list).distinctBy { item -> item.source to item.id }
                it.copy(
                    items = items,
                    page = page,
                    hasMore = if (firstPage) items.size >= 15 else items.size > it.items.size,
                    loadedAt = loadedAt ?: it.loadedAt,
                    loading = false,
                    loadingMore = false,
                    error = null,
                )
            }
        }.onFailure {
            _discover.update { it.copy(loading = false, loadingMore = false, error = if (firstPage) "加载歌单失败" else null) }
            if (!firstPage) showToast("加载更多歌单失败，请重试")
        }
    }

    // ---- Charts ----
    fun selectChartsSource(source: String) {
        if (_charts.value.source == source && _charts.value.boards.isNotEmpty()) return
        loadCharts(source)
    }

    fun loadCharts(source: String = _charts.value.source) {
        chartsJob?.cancel()
        _charts.update {
            if (it.source == source) it.copy(loading = true, error = null)
            else ChartsUiState(source = source, loading = true)
        }
        chartsJob = scope.launch {
            onlineRequest("getLeaderboards source=$source") { repo.sdk.getLeaderboards(source) }
                .onSuccess { list ->
                    _charts.update { it.copy(boards = list, loading = false, error = null) }
                }
                .onFailure {
                    _charts.update { it.copy(loading = false, error = "加载排行榜失败") }
                }
        }
    }

    // ---- Online SongList & Leaderboard Detail ----
    fun loadOnlineSongListDetail(item: SongListItem, page: Int) {
        detailJob?.cancel()
        val reset = page == 1
        _onlineDetail.update {
            if (!reset) it.copy(loadingMore = true)
            else if (!it.isLeaderboard && it.source == item.source && it.sourceListId == item.id) {
                it.copy(loading = true, loadingMore = false, error = null)
            } else {
                OnlineDetailUiState(
                    title = item.name,
                    author = item.author,
                    coverUrl = item.img,
                    description = item.desc,
                    playCount = item.playCount,
                    source = item.source,
                    sourceListId = item.id,
                    isLeaderboard = false,
                    loading = true,
                )
            }
        }
        detailJob = scope.launch {
            onlineRequest("getSongListDetail source=${item.source} id=${item.id} page=$page") {
                repo.sdk.getSongListDetail(item.source, item.id, page)
            }.onSuccess { res -> applyOnlineDetailResult(res, reset) }
                .onFailure {
                    _onlineDetail.update { it.copy(loading = false, loadingMore = false, error = "加载详情失败") }
                }
        }
    }

    fun loadLeaderboardDetail(item: LeaderboardItem, page: Int) {
        detailJob?.cancel()
        val reset = page == 1
        _onlineDetail.update {
            if (!reset) it.copy(loadingMore = true)
            else if (it.isLeaderboard && it.source == item.source && it.sourceListId == item.bangid) {
                it.copy(loading = true, loadingMore = false, error = null)
            } else {
                OnlineDetailUiState(
                    title = item.name,
                    author = MusicSources.displayName(item.source) + "官方榜单",
                    coverUrl = item.coverImg,
                    source = item.source,
                    sourceListId = item.bangid,
                    isLeaderboard = true,
                    loading = true,
                )
            }
        }
        detailJob = scope.launch {
            onlineRequest("getLeaderboardDetail source=${item.source} id=${item.bangid} page=$page") {
                repo.sdk.getLeaderboardDetail(item.source, item.bangid, page)
            }.onSuccess { res ->
                applyOnlineDetailResult(res, reset)
                val cover = res.info.img?.takeIf { it.isNotBlank() }
                    ?: res.list.firstNotNullOfOrNull { it.picUrl?.takeIf(String::isNotBlank) }
                if (cover != null) _charts.update { charts ->
                    if (charts.source != item.source) charts else charts.copy(boards = charts.boards.map { board ->
                        if (board.bangid == item.bangid && board.coverImg.isNullOrBlank()) board.copy(coverImg = cover) else board
                    })
                }
            }
                .onFailure {
                    _onlineDetail.update { it.copy(loading = false, loadingMore = false, error = "加载榜单失败") }
                }
        }
    }

    private fun applyOnlineDetailResult(res: SongListDetailResult, reset: Boolean) {
        _onlineDetail.update { cur ->
            val merged = if (reset) res.list else (cur.tracks + res.list).distinctBy { it.id }
            cur.copy(
                title = res.info.name?.takeIf { it.isNotBlank() } ?: cur.title,
                author = res.info.author?.takeIf { it.isNotBlank() } ?: cur.author,
                coverUrl = res.info.img?.takeIf { it.isNotBlank() }
                    ?: cur.coverUrl
                    ?: merged.firstNotNullOfOrNull { it.picUrl },
                description = res.info.desc?.takeIf { it.isNotBlank() } ?: cur.description,
                playCount = res.info.playCount?.takeIf { it.isNotBlank() } ?: cur.playCount,
                tracks = merged,
                page = res.page,
                total = maxOf(res.total, merged.size),
                hasMore = res.list.isNotEmpty() && merged.size < res.total,
                loading = false,
                loadingMore = false,
                error = null,
            )
        }
    }

    fun loadMoreOnlineDetail() {
        val d = _onlineDetail.value
        if (d.loading || d.loadingMore || !d.hasMore) return
        val route = detailRoute.value ?: return
        when (route) {
            is DetailRoute.OnlineSongList -> loadOnlineSongListDetail(route.item, d.page + 1)
            is DetailRoute.Leaderboard -> loadLeaderboardDetail(route.item, d.page + 1)
            else -> Unit
        }
    }

    fun collectCurrentOnlineList() {
        val d = _onlineDetail.value
        if (d.tracks.isEmpty()) return
        scope.launch {
            repo.createPlaylist(
                name = d.title,
                tracks = d.tracks,
                source = d.source,
                sourceListId = d.sourceListId,
                coverUrl = d.coverUrl,
            )
            showToast("已收藏歌单《${d.title}》到资料库 (${d.tracks.size} 首)")
        }
    }

    // ---- Search ----
    fun loadHotSearch() {
        scope.launch {
            onlineRequest("hotSearch source=all") { repo.sdk.hotSearch("all") }
                .onSuccess { hot -> _search.update { it.copy(hotKeywords = hot.take(18)) } }
        }
    }

    fun updateSearchQuery(query: String) {
        _search.update { it.copy(query = query) }
        if (query.isBlank()) {
            searchJob?.cancel()
            tipsJob?.cancel()
            _search.update {
                it.copy(
                    committedQuery = "",
                    tips = emptyList(),
                    musicResults = emptyList(),
                    albumResults = emptyList(),
                    artistResults = emptyList(),
                    songListResults = emptyList(),
                    hasMore = false,
                    loading = false,
                    loadingMore = false,
                    error = null,
                )
            }
            return
        }
        if (settings.value.enableSearchTips) {
            tipsJob?.cancel()
            tipsJob = scope.launch {
                delay(240L)
                val tipSource = _search.value.source.let { if (it == MusicSources.ALL) MusicSources.WY else it }
                onlineRequest("searchTips source=$tipSource") { repo.sdk.searchTips(tipSource, query) }
                    .onSuccess { tips -> _search.update { it.copy(tips = tips.take(8)) } }
            }
        }
    }

    fun selectSearchSource(source: String) {
        _search.update { it.copy(source = source) }
        val q = _search.value.committedQuery
        if (q.isNotBlank()) submitSearch(q)
    }

    fun selectSearchMode(modeIndex: Int) {
        val normalized = modeIndex.coerceIn(0, 3)
        if (_search.value.modeIndex == normalized) return
        _search.update { it.copy(modeIndex = normalized) }
        val q = _search.value.committedQuery
        if (q.isNotBlank()) submitSearch(q)
    }

    fun submitSearch(rawQuery: String = _search.value.query) {
        val q = rawQuery.trim()
        if (q.isBlank()) return
        searchJob?.cancel()
        tipsJob?.cancel()
        _search.update {
            it.copy(
                query = q,
                committedQuery = q,
                tips = emptyList(),
                loading = true,
                loadingMore = false,
                hasMore = false,
                error = null,
                page = 1,
            )
        }
        val snapshot = _search.value
        searchJob = scope.launch {
            repo.recordSearchHistory(q)
            searchPage(snapshot, page = 1, append = false)
        }
    }

    fun loadMoreSearch() {
        val snapshot = _search.value
        if (snapshot.loading || snapshot.loadingMore || !snapshot.hasMore || snapshot.committedQuery.isBlank()) return
        _search.update { it.copy(loadingMore = true) }
        searchJob = scope.launch { searchPage(snapshot, snapshot.page + 1, append = true) }
    }

    private suspend fun searchPage(snapshot: SearchUiState, page: Int, append: Boolean) {
        val query = snapshot.committedQuery
        val source = snapshot.source
        val failure = when (snapshot.modeIndex) {
            0 -> "搜索失败"
            1 -> "搜索专辑失败"
            2 -> "搜索歌手失败"
            else -> "搜索歌单失败"
        }
        onlineRequest("search source=$source mode=${snapshot.modeIndex} page=$page") {
            when (snapshot.modeIndex) {
                0 -> {
                    val res = repo.sdk.searchMusic(source, query, page = page, limit = 30)
                    updateSearchResults(snapshot) { cur ->
                        val results = if (append) (cur.musicResults + res.list).distinctBy { it.id } else res.list
                        cur.copy(musicResults = results, page = page, hasMore = page < res.allPage)
                    }
                }
                1 -> {
                    val res = repo.catalog.searchAlbums(source, query, page = page, limit = 20)
                    updateSearchResults(snapshot) { cur ->
                        val results = if (append) (cur.albumResults + res.list).distinctBy { it.source to it.id } else res.list
                        cur.copy(albumResults = results, page = page, hasMore = res.hasMore)
                    }
                }
                2 -> {
                    val res = repo.catalog.searchArtists(source, query, page = page, limit = 20)
                    updateSearchResults(snapshot) { cur ->
                        val results = if (append) (cur.artistResults + res.list).distinctBy { it.source to it.id } else res.list
                        cur.copy(artistResults = results, page = page, hasMore = res.hasMore)
                    }
                }
                else -> {
                    val res = repo.sdk.searchSongList(source, query, page = page, limit = 20)
                    updateSearchResults(snapshot) { cur ->
                        val results = if (append) (cur.songListResults + res.list).distinctBy { it.source to it.id } else res.list
                        // Aggregate playlist search reports the merged page size as its total.
                        val hasMore = res.list.isNotEmpty() &&
                            (source == MusicSources.ALL || res.total == 0 || page.toLong() * res.limit < res.total)
                        cur.copy(songListResults = results, page = page, hasMore = hasMore)
                    }
                }
            }
        }.onFailure {
            updateSearchResults(snapshot) { it.copy(error = if (append) it.error else failure) }
            if (append) showToast("加载更多搜索结果失败，请重试")
        }
    }

    private suspend fun updateSearchResults(snapshot: SearchUiState, update: (SearchUiState) -> SearchUiState) {
        currentCoroutineContext().ensureActive()
        _search.update { cur ->
            if (cur.committedQuery != snapshot.committedQuery || cur.source != snapshot.source || cur.modeIndex != snapshot.modeIndex) cur
            else update(cur).copy(loading = false, loadingMore = false)
        }
    }

    private suspend fun <T> onlineRequest(label: String, block: suspend () -> T): Result<T> = try {
        val result = block()
        currentCoroutineContext().ensureActive()
        Result.success(result)
    } catch (error: Exception) {
        currentCoroutineContext().ensureActive()
        if (error is CancellationException && error !is TimeoutCancellationException) throw error
        AppLogger.warn("OnlineUI", "$label: ${error.javaClass.simpleName}: ${error.message}")
        Result.failure(error)
    }

    fun clearSearchHistory() {
        scope.launch { repo.clearSearchHistory() }
    }

    fun deleteSearchHistory(kw: String) {
        scope.launch { repo.deleteSearchHistory(kw) }
    }
}
