package cn.toside.music.liquid.data

import android.content.Context
import androidx.room.withTransaction
import cn.toside.music.liquid.data.db.AppDatabase
import cn.toside.music.liquid.data.db.DislikeRuleEntity
import cn.toside.music.liquid.data.db.KvCacheEntity
import cn.toside.music.liquid.data.db.PlaylistEntity
import cn.toside.music.liquid.data.db.PlaylistTrackEntity
import cn.toside.music.liquid.data.db.SearchHistoryEntity
import cn.toside.music.liquid.data.db.UserApiScriptEntity
import cn.toside.music.liquid.data.model.DownloadedAudioInfo
import cn.toside.music.liquid.data.model.LyricData
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.PlaylistIds
import cn.toside.music.liquid.data.model.UserApiScript
import cn.toside.music.liquid.data.model.UserPlaylist
import cn.toside.music.liquid.data.prefs.SettingsStore
import cn.toside.music.liquid.engine.AppLogger
import cn.toside.music.liquid.engine.DownloadStorage
import cn.toside.music.liquid.engine.HttpClientProvider
import cn.toside.music.liquid.engine.LyricParser
import cn.toside.music.liquid.engine.MusicSdkEngine
import cn.toside.music.liquid.engine.OnlineCatalogClient
import cn.toside.music.liquid.engine.UserApiEngine
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.Request
import java.io.File
import java.util.UUID

