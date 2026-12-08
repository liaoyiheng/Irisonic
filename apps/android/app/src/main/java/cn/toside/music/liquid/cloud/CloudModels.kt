package cn.toside.music.liquid.cloud

import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.MusicMeta
import cn.toside.music.liquid.data.model.MusicSources
import cn.toside.music.liquid.data.model.QualityItem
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
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import java.util.Locale

const val DEFAULT_CLOUD_SERVER_URL = "https://irisonic.novelver.xyz"

val cloudJson: Json = Json {
    ignoreUnknownKeys = true
    isLenient = true
    coerceInputValues = true
    encodeDefaults = true
}

data class CloudUser(
    val id: String,
    val username: String,
    val nickname: String,
    val avatarUrl: String? = null,
    val role: String = "member",
)

data class CloudGroup(
    val id: String,
    val name: String,
    val description: String = "",
    val members: List<CloudUser> = emptyList(),
)

data class CloudSession(
    val id: String,
    val deviceId: String,
    val deviceName: String,
    val platform: String,
    val isCurrent: Boolean = false,
    val lastActiveAt: Long = 0L,
    val createdAt: Long = 0L,
)

data class CloudSourceItem(
    val id: String,
    val name: String,
    val version: String = "",
    val description: String = "",
    val author: String = "",
    val scriptHash: String = "",
    val scope: String = "global",
    val updatedAt: Long = 0L,
    val active: Boolean = false,
    val downloading: Boolean = false,
)

data class CloudInboxShare(
    val deliveryId: String,
    val shareId: String,
    val shareType: String,
    val title: String,
    val message: String = "",
    val payloadJson: String = "{}",
    val playlistMode: String = "snapshot",
    val sender: CloudUser,
    val targetType: String = "user",
    val groupId: String? = null,
    val groupName: String? = null,
    val readAt: Long? = null,
    val reactedAt: Long? = null,
    val createdAt: Long = 0L,
    val trackPreview: MusicInfo? = null,
    val tracksPreview: List<MusicInfo> = emptyList(),
)

data class CloudSentRecipient(
    val user: CloudUser,
    val groupName: String? = null,
    val readAt: Long? = null,
    val reactedAt: Long? = null,
)

data class CloudSentShare(
    val id: String,
    val shareType: String,
    val title: String,
    val message: String = "",
    val playlistMode: String = "snapshot",
    val revokedAt: Long? = null,
    val createdAt: Long = 0L,
    val recipients: List<CloudSentRecipient> = emptyList(),
    val tracksPreview: List<MusicInfo> = emptyList(),
)

data class CloudHandoffState(
    val deviceId: String,
    val deviceName: String,
    val platform: String,
    val track: MusicInfo,
    val positionMs: Long,
    val durationMs: Long,
    val isPlaying: Boolean,
    val queuePreview: List<MusicInfo> = emptyList(),
    val updatedAt: Long = 0L,
)

data class CloudAccountUiState(
    val serverUrl: String = DEFAULT_CLOUD_SERVER_URL,
    val loggedIn: Boolean = false,
    val busy: Boolean = false,
    val error: String? = null,
    val user: CloudUser? = null,
    val wsConnected: Boolean = false,
    val syncStatus: String = "idle",
    val lastSyncedAt: Long = 0L,
    val mergePromptPending: Boolean = false,
    val localMergeCount: Int = 0,
)

sealed interface CloudShareTarget {
    data class Track(val track: MusicInfo, val groupId: String? = null, val userId: String? = null) : CloudShareTarget
    data class Playlist(val title: String, val tracks: List<MusicInfo>, val playlistId: String? = null) : CloudShareTarget
}

data class CloudAuthResult(val accessToken: String, val refreshToken: String, val expiresIn: Long, val user: CloudUser)

data class CloudSourceScript(
    val id: String,
    val name: String,
    val version: String,
    val description: String,
    val author: String,
    val scriptHash: String,
    val scriptContent: String,
    val updatedAt: Long,
)

data class CloudSyncItem(
    val entityType: String,
    val entityId: String,
    val cursor: Long = 0L,
    val payload: JsonElement? = null,
    val version: Long = 1L,
    val deleted: Boolean = false,
    val deletedAt: Long? = null,
    val updatedAt: Long = 0L,
)

data class CloudSyncResponse(val cursor: Long, val items: List<CloudSyncItem>, val hasMore: Boolean = false)

