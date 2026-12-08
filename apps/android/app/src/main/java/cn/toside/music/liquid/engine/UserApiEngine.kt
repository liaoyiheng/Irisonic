package cn.toside.music.liquid.engine

import android.content.Context
import android.os.Handler
import android.os.HandlerThread
import android.util.Base64
import cn.toside.music.liquid.crypto.CryptoUtils
import cn.toside.music.liquid.data.model.LyricData
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.UserApiScript
import cn.toside.music.liquid.data.model.UserApiStatus
import com.whl.quickjs.android.QuickJSLoader
import com.whl.quickjs.wrapper.QuickJSContext
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import okhttp3.Call
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType
import okhttp3.MediaType.Companion.toMediaTypeOrNull
import okhttp3.MultipartBody
import okhttp3.Request
import okhttp3.RequestBody
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import java.net.URLDecoder
import java.net.URLEncoder
import java.nio.charset.StandardCharsets
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit

class UserApiEngine(
    private val context: Context,
    private val musicSdkEngine: MusicSdkEngine,
) {
    private val json = Json {
        ignoreUnknownKeys = true
        isLenient = true
    }

    private val ioScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val jsThread = HandlerThread("LxUserApiJs").apply { start() }
    private val jsHandler = Handler(jsThread.looper)

    @Volatile
    private var jsContext: QuickJSContext? = null

    @Volatile
    private var sessionKey: String = ""

    private val _status = MutableStateFlow(UserApiStatus())
    val status: StateFlow<UserApiStatus> = _status.asStateFlow()

    private val _updateAlert = MutableStateFlow<Pair<String, String>?>(null)
    val updateAlert: StateFlow<Pair<String, String>?> = _updateAlert.asStateFlow()

    @Volatile
    private var supportedActions: Map<String, Set<String>> = emptyMap()

    private val pendingApiRequests = ConcurrentHashMap<String, CompletableDeferred<JsonElement>>()
    private val httpLock = Any()
    private val activeHttpCalls = mutableMapOf<Pair<String, String>, Call>()
    private val registeringRequests = mutableSetOf<String>()
    private val cancelledRequests: MutableSet<String> = mutableSetOf()

    fun dismissUpdateAlert() {
        _updateAlert.value = null
    }

    fun unload() {
        jsHandler.post {
            failAllPending("自定义源已卸载")
            runCatching { jsContext?.destroy() }
            jsContext = null
            supportedActions = emptyMap()
            _status.value = UserApiStatus()
        }
    }

    fun loadScript(script: UserApiScript) {
        jsHandler.post {
            failAllPending("正在切换自定义源")
            runCatching { jsContext?.destroy() }
            jsContext = null
            supportedActions = emptyMap()

            _status.value = UserApiStatus(
                activeScriptId = script.id,
                activeScriptName = script.name,
                initialized = false,
            )

            try {
                QuickJSLoader.init()
                val ctx = QuickJSContext.create()
                jsContext = ctx
                sessionKey = UUID.randomUUID().toString()
                ctx.setConsole(object : QuickJSContext.Console {
                    override fun log(info: String?) {
                        if (!info.isNullOrBlank()) AppLogger.info("UserApi", info)
                    }
                    override fun info(info: String?) {
                        if (!info.isNullOrBlank()) AppLogger.info("UserApi", info)
                    }
                    override fun warn(info: String?) {
                        if (!info.isNullOrBlank()) AppLogger.warn("UserApi", info)
                    }
                    override fun error(info: String?) {
                        if (!info.isNullOrBlank()) AppLogger.error("UserApi", info)
                    }
                })

                val preload = context.assets.open("script/user-api-preload.js").use {
                    String(it.readBytes(), StandardCharsets.UTF_8)
                }

                bindPreloadEnv(ctx, script)
                ctx.evaluate(preload)
                ctx.globalObject.getJSFunction("lx_setup").call(
                    sessionKey,
                    script.id,
                    script.name,
                    script.description,
                    script.version,
                    script.author,
                    script.homepage,
                    script.script,
                )
                ctx.evaluate(script.script)
                AppLogger.info("UserApi", "已加载脚本: ${script.name} (${script.version})")
            } catch (e: Throwable) {
                failAllPending("脚本执行异常")
                runCatching { jsContext?.destroy() }.onFailure { AppLogger.warn("UserApi", "销毁脚本上下文失败: ${it.message}") }
                jsContext = null
                supportedActions = emptyMap()
                AppLogger.error("UserApi", "加载自定义源失败: ${script.name}", e)
                _status.value = UserApiStatus(
                    activeScriptId = script.id,
                    activeScriptName = script.name,
                    initialized = false,
                    errorMessage = e.message ?: "脚本执行异常",
                )
            }
        }
    }

    private fun bindPreloadEnv(ctx: QuickJSContext, script: UserApiScript) {
        val g = ctx.globalObject

        g.setProperty("__lx_native_call__") { args ->
            val key = args.getOrNull(0)?.toString().orEmpty()
            if (key == sessionKey) {
                val action = args.getOrNull(1)?.toString().orEmpty()
                val data = args.getOrNull(2)?.toString().orEmpty()
                handleScriptAction(script, action, data)
            }
            null
        }
        g.setProperty("__lx_native_call__utils_str2b64") { args ->
            runCatching {
                val str = args.getOrNull(0)?.toString().orEmpty()
                Base64.encodeToString(str.toByteArray(StandardCharsets.UTF_8), Base64.NO_WRAP)
            }.getOrDefault("")
        }
        g.setProperty("__lx_native_call__utils_b642buf") { args ->
            runCatching {
                val bytes = Base64.decode(args.getOrNull(0)?.toString().orEmpty(), Base64.NO_WRAP)
                bytes.joinToString(",", "[", "]") { it.toInt().toString() }
            }.getOrDefault("[]")
        }
        g.setProperty("__lx_native_call__utils_str2md5") { args ->
            runCatching {
                val decoded = URLDecoder.decode(args.getOrNull(0)?.toString().orEmpty(), "UTF-8")
                CryptoUtils.md5(decoded)
            }.getOrDefault("")
        }
        g.setProperty("__lx_native_call__utils_aes_encrypt") { args ->
            runCatching {
                CryptoUtils.aesEncrypt(
                    args.getOrNull(0)?.toString().orEmpty(),
                    args.getOrNull(1)?.toString().orEmpty(),
                    args.getOrNull(2)?.toString().orEmpty(),
                    args.getOrNull(3)?.toString().orEmpty(),
                )
            }.getOrDefault("")
        }
        g.setProperty("__lx_native_call__utils_rsa_encrypt") { args ->
            runCatching {
                CryptoUtils.rsaEncrypt(
                    args.getOrNull(0)?.toString().orEmpty(),
                    args.getOrNull(1)?.toString().orEmpty(),
                    args.getOrNull(2)?.toString().orEmpty(),
                )
            }.getOrDefault("")
        }
        g.setProperty("__lx_native_call__set_timeout") { args ->
            val timerId = args.getOrNull(0)
            val timerSession = sessionKey
            val delay = (args.getOrNull(1) as? Number)?.toLong() ?: 0L
            jsHandler.postDelayed({
                if (timerSession == sessionKey) callJs("__set_timeout__", timerId)
            }, delay.coerceAtLeast(0L))
            null
        }
    }

    private fun handleScriptAction(script: UserApiScript, action: String, dataJson: String) {
        try {
            when (action) {
                "init" -> {
                    val obj = json.parseToJsonElement(dataJson).jsonObject
                    val ok = obj["status"]?.jsonPrimitive?.booleanOrNull == true
                    val err = obj["errorMessage"]?.jsonPrimitive?.contentOrNull
                    val sourcesMap = mutableMapOf<String, List<String>>()
                    val actionsMap = mutableMapOf<String, Set<String>>()
                    val sources = (obj["info"] as? JsonObject)?.get("sources") as? JsonObject
                    sources?.forEach { (src, v) ->
                        val q = v.jsonObject["qualitys"]?.jsonArray?.mapNotNull { it.jsonPrimitive.contentOrNull }
                            ?: emptyList()
                        sourcesMap[src] = q
                        actionsMap[src] = v.jsonObject["actions"]?.jsonArray
                            ?.mapNotNull { it.jsonPrimitive.contentOrNull }?.toSet().orEmpty()
                    }
                    supportedActions = actionsMap
                    _status.value = UserApiStatus(
                        activeScriptId = script.id,
                        activeScriptName = script.name,
                        initialized = ok,
                        errorMessage = if (ok) null else (err ?: "初始化失败"),
                        supportedSources = sourcesMap,
                    )
                    AppLogger.info("UserApi", "初始化${if (ok) "成功" else "失败"}: ${script.name}, 支持平台=${sourcesMap.keys}")
                }
                "request" -> {
                    val obj = json.parseToJsonElement(dataJson).jsonObject
                    val reqKey = obj["requestKey"]?.jsonPrimitive?.contentOrNull ?: return
                    val url = obj["url"]?.jsonPrimitive?.contentOrNull ?: return
                    val options = obj["options"] as? JsonObject
                    executeScriptHttp(reqKey, url, options)
                }
                "cancelRequest" -> {
                    val data = json.parseToJsonElement(dataJson)
                    val key = (data as? JsonPrimitive)?.contentOrNull
                        ?: ((data as? JsonObject)?.get("requestKey") as? JsonPrimitive)?.contentOrNull
                        ?: return
                    synchronized(httpLock) {
                        activeHttpCalls.remove(sessionKey to key)?.cancel()
                        if (key in registeringRequests) cancelledRequests.add(key)
                    }
                }
                "response" -> {
                    val obj = json.parseToJsonElement(dataJson).jsonObject
                    val reqKey = obj["requestKey"]?.jsonPrimitive?.contentOrNull ?: return
                    val ok = obj["status"]?.jsonPrimitive?.booleanOrNull == true
                    val deferred = pendingApiRequests.remove(reqKey) ?: return
                    if (ok) {
                        deferred.complete(obj["result"] ?: JsonNull)
                    } else {
                        val msg = obj["errorMessage"]?.jsonPrimitive?.contentOrNull ?: "自定义源返回失败"
                        deferred.completeExceptionally(RuntimeException(msg))
                    }
                }
                "showUpdateAlert" -> {
                    val obj = json.parseToJsonElement(dataJson).jsonObject
                    val log = obj["log"]?.jsonPrimitive?.contentOrNull.orEmpty()
                    val url = obj["updateUrl"]?.jsonPrimitive?.contentOrNull.orEmpty()
                    if (log.isNotBlank() || url.isNotBlank()) {
                        _updateAlert.value = log to url
                    }
                }
            }
        } catch (e: Throwable) {
            AppLogger.error("UserApi", "处理脚本动作 $action 失败", e)
        }
    }

    private fun executeScriptHttp(reqKey: String, url: String, options: JsonObject?) {
        val callKey = sessionKey to reqKey
        synchronized(httpLock) { registeringRequests.add(reqKey) }
        ioScope.launch {
            val payload = try {
                val call = HttpClientProvider.userApiOkHttpClient.newCall(buildScriptRequest(url, options))
                val timeout = (options?.get("timeout") as? JsonPrimitive)?.contentOrNull?.toLongOrNull()
                call.timeout().timeout((timeout?.takeIf { it > 0 } ?: 13_000L).coerceAtMost(20_000L), TimeUnit.MILLISECONDS)
                val cancelled = synchronized(httpLock) {
                    if (sessionKey != callKey.first) return@launch
                    registeringRequests.remove(reqKey)
                    cancelledRequests.remove(reqKey).also { if (!it) activeHttpCalls[callKey] = call }
                }
                val binary = (options?.get("binary") as? JsonPrimitive)?.booleanOrNull == true
                if (cancelled) httpErrorPayload(reqKey, "Request canceled") else call.awaitBody { scriptHttpResponse(reqKey, it, binary) }
            } catch (e: Exception) {
                currentCoroutineContext().ensureActive()
                val host = url.toHttpUrlOrNull()?.host?.take(100) ?: "invalid host"
                AppLogger.warn("UserApi", "Script HTTP request to $host failed (${e.javaClass.simpleName})")
                httpErrorPayload(reqKey, e.message ?: "Request failed")
            } finally {
                synchronized(httpLock) {
                    if (sessionKey == callKey.first) {
                        registeringRequests.remove(reqKey)
                        cancelledRequests.remove(reqKey)
                        activeHttpCalls.remove(callKey)
                    }
                }
            }
            jsHandler.post {
                if (sessionKey == callKey.first && !callJs("response", payload)) {
                    callJs("response", httpErrorPayload(reqKey, "Could not deliver HTTP response"))
                }
            }
        }
    }

    private fun buildScriptRequest(url: String, options: JsonObject?): Request {
        val method = (options?.get("method") as? JsonPrimitive)?.contentOrNull?.uppercase() ?: "GET"
        val builder = Request.Builder().url(url)
            .header("Accept", "application/json").header("User-Agent", SCRIPT_UA)
        (options?.get("headers") as? JsonObject)?.forEach { (name, value) ->
            if (value == JsonNull || !HEADER_NAME.matches(name)) return@forEach
            val text = (value as? JsonPrimitive)?.contentOrNull ?: value.toString()
            if (text.isEmpty() || text.any { it != '\t' && it !in ' '..'~' }) return@forEach
            builder.header(name, text)
        }
        val contentType = builder.build().header("Content-Type")?.toMediaTypeOrNull()
        val body = if (method == "GET" || method == "HEAD") null else scriptRequestBody(options, contentType)
        return builder.method(method, body).build()
    }

    private fun scriptRequestBody(options: JsonObject?, contentType: MediaType?): RequestBody {
        val form = options?.get("form") as? JsonObject
        val multipart = options?.get("formData") as? JsonObject
        if (form != null) {
            val encoded = form.entries.joinToString("&") { (key, value) ->
                "${encodeComponent(key)}=${encodeComponent(value.formText())}"
            }
            return encoded.toRequestBody(contentType ?: "application/x-www-form-urlencoded".toMediaTypeOrNull())
        }
        if (multipart != null) {
            val boundary = contentType?.parameter("boundary") ?: UUID.randomUUID().toString()
            if (multipart.isEmpty()) return "--$boundary--\r\n".encodeToByteArray().toRequestBody(
                "multipart/form-data; boundary=\"$boundary\"".toMediaTypeOrNull(),
            )
            val builder = MultipartBody.Builder(boundary).setType(MultipartBody.FORM)
            multipart.forEach { (key, value) -> builder.addFormDataPart(key, value.formText()) }
            return builder.build()
        }
        val type = contentType ?: "application/json; charset=utf-8".toMediaTypeOrNull()
        val body = options?.get("body")
        val raw = if (body == null || body == JsonNull) ""
            else if (type?.subtype == "json") body.toString() else body.formText()
        return raw.toRequestBody(type)
    }

    private fun JsonElement.formText(): String = when (this) {
        is JsonPrimitive -> content
        is JsonObject -> "[object Object]"
        is JsonArray -> joinToString(",") { if (it == JsonNull) "" else it.formText() }
    }

    private fun encodeComponent(value: String): String = URLEncoder.encode(value, "UTF-8")
        .replace("+", "%20").replace("%21", "!").replace("%27", "'")
        .replace("%28", "(").replace("%29", ")").replace("%7E", "~")

    /** Scripts often probe audio URLs with GET; never buffer media or oversized bodies into the JS bridge. */
    private fun readScriptBody(response: Response, binary: Boolean): ByteArray {
        val body = response.body ?: return ByteArray(0)
        val skip = response.request.method == "HEAD" || body.contentLength() > MAX_SCRIPT_BODY_BYTES ||
            (!binary && body.contentType()?.type in MEDIA_TYPES)
        if (skip) return ByteArray(0)
        val source = body.source()
        source.request(MAX_SCRIPT_BODY_BYTES + 1)
        if (source.buffer.size > MAX_SCRIPT_BODY_BYTES) {
            AppLogger.warn("UserApi", "Script HTTP body from ${response.request.url.host} truncated to $MAX_SCRIPT_BODY_BYTES bytes")
        }
        return source.buffer.readByteArray(minOf(source.buffer.size, MAX_SCRIPT_BODY_BYTES))
    }

    private fun scriptHttpResponse(reqKey: String, response: Response, binary: Boolean): String {
        val bytes = readScriptBody(response, binary)
        val charset = response.body?.contentType()?.charset() ?: Charsets.UTF_8
        val raw = if (binary) null else sanitizeForJs(String(bytes, charset).removePrefix("﻿"))
        val parsedBody = when {
            raw == null -> bytes.takeIf { it.isNotEmpty() }?.let { bytes ->
                buildJsonObject {
                    put("type", "Buffer")
                    put("data", buildJsonArray { bytes.forEach { add(JsonPrimitive(it.toInt() and 0xff)) } })
                }
            } ?: JsonNull
            raw.isEmpty() -> JsonPrimitive("")
            else -> runCatching { json.parseToJsonElement(raw) }.getOrElse { JsonPrimitive(raw) }
        }
        return sanitizeForJs(buildJsonObject {
            put("error", JsonNull)
            put("requestKey", reqKey)
            put("response", buildJsonObject {
                put("statusCode", response.code)
                put("statusMessage", response.message)
                put("headers", buildJsonObject {
                    response.headers.names().forEach { name ->
                        put(name.lowercase(), response.headers.values(name).joinToString("; "))
                    }
                })
                put("body", parsedBody)
                put("raw", raw)
            })
        }.toString())
    }

    private fun sanitizeForJs(value: String): String = buildString(value.length) {
        value.forEachIndexed { index, char ->
            when {
                char == '\u0000' -> Unit
                char.isHighSurrogate() && value.getOrNull(index + 1)?.isLowSurrogate() != true -> Unit
                char.isLowSurrogate() && value.getOrNull(index - 1)?.isHighSurrogate() != true -> Unit
                else -> append(char)
            }
        }
    }

    private fun httpErrorPayload(reqKey: String, message: String): String = buildJsonObject {
        put("error", sanitizeForJs(message))
        put("requestKey", reqKey)
        put("response", JsonNull)
    }.toString()

    private fun callJs(action: String, vararg extraArgs: Any?): Boolean {
        val ctx = jsContext ?: return false
        return try {
            val args = Array<Any?>(extraArgs.size + 2) { idx ->
                when (idx) {
                    0 -> sessionKey
                    1 -> action
                    else -> extraArgs[idx - 2]
                }
            }
            ctx.globalObject.getJSFunction("__lx_native__").call(*args)
            true
        } catch (e: Throwable) {
            AppLogger.error("UserApi", "调用脚本方法 $action 异常", e)
            false
        }
    }

    private fun failAllPending(reason: String) {
        synchronized(httpLock) {
            sessionKey = ""
            activeHttpCalls.values.forEach { it.cancel() }
            activeHttpCalls.clear()
            registeringRequests.clear()
            cancelledRequests.clear()
        }
        pendingApiRequests.keys.toList().forEach { k ->
            pendingApiRequests.remove(k)?.completeExceptionally(RuntimeException(reason))
        }
    }

    suspend fun awaitInitialized(timeoutMs: Long = 5_000L): Boolean {
        val current = status.value
        if (current.initialized || current.activeScriptId == null || current.errorMessage != null) return current.initialized
        withTimeoutOrNull(timeoutMs) {
            status.first { it.initialized || it.activeScriptId != current.activeScriptId || it.errorMessage != null }
        }
        return status.value.initialized
    }

    fun supportsAction(source: String, action: String): Boolean {
        val actions = supportedActions[source].orEmpty()
        return action in actions || (action == "musicUrl" && actions.isEmpty() && source in status.value.supportedSources)
    }

    suspend fun getMusicUrl(musicInfo: MusicInfo, quality: String): String {
        val st = _status.value
        if (!st.initialized || jsContext == null) {
            throw IllegalStateException("未启用可用的自定义音源，请在 设置 → 自定义音源 中导入并启用 .js 脚本")
        }
        val res = withTimeout(20_000L) { requestScriptAction(musicInfo, "musicUrl", quality) }
        val data = res.jsonObject["data"]
        val url = when (data) {
            is JsonPrimitive -> data.contentOrNull
            is JsonObject -> data["url"]?.jsonPrimitive?.contentOrNull
            else -> res.jsonObject["url"]?.jsonPrimitive?.contentOrNull
        }
        if (url.isNullOrBlank() || !url.startsWith("http")) {
            throw RuntimeException("音源未返回有效播放链接")
        }
        return url
    }

    suspend fun getLyricOverride(musicInfo: MusicInfo): LyricData? {
        if (!supportsAction(musicInfo.source, "lyric")) return null
        return requestMetadata(musicInfo, "lyric") { data ->
            val obj = data.jsonObject
            LyricData(
                lyric = obj["lyric"]?.jsonPrimitive?.contentOrNull.orEmpty(),
                tlyric = obj["tlyric"]?.jsonPrimitive?.contentOrNull.orEmpty(),
                rlyric = obj["rlyric"]?.jsonPrimitive?.contentOrNull.orEmpty(),
                lxlyric = obj["lxlyric"]?.jsonPrimitive?.contentOrNull.orEmpty(),
            ).takeIf { it.lyric.isNotBlank() }
        }
    }

    suspend fun getPicOverride(musicInfo: MusicInfo): String? {
        if (!supportsAction(musicInfo.source, "pic")) return null
        return requestMetadata(musicInfo, "pic") { it.jsonPrimitive.contentOrNull }
    }

    private suspend fun <T> requestMetadata(
        musicInfo: MusicInfo,
        action: String,
        parse: (JsonElement) -> T?,
    ): T? {
        if (!_status.value.initialized || jsContext == null) return null
        return try {
            withTimeoutOrNull(6_000L) {
                requestScriptAction(musicInfo, action, "music").jsonObject["data"]?.let(parse)
            }
        } catch (e: Exception) {
            currentCoroutineContext().ensureActive()
            AppLogger.warn("UserApi", "$action failed for ${musicInfo.id}: ${e.message}")
            null
        }
    }

    private suspend fun requestScriptAction(musicInfo: MusicInfo, action: String, type: String): JsonElement {
        val requestSession = sessionKey
        val oldInfo = musicSdkEngine.toOldMusicInfoJson(musicInfo)
        val reqKey = "uapi_${UUID.randomUUID().toString().take(12)}"
        val payload = buildJsonObject {
            put("requestKey", reqKey)
            put("data", buildJsonObject {
                put("source", musicInfo.source)
                put("action", action)
                put("info", buildJsonObject {
                    put("type", type)
                    put("musicInfo", oldInfo)
                })
            })
        }.toString()

        val deferred = CompletableDeferred<JsonElement>()
        pendingApiRequests[reqKey] = deferred
        try {
            val posted = jsHandler.post {
                if (pendingApiRequests[reqKey] != deferred) return@post
                if (sessionKey != requestSession || !callJs("request", payload)) {
                    deferred.completeExceptionally(IllegalStateException("无法请求自定义音源"))
                }
            }
            check(posted) { "自定义音源线程已关闭" }
            return deferred.await()
        } finally {
            pendingApiRequests.remove(reqKey, deferred)
        }
    }

    companion object {
        private val HEADER_NAME = Regex("[!#\$%&'*+.^_`|~0-9A-Za-z-]+")
        private const val MAX_SCRIPT_BODY_BYTES = 4L * 1024 * 1024
        private val MEDIA_TYPES = setOf("audio", "video")
        private const val SCRIPT_UA =
            "Mozilla/5.0 (Windows NT 10.0; WOW64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/69.0.3497.100 Safari/537.36"

        fun parseScriptMeta(rawScript: String, fallbackName: String = "自定义音源"): UserApiScript {
            val header = rawScript.take(4096)
            fun extract(tag: String): String {
                val regex = Regex("""@$tag\s+([^\r\n]+)""")
                return regex.find(header)?.groupValues?.getOrNull(1)?.trim().orEmpty()
            }
            val name = extract("name").ifBlank { fallbackName }
            val id = "user_api_${CryptoUtils.md5("$name:${rawScript.take(256)}").take(12)}"
            return UserApiScript(
                id = id,
                name = name,
                description = extract("description"),
                version = extract("version").ifBlank { "1.0.0" },
                author = extract("author"),
                homepage = extract("homepage"),
                script = rawScript,
                enabled = false,
                createdAt = System.currentTimeMillis(),
            )
        }
    }
}
