package cn.toside.music.liquid.engine

import cn.toside.music.liquid.data.model.AlbumDetailResult
import cn.toside.music.liquid.data.model.AlbumSummary
import cn.toside.music.liquid.data.model.ArtistDetailResult
import cn.toside.music.liquid.data.model.ArtistSummary
import cn.toside.music.liquid.data.model.CatalogSearchResult
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.MusicMeta
import cn.toside.music.liquid.data.model.MusicSources.KG
import cn.toside.music.liquid.data.model.MusicSources.KW
import cn.toside.music.liquid.data.model.MusicSources.MG
import cn.toside.music.liquid.data.model.MusicSources.TX
import cn.toside.music.liquid.data.model.MusicSources.WY
import cn.toside.music.liquid.data.model.QualityItem
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import java.net.URI
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

private val primaryArtistSeparator = Regex("[、/&,，]|\\bfeat\\.", RegexOption.IGNORE_CASE)
private val invalidQqCover = Regex("M000(?:null|undefined|0|空)?\\.(?:jpg|jpeg|png)$", RegexOption.IGNORE_CASE)
private val singleQuotedToken = Regex("\"(?:\\\\.|[^\"\\\\])*\"|'((?:\\\\.|[^\\\\])*?)'(?=\\s*[:,}\\]])")

internal fun extractPrimaryArtistName(singer: String): String = primaryArtistSeparator.split(singer.trim(), 2).first().trim()

internal fun matchesCatalogArtist(name: String, credits: String): Boolean {
    val primary = extractPrimaryArtistName(name)
    if (primary.isEmpty()) return false
    return name.trim().equals(credits.trim(), true) ||
        primaryArtistSeparator.split(credits).any { it.trim().equals(primary, true) }
}

internal fun normalizeCatalogCoverUrl(raw: String?, size: Int = 500): String? {
    val value = raw?.trim()?.takeIf(String::isNotEmpty) ?: return null
    val secured = when {
        value.startsWith("http://", true) -> "https://${value.substring(7)}"
        value.startsWith("//") -> "https:$value"
        value.startsWith("https://", true) -> value
        else -> return null
    }
    val encoded = secured.replace(" ", "%20").replace("|", "%7C")
    val uri = try {
        URI.create(encoded.replace("{size}", size.toString()))
    } catch (_: IllegalArgumentException) {
        return null
    }
    val host = uri.host ?: return null
    if (uri.rawUserInfo != null || invalidQqCover.containsMatchIn(uri.path.orEmpty())) return null
    return if (host.equals("kugou.com", true) || host.endsWith(".kugou.com", true)) {
        encoded.replace("{size}", "400")
    } else uri.toString()
}

internal fun parseCatalogJson(raw: String, source: String): JsonObject {
    val text = raw.trim().removePrefix("﻿")
    val input = if (source == KW && "'" in text) fixSingleQuotes(text) else text
    return Json.parseToJsonElement(input) as? JsonObject ?: throw IllegalArgumentException("Expected catalog object")
}

private fun fixSingleQuotes(text: String): String = singleQuotedToken.replace(text) { match ->
    val quoted = match.groups[1]?.value ?: return@replace match.value
    val escaped = Regex("\\\\.|\"").replace(quoted) {
        when (it.value) {
            "\\'" -> "'"
            "\"" -> "\\\""
            else -> it.value
        }
    }
    "\"$escaped\""
}

internal fun <T, K> interleaveCatalog(lists: List<List<T>>, key: (T) -> K): List<T> {
    val unique = lists.map { it.distinctBy(key) }
    val seen = HashSet<K>()
    return buildList {
        for (index in 0 until (unique.maxOfOrNull { it.size } ?: 0)) {
            unique.mapNotNull { it.getOrNull(index) }.filterTo(this) { seen.add(key(it)) }
        }
    }
}

internal fun parseCatalogAlbums(source: String, root: JsonObject?): List<AlbumSummary> =
    catalogRows(source, root, artist = false).mapNotNull { parseAlbum(source, it) }.distinctBy { it.id }

internal fun parseCatalogArtists(source: String, root: JsonObject?): List<ArtistSummary> =
    catalogRows(source, root, artist = true).mapNotNull { parseArtist(source, it) }.distinctBy { it.id }

