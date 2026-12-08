package cn.toside.music.liquid.engine

import cn.toside.music.liquid.data.db.AppDatabase
import cn.toside.music.liquid.data.db.KvCacheEntity
import cn.toside.music.liquid.data.model.AlbumDetailResult
import cn.toside.music.liquid.data.model.AlbumSummary
import cn.toside.music.liquid.data.model.ArtistDetailResult
import cn.toside.music.liquid.data.model.ArtistSummary
import cn.toside.music.liquid.data.model.CatalogSearchResult
import cn.toside.music.liquid.data.model.DiscoverSpotlightResult
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.MusicSources.ALL
import cn.toside.music.liquid.data.model.MusicSources.KG
import cn.toside.music.liquid.data.model.MusicSources.KW
import cn.toside.music.liquid.data.model.MusicSources.MG
import cn.toside.music.liquid.data.model.MusicSources.ONLINE
import cn.toside.music.liquid.data.model.MusicSources.TX
import cn.toside.music.liquid.data.model.MusicSources.WY
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.FormBody
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.IOException
import java.util.concurrent.TimeUnit

private const val WY_API = "https://music.163.com/api"
private const val TX_API = "https://u.y.qq.com/cgi-bin/musicu.fcg"
private const val KW_API = "http://search.kuwo.cn/r.s"
private const val KG_API = "http://mobilecdn.kugou.com/api/v3"
private const val MG_API = "https://app.c.nf.migu.cn"
private const val MG_CONTENT = "$MG_API/MIGUM2.0/v1.0/content"
private const val MG_RESOURCE = "$MG_API/MIGUM3.0/resource"
private const val MG_SEARCH = "https://pd.musicapp.migu.cn/MIGUM3.0/v1.0/content/search_all.do"
private const val SPOTLIGHT_LIMIT = 18
internal const val DISCOVER_REFRESH_INTERVAL_MS = 15 * 60_000L
private const val DETAIL_TTL = 30 * 60_000L
private const val REQUEST_TIMEOUT = 12_000L
private const val AGGREGATE_TIMEOUT = 6_000L
private const val AGGREGATE_DIRECT_TIMEOUT = 4_000L
private const val NAME_ID_PREFIX = "name:"

