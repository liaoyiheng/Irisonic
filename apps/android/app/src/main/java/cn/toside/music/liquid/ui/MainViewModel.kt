package cn.toside.music.liquid.ui

import android.net.Uri
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import cn.toside.music.liquid.LxLiquidApp
import cn.toside.music.liquid.cloud.CloudAccountUiState
import cn.toside.music.liquid.cloud.CloudGroup
import cn.toside.music.liquid.cloud.CloudHandoffState
import cn.toside.music.liquid.cloud.CloudInboxShare
import cn.toside.music.liquid.cloud.CloudSentShare
import cn.toside.music.liquid.cloud.CloudSession
import cn.toside.music.liquid.cloud.CloudShareTarget
import cn.toside.music.liquid.cloud.CloudSourceItem
import cn.toside.music.liquid.data.model.AlbumSummary
import cn.toside.music.liquid.data.model.AppSettings
import cn.toside.music.liquid.data.model.ArtistSummary
import cn.toside.music.liquid.data.model.CommentItem
import cn.toside.music.liquid.data.model.DownloadRecord
import cn.toside.music.liquid.data.model.LeaderboardItem
import cn.toside.music.liquid.data.model.LibraryPinType
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.SongListItem
import cn.toside.music.liquid.data.model.UserApiScript
import cn.toside.music.liquid.data.model.UserPlaylist
import cn.toside.music.liquid.engine.AppLogger
import cn.toside.music.liquid.ui.components.MainTab
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

sealed interface DetailRoute {
    data class LocalPlaylist(val playlistId: String) : DetailRoute
    data class OnlineSongList(val item: SongListItem) : DetailRoute
    data class Leaderboard(val item: LeaderboardItem) : DetailRoute
    data object Downloads : DetailRoute
    data class Album(val album: AlbumSummary) : DetailRoute
    data class Artist(val artist: ArtistSummary) : DetailRoute
    data class ShareInbox(val aroundShareId: String? = null) : DetailRoute
}

data class CommentsUiState(
    val music: MusicInfo? = null,
    val tabIndex: Int = 0, // 0 = 热评, 1 = 最新
    val comments: List<CommentItem> = emptyList(),
    val total: Int = 0,
    val page: Int = 1,
    val maxPage: Int = 1,
    val loading: Boolean = false,
    val error: String? = null,
)

class MainViewModel : ViewModel() {
    val app: LxLiquidApp = LxLiquidApp.instance
    val repo = app.repository
    val player = app.playerController
    val downloadManager = app.downloadManager
    val userApiStatus = app.userApiEngine.status
    val syncState = app.syncClient.state
    val appLogs = AppLogger.logs

