package cn.toside.music.liquid.engine

import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.MusicMeta
import cn.toside.music.liquid.data.model.MusicSources
import cn.toside.music.liquid.data.model.PlaylistIds
import cn.toside.music.liquid.data.model.QualityItem
import cn.toside.music.liquid.data.model.UserPlaylist
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.put
import okio.ByteString
import okio.ByteString.Companion.decodeBase64
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.nio.charset.StandardCharsets
import java.security.MessageDigest
import java.util.zip.GZIPInputStream
import java.util.zip.GZIPOutputStream

internal const val DEFAULT_MAX_DECOMPRESSED_BYTES = 16 * 1024 * 1024

internal fun gunzipUtf8Bounded(
    gzipBytes: ByteArray,
    maxBytes: Int = DEFAULT_MAX_DECOMPRESSED_BYTES,
): String {
    require(maxBytes > 0) { "maxBytes must be positive" }
    GZIPInputStream(ByteArrayInputStream(gzipBytes)).use { gzip ->
        val out = ByteArrayOutputStream()
        val buffer = ByteArray(8192)
        var totalBytes = 0
        while (true) {
            val read = gzip.read(buffer)
            if (read == -1) break
            if (read > maxBytes - totalBytes) {
                throw IllegalArgumentException("压缩数据超出大小限制")
            }
            totalBytes += read
            out.write(buffer, 0, read)
        }
        return String(out.toByteArray(), StandardCharsets.UTF_8)
    }
}

internal val syncProtocolJson = Json {
    ignoreUnknownKeys = true
    isLenient = true
    coerceInputValues = true
    encodeDefaults = true
}

/**
 * Pure JVM LX Sync v4 wire framing and message2call@0.1.3 RPC protocol.
 */
object LxSyncProtocol {
    const val COMPRESSED_PREFIX = "cg_"
    const val GZIP_THRESHOLD_CHARS = 1024
    const val SYNC_MODE_MERGE_LOCAL_REMOTE = "merge_local_remote"

    fun encodeWireMessage(json: String): String {
        if (json.length <= GZIP_THRESHOLD_CHARS) return json
        val rawBytes = json.toByteArray(StandardCharsets.UTF_8)
        val gzipped = ByteArrayOutputStream().use { bos ->
            GZIPOutputStream(bos).use { it.write(rawBytes) }
            bos.toByteArray()
        }
        return COMPRESSED_PREFIX + ByteString.of(*gzipped).base64()
    }

    fun decodeWireMessage(frame: String): String {
        if (!frame.startsWith(COMPRESSED_PREFIX)) return frame
        val b64 = frame.removePrefix(COMPRESSED_PREFIX)
        val compressed = b64.decodeBase64()?.toByteArray()
            ?: throw IllegalArgumentException("Invalid base64 sync frame")
        return gunzipUtf8Bounded(compressed)
    }

    fun md5Hex(input: String): String {
        val digest = MessageDigest.getInstance("MD5")
            .digest(input.toByteArray(StandardCharsets.UTF_8))
        return digest.joinToString("") { byte ->
            (byte.toInt() and 0xFF).toString(16).padStart(2, '0')
        }
    }

    fun buildSuccessResponse(name: String, data: JsonElement = JsonNull): String =
        syncProtocolJson.encodeToString(
            JsonObject.serializer(),
            buildJsonObject {
                put("name", name)
                put("error", JsonNull)
                put("data", data)
            },
        )

    fun buildErrorResponse(name: String, message: String): String =
        syncProtocolJson.encodeToString(
            JsonObject.serializer(),
            buildJsonObject {
                put("name", name)
                put("error", message)
            },
        )

    fun buildRequest(name: String, method: String, args: List<JsonElement> = emptyList()): String =
        syncProtocolJson.encodeToString(
            JsonObject.serializer(),
            buildJsonObject {
                put("name", name)
                put("path", JsonArray(listOf(JsonPrimitive(method))))
                put("data", JsonArray(args))
            },
        )
}

interface LxSyncRpcHandler {
    fun getEnabledFeatures(serverType: String, supportedFeatures: JsonObject): JsonObject {
        return buildJsonObject {
            if (supportedFeatures["list"].asIntOrNull() == 1) {
                put("list", buildJsonObject { put("skipSnapshot", false) })
            }
            if (supportedFeatures["dislike"].asIntOrNull() == 1) {
                put("dislike", buildJsonObject { put("skipSnapshot", false) })
            }
        }
    }

