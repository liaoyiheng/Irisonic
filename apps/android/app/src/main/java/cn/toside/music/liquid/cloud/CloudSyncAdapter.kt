package cn.toside.music.liquid.cloud

import androidx.room.withTransaction
import cn.toside.music.liquid.crypto.CryptoUtils
import cn.toside.music.liquid.data.MusicRepository
import cn.toside.music.liquid.data.db.PlaylistEntity
import cn.toside.music.liquid.data.db.UserApiScriptEntity
import cn.toside.music.liquid.data.model.AudioQuality
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.PlayMode
import cn.toside.music.liquid.data.model.PlaylistIds
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.util.concurrent.atomic.AtomicBoolean

data class LocalSyncEntity(
    val entityType: String,
    val entityId: String,
    val payload: JsonObject,
    val contentHash: String,
    val updatedAt: Long,
) {
    val compositeKey: String get() = "$entityType:$entityId"
}

data class LocalSyncSnapshot(
    val entities: Map<String, LocalSyncEntity>,
    val mergeableItemCount: Int,
) {
    val hashMap: Map<String, String> get() = entities.mapValues { it.value.contentHash }
}

class CloudSyncAdapter(
    private val musicRepository: MusicRepository,
) {
    private val applyingRemote = AtomicBoolean(false)

    val isApplyingRemote: Boolean get() = applyingRemote.get()

    suspend fun countLocalMergeableItems(): Int = buildLocalSnapshot().mergeableItemCount

    suspend fun buildLocalSnapshot(): LocalSyncSnapshot = withContext(Dispatchers.IO) {
        val entities = LinkedHashMap<String, LocalSyncEntity>()
        val allPlaylists = musicRepository.getAllPlaylistsWithTracks()
        var mergeableCount = 0

        for ((playlist, tracks) in allPlaylists) {
            when {
                playlist.id == PlaylistIds.LOVE -> {
                    for (track in tracks) {
                        if (track.id.isBlank()) continue
                        val payload = track.toCloudTrackJson()
                        val entity = LocalSyncEntity(
                            entityType = ENTITY_FAVORITE,
                            entityId = track.id,
                            payload = payload,
                            contentHash = CryptoUtils.md5(payload.toString()),
                            updatedAt = playlist.updatedAt,
                        )
                        entities[entity.compositeKey] = entity
                        mergeableCount++
                    }
                }

                playlist.isBuiltIn -> Unit

                !playlist.source.isNullOrBlank() && !playlist.sourceListId.isNullOrBlank() -> {
                    // NEVER sync leaderboard:* as favorite online playlist!
                    if (playlist.sourceListId.startsWith(LEADERBOARD_PREFIX)) continue
                    val entityId = "$SONGLIST_PREFIX${playlist.source}:${playlist.sourceListId}"
                    val payload = buildJsonObject {
                        put("id", entityId)
                        put("source", playlist.source)
                        put("sourceListId", playlist.sourceListId)
                        put("name", playlist.name)
                        put("coverUrl", playlist.coverUrl.orEmpty())
                        put("updatedAt", playlist.updatedAt)
                        put("tracks", JsonArray(tracks.map { it.toCloudTrackJson() }))
                    }
                    val entity = LocalSyncEntity(
                        entityType = ENTITY_ONLINE_PLAYLIST,
                        entityId = entityId,
                        payload = payload,
                        contentHash = CryptoUtils.md5(payload.toString()),
                        updatedAt = playlist.updatedAt,
                    )
                    entities[entity.compositeKey] = entity
                    mergeableCount++
                }

                else -> {
                    val payload = buildJsonObject {
                        put("id", playlist.id)
                        put("name", playlist.name)
                        put("coverUrl", playlist.coverUrl.orEmpty())
                        put("position", playlist.position)
                        put("updatedAt", playlist.updatedAt)
                        put("tracks", JsonArray(tracks.map { it.toCloudTrackJson() }))
                    }
                    val entity = LocalSyncEntity(
                        entityType = ENTITY_PLAYLIST,
                        entityId = playlist.id,
                        payload = payload,
                        contentHash = CryptoUtils.md5(payload.toString()),
                        updatedAt = playlist.updatedAt,
                    )
                    entities[entity.compositeKey] = entity
                    mergeableCount++
                }
            }
        }

        val prefsPayload = buildPreferencesPayload()
        val prefsEntity = LocalSyncEntity(
            entityType = ENTITY_PREFERENCES,
            entityId = PREFS_ENTITY_ID,
            payload = prefsPayload,
            contentHash = CryptoUtils.md5(prefsPayload.toString()),
            updatedAt = System.currentTimeMillis(),
        )
        entities[prefsEntity.compositeKey] = prefsEntity

        LocalSyncSnapshot(entities = entities, mergeableItemCount = mergeableCount)
    }

    suspend fun buildFullPushItems(): Pair<List<JsonObject>, LocalSyncSnapshot> {
        val snapshot = buildLocalSnapshot()
        val items = snapshot.entities.values.map { entity ->
            buildJsonObject {
                put("entity_type", entity.entityType)
                put("entity_id", entity.entityId)
                put("payload", entity.payload)
                put("deleted", false)
                put("updated_at", entity.updatedAt)
            }
        }
        return items to snapshot
    }

    suspend fun buildIncrementalDiff(previousHashes: Map<String, String>): Pair<List<JsonObject>, LocalSyncSnapshot> {
        val snapshot = buildLocalSnapshot()
        val now = System.currentTimeMillis()
        val changes = ArrayList<JsonObject>()

        for ((key, entity) in snapshot.entities) {
            if (previousHashes[key] != entity.contentHash) {
                changes += buildJsonObject {
                    put("entity_type", entity.entityType)
                    put("entity_id", entity.entityId)
                    put("payload", entity.payload)
                    put("deleted", false)
                    put("updated_at", now)
                }
            }
        }

        for (oldKey in previousHashes.keys) {
            if (oldKey !in snapshot.entities) {
                val sep = oldKey.indexOf(':')
                if (sep <= 0) continue
                val entityType = oldKey.substring(0, sep)
                val entityId = oldKey.substring(sep + 1)
                changes += buildJsonObject {
                    put("entity_type", entityType)
                    put("entity_id", entityId)
                    put("payload", JsonNull)
                    put("deleted", true)
                    put("updated_at", now)
                }
            }
        }

        return changes to snapshot
    }

    suspend fun applyIncrementalPull(items: List<CloudSyncItem>, outgoingHashes: Map<String, String>): Map<String, String> {
        if (items.isEmpty()) return outgoingHashes
        val beforePull = buildLocalSnapshot().hashMap
        val applicable = items.filter { item ->
            val key = "${item.entityType}:${item.entityId}"
            beforePull[key] == outgoingHashes[key]
        }
        applyRemoteItems(applicable)
        val afterPull = buildLocalSnapshot().hashMap
        return outgoingHashes.toMutableMap().apply {
            for (item in applicable) {
                val key = "${item.entityType}:${item.entityId}"
                val hash = afterPull[key]
                if (hash == null) remove(key) else put(key, hash)
            }
        }
    }

    suspend fun applyRemoteItems(items: List<CloudSyncItem>, replaceLocal: Boolean = false) =
        withContext(Dispatchers.IO) {
            applyingRemote.set(true)
            try {
                musicRepository.db.withTransaction {
                    if (replaceLocal) clearSyncableLocalLibrary()
                    for (item in items) {
                        when (item.entityType) {
                            ENTITY_FAVORITE -> applyFavoriteItem(item)
                            ENTITY_PLAYLIST -> applyCustomPlaylistItem(item)
                            ENTITY_ONLINE_PLAYLIST -> applyOnlinePlaylistItem(item)
                        }
                    }
                }
                items.lastOrNull { it.entityType == ENTITY_PREFERENCES }?.let { applyPreferencesItem(it) }
            } finally {
                applyingRemote.set(false)
            }
        }

    // ---- Cloud Sources ----

    fun activeCloudSourceId(): String? {
        val activeId = musicRepository.settingsStore.settings.value.activeUserApiId ?: return null
        return if (activeId.startsWith(CLOUD_SOURCE_PREFIX)) activeId.removePrefix(CLOUD_SOURCE_PREFIX) else null
    }

    suspend fun installedCloudSourceHash(cloudSourceId: String): String? = withContext(Dispatchers.IO) {
        val script = musicRepository.db.userApiDao().getScript("$CLOUD_SOURCE_PREFIX$cloudSourceId")
        script?.homepage?.takeIf { it.startsWith(CLOUD_HASH_PREFIX) }?.removePrefix(CLOUD_HASH_PREFIX)
    }

    suspend fun installAndActivateCloudSource(script: CloudSourceScript) = withContext(Dispatchers.IO) {
        val localId = "$CLOUD_SOURCE_PREFIX${script.id}"
        val entity = UserApiScriptEntity(
            id = localId,
            name = script.name.ifBlank { "云端音源" },
            description = script.description,
            version = script.version,
            author = script.author,
            homepage = "$CLOUD_HASH_PREFIX${script.scriptHash}",
            script = script.scriptContent,
            enabled = true,
            createdAt = script.updatedAt.takeIf { it > 0L } ?: System.currentTimeMillis(),
        )
        musicRepository.db.userApiDao().upsert(entity)
        musicRepository.activateUserApiScript(localId)
    }

    // ---- Apply Helpers ----

    private suspend fun clearSyncableLocalLibrary() {
        val dao = musicRepository.db.playlistDao()
        dao.clearPlaylistTracks(PlaylistIds.LOVE)
        for (playlist in dao.getAllPlaylists()) {
            if (playlist.isBuiltIn) continue
            if (playlist.sourceListId?.startsWith(LEADERBOARD_PREFIX) == true) continue
            dao.clearPlaylistTracks(playlist.id)
            dao.deleteCustomPlaylist(playlist.id)
        }
    }

    private suspend fun applyFavoriteItem(item: CloudSyncItem) {
        if (item.deleted) {
            musicRepository.removeTracksFromPlaylist(PlaylistIds.LOVE, listOf(item.entityId))
            return
        }
        val payloadObj = item.payload as? JsonObject ?: return
        val trackObj = (payloadObj["track"] as? JsonObject) ?: payloadObj
        val track = cloudTrackJsonToMusicInfo(trackObj)
        if (track.id.isBlank()) return
        musicRepository.addTracksToPlaylist(PlaylistIds.LOVE, listOf(track))
    }

    private suspend fun applyCustomPlaylistItem(item: CloudSyncItem) {
        if (item.entityId == PlaylistIds.DEFAULT || item.entityId == PlaylistIds.LOVE) return
        if (item.deleted) {
            musicRepository.deletePlaylist(item.entityId)
            return
        }
        val obj = item.payload as? JsonObject ?: return
        val dao = musicRepository.db.playlistDao()
        val existing = dao.getPlaylist(item.entityId)
        val tracks = parseTracksArray(obj["tracks"] as? JsonArray)
        val coverUrl = obj.strOrNull("coverUrl") ?: tracks.firstOrNull()?.picUrl ?: existing?.coverUrl
        val position = obj.longOrNull("position")?.toInt()
            ?: existing?.position
            ?: (dao.getAllPlaylists().size + 1)
        dao.upsertPlaylist(
            PlaylistEntity(
                id = item.entityId,
                name = obj.str("name").ifBlank { existing?.name ?: "云端歌单" },
                isBuiltIn = false,
                source = null,
                sourceListId = null,
                coverUrl = coverUrl,
                position = position,
                updatedAt = item.updatedAt.takeIf { it > 0L } ?: System.currentTimeMillis(),
            ),
        )
        musicRepository.replacePlaylistTracks(item.entityId, tracks)
    }

    private suspend fun applyOnlinePlaylistItem(item: CloudSyncItem) {
        val dao = musicRepository.db.playlistDao()
        val obj = item.payload as? JsonObject
        val (parsedSource, parsedListId) = parseOnlinePlaylistIdentity(item.entityId, obj)
        if (parsedListId.startsWith(LEADERBOARD_PREFIX)) return

        val existing = dao.getAllPlaylists().firstOrNull { p ->
            !p.isBuiltIn && (
                p.id == item.entityId ||
                    (parsedSource.isNotBlank() && parsedListId.isNotBlank() &&
                        p.source == parsedSource && p.sourceListId == parsedListId)
                )
        }

        if (item.deleted) {
            if (existing != null) musicRepository.deletePlaylist(existing.id)
            return
        }
        if (obj == null || parsedSource.isBlank() || parsedListId.isBlank()) return

        val localId = existing?.id ?: item.entityId
        val tracks = parseTracksArray(obj["tracks"] as? JsonArray)
        val coverUrl = obj.strOrNull("coverUrl") ?: tracks.firstOrNull()?.picUrl ?: existing?.coverUrl
        dao.upsertPlaylist(
            PlaylistEntity(
                id = localId,
                name = obj.str("name").ifBlank { existing?.name ?: "在线歌单" },
                isBuiltIn = false,
                source = parsedSource,
                sourceListId = parsedListId,
                coverUrl = coverUrl,
                position = existing?.position ?: (dao.getAllPlaylists().size + 1),
                updatedAt = item.updatedAt.takeIf { it > 0L } ?: System.currentTimeMillis(),
            ),
        )
        if (tracks.isNotEmpty() || obj.containsKey("tracks")) {
            musicRepository.replacePlaylistTracks(localId, tracks)
        }
    }

    private suspend fun applyPreferencesItem(item: CloudSyncItem) {
        if (item.deleted) return
        val obj = item.payload as? JsonObject ?: return
        musicRepository.settingsStore.update { cur ->
            val quality = obj.strOrNull("preferredQuality")?.let(AudioQuality::fromKey) ?: cur.preferredQuality
            val mode = obj.strOrNull("playMode")?.let { name ->
                PlayMode.entries.firstOrNull { it.name.equals(name, ignoreCase = true) }
            } ?: cur.playMode
            cur.copy(
                preferredQuality = quality,
                playMode = mode,
                autoFallbackSource = obj.boolVal("autoFallbackSource", cur.autoFallbackSource),
                showLyricTranslation = obj.boolVal("showLyricTranslation", cur.showLyricTranslation),
                showLyricRoma = obj.boolVal("showLyricRoma", cur.showLyricRoma),
            )
        }
    }

    private fun buildPreferencesPayload(): JsonObject {
        val s = musicRepository.settingsStore.settings.value
        return buildJsonObject {
            put("preferredQuality", s.preferredQuality.key)
            put("playMode", s.playMode.name)
            put("autoFallbackSource", s.autoFallbackSource)
            put("showLyricTranslation", s.showLyricTranslation)
            put("showLyricRoma", s.showLyricRoma)
        }
    }

    private fun parseOnlinePlaylistIdentity(entityId: String, payload: JsonObject?): Pair<String, String> {
        val fromPayloadSource = payload?.str("source").orEmpty()
        val fromPayloadId = payload?.str("sourceListId").orEmpty()
        if (fromPayloadSource.isNotBlank() && fromPayloadId.isNotBlank()) {
            return fromPayloadSource to fromPayloadId
        }
        val stripped = entityId.removePrefix(SONGLIST_PREFIX)
        val sep = stripped.indexOf(':')
        return if (sep > 0) {
            stripped.substring(0, sep) to stripped.substring(sep + 1)
        } else {
            "" to ""
        }
    }

    private fun parseTracksArray(array: JsonArray?): List<MusicInfo> =
        array?.mapNotNull { (it as? JsonObject)?.let(::cloudTrackJsonToMusicInfo) }
            ?.filter { it.id.isNotBlank() }
            .orEmpty()

    companion object {
        const val ENTITY_FAVORITE = "favorite"
        const val ENTITY_PLAYLIST = "playlist"
        const val ENTITY_ONLINE_PLAYLIST = "online_playlist"
        const val ENTITY_PREFERENCES = "preferences"
        const val PREFS_ENTITY_ID = "default"
        const val SONGLIST_PREFIX = "songlist:"
        const val LEADERBOARD_PREFIX = "leaderboard:"
        const val CLOUD_SOURCE_PREFIX = "cloud_"
        const val CLOUD_HASH_PREFIX = "cloud:"
    }
}
