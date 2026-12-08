package cn.toside.music.liquid.cloud

import cn.toside.music.liquid.data.MusicRepository
import cn.toside.music.liquid.engine.AppLogger
import cn.toside.music.liquid.player.PlayerController
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

internal class CloudShareHandoffDelegate(
    private val scope: CoroutineScope,
    private val sessionStore: CloudSessionStore,
    private val client: IrisonicCloudClient,
    private val musicRepository: MusicRepository,
    private val playerController: PlayerController,
    private val emitToast: (String) -> Unit,
) {
    private val _groups = MutableStateFlow<List<CloudGroup>>(emptyList())
    val groups: StateFlow<List<CloudGroup>> = _groups.asStateFlow()

    private val _inboxShares = MutableStateFlow<List<CloudInboxShare>>(emptyList())
    val inboxShares: StateFlow<List<CloudInboxShare>> = _inboxShares.asStateFlow()

    private val _sentShares = MutableStateFlow<List<CloudSentShare>>(emptyList())
    val sentShares: StateFlow<List<CloudSentShare>> = _sentShares.asStateFlow()

    private val _unreadShares = MutableStateFlow(0)
    val unreadShares: StateFlow<Int> = _unreadShares.asStateFlow()
    private val shareRefreshMutex = Mutex()
    val timeline = CloudShareTimeline(scope, client, { sessionStore.session.value.isLoggedIn }) {
        _unreadShares.value = it
    }

    private val handoffLock = Any()
    private var handoffShownThisProcess = false
    private var handoffSessionGeneration = 0L
    private val _handoff = MutableStateFlow<CloudHandoffState?>(null)
    val handoff: StateFlow<CloudHandoffState?> = _handoff.asStateFlow()

    private val _incomingShareToast = MutableStateFlow<CloudInboxShare?>(null)
    val incomingShareToast: StateFlow<CloudInboxShare?> = _incomingShareToast.asStateFlow()

    private val _shareSending = MutableStateFlow(false)
    val shareSending: StateFlow<Boolean> = _shareSending.asStateFlow()

    private var handoffSeekJob: Job? = null
    private var lastToastedDeliveryId: String? = null

    fun clear() {
        synchronized(handoffLock) {
            handoffSessionGeneration++
            _handoff.value = null
            handoffSeekJob?.cancel()
            handoffSeekJob = null
        }
        timeline.clear()
        lastToastedDeliveryId = null
        _groups.value = emptyList()
        _inboxShares.value = emptyList()
        _sentShares.value = emptyList()
        _unreadShares.value = 0
        _incomingShareToast.value = null
    }

    fun refreshGroups() = launchAuthed("refreshGroups") {
        _groups.value = client.getGroups()
    }

    fun refreshShares(showIncomingToast: Boolean = false) {
        launchAuthed("refreshShares") { refreshShareSnapshots(showIncomingToast) }
    }

    private suspend fun refreshShareSnapshots(showIncomingToast: Boolean = false) = shareRefreshMutex.withLock {
        val session = sessionStore.session.value
        if (!session.isLoggedIn) return@withLock
        val page = client.getShareTimeline()
        val inbox = page.items.filterIsInstance<CloudShareTimelineItem.Incoming>().map { it.share }
        val sent = page.items.filterIsInstance<CloudShareTimelineItem.Outgoing>().map { it.share }
        val active = sessionStore.session.value
        if (!active.isLoggedIn || active.serverUrl != session.serverUrl || active.user?.id != session.user?.id) {
            return@withLock
        }
        _inboxShares.value = inbox
        _sentShares.value = sent
        if (timeline.directory.value.directory == null) _unreadShares.value = page.unreadCount
        timeline.refresh()
        if (showIncomingToast) {
            val newest = inbox.firstOrNull { it.readAt == null && it.deliveryId != lastToastedDeliveryId }
            if (newest != null) {
                lastToastedDeliveryId = newest.deliveryId
                _incomingShareToast.value = newest
            }
        }
    }

    fun sendShare(
        target: CloudShareTarget,
        message: String,
        playlistMode: String,
        groupIds: List<String>,
        userIds: List<String>,
        onResult: (Boolean, String?) -> Unit = { _, _ -> },
    ) {
        scope.launch {
            _shareSending.value = true
            try {
                val (shareType, title, payload) = when (target) {
                    is CloudShareTarget.Track -> Triple(
                        "track",
                        target.track.name,
                        buildJsonObject { put("track", target.track.toCloudTrackJson()) },
                    )
                    is CloudShareTarget.Playlist -> Triple(
                        "playlist",
                        target.title,
                        buildJsonObject {
                            put("name", target.title)
                            target.playlistId?.let { put("playlist_id", it) }
                            put("tracks", JsonArray(target.tracks.map { it.toCloudTrackJson() }))
                        },
                    )
                }
                client.sendShare(shareType, title, message.trim(), playlistMode, payload, groupIds, userIds)
                _shareSending.value = false
                emitToast("分享已送达")
                refreshShares(showIncomingToast = false)
                withContext(Dispatchers.Main) { onResult(true, null) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _shareSending.value = false
                val msg = e.message ?: "发送分享失败"
                emitToast(msg)
                withContext(Dispatchers.Main) { onResult(false, msg) }
            }
        }
    }

    fun markShareRead(deliveryId: String) {
        val now = System.currentTimeMillis()
        _inboxShares.update { list ->
            list.map { if (it.deliveryId == deliveryId && it.readAt == null) it.copy(readAt = now) else it }
        }
        launchAuthed("markShareRead") {
            client.markShareRead(deliveryId)
            timeline.updateIncoming(deliveryId) { it.copy(readAt = now) }
            refreshShareSnapshots()
        }
    }

    fun toggleShareReact(deliveryId: String, reacted: Boolean) {
        val ts = if (reacted) System.currentTimeMillis() else null
        _inboxShares.update { list ->
            list.map { if (it.deliveryId == deliveryId) it.copy(reactedAt = ts) else it }
        }
        launchAuthed("toggleShareReact") {
            client.reactShare(deliveryId, reacted)
            timeline.updateIncoming(deliveryId) { it.copy(reactedAt = ts) }
            refreshShareSnapshots()
        }
    }

    fun dismissInboxShare(deliveryId: String) {
        _inboxShares.update { list -> list.filterNot { it.deliveryId == deliveryId } }
        launchAuthed("dismissInboxShare") {
            client.dismissInboxShare(deliveryId)
            timeline.updateIncoming(deliveryId) { null }
            refreshShareSnapshots()
        }
    }

    fun revokeSentShare(shareId: String) = launchAuthed("revokeSentShare") {
        client.revokeSentShare(shareId)
        val now = System.currentTimeMillis()
        _sentShares.update { list ->
            list.map { if (it.id == shareId) it.copy(revokedAt = now) else it }
        }
        timeline.markRevoked(shareId, now)
        emitToast("已撤回该分享")
        refreshShareSnapshots()
    }

    fun playSharedTrack(item: CloudInboxShare) {
        if (item.readAt == null && item.deliveryId.isNotBlank()) markShareRead(item.deliveryId)
        scope.launch(Dispatchers.Main) {
            when {
                item.tracksPreview.size > 1 -> playerController.playList(
                    tracks = item.tracksPreview,
                    startIndex = 0,
                    sourceName = item.title.ifBlank { "好友分享" },
                    recordAudition = true,
                )
                item.trackPreview != null -> playerController.playSingleTrack(
                    track = item.trackPreview,
                    sourceName = "好友分享",
                )
                else -> emitToast("该分享没有可播放的曲目")
            }
        }
    }

    fun saveSharedPlaylist(item: CloudInboxShare) {
        if (item.readAt == null && item.deliveryId.isNotBlank()) markShareRead(item.deliveryId)
        val tracks = item.tracksPreview.ifEmpty { listOfNotNull(item.trackPreview) }
        if (tracks.isEmpty()) {
            emitToast("该分享暂无曲目可转存")
            return
        }
        scope.launch {
            val name = item.title.ifBlank { "${item.sender.nickname} 的分享" }
            musicRepository.createPlaylist(name = name, tracks = tracks)
            emitToast("已转存歌单《$name》（${tracks.size} 首）")
        }
    }

    fun dismissIncomingToast() {
        _incomingShareToast.value = null
    }

    fun refreshHandoff() {
        val (generation, session) = synchronized(handoffLock) {
            if (handoffShownThisProcess) return
            handoffSessionGeneration to sessionStore.session.value
        }
        if (!session.isLoggedIn) return
        launchAuthed("refreshHandoff") {
            val deviceId = sessionStore.getOrCreateDeviceId()
            val canFetch = synchronized(handoffLock) { canShowHandoff(generation, session) }
            if (!canFetch) return@launchAuthed
            val latest = client.getLatestHandoff(excludeDeviceId = deviceId) ?: return@launchAuthed
            val remoteDeviceId = latest.deviceId.trim()
            if (remoteDeviceId.isEmpty() || remoteDeviceId == deviceId || latest.track.id.isBlank()) {
                return@launchAuthed
            }
            synchronized(handoffLock) {
                if (!canShowHandoff(generation, session)) return@launchAuthed
                handoffShownThisProcess = true
                _handoff.value = latest
            }
        }
    }

    // Call with handoffLock held. Token rotation does not change the session's identity.
    private fun canShowHandoff(generation: Long, session: CloudSessionSnapshot): Boolean {
        val active = sessionStore.session.value
        return !handoffShownThisProcess && generation == handoffSessionGeneration && active.isLoggedIn &&
            active.serverUrl == session.serverUrl && active.user?.id == session.user?.id
    }

    fun resumeHandoff() {
        synchronized(handoffLock) {
            val state = _handoff.value ?: return
            _handoff.value = null
            if (!sessionStore.session.value.isLoggedIn) return
            handoffSeekJob = scope.launch(Dispatchers.Main) { playHandoff(state) }
        }
    }

    private suspend fun playHandoff(state: CloudHandoffState) {
        val queue = if (state.queuePreview.any { it.id == state.track.id }) {
            state.queuePreview
        } else {
            listOf(state.track) + state.queuePreview.filterNot { it.id == state.track.id }
        }
        val startIndex = queue.indexOfFirst { it.id == state.track.id }.coerceAtLeast(0)
        playerController.playList(
            tracks = queue,
            startIndex = startIndex,
            sourceName = "接力自 ${state.deviceName}",
            recordAudition = true,
        )
        if (state.positionMs <= 1_000L) return
        val ready = withTimeoutOrNull(10_000L) {
            playerController.state.first { cur ->
                cur.currentTrack?.id == state.track.id && !cur.isResolvingUrl && !cur.isBuffering
            }
        }
        if (ready != null) playerController.seekTo(state.positionMs)
    }

    fun dismissHandoff() {
        synchronized(handoffLock) { _handoff.value = null }
    }

    private fun launchAuthed(tag: String, block: suspend () -> Unit) {
        if (!sessionStore.session.value.isLoggedIn) return
        scope.launch {
            try {
                block()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                AppLogger.warn("CloudShare", "$tag failed: ${e.message}")
            }
        }
    }
}