internal fun parseCatalogAlbums(source: String, root: JsonObject?, page: Int, limit: Int): CatalogSearchResult<AlbumSummary> =
    searchResult(source, root, page, limit, artist = false, parseCatalogAlbums(source, root))

internal fun parseCatalogArtists(source: String, root: JsonObject?, page: Int, limit: Int): CatalogSearchResult<ArtistSummary> =
    searchResult(source, root, page, limit, artist = true, parseCatalogArtists(source, root))

private fun <T> searchResult(source: String, root: JsonObject?, page: Int, limit: Int, artist: Boolean, list: List<T>): CatalogSearchResult<T> {
    val data = moduleData(source, root, artist)
    val count = when (source) {
        WY -> data.number(if (artist) "artistCount" else "albumCount")
        TX -> data.obj("meta").number("sum", "total") ?: qqSearchCategory(data, artist).number("total", "sum")
        KW, KG, MG -> data.number("total", "TOTAL", "totalCount", "count")
        else -> null
    }
    val end = page.toLong() * limit
    val total = count ?: if (list.isEmpty()) 0 else (end - limit + list.size).coerceAtMost(Int.MAX_VALUE.toLong()).toInt()
    val more = data.text("more", "hasMore")?.toBooleanStrictOrNull() ?: (count?.let { it > end } ?: (list.size >= limit))
    return CatalogSearchResult(list, total, more, source)
}

private fun moduleData(source: String, root: JsonObject?, artist: Boolean): JsonObject? = when (source) {
    WY -> root.obj("result") ?: root
    TX -> root.obj("req", "new_album", "new_song", "singer_list", "search").obj("data") ?: root.obj("data") ?: root
    KW, KG -> root.obj("data") ?: root
    MG -> root.obj(if (artist) "singerResultData" else "albumResultData") ?: root.obj("data") ?: root
    else -> root
}

private fun qqSearchCategory(data: JsonObject?, artist: Boolean): JsonObject? =
    data.obj("body").obj(if (artist) "singer" else "album")

private fun catalogRows(source: String, root: JsonObject?, artist: Boolean): List<JsonObject> {
    val data = moduleData(source, root, artist)
    return when (source) {
        WY -> if (artist) data.rows("artists") else data.rows("albums", "hotAlbums")
        TX -> qqSearchCategory(data, artist).rows("list").ifEmpty {
            if (artist) data.rows("singerlist", "singerList", "list") else data.rows("albums", "albumlist", "albumList", "list")
        }
        KW -> if (artist) data.rows("abslist", "artistlist", "list") else data.rows("abslist", "albumlist", "list")
        KG -> data.rows("info", "list", "lists")
        MG -> if (artist) data.rows("result", "singers", "singerList", "list") else data.rows("result", "albums", "albumList", "albumInfoList", "list")
        else -> emptyList()
    }
}

private fun parseAlbum(source: String, row: JsonObject, fallbackId: String? = null): AlbumSummary? {
    val data = row.obj("albumInfo", "album_info") ?: row
    val mid = data.text("albumMid", "albumMID", "album_mid", "mid")
    val id = data.text("albumId", "albumID", "ALBUMID", "albumid", "album_id", "id").validCatalogId()
        ?: mid ?: fallbackId ?: return null
    val name = data.text("albumName", "albumname", "album_name", "ALBUM", "ALBUMNAME", "name", "NAME", "title") ?: return null
    val credits = data.credits()
    val date = data.text("publishTime", "publish_date", "publicTime", "pubTime", "pubtime", "publish_time", "RELEASEDATE", "releaseDate")
    return AlbumSummary(
        id = id, mid = mid, name = name, artistName = data.singerName(credits).orEmpty(),
        artistId = credits.firstOrNull().text("id", "artistId", "singerId", "mid") ?: data.text("artistid", "ARTISTID", "artistId", "singerid", "singerId"),
        picUrl = data.cover() ?: if (source == TX) qqCover("T002", mid) else null,
        publishTime = if (source == WY) date?.toLongOrNull()?.let(::formatNeteaseDate) ?: date else date,
        trackCount = data.number("size", "song_count", "songCount", "trackCount", "songnum", "SONGNUM", "totalCount", "songcount", "total") ?: 0,
        company = data.text("company", "company_name", "COMPANY", "publishCompany"), source = source,
    )
}

private fun formatNeteaseDate(timestamp: Long): String = SimpleDateFormat("yyyy-MM-dd", Locale.ROOT).apply {
    timeZone = TimeZone.getTimeZone("UTC")
}.format(Date(timestamp))

