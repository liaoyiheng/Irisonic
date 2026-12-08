package cn.toside.music.liquid.cloud

import android.os.SystemClock
import cn.toside.music.liquid.engine.AppLogger
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonObject

internal sealed interface CloudShareTimelineItem {
    val shareId: String
    val createdAt: Long

    data class Incoming(val share: CloudInboxShare) : CloudShareTimelineItem {
        override val shareId get() = share.shareId
        override val createdAt get() = share.createdAt
    }

    data class Outgoing(val share: CloudSentShare, val revokeDeadline: Long? = null) : CloudShareTimelineItem {
        override val shareId get() = share.id
        override val createdAt get() = share.createdAt
    }
}

internal val CloudShareOrder = compareByDescending<CloudShareTimelineItem> { it.createdAt }
    .thenByDescending { it.shareId }

internal data class CloudShareConversationKey(val kind: String, val id: String)

internal data class CloudShareConversation(
    val key: CloudShareConversationKey,
    val name: String,
    val avatarUrl: String?,
    val unreadCount: Int,
    val latestShareId: String?,
    val latestText: String?,
    val latestAt: Long?,
)

internal data class CloudShareDirectory(val items: List<CloudShareConversation>, val unreadCount: Int)
internal data class CloudShareDirectoryState(
    val directory: CloudShareDirectory? = null,
    val legacy: Boolean = false,
    val loading: Boolean = false,
    val error: String? = null,
)

internal fun parseCloudShareDirectory(obj: JsonObject) = CloudShareDirectory(
    items = extractJsonArray(obj, "items").map { item ->
        val kind = item.str("kind")
        require(kind == "user" || kind == "group")
        val latest = item["latest"] as? JsonObject
        CloudShareConversation(
            CloudShareConversationKey(kind, requireNotNull(item.strOrNull("id"))),
            item.str("name"), item.strOrNull("avatar_url"), item.longVal("unread_count").toInt(),
            latest?.strOrNull("share_id"), latest?.strOrNull("message")?.takeIf { it.isNotBlank() }
                ?: latest?.strOrNull("title"), latest?.longOrNull("created_at"),
        )
    },
    unreadCount = obj.longVal("unread_count").toInt(),
)

internal data class CloudShareTimelinePage(
    val items: List<CloudShareTimelineItem>,
    val nextCursor: String?,
    val unreadCount: Int,
    val hasNewer: Boolean = false,
    val serverTime: Long? = null,
)

internal fun parseCloudShareTimelinePage(obj: JsonObject, serverUrl: String) = CloudShareTimelinePage(
    items = extractJsonArray(obj, "items").map { item ->
        val shareId = requireNotNull(item.strOrNull("share_id"))
        when (item.str("direction")) {
            "incoming" -> CloudShareTimelineItem.Incoming(parseCloudInboxShare(item, serverUrl))
            "outgoing" -> CloudShareTimelineItem.Outgoing(
                parseCloudSentShare(item, serverUrl).copy(id = shareId), item.longOrNull("revoke_deadline"),
            )
            else -> error("未知的分享方向")
        }
    },
    nextCursor = obj.strOrNull("next_cursor"),
    unreadCount = obj.longVal("unread_count").toInt(),
    hasNewer = obj.boolVal("has_newer"),
    serverTime = obj.longOrNull("server_time"),
)

internal data class CloudShareTimelineState(
    val items: List<CloudShareTimelineItem> = emptyList(),
    val nextCursor: String? = null,
    val unreadCount: Int = 0,
    val loading: Boolean = false,
    val error: String? = null,
    val requestedAnchor: String? = null,
    val positionRequest: Int = 0,
    val conversation: CloudShareConversationKey? = null,
    val opened: Boolean = false,
    val hasNewer: Boolean = false,
    val serverClockOffset: Long? = null,
)