    val settings: StateFlow<AppSettings> = app.settingsStore.settings
    val downloads: StateFlow<List<DownloadRecord>> = downloadManager.records
    val downloadedTrackIds: StateFlow<Set<String>> = downloadManager.completedTrackIds
    val playlists: StateFlow<List<UserPlaylist>> = repo.observePlaylists()
        .stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())
    val userApiScripts: StateFlow<List<UserApiScript>> = repo.observeUserApiScripts()
        .stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())
    val searchHistory: StateFlow<List<String>> = repo.observeSearchHistory()
        .stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())
    val dislikeRules: StateFlow<List<String>> = repo.observeDislikeRules()
        .stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())

    private var lastPrimaryTab: MainTab = MainTab.DISCOVER
    private val _activeTab = MutableStateFlow(MainTab.DISCOVER)
    val activeTab: StateFlow<MainTab> = _activeTab.asStateFlow()

    private val detailBackStack = ArrayDeque<DetailRoute>()
    private val _detailRoute = MutableStateFlow<DetailRoute?>(null)
    val detailRoute: StateFlow<DetailRoute?> = _detailRoute.asStateFlow()

    private val _playerExpanded = MutableStateFlow(false)
    val playerExpanded: StateFlow<Boolean> = _playerExpanded.asStateFlow()

    private val _playerInitialView = MutableStateFlow(cn.toside.music.liquid.ui.screens.PlayerOverlayView.Cover)
    val playerInitialView: StateFlow<cn.toside.music.liquid.ui.screens.PlayerOverlayView> = _playerInitialView.asStateFlow()

    private val _playerOpenRequestId = MutableStateFlow(0)
    val playerOpenRequestId: StateFlow<Int> = _playerOpenRequestId.asStateFlow()

    private val onlineActions = MainViewModelOnlineActions(repo, viewModelScope, settings, detailRoute, ::showToast)
    val discover: StateFlow<DiscoverUiState> = onlineActions.discover
    val charts: StateFlow<ChartsUiState> = onlineActions.charts
    val search: StateFlow<SearchUiState> = onlineActions.search
    val onlineDetail: StateFlow<OnlineDetailUiState> = onlineActions.onlineDetail

    private val catalogActions: MainViewModelCatalogActions = MainViewModelCatalogActions(repo, viewModelScope, ::showToast, ::openAlbum, ::openArtist, ::closePlayer)
    val discoverSpotlight: StateFlow<DiscoverSpotlightUiState> = catalogActions.discoverSpotlight
    val albumDetail: StateFlow<AlbumDetailUiState> = catalogActions.albumDetail
    val artistDetail: StateFlow<ArtistDetailUiState> = catalogActions.artistDetail

    private val _actionTrack = MutableStateFlow<MusicInfo?>(null)
    val actionTrack: StateFlow<MusicInfo?> = _actionTrack.asStateFlow()

    private val _playlistPickerTrack = MutableStateFlow<MusicInfo?>(null)
    val playlistPickerTrack: StateFlow<MusicInfo?> = _playlistPickerTrack.asStateFlow()

    private val _comments = MutableStateFlow(CommentsUiState())
    val comments: StateFlow<CommentsUiState> = _comments.asStateFlow()

    private val _findAlternatesTrack = MutableStateFlow<MusicInfo?>(null)
    val findAlternatesTrack: StateFlow<MusicInfo?> = _findAlternatesTrack.asStateFlow()

    private val _alternatesList = MutableStateFlow<List<MusicInfo>>(emptyList())
    val alternatesList: StateFlow<List<MusicInfo>> = _alternatesList.asStateFlow()

    private val _alternatesLoading = MutableStateFlow(false)
    val alternatesLoading: StateFlow<Boolean> = _alternatesLoading.asStateFlow()

    private val _showSleepTimer = MutableStateFlow(false)
    val showSleepTimer: StateFlow<Boolean> = _showSleepTimer.asStateFlow()

    private val _audioEffectSheetVisible = MutableStateFlow(false)
    val audioEffectSheetVisible: StateFlow<Boolean> = _audioEffectSheetVisible.asStateFlow()

    fun openAudioEffectSheet() { _audioEffectSheetVisible.value = true }
    fun closeAudioEffectSheet() { _audioEffectSheetVisible.value = false }

    // ---- Irisonic Cloud Account, Sync, Sources, Shares & Handoff ----
    private val cloudRepo = app.cloudRepository
    val cloudAccount: StateFlow<CloudAccountUiState> = cloudRepo.account
    val cloudSessions: StateFlow<List<CloudSession>> = cloudRepo.sessions
    val cloudSources: StateFlow<List<CloudSourceItem>> = cloudRepo.sources
    val cloudGroups: StateFlow<List<CloudGroup>> = cloudRepo.groups
    val cloudInboxShares: StateFlow<List<CloudInboxShare>> = cloudRepo.inboxShares
    val cloudSentShares: StateFlow<List<CloudSentShare>> = cloudRepo.sentShares
    val cloudUnreadShares: StateFlow<Int> = cloudRepo.unreadShares
    val cloudHandoff: StateFlow<CloudHandoffState?> = cloudRepo.handoff
    val cloudIncomingShareToast: StateFlow<CloudInboxShare?> = cloudRepo.incomingShareToast
    val cloudShareSending: StateFlow<Boolean> = cloudRepo.shareSending
    private val _cloudAccountSheetOpen = MutableStateFlow(false)
    val cloudAccountSheetOpen: StateFlow<Boolean> = _cloudAccountSheetOpen.asStateFlow()
    private val _cloudShareTarget = MutableStateFlow<CloudShareTarget?>(null)
    val cloudShareTarget: StateFlow<CloudShareTarget?> = _cloudShareTarget.asStateFlow()

    private val _toast = MutableSharedFlow<String>(extraBufferCapacity = 8)
    val toast = _toast.asSharedFlow()

    private var hotSearchRequested = false

    init {
        viewModelScope.launch { cloudRepo.toastMessages.collect { showToast(it) } }
        viewModelScope.launch {
            delay(800L)
            loadTabIfNeeded(MainTab.CHARTS)
            loadTabIfNeeded(MainTab.SEARCH)
        }
    }

    fun showToast(msg: String) {
        _toast.tryEmit(msg)
    }

    fun selectTab(tab: MainTab) {
        if (tab != MainTab.SEARCH) lastPrimaryTab = tab
        _activeTab.value = tab
        detailBackStack.clear()
        _detailRoute.value = null
        loadTabIfNeeded(tab)
    }

    fun exitSearch() { selectTab(lastPrimaryTab) }

    private fun loadTabIfNeeded(tab: MainTab) {
        when (tab) {
            MainTab.CHARTS -> if (charts.value.let { it.boards.isEmpty() && !it.loading }) loadCharts()
            MainTab.SEARCH -> if (!hotSearchRequested && search.value.let { it.hotKeywords.isEmpty() && !it.loading }) {
                hotSearchRequested = true
                onlineActions.loadHotSearch()
            }
            else -> Unit
        }
    }

    fun openPlayer() = openPlayer(cn.toside.music.liquid.ui.screens.PlayerOverlayView.Cover)

    fun openPlayerQueue() = openPlayer(cn.toside.music.liquid.ui.screens.PlayerOverlayView.Queue)

    fun openPlayer(initialView: cn.toside.music.liquid.ui.screens.PlayerOverlayView) {
        if (player.state.value.currentTrack != null) {
            _playerInitialView.value = initialView
            _playerOpenRequestId.value += 1
            _playerExpanded.value = true
        }
    }

    fun closePlayer() {
        _playerExpanded.value = false
    }

    fun openLocalPlaylist(playlistId: String) { _detailRoute.value = DetailRoute.LocalPlaylist(playlistId) }

    fun openDownloads() { _detailRoute.value = DetailRoute.Downloads }

    fun openOnlineSongList(item: SongListItem) {
        _detailRoute.value = DetailRoute.OnlineSongList(item)
        onlineActions.loadOnlineSongListDetail(item, page = 1)
    }

    fun openLeaderboard(item: LeaderboardItem) {
        _detailRoute.value = DetailRoute.Leaderboard(item)
        onlineActions.loadLeaderboardDetail(item, page = 1)
    }

    fun openAlbum(album: AlbumSummary): Unit = openCatalogRoute(DetailRoute.Album(album)) { catalogActions.loadAlbumDetail(album) }
    fun openArtist(artist: ArtistSummary): Unit = openCatalogRoute(DetailRoute.Artist(artist)) { catalogActions.loadArtistDetail(artist) }
    fun openTrackAlbum(track: MusicInfo) = catalogActions.openTrackAlbum(track)
    fun openTrackArtist(track: MusicInfo) = catalogActions.openTrackArtist(track)
    fun collectCurrentAlbum() = catalogActions.collectCurrentAlbum()
    fun refreshDiscover(force: Boolean = false) {
        onlineActions.refreshDiscover(force)
        catalogActions.loadDiscoverSpotlight(discover.value.source, force)
    }
    private fun openCatalogRoute(next: DetailRoute, load: () -> Unit) {
        pushDetailBackStack(detailBackStack, _detailRoute.value, next)
        _playerExpanded.value = false; _detailRoute.value = next; load()
    }
    fun closeDetail() {
        val previous = detailBackStack.removeLastOrNull()
        _detailRoute.value = previous
        if (previous != null) catalogActions.ensureRouteLoaded(previous, onlineActions)
    }

    fun selectDiscoverSource(source: String) {
        onlineActions.selectDiscoverSource(source)
    }

    fun selectDiscoverSort(sortId: String) {
        onlineActions.selectDiscoverSort(sortId)
    }

    fun selectDiscoverTag(tagId: String, tagName: String) {
        onlineActions.selectDiscoverTag(tagId, tagName)
    }

    fun loadDiscover(
        source: String = discover.value.source,
        sortId: String = discover.value.selectedSortId,
        tagId: String = discover.value.selectedTagId,
        tagName: String = discover.value.selectedTagName,
        reset: Boolean = true,
    ) {
        onlineActions.loadDiscover(source, sortId, tagId, tagName, reset)
    }

    fun selectChartsSource(source: String) {
        onlineActions.selectChartsSource(source)
    }

    fun loadCharts(source: String = charts.value.source) {
        onlineActions.loadCharts(source)
    }

    fun loadMoreOnlineDetail() {
        onlineActions.loadMoreOnlineDetail()
    }

    fun collectCurrentOnlineList() {
        onlineActions.collectCurrentOnlineList()
    }

    fun updateSearchQuery(query: String) {
        onlineActions.updateSearchQuery(query)
    }

    fun selectSearchSource(source: String) {
        onlineActions.selectSearchSource(source)
    }

    fun selectSearchMode(modeIndex: Int) {
        onlineActions.selectSearchMode(modeIndex)
    }

    fun submitSearch(rawQuery: String = search.value.query) {
        onlineActions.submitSearch(rawQuery)
    }

    fun loadMoreSearch() {
        onlineActions.loadMoreSearch()
    }

    fun clearSearchHistory() {
        onlineActions.clearSearchHistory()
    }

    fun deleteSearchHistory(kw: String) {
        onlineActions.deleteSearchHistory(kw)
    }

    // ---- Track / Playlist Actions ----
    fun openTrackActions(track: MusicInfo) {
        _actionTrack.value = track
    }

    fun closeTrackActions() {
        _actionTrack.value = null
    }

    fun openPlaylistPicker(track: MusicInfo) {
        _actionTrack.value = null
        _playlistPickerTrack.value = track
    }

    fun closePlaylistPicker() {
        _playlistPickerTrack.value = null
    }

    fun addTrackToPlaylist(playlistId: String, track: MusicInfo, playlistName: String) {
        viewModelScope.launch {
            repo.addTracksToPlaylist(playlistId, listOf(track))
            _playlistPickerTrack.value = null
            showToast("已添加到「$playlistName」")
        }
    }

    fun createPlaylist(name: String, initialTrack: MusicInfo? = null) {
        viewModelScope.launch {
            val tracks = listOfNotNull(initialTrack)
            repo.createPlaylist(name, tracks)
            _playlistPickerTrack.value = null
            showToast("已创建歌单「$name」")
        }
    }

    fun renamePlaylist(id: String, name: String) {
        viewModelScope.launch {
            repo.renamePlaylist(id, name)
            showToast("已重命名为「$name」")
        }
    }

    fun deletePlaylist(id: String) {
        viewModelScope.launch {
            repo.deletePlaylist(id)
            repo.settingsStore.update { current ->
                current.copy(
                    libraryPins = current.libraryPins.filterNot {
                        it.type == LibraryPinType.LOCAL_PLAYLIST && it.targetId == id
                    },
                    playlistFolders = current.playlistFolders.map { folder ->
                        if (id in folder.playlistIds) folder.copy(playlistIds = folder.playlistIds.filterNot { it == id }) else folder
                    },
                )
            }
            if ((_detailRoute.value as? DetailRoute.LocalPlaylist)?.playlistId == id) {
                _detailRoute.value = null
            }
            showToast("已删除歌单")
        }
    }

    fun removeTrackFromPlaylist(playlistId: String, trackId: String) {
        viewModelScope.launch {
            repo.removeTracksFromPlaylist(playlistId, listOf(trackId))
            showToast("已从歌单移除")
        }
    }

    fun toggleFavoriteTrack(track: MusicInfo) {
        viewModelScope.launch {
            val added = repo.toggleFavorite(track)
            showToast(if (added) "已添加到「我的收藏」" else "已取消收藏")
        }
    }

    fun addDislike(track: MusicInfo) {
        viewModelScope.launch {
            repo.addDislikeRule(track)
            showToast("已将《${track.name}》加入不喜欢列表")
        }
    }

    fun saveDislikeRules(rawText: String) {
        viewModelScope.launch {
            repo.saveDislikeRulesText(rawText)
            showToast("不喜欢规则已保存")
        }
    }

    // ---- Comments ----
    fun openComments(music: MusicInfo) {
        _actionTrack.value = null
        _comments.value = CommentsUiState(music = music, tabIndex = 0, loading = true)
        loadComments(music, tabIndex = 0, page = 1)
    }

    fun closeComments() {
        _comments.value = CommentsUiState()
    }

    fun switchCommentsTab(tabIndex: Int) {
        val m = _comments.value.music ?: return
        loadComments(m, tabIndex = tabIndex, page = 1)
    }

    fun loadMoreComments() {
        val c = _comments.value
        val m = c.music ?: return
        if (c.loading || c.page >= c.maxPage) return
        loadComments(m, tabIndex = c.tabIndex, page = c.page + 1)
    }

    private fun loadComments(music: MusicInfo, tabIndex: Int, page: Int) {
        val reset = page == 1
        _comments.update {
            it.copy(
                music = music,
                tabIndex = tabIndex,
                loading = true,
                error = null,
                comments = if (reset) emptyList() else it.comments,
            )
        }
        viewModelScope.launch {
            val type = if (tabIndex == 0) "hot" else "latest"
            runCatching { repo.sdk.getComments(music, page = page, limit = 20, type = type) }
                .onSuccess { res ->
                    _comments.update { cur ->
                        cur.copy(
                            comments = if (reset) res.comments else cur.comments + res.comments,
                            total = res.total,
                            page = res.page,
                            maxPage = res.maxPage.coerceAtLeast(1),
                            loading = false,
                        )
                    }
                }
                .onFailure { e ->
                    currentCoroutineContext().ensureActive()
                    AppLogger.warn("OnlineUI", "getComments source=${music.source} id=${music.id} type=$type page=$page: ${e.message}")
                    _comments.update { it.copy(loading = false, error = "获取评论失败") }
                }
        }
    }

    // ---- Alternate Source Switcher (FindMusic) ----
    fun openAlternateSources(track: MusicInfo) {
        _actionTrack.value = null
        _findAlternatesTrack.value = track
        _alternatesList.value = emptyList()
        _alternatesLoading.value = true
        viewModelScope.launch {
            val list = runCatching { repo.sdk.findMusic(track) }.getOrDefault(emptyList())
            _alternatesList.value = list
            _alternatesLoading.value = false
        }
    }

    fun closeAlternateSources() {
        _findAlternatesTrack.value = null
    }

    fun openSleepTimer() { _showSleepTimer.value = true }
    fun closeSleepTimer() { _showSleepTimer.value = false }

    // ---- Settings & Custom User API & Backup & Sync ----
    fun updateSettings(transform: (AppSettings) -> AppSettings) {
        viewModelScope.launch { app.settingsStore.update(transform) }
    }

    fun importUserApiFromText(rawScript: String, fallbackName: String = "自定义音源") {
        viewModelScope.launch {
            runCatching { repo.importUserApiScript(rawScript, fallbackName, activate = true) }
                .onSuccess { showToast("已导入并启用音源「${it.name}」") }
                .onFailure { showToast("导入失败：${it.message}") }
        }
    }

    fun importUserApiFromUrl(url: String) {
        viewModelScope.launch {
            showToast("正在下载自定义音源脚本...")
            runCatching { repo.importUserApiFromUrl(url) }
                .onSuccess { showToast("已在线导入并启用「${it.name}」") }
                .onFailure { showToast("在线导入失败：${it.message}") }
        }
    }

    fun importUserApiFromUri(uri: Uri) {
        viewModelScope.launch {
            runCatching {
                val raw = app.contentResolver.openInputStream(uri)?.bufferedReader()?.use { it.readText() }
                    ?: throw IllegalStateException("无法读取脚本文件")
                val name = uri.lastPathSegment?.substringAfterLast('/')?.removeSuffix(".js") ?: "本地音源"
                repo.importUserApiScript(raw, name, activate = true)
            }.onSuccess {
                showToast("已导入并启用音源「${it.name}」")
            }.onFailure {
                showToast("脚本导入失败：${it.message}")
            }
        }
    }

    fun activateUserApi(scriptId: String?) {
        viewModelScope.launch {
            repo.activateUserApiScript(scriptId)
            showToast(if (scriptId == null) "已停用自定义音源" else "正在切换音源脚本...")
        }
    }

    fun deleteUserApi(scriptId: String) {
        viewModelScope.launch {
            repo.deleteUserApiScript(scriptId)
            showToast("已删除音源脚本")
        }
    }

    fun exportBackup(uri: Uri) {
        viewModelScope.launch {
            runCatching { app.backupManager.exportPlaylistsToUri(uri, compressGzip = true) }
                .onSuccess { showToast("已导出 ${it.playlistCount} 个歌单（共 ${it.trackCount} 首）") }
                .onFailure { showToast("导出失败：${it.message}") }
        }
    }

    fun importBackup(uri: Uri) {
        viewModelScope.launch {
            runCatching { app.backupManager.importFromUri(uri) }
                .onSuccess { showToast("成功导入 ${it.playlistCount} 个歌单（${it.trackCount} 首歌曲）") }
                .onFailure { showToast("导入失败：${it.message}") }
        }
    }

    fun clearCaches() {
        viewModelScope.launch {
            repo.clearAllCaches()
            showToast("已清空全部图片、歌词与音频缓存")
        }
    }

    fun connectSync(url: String, code: String) {
        viewModelScope.launch {
            app.settingsStore.update { it.copy(syncServerUrl = url, syncAuthCode = code, syncEnabled = true) }
            app.syncClient.connect(url, code)
        }
    }

    fun disconnectSync() {
        app.syncClient.disconnect()
        viewModelScope.launch { app.settingsStore.update { it.copy(syncEnabled = false) } }
    }

    // ---- Cloud Account, Sync, Sources, Shares & Handoff Actions ----
    fun openCloudAccountSheet() { _cloudAccountSheetOpen.value = true; if (cloudAccount.value.loggedIn) cloudRepo.refreshSessions() }
    fun closeCloudAccountSheet() { _cloudAccountSheetOpen.value = false }
    fun openCloudShareSheet(target: CloudShareTarget) { _actionTrack.value = null; _cloudShareTarget.value = target; cloudRepo.refreshGroups() }
    fun closeCloudShareSheet() { _cloudShareTarget.value = null }
    fun openCloudShareInbox() = openCloudShareInbox(null)

    fun openCloudShareInbox(shareId: String?) = openCatalogRoute(DetailRoute.ShareInbox(shareId)) {}
    fun cloudLogin(serverUrl: String, username: String, password: String, onResult: (Boolean, String?) -> Unit = { _, _ -> }) = cloudRepo.login(serverUrl, username, password, onResult)
    fun cloudLogout() = cloudRepo.logout()
    fun cloudUpdateNickname(nickname: String) = cloudRepo.updateNickname(nickname)
    fun cloudChangePassword(oldPwd: String, newPwd: String, revokeOthers: Boolean, onResult: (Boolean, String) -> Unit = { _, _ -> }) =
        cloudRepo.changePassword(oldPwd, newPwd, revokeOthers) { ok, message -> onResult(ok, message ?: "密码已修改") }
    fun cloudUploadAvatar(uri: Uri) = cloudRepo.uploadAvatar(uri)
    fun cloudRefreshSessions() = cloudRepo.refreshSessions()
    fun cloudRevokeSession(sessionId: String) = cloudRepo.revokeSession(sessionId)
    fun cloudResolveMerge(strategy: String) = cloudRepo.resolveMerge(strategy)
    fun cloudSyncNow() = cloudRepo.syncNow()
    fun cloudRefreshSources() = cloudRepo.refreshSources()
    fun cloudActivateSource(sourceId: String) = cloudRepo.activateSource(sourceId)
    fun cloudRefreshGroups() = cloudRepo.refreshGroups()
    fun cloudRefreshShares() = cloudRepo.refreshShares()
    fun cloudSendShare(target: CloudShareTarget, message: String, playlistMode: String, groupIds: List<String>, userIds: List<String>, onResult: (Boolean, String) -> Unit = { _, _ -> }) =
        cloudRepo.sendShare(target, message, playlistMode, groupIds, userIds) { ok, message -> onResult(ok, message ?: "分享已送达") }
    fun cloudMarkShareRead(deliveryId: String) = cloudRepo.markShareRead(deliveryId)
    fun cloudToggleShareReact(deliveryId: String, reacted: Boolean) = cloudRepo.toggleShareReact(deliveryId, reacted)
    fun cloudDismissInboxShare(deliveryId: String) = cloudRepo.dismissInboxShare(deliveryId)
    fun cloudRevokeSentShare(shareId: String) = cloudRepo.revokeSentShare(shareId)
    fun cloudPlaySharedTrack(item: CloudInboxShare) = cloudRepo.playSharedTrack(item)
    fun cloudSaveSharedPlaylist(item: CloudInboxShare) = cloudRepo.saveSharedPlaylist(item)
    fun cloudDismissIncomingToast() = cloudRepo.dismissIncomingToast()
    fun cloudResumeHandoff() = cloudRepo.resumeHandoff()
    fun cloudDismissHandoff() = cloudRepo.dismissHandoff()
}
