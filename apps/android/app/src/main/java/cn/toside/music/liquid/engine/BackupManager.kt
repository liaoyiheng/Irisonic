package cn.toside.music.liquid.engine

import android.content.Context
import android.net.Uri
import androidx.room.withTransaction
import cn.toside.music.liquid.data.MusicRepository
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.PlaylistIds
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.encodeToJsonElement
import kotlinx.serialization.json.put
import java.io.ByteArrayOutputStream
import java.nio.charset.StandardCharsets
import java.util.zip.GZIPOutputStream

internal data class ParsedPlaylist(
    val id: String,
    val name: String,
    val source: String? = null,
    val sourceListId: String? = null,
    val tracks: List<MusicInfo> = emptyList(),
)

internal data class ParsedBackup(
    val type: String,
    val playlists: List<ParsedPlaylist>,
    val dislikeRules: String? = null,
)

private val backupJson = Json {
    ignoreUnknownKeys = true
    isLenient = true
    coerceInputValues = true
}

private const val MAX_BACKUP_DECOMPRESSED_BYTES = 32 * 1024 * 1024

internal fun parseBackupPayload(rawBytes: ByteArray): ParsedBackup =
    parseBackupJson(decodePossiblyGzippedBackup(rawBytes))

internal fun parseBackupJson(text: String): ParsedBackup {
    val clean = text.removePrefix("\uFEFF").trim()
    val parsed = backupJson.parseToJsonElement(clean)
    val unwrapped = if (parsed is JsonPrimitive && parsed.isString) {
        backupJson.parseToJsonElement(parsed.content.removePrefix("\uFEFF").trim())
    } else {
        parsed
    }
    val root = unwrapped as? JsonObject
        ?: throw IllegalArgumentException("备份文件根节点必须是 JSON 对象")
    val type = root["type"].asTextOrNull().orEmpty()

    return when (type) {
        "playList_v2", "playList" -> ParsedBackup(
            type = type,
            playlists = parsePlaylistArray(root["data"] as? JsonArray),
        )
        "allData_v2", "allData" -> parseAllDataBackup(type, root)
        "playListPart", "playListPart_v2" -> ParsedBackup(
            type = type,
            playlists = listOfNotNull((root["data"] as? JsonObject)?.let { parsePlaylistObject(it) }),
        )
        "defautlList", "defaultList" -> ParsedBackup(
            type = type,
            playlists = listOfNotNull(parseNamedOrArrayPlaylist(root["data"], PlaylistIds.DEFAULT, "试听列表")),
        )
        "loveList" -> ParsedBackup(
            type = type,
            playlists = listOfNotNull(parseNamedOrArrayPlaylist(root["data"], PlaylistIds.LOVE, "我的收藏")),
        )
        "dislikeList" -> ParsedBackup(
            type = type,
            playlists = emptyList(),
            dislikeRules = extractDislikeRules(root["data"]) ?: extractDislikeRules(root["dislikeInfo"]),
        )
        else -> throw IllegalArgumentException("不支持的备份文件类型: ${type.ifBlank { "未知" }}")
    }
}

private fun decodePossiblyGzippedBackup(bytes: ByteArray): String {
    val isGzip = bytes.size >= 2 && bytes[0] == 0x1f.toByte() && bytes[1] == 0x8b.toByte()
    return if (isGzip) {
        gunzipUtf8Bounded(bytes, maxBytes = MAX_BACKUP_DECOMPRESSED_BYTES)
    } else {
        String(bytes, StandardCharsets.UTF_8)
    }
}

private fun parseAllDataBackup(type: String, root: JsonObject): ParsedBackup {
    val playlists = when (val playListEl = root["playList"]) {
        is JsonArray -> parsePlaylistArray(playListEl)
        is JsonObject -> buildList {
            parseNamedOrArrayPlaylist(playListEl["defaultList"], PlaylistIds.DEFAULT, "试听列表")?.let(::add)
            parseNamedOrArrayPlaylist(playListEl["loveList"], PlaylistIds.LOVE, "我的收藏")?.let(::add)
            addAll(parsePlaylistArray(playListEl["userList"] as? JsonArray))
        }
        else -> listOfNotNull(parseNamedOrArrayPlaylist(root["defaultList"], PlaylistIds.DEFAULT, "试听列表"))
    }
    return ParsedBackup(
        type = type,
        playlists = playlists,
        dislikeRules = extractDislikeRules(root["dislikeInfo"]),
    )
}

private fun parsePlaylistArray(array: JsonArray?): List<ParsedPlaylist> =
    array?.mapNotNull { el ->
        (el as? JsonObject)?.let { parsePlaylistObject(it) }?.takeIf { it.id != PlaylistIds.TEMP }
    }.orEmpty()