data class CloudWsEvent(val event: String, val data: JsonObject)

fun normalizeCloudServerUrl(raw: String): String {
    val trimmed = raw.trim().trimEnd('/')
    if (trimmed.isBlank()) return DEFAULT_CLOUD_SERVER_URL
    return if (trimmed.startsWith("http://", true) || trimmed.startsWith("https://", true)) trimmed else "https://$trimmed"
}

fun resolveCloudAvatarUrl(serverUrl: String, rawAvatarUrl: String?): String? {
    val value = rawAvatarUrl?.trim().orEmpty()
    if (value.isBlank()) return null
    if (value.startsWith("http://", true) || value.startsWith("https://", true)) return value
    val base = normalizeCloudServerUrl(serverUrl)
    return if (value.startsWith("/")) "$base$value" else "$base/$value"
}

fun parseCloudIntervalToMs(interval: String?): Long {
    val trimmed = interval?.trim().orEmpty()
    if (trimmed.isBlank()) return 0L
    val parts = trimmed.split(':')
    if (parts.size !in 2..3) return 0L
    var totalSeconds = 0L
    for (part in parts) {
        val number = part.trim().toLongOrNull() ?: return 0L
        val maxSeconds = Long.MAX_VALUE / 1_000L
        if (number !in 0L..maxSeconds || totalSeconds > (maxSeconds - number) / 60L) return 0L
        totalSeconds = totalSeconds * 60L + number
    }
    return totalSeconds * 1_000L
}

fun formatCloudDurationMs(durationMs: Long): String {
    if (durationMs <= 0L) return ""
    val totalSeconds = durationMs / 1_000L
    return String.format(Locale.US, "%02d:%02d", totalSeconds / 60L, totalSeconds % 60L)
}

fun MusicInfo.toCloudTrackJson(): JsonObject {
    val src = source.trim().lowercase(Locale.US).ifBlank { MusicSources.WY }
    val sId = meta.songId.trim().ifBlank { id.removePrefix("${src}_") }
    val resolvedId = id.trim().ifBlank { "${src}_${sId}" }
    val durationMs = parseCloudIntervalToMs(interval)
    val resolvedInterval = interval?.trim()?.takeIf { it.isNotBlank() } ?: formatCloudDurationMs(durationMs)
    return buildJsonObject {
        put("id", resolvedId)
        put("source", src)
        put("songId", sId)
        put("name", name)
        put("singer", singer)
        put("albumName", meta.albumName)
        put("albumId", meta.albumId.orEmpty())
        put("interval", resolvedInterval)
        put("durationMs", durationMs)
        put("picUrl", meta.picUrl.orEmpty())
        put("hash", meta.hash.orEmpty())
        put("strMediaMid", meta.strMediaMid.orEmpty())
        put("albumMid", meta.albumMid.orEmpty())
        put("copyrightId", meta.copyrightId.orEmpty())
        put("lrcUrl", meta.lrcUrl.orEmpty())
        put("mrcUrl", meta.mrcUrl.orEmpty())
        put("trcUrl", meta.trcUrl.orEmpty())
        put("qualitys", buildJsonArray {
            meta.qualitys.forEach { q ->
                add(buildJsonObject {
                    put("type", q.type)
                    put("size", q.size)
                    q.hash?.takeIf { it.isNotBlank() }?.let { put("hash", it) }
                })
            }
        })
        put("qualityMap", buildJsonObject {
            meta.qualityMap.forEach { (qKey, entry) ->
                put(qKey, buildJsonObject {
                    entry.forEach { (k, v) -> if (v == null) put(k, JsonNull) else put(k, v) }
                })
            }
        })
    }
}

