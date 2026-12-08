package cn.toside.music.liquid.engine

import cn.toside.music.liquid.data.model.AlbumSummary
import cn.toside.music.liquid.data.model.ArtistSummary
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class OnlineCatalogParsersTest {
    @Test
    fun neteaseSpotlightReadsThreeIndependentModules() {
        val albums = parseCatalogAlbums("wy", json("""{"albums":[{"id":10,"name":"雲","artist":{"id":20,"name":"林"}}]}"""))
        val songs = parseCatalogTracks("wy", json("""{"data":[{"id":30,"name":"雨","artists":[{"name":"林"}]}]}"""))
        val artists = parseCatalogArtists("wy", json("""{"artists":[{"id":20,"name":"林","alias":["Lin"]}]}"""))
        assertEquals("20", albums.single().artistId)
        assertEquals("wy_30", songs.single().id)
        assertEquals("Lin", artists.single().alias)
    }

    @Test
    fun neteaseNewSongAcceptsLegacyDurationAndQualityFields() {
        val root = json("""{"data":[{"id":30,"name":"雨","duration":61000,"album":{"id":10},
            "lMusic":{"size":900000},"hMusic":{"size":2500000}}]}""")
        val song = parseCatalogTracks("wy", root).single()
        assertEquals("01:01", song.interval)
        assertEquals("10", song.meta.albumId)
        assertEquals(setOf("128k", "320k"), song.meta.qualityMap.keys)
    }

    @Test
    fun neteaseCloudSearchReadsAlbumAndArtistCounts() {
        val albums = parseCatalogAlbums("wy", json("""{"result":{"albumCount":42,"albums":[{"id":10,"name":"雲","size":8}]}}"""), 1, 1)
        val artists = parseCatalogArtists("wy", json("""{"result":{"artistCount":1,"artists":[{"id":20,"name":"林","musicSize":11}]}}"""), 1, 1)
        assertEquals(42, albums.total)
        assertEquals(true, albums.hasMore)
        assertEquals(8, albums.list.single().trackCount)
        assertEquals(false, artists.hasMore)
        assertEquals(11, artists.list.single().musicCount)
    }

    @Test
    fun neteaseAlbumTracksCarryPlaybackIdentifiersAndAdvertisedQualities() {
        val root = json("""{
            "album":{"id":10,"name":"雲","description":"简介","picUrl":"http://p1.music.126.net/cover.jpg"},
            "songs":[{"id":30,"name":"雨","ar":[{"name":"林"}],"dt":61000,
            "sq":{"size":21000000},"l":{"size":900000},"m":{"br":192000,"size":1400000},
            "h":{"size":2500000},"hr":{"size":40000000}}]
        }""")
        val detail = parseCatalogAlbumDetail(AlbumSummary("10", name = "雲"), root, root)
        val song = detail.tracks.single()
        assertEquals("简介", detail.description)
        assertEquals("wy_30", song.id)
        assertEquals("30", song.meta.songId)
        assertEquals("10", song.meta.albumId)
        assertEquals("雲", song.albumName)
        assertEquals("https://p1.music.126.net/cover.jpg", song.picUrl)
        assertEquals("01:01", song.interval)
        assertEquals(setOf("128k", "192k", "320k", "flac", "flac24bit"), song.meta.qualitys.map { it.type }.toSet())
        val encoded = Json.parseToJsonElement(Json.encodeToString(song)).toString()
        org.junit.Assert.assertTrue(encoded.contains("\"_qualitys\""))
        assertEquals(song.meta.qualitys.map { it.type }.toSet(), song.meta.qualityMap.keys)
    }

    @Test
    fun neteaseArtistDetailCombinesBiographySongsAndSeparateAlbums() {
        val detail = parseCatalogArtistDetail(
            ArtistSummary("20", name = "林"),
            json("""{"artist":{"id":20,"name":"林","briefDesc":"简介","albumSize":4},"hotSongs":[{"id":30,"name":"雨"}]}"""),
            null,
            json("""{"hotAlbums":[{"id":10,"name":"雲"}]}"""),
        )
        assertEquals("简介", detail.description)
        assertEquals(4, detail.artist.albumCount)
        assertEquals("wy_30", detail.hotTracks.single().id)
        assertEquals("20", detail.albums.single().artistId)
    }

    @Test
    fun qqMusicUSearchPreservesIdsAndMids() {
        val albums = json("""{"req":{"code":0,"data":{"meta":{"sum":22},"body":{"album":{"list":[{"albumID":10,"albumMID":"002album","albumName":"雲","singer_list":[{"id":20,"mid":"002artist","name":"林"}]}]}}}}}""")
        val artists = json("""{"req":{"code":0,"data":{"meta":{"sum":1},"body":{"singer":{"list":[{"singerID":20,"singerMID":"002artist","singerName":"林"}]}}}}}""")
        val results = parseCatalogAlbums("tx", albums, 1, 20)
        assertEquals(22, results.total)
        assertEquals("10", results.list.single().id)
        assertEquals("002album", results.list.single().mid)
        assertEquals("20", results.list.single().artistId)
        assertEquals("002artist", parseCatalogArtists("tx", artists).single().mid)
    }

    @Test
    fun qqAlbumDetailUnwrapsSongInfoAndBuildsPlayableMetadata() {
        val album = json("""{"req":{"code":0,"data":{"basicInfo":{"albumID":10,"albumMid":"002album","albumName":"雲","desc":"简介"}}}}""")
        val songs = json("""{"req":{"code":0,"data":{"songList":[{"songInfo":{"id":30,"mid":"002song","title":"雨","album":{"mid":"002album"},"file":{"media_mid":"002media","size_128mp3":100,"size_flac":1000}}}]}}}""")
        val detail = parseCatalogAlbumDetail(AlbumSummary("10", name = "雲", source = "tx"), album, songs)
        assertEquals("简介", detail.description)
        assertEquals("002song", detail.tracks.single().meta.songId)
        assertEquals("002media", detail.tracks.single().meta.strMediaMid)
        assertEquals("002album", detail.tracks.single().meta.albumMid)
        assertEquals("https://y.gtimg.cn/music/photo_new/T002R500x500M000002album.jpg", detail.tracks.single().picUrl)
        assertEquals(setOf("128k", "flac"), detail.tracks.single().meta.qualityMap.keys)
        val missing = json("""{"songList":[{"mid":"002song","title":"雨","album":{"mid":""}}]}""")
        assertNull(parseCatalogTracks("tx", missing).single().picUrl)
    }

    @Test
    fun kuwoSearchAcceptsLegacyResponseKeys() {
        val albums = json("""{"TOTAL":"39","abslist":[{"ALBUMID":"10","NAME":"雲","ARTIST":"林","ALBUMPIC":"http://img.kuwo.cn/cover.jpg"}]}""")
        val artists = json("""{"TOTAL":"1","abslist":[{"ARTISTID":"20","ARTIST":"林","MUSICNUM":"5"}]}""")
        assertEquals(39, parseCatalogAlbums("kw", albums, 1, 20).total)
        assertEquals("林", parseCatalogAlbums("kw", albums).single().artistName)
        assertEquals(5, parseCatalogArtists("kw", artists).single().musicCount)
    }

    @Test
    fun kuwoAlbumDetailAcceptsSingleQuotedJsonAndPreservesApostrophes() {
        val album = json("""{'albumid':10,'name':'Don\'t Stop','artist':'林','songnum':1,'musiclist':[{'id':'MUSIC_30','name':'Don't Stop','artist':'林','formats':'MP3128|ALFLAC'}]}""", "kw")
        val detail = parseCatalogAlbumDetail(AlbumSummary("10", name = "Unknown", source = "kw"), album, album)
        assertEquals("Don't Stop", detail.album.name)
        assertEquals("Don't Stop", detail.tracks.single().name)
        assertEquals("kw_30", detail.tracks.single().id)
        assertEquals("30", detail.tracks.single().meta.songId)
        assertEquals(setOf("128k", "flac"), detail.tracks.single().meta.qualityMap.keys)
    }

    @Test
    fun kuwoArtistTracksUseRidAndDoNotRequireAnAlbum() {
        val tracks = json("""{"abslist":[{"MUSICRID":"MUSIC_30","SONGNAME":"雨","ARTIST":"林","DURATION":61}]}""")
        val detail = parseCatalogArtistDetail(ArtistSummary("20", name = "林", source = "kw"), null, tracks, null)
        assertEquals("kw_30", detail.hotTracks.single().id)
        assertEquals("01:01", detail.hotTracks.single().interval)
    }

    @Test
    fun kugouSearchResolvesCoverTemplatesAndTotal() {
        val albums = json("""{"status":1,"data":{"total":3,"info":[{"albumid":10,"albumname":"雲","imgurl":"http://imge.kugou.com/{size}/cover.jpg"}]}}""")
        val artists = json("""{"status":1,"data":{"total":1,"info":[{"singerid":20,"singername":"林","songcount":7}]}}""")
        assertEquals(3, parseCatalogAlbums("kg", albums, 1, 2).total)
        assertEquals("https://imge.kugou.com/400/cover.jpg", parseCatalogAlbums("kg", albums).single().picUrl)
        assertEquals(7, parseCatalogArtists("kg", artists).single().musicCount)
    }

    @Test
    fun kugouChartTracksMatchSdkIdentityAndKeepAlbumMetadata() {
        val root = json("""{"data":{"info":[{"audio_id":30,"songname":"雨","hash":"base-hash","album_id":10,
            "remark":"雲","authors":[{"author_name":"林"}],"hash_high":"hires-hash"}]}}""")
        val song = parseCatalogTracks("kg", root).single()
        assertEquals("30_base-hash", song.id)
        assertEquals("林", song.singer)
        assertEquals("10", song.meta.albumId)
        assertEquals("雲", song.albumName)
        assertEquals("hires-hash", song.meta.qualityMap.getValue("flac24bit")["hash"])
    }

    @Test
    fun kugouDetailPreservesBaseAndQualityHashes() {
        val info = json("""{"data":{"albumid":10,"albumname":"雲","intro":"简介"}}""")
        val songs = json("""{"data":{"info":[{"audio_id":30,"filename":"林 - 雨","hash":"base-hash","320hash":"hq-hash","sqhash":"lossless-hash","duration":61}]}}""")
        val detail = parseCatalogAlbumDetail(AlbumSummary("10", name = "雲", source = "kg"), info, songs)
        val track = detail.tracks.single()
        assertEquals("简介", detail.description)
        assertEquals("雨", track.name)
        assertEquals("林", track.singer)
        assertEquals("base-hash", track.meta.hash)
        assertEquals("lossless-hash", track.meta.qualityMap.getValue("flac")["hash"])
        val artist = parseCatalogArtistDetail(
            ArtistSummary("20", name = "林", source = "kg"),
            json("""{"data":{"singerid":20,"singername":"林","intro":"Biography"}}"""),
            songs, json("""{"data":{"info":[{"albumid":10,"albumname":"雲"}]}}"""),
        )
        assertEquals("Biography", artist.description)
        assertEquals("10", artist.albums.single().id)
    }

    @Test
    fun miguSearchReadsSeparateResultEnvelopes() {
        val albums = json("""{"code":"000000","albumResultData":{"totalCount":3,"result":[{"albumId":"10","title":"雲","singers":[{"id":"20","name":"林"}],"imgItems":[{"img":"http://music.migu.cn/cover.jpg"}]}]}}""")
        val artists = json("""{"code":"000000","singerResultData":{"totalCount":1,"result":[{"singerId":"20","name":"林","songCount":7}]}}""")
        val result = parseCatalogAlbums("mg", albums, 1, 2)
        assertEquals(3, result.total)
        assertEquals("https://music.migu.cn/cover.jpg", result.list.single().picUrl)
        assertEquals("20", result.list.single().artistId)
        assertEquals(7, parseCatalogArtists("mg", artists).single().musicCount)
    }

    @Test
    fun miguAlbumDetailUsesRequestedIdWhenMetadataOmitsIt() {
        val detail = parseCatalogAlbumDetail(
            AlbumSummary("10", name = "Unknown", source = "mg"),
            json("""{"title":"雲","singer":"林","summary":"简介","totalCount":1}"""),
            json("""{"songList":[{"songId":"30","songName":"雨","copyrightId":"600001","newRateFormats":[{"formatType":"SQ","size":1000}]}]}"""),
        )
        assertEquals("10", detail.album.id)
        assertEquals("雲", detail.album.name)
        assertEquals("600001", detail.tracks.single().meta.copyrightId)
        assertEquals("10", detail.tracks.single().meta.albumId)
    }

    @Test
    fun primaryArtistHandlesSupportedSeparatorsWithoutSplittingNamesOnSpaces() {
        for (separator in listOf("、", " / ", "&", ",", " Feat. ")) {
            assertEquals("A B", extractPrimaryArtistName(" A B${separator}C"))
        }
        assertEquals("", extractPrimaryArtistName("  "))
    }

    @Test
    fun artistFallbackMatchesIndividualCreditsWithoutSubstringMatches() {
        assertEquals(true, matchesCatalogArtist("Lin", "A B & LIN"))
        assertEquals(true, matchesCatalogArtist("Lin / A B", "Lin"))
        assertEquals(false, matchesCatalogArtist("Lin", "Lincoln"))
    }

    @Test
    fun coverNormalizationRejectsMissingQqMidsAndKeepsExistingQuery() {
        assertEquals("https://imge.kugou.com/400/a.jpg?v=2", normalizeCatalogCoverUrl("http://imge.kugou.com/{size}/a.jpg?v=2"))
        assertEquals("https://img.example.com/320/a.jpg", normalizeCatalogCoverUrl("//img.example.com/{size}/a.jpg", 320))
        for (mid in listOf("", "null", "undefined")) {
            assertNull(normalizeCatalogCoverUrl("https://y.gtimg.cn/music/photo_new/T002R500x500M000$mid.jpg?x=1"))
        }
        assertNull(normalizeCatalogCoverUrl("file:///a.jpg"))
    }

    @Test
    fun aggregationInterleavesUniqueEntriesWithoutMergingAcrossSources() {
        val first = AlbumSummary("1", name = "First", source = "wy")
        val next = AlbumSummary("2", name = "Next", source = "wy")
        val second = AlbumSummary("1", name = "Second", source = "tx")
        val inputs = listOf(listOf(first, first, next), emptyList(), listOf(second))
        assertEquals(listOf(first, second, next), interleaveCatalog(inputs) { it.source to it.id })
    }

    private fun json(raw: String, source: String = "wy") = parseCatalogJson(raw, source)
}