private fun parseNamedOrArrayPlaylist(
    element: JsonElement?,
    forcedId: String,
    defaultName: String,
): ParsedPlaylist? = when (element) {
    is JsonObject -> parsePlaylistObject(element, forcedId = forcedId, defaultName = defaultName)
    is JsonArray -> ParsedPlaylist(id = forcedId, name = defaultName, tracks = parseTracksArray(element, backupJson))
    else -> null
}

private fun parsePlaylistObject(
    obj: JsonObject,
    forcedId: String? = null,
    defaultName: String = "导入歌单",
): ParsedPlaylist? {
    val id = forcedId ?: obj["id"].asTextOrNull()?.takeIf { it.isNotBlank() } ?: return null
    if (id == PlaylistIds.TEMP) return null
    val name = obj["name"].asTextOrNull()?.takeIf { it.isNotBlank() } ?: defaultName
    return ParsedPlaylist(
        id = id,
        name = name,
        source = obj["source"].asTextOrNull(),
        sourceListId = obj["sourceListId"].asTextOrNull(),
        tracks = parseTracksArray(obj["list"] as? JsonArray, backupJson),
    )
}

private fun extractDislikeRules(el: JsonElement?): String? = when (el) {
    is JsonObject -> el["rules"].asTextOrNull()
    is JsonArray -> parseDislikeItems(el).joinToString("\n")
    else -> el.asTextOrNull()
}

/**
 * 100% 兼容原版洛雪 .lxmc (GZIP/JSON) 与 .json 备份文件的导入/导出管理器。
 * 支持 playList_v2 / playList / allData_v2 / allData / playListPart / playListPart_v2 / defautlList / defaultList / loveList / dislikeList。
 */
class BackupManager(
    private val context: Context,
    private val repository: MusicRepository,
) {
    data class ImportSummary(
        val playlistCount: Int,
        val trackCount: Int,
    )

    suspend fun exportPlaylistsToUri(uri: Uri, compressGzip: Boolean = true): ImportSummary = withContext(Dispatchers.IO) {
        val all = repository.getAllPlaylistsWithTracks()
        var totalTracks = 0
        val dataArr = buildJsonArray {
            all.forEach { (playlist, tracks) ->
                totalTracks += tracks.size
                add(buildJsonObject {
                    put("id", playlist.id)
                    put("name", playlist.name)
                    playlist.source?.let { put("source", it) }
                    playlist.sourceListId?.let { put("sourceListId", it) }
                    put("list", buildJsonArray {
                        tracks.forEach { t -> add(backupJson.encodeToJsonElement(t)) }
                    })
                })
            }
        }
        val root = buildJsonObject {
            put("type", "playList_v2")
            put("data", dataArr)
        }.toString()

        val rawBytes = root.toByteArray(StandardCharsets.UTF_8)
        val outBytes = if (compressGzip) {
            ByteArrayOutputStream().use { bos ->
                GZIPOutputStream(bos).use { it.write(rawBytes) }
                bos.toByteArray()
            }
        } else rawBytes

        context.contentResolver.openOutputStream(uri)?.use { it.write(outBytes) }
            ?: throw IllegalStateException("无法写入目标文件")
        AppLogger.info("Backup", "导出歌单成功: ${all.size} 个歌单, $totalTracks 首歌曲")
        ImportSummary(all.size, totalTracks)
    }

    suspend fun importFromUri(uri: Uri): ImportSummary = withContext(Dispatchers.IO) {
        val rawBytes = context.contentResolver.openInputStream(uri)?.use { it.readBytes() }
            ?: throw IllegalStateException("无法读取所选文件")
        val parsed = parseBackupPayload(rawBytes)

        var importedPlaylists = 0
        var importedTracks = 0

        repository.db.withTransaction {
            for (playlist in parsed.playlists) {
                if (playlist.id == PlaylistIds.TEMP) continue
                when (playlist.id) {
                    PlaylistIds.DEFAULT, PlaylistIds.LOVE -> {
                        repository.addTracksToPlaylist(playlist.id, playlist.tracks)
                    }
                    else -> {
                        val existing = repository.db.playlistDao().getPlaylist(playlist.id)
                        if (existing != null) {
                            repository.addTracksToPlaylist(playlist.id, playlist.tracks)
                        } else {
                            repository.createPlaylist(
                                name = playlist.name,
                                tracks = playlist.tracks,
                                source = playlist.source,
                                sourceListId = playlist.sourceListId,
                                explicitId = playlist.id,
                            )
                        }
                    }
                }
                importedPlaylists++
                importedTracks += playlist.tracks.size
            }

            parsed.dislikeRules?.takeIf { it.isNotBlank() }?.let {
                repository.saveDislikeRulesText(it)
            }
        }

        AppLogger.info("Backup", "导入备份成功 (${parsed.type}): $importedPlaylists 个歌单, $importedTracks 首歌曲")
        ImportSummary(importedPlaylists, importedTracks)
    }
}
