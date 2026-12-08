package cn.toside.music.liquid.cloud

import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.engine.AppLogger
import cn.toside.music.liquid.engine.HttpClientProvider
import cn.toside.music.liquid.engine.awaitBody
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
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.put
import okhttp3.CookieJar
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import java.net.URLEncoder
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong

class CloudApiException(val statusCode: Int, override val message: String) : RuntimeException(message)

class IrisonicCloudClient(
    private val sessionStore: CloudSessionStore,
    private val onAuthExpired: (String) -> Unit,
    private val onUserRefreshed: (CloudUser) -> Unit,
) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val refreshMutex = Mutex()
    private val wsLock = Any()
    private val wsGeneration = AtomicLong(0L)

    private val httpClient: OkHttpClient by lazy {
        HttpClientProvider.sdkOkHttpClient.newBuilder()
            .cookieJar(CookieJar.NO_COOKIES)
            .connectTimeout(8, TimeUnit.SECONDS)
            .readTimeout(20, TimeUnit.SECONDS)
            .writeTimeout(20, TimeUnit.SECONDS)
            .callTimeout(25, TimeUnit.SECONDS)
            .build()
    }

    private val wsClient: OkHttpClient by lazy {
        HttpClientProvider.sdkOkHttpClient.newBuilder()
            .cookieJar(CookieJar.NO_COOKIES)
            .connectTimeout(8, TimeUnit.SECONDS)
            .readTimeout(0, TimeUnit.MILLISECONDS)
            .writeTimeout(15, TimeUnit.SECONDS)
            .pingInterval(25, TimeUnit.SECONDS)
            .build()
    }

    private val _wsConnected = MutableStateFlow(false)
    val wsConnected: StateFlow<Boolean> = _wsConnected.asStateFlow()

    private val _wsEvents = MutableSharedFlow<CloudWsEvent>(extraBufferCapacity = 32)
    val wsEvents: SharedFlow<CloudWsEvent> = _wsEvents.asSharedFlow()

    @Volatile private var wsManualDisconnect = true
    @Volatile private var wsReconnectAttempt = 0
    private var activeSocket: WebSocket? = null
    private var wsReconnectJob: Job? = null

    private data class RawHttpResponse(val code: Int, val body: String)

    // ---- Auth & Profile ----

    suspend fun login(
        serverUrl: String,
        username: String,
        password: String,
        deviceId: String,
        deviceName: String,
    ): CloudAuthResult {
        val base = normalizeCloudServerUrl(serverUrl)
        val payload = buildJsonObject {
            put("username", username.trim())
            put("password", password)
            put("device_id", deviceId)
            put("device_name", deviceName)
            put("platform", "android")
        }
        val resp = executeRaw(base, "POST", "/api/v1/auth/login", payload.toString(), token = null)
        if (resp.code !in 200..299) throw CloudApiException(resp.code, extractError(resp))
        return parseCloudAuthResult(parseObject(resp.body), base)
    }

    suspend fun logout() {
        val snap = sessionStore.session.value
        if (snap.accessToken.isBlank()) return
        runCatching {
            val body = buildJsonObject {
                if (snap.refreshToken.isNotBlank()) put("refresh_token", snap.refreshToken)
            }.toString()
            executeRaw(snap.serverUrl, "POST", "/api/v1/auth/logout", body, snap.accessToken)
        }
    }

    suspend fun getMe(): CloudUser = requestUser("GET", "/api/v1/me")

    suspend fun updateNickname(nickname: String): CloudUser = requestUser(
        "PATCH", "/api/v1/me", buildJsonObject { put("nickname", nickname.trim()) },
    )

    suspend fun changePassword(oldPassword: String, newPassword: String, revokeOthers: Boolean) {
        val payload = buildJsonObject {
            put("old_password", oldPassword)
            put("new_password", newPassword)
            put("revoke_others", revokeOthers)
        }
        authedRequest("POST", "/api/v1/me/password", payload)
    }

    suspend fun uploadAvatar(base64Png: String): CloudUser = requestUser(
        "POST", "/api/v1/me/avatar", buildJsonObject { put("data_base64", base64Png) },
    )

    private suspend fun requestUser(method: String, path: String, body: JsonObject? = null): CloudUser {
        val response = authedJson(method, path, body).jsonObject
        return parseCloudUser(response.getValue("user").jsonObject, currentServerUrl())
    }

    suspend fun getSessions(): List<CloudSession> {
        val el = authedJson("GET", "/api/v1/me/sessions")
        return extractJsonArray(el, "sessions", "items").map(::parseCloudSession)
    }

    suspend fun revokeSession(sessionId: String) {
        authedRequest("DELETE", "/api/v1/me/sessions/${encodeSegment(sessionId)}")
    }

    // ---- Cloud Sources ----

    suspend fun getSources(activeCloudSourceId: String? = null): List<CloudSourceItem> {
        val el = authedJson("GET", "/api/v1/sources")
        return extractJsonArray(el, "sources", "items").map { parseCloudSourceItem(it, activeCloudSourceId) }
    }

    suspend fun getSourceScript(sourceId: String): CloudSourceScript {
        val obj = authedJson("GET", "/api/v1/sources/${encodeSegment(sourceId)}/script").jsonObject
        val scriptObj = (obj["source"] as? JsonObject) ?: obj
        return parseCloudSourceScript(scriptObj)
    }

    // ---- Sync ----

    suspend fun syncPull(since: Long): CloudSyncResponse {
        val obj = authedJson("GET", "/api/v1/sync/pull?since=$since").jsonObject
        return parseCloudSyncResponse(obj)
    }

    suspend fun syncPush(items: List<JsonObject>): CloudSyncResponse {
        val payload = buildJsonObject { put("mutations", JsonArray(items)) }
        val obj = authedJson("POST", "/api/v1/sync/push", payload).jsonObject
        return parseCloudSyncResponse(obj)
    }

    suspend fun syncMerge(strategy: String, items: List<JsonObject>): CloudSyncResponse {
        val payload = buildJsonObject {
            put("strategy", strategy)
            put("items", JsonArray(items))
        }
        val obj = authedJson("POST", "/api/v1/sync/merge", payload).jsonObject
        return parseCloudSyncResponse(obj)
    }

    // ---- Groups & Shares ----

    suspend fun getGroups(): List<CloudGroup> {
        val el = authedJson("GET", "/api/v1/groups")
        val serverUrl = currentServerUrl()
        return extractJsonArray(el, "groups", "items").map { parseCloudGroup(it, serverUrl) }
    }

    suspend fun sendShare(
        shareType: String,
        title: String,
        message: String,
        playlistMode: String,
        payloadObj: JsonObject,
        groupIds: List<String>,
        userIds: List<String>,
    ) {
        val body = buildJsonObject {
            put("share_type", shareType)
            put("title", title)
            put("message", message)
            put("playlist_mode", playlistMode)
            put("payload", payloadObj)
            put("target_group_ids", buildJsonArray { groupIds.distinct().forEach { add(JsonPrimitive(it)) } })
            put("target_user_ids", buildJsonArray { userIds.distinct().forEach { add(JsonPrimitive(it)) } })
        }
        authedRequest("POST", "/api/v1/shares", body)
    }

    suspend fun getInboxShares(): List<CloudInboxShare> {
        val el = authedJson("GET", "/api/v1/shares/inbox")
        val serverUrl = currentServerUrl()
        return extractJsonArray(el, "items", "shares", "deliveries").map { parseCloudInboxShare(it, serverUrl) }
    }

    suspend fun getSentShares(): List<CloudSentShare> {
        val el = authedJson("GET", "/api/v1/shares/sent")
        val serverUrl = currentServerUrl()
        return extractJsonArray(el, "items", "shares").map { parseCloudSentShare(it, serverUrl) }
    }

    internal suspend fun getShareConversations(): CloudShareDirectory? {
        val response = try {
            authedJson("GET", "/api/v1/shares/conversations").jsonObject
        } catch (e: CloudApiException) {
            if (e.statusCode == 404 || e.statusCode == 405) return null
            throw e
        }
        return parseCloudShareDirectory(response)
    }

    internal suspend fun getShareTimeline(
        before: String? = null,
        around: String? = null,
        conversation: CloudShareConversationKey? = null,
    ): CloudShareTimelinePage {
        require(before == null || around == null)
        val query = when {
            before != null -> "?before=${encodeSegment(before)}"
            around != null -> "?around=${encodeSegment(around)}"
            else -> ""
        }
        val root = if (conversation == null) "/api/v1/shares" else
            "/api/v1/shares/conversations/${conversation.kind}/${encodeSegment(conversation.id)}"
        val response = try {
            authedJson("GET", "$root/timeline$query").jsonObject
        } catch (e: CloudApiException) {
            if (conversation != null || (e.statusCode != 404 && e.statusCode != 405) ||
                (around != null && e.message == "分享不存在")) throw e
            val items = (getInboxShares().map { CloudShareTimelineItem.Incoming(it) } +
                getSentShares().map { CloudShareTimelineItem.Outgoing(it) })
            if (around != null && items.none { it.shareId == around }) throw e
            return CloudShareTimelinePage(
                items.sortedBy { (it as? CloudShareTimelineItem.Incoming)?.share?.readAt != null }
                    .distinctBy { it.shareId }.sortedWith(CloudShareOrder),
                null, items.count { it is CloudShareTimelineItem.Incoming && it.share.readAt == null },
            )
        }
        return parseCloudShareTimelinePage(response, currentServerUrl())
    }

    suspend fun markShareRead(deliveryId: String) {
        authedRequest("POST", "/api/v1/shares/deliveries/${encodeSegment(deliveryId)}/read", buildJsonObject {})
    }

    suspend fun reactShare(deliveryId: String, reacted: Boolean) {
        val body = buildJsonObject { put("reacted", reacted) }
        authedRequest("POST", "/api/v1/shares/deliveries/${encodeSegment(deliveryId)}/react", body)
    }

    suspend fun dismissInboxShare(deliveryId: String) {
        authedRequest("DELETE", "/api/v1/shares/deliveries/${encodeSegment(deliveryId)}")
    }

    suspend fun revokeSentShare(shareId: String) {
        authedRequest("DELETE", "/api/v1/shares/${encodeSegment(shareId)}")
    }

    // ---- Playback Handoff ----

    suspend fun putHandoffState(
        deviceId: String,
        deviceName: String,
        track: MusicInfo,
        positionMs: Long,
        durationMs: Long,
        isPlaying: Boolean,
        queuePreview: List<MusicInfo>,
    ) {
        val body = buildJsonObject {
            put("device_id", deviceId)
            put("device_name", deviceName)
            put("platform", "android")
            put("track", track.toCloudTrackJson())
            put("position_ms", positionMs.coerceAtLeast(0L))
            put("duration_ms", durationMs.coerceAtLeast(0L))
            put("is_playing", isPlaying)
            put("queue_preview", JsonArray(queuePreview.take(15).map { it.toCloudTrackJson() }))
        }
        authedRequest("PUT", "/api/v1/handoff/state", body)
    }

    suspend fun getLatestHandoff(excludeDeviceId: String): CloudHandoffState? {
        val path = "/api/v1/handoff/latest?exclude_device_id=${encodeSegment(excludeDeviceId)}"
        val resp = authedRequest("GET", path)
        if (resp.code == 204 || resp.body.isBlank() || resp.body.trim() == "null") return null
        val parsed = runCatching { cloudJson.parseToJsonElement(resp.body) }.getOrNull()
        val obj = parsed as? JsonObject ?: return null
        return parseCloudHandoffState(obj)
    }

    // ---- WebSocket ----

    fun connectWebSocket() {
        val snap = sessionStore.session.value
        if (!snap.isLoggedIn) return
        val gen = wsGeneration.incrementAndGet()
        synchronized(wsLock) {
            wsManualDisconnect = false
            wsReconnectAttempt = 0
            wsReconnectJob?.cancel()
            activeSocket?.close(1000, "reconnect")
            activeSocket = null
        }
        openWebSocket(gen)
    }

    fun disconnectWebSocket() {
        wsGeneration.incrementAndGet()
        synchronized(wsLock) {
            wsManualDisconnect = true
            wsReconnectJob?.cancel()
            wsReconnectJob = null
            activeSocket?.close(1000, "logout")
            activeSocket = null
        }
        _wsConnected.value = false
    }

    private fun openWebSocket(gen: Long) {
        if (wsManualDisconnect || gen != wsGeneration.get()) return
        val snap = sessionStore.session.value
        if (!snap.isLoggedIn) return
        val url = "${snap.serverUrl}/api/v1/ws?token=${encodeSegment(snap.accessToken)}"
        val req = Request.Builder().url(url).build()

        val socket = wsClient.newWebSocket(req, object : WebSocketListener() {
            override fun onOpen(webSocket: WebSocket, response: Response) {
                if (gen != wsGeneration.get()) {
                    webSocket.close(1000, "stale")
                    return
                }
                wsReconnectAttempt = 0
                _wsConnected.value = true
            }

            override fun onClosing(webSocket: WebSocket, code: Int, reason: String) {
                webSocket.close(code, null)
            }

            override fun onMessage(webSocket: WebSocket, text: String) {
                if (gen != wsGeneration.get()) return
                val event = parseCloudWsEvent(text) ?: return
                _wsEvents.tryEmit(event)
            }

            override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {
                handleWsDisconnected(gen, unauthorized = false)
            }

            override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                val unauthorized = response?.code == 401
                AppLogger.warn("CloudWS", "WS disconnected (code=${response?.code}): ${t.message}")
                handleWsDisconnected(gen, unauthorized = unauthorized)
            }
        })

        synchronized(wsLock) {
            if (gen == wsGeneration.get() && !wsManualDisconnect) {
                activeSocket = socket
            } else {
                socket.close(1000, "cancelled")
            }
        }
    }

    private fun handleWsDisconnected(gen: Long, unauthorized: Boolean) {
        if (gen != wsGeneration.get()) return
        _wsConnected.value = false
        synchronized(wsLock) {
            activeSocket = null
            if (wsManualDisconnect || !sessionStore.session.value.isLoggedIn) return
            val attempt = wsReconnectAttempt++
            val backoffMs = minOf(RECONNECT_BASE_MS shl attempt.coerceAtMost(4), RECONNECT_MAX_MS)
            wsReconnectJob?.cancel()
            wsReconnectJob = scope.launch {
                if (unauthorized) {
                    val tokenBefore = sessionStore.session.value.accessToken
                    val refreshed = refreshAccessTokenSingleFlight(tokenBefore)
                    if (!refreshed) return@launch
                } else {
                    delay(backoffMs)
                }
                if (gen == wsGeneration.get() && !wsManualDisconnect && sessionStore.session.value.isLoggedIn) {
                    openWebSocket(gen)
                }
            }
        }
    }

    // ---- Internal HTTP & Single-Flight Refresh ----

    private suspend fun authedJson(method: String, path: String, body: JsonObject? = null): JsonElement {
        val resp = authedRequest(method, path, body)
        if (resp.body.isBlank()) return JsonObject(emptyMap())
        return runCatching { cloudJson.parseToJsonElement(resp.body) }
            .getOrElse { throw CloudApiException(resp.code, "服务端返回 JSON 无效") }
    }

    private suspend fun authedRequest(
        method: String,
        path: String,
        body: JsonObject? = null,
        retryOn401: Boolean = true,
    ): RawHttpResponse {
        val snap = sessionStore.session.value
        val tokenUsed = snap.accessToken
        if (tokenUsed.isBlank()) throw CloudApiException(401, "请先登录云端账号")
        val rawBody = body?.toString()
        val resp = executeRaw(snap.serverUrl, method, path, rawBody, tokenUsed)
        if (resp.code == 401 && retryOn401 && snap.refreshToken.isNotBlank()) {
            val refreshed = refreshAccessTokenSingleFlight(tokenUsed)
            if (refreshed) {
                return authedRequest(method, path, body, retryOn401 = false)
            }
            throw CloudApiException(401, "登录已失效，请重新登录")
        }
        if (resp.code == 401) {
            val msg = extractError(resp)
            onAuthExpired(msg)
            throw CloudApiException(401, msg)
        }
        if (resp.code !in 200..299) {
            throw CloudApiException(resp.code, extractError(resp))
        }
        return resp
    }

    private suspend fun refreshAccessTokenSingleFlight(failedToken: String): Boolean {
        return refreshMutex.withLock {
            val current = sessionStore.session.value
            if (current.accessToken.isNotBlank() && current.accessToken != failedToken) {
                return@withLock true
            }
            if (current.refreshToken.isBlank()) {
                onAuthExpired("登录已失效，请重新登录")
                return@withLock false
            }
            try {
                val payload = buildJsonObject { put("refresh_token", current.refreshToken) }
                val resp = executeRaw(current.serverUrl, "POST", "/api/v1/auth/refresh", payload.toString(), token = null)
                if (resp.code !in 200..299) {
                    val msg = extractError(resp)
                    if (resp.code == 401 || resp.code == 403) {
                        onAuthExpired(msg)
                    }
                    return@withLock false
                }
                val result = parseCloudAuthResult(parseObject(resp.body), current.serverUrl)
                sessionStore.updateTokens(result.accessToken, result.refreshToken, result.user)
                onUserRefreshed(result.user)
                true
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                AppLogger.warn("CloudAuth", "Token refresh failed: ${e.message}")
                false
            }
        }
    }

    private suspend fun executeRaw(
        serverUrl: String,
        method: String,
        path: String,
        jsonBody: String?,
        token: String?,
    ): RawHttpResponse {
        val base = normalizeCloudServerUrl(serverUrl)
        val reqBuilder = Request.Builder().url("$base$path")
        if (!token.isNullOrBlank()) {
            reqBuilder.header("Authorization", "Bearer $token")
        }
        val body = jsonBody?.toRequestBody(JSON_MEDIA_TYPE)
            ?: if (method == "POST" || method == "PUT" || method == "PATCH") "".toRequestBody(JSON_MEDIA_TYPE) else null
        reqBuilder.method(method, body)
        return httpClient.newCall(reqBuilder.build()).awaitBody {
            RawHttpResponse(it.code, it.body?.string().orEmpty())
        }
    }

    private fun parseObject(raw: String): JsonObject =
        runCatching { cloudJson.parseToJsonElement(raw).jsonObject }
            .getOrElse { throw CloudApiException(500, "服务端返回格式异常") }

    private fun extractError(resp: RawHttpResponse): String {
        val fallback = "请求失败 (HTTP ${resp.code})"
        if (resp.body.isBlank()) return fallback
        val parsed = runCatching { cloudJson.parseToJsonElement(resp.body) as? JsonObject }.getOrNull()
        val msg = parsed?.let { obj ->
            obj.strOrNull("error") ?: obj.strOrNull("message") ?: obj.strOrNull("detail")
        }
        return msg ?: resp.body.trim().take(160).ifBlank { fallback }
    }

    private fun currentServerUrl(): String = sessionStore.session.value.serverUrl


    private fun encodeSegment(value: String): String =
        URLEncoder.encode(value, "UTF-8").replace("+", "%20")

    private companion object {
        val JSON_MEDIA_TYPE = "application/json; charset=utf-8".toMediaType()
        const val RECONNECT_BASE_MS = 2_000L
        const val RECONNECT_MAX_MS = 30_000L
    }
}