class OnlineCatalogClient(
    private val sdk: MusicSdkEngine,
    private val db: AppDatabase,
) {
    private val client by lazy {
        HttpClientProvider.sdkOkHttpClient.newBuilder().callTimeout(REQUEST_TIMEOUT, TimeUnit.MILLISECONDS).build()
    }
    private val json = Json { ignoreUnknownKeys = true }
    private val cacheLocks = List(32) { Mutex() }

    suspend fun getDiscoverSpotlight(source: String, force: Boolean = false): DiscoverSpotlightResult = cached(
        "catalog:spotlight:v2:$source", DISCOVER_REFRESH_INTERVAL_MS, { true }, force = force,
    ) {
        if (source != ALL) return@cached loadSpotlight(source)
        val sources = parallel(ONLINE) { provider ->
            try {
                loadSpotlight(provider)
            } catch (error: IOException) {
                AppLogger.warn("Catalog", "$provider spotlight: ${error.message}")
                null
            }
        }.filterNotNull()
        if (sources.isEmpty()) throw IOException("All catalog spotlight providers failed")
        DiscoverSpotlightResult(
            ALL, interleaveCatalog(sources.map { it.newAlbums }) { it.source to it.id }.take(SPOTLIGHT_LIMIT),
            interleaveCatalog(sources.map { it.newSongs }) { it.source to it.id }.take(SPOTLIGHT_LIMIT),
            interleaveCatalog(sources.map { it.hotArtists }) { it.source to it.id }.take(SPOTLIGHT_LIMIT),
        )
    }

    suspend fun searchAlbums(source: String, keyword: String, page: Int = 1, limit: Int = 20): CatalogSearchResult<AlbumSummary> =
        search(source, keyword, page, limit, false, ::parseCatalogAlbums, ::albumFromTrack,
            { album, query -> album.name.contains(query, ignoreCase = true) }, { it.source to it.id })

    suspend fun searchArtists(source: String, keyword: String, page: Int = 1, limit: Int = 20): CatalogSearchResult<ArtistSummary> =
        search(source, keyword, page, limit, true, ::parseCatalogArtists, ::artistFromTrack,
            { artist, query -> artist.name.contains(query, ignoreCase = true) }, { it.source to it.id })

    suspend fun getAlbumDetail(album: AlbumSummary): AlbumDetailResult = cached(
        "catalog:album:${album.source}:${album.id}", DETAIL_TTL, { it.tracks.isNotEmpty() || it.description != null },
    ) {
        val parts = parallel(albumRequests(album, remoteId(album.id, album.mid))) { request(album.source, it) }
        val detail = parseCatalogAlbumDetail(album, parts.firstOrNull(), parts.getOrNull(1) ?: parts.firstOrNull())
        if (detail.tracks.isNotEmpty()) return@cached detail
        val query = detail.album.name.ifBlank { album.name }
        val tracks = fallbackTracks(album.source, query)
        if (tracks == null && parts.all { it == null }) throw IOException("Album catalog requests failed")
        detail.copy(tracks = tracks.orEmpty().filter { matchesAlbum(detail.album, it) })
    }

    suspend fun getArtistDetail(artist: ArtistSummary): ArtistDetailResult = cached(
        "catalog:artist:${artist.source}:${artist.id}", DETAIL_TTL, { it.hotTracks.isNotEmpty() || it.albums.isNotEmpty() || it.description != null },
    ) {
        val parts = parallel(artistRequests(artist, remoteId(artist.id, artist.mid))) { request(artist.source, it) }
        val detail = parseCatalogArtistDetail(artist, parts.getOrNull(0), parts.getOrNull(1), parts.getOrNull(2))
        val tracks = detail.hotTracks.ifEmpty {
            val fallback = fallbackTracks(artist.source, detail.artist.name)
            if (fallback == null && parts.all { it == null }) throw IOException("Artist catalog requests failed")
            fallback.orEmpty().filter { matchesCatalogArtist(detail.artist.name, it.singer) }
        }
        val albums = detail.albums.ifEmpty {
            tracks.mapNotNull(::albumFromTrack).distinctBy { it.id }.map { it.copy(artistId = detail.artist.id) }
        }
        detail.copy(hotTracks = tracks, albums = albums)
    }

    suspend fun resolveAlbumForTrack(track: MusicInfo): AlbumSummary? {
        if (track.source !in ONLINE) return null
        val album = albumFromTrack(track) ?: return null
        if (remoteId(album.id, album.mid) != null) return album
        return searchAlbums(track.source, album.name).list.firstOrNull {
            it.name.equals(album.name, true) && (it.artistName.isBlank() || matchesCatalogArtist(album.artistName, it.artistName))
        } ?: album
    }

    suspend fun resolveArtistForTrack(track: MusicInfo): ArtistSummary? {
        if (track.source !in ONLINE) return null
        val artist = artistFromTrack(track) ?: return null
        return searchArtists(track.source, artist.name).list.firstOrNull { it.name.equals(artist.name, true) } ?: artist
    }

    private suspend fun <T> search(
        source: String, keyword: String, requestedPage: Int, requestedLimit: Int, artist: Boolean,
        parse: (String, JsonObject?, Int, Int) -> CatalogSearchResult<T>, fromTrack: (MusicInfo) -> T?,
        matches: (T, String) -> Boolean, key: (T) -> Pair<String, String>,
    ): CatalogSearchResult<T> = withContext(Dispatchers.IO) {
        val query = keyword.trim()
        if (query.isEmpty()) return@withContext CatalogSearchResult(source = source)
        val page = requestedPage.coerceIn(1, Int.MAX_VALUE / 100)
        val limit = requestedLimit.coerceIn(1, 100)
        if (source != ALL) return@withContext searchSource(source, query, page, limit, artist, parse, fromTrack, matches, key)
        val results = parallel(ONLINE) { provider ->
            attempt("$provider aggregate search", AGGREGATE_TIMEOUT) {
                searchSource(provider, query, page, limit, artist, parse, fromTrack, matches, key, AGGREGATE_DIRECT_TIMEOUT)
            }
        }.filterNotNull()
        if (results.isEmpty()) throw IOException("All catalog search providers failed")
        CatalogSearchResult(
            interleaveCatalog(results.map { it.list }, key),
            results.sumOf { it.total.toLong() }.coerceAtMost(Int.MAX_VALUE.toLong()).toInt(),
            results.any { it.hasMore }, ALL,
        )
    }

    private suspend fun <T> searchSource(
        source: String, query: String, page: Int, limit: Int, artist: Boolean,
        parse: (String, JsonObject?, Int, Int) -> CatalogSearchResult<T>, fromTrack: (MusicInfo) -> T?,
        matches: (T, String) -> Boolean, key: (T) -> Pair<String, String>, timeout: Long = REQUEST_TIMEOUT,
    ): CatalogSearchResult<T> {
        if (source !in ONLINE) return CatalogSearchResult(source = source)
        val root = request(source, searchRequest(source, query, page, limit, artist), timeout)
        val direct = parse(source, root, page, limit)
        if (direct.list.isNotEmpty() || (direct.total > 0 && (page - 1L) * limit >= direct.total)) return direct
        val tracks = attempt("$source SDK search") { sdk.searchMusic(source, query, page, limit) }
        if (tracks == null) {
            if (root == null) throw IOException("Catalog search and SDK fallback failed")
            return direct
        }
        val items = tracks.list.mapNotNull(fromTrack).filter { matches(it, query) }.distinctBy(key)
        val more = tracks.allPage > page || tracks.total > page.toLong() * limit
        val total = if (items.isEmpty()) 0 else (page - 1) * limit + items.size
        return CatalogSearchResult(items, total, more, source)
    }

    private fun searchRequest(source: String, query: String, page: Int, limit: Int, artist: Boolean): Request? {
        val offset = (page - 1) * limit
        return when (source) {
            WY -> builder(WY, "$WY_API/cloudsearch/pc").post(
                FormBody.Builder().add("s", query).add("type", if (artist) "100" else "10")
                    .add("offset", "$offset").add("limit", "$limit").add("total", "true").build(),
            ).build()
            TX -> qq("music.search.SearchCgiService", "DoSearchForQQMusicDesktop", mapOf(
                "query" to query, "search_type" to if (artist) 9 else 2, "num_per_page" to limit, "page_num" to page,
            ))
            KW -> get(KW, KW_API, "client" to "kt", "all" to query, "pn" to "${page - 1}", "rn" to "$limit",
                "ft" to if (artist) "artist" else "album", "rformat" to "json", "encoding" to "utf8", "mobi" to "1")
            KG -> get(KG, "$KG_API/search/${if (artist) "singer" else "album"}", "format" to "json",
                "keyword" to query, "page" to "$page", "pagesize" to "$limit")
            MG -> get(MG, MG_SEARCH, "text" to query, "pageNo" to "$page", "pageSize" to "$limit",
                "searchSwitch" to if (artist) "{\"singer\":1}" else "{\"album\":1}")
            else -> null
        }
    }

    private suspend fun loadSpotlight(source: String): DiscoverSpotlightResult = coroutineScope {
        val requests = spotlightRequests(source)
        val modules = parallel(requests) { request(source, it) }
        val newAlbums = parseCatalogAlbums(source, modules.getOrNull(0))
        val hotArtists = parseCatalogArtists(source, modules.getOrNull(2))
        val songs = parseCatalogTracks(source, modules.getOrNull(1)).ifEmpty {
            val fallback = spotlightFallback(source)
            if (fallback == null && modules.all { it == null }) throw IOException("Catalog spotlight requests failed")
            fallback.orEmpty()
        }.take(SPOTLIGHT_LIMIT)
        DiscoverSpotlightResult(
            source, newAlbums.ifEmpty { songs.mapNotNull(::albumFromTrack).distinctBy { it.id } }.take(SPOTLIGHT_LIMIT),
            songs, hotArtists.ifEmpty { songs.mapNotNull(::artistFromTrack).distinctBy { it.id } }.take(SPOTLIGHT_LIMIT),
        )
    }

    private fun spotlightRequests(source: String): List<Request?> = when (source) {
        WY -> listOf(
            get(WY, "$WY_API/album/new", "area" to "ALL", "offset" to "0", "limit" to "$SPOTLIGHT_LIMIT"),
            get(WY, "$WY_API/v1/discovery/new/songs", "type" to "0"),
            get(WY, "$WY_API/artist/top", "offset" to "0", "limit" to "$SPOTLIGHT_LIMIT"),
        )
        TX -> listOf(
            qq("newalbum.NewAlbumServer", "get_new_album_info", mapOf("area" to 1, "start" to 0, "num" to SPOTLIGHT_LIMIT), "new_album"),
            qq("newsong.NewSongServer", "get_new_song_info", mapOf("type" to 0), "new_song"),
            qq("music.musichallSinger.SingerList", "get_singer_list",
                mapOf("area" to -100, "sex" to -100, "genre" to -100, "index" to -100, "sin" to 0, "cur_page" to 1), "singer_list"),
        )
        KG -> listOf(null,
            get(KG, "$KG_API/rank/newsong", "version" to "9108", "plat" to "0", "page" to "1", "pagesize" to "$SPOTLIGHT_LIMIT"),
            get(KG, "$KG_API/singer/list", "classid" to "88", "page" to "1", "pagesize" to "$SPOTLIGHT_LIMIT"),
        )
        MG -> listOf(null, get(MG, "$MG_CONTENT/querycontentbyId.do", "columnId" to "27553319", "needAll" to "0"), null)
        else -> emptyList()
    }

    private suspend fun spotlightFallback(source: String): List<MusicInfo>? {
        val chart = when (source) {
            WY -> "3779629"
            TX -> "27"
            KW -> "17"
            KG -> "31308"
            MG -> "27553319"
            else -> return emptyList()
        }
        val chartSongs = attempt("$source new songs chart") { sdk.getLeaderboardDetail(source, chart, 1).list }
        if (source != MG || !chartSongs.isNullOrEmpty()) return chartSongs
        return fallbackTracks(source, "新歌") ?: chartSongs
    }

    private fun albumRequests(album: AlbumSummary, id: String?): List<Request?> {
        if (id == null) return emptyList()
        return when (album.source) {
            WY -> listOf(get(WY, "$WY_API/v1/album", id = id))
            TX -> {
                val identity = qqId(album.id, album.mid, "albumMid", "albumId")
                listOf(qq("music.musichallAlbum.AlbumInfoServer", "GetAlbumDetail", identity),
                    qq("music.musichallAlbum.AlbumSongList", "GetAlbumSongList", identity + mapOf("begin" to 0, "num" to 100)))
            }
            KW -> listOf(kuwoDetail("albuminfo", "albumid", id, 100))
            KG -> listOf(get(KG, "$KG_API/album/info", "albumid" to id, "plat" to "0", "version" to "9108"),
                get(KG, "$KG_API/album/song", "albumid" to id, "page" to "1", "pagesize" to "100", "version" to "9108"))
            MG -> listOf(get(MG, "$MG_RESOURCE/album/v2.0", "albumId" to id),
                get(MG, "$MG_CONTENT/queryAlbumSong", "albumId" to id, "pageNo" to "1"))
            else -> emptyList()
        }
    }

    private fun artistRequests(artist: ArtistSummary, id: String?): List<Request?> {
        if (id == null) return emptyList()
        return when (artist.source) {
            WY -> listOf(get(WY, "$WY_API/v1/artist", id = id), null,
                get(WY, "$WY_API/artist/albums", "offset" to "0", "limit" to "30", id = id))
            TX -> {
                val identity = qqId(artist.id, artist.mid, "singerMid", "singerId")
                val detailId = qqId(artist.id, artist.mid, "singermid", "singerid")
                listOf(qq("music.web_singer_info_svr", "get_singer_detail_info", detailId + mapOf("sin" to 0, "num" to 50)),
                    qq("music.musichallSinger.SingerSongList", "GetSingerSongList", identity + mapOf("begin" to 0, "num" to 50, "order" to 1)),
                    qq("music.musichallAlbum.AlbumListServer", "GetAlbumList", identity + mapOf("begin" to 0, "num" to 30)))
            }
            KW -> listOf(null, kuwoDetail("artist2music", "artistid", id, 50), kuwoDetail("albumlist", "artistid", id, 30))
            KG -> listOf(get(KG, "$KG_API/singer/info", "singerid" to id),
                get(KG, "$KG_API/singer/song", "singerid" to id, "page" to "1", "pagesize" to "50", "sorttype" to "2"),
                get(KG, "$KG_API/singer/album", "singerid" to id, "page" to "1", "pagesize" to "30"))
            MG -> listOf(get(MG, "$MG_RESOURCE/singer/v2.0", "singerId" to id),
                get(MG, "$MG_CONTENT/querySingerSong", "singerId" to id, "pageNo" to "1", "pageSize" to "50"),
                get(MG, "$MG_CONTENT/querySingerAlbum", "singerId" to id, "pageNo" to "1", "pageSize" to "30"))
            else -> emptyList()
        }
    }

    private fun kuwoDetail(type: String, key: String, id: String, limit: Int): Request = get(
        KW, KW_API, "pn" to "0", "rn" to "$limit", "stype" to type, key to id,
        "show_copyright_off" to "0", "alflac" to "1", "vipver" to "1", "mobi" to "1",
    )

    private fun remoteId(id: String, mid: String?): String? = mid?.takeIf { it.isNotBlank() }
        ?: id.takeIf { it.isNotBlank() && !it.startsWith(NAME_ID_PREFIX) }

    private fun qqId(id: String, mid: String?, midKey: String, idKey: String): Map<String, Any> {
        val numeric = id.toLongOrNull()
        return when {
            !mid.isNullOrBlank() -> mapOf(midKey to mid)
            numeric != null -> mapOf(idKey to numeric)
            else -> mapOf(midKey to id)
        }
    }

    private fun qq(module: String, method: String, params: Map<String, Any>, key: String = "req"): Request {
        val payload = buildJsonObject {
            put("comm", buildJsonObject { put("ct", 24); put("cv", 0); put("uin", 0) })
            put(key, buildJsonObject {
                put("module", module)
                put("method", method)
                put("param", buildJsonObject {
                    params.forEach { (name, value) ->
                        if (value is Number) put(name, value.toLong()) else put(name, value.toString())
                    }
                })
            })
        }
        return builder(TX, TX_API).post(payload.toString().toRequestBody("application/json".toMediaType())).build()
    }

    private fun get(source: String, base: String, vararg query: Pair<String, String>, id: String? = null): Request {
        val url = base.toHttpUrl().newBuilder().apply {
            id?.let(::addPathSegment)
            query.forEach { (key, value) -> addQueryParameter(key, value) }
        }.build()
        return builder(source, url.toString()).get().build()
    }

    private fun builder(source: String, url: String): Request.Builder = Request.Builder().url(url).apply {
        header("User-Agent", HttpClientProvider.DESKTOP_UA)
        when (source) {
            WY -> header("Referer", "https://music.163.com/")
            TX -> header("Referer", "https://y.qq.com/")
            MG -> header("channel", "0146921")
        }
    }

    private suspend fun request(source: String, request: Request?, timeout: Long = REQUEST_TIMEOUT): JsonObject? {
        if (request == null) return null
        return attempt("$source ${request.url.encodedPath}", timeout) {
            val raw = client.newCall(request).awaitBody { response ->
                if (!response.isSuccessful) throw IOException("HTTP ${response.code}")
                response.body?.string() ?: throw IOException("Empty body")
            }
            parseCatalogJson(raw, source).also { root ->
                root.catalogStatus(source)?.let { throw IOException("Provider status $it") }
            }
        }
    }

    private suspend fun fallbackTracks(source: String, query: String): List<MusicInfo>? {
        if (source !in ONLINE || query.isBlank()) return emptyList()
        return attempt("$source SDK catalog fallback") { sdk.searchMusic(source, query, 1, 50).list }
    }

    private fun albumFromTrack(track: MusicInfo): AlbumSummary? {
        val name = track.albumName.trim().takeIf { it.isNotEmpty() } ?: return null
        val mid = track.meta.albumMid?.takeIf { it.isNotBlank() }
        val id = track.meta.albumId?.takeUnless { it.isBlank() || it == "0" || it.equals("null", true) } ?: mid ?: nameId(name)
        return AlbumSummary(id, mid, name, extractPrimaryArtistName(track.singer), picUrl = normalizeCatalogCoverUrl(track.picUrl), source = track.source)
    }

    private fun artistFromTrack(track: MusicInfo): ArtistSummary? = extractPrimaryArtistName(track.singer).takeIf(String::isNotBlank)
        ?.let { ArtistSummary(nameId(it), name = it, source = track.source) }

    private fun nameId(name: String): String = "$NAME_ID_PREFIX${name.lowercase()}"

    private fun matchesAlbum(album: AlbumSummary, track: MusicInfo): Boolean {
        val expectedId = remoteId(album.id, album.mid)
        val actualId = albumFromTrack(track)?.let { remoteId(it.id, it.mid) }
        if (expectedId != null && actualId != null) return expectedId == actualId || album.id == track.meta.albumId
        return album.name.equals(track.albumName.trim(), true) &&
            (album.artistName.isBlank() || matchesCatalogArtist(album.artistName, track.singer))
    }

    private suspend inline fun <reified T : Any> cached(key: String, ttl: Long, crossinline hasData: (T) -> Boolean,
        force: Boolean = false, crossinline load: suspend () -> T): T = withContext(Dispatchers.IO) {
        cacheLocks[(key.hashCode() and Int.MAX_VALUE) % cacheLocks.size].withLock {
            val cached = if (force) null else attempt("Room read ${key.substringBeforeLast(':')}") {
                db.kvCacheDao().get(key)?.takeIf { it.expiresAt > System.currentTimeMillis() }?.let { json.decodeFromString<T>(it.value) }
            }
            if (cached != null && hasData(cached)) return@withLock cached
            val fresh = load()
            if (hasData(fresh)) attempt("Room write ${key.substringBeforeLast(':')}") {
                db.kvCacheDao().put(KvCacheEntity(key, json.encodeToString(fresh), System.currentTimeMillis() + ttl))
            }
            fresh
        }
    }

    private suspend fun <T : Any> attempt(label: String, timeout: Long = REQUEST_TIMEOUT, block: suspend () -> T?): T? = try {
        val outcome = withTimeoutOrNull(timeout) { Result.success(block()) }
        if (outcome == null) AppLogger.warn("Catalog", "$label timed out after ${timeout}ms")
        outcome?.getOrThrow()
    } catch (error: Exception) {
        currentCoroutineContext().ensureActive()
        if (error is CancellationException && error !is TimeoutCancellationException) throw error
        AppLogger.warn("Catalog", "$label: ${error.javaClass.simpleName}: ${error.message}")
        null
    }

    private suspend fun <A, B> parallel(inputs: List<A>, load: suspend (A) -> B): List<B> = coroutineScope {
        inputs.map { async { load(it) } }.awaitAll()
    }
}