    suspend fun finished()

    suspend fun listSyncGetMd5(): String {
        val canonical = syncProtocolJson.encodeToString(JsonObject.serializer(), listSyncGetListData())
        return LxSyncProtocol.md5Hex(canonical)
    }

    suspend fun listSyncGetSyncMode(): String = LxSyncProtocol.SYNC_MODE_MERGE_LOCAL_REMOTE

    suspend fun listSyncGetListData(): JsonObject

    suspend fun listSyncSetListData(data: JsonObject)

    suspend fun listSyncFinished()

    suspend fun onListSyncAction(action: JsonObject)

    suspend fun dislikeSyncGetMd5(): String =
        LxSyncProtocol.md5Hex(dislikeSyncGetListData().trim())

    suspend fun dislikeSyncGetSyncMode(): String = LxSyncProtocol.SYNC_MODE_MERGE_LOCAL_REMOTE

    suspend fun dislikeSyncGetListData(): String

    suspend fun dislikeSyncSetListData(rules: String)

    suspend fun dislikeSyncFinished()

    suspend fun onDislikeSyncAction(action: JsonObject)
}

class LxSyncRpcDispatcher(
    private val handler: LxSyncRpcHandler,
    private val onClientResponse: ((name: String, error: JsonElement?, data: JsonElement?) -> Unit)? = null,
) {
    suspend fun dispatch(rawJson: String): String? {
        val root = runCatching { syncProtocolJson.parseToJsonElement(rawJson) as? JsonObject }
            .getOrNull() ?: return null
        val name = root["name"].asTextOrNull()?.takeIf { it.isNotBlank() } ?: return null
        val path = root["path"] as? JsonArray
        if (path == null || path.isEmpty()) {
            onClientResponse?.invoke(name, root["error"], root["data"])
            return null
        }

        val method = path.last().asTextOrNull()?.takeIf { it.isNotBlank() }
            ?: return LxSyncProtocol.buildErrorResponse(name, "method is not defined")
        val args = (root["data"] as? JsonArray)?.toList().orEmpty()

        return try {
            val result = invokeMethod(method, args)
            LxSyncProtocol.buildSuccessResponse(name, result)
        } catch (e: CancellationException) {
            throw e
        } catch (e: UnknownRpcMethodException) {
            LxSyncProtocol.buildErrorResponse(name, "${e.method} is not defined")
        } catch (e: Throwable) {
            LxSyncProtocol.buildErrorResponse(name, e.message ?: e::class.java.simpleName)
        }
    }

    private suspend fun invokeMethod(method: String, args: List<JsonElement>): JsonElement = when (method) {
        "getEnabledFeatures" -> {
            val serverType = args.getOrNull(0).asTextOrNull().orEmpty()
            val supported = args.getOrNull(1) as? JsonObject ?: JsonObject(emptyMap())
            handler.getEnabledFeatures(serverType, supported)
        }
        "finished" -> {
            handler.finished()
            JsonNull
        }
        "list_sync_get_md5" -> JsonPrimitive(handler.listSyncGetMd5())
        "list_sync_get_sync_mode" -> JsonPrimitive(handler.listSyncGetSyncMode())
        "list_sync_get_list_data" -> handler.listSyncGetListData()
        "list_sync_set_list_data" -> {
            val data = args.getOrNull(0) as? JsonObject
                ?: throw IllegalArgumentException("list_sync_set_list_data requires object payload")
            handler.listSyncSetListData(data)
            JsonNull
        }
        "list_sync_finished" -> {
            handler.listSyncFinished()
            JsonNull
        }
        "onListSyncAction" -> {
            val action = args.getOrNull(0) as? JsonObject
                ?: throw IllegalArgumentException("onListSyncAction requires action object")
            handler.onListSyncAction(action)
            JsonNull
        }
        "dislike_sync_get_md5" -> JsonPrimitive(handler.dislikeSyncGetMd5())
        "dislike_sync_get_sync_mode" -> JsonPrimitive(handler.dislikeSyncGetSyncMode())
        "dislike_sync_get_list_data" -> JsonPrimitive(handler.dislikeSyncGetListData())
        "dislike_sync_set_list_data" -> {
            val rules = args.getOrNull(0).asTextOrNull().orEmpty()
            handler.dislikeSyncSetListData(rules)
            JsonNull
        }
        "dislike_sync_finished" -> {
            handler.dislikeSyncFinished()
            JsonNull
        }
        "onDislikeSyncAction" -> {
            val action = args.getOrNull(0) as? JsonObject
                ?: throw IllegalArgumentException("onDislikeSyncAction requires action object")
            handler.onDislikeSyncAction(action)
            JsonNull
        }
        "onFeatureChanged" -> JsonNull
        else -> throw UnknownRpcMethodException(method)
    }

    private class UnknownRpcMethodException(val method: String) : RuntimeException()
}