private fun parseArtist(source: String, row: JsonObject, fallbackId: String? = null): ArtistSummary? {
    val data = row.obj("singerInfo", "singer_info") ?: row
    val mid = data.text("mid", "singerMid", "singerMID", "singer_mid")
    val id = data.text("artistId", "artistid", "ARTISTID", "singerId", "singerid", "singerID", "singer_id", "id").validCatalogId()
        ?: mid ?: fallbackId ?: return null
    val name = data.text("name", "NAME", "artistName", "artist", "ARTIST", "singerName", "singername", "singer_name", "title") ?: return null
    return ArtistSummary(
        id = id, mid = mid, name = name, alias = data.text("alias", "trans") ?: data.strings("alias").takeIf { it.isNotEmpty() }?.joinToString("、"),
        picUrl = data.cover() ?: if (source == TX) qqCover("T001", mid) else null,
        musicCount = data.number("musicSize", "MUSICNUM", "musicNum", "songCount", "songcount", "song_num", "SONGNUM") ?: 0,
        albumCount = data.number("albumSize", "albumCount", "albumcount", "album_num", "ALBUMNUM") ?: 0, source = source,
    )
}

internal fun parseCatalogAlbumDetail(seed: AlbumSummary, info: JsonObject?, songs: JsonObject?): AlbumDetailResult {
    val data = moduleData(seed.source, info, artist = false)
    val row = data.obj("album", "basicInfo", "albumInfo") ?: data
    val album = row?.let { parseAlbum(seed.source, it, seed.id) }?.let {
        it.copy(id = seed.id, mid = it.mid ?: seed.mid, artistName = it.artistName.ifBlank { seed.artistName },
            artistId = it.artistId ?: seed.artistId, picUrl = it.picUrl ?: seed.picUrl, publishTime = it.publishTime ?: seed.publishTime,
            trackCount = it.trackCount.takeIf { n -> n > 0 } ?: seed.trackCount, company = it.company ?: seed.company)
    } ?: seed.copy(picUrl = row.cover() ?: seed.picUrl)
    val tracks = parseCatalogTracks(seed.source, songs, album)
    return AlbumDetailResult(album, row.text("description", "desc", "intro", "info", "summary") ?: data.text("description", "desc"), tracks)
}

internal fun parseCatalogArtistDetail(seed: ArtistSummary, info: JsonObject?, songs: JsonObject?, albums: JsonObject?): ArtistDetailResult {
    val data = moduleData(seed.source, info, artist = true)
    val row = data.obj("artist", "singer", "singerInfo", "singer_info", "basicInfo") ?: data
    val artist = row?.let { parseArtist(seed.source, it, seed.id) }?.let {
        it.copy(id = seed.id, mid = it.mid ?: seed.mid, alias = it.alias ?: seed.alias, picUrl = it.picUrl ?: seed.picUrl,
            musicCount = it.musicCount.takeIf { n -> n > 0 } ?: seed.musicCount, albumCount = it.albumCount.takeIf { n -> n > 0 } ?: seed.albumCount)
    } ?: seed.copy(picUrl = row.cover() ?: seed.picUrl)
    val tracks = parseCatalogTracks(seed.source, songs).ifEmpty { parseCatalogTracks(seed.source, info) }
    val releases = parseCatalogAlbums(seed.source, albums).map {
        it.copy(artistName = it.artistName.ifBlank { artist.name }, artistId = it.artistId ?: artist.id)
    }
    return ArtistDetailResult(artist, row.text("briefDesc", "desc", "description", "intro", "info", "summary") ?: data.text("desc", "description"), tracks, releases)
}

internal fun parseCatalogTracks(source: String, root: JsonObject?, album: AlbumSummary? = null): List<MusicInfo> {
    val data = moduleData(source, root, artist = false)
    val rows = when (source) {
        WY -> data.rows("songs", "hotSongs", "data")
        TX -> data.rows("songList", "songlist", "list", "songs")
        KW -> data.rows("musiclist", "abslist", "list")
        KG -> data.rows("info", "list", "lists", "songs")
        MG -> data.obj("columnInfo").rows("contents").ifEmpty { data.rows("songList", "songs", "list") }
        else -> emptyList()
    }
    return rows.mapNotNull { parseTrack(source, it.obj("songInfo", "songinfo", "musicData", "objectInfo") ?: it, album) }.distinctBy { it.id }
}