internal class CloudShareTimeline(
    private val scope: CoroutineScope,
    private val client: IrisonicCloudClient,
    private val isLoggedIn: () -> Boolean,
    private val onUnreadCount: (Int) -> Unit,
) {
    private val mutableState = MutableStateFlow(CloudShareTimelineState())
    val state = mutableState.asStateFlow()
    // All request and pagination state is changed on Main.
    private val mutableDirectory = MutableStateFlow(CloudShareDirectoryState())
    val directory = mutableDirectory.asStateFlow()
    private var request: Job? = null
    private var directoryRequest: Job? = null
    private var contentVersion = 0
    private var refreshPending = false
    private var directoryPending = false
    private var screenOpen = false

    fun openDirectory(around: String? = null) = onMain {
        screenOpen = true
        closeTimelineNow()
        directoryRequest?.cancel()
        directoryRequest = null
        directoryPending = false
        refreshDirectory(around)
    }

    fun open(conversation: CloudShareConversationKey? = null) = onMain {
        refreshPending = false
        load(before = null, around = null, conversation = conversation)
    }

    fun closeTimeline() = onMain { closeTimelineNow() }

    fun refresh() = onMain {
        if (!screenOpen) return@onMain
        refreshDirectory()
        val current = mutableState.value
        if (current.opened) {
            if (current.loading) refreshPending = true
            else if (current.error == null) load(null, null, current.conversation, refreshing = true)
        }
    }

    fun loadOlder() = onMain {
        val current = mutableState.value
        val cursor = current.nextCursor ?: return@onMain
        if (!current.loading) load(before = cursor, around = null, conversation = current.conversation)
    }

    fun retry() = onMain {
        val current = mutableState.value
        if (!current.loading) load(
            before = current.nextCursor,
            around = current.requestedAnchor.takeIf { current.nextCursor == null },
            conversation = current.conversation,
        )
    }

    fun clear() = onMain {
        screenOpen = false
        directoryRequest?.cancel()
        directoryRequest = null
        directoryPending = false
        mutableDirectory.value = CloudShareDirectoryState()
        closeTimelineNow()
    }

    private fun closeTimelineNow() {
        request?.cancel()
        refreshPending = false
        mutableState.value = CloudShareTimelineState()
    }

    private fun refreshDirectory(around: String? = null) {
        if (!isLoggedIn()) return
        if (directoryRequest?.isActive == true) {
            directoryPending = true
            return
        }
        mutableDirectory.value = mutableDirectory.value.copy(loading = true, error = null)
        directoryRequest = scope.launch(Dispatchers.Main) {
            try {
                val directory = client.getShareConversations()
                coroutineContext.ensureActive()
                if (around != null) openAnchor(around, directory)
                else if (directory == null && !mutableState.value.opened) load(null, null, null)
                mutableDirectory.value = CloudShareDirectoryState(directory, legacy = directory == null)
                if (directory != null) {
                    onUnreadCount(directory.unreadCount)
                    val selected = mutableState.value.conversation
                    if (selected != null && directory.items.none { it.key == selected }) closeTimelineNow()
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                coroutineContext.ensureActive()
                mutableDirectory.value = mutableDirectory.value.copy(loading = false, error = e.message ?: "加载会话失败")
            }
            directoryRequest = null
            if (directoryPending) {
                directoryPending = false
                refreshDirectory()
            }
        }
    }

    private suspend fun openAnchor(shareId: String, directory: CloudShareDirectory?) {
        val key = directory?.items?.firstOrNull { it.latestShareId == shareId }?.key ?: if (directory != null) {
            val item = try {
                client.getShareTimeline(around = shareId).items.firstOrNull { it.shareId == shareId }
            } catch (e: CloudApiException) {
                if (e.statusCode != 404) throw e
                null
            }
            (item as? CloudShareTimelineItem.Incoming)?.share?.let { share ->
                val key = if (share.targetType == "group") share.groupId?.let { CloudShareConversationKey("group", it) }
                    else CloudShareConversationKey("user", share.sender.id)
                key?.takeIf { candidate -> directory.items.any { it.key == candidate } }
            }
        } else null
        currentCoroutineContext().ensureActive()
        if (!mutableState.value.opened) load(null, shareId, key)
    }

    fun updateIncoming(deliveryId: String, transform: (CloudInboxShare) -> CloudInboxShare?) = onMain {
        changeItems { item ->
            if (item is CloudShareTimelineItem.Incoming && item.share.deliveryId == deliveryId) {
                transform(item.share)?.let { CloudShareTimelineItem.Incoming(it) }
            } else item
        }
    }

    fun removeRevokedIncoming(shareId: String) = onMain {
        changeItems { item ->
            item.takeUnless { it is CloudShareTimelineItem.Incoming && it.shareId == shareId }
        }
    }

    fun markRevoked(shareId: String, time: Long) = onMain {
        changeItems { item ->
            if (item is CloudShareTimelineItem.Outgoing && item.shareId == shareId) {
                item.copy(share = item.share.copy(revokedAt = time))
            } else item
        }
    }

    private fun changeItems(transform: (CloudShareTimelineItem) -> CloudShareTimelineItem?) {
        contentVersion++
        val current = mutableState.value
        mutableState.value = current.copy(items = current.items.mapNotNull(transform))
    }

    private fun load(
        before: String?, around: String?, conversation: CloudShareConversationKey?, refreshing: Boolean = false,
    ) {
        if (!isLoggedIn()) return
        request?.cancel()
        val current = mutableState.value
        val replacing = before == null && !refreshing
        mutableState.value = if (replacing) {
            CloudShareTimelineState(loading = true, requestedAnchor = around, positionRequest = current.positionRequest,
                conversation = conversation, opened = true)
        } else current.copy(loading = true, error = null)
        val version = contentVersion
        request = scope.launch(Dispatchers.Main) {
            try {
                val page = withContext(Dispatchers.IO) { client.getShareTimeline(before, around, conversation) }
                if (version != contentVersion) {
                    load(before, around, conversation, refreshing)
                    return@launch
                }
                val active = mutableState.value
                val loaded = if (refreshing) mergeLatest(active, page) else active.copy(
                    items = if (replacing) page.items else (active.items + page.items).distinctBy { it.shareId },
                    nextCursor = page.nextCursor,
                    hasNewer = if (replacing) page.hasNewer else active.hasNewer,
                    positionRequest = active.positionRequest + if (replacing) 1 else 0,
                )
                mutableState.value = loaded.copy(
                    loading = false, unreadCount = page.unreadCount,
                    serverClockOffset = page.serverTime?.minus(SystemClock.elapsedRealtime()) ?: active.serverClockOffset,
                )
                if (conversation == null && mutableDirectory.value.legacy) onUnreadCount(page.unreadCount)
                if (refreshPending) {
                    refreshPending = false
                    load(null, null, conversation, refreshing = true)
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                coroutineContext.ensureActive()
                AppLogger.warn("CloudShare", "Share timeline request failed: ${e.message}")
                refreshPending = false
                mutableState.value = mutableState.value.copy(loading = false,
                    error = if (refreshing) null else e.message ?: "加载分享失败")
            }
        }
    }

    private fun mergeLatest(active: CloudShareTimelineState, page: CloudShareTimelinePage): CloudShareTimelineState {
        // A fresh page separated by an unloaded gap must not replace the reader's window.
        val freshIds = page.items.mapTo(hashSetOf()) { it.shareId }
        val oldest = page.items.lastOrNull()
        val older = active.items.filter { oldest != null && CloudShareOrder.compare(it, oldest) > 0 }
        val connected = active.items.isEmpty() || active.items.any { it.shareId in freshIds } ||
            page.nextCursor == null
        if (!connected) return active.copy(hasNewer = true)
        val keepOlder = page.nextCursor != null && older.isNotEmpty()
        return active.copy(items = if (keepOlder) page.items + older else page.items,
            nextCursor = if (keepOlder) active.nextCursor else page.nextCursor, hasNewer = false)
    }

    private fun onMain(block: () -> Unit) {
        scope.launch(Dispatchers.Main.immediate) { block() }
    }
}