internal fun JsonElement?.asTextOrNull(): String? =
    (this as? JsonPrimitive)?.takeUnless { it is JsonNull }?.content

internal fun JsonElement?.asIntOrNull(): Int? =
    (this as? JsonPrimitive)?.takeUnless { it is JsonNull }?.let { it.intOrNull ?: it.content.toIntOrNull() }

internal fun parseFlexibleMusicInfo(obj: JsonObject, json: Json = syncProtocolJson): MusicInfo? {
    val metaObj = obj["meta"] as? JsonObject
    return if (metaObj != null) {
        parseV2MusicInfo(obj, metaObj, json)
    } else {
        parseV1MusicInfo(obj)
    }
}

private fun parseV2MusicInfo(obj: JsonObject, metaObj: JsonObject, json: Json): MusicInfo? {
    val name = obj["name"].asTextOrNull()?.takeIf { it.isNotBlank() } ?: return null
    val source = obj["source"].asTextOrNull()?.takeIf { it.isNotBlank() } ?: MusicSources.WY
    val singer = obj["singer"].asTextOrNull().orEmpty()
    val interval = obj["interval"].asTextOrNull()
    val songId = metaObj["songId"].asTextOrNull().orEmpty()
    val hash = metaObj["hash"].asTextOrNull()
    val rawId = obj["id"].asTextOrNull()?.takeIf { it.isNotBlank() }
    val id = rawId ?: buildFallbackTrackId(source, songId, hash, name, singer)

    val qualitys = parseQualityArray(metaObj["qualitys"] as? JsonArray)
    val qualityMap = parseQualityMap(metaObj["_qualitys"] as? JsonObject)

    val decoded = runCatching { json.decodeFromJsonElement(MusicInfo.serializer(), obj) }.getOrNull()
    if (decoded != null && decoded.id.isNotBlank() && decoded.name.isNotBlank()) {
        return decoded
    }

    return MusicInfo(
        id = id,
        name = name,
        singer = singer,
        source = source,
        interval = interval,
        meta = MusicMeta(
            songId = songId,
            albumName = metaObj["albumName"].asTextOrNull().orEmpty(),
            picUrl = metaObj["picUrl"].asTextOrNull(),
            qualitys = qualitys,
            qualityMap = qualityMap,
            albumId = metaObj["albumId"].asTextOrNull(),
            hash = hash,
            strMediaMid = metaObj["strMediaMid"].asTextOrNull(),
            albumMid = metaObj["albumMid"].asTextOrNull(),
            id = metaObj["id"].asTextOrNull(),
            copyrightId = metaObj["copyrightId"].asTextOrNull(),
            lrcUrl = metaObj["lrcUrl"].asTextOrNull(),
            mrcUrl = metaObj["mrcUrl"].asTextOrNull(),
            trcUrl = metaObj["trcUrl"].asTextOrNull(),
            filePath = metaObj["filePath"].asTextOrNull(),
            ext = metaObj["ext"].asTextOrNull(),
        ),
    )
}