private fun parseTrack(source: String, row: JsonObject, album: AlbumSummary?): MusicInfo? {
    val hash = if (source == KG) row.text("hash", "filehash", "FileHash") ?: return null else null
    val id = when (source) {
        WY -> row.text("id")
        TX -> row.text("mid", "songmid", "songMid")
        KW -> row.text("id", "MUSICRID", "musicrid", "rid")?.removePrefix("MUSIC_")
        KG -> row.text("audio_id", "audioid", "Audioid", "audioId", "songid") ?: hash
        MG -> row.text("songId", "id")
        else -> null
    }?.takeIf { it.isNotBlank() } ?: return null
    val filename = row.text("filename", "fileName", "FileName")
    val name = row.text("title", "name", "SONGNAME", "songname", "songName", "audio_name") ?: filename?.substringAfter(" - ") ?: return null
    val singer = row.singerName(row.credits()) ?: filename?.substringBefore(" - ", "")?.takeIf { it.isNotBlank() } ?: album?.artistName.orEmpty()
    val release = row.obj("al", "album") ?: row.rows("albums").firstOrNull()
    val albumMid = if (source == TX) release.text("mid") ?: row.text("albumMid", "albummid") ?: album?.mid else null
    val cover = release.cover() ?: row.cover() ?: album?.picUrl ?: if (source == TX) qqCover("T002", albumMid) else null
    val qualities = trackQualities(source, row, hash)
    val file = row.obj("file")
    return MusicInfo(
        id = if (source == KG) "${id}_$hash" else "${source}_$id",
        name = name, singer = singer, source = source, interval = trackInterval(source, row),
        meta = MusicMeta(
            songId = id, id = if (source == TX) row.text("id", "songid", "songId") else null,
            albumId = albumMid ?: release.text("id", "albumId")
                ?: row.text("albumId", "albumid", "ALBUMID", "album_id") ?: album?.id,
            albumName = release.text("name", "title")
                ?: row.text("albumName", "albumname", "ALBUM", "album", "remark") ?: album?.name.orEmpty(),
            albumMid = albumMid, picUrl = cover, hash = hash,
            strMediaMid = if (source == TX) file.text("media_mid", "mediaMid") ?: row.text("strMediaMid", "media_mid") ?: id else null,
            copyrightId = row.text("copyrightId"), lrcUrl = row.text("lrcUrl", "lyricUrl"),
            mrcUrl = row.text("mrcUrl"), trcUrl = row.text("trcUrl"), qualitys = qualities,
            qualityMap = qualities.associate { it.type to mapOf("size" to it.size.takeIf(String::isNotEmpty), "hash" to it.hash) },
        ),
    )
}

private fun trackQualities(source: String, row: JsonObject, hash: String?): List<QualityItem> = when (source) {
    WY -> listOf("l" to "128k", "m" to "192k", "h" to "320k", "sq" to "flac", "hr" to "flac24bit").mapNotNull { (field, type) ->
        row.obj(field, "${field}Music")?.let { QualityItem(type, it.text("size").orEmpty()) }
    }
    TX -> {
        val file = row.obj("file") ?: row
        listOf("size_128mp3" to "128k", "size_320mp3" to "320k", "size_flac" to "flac", "size_hires" to "flac24bit").mapNotNull { (field, type) ->
            file.text(field)?.takeIf { (it.toLongOrNull() ?: 0L) > 0 }?.let { QualityItem(type, it) }
        }
    }
    KW -> {
        val formats = row.text("formats", "FORMATS").orEmpty().uppercase(Locale.ROOT).split('|')
        listOf("MP3128" to "128k", "MP3192" to "192k", "MP3H" to "320k", "ALFLAC" to "flac", "HIRFLAC" to "flac24bit")
            .filter { it.first in formats }.map { QualityItem(it.second) }
    }
    KG -> listOfNotNull(
        hash?.let { QualityItem("128k", row.text("filesize", "FileSize").orEmpty(), it) },
        row.hashQuality("320k", row.text("320hash", "hqhash", "HQFileHash"), "320filesize", "hqfilesize", "HQFileSize"),
        row.hashQuality("flac", row.text("sqhash", "SQFileHash"), "sqfilesize", "SQFileSize"),
        row.hashQuality("flac24bit", row.text("reshash", "ResFileHash", "hash_high"), "resfilesize", "ResFileSize", "filesize_high"),
    )
    MG -> row.rows("newRateFormats", "audioFormats").mapNotNull {
        val type = when (it.text("formatType")) {
            "PQ" -> "128k"
            "HQ" -> "320k"
            "SQ" -> "flac"
            "ZQ" -> "flac24bit"
            else -> null
        } ?: return@mapNotNull null
        QualityItem(type, it.text("size", "androidSize").orEmpty())
    }.distinctBy { it.type }
    else -> emptyList()
}

