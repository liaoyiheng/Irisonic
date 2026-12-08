package cn.toside.music.liquid.engine

import androidx.room.withTransaction
import cn.toside.music.liquid.data.MusicRepository
import cn.toside.music.liquid.data.db.PlaylistDao
import cn.toside.music.liquid.data.db.PlaylistEntity
import cn.toside.music.liquid.data.db.PlaylistTrackEntity
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.PlaylistIds
import kotlinx.coroutines.flow.first
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject

internal class RepositorySyncRpcHandler(
    private val repository: MusicRepository,
    private val onAllFinished: () -> Unit,
    private val onStatusUpdate: (String) -> Unit,
) : LxSyncRpcHandler {
    @Volatile private var listReady = false
    @Volatile private var dislikeReady = false

    override suspend fun finished() {
        onAllFinished()
    }

    override suspend fun listSyncGetListData(): JsonObject =
        buildSyncListDataJson(repository.getAllPlaylistsWithTracks())

    override suspend fun listSyncSetListData(data: JsonObject) {
        applyFullListData(data)
        onStatusUpdate("已更新本地歌单")
    }

    override suspend fun listSyncFinished() {
        listReady = true
        onStatusUpdate("歌单同步就绪")
    }

    override suspend fun onListSyncAction(action: JsonObject) {
        if (!listReady) return
        val actionName = action["action"].asTextOrNull().orEmpty()
        val data = action["data"]
        when (actionName) {
            "list_data_overwrite" -> (data as? JsonObject)?.let { applyFullListData(it) }
            "list_create" -> (data as? JsonObject)?.let { handleListCreate(it) }
            "list_remove" -> (data as? JsonArray)?.forEach {
                it.asTextOrNull()?.let { id -> repository.deletePlaylist(id) }
            }
            "list_update" -> (data as? JsonArray)?.let { handleListUpdate(it) }
            "list_update_position" -> (data as? JsonObject)?.let { obj ->
                val pos = obj["position"].asIntOrNull() ?: 0
                val ids = (obj["ids"] as? JsonArray)?.mapNotNull { it.asTextOrNull() }.orEmpty()
                repository.db.withTransaction { reorderCustomPlaylists(repository.db.playlistDao(), pos, ids) }
            }
            "list_music_overwrite" -> (data as? JsonObject)?.let { obj ->
                val listId = obj["listId"].asTextOrNull()?.takeIf { it != PlaylistIds.TEMP } ?: return@let
                val tracks = parseTracksArray(obj["musicInfos"] as? JsonArray)
                repository.db.withTransaction { replaceTracksInTx(repository.db.playlistDao(), listId, tracks) }
            }
            "list_music_add" -> (data as? JsonObject)?.let { obj ->
                val listId = obj["id"].asTextOrNull() ?: return@let
                addTracksWithLocation(
                    listId,
                    parseTracksArray(obj["musicInfos"] as? JsonArray),
                    obj["addMusicLocationType"].asTextOrNull() == "top",
                )
            }
            "list_music_move" -> (data as? JsonObject)?.let { handleMusicMove(it) }
            "list_music_remove" -> (data as? JsonObject)?.let { obj ->
                val listId = obj["listId"].asTextOrNull() ?: return@let
                val ids = (obj["ids"] as? JsonArray)?.mapNotNull { it.asTextOrNull() }.orEmpty()
                if (listId != PlaylistIds.TEMP) repository.removeTracksFromPlaylist(listId, ids)
            }
            "list_music_update" -> (data as? JsonArray)?.let { handleMusicUpdate(it) }
            "list_music_clear" -> (data as? JsonArray)?.forEach { el ->
                el.asTextOrNull()?.takeIf { it != PlaylistIds.TEMP }?.let {
                    repository.db.playlistDao().clearPlaylistTracks(it)
                }
            }
            "list_music_update_position" -> (data as? JsonObject)?.let { handleMusicReorder(it) }
            else -> throw IllegalArgumentException("Unknown list sync action: $actionName")
        }
        onStatusUpdate("已同步歌单 ($actionName)")
    }

    override suspend fun dislikeSyncGetListData(): String =
        repository.observeDislikeRules().first().joinToString("\n")

    override suspend fun dislikeSyncSetListData(rules: String) {
        repository.saveDislikeRulesText(rules)
        onStatusUpdate("已更新不喜欢列表")
    }

    override suspend fun dislikeSyncFinished() {
        dislikeReady = true
        onStatusUpdate("不喜欢规则就绪")
    }

    override suspend fun onDislikeSyncAction(action: JsonObject) {
        if (!dislikeReady) return
        val actionName = action["action"].asTextOrNull().orEmpty()
        when (actionName) {
            "dislike_data_overwrite" -> repository.saveDislikeRulesText(action["data"].asTextOrNull().orEmpty())
            "dislike_music_add" -> {
                val added = parseDislikeItems(action["data"] as? JsonArray)
                if (added.isNotEmpty()) {
                    val existing = repository.observeDislikeRules().first()
                    repository.saveDislikeRulesText((existing + added).distinct().joinToString("\n"))
                }
            }
            "dislike_music_clear" -> repository.saveDislikeRulesText("")
            else -> throw IllegalArgumentException("Unknown dislike sync action: $actionName")
        }
        onStatusUpdate("已同步不喜欢 ($actionName)")
    }

    private suspend fun applyFullListData(data: JsonObject) {
        val defaultTracks = parseTracksArray(data["defaultList"] as? JsonArray)
        val loveTracks = parseTracksArray(data["loveList"] as? JsonArray)
        val userLists = (data["userList"] as? JsonArray)?.mapNotNull { it as? JsonObject }.orEmpty()
        repository.db.withTransaction {
            val dao = repository.db.playlistDao()
            replaceTracksInTx(dao, PlaylistIds.DEFAULT, defaultTracks)
            replaceTracksInTx(dao, PlaylistIds.LOVE, loveTracks)
            dao.getAllPlaylists()
                .filter { !it.isBuiltIn && it.id != PlaylistIds.DEFAULT && it.id != PlaylistIds.LOVE }
                .forEach { old -> dao.clearPlaylistTracks(old.id); dao.deleteCustomPlaylist(old.id) }
            userLists.forEachIndexed { index, plObj ->
                val id = plObj["id"].asTextOrNull()?.takeIf { it.isNotBlank() && it != PlaylistIds.TEMP }
                    ?: return@forEachIndexed
                val name = plObj["name"].asTextOrNull()?.takeIf { it.isNotBlank() } ?: "同步歌单"
                val tracks = parseTracksArray(plObj["list"] as? JsonArray)
                dao.upsertPlaylist(
                    PlaylistEntity(
                        id = id,
                        name = name,
                        isBuiltIn = false,
                        source = plObj["source"].asTextOrNull(),
                        sourceListId = plObj["sourceListId"].asTextOrNull(),
                        coverUrl = tracks.firstOrNull { !it.picUrl.isNullOrBlank() }?.picUrl,
                        position = index + 2,
                        updatedAt = System.currentTimeMillis(),
                    ),
                )
                upsertTrackEntities(dao, id, tracks, 0L)
            }
        }
    }

    private suspend fun handleListCreate(obj: JsonObject) {
        val pos = obj["position"].asIntOrNull() ?: Int.MAX_VALUE
        val infos = (obj["listInfos"] as? JsonArray)?.mapNotNull { it as? JsonObject }.orEmpty()
        if (infos.isEmpty()) return
        repository.db.withTransaction {
            val dao = repository.db.playlistDao()
            val createdIds = mutableListOf<String>()
            var nextPos = dao.getAllPlaylists().size + 2
            for (info in infos) {
                val id = info["id"].asTextOrNull()?.takeIf { it.isNotBlank() && it != PlaylistIds.TEMP } ?: continue
                if (dao.getPlaylist(id) == null) {
                    dao.upsertPlaylist(
                        PlaylistEntity(
                            id = id,
                            name = info["name"].asTextOrNull()?.takeIf { it.isNotBlank() } ?: "同步歌单",
                            isBuiltIn = false,
                            source = info["source"].asTextOrNull(),
                            sourceListId = info["sourceListId"].asTextOrNull(),
                            position = nextPos++,
                            updatedAt = System.currentTimeMillis(),
                        ),
                    )
                }
                createdIds.add(id)
            }
            if (pos >= 0 && createdIds.isNotEmpty()) reorderCustomPlaylists(dao, pos, createdIds)
        }
    }

    private suspend fun handleListUpdate(items: JsonArray) {
        repository.db.withTransaction {
            val dao = repository.db.playlistDao()
            for (el in items) {
                val obj = el as? JsonObject ?: continue
                val id = obj["id"].asTextOrNull() ?: continue
                val existing = dao.getPlaylist(id) ?: continue
                dao.upsertPlaylist(
                    existing.copy(
                        name = obj["name"].asTextOrNull()?.takeIf { it.isNotBlank() } ?: existing.name,
                        source = obj["source"].asTextOrNull() ?: existing.source,
                        sourceListId = obj["sourceListId"].asTextOrNull() ?: existing.sourceListId,
                        updatedAt = System.currentTimeMillis(),
                    ),
                )
            }
        }
    }

    private suspend fun handleMusicMove(obj: JsonObject) {
        val fromId = obj["fromId"].asTextOrNull() ?: return
        val toId = obj["toId"].asTextOrNull() ?: return
        val tracks = parseTracksArray(obj["musicInfos"] as? JsonArray)
        if (tracks.isEmpty()) return
        val addToTop = obj["addMusicLocationType"].asTextOrNull() == "top"
        repository.db.withTransaction {
            val dao = repository.db.playlistDao()
            if (fromId != PlaylistIds.TEMP) {
                dao.deleteTracks(fromId, tracks.map { it.id })
            }
            addTracksWithLocationInTx(dao, toId, tracks, addToTop)
        }
    }

    private suspend fun addTracksWithLocation(playlistId: String, tracks: List<MusicInfo>, addToTop: Boolean) {
        if (playlistId == PlaylistIds.TEMP || tracks.isEmpty()) return
        repository.db.withTransaction {
            addTracksWithLocationInTx(repository.db.playlistDao(), playlistId, tracks, addToTop)
        }
    }

    private suspend fun addTracksWithLocationInTx(
        dao: PlaylistDao,
        playlistId: String,
        tracks: List<MusicInfo>,
        addToTop: Boolean,
    ) {
        if (playlistId == PlaylistIds.TEMP || tracks.isEmpty()) return
        val existing = dao.getTrackIds(playlistId).toHashSet()
        val newTracks = tracks.filter { existing.add(it.id) }
        if (newTracks.isEmpty()) return
        val base = if (addToTop) dao.getMinSortOrder(playlistId) - newTracks.size - 1 else dao.getMaxSortOrder(playlistId) + 1
        upsertTrackEntities(dao, playlistId, newTracks, base)
        if (dao.getPlaylist(playlistId)?.coverUrl.isNullOrBlank()) {
            newTracks.firstOrNull { !it.picUrl.isNullOrBlank() }?.picUrl?.let { dao.updateCover(playlistId, it) }
        }
    }

    private suspend fun handleMusicUpdate(items: JsonArray) {
        val grouped = LinkedHashMap<String, MutableMap<String, MusicInfo>>()
        for (el in items) {
            val obj = el as? JsonObject ?: continue
            val listId = obj["id"].asTextOrNull()?.takeIf { it.isNotBlank() && it != PlaylistIds.TEMP } ?: continue
            val parsed = (obj["musicInfo"] as? JsonObject)?.let { parseFlexibleMusicInfo(it, syncProtocolJson) } ?: continue
            grouped.getOrPut(listId) { LinkedHashMap() }[parsed.id] = parsed
        }
        if (grouped.isEmpty()) return
        repository.db.withTransaction {
            val dao = repository.db.playlistDao()
            for ((listId, updates) in grouped) {
                val updated = dao.getTracks(listId).mapNotNull { entity ->
                    val replacement = updates[entity.trackId] ?: return@mapNotNull null
                    entity.copy(musicJson = syncProtocolJson.encodeToString(MusicInfo.serializer(), replacement))
                }
                if (updated.isNotEmpty()) dao.upsertTracks(updated)
            }
        }
    }

    private suspend fun handleMusicReorder(obj: JsonObject) {
        val listId = obj["listId"].asTextOrNull()?.takeIf { it != PlaylistIds.TEMP } ?: return
        val pos = obj["position"].asIntOrNull() ?: 0
        val ids = (obj["ids"] as? JsonArray)?.mapNotNull { it.asTextOrNull() }.orEmpty()
        if (ids.isEmpty()) return
        repository.db.withTransaction {
            val dao = repository.db.playlistDao()
            val currentTracks = dao.getTracks(listId).mapNotNull { entity ->
                runCatching { syncProtocolJson.decodeFromString(MusicInfo.serializer(), entity.musicJson) }.getOrNull()
            }
            val reordered = reorderByIds(currentTracks, ids, pos) { it.id }
            replaceTracksInTx(dao, listId, reordered)
        }
    }

    private suspend fun reorderCustomPlaylists(dao: PlaylistDao, position: Int, ids: List<String>) {
        val custom = dao.getAllPlaylists()
            .filter { !it.isBuiltIn && it.id != PlaylistIds.DEFAULT && it.id != PlaylistIds.LOVE }
        val reordered = reorderByIds(custom, ids, position) { it.id }
        val now = System.currentTimeMillis()
        reordered.forEachIndexed { idx, entity ->
            dao.upsertPlaylist(entity.copy(position = idx + 2, updatedAt = now))
        }
    }

    private suspend fun replaceTracksInTx(dao: PlaylistDao, playlistId: String, tracks: List<MusicInfo>) {
        dao.clearPlaylistTracks(playlistId)
        upsertTrackEntities(dao, playlistId, tracks, 0L)
        dao.updateCover(playlistId, tracks.firstOrNull { !it.picUrl.isNullOrBlank() }?.picUrl)
    }

    private suspend fun upsertTrackEntities(dao: PlaylistDao, playlistId: String, tracks: List<MusicInfo>, base: Long) {
        if (tracks.isEmpty()) return
        dao.upsertTracks(
            tracks.mapIndexed { idx, track ->
                PlaylistTrackEntity(
                    playlistId = playlistId,
                    trackId = track.id,
                    musicJson = syncProtocolJson.encodeToString(MusicInfo.serializer(), track),
                    sortOrder = base + idx,
                )
            },
        )
    }
}