private fun parseV1MusicInfo(obj: JsonObject): MusicInfo? {
    val source = obj["source"].asTextOrNull()?.takeIf { it.isNotBlank() } ?: return null
    val name = obj["name"].asTextOrNull()?.takeIf { it.isNotBlank() } ?: return null
    val rawId = obj["id"].asTextOrNull()?.takeIf { it.isNotBlank() }
    val songmid = obj["songmid"].asTextOrNull()?.takeIf { it.isNotBlank() }
        ?: obj["songId"].asTextOrNull()?.takeIf { it.isNotBlank() }
        ?: rawId
        ?: obj["filePath"].asTextOrNull()?.takeIf { it.isNotBlank() && source == MusicSources.LOCAL }
        ?: return null
    val singer = obj["singer"].asTextOrNull().orEmpty()
    val interval = obj["interval"].asTextOrNull()
    val hash = obj["hash"].asTextOrNull()
    val id = when {
        source == "kg" && !hash.isNullOrBlank() -> "${songmid}_$hash"
        songmid.startsWith("${source}_") -> songmid
        else -> "${source}_$songmid"
    }
    val rawTypes = parseQualityArray(obj["types"] as? JsonArray)
    val typesMap = parseQualityMap(obj["_types"] as? JsonObject)
    val (qualitys, qualityMap) = mergeV1Qualities(rawTypes, typesMap)
    val metaObj = obj["meta"] as? JsonObject
    val isLocal = source == MusicSources.LOCAL
    return MusicInfo(
        id = id,
        name = name,
        singer = singer,
        source = source,
        interval = interval,
        meta = MusicMeta(
            songId = songmid,
            albumName = obj["albumName"].asTextOrNull().orEmpty(),
            picUrl = obj["img"].asTextOrNull() ?: obj["picUrl"].asTextOrNull(),
            qualitys = qualitys,
            qualityMap = qualityMap,
            albumId = obj["albumId"].asTextOrNull(),
            hash = hash,
            strMediaMid = obj["strMediaMid"].asTextOrNull(),
            albumMid = obj["albumMid"].asTextOrNull(),
            id = obj["songId"].asTextOrNull() ?: rawId,
            copyrightId = obj["copyrightId"].asTextOrNull(),
            lrcUrl = obj["lrcUrl"].asTextOrNull(),
            mrcUrl = obj["mrcUrl"].asTextOrNull(),
            trcUrl = obj["trcUrl"].asTextOrNull(),
            filePath = if (isLocal) obj["filePath"].asTextOrNull() ?: metaObj?.get("filePath").asTextOrNull() else null,
            ext = if (isLocal) obj["ext"].asTextOrNull() ?: metaObj?.get("ext").asTextOrNull() else null,
        ),
    )
}

private fun normalizeQualityType(type: String): String =
    if (type == "flac32bit") "flac24bit" else type

private fun mergeV1Qualities(
    types: List<QualityItem>,
    typesMap: Map<String, Map<String, String?>>,
): Pair<List<QualityItem>, Map<String, Map<String, String?>>> {
    val byType = LinkedHashMap<String, QualityItem>()
    for (item in types) {
        val key = normalizeQualityType(item.type)
        byType.putIfAbsent(key, item.copy(type = key))
    }
    for ((rawKey, info) in typesMap) {
        val key = normalizeQualityType(rawKey)
        val size = info["size"].orEmpty()
        val hash = info["hash"]
        val existing = byType[key]
        if (existing == null) {
            byType[key] = QualityItem(type = key, size = size, hash = hash)
        } else if (existing.size.isBlank() || existing.hash.isNullOrBlank()) {
            byType[key] = existing.copy(
                size = existing.size.ifBlank { size },
                hash = existing.hash ?: hash,
            )
        }
    }
    val mergedMap = LinkedHashMap<String, Map<String, String?>>()
    for (item in byType.values) {
        val entry = linkedMapOf<String, String?>(
            "size" to item.size.takeIf { it.isNotEmpty() },
            "hash" to item.hash,
        )
        typesMap[item.type]?.let { entry.putAll(it) }
        mergedMap[item.type] = entry
    }
    return byType.values.toList() to mergedMap
}

private fun buildFallbackTrackId(
    source: String,
    songId: String,
    hash: String?,
    name: String,
    singer: String,
): String = when {
    source == "kg" && !hash.isNullOrBlank() && songId.isNotBlank() -> "${songId}_$hash"
    songId.isNotBlank() -> "${source}_$songId"
    else -> "${source}_${(name + "_" + singer).hashCode().toUInt().toString(16)}"
}