fun cloudTrackJsonToMusicInfo(obj: JsonObject): MusicInfo {
    val nestedMeta = obj["meta"] as? JsonObject
    val source = (obj.str("source").ifBlank { nestedMeta?.str("source").orEmpty() }).lowercase(Locale.US).ifBlank { MusicSources.WY }
    val rawId = obj.str("id")
    val songId = obj.str("songId").ifBlank { nestedMeta?.str("songId").orEmpty() }
        .ifBlank { rawId.removePrefix("${source}_") }
    val id = rawId.ifBlank { if (songId.isNotBlank()) "${source}_${songId}" else "" }
    val rawInterval = obj.str("interval")
    val durationMs = obj.longVal("durationMs")
    val interval = rawInterval.ifBlank { if (durationMs > 0L) formatCloudDurationMs(durationMs) else "" }

    val qualityArray = (obj["qualitys"] as? JsonArray) ?: (nestedMeta?.get("qualitys") as? JsonArray)
    val qualitys = qualityArray?.mapNotNull { el ->
        val item = el as? JsonObject ?: return@mapNotNull null
        val type = item.str("type").ifBlank { return@mapNotNull null }
        QualityItem(type = type, size = item.str("size"), hash = item.strOrNull("hash"))
    }.orEmpty()

    val rawQMap = (obj["qualityMap"] as? JsonObject) ?: (obj["_qualitys"] as? JsonObject)
        ?: (nestedMeta?.get("_qualitys") as? JsonObject) ?: (nestedMeta?.get("qualityMap") as? JsonObject)
    val qualityMap = buildMap<String, Map<String, String?>> {
        rawQMap?.forEach { (qKey, value) ->
            val inner = value as? JsonObject ?: return@forEach
            put(qKey, inner.mapValues { (_, v) -> (v as? JsonPrimitive)?.takeUnless { it is JsonNull }?.contentOrNull })
        }
    }

    fun pick(key: String): String = obj.str(key).ifBlank { nestedMeta?.str(key).orEmpty() }
    fun pickOrNull(key: String): String? = pick(key).takeIf { it.isNotBlank() }

    return MusicInfo(
        id = id,
        name = obj.str("name"),
        singer = obj.str("singer"),
        source = source,
        interval = interval.ifBlank { null },
        meta = MusicMeta(
            songId = songId,
            albumName = pick("albumName"),
            picUrl = pickOrNull("picUrl"),
            qualitys = qualitys,
            qualityMap = qualityMap,
            albumId = pickOrNull("albumId"),
            hash = pickOrNull("hash"),
            strMediaMid = pickOrNull("strMediaMid"),
            albumMid = pickOrNull("albumMid"),
            copyrightId = pickOrNull("copyrightId"),
            lrcUrl = pickOrNull("lrcUrl"),
            mrcUrl = pickOrNull("mrcUrl"),
            trcUrl = pickOrNull("trcUrl"),
        ),
    )
}

fun CloudUser.toStoredJson(): String = buildJsonObject {
    put("id", id); put("username", username); put("nickname", nickname)
    avatarUrl?.let { put("avatar_url", it) }; put("role", role)
}.toString()

fun parseStoredCloudUser(raw: String, serverUrl: String): CloudUser? =
    raw.takeIf { it.isNotBlank() }?.let { runCatching { parseCloudUser(cloudJson.parseToJsonElement(it).jsonObject, serverUrl) }.getOrNull() }

fun parseCloudUser(obj: JsonObject, serverUrl: String): CloudUser = CloudUser(
    id = obj.str("id"),
    username = obj.str("username"),
    nickname = obj.str("nickname").ifBlank { obj.str("username") },
    avatarUrl = resolveCloudAvatarUrl(serverUrl, obj.strOrNull("avatar_url") ?: obj.strOrNull("avatarUrl")),
    role = obj.str("role").ifBlank { "member" },
)

fun parseCloudAuthResult(obj: JsonObject, serverUrl: String): CloudAuthResult = CloudAuthResult(
    accessToken = obj.str("access_token"),
    refreshToken = obj.str("refresh_token"),
    expiresIn = obj.longVal("expires_in"),
    user = parseCloudUser(obj["user"]?.jsonObject ?: JsonObject(emptyMap()), serverUrl),
)

fun parseCloudSession(obj: JsonObject): CloudSession = CloudSession(
    id = obj.str("id"),
    deviceId = obj.str("device_id"),
    deviceName = obj.str("device_name"),
    platform = obj.str("platform"),
    isCurrent = obj.boolVal("is_current"),
    lastActiveAt = obj.longVal("last_active_at"),
    createdAt = obj.longVal("created_at"),
)

fun parseCloudGroup(obj: JsonObject, serverUrl: String): CloudGroup = CloudGroup(
    id = obj.str("id"),
    name = obj.str("name"),
    description = obj.str("description"),
    members = (obj["members"] as? JsonArray)?.mapNotNull { (it as? JsonObject)?.let { u -> parseCloudUser(u, serverUrl) } }.orEmpty(),
)

