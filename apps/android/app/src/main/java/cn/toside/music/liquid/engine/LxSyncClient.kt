package cn.toside.music.liquid.engine

import android.os.Build
import android.util.Base64
import cn.toside.music.liquid.crypto.CryptoUtils
import cn.toside.music.liquid.data.MusicRepository
import cn.toside.music.liquid.data.model.SyncState
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import java.net.URLEncoder
import java.nio.charset.StandardCharsets
import java.security.GeneralSecurityException
import java.util.concurrent.atomic.AtomicLong

/**
 * 洛雪 LX Sync v4 客户端协议实现：
 * 支持 /hello 协议校验、/id 服务器标识获取、/ah RSA+AES 握手认证、
 * 基于 WebSocket message2call@0.1.3 的服务端驱动下行同步 RPC（响应服务端快照与增量动作，
 * 不主动向服务端推送本地编辑）、31s 心跳看门狗与指数退避重连。
 */
class LxSyncClient(
    private val repository: MusicRepository,
) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val json = Json { ignoreUnknownKeys = true; isLenient = true; encodeDefaults = true }
    private val _state = MutableStateFlow(SyncState())
    val state: StateFlow<SyncState> = _state.asStateFlow()

    private val connectionGen = AtomicLong(0L)
    private val stateLock = Any()

    @Volatile private var manualDisconnect = false
    @Volatile private var activeBaseUrl: String = ""
    @Volatile private var activeAuthCode: String = ""
    @Volatile private var activeServerLabel: String = ""
    @Volatile private var reconnectAttempt = 0

    private var webSocket: WebSocket? = null
    private var connectJob: Job? = null
    private var watchdogJob: Job? = null
    private var reconnectJob: Job? = null
    private var frameChannel: Channel<String>? = null
    private var frameWorkerJob: Job? = null

    @Serializable
    private data class KeyInfo(val clientId: String, val key: String, val serverName: String = "")

    private class TerminalSyncAuthException(message: String) : IllegalStateException(message)

    private class HttpStatusException(val code: Int, val body: String) :
        RuntimeException(body.ifBlank { "HTTP $code" })

    companion object {
        private const val HELLO_MSG = "Hello~::^-^::~v4~"
        private const val ID_PREFIX = "OjppZDo6"
        private const val AUTH_MSG = "lx-music auth::"
        private const val HEARTBEAT_TIMEOUT_MS = 31_000L
        private const val RECONNECT_BASE_MS = 2_000L
        private const val RECONNECT_MAX_MS = 30_000L
        private const val CLOSE_NORMAL = 1000
        private const val CLOSE_PROTOCOL_FAILED = 4100
    }

    fun connect(serverUrlRaw: String, authCode: String = "") {
        val baseUrl = serverUrlRaw.trim().trimEnd('/')
        if (baseUrl.isBlank()) {
            _state.value = SyncState(statusText = "请先填写同步服务器地址")
            return
        }
        val gen = resetSession(manual = false)
        activeBaseUrl = baseUrl
        activeAuthCode = authCode.trim()
        reconnectAttempt = 0
        val job = scope.launch { startConnection(gen, baseUrl, activeAuthCode) }
        synchronized(stateLock) {
            if (gen == connectionGen.get() && !manualDisconnect) {
                connectJob = job
            } else {
                job.cancel()
            }
        }
    }

    fun disconnect() {
        resetSession(manual = true)
        _state.value = SyncState(connected = false, connecting = false, statusText = "已断开")
    }

    private fun resetSession(manual: Boolean): Long {
        val gen: Long
        val oldConnect: Job?
        val oldWatchdog: Job?
        val oldReconnect: Job?
        val oldChannel: Channel<String>?
        val oldWorker: Job?
        val oldSocket: WebSocket?
        synchronized(stateLock) {
            manualDisconnect = manual
            gen = connectionGen.incrementAndGet()
            oldConnect = connectJob; connectJob = null
            oldWatchdog = watchdogJob; watchdogJob = null
            oldReconnect = reconnectJob; reconnectJob = null
            oldChannel = frameChannel; frameChannel = null
            oldWorker = frameWorkerJob; frameWorkerJob = null
            oldSocket = webSocket; webSocket = null
        }
        oldConnect?.cancel()
        oldWatchdog?.cancel()
        oldReconnect?.cancel()
        oldChannel?.close()
        oldWorker?.cancel()
        oldSocket?.close(CLOSE_NORMAL, "Client disconnect")
        return gen
    }

    private suspend fun startConnection(gen: Long, baseUrl: String, authCode: String) {
        if (gen != connectionGen.get() || manualDisconnect) return
        _state.value = _state.value.copy(connected = false, connecting = true, statusText = "正在连接同步服务...")
        try {
            val helloResp = fetchEndpointOrThrowTerminal("$baseUrl/hello", "同步协议校验失败")
            if (helloResp != HELLO_MSG) throw TerminalSyncAuthException("服务端协议不匹配: $helloResp")
            val idResp = fetchEndpointOrThrowTerminal("$baseUrl/id", "无法获取同步服务 ID")
            if (!idResp.startsWith(ID_PREFIX)) throw TerminalSyncAuthException("无法获取同步服务 ID")
            val keyInfo = authenticate(baseUrl, authCode)
            if (gen != connectionGen.get() || manualDisconnect) return
            activeServerLabel = keyInfo.serverName.ifBlank { baseUrl }
            openWebSocket(gen, baseUrl, keyInfo)
        } catch (e: CancellationException) {
            throw e
        } catch (e: TerminalSyncAuthException) {
            if (gen != connectionGen.get() || manualDisconnect) return
            AppLogger.error("Sync", "LX Sync 认证/协议终态错误", e)
            _state.value = _state.value.copy(
                connected = false,
                connecting = false,
                statusText = "连接失败：${e.message}",
            )
        } catch (e: Throwable) {
            if (gen != connectionGen.get() || manualDisconnect) return
            AppLogger.error("Sync", "LX Sync 连接失败", e)
            _state.value = _state.value.copy(connected = false, connecting = false, statusText = "连接失败：${e.message}")
            if (reconnectAttempt > 0) scheduleReconnect(gen, "连接失败")
        }
    }

    private suspend fun fetchEndpointOrThrowTerminal(url: String, errorPrefix: String): String =
        withContext(Dispatchers.IO) {
            try {
                httpGetText(url)
            } catch (e: HttpStatusException) {
                if (e.code in 400..499) throw TerminalSyncAuthException("$errorPrefix (${e.code})")
                throw e
            }
        }

    private suspend fun authenticate(baseUrl: String, authCode: String): KeyInfo = withContext(Dispatchers.IO) {
        val deviceName = "${Build.MANUFACTURER} ${Build.MODEL}"
        val savedJson = repository.settingsStore.getSyncKeyInfoJson()?.takeIf { it.isNotBlank() }
        if (savedJson != null) {
            try {
                return@withContext authenticateWithSavedKey(baseUrl, savedJson, deviceName)
            } catch (e: TerminalSyncAuthException) {
                repository.settingsStore.saveSyncKeyInfoJson("")
                if (authCode.isBlank()) throw e
                AppLogger.warn("Sync", "已保存同步凭据失效，回退使用连接码重试认证")
            }
        }
        if (authCode.isBlank()) {
            throw TerminalSyncAuthException("首次连接请输入连接码")
        }
        authenticateWithAuthCode(baseUrl, authCode, deviceName)
    }

    private fun authenticateWithSavedKey(baseUrl: String, savedJson: String, deviceName: String): KeyInfo {
        val info = try {
            json.decodeFromString<KeyInfo>(savedJson)
        } catch (e: SerializationException) {
            throw TerminalSyncAuthException("已保存凭据格式无效，请重新输入连接码")
        } catch (e: IllegalArgumentException) {
            throw TerminalSyncAuthException("已保存凭据格式无效，请重新输入连接码")
        }
        val msg = try {
            CryptoUtils.aesEncryptUtf8(AUTH_MSG + deviceName, info.key)
        } catch (e: GeneralSecurityException) {
            throw TerminalSyncAuthException("已保存凭据无效，请重新输入连接码")
        } catch (e: IllegalArgumentException) {
            throw TerminalSyncAuthException("已保存凭据无效，请重新输入连接码")
        }
        val resp = try {
            httpGetText("$baseUrl/ah", mapOf("i" to info.clientId, "m" to msg))
        } catch (e: HttpStatusException) {
            if (e.code in 400..499) throw TerminalSyncAuthException("已保存凭据失效，请重新输入连接码")
            throw e
        }
        val plain = try {
            CryptoUtils.aesDecryptUtf8(resp, info.key)
        } catch (e: GeneralSecurityException) {
            throw TerminalSyncAuthException("已保存凭据失效，请重新输入连接码")
        } catch (e: IllegalArgumentException) {
            throw TerminalSyncAuthException("已保存凭据失效，请重新输入连接码")
        }
        if (plain != HELLO_MSG) {
            throw TerminalSyncAuthException("已保存凭据失效，请重新输入连接码")
        }
        return info
    }

    private suspend fun authenticateWithAuthCode(baseUrl: String, authCode: String, deviceName: String): KeyInfo {
        val md5Key = CryptoUtils.md5(authCode).substring(0, 16)
        val keyB64 = Base64.encodeToString(md5Key.toByteArray(StandardCharsets.UTF_8), Base64.NO_WRAP)
        val (pubKey, privKey) = CryptoUtils.generateRsaKeyPair()
        val plain = "$AUTH_MSG\n$pubKey\n$deviceName\nlx_music_mobile"
        val encrypted = CryptoUtils.aesEncryptUtf8(plain, keyB64)
        val resp = try {
            httpGetText("$baseUrl/ah", mapOf("m" to encrypted))
        } catch (e: HttpStatusException) {
            if (e.code in 400..499) throw TerminalSyncAuthException("连接码认证被拒绝 (${e.code})")
            throw e
        }
        val info = try {
            val decryptedB64 = CryptoUtils.rsaDecrypt(resp, privKey, "RSA/ECB/OAEPWithSHA1AndMGF1Padding")
            val jsonStr = String(Base64.decode(decryptedB64, Base64.DEFAULT), StandardCharsets.UTF_8)
            json.decodeFromString<KeyInfo>(jsonStr)
        } catch (e: GeneralSecurityException) {
            throw TerminalSyncAuthException("连接码错误或认证响应解密失败")
        } catch (e: IllegalArgumentException) {
            throw TerminalSyncAuthException("连接码错误或认证响应格式无效")
        } catch (e: SerializationException) {
            throw TerminalSyncAuthException("认证响应解析失败")
        }
        repository.settingsStore.saveSyncKeyInfoJson(json.encodeToString(info))
        return info
    }

    private fun openWebSocket(gen: Long, baseUrl: String, keyInfo: KeyInfo) {
        if (gen != connectionGen.get() || manualDisconnect) return
        val wsUrl = baseUrl
            .replaceFirst("https://", "wss://", ignoreCase = true)
            .replaceFirst("http://", "ws://", ignoreCase = true) +
            "/socket?i=${URLEncoder.encode(keyInfo.clientId, "UTF-8")}" +
            "&t=${URLEncoder.encode(CryptoUtils.aesEncryptUtf8("lx-music connect", keyInfo.key), "UTF-8")}"
        val handler = RepositorySyncRpcHandler(
            repository = repository,
            onAllFinished = {
                reconnectAttempt = 0
                markSynced("已同步 $activeServerLabel")
            },
            onStatusUpdate = ::markSynced,
        )
        val dispatcher = LxSyncRpcDispatcher(handler)
        val channel = Channel<String>(Channel.UNLIMITED)
        val workerJob = scope.launch {
            for (raw in channel) {
                if (gen != connectionGen.get() || manualDisconnect) break
                val socket = synchronized(stateLock) { webSocket } ?: continue
                handleIncomingFrame(gen, socket, dispatcher, raw)
            }
        }
        val oldChannel: Channel<String>?
        val oldWorker: Job?
        val oldSocket: WebSocket?
        synchronized(stateLock) {
            if (gen != connectionGen.get() || manualDisconnect) {
                channel.close()
                workerJob.cancel()
                return
            }
            oldChannel = frameChannel
            oldWorker = frameWorkerJob
            oldSocket = webSocket
            frameChannel = channel
            frameWorkerJob = workerJob
            webSocket = null
        }
        oldChannel?.close()
        oldWorker?.cancel()
        oldSocket?.close(CLOSE_NORMAL, "Replaced session")

        val createdSocket = HttpClientProvider.okHttpClient.newWebSocket(
            Request.Builder().url(wsUrl).build(),
            createWebSocketListener(gen, baseUrl, channel),
        )
        var stale = false
        synchronized(stateLock) {
            if (gen == connectionGen.get() && !manualDisconnect && frameChannel === channel) {
                if (webSocket == null) webSocket = createdSocket
            } else {
                stale = true
            }
        }
        if (stale) createdSocket.close(CLOSE_NORMAL, "Stale session")
    }

    private fun createWebSocketListener(
        gen: Long,
        baseUrl: String,
        channel: Channel<String>,
    ): WebSocketListener = object : WebSocketListener() {
        override fun onOpen(webSocket: WebSocket, response: Response) {
            var valid = false
            synchronized(stateLock) {
                if (gen == connectionGen.get() && !manualDisconnect && frameChannel === channel) {
                    this@LxSyncClient.webSocket = webSocket
                    valid = true
                }
            }
            if (!valid) {
                webSocket.close(CLOSE_NORMAL, "Stale session")
                return
            }
            AppLogger.info("Sync", "LX Sync WebSocket 已连接: $baseUrl")
            resetWatchdog(gen, webSocket)
            _state.value = _state.value.copy(
                connected = true,
                connecting = false,
                statusText = "已连接 ${activeServerLabel.ifBlank { baseUrl }}，等待同步...",
            )
        }

        override fun onMessage(webSocket: WebSocket, text: String) {
            if (gen != connectionGen.get() || manualDisconnect) return
            if (text == "ping") {
                resetWatchdog(gen, webSocket)
                return
            }
            synchronized(stateLock) {
                if (gen != connectionGen.get() || manualDisconnect || frameChannel !== channel) return
                frameChannel?.trySend(text)
            }
        }

        override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {
            val channelToClose = detachSocketAndChannel(gen, webSocket, channel) ?: return
            channelToClose.close()
            val shouldReconnect = !manualDisconnect && code != CLOSE_NORMAL && code != CLOSE_PROTOCOL_FAILED
            if (shouldReconnect) {
                scheduleReconnect(gen, "连接关闭 ($code)")
            } else {
                _state.value = _state.value.copy(
                    connected = false,
                    connecting = false,
                    statusText = if (code == CLOSE_PROTOCOL_FAILED) "同步协议校验失败 (4100)" else "连接已关闭 ($code)",
                )
            }
        }

        override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
            val channelToClose = detachSocketAndChannel(gen, webSocket, channel) ?: return
            channelToClose.close()
            AppLogger.error("Sync", "WebSocket 断开", t)
            if (!manualDisconnect) scheduleReconnect(gen, "连接中断")
        }
    }

    private fun detachSocketAndChannel(
        gen: Long,
        socket: WebSocket,
        channel: Channel<String>,
    ): Channel<String>? = synchronized(stateLock) {
        if (gen != connectionGen.get()) return null
        watchdogJob?.cancel()
        watchdogJob = null
        if (webSocket === socket) webSocket = null
        if (frameChannel === channel) {
            frameChannel = null
            frameWorkerJob = null
            channel
        } else {
            null
        }
    }

    private suspend fun handleIncomingFrame(
        gen: Long,
        socket: WebSocket,
        dispatcher: LxSyncRpcDispatcher,
        frame: String,
    ) {
        try {
            val decoded = LxSyncProtocol.decodeWireMessage(frame)
            val reply = dispatcher.dispatch(decoded) ?: return
            if (gen != connectionGen.get()) return
            socket.send(LxSyncProtocol.encodeWireMessage(reply))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            AppLogger.error("Sync", "处理同步消息失败", e)
            if (gen == connectionGen.get()) socket.close(CLOSE_PROTOCOL_FAILED, "Protocol error")
        }
    }

    private fun resetWatchdog(gen: Long, socket: WebSocket) {
        synchronized(stateLock) {
            if (gen != connectionGen.get() || manualDisconnect) return
            watchdogJob?.cancel()
            watchdogJob = scope.launch {
                delay(HEARTBEAT_TIMEOUT_MS)
                if (gen != connectionGen.get() || manualDisconnect) return@launch
                AppLogger.warn("Sync", "心跳超时 (${HEARTBEAT_TIMEOUT_MS}ms)，重连同步服务")
                socket.cancel()
            }
        }
    }

    private fun scheduleReconnect(gen: Long, reason: String) {
        synchronized(stateLock) {
            if (gen != connectionGen.get() || manualDisconnect || reconnectJob?.isActive == true) return
            val delayMs = minOf(RECONNECT_BASE_MS shl minOf(reconnectAttempt, 4), RECONNECT_MAX_MS)
            reconnectAttempt++
            _state.value = _state.value.copy(
                connected = false,
                connecting = false,
                statusText = "$reason，${delayMs / 1000}秒后重连...",
            )
            reconnectJob = scope.launch {
                delay(delayMs)
                if (gen != connectionGen.get() || manualDisconnect) return@launch
                startConnection(gen, activeBaseUrl, activeAuthCode)
            }
        }
    }

    private fun httpGetText(url: String, headers: Map<String, String> = emptyMap()): String {
        val builder = Request.Builder().url(url)
        headers.forEach { (k, v) -> builder.header(k, v) }
        HttpClientProvider.okHttpClient.newCall(builder.build()).execute().use { resp ->
            val body = resp.body?.string().orEmpty()
            if (!resp.isSuccessful) throw HttpStatusException(resp.code, body)
            return body
        }
    }

    private fun markSynced(status: String) {
        _state.value = _state.value.copy(
            connected = true,
            connecting = false,
            lastSyncedAt = System.currentTimeMillis(),
            statusText = status,
        )
    }
}