class MusicRepository(
    private val context: Context,
    val db: AppDatabase,
    val settingsStore: SettingsStore,
    val sdk: MusicSdkEngine,
    val userApi: UserApiEngine,
) {
    val catalog: OnlineCatalogClient by lazy { OnlineCatalogClient(sdk, db) }

    private val json = Json {
        ignoreUnknownKeys = true
        isLenient = true
        coerceInputValues = true
        encodeDefaults = true
    }

    private val otherSourceScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val otherSourceLock = Any()
    private val otherSourceCache = LinkedHashMap<String, List<MusicInfo>>(20, 0.75f, true)
    private val otherSourceRequests = mutableMapOf<String, CompletableDeferred<List<MusicInfo>>>()

    suspend fun ensureBuiltInPlaylists() = withContext(Dispatchers.IO) {
        val dao = db.playlistDao()
        if (dao.getPlaylist(PlaylistIds.DEFAULT) == null) {
            dao.upsertPlaylist(
                PlaylistEntity(
                    id = PlaylistIds.DEFAULT,
                    name = "试听列表",
                    isBuiltIn = true,
                    position = 0,
                )
            )
        }
        if (dao.getPlaylist(PlaylistIds.LOVE) == null) {
            dao.upsertPlaylist(
                PlaylistEntity(
                    id = PlaylistIds.LOVE,
                    name = "我的收藏",
                    isBuiltIn = true,
                    position = 1,
                )
            )
        }
        // Auto-load saved active user API script on boot
        val activeId = settingsStore.settings.value.activeUserApiId
        val scripts = db.userApiDao().getAllScripts()
        val target = scripts.firstOrNull { it.id == activeId } ?: scripts.firstOrNull { it.enabled }
        if (target != null) {
            userApi.loadScript(target.toModel())
        }
    }

    fun observePlaylists(): Flow<List<UserPlaylist>> = db.playlistDao().observePlaylists().map { list ->
        list.map { (entity, count, firstTrackJson) ->
            UserPlaylist(
                id = entity.id,
                name = entity.name,
                isBuiltIn = entity.isBuiltIn,
                source = entity.source,
                sourceListId = entity.sourceListId,
                coverUrl = entity.coverUrl ?: firstTrackJson?.let { decodeMusic(it)?.picUrl },
                trackCount = count,
                position = entity.position,
                updatedAt = entity.updatedAt,
            )
        }
    }

    fun observePlaylistTracks(playlistId: String): Flow<List<MusicInfo>> {
        return db.playlistDao().observeTracks(playlistId).map { entities ->
            entities.mapNotNull { decodeMusic(it.musicJson) }
        }
    }

    fun observePlaylistTrackAdditions(playlistId: String): Flow<List<Pair<MusicInfo, Long>>> =
        db.playlistDao().observeTracks(playlistId).map { entities ->
            entities.mapNotNull { entry -> decodeMusic(entry.musicJson)?.let { it to entry.addedAt } }
        }

    suspend fun getPlaylistTracks(playlistId: String): List<MusicInfo> = withContext(Dispatchers.IO) {
        db.playlistDao().getTracks(playlistId).mapNotNull { decodeMusic(it.musicJson) }
    }

    suspend fun getAllPlaylistsWithTracks(): List<Pair<UserPlaylist, List<MusicInfo>>> = withContext(Dispatchers.IO) {
        val dao = db.playlistDao()
        dao.getAllPlaylists().map { p ->
            val tracks = dao.getTracks(p.id).mapNotNull { decodeMusic(it.musicJson) }
            UserPlaylist(
                id = p.id,
                name = p.name,
                isBuiltIn = p.isBuiltIn,
                source = p.source,
                sourceListId = p.sourceListId,
                coverUrl = p.coverUrl ?: tracks.firstOrNull()?.picUrl,
                trackCount = tracks.size,
                position = p.position,
                updatedAt = p.updatedAt,
            ) to tracks
        }
    }

    suspend fun createPlaylist(
        name: String,
        tracks: List<MusicInfo> = emptyList(),
        source: String? = null,
        sourceListId: String? = null,
        coverUrl: String? = null,
        explicitId: String? = null,
    ): String = withContext(Dispatchers.IO) {
        val dao = db.playlistDao()
        val id = explicitId ?: "userlist_${UUID.randomUUID().toString().take(12)}"
        val pos = dao.getAllPlaylists().size + 1
        dao.upsertPlaylist(
            PlaylistEntity(
                id = id,
                name = name.trim().ifBlank { "新建歌单" },
                isBuiltIn = false,
                source = source,
                sourceListId = sourceListId,
                coverUrl = coverUrl ?: tracks.firstOrNull()?.picUrl,
                position = pos,
                updatedAt = System.currentTimeMillis(),
            )
        )
        if (tracks.isNotEmpty()) {
            addTracksToPlaylist(id, tracks)
        }
        id
    }

    suspend fun renamePlaylist(id: String, newName: String) = withContext(Dispatchers.IO) {
        if (newName.isBlank()) return@withContext
        db.playlistDao().renamePlaylist(id, newName.trim())
    }

    suspend fun deletePlaylist(id: String) = withContext(Dispatchers.IO) {
        if (id == PlaylistIds.DEFAULT || id == PlaylistIds.LOVE) return@withContext
        db.playlistDao().clearPlaylistTracks(id)
        db.playlistDao().deleteCustomPlaylist(id)
    }

    suspend fun addTracksToPlaylist(playlistId: String, tracks: List<MusicInfo>) = withContext(Dispatchers.IO) {
        if (tracks.isEmpty()) return@withContext
        db.withTransaction {
            val dao = db.playlistDao()
            val existing = dao.getTrackIds(playlistId).toHashSet()
            val newTracks = tracks.filter { existing.add(it.id) }
            if (newTracks.isEmpty()) return@withTransaction
            val base = if (settingsStore.settings.value.addMusicToTop) {
                dao.getMinSortOrder(playlistId) - newTracks.size - 1
            } else dao.getMaxSortOrder(playlistId) + 1
            dao.upsertTracks(playlistEntries(playlistId, newTracks, base))
            if (dao.getPlaylist(playlistId)?.coverUrl.isNullOrBlank()) {
                newTracks.firstNotNullOfOrNull { it.picUrl }?.let { dao.updateCover(playlistId, it) }
            }
        }
    }

    suspend fun replacePlaylistTracks(playlistId: String, tracks: List<MusicInfo>) {
        val entities = playlistEntries(playlistId, tracks, 0L)
        db.withTransaction {
            val dao = db.playlistDao()
            dao.clearPlaylistTracks(playlistId)
            dao.upsertTracks(entities)
            tracks.firstNotNullOfOrNull { it.picUrl }?.let { dao.updateCover(playlistId, it) }
        }
    }

    private fun playlistEntries(playlistId: String, tracks: List<MusicInfo>, base: Long) =
        tracks.mapIndexed { index, track ->
            PlaylistTrackEntity(playlistId, track.id, json.encodeToString(track), base + index)
        }

    suspend fun removeTracksFromPlaylist(playlistId: String, trackIds: List<String>) = withContext(Dispatchers.IO) {
        if (trackIds.isEmpty()) return@withContext
        db.playlistDao().deleteTracks(playlistId, trackIds)
    }

    fun observeIsFavorite(trackId: String): Flow<Boolean> =
        db.playlistDao().observeContainsTrack(PlaylistIds.LOVE, trackId)

    suspend fun isFavorite(trackId: String): Boolean = withContext(Dispatchers.IO) {
        db.playlistDao().containsTrack(PlaylistIds.LOVE, trackId)
    }

    suspend fun toggleFavorite(music: MusicInfo): Boolean = withContext(Dispatchers.IO) {
        val dao = db.playlistDao()
        val exists = dao.containsTrack(PlaylistIds.LOVE, music.id)
        if (exists) {
            dao.deleteTracks(PlaylistIds.LOVE, listOf(music.id))
            false
        } else {
            addTracksToPlaylist(PlaylistIds.LOVE, listOf(music))
            true
        }
    }

    // ---- Custom User API Scripts ----
    fun observeUserApiScripts(): Flow<List<UserApiScript>> =
        db.userApiDao().observeScripts().map { list -> list.map { it.toModel() } }

    suspend fun importUserApiScript(rawScript: String, fallbackName: String = "自定义音源", activate: Boolean = true): UserApiScript =
        withContext(Dispatchers.IO) {
            val parsed = UserApiEngine.parseScriptMeta(rawScript, fallbackName)
            val entity = UserApiScriptEntity(
                id = parsed.id,
                name = parsed.name,
                description = parsed.description,
                version = parsed.version,
                author = parsed.author,
                homepage = parsed.homepage,
                script = parsed.script,
                enabled = activate,
                createdAt = parsed.createdAt,
            )
            db.userApiDao().upsert(entity)
            if (activate) {
                activateUserApiScript(entity.id)
            }
            entity.toModel()
        }

    suspend fun importUserApiFromUrl(url: String): UserApiScript = withContext(Dispatchers.IO) {
        val req = Request.Builder()
            .url(url.trim())
            .header("User-Agent", HttpClientProvider.DESKTOP_UA)
            .build()
        val body = HttpClientProvider.okHttpClient.newCall(req).execute().use { resp ->
            if (!resp.isSuccessful) throw RuntimeException("下载失败 (HTTP ${resp.code})")
            resp.body?.string().orEmpty()
        }
        if (body.length < 20) throw RuntimeException("脚本内容过短或无效")
        val fallback = url.substringAfterLast('/').substringBefore('?').ifBlank { "在线自定义源" }
        importUserApiScript(body, fallbackName = fallback, activate = true)
    }

    suspend fun activateUserApiScript(scriptId: String?) = withContext(Dispatchers.IO) {
        val all = db.userApiDao().getAllScripts()
        all.forEach { s ->
            val shouldEnable = s.id == scriptId
            if (s.enabled != shouldEnable) {
                db.userApiDao().upsert(s.copy(enabled = shouldEnable))
            }
        }
        settingsStore.update { it.copy(activeUserApiId = scriptId) }
        if (scriptId == null) {
            userApi.unload()
        } else {
            val target = db.userApiDao().getScript(scriptId)?.toModel()
            if (target != null) userApi.loadScript(target)
        }
    }

    suspend fun deleteUserApiScript(scriptId: String) = withContext(Dispatchers.IO) {
        if (settingsStore.settings.value.activeUserApiId == scriptId) {
            activateUserApiScript(null)
        }
        db.userApiDao().delete(scriptId)
    }

    // ---- Search History ----
    fun observeSearchHistory(): Flow<List<String>> = db.searchHistoryDao().observeHistory()

    suspend fun recordSearchHistory(keyword: String) = withContext(Dispatchers.IO) {
        if (!settingsStore.settings.value.enableSearchHistory) return@withContext
        val q = keyword.trim()
        if (q.isNotEmpty()) {
            db.searchHistoryDao().upsert(SearchHistoryEntity(q, System.currentTimeMillis()))
        }
    }

    suspend fun deleteSearchHistory(keyword: String) = withContext(Dispatchers.IO) {
        db.searchHistoryDao().delete(keyword)
    }

    suspend fun clearSearchHistory() = withContext(Dispatchers.IO) {
        db.searchHistoryDao().clearAll()
    }

    // ---- Dislike Rules ----
    fun observeDislikeRules(): Flow<List<String>> = db.dislikeDao().observeRules()

    suspend fun saveDislikeRulesText(rawLines: String) = withContext(Dispatchers.IO) {
        val baseTime = System.currentTimeMillis()
        val rules = rawLines.lineSequence()
            .map { it.trim() }
            .filter { it.isNotEmpty() && !it.startsWith("#") }
            .distinct()
            .mapIndexed { index, rule -> DislikeRuleEntity(rule = rule, createdAt = baseTime - index) }
            .toList()
        db.withTransaction {
            db.dislikeDao().clearAll()
            if (rules.isNotEmpty()) db.dislikeDao().upsertAll(rules)
        }
    }

    suspend fun addDislikeRule(music: MusicInfo) = withContext(Dispatchers.IO) {
        val rule = if (music.singer.isNotBlank()) "${music.name}@${music.singer}" else music.name
        db.dislikeDao().upsertAll(listOf(DislikeRuleEntity(rule)))
    }

    suspend fun isDisliked(music: MusicInfo): Boolean = withContext(Dispatchers.IO) {
        val rules = db.dislikeDao().getAllRules()
        if (rules.isEmpty()) return@withContext false
        val nameL = music.name.lowercase()
        val singerL = music.singer.lowercase()
        rules.any { raw ->
            val r = raw.trim().lowercase()
            when {
                r.contains("@") -> {
                    val (n, s) = r.split("@", limit = 2)
                    (n.isBlank() || nameL == n) && (s.isBlank() || singerL.contains(s))
                }
                else -> nameL == r
            }
        }
    }

    // ---- Cached Lyric & Pic & URL ----
    suspend fun getCachedMusicUrl(trackId: String, quality: String): String? = readCache("url:$trackId:$quality")

    suspend fun saveCachedMusicUrl(trackId: String, quality: String, url: String) =
        writeCache("url:$trackId:$quality", url, URL_TTL_MS)

    suspend fun invalidateCachedMusicUrl(trackId: String, quality: String? = null) {
        val dao = db.kvCacheDao()
        if (quality == null) dao.deleteByPrefix("url:$trackId:") else dao.delete("url:$trackId:$quality")
    }

    suspend fun findOtherSourcesCached(track: MusicInfo): List<MusicInfo> {
        val key = "${track.source}_${track.id}"
        val request = synchronized(otherSourceLock) {
            otherSourceCache[key]?.let { return it }
            otherSourceRequests.getOrPut(key) {
                CompletableDeferred<List<MusicInfo>>().also { deferred ->
                    otherSourceScope.launch { fetchOtherSources(key, track, deferred) }
                }
            }
        }
        return request.await()
    }

    private suspend fun fetchOtherSources(key: String, track: MusicInfo, deferred: CompletableDeferred<List<MusicInfo>>) {
        var matches: List<MusicInfo>? = null
        try {
            matches = withTimeoutOrNull(12_000L) { fetchMetadata("findMusic", track) { sdk.findMusic(track) } }
        } finally {
            synchronized(otherSourceLock) {
                matches?.let {
                    otherSourceCache[key] = it
                    if (otherSourceCache.size > 20) otherSourceCache.remove(otherSourceCache.keys.first())
                }
                otherSourceRequests.remove(key)
                deferred.complete(matches.orEmpty())
            }
        }
    }

    suspend fun resolveValidDownloadedAudio(track: MusicInfo): DownloadedAudioInfo? = withContext(Dispatchers.IO) {
        if (!settingsStore.settings.value.preferLocalDownload) return@withContext null
        val dao = db.downloadDao()
        val entity = dao.getCompletedByTrackId(track.id) ?: return@withContext null
        if (!DownloadStorage.exists(context, entity.localUri)) {
            AppLogger.warn("Download", "已下载文件无法读取: ${track.id}")
            dao.markFileUnavailable(
                track.id, entity.localUri, entity.updatedAt, "本地文件已移除，可重新下载", System.currentTimeMillis(),
            )
            return@withContext null
        }
        DownloadedAudioInfo(track.id, DownloadStorage.toPlayableUri(entity.localUri), entity.qualityKey, entity.qualityBadge)
    }

    suspend fun getCachedLyric(music: MusicInfo): LyricData = withContext(Dispatchers.IO) {
        val key = "lrc:${music.id}"
        readCache(key)?.let { raw ->
            runCatching { json.decodeFromString<LyricData>(raw) }.getOrNull()
                ?.takeIf(::hasParsedLyrics)?.let { return@withContext it }
        }
        var fetched = fetchLyrics(music)
        if (fetched == null) {
            for (candidate in findOtherSourcesCached(music).take(2)) {
                fetched = fetchLyrics(candidate)
                if (fetched != null) break
            }
        }
        fetched?.also { writeCache(key, json.encodeToString(it), 14 * DAY_MS) } ?: LyricData()
    }

    private suspend fun fetchLyrics(music: MusicInfo): LyricData? =
        userApi.getLyricOverride(music)?.takeIf(::hasParsedLyrics)
            ?: fetchMetadata("getLyric", music) { sdk.getLyric(music) }?.takeIf(::hasParsedLyrics)

    private fun hasParsedLyrics(lyric: LyricData): Boolean = LyricParser.parse(lyric).isNotEmpty()

    suspend fun resolvePicUrl(music: MusicInfo): String? = withContext(Dispatchers.IO) {
        music.picUrl?.takeIf(::isUsablePic)?.let { return@withContext it }
        val key = "pic:${music.id}"
        readCache(key)?.takeIf(::isUsablePic)?.let { return@withContext it }
        val fetched = withTimeoutOrNull(6_000L) {
            fetchMetadata("getPicOverride", music) { userApi.getPicOverride(music) }?.takeIf(::isUsablePic)
                ?: fetchMetadata("getPic", music) { sdk.getPic(music) }?.takeIf(::isUsablePic)
                ?: findOtherSourcesCached(music).firstOrNull()?.picUrl?.takeIf(::isUsablePic)
        }
        fetched?.also { writeCache(key, it, 30 * DAY_MS) }
    }

    private fun isUsablePic(value: String): Boolean {
        val path = value.toHttpUrlOrNull()?.encodedPath ?: return false
        return !path.contains("M000null.jpg", ignoreCase = true) &&
            !path.contains("M000.jpg", ignoreCase = true) && !path.endsWith("/null", ignoreCase = true)
    }

    private suspend fun readCache(key: String): String? =
        db.kvCacheDao().get(key)?.takeIf { it.expiresAt > System.currentTimeMillis() }?.value

    private suspend fun writeCache(key: String, value: String, ttlMs: Long) =
        db.kvCacheDao().put(KvCacheEntity(key, value, System.currentTimeMillis() + ttlMs))

    private suspend fun <T> fetchMetadata(action: String, music: MusicInfo, fetch: suspend () -> T): T? =
        try {
            fetch()
        } catch (e: Exception) {
            currentCoroutineContext().ensureActive()
            AppLogger.warn("MusicRepository", "$action failed for ${music.id}: ${e.message}")
            null
        }

    suspend fun clearAllCaches() = withContext(Dispatchers.IO) {
        db.kvCacheDao().clearAll()
        runCatching { File(context.cacheDir, "image_cache").deleteRecursively() }
        runCatching { File(context.cacheDir, "media_cache").deleteRecursively() }
        AppLogger.info("Cache", "已清除全部图片、歌词与音频缓存")
    }

    fun calculateCacheSizeBytes(): Long {
        fun dirSize(f: File): Long = if (!f.exists()) 0L else if (f.isFile) f.length() else f.listFiles()?.sumOf { dirSize(it) } ?: 0L
        return dirSize(File(context.cacheDir, "image_cache")) + dirSize(File(context.cacheDir, "media_cache"))
    }

    private fun decodeMusic(raw: String): MusicInfo? =
        runCatching { json.decodeFromString<MusicInfo>(raw) }.getOrNull()

    private companion object {
        const val URL_TTL_MS = 20L * 60 * 1000
        const val DAY_MS = 24L * 60 * 60 * 1000
    }

    private fun UserApiScriptEntity.toModel() = UserApiScript(
        id = id,
        name = name,
        description = description,
        version = version,
        author = author,
        homepage = homepage,
        script = script,
        enabled = enabled,
        createdAt = createdAt,
    )
}