fun parseCloudSourceItem(obj: JsonObject, activeCloudSourceId: String? = null): CloudSourceItem {
    val id = obj.str("id")
    return CloudSourceItem(
        id = id,
        name = obj.str("name"),
        version = obj.str("version"),
        description = obj.str("description"),
        author = obj.str("author"),
        scriptHash = obj.str("script_hash"),
        scope = obj.str("scope").ifBlank { "global" },
        updatedAt = obj.longVal("updated_at"),
        active = id.isNotBlank() && id == activeCloudSourceId,
    )
}

fun parseCloudSourceScript(obj: JsonObject): CloudSourceScript = CloudSourceScript(
    id = obj.str("id"),
    name = obj.str("name"),
    version = obj.str("version"),
    description = obj.str("description"),
    author = obj.str("author"),
    scriptHash = obj.str("script_hash"),
    scriptContent = obj.str("script_content"),
    updatedAt = obj.longVal("updated_at"),
)

fun parseCloudSyncItem(obj: JsonObject): CloudSyncItem = CloudSyncItem(
    entityType = obj.str("entity_type"),
    entityId = obj.str("entity_id"),
    cursor = obj.longVal("cursor"),
    payload = obj["payload"]?.takeUnless { it is JsonNull },
    version = obj.longVal("version", 1L),
    deleted = obj.boolVal("deleted") || obj.longOrNull("deleted_at") != null,
    deletedAt = obj.longOrNull("deleted_at"),
    updatedAt = obj.longVal("updated_at"),
)

fun parseCloudSyncResponse(obj: JsonObject): CloudSyncResponse = CloudSyncResponse(
    cursor = obj.longOrNull("cursor") ?: obj.longOrNull("last_cursor") ?: obj.longOrNull("next_cursor") ?: 0L,
    items = extractJsonArray(obj, "items", "changes", "applied").map(::parseCloudSyncItem),
    hasMore = obj.boolVal("has_more"),
)

private fun cloudSharePayloadObject(rawPayload: JsonElement?): JsonObject? = when (rawPayload) {
    is JsonObject -> rawPayload
    is JsonPrimitive -> rawPayload.contentOrNull?.takeIf { it.isNotBlank() }?.let {
        runCatching { cloudJson.parseToJsonElement(it) as? JsonObject }.getOrNull()
    }
    else -> null
}

private fun cloudSharePreviewTracks(payload: JsonObject?, shareType: String): List<MusicInfo> {
    if (shareType == "playlist") {
        val tracks = (payload?.get("tracks") as? JsonArray)
            ?: (payload?.get("list") as? JsonArray)
            ?: (payload?.get("items") as? JsonArray)
        return tracks?.mapNotNull { (it as? JsonObject)?.let(::cloudTrackJsonToMusicInfo) }.orEmpty()
    }
    val track = (payload?.get("track") as? JsonObject)
        ?: payload?.takeIf { it.containsKey("name") || it.containsKey("songId") || it.containsKey("id") }
    return listOfNotNull(track?.let(::cloudTrackJsonToMusicInfo))
}

fun parseCloudInboxShare(obj: JsonObject, serverUrl: String): CloudInboxShare {
    val shareType = obj.str("share_type").ifBlank { "track" }
    val rawPayload = obj["payload"] ?: obj["payload_json"]
    val payloadObj = cloudSharePayloadObject(rawPayload)
    val payloadJson = payloadObj?.toString() ?: (rawPayload as? JsonPrimitive)?.contentOrNull?.ifBlank { null } ?: "{}"
    val tracksPreview = cloudSharePreviewTracks(payloadObj, shareType)
    val trackPreview = tracksPreview.firstOrNull()
    return CloudInboxShare(
        deliveryId = obj.str("delivery_id").ifBlank { obj.str("id") },
        shareId = obj.str("share_id"),
        shareType = shareType,
        title = obj.str("title").ifBlank { trackPreview?.name.orEmpty() },
        message = obj.str("message"),
        payloadJson = payloadJson,
        playlistMode = obj.str("playlist_mode").ifBlank { "snapshot" },
        sender = parseCloudUser((obj["sender"] as? JsonObject) ?: JsonObject(emptyMap()), serverUrl),
        targetType = obj.str("target_type").ifBlank { "user" },
        groupId = obj.strOrNull("group_id"),
        groupName = obj.strOrNull("group_name"),
        readAt = obj.longOrNull("read_at"),
        reactedAt = obj.longOrNull("reacted_at"),
        createdAt = obj.longVal("created_at"),
        trackPreview = trackPreview,
        tracksPreview = tracksPreview,
    )
}

