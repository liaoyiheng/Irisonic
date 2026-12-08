package cn.toside.music.liquid.cloud

import android.content.Context
import android.net.Uri
import android.os.SystemClock
import cn.toside.music.liquid.data.MusicRepository
import cn.toside.music.liquid.data.model.MusicSources
import cn.toside.music.liquid.data.model.PlaylistIds
import cn.toside.music.liquid.engine.AppLogger
import cn.toside.music.liquid.player.PlayerController
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

class CloudRepository(
    private val context: Context,
    private val musicRepository: MusicRepository,
    private val playerController: PlayerController,
) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val syncMutex = Mutex()
    private val sessionStore = CloudSessionStore(context)
    private val syncAdapter = CloudSyncAdapter(musicRepository)
    private val client = IrisonicCloudClient(
        sessionStore = sessionStore,
        onAuthExpired = ::handleAuthExpired,
        onUserRefreshed = { user -> _account.update { it.copy(user = user) } },
    )

    private val _account = MutableStateFlow(CloudAccountUiState())
    val account: StateFlow<CloudAccountUiState> = _account.asStateFlow()

    private val _sessions = MutableStateFlow<List<CloudSession>>(emptyList())
    val sessions: StateFlow<List<CloudSession>> = _sessions.asStateFlow()

    private val _sources = MutableStateFlow<List<CloudSourceItem>>(emptyList())
    val sources: StateFlow<List<CloudSourceItem>> = _sources.asStateFlow()

    private val _toastMessages = MutableSharedFlow<String>(extraBufferCapacity = 16)
    val toastMessages: SharedFlow<String> = _toastMessages.asSharedFlow()

    private val shareHandoff = CloudShareHandoffDelegate(
        scope = scope,
        sessionStore = sessionStore,
        client = client,
        musicRepository = musicRepository,
        playerController = playerController,
        emitToast = ::emitToast,
    )
    val groups: StateFlow<List<CloudGroup>> = shareHandoff.groups
    val inboxShares: StateFlow<List<CloudInboxShare>> = shareHandoff.inboxShares
    val sentShares: StateFlow<List<CloudSentShare>> = shareHandoff.sentShares
    val unreadShares: StateFlow<Int> = shareHandoff.unreadShares
    internal val shareTimeline = shareHandoff.timeline.state
    internal val shareConversations = shareHandoff.timeline.directory
    val handoff: StateFlow<CloudHandoffState?> = shareHandoff.handoff
    val incomingShareToast: StateFlow<CloudInboxShare?> = shareHandoff.incomingShareToast
    val shareSending: StateFlow<Boolean> = shareHandoff.shareSending

    private var localPushJob: Job? = null
    private var remotePullJob: Job? = null
    private var lastHandoffPushElapsedMs = 0L
    private var lastHandoffTrackId: String? = null
    private var lastHandoffPlaying: Boolean? = null

    init {
        scope.launch { restoreSessionOnBoot() }
        observeWebSocket()
        observeActiveSourceSetting()
        observeLocalLibraryChanges()
        observePlaybackForHandoff()
    }

    // ---- Boot & Observers ----

    private suspend fun restoreSessionOnBoot() {
        val snap = sessionStore.ensureLoaded()
        _account.update {
            it.copy(
                serverUrl = snap.serverUrl,
                loggedIn = snap.isLoggedIn,
                user = snap.user,
                lastSyncedAt = snap.lastSyncedAt,
            )
        }
        if (!snap.isLoggedIn) return
        client.connectWebSocket()
        launchSafe("restoreProfile") {
            val user = client.getMe()
            sessionStore.updateUser(user)
            _account.update { it.copy(user = user) }
        }
        refreshSources(autoReloadActive = true)
        refreshGroups()
        refreshShares(showIncomingToast = false)
        refreshHandoff()
        if (snap.initialMergeCompleted) {
            syncNow()
        } else {
            evaluateFirstLoginSync()
        }
    }

    private fun observeWebSocket() {
        scope.launch {
            client.wsConnected.collect { connected ->
                _account.update { it.copy(wsConnected = connected) }
            }
        }
        scope.launch {
            client.wsEvents.collect { evt ->
                when (evt.event) {
                    "sync_needed" -> scheduleRemotePull()
                    "share_received" -> refreshShares(showIncomingToast = true)
                    "share_revoked" -> {
                        evt.data.strOrNull("share_id")?.let(shareHandoff.timeline::removeRevokedIncoming)
                        refreshShares(showIncomingToast = false)
                    }
                    "share_reacted" -> refreshShares(showIncomingToast = false)
                    "share_conversations_changed" -> shareHandoff.timeline.refresh()
                    "handoff_updated" -> refreshHandoff()
                    "sources_updated" -> refreshSources(autoReloadActive = true)
                    "session_revoked" -> {
                        val reason = evt.data.strOrNull("reason") ?: "当前设备会话已被下线"
                        handleAuthExpired(reason)
                    }
                }
            }
        }
    }

    private fun observeActiveSourceSetting() {
        scope.launch {
            musicRepository.settingsStore.settings.collect {
                val activeCloudId = syncAdapter.activeCloudSourceId()
                _sources.update { list -> list.map { it.copy(active = it.id == activeCloudId) } }
            }
        }
    }

    private fun observeLocalLibraryChanges() {
        scope.launch {
            merge(
                musicRepository.db.playlistDao().observePlaylists().drop(1),
                musicRepository.db.playlistDao().observeTracks(PlaylistIds.LOVE).drop(1),
            ).collect {
                val snap = sessionStore.session.value
                if (!snap.isLoggedIn || !snap.initialMergeCompleted || syncAdapter.isApplyingRemote) return@collect
                localPushJob?.cancel()
                localPushJob = scope.launch {
                    delay(1_800L)
                    if (!syncAdapter.isApplyingRemote && sessionStore.session.value.initialMergeCompleted) {
                        runIncrementalSync()
                    }
                }
            }
        }
    }

    private fun observePlaybackForHandoff() {
        scope.launch {
            playerController.state.collect { st ->
                val snap = sessionStore.session.value
                if (!snap.isLoggedIn) return@collect
                val track = st.currentTrack ?: return@collect
                if (track.id.isBlank() || track.source == MusicSources.LOCAL || st.isResolvingUrl) return@collect
                val nowElapsed = SystemClock.elapsedRealtime()
                val stateChanged = track.id != lastHandoffTrackId || st.isPlaying != lastHandoffPlaying
                val intervalDue = st.isPlaying && (nowElapsed - lastHandoffPushElapsedMs >= HANDOFF_INTERVAL_MS)
                if (!stateChanged && !intervalDue) return@collect
                lastHandoffTrackId = track.id
                lastHandoffPlaying = st.isPlaying
                lastHandoffPushElapsedMs = nowElapsed
                val deviceId = sessionStore.getOrCreateDeviceId()
                runCatching {
                    client.putHandoffState(
                        deviceId = deviceId,
                        deviceName = currentAndroidDeviceName(),
                        track = track,
                        positionMs = st.positionMs,
                        durationMs = st.durationMs,
                        isPlaying = st.isPlaying,
                        queuePreview = st.queue,
                    )
                }
            }
        }
    }

    // ---- Auth & Profile ----

    fun login(
        serverUrl: String,
        username: String,
        password: String,
        onResult: (Boolean, String?) -> Unit = { _, _ -> },
    ) {
        val normalized = normalizeCloudServerUrl(serverUrl)
        scope.launch {
            _account.update { it.copy(serverUrl = normalized, busy = true, error = null) }
            try {
                val deviceId = sessionStore.getOrCreateDeviceId()
                val auth = client.login(normalized, username, password, deviceId, currentAndroidDeviceName())
                sessionStore.saveAuth(normalized, auth.accessToken, auth.refreshToken, auth.user)
                _account.update {
                    it.copy(
                        serverUrl = normalized,
                        loggedIn = true,
                        busy = false,
                        error = null,
                        user = auth.user,
                        syncStatus = "syncing",
                    )
                }
                client.connectWebSocket()
                emitToast("欢迎回来，${auth.user.nickname}")
                withContext(Dispatchers.Main) { onResult(true, null) }
                evaluateFirstLoginSync()
                refreshSources(autoReloadActive = true)
                refreshGroups()
                refreshShares(showIncomingToast = false)
                refreshSessions()
                refreshHandoff()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                val msg = e.message ?: "登录失败"
                _account.update { it.copy(busy = false, error = msg) }
                withContext(Dispatchers.Main) { onResult(false, msg) }
            }
        }
    }

    fun logout() {
        scope.launch {
            _account.update { it.copy(busy = true) }
            client.logout()
            clearLocalCloudSession(error = null)
            emitToast("已退出云端账号")
        }
    }

    fun updateNickname(nickname: String) {
        val trimmed = nickname.trim()
        if (trimmed.isBlank()) return
        scope.launch {
            _account.update { it.copy(busy = true, error = null) }
            runCatching { client.updateNickname(trimmed) }
                .onSuccess { user ->
                    sessionStore.updateUser(user)
                    _account.update { it.copy(busy = false, user = user) }
                    emitToast("昵称已更新")
                }
                .onFailure { e ->
                    val msg = e.message ?: "修改昵称失败"
                    _account.update { it.copy(busy = false, error = msg) }
                    emitToast(msg)
                }
        }
    }

    fun changePassword(
        oldPwd: String,
        newPwd: String,
        revokeOthers: Boolean,
        onResult: (Boolean, String?) -> Unit = { _, _ -> },
    ) {
        scope.launch {
            _account.update { it.copy(busy = true, error = null) }
            try {
                client.changePassword(oldPwd, newPwd, revokeOthers)
                _account.update { it.copy(busy = false) }
                if (revokeOthers) refreshSessions()
                emitToast("密码已修改")
                withContext(Dispatchers.Main) { onResult(true, null) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                val msg = e.message ?: "修改密码失败"
                _account.update { it.copy(busy = false, error = msg) }
                withContext(Dispatchers.Main) { onResult(false, msg) }
            }
        }
    }

    fun uploadAvatar(uri: Uri) {
        scope.launch {
            _account.update { it.copy(busy = true, error = null) }
            try {
                val base64Png = encodeAvatarUriToBase64Png(context, uri)
                val updated = client.uploadAvatar(base64Png)
                sessionStore.updateUser(updated)
                _account.update { it.copy(busy = false, user = updated) }
                emitToast("头像已更新")
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                val msg = e.message ?: "上传头像失败"
                _account.update { it.copy(busy = false, error = msg) }
                emitToast(msg)
            }
        }
    }

    fun refreshSessions() {
        launchAuthed("refreshSessions") {
            _sessions.value = client.getSessions()
        }
    }

    fun revokeSession(sessionId: String) {
        launchAuthed("revokeSession") {
            client.revokeSession(sessionId)
            _sessions.update { list -> list.filterNot { it.id == sessionId } }
            emitToast("已下线该设备")
        }
    }

    // ---- Sync ----

    fun resolveMerge(strategy: String) {
        scope.launch {
            syncMutex.withLock {
                if (!sessionStore.session.value.isLoggedIn) return@withLock
                _account.update { it.copy(busy = true, syncStatus = "syncing", error = null) }
                try {
                    val (localItems, _) = syncAdapter.buildFullPushItems()
                    val mergeRes = client.syncMerge(strategy, localItems)
                    val remoteItems = if (mergeRes.items.isNotEmpty() || strategy == "local_wins") {
                        mergeRes.items
                    } else {
                        client.syncPull(since = 0L).items
                    }
                    syncAdapter.applyRemoteItems(remoteItems, replaceLocal = strategy == "cloud_wins")
                    val postSnap = syncAdapter.buildLocalSnapshot()
                    val now = System.currentTimeMillis()
                    sessionStore.saveSyncState(mergeRes.cursor, now, postSnap.hashMap, mergeCompleted = true)
                    _account.update {
                        it.copy(
                            busy = false,
                            syncStatus = "synced",
                            lastSyncedAt = now,
                            mergePromptPending = false,
                            localMergeCount = 0,
                        )
                    }
                    emitToast("云端数据合并完成")
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    val msg = e.message ?: "合并失败"
                    _account.update { it.copy(busy = false, syncStatus = "error", error = msg) }
                    emitToast(msg)
                }
            }
        }
    }

    fun syncNow() {
        scope.launch { runIncrementalSync(showToastOnDone = false) }
    }

    private suspend fun evaluateFirstLoginSync() {
        syncMutex.withLock {
            if (!sessionStore.session.value.isLoggedIn) return
            _account.update { it.copy(syncStatus = "syncing") }
            try {
                val remote = client.syncPull(since = 0L)
                val localCount = syncAdapter.countLocalMergeableItems()
                val remoteHasContent = remote.items.any { !it.deleted }
                when {
                    localCount > 0 && remoteHasContent -> {
                        _account.update {
                            it.copy(
                                syncStatus = "idle",
                                mergePromptPending = true,
                                localMergeCount = localCount,
                            )
                        }
                    }

                    remoteHasContent -> {
                        syncAdapter.applyRemoteItems(remote.items, replaceLocal = false)
                        val snap = syncAdapter.buildLocalSnapshot()
                        val now = System.currentTimeMillis()
                        sessionStore.saveSyncState(remote.cursor, now, snap.hashMap, mergeCompleted = true)
                        _account.update { it.copy(syncStatus = "synced", lastSyncedAt = now, mergePromptPending = false) }
                    }

                    else -> {
                        val (localItems, snap) = syncAdapter.buildFullPushItems()
                        val pushedCursor = if (localItems.isNotEmpty()) {
                            client.syncPush(localItems).cursor
                        } else {
                            remote.cursor
                        }
                        val now = System.currentTimeMillis()
                        sessionStore.saveSyncState(pushedCursor, now, snap.hashMap, mergeCompleted = true)
                        _account.update { it.copy(syncStatus = "synced", lastSyncedAt = now, mergePromptPending = false) }
                    }
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                AppLogger.warn("CloudSync", "First sync check failed: ${e.message}")
                _account.update { it.copy(syncStatus = "error", error = e.message) }
            }
        }
    }

    private fun scheduleRemotePull() {
        remotePullJob?.cancel()
        remotePullJob = scope.launch {
            delay(500L)
            runIncrementalSync()
        }
    }

    private suspend fun runIncrementalSync(showToastOnDone: Boolean = false) {
        syncMutex.withLock {
            val snap = sessionStore.session.value
            if (!snap.isLoggedIn || !snap.initialMergeCompleted) return
            _account.update { it.copy(syncStatus = "syncing") }
            try {
                val (diffItems, outgoingSnapshot) = syncAdapter.buildIncrementalDiff(snap.snapshotHashes)
                val pushedCursors = if (diffItems.isEmpty()) emptySet() else {
                    client.syncPush(diffItems).items.mapTo(mutableSetOf()) { it.cursor }
                }
                // The push cursor can include writes we have never received. Only a pull can advance it.
                val pull = client.syncPull(snap.syncCursor)
                val remote = pull.items.filterNot { it.cursor in pushedCursors }
                val baseline = syncAdapter.applyIncrementalPull(remote, outgoingSnapshot.hashMap)
                val now = System.currentTimeMillis()
                sessionStore.saveSyncState(pull.cursor, now, baseline, mergeCompleted = true)
                _account.update { it.copy(syncStatus = "synced", lastSyncedAt = now, error = null) }
                if (showToastOnDone) emitToast("云端同步完成")
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                AppLogger.warn("CloudSync", "Incremental sync failed: ${e.message}")
                _account.update { it.copy(syncStatus = "error", error = e.message) }
            }
        }
    }

    // ---- Cloud Sources ----

    fun refreshSources(autoReloadActive: Boolean = false) {
        launchAuthed("refreshSources") {
            val activeId = syncAdapter.activeCloudSourceId()
            val list = client.getSources(activeId)
            _sources.value = list
            if (autoReloadActive && activeId != null) {
                val remoteActive = list.firstOrNull { it.id == activeId }
                val installedHash = syncAdapter.installedCloudSourceHash(activeId)
                if (remoteActive != null && remoteActive.scriptHash.isNotBlank() && remoteActive.scriptHash != installedHash) {
                    activateSource(activeId)
                }
            }
        }
    }

    fun activateSource(sourceId: String) {
        scope.launch {
            if (!sessionStore.session.value.isLoggedIn) return@launch
            _sources.update { list -> list.map { if (it.id == sourceId) it.copy(downloading = true) else it } }
            try {
                val script = client.getSourceScript(sourceId)
                syncAdapter.installAndActivateCloudSource(script)
                _sources.update { list ->
                    list.map { it.copy(active = it.id == sourceId, downloading = false) }
                }
                emitToast("已启用云端音源「${script.name}」")
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _sources.update { list -> list.map { if (it.id == sourceId) it.copy(downloading = false) else it } }
                emitToast("切换云端音源失败：${e.message}")
            }
        }
    }

    // ---- Groups, Shares & Playback Handoff (delegated) ----

    fun refreshGroups() = shareHandoff.refreshGroups()
    fun refreshShares(showIncomingToast: Boolean = false) = shareHandoff.refreshShares(showIncomingToast)
    internal fun openShareConversations(around: String? = null) = shareHandoff.timeline.openDirectory(around)
    internal fun openShareTimeline(conversation: CloudShareConversationKey? = null) =
        shareHandoff.timeline.open(conversation = conversation)
    internal fun closeShareTimeline() = shareHandoff.timeline.closeTimeline()
    internal fun closeShareConversations() = shareHandoff.timeline.clear()
    internal fun loadOlderShareTimeline() = shareHandoff.timeline.loadOlder()
    internal fun retryShareTimeline() = shareHandoff.timeline.retry()
    fun sendShare(
        target: CloudShareTarget,
        message: String,
        playlistMode: String,
        groupIds: List<String>,
        userIds: List<String>,
        onResult: (Boolean, String?) -> Unit = { _, _ -> },
    ) = shareHandoff.sendShare(target, message, playlistMode, groupIds, userIds, onResult)
    fun markShareRead(deliveryId: String) = shareHandoff.markShareRead(deliveryId)
    fun toggleShareReact(deliveryId: String, reacted: Boolean) = shareHandoff.toggleShareReact(deliveryId, reacted)
    fun dismissInboxShare(deliveryId: String) = shareHandoff.dismissInboxShare(deliveryId)
    fun revokeSentShare(shareId: String) = shareHandoff.revokeSentShare(shareId)
    fun playSharedTrack(item: CloudInboxShare) = shareHandoff.playSharedTrack(item)
    fun saveSharedPlaylist(item: CloudInboxShare) = shareHandoff.saveSharedPlaylist(item)
    fun dismissIncomingToast() = shareHandoff.dismissIncomingToast()
    fun refreshHandoff() = shareHandoff.refreshHandoff()
    fun resumeHandoff() = shareHandoff.resumeHandoff()
    fun dismissHandoff() = shareHandoff.dismissHandoff()

    // ---- Helpers ----

    private fun handleAuthExpired(reason: String) {
        scope.launch {
            clearLocalCloudSession(error = reason)
            emitToast(reason)
        }
    }

    private suspend fun clearLocalCloudSession(error: String?) {
        localPushJob?.cancel()
        remotePullJob?.cancel()
        client.disconnectWebSocket()
        sessionStore.clearAuth()
        val preservedUrl = sessionStore.session.value.serverUrl
        _account.value = CloudAccountUiState(serverUrl = preservedUrl, error = error)
        _sessions.value = emptyList()
        _sources.value = emptyList()
        shareHandoff.clear()
    }

    private fun launchAuthed(tag: String, block: suspend () -> Unit) {
        if (!sessionStore.session.value.isLoggedIn) return
        launchSafe(tag, block)
    }

    private fun launchSafe(tag: String, block: suspend () -> Unit) {
        scope.launch {
            try {
                block()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                AppLogger.warn("CloudRepo", "$tag failed: ${e.message}")
            }
        }
    }

    private fun emitToast(msg: String) {
        if (msg.isNotBlank()) _toastMessages.tryEmit(msg)
    }

    private companion object {
        const val HANDOFF_INTERVAL_MS = 12_000L
    }
}