private fun parseQualityArray(arr: JsonArray?): List<QualityItem> {
    if (arr == null) return emptyList()
    return arr.mapNotNull { elem ->
        val obj = elem as? JsonObject ?: return@mapNotNull null
        val type = obj["type"].asTextOrNull()?.takeIf { it.isNotBlank() } ?: return@mapNotNull null
        QualityItem(
            type = normalizeQualityType(type),
            size = obj["size"].asTextOrNull().orEmpty(),
            hash = obj["hash"].asTextOrNull(),
        )
    }
}

private fun parseQualityMap(obj: JsonObject?): Map<String, Map<String, String?>> {
    if (obj == null) return emptyMap()
    val result = LinkedHashMap<String, Map<String, String?>>(obj.size)
    for ((quality, value) in obj) {
        val inner = value as? JsonObject ?: continue
        val innerMap = LinkedHashMap<String, String?>(inner.size)
        for ((k, v) in inner) {
            innerMap[k] = v.asTextOrNull()
        }
        val key = normalizeQualityType(quality)
        val existing = result[key]
        if (existing == null) {
            result[key] = innerMap
        } else {
            val combined = LinkedHashMap(existing)
            innerMap.forEach { (k, v) -> if (combined[k].isNullOrBlank() && !v.isNullOrBlank()) combined[k] = v }
            result[key] = combined
        }
    }
    return result
}

internal fun parseTracksArray(array: JsonArray?, json: Json = syncProtocolJson): List<MusicInfo> =
    array?.mapNotNull { el -> (el as? JsonObject)?.let { parseFlexibleMusicInfo(it, json) } }.orEmpty()

internal fun encodeTracksArray(tracks: List<MusicInfo>, json: Json = syncProtocolJson): JsonArray =
    buildJsonArray { tracks.forEach { add(json.encodeToJsonElement(MusicInfo.serializer(), it)) } }

internal fun parseDislikeItems(array: JsonArray?): List<String> =
    array?.mapNotNull { el ->
        val obj = el as? JsonObject ?: return@mapNotNull el.asTextOrNull()?.trim()?.takeIf { it.isNotEmpty() }
        val name = obj["name"].asTextOrNull().orEmpty().trim()
        val singer = obj["singer"].asTextOrNull().orEmpty().trim()
        when {
            name.isNotEmpty() && singer.isNotEmpty() -> "$name@$singer"
            name.isNotEmpty() -> name
            singer.isNotEmpty() -> "@$singer"
            else -> null
        }
    }.orEmpty()

internal fun buildSyncListDataJson(all: List<Pair<UserPlaylist, List<MusicInfo>>>): JsonObject {
    var defaultTracks: List<MusicInfo> = emptyList()
    var loveTracks: List<MusicInfo> = emptyList()
    val userPlaylists = mutableListOf<Pair<UserPlaylist, List<MusicInfo>>>()
    for ((playlist, tracks) in all) {
        when (playlist.id) {
            PlaylistIds.DEFAULT -> defaultTracks = tracks
            PlaylistIds.LOVE -> loveTracks = tracks
            PlaylistIds.TEMP -> Unit
            else -> if (!playlist.isBuiltIn) userPlaylists.add(playlist to tracks)
        }
    }
    return buildJsonObject {
        put("defaultList", encodeTracksArray(defaultTracks))
        put("loveList", encodeTracksArray(loveTracks))
        put("userList", buildJsonArray {
            for ((pl, tracks) in userPlaylists) {
                add(buildJsonObject {
                    put("id", pl.id)
                    put("name", pl.name)
                    pl.source?.let { put("source", it) } ?: put("source", JsonNull)
                    pl.sourceListId?.let { put("sourceListId", it) } ?: put("sourceListId", JsonNull)
                    if (pl.updatedAt > 0L) put("locationUpdateTime", pl.updatedAt) else put("locationUpdateTime", JsonNull)
                    put("list", encodeTracksArray(tracks))
                })
            }
        })
    }
}

internal inline fun <T> reorderByIds(
    items: List<T>,
    ids: List<String>,
    position: Int,
    idOf: (T) -> String,
): List<T> {
    val idSet = ids.toHashSet()
    val byId = items.associateBy(idOf)
    val remaining = items.filterNot { idOf(it) in idSet }
    val moved = ids.mapNotNull { byId[it] }
    return remaining.toMutableList().apply { addAll(position.coerceIn(0, remaining.size), moved) }
}