private fun JsonObject.hashQuality(type: String, hash: String?, vararg size: String): QualityItem? =
    hash?.let { QualityItem(type, text(*size).orEmpty(), it) }

private fun trackInterval(source: String, row: JsonObject): String? {
    val duration = row.text("dt", "duration", "DURATION", "Duration", "interval", "length") ?: return null
    if (':' in duration) return duration
    val seconds = duration.toLongOrNull()?.takeIf { it >= 0L } ?: return null
    val whole = if (source == WY) seconds / 1_000 else seconds
    return "${(whole / 60).toString().padStart(2, '0')}:${(whole % 60).toString().padStart(2, '0')}"
}

private fun qqCover(kind: String, mid: String?): String? =
    mid?.takeIf { it.matches(Regex("[A-Za-z0-9]+")) }?.let {
        normalizeCatalogCoverUrl("https://y.gtimg.cn/music/photo_new/${kind}R500x500M000$it.jpg")
    }

private fun JsonObject?.cover(): String? {
    val raw = text("picUrl", "coverUrl", "imgurl", "imgUrl", "pic", "PIC", "ALBUMPIC", "img", "hts_img", "img3", "img2", "img1", "albumPic", "singerPic")
        ?: rows("imgItems", "albumImgs").firstOrNull().text("img", "url")
    return normalizeCatalogCoverUrl(raw)
}

private fun JsonObject.credits(): List<JsonObject> =
    rows("ar", "artists", "singer", "singer_list", "singers", "singerList", "singerlist", "authors", "Singers")
        .ifEmpty { listOfNotNull(obj("artist", "singer")) }

private fun JsonObject.singerName(credits: List<JsonObject>): String? = credits
    .mapNotNull { it.text("name", "artistName", "singerName", "singername", "singer_name", "author_name", "title") }.joinToString("、").ifBlank {
        text("singername", "singerName", "author_name", "artist_name", "author", "artist", "ARTIST", "singer").orEmpty()
    }.takeIf(String::isNotBlank)

internal fun JsonObject?.catalogStatus(source: String): String? = when (source) {
    WY -> text("code")?.takeUnless { it == "200" }
    TX -> text("code")?.takeUnless { it == "0" }
        ?: obj("req", "new_album", "new_song", "singer_list").text("code")?.takeUnless { it == "0" }
    KG -> text("status")?.takeUnless { it == "1" }
        ?: text("error_code", "errcode")?.takeUnless { it == "0" }
    MG -> text("code")?.takeUnless { it == "000000" || it == "0" || it == "200" }
    else -> null
}

private fun String?.validCatalogId(): String? = this?.takeUnless { it == "0" }
private fun JsonObject?.obj(vararg keys: String): JsonObject? = keys.firstNotNullOfOrNull { this?.get(it) as? JsonObject }
private fun JsonObject?.rows(vararg keys: String): List<JsonObject> = keys.firstNotNullOfOrNull { key ->
    (this?.get(key) as? JsonArray)?.mapNotNull { it as? JsonObject }?.takeIf { it.isNotEmpty() }
}.orEmpty()
private fun JsonObject?.strings(key: String): List<String> = (this?.get(key) as? JsonArray).orEmpty()
    .mapNotNull { (it as? JsonPrimitive)?.contentOrNull }
private fun JsonObject?.number(vararg keys: String): Int? = text(*keys)?.toIntOrNull()?.takeIf { it >= 0 }
private fun JsonObject?.text(vararg keys: String): String? = keys.firstNotNullOfOrNull {
    (this?.get(it) as? JsonPrimitive)?.contentOrNull?.trim()?.takeIf { value ->
        value.isNotEmpty() && !value.equals("null", true) && !value.equals("undefined", true)
    }
}