fun parseCloudSentShare(obj: JsonObject, serverUrl: String): CloudSentShare = CloudSentShare(
    id = obj.str("id"),
    shareType = obj.str("share_type").ifBlank { "track" },
    title = obj.str("title"),
    message = obj.str("message"),
    playlistMode = obj.str("playlist_mode").ifBlank { "snapshot" },
    revokedAt = obj.longOrNull("revoked_at"),
    createdAt = obj.longVal("created_at"),
    tracksPreview = cloudSharePreviewTracks(
        cloudSharePayloadObject(obj["payload"] ?: obj["payload_json"]),
        obj.str("share_type").ifBlank { "track" },
    ).filter { it.id.isNotBlank() },
    recipients = extractJsonArray(obj, "recipients", "deliveries").map { item ->
        val userObj = (item["user"] as? JsonObject) ?: (item["recipient"] as? JsonObject) ?: item
        CloudSentRecipient(
            user = parseCloudUser(userObj, serverUrl),
            groupName = item.strOrNull("group_name"),
            readAt = item.longOrNull("read_at"),
            reactedAt = item.longOrNull("reacted_at"),
        )
    },
)

fun parseCloudHandoffState(root: JsonObject): CloudHandoffState? {
    val obj = when {
        root.containsKey("state") -> root["state"] as? JsonObject ?: return null
        root.containsKey("handoff") -> root["handoff"] as? JsonObject ?: return null
        else -> root
    }
    val track = (obj["track"] as? JsonObject)?.let(::cloudTrackJsonToMusicInfo) ?: return null
    if (track.id.isBlank() && track.name.isBlank()) return null
    val queue = (obj["queue_preview"] as? JsonArray)?.mapNotNull { (it as? JsonObject)?.let(::cloudTrackJsonToMusicInfo) }.orEmpty()
    return CloudHandoffState(
        deviceId = obj.str("device_id"),
        deviceName = obj.str("device_name"),
        platform = obj.str("platform"),
        track = track,
        positionMs = obj.longVal("position_ms"),
        durationMs = obj.longVal("duration_ms"),
        isPlaying = obj.boolVal("is_playing"),
        queuePreview = queue,
        updatedAt = obj.longVal("updated_at"),
    )
}

fun parseCloudWsEvent(raw: String): CloudWsEvent? = runCatching {
    val obj = cloudJson.parseToJsonElement(raw) as? JsonObject ?: return null
    val event = obj.str("event").ifBlank { return null }
    CloudWsEvent(event = event, data = obj["data"] as? JsonObject ?: JsonObject(emptyMap()))
}.getOrNull()

fun extractJsonArray(element: JsonElement?, vararg keys: String): List<JsonObject> {
    val array = when (element) {
        is JsonArray -> element
        is JsonObject -> keys.firstNotNullOfOrNull { element[it] as? JsonArray }
        else -> null
    } ?: return emptyList()
    return array.mapNotNull { it as? JsonObject }
}

internal fun JsonObject.str(key: String): String =
    (this[key] as? JsonPrimitive)?.takeUnless { it is JsonNull }?.contentOrNull?.trim().orEmpty()

internal fun JsonObject.strOrNull(key: String): String? = str(key).takeIf { it.isNotBlank() }

internal fun JsonObject.longOrNull(key: String): Long? {
    val prim = (this[key] as? JsonPrimitive)?.takeUnless { it is JsonNull } ?: return null
    return prim.longOrNull ?: prim.doubleOrNull?.toLong() ?: prim.contentOrNull?.toLongOrNull()
}

internal fun JsonObject.longVal(key: String, default: Long = 0L): Long = longOrNull(key) ?: default

internal fun JsonObject.boolVal(key: String, default: Boolean = false): Boolean {
    val prim = (this[key] as? JsonPrimitive)?.takeUnless { it is JsonNull } ?: return default
    return prim.booleanOrNull ?: prim.contentOrNull?.equals("true", ignoreCase = true) ?: default
}
