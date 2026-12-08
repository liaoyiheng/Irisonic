package cn.toside.music.liquid.engine

import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.PlaylistIds
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.nio.charset.StandardCharsets
import java.util.zip.GZIPOutputStream

class LxSyncAndBackupTest {

    @Test
    fun wireCodecLeavesShortPayloadsRawAndCompressesOver1024Chars() {
        val shortJson = """{"name":"1","path":["finished"],"data":[]}"""
        assertTrue(shortJson.length <= LxSyncProtocol.GZIP_THRESHOLD_CHARS)
        val encodedShort = LxSyncProtocol.encodeWireMessage(shortJson)
        assertEquals(shortJson, encodedShort)
        assertEquals(shortJson, LxSyncProtocol.decodeWireMessage(encodedShort))

        val longText = "洛雪音乐_" + "a".repeat(1200)
        val longJson = """{"name":"2","data":["$longText"]}"""
        assertTrue(longJson.length > LxSyncProtocol.GZIP_THRESHOLD_CHARS)
        val encodedLong = LxSyncProtocol.encodeWireMessage(longJson)
        assertTrue(encodedLong.startsWith("cg_"))
        assertEquals(longJson, LxSyncProtocol.decodeWireMessage(encodedLong))
    }

    @Test
    fun rpcDispatcherHandlesSyncLifecycleListAndDislikeActions() = runTest {
        val fake = FakeSyncRpcHandler()
        var responseCallbackName: String? = null
        val dispatcher = LxSyncRpcDispatcher(fake) { name, _, _ -> responseCallbackName = name }

        // getEnabledFeatures
        val featuresResp = dispatcher.dispatch(
            LxSyncProtocol.buildRequest(
                "c1",
                "getEnabledFeatures",
                listOf(JsonPrimitive("server"), buildJsonObject { put("list", 1); put("dislike", 1) }),
            ),
        )!!.let { syncProtocolJson.parseToJsonElement(it).jsonObject }
        assertTrue(featuresResp["error"] is JsonNull)
        val features = featuresResp["data"]!!.jsonObject
        assertFalse(features["list"]!!.jsonObject["skipSnapshot"]!!.jsonPrimitive.boolean)
        assertFalse(features["dislike"]!!.jsonObject["skipSnapshot"]!!.jsonPrimitive.boolean)

        // list_sync_get_sync_mode & list_sync_set_list_data & list_sync_get_md5
        val modeResp = syncProtocolJson.parseToJsonElement(
            dispatcher.dispatch(LxSyncProtocol.buildRequest("c2", "list_sync_get_sync_mode"))!!,
        ).jsonObject
        assertEquals("merge_local_remote", modeResp["data"]!!.jsonPrimitive.content)

        val initialData = buildJsonObject {
            put("defaultList", buildJsonArray { add(sampleTrackJson("wy_1", "晴天")) })
            put("loveList", buildJsonArray {})
            put("userList", buildJsonArray {})
        }
        dispatcher.dispatch(LxSyncProtocol.buildRequest("c3", "list_sync_set_list_data", listOf(initialData)))

        val md5Resp = syncProtocolJson.parseToJsonElement(
            dispatcher.dispatch(LxSyncProtocol.buildRequest("c4", "list_sync_get_md5"))!!,
        ).jsonObject
        val listDataResp = syncProtocolJson.parseToJsonElement(
            dispatcher.dispatch(LxSyncProtocol.buildRequest("c5", "list_sync_get_list_data"))!!,
        ).jsonObject
        val expectedMd5 = LxSyncProtocol.md5Hex(
            syncProtocolJson.encodeToString(JsonObject.serializer(), listDataResp["data"]!!.jsonObject),
        )
        assertEquals(expectedMd5, md5Resp["data"]!!.jsonPrimitive.content)

        dispatcher.dispatch(LxSyncProtocol.buildRequest("c6", "list_sync_finished"))
        assertTrue(fake.listFinished)

        // onListSyncAction: list_create, list_music_add, list_music_remove, list_music_clear, list_data_overwrite
        dispatcher.dispatch(
            LxSyncProtocol.buildRequest(
                "c7",
                "onListSyncAction",
                listOf(buildJsonObject {
                    put("action", "list_create")
                    put("data", buildJsonObject {
                        put("position", 0)
                        put("listInfos", buildJsonArray {
                            add(buildJsonObject { put("id", "u1"); put("name", "通勤") })
                        })
                    })
                }),
            ),
        )
        assertEquals(listOf("u1"), fake.userLists.keys.toList())

        dispatcher.dispatch(
            LxSyncProtocol.buildRequest(
                "c8",
                "onListSyncAction",
                listOf(buildJsonObject {
                    put("action", "list_music_add")
                    put("data", buildJsonObject {
                        put("id", "u1")
                        put("addMusicLocationType", "top")
                        put("musicInfos", buildJsonArray {
                            add(sampleTrackJson("wy_2", "稻香"))
                            add(sampleTrackJson("wy_3", "夜曲"))
                        })
                    })
                }),
            ),
        )
        assertEquals(listOf("wy_2", "wy_3"), fake.userLists["u1"]?.map { it.id })

        dispatcher.dispatch(
            LxSyncProtocol.buildRequest(
                "c9",
                "onListSyncAction",
                listOf(buildJsonObject {
                    put("action", "list_music_remove")
                    put("data", buildJsonObject {
                        put("listId", "u1")
                        put("ids", buildJsonArray { add(JsonPrimitive("wy_2")) })
                    })
                }),
            ),
        )
        assertEquals(listOf("wy_3"), fake.userLists["u1"]?.map { it.id })

        dispatcher.dispatch(
            LxSyncProtocol.buildRequest(
                "c10",
                "onListSyncAction",
                listOf(buildJsonObject {
                    put("action", "list_music_clear")
                    put("data", buildJsonArray { add(JsonPrimitive("u1")) })
                }),
            ),
        )
        assertTrue(fake.userLists["u1"].orEmpty().isEmpty())

        dispatcher.dispatch(
            LxSyncProtocol.buildRequest(
                "c11",
                "onListSyncAction",
                listOf(buildJsonObject {
                    put("action", "list_data_overwrite")
                    put("data", buildJsonObject {
                        put("defaultList", buildJsonArray {})
                        put("loveList", buildJsonArray { add(sampleTrackJson("wy_9", "七里香")) })
                        put("userList", buildJsonArray {})
                    })
                }),
            ),
        )
        assertEquals(listOf("wy_9"), fake.loveList.map { it.id })
        assertTrue(fake.userLists.isEmpty())

        // Dislike RPCs
        dispatcher.dispatch(
            LxSyncProtocol.buildRequest("d1", "dislike_sync_set_list_data", listOf(JsonPrimitive("  BadSong@Singer \n"))),
        )
        val dMd5 = syncProtocolJson.parseToJsonElement(
            dispatcher.dispatch(LxSyncProtocol.buildRequest("d2", "dislike_sync_get_md5"))!!,
        ).jsonObject
        assertEquals(LxSyncProtocol.md5Hex("BadSong@Singer"), dMd5["data"]!!.jsonPrimitive.content)

        val dMode = syncProtocolJson.parseToJsonElement(
            dispatcher.dispatch(LxSyncProtocol.buildRequest("d3", "dislike_sync_get_sync_mode"))!!,
        ).jsonObject
        assertEquals("merge_local_remote", dMode["data"]!!.jsonPrimitive.content)

        dispatcher.dispatch(LxSyncProtocol.buildRequest("d4", "dislike_sync_finished"))
        assertTrue(fake.dislikeFinished)

        dispatcher.dispatch(
            LxSyncProtocol.buildRequest(
                "d5",
                "onDislikeSyncAction",
                listOf(buildJsonObject {
                    put("action", "dislike_music_add")
                    put("data", buildJsonArray {
                        add(buildJsonObject { put("name", "Noise"); put("singer", "Bot") })
                    })
                }),
            ),
        )
        assertTrue(fake.dislikeRules.contains("Noise@Bot"))

        dispatcher.dispatch(
            LxSyncProtocol.buildRequest(
                "d6",
                "onDislikeSyncAction",
                listOf(buildJsonObject { put("action", "dislike_music_clear") }),
            ),
        )
        assertEquals("", fake.dislikeRules)

        // finished + unknown method + client response pass-through
        dispatcher.dispatch(LxSyncProtocol.buildRequest("f1", "finished"))
        assertTrue(fake.allFinished)

        val unknownResp = syncProtocolJson.parseToJsonElement(
            dispatcher.dispatch(LxSyncProtocol.buildRequest("u1", "nonexistent_fn"))!!,
        ).jsonObject
        assertEquals("nonexistent_fn is not defined", unknownResp["error"]!!.jsonPrimitive.content)

        assertNull(dispatcher.dispatch("""{"name":"cli_1","error":null,"data":"ok"}"""))
        assertEquals("cli_1", responseCallbackName)
        assertNull(dispatcher.dispatch("""{"path":["finished"]}"""))
    }

    @Test
    fun backupParserSupportsV1V2AllDataPartialAndGzipLxmc() {
        // 1. Legacy v1 playList with numeric songmid/albumId/songId and invalid array entry
        val v1Json = """
            {
              "type": "playList",
              "data": [
                {
                  "id": "default",
                  "name": "试听列表",
                  "list": [
                    {
                      "source": "wy",
                      "songmid": 186016,
                      "songId": 186016,
                      "albumId": 18889,
                      "name": "晴天",
                      "singer": "周杰伦",
                      "albumName": "叶惠美",
                      "img": "https://p1.music.126.net/cover.jpg",
                      "interval": "04:29",
                      "types": [{"type": "128k", "size": "4.1M"}, {"type": "flac", "size": "28M"}]
                    },
                    "corrupted_entry"
                  ]
                }
              ]
            }
        """.trimIndent()
        val v1Parsed = parseBackupJson(v1Json)
        assertEquals("playList", v1Parsed.type)
        val v1Track = v1Parsed.playlists.single().tracks.single()
        assertEquals("wy_186016", v1Track.id)
        assertEquals("18889", v1Track.meta.albumId)
        assertEquals("https://p1.music.126.net/cover.jpg", v1Track.picUrl)
        assertEquals(2, v1Track.meta.qualitys.size)

        // 2. v2 playList_v2 with nested meta and missing id fallback
        val v2Json = """
            {
              "type": "playList_v2",
              "data": [
                {
                  "id": "love",
                  "name": "我的收藏",
                  "list": [
                    {
                      "name": "泡沫",
                      "singer": "G.E.M.",
                      "source": "tx",
                      "meta": {
                        "songId": 99001,
                        "albumName": "Xposed",
                        "qualitys": [{"type": "320k", "size": "9.2M"}]
                      }
                    }
                  ]
                }
              ]
            }
        """.trimIndent()
        val gzippedBytes = ByteArrayOutputStream().use { bos ->
            GZIPOutputStream(bos).use { it.write(v2Json.toByteArray(StandardCharsets.UTF_8)) }
            bos.toByteArray()
        }
        val v2Parsed = parseBackupPayload(gzippedBytes)
        assertEquals("playList_v2", v2Parsed.type)
        assertEquals("tx_99001", v2Parsed.playlists.single().tracks.single().id)

        // 3. allData with object playList & string dislikeInfo
        val allDataObj = parseBackupJson(
            """
            {
              "type": "allData",
              "playList": {
                "defaultList": [{"source": "kw", "songmid": 777, "name": "夜航"}],
                "loveList": [{"source": "wy", "songmid": 888, "name": "告白"}],
                "userList": [{"id": "custom_1", "name": "跑步", "list": []}]
              },
              "dislikeInfo": "Bad@Artist"
            }
            """.trimIndent(),
        )
        assertEquals(3, allDataObj.playlists.size)
        assertEquals(PlaylistIds.DEFAULT, allDataObj.playlists[0].id)
        assertEquals(PlaylistIds.LOVE, allDataObj.playlists[1].id)
        assertEquals("Bad@Artist", allDataObj.dislikeRules)

        // 4. defautlList, playListPart, dislikeList
        val defaultBackup = parseBackupJson(
            """{"type":"defautlList","data":{"id":"default","name":"试听列表","list":[{"source":"wy","songmid":"55","name":"简单爱"}]}}""",
        )
        assertEquals(PlaylistIds.DEFAULT, defaultBackup.playlists.single().id)
        assertEquals("wy_55", defaultBackup.playlists.single().tracks.single().id)

        val partBackup = parseBackupJson(
            """{"type":"playListPart","data":{"id":"part_1","name":"分享歌单","list":[{"source":"wy","songmid":"66","name":"花海"}]}}""",
        )
        assertEquals("part_1", partBackup.playlists.single().id)

        val dislikeBackup = parseBackupJson("""{"type":"dislikeList","data":{"rules":"SongA@SingerB"}}""")
        assertTrue(dislikeBackup.playlists.isEmpty())
        assertEquals("SongA@SingerB", dislikeBackup.dislikeRules)
    }

    @Test
    fun gunzipUtf8BoundedRejectsOversizedPayload() {
        val raw = "a".repeat(256).toByteArray(StandardCharsets.UTF_8)
        val gz = ByteArrayOutputStream().use { bos -> GZIPOutputStream(bos).use { it.write(raw) }; bos.toByteArray() }
        val err = runCatching { gunzipUtf8Bounded(gz, maxBytes = 100) }.exceptionOrNull()
        assertTrue(err is IllegalArgumentException)
        assertEquals("a".repeat(256), gunzipUtf8Bounded(gz, maxBytes = 256))
    }

    @Test
    fun rpcDispatcherHandlesOnFeatureChangedWithoutError() = runTest {
        val dispatcher = LxSyncRpcDispatcher(FakeSyncRpcHandler())
        val resp = syncProtocolJson.parseToJsonElement(
            dispatcher.dispatch(LxSyncProtocol.buildRequest("fc1", "onFeatureChanged", listOf(buildJsonObject { put("list", true) })))!!,
        ).jsonObject
        assertTrue(resp["error"] is JsonNull)
    }

    @Test
    fun parseFlexibleMusicInfoParsesV1TypesMapAndLocalTrack() {
        val v1Track = parseFlexibleMusicInfo(syncProtocolJson.parseToJsonElement("""
            {"source":"wy","songmid":"123","name":"Song","types":[{"type":"128k","size":"3M"},{"type":"flac32bit","size":"40M"}],"_types":{"128k":{"size":"3M"},"flac32bit":{"size":"40M","hash":"h24"},"flac":{"size":"25M","hash":"h16"}}}
        """.trimIndent()).jsonObject)!!
        assertEquals(listOf("128k", "flac24bit", "flac"), v1Track.meta.qualitys.map { it.type })
        assertEquals("h24", v1Track.meta.qualityMap["flac24bit"]?.get("hash"))
        assertEquals("h16", v1Track.meta.qualityMap["flac"]?.get("hash"))

        val localTrack = parseFlexibleMusicInfo(syncProtocolJson.parseToJsonElement("""
            {"source":"local","songmid":"local_1","name":"Local","filePath":"/music/a.flac","ext":"flac"}
        """.trimIndent()).jsonObject)!!
        assertEquals("/music/a.flac", localTrack.meta.filePath)
        assertEquals("flac", localTrack.meta.ext)
    }

    @Test
    fun backupParserUnwrapsDoubleEncodedJsonStripsBomAndSkipsTempPlaylist() {
        val inner = """{"type":"playList","data":[{"id":"default","name":"试听列表","list":[]},{"id":"temp","name":"临时","list":[]}]}"""
        val doubleEncoded = "\uFEFF" + syncProtocolJson.encodeToString(JsonPrimitive(inner))
        val parsed = parseBackupJson(doubleEncoded)
        assertEquals("playList", parsed.type)
        assertEquals(listOf(PlaylistIds.DEFAULT), parsed.playlists.map { it.id })
    }

    private fun sampleTrackJson(id: String, name: String): JsonObject = buildJsonObject {
        put("id", id)
        put("name", name)
        put("singer", "歌手")
        put("source", "wy")
        put("meta", buildJsonObject { put("songId", id.substringAfter('_')) })
    }

    private class FakeSyncRpcHandler : LxSyncRpcHandler {
        var defaultList = mutableListOf<MusicInfo>()
        var loveList = mutableListOf<MusicInfo>()
        val userLists = LinkedHashMap<String, MutableList<MusicInfo>>()
        var dislikeRules: String = ""
        var listFinished = false
        var dislikeFinished = false
        var allFinished = false

        override suspend fun finished() {
            allFinished = true
        }

        override suspend fun listSyncGetListData(): JsonObject = buildJsonObject {
            put("defaultList", encodeTracks(defaultList))
            put("loveList", encodeTracks(loveList))
            put("userList", buildJsonArray {
                userLists.forEach { (id, list) ->
                    add(buildJsonObject {
                        put("id", id)
                        put("name", id)
                        put("list", encodeTracks(list))
                    })
                }
            })
        }

        override suspend fun listSyncSetListData(data: JsonObject) {
            defaultList = parseTracks(data["defaultList"] as? JsonArray).toMutableList()
            loveList = parseTracks(data["loveList"] as? JsonArray).toMutableList()
            userLists.clear()
            (data["userList"] as? JsonArray)?.forEach { el ->
                val obj = el as? JsonObject ?: return@forEach
                val id = obj["id"].asTextOrNull() ?: return@forEach
                userLists[id] = parseTracks(obj["list"] as? JsonArray).toMutableList()
            }
        }

        override suspend fun listSyncFinished() {
            listFinished = true
        }

        override suspend fun onListSyncAction(action: JsonObject) {
            when (action["action"].asTextOrNull()) {
                "list_data_overwrite" -> (action["data"] as? JsonObject)?.let { listSyncSetListData(it) }
                "list_create" -> {
                    val infos = (action["data"] as? JsonObject)?.get("listInfos") as? JsonArray
                    infos?.forEach { el ->
                        val id = (el as? JsonObject)?.get("id").asTextOrNull() ?: return@forEach
                        userLists.putIfAbsent(id, mutableListOf())
                    }
                }
                "list_music_add" -> {
                    val data = action["data"]!!.jsonObject
                    val id = data["id"].asTextOrNull()!!
                    val tracks = parseTracks(data["musicInfos"] as? JsonArray)
                    val target = targetList(id)
                    if (data["addMusicLocationType"].asTextOrNull() == "top") target.addAll(0, tracks) else target.addAll(tracks)
                }
                "list_music_remove" -> {
                    val data = action["data"]!!.jsonObject
                    val id = data["listId"].asTextOrNull()!!
                    val ids = data["ids"]!!.jsonArray.mapNotNull { it.asTextOrNull() }.toSet()
                    targetList(id).removeAll { it.id in ids }
                }
                "list_music_clear" -> {
                    action["data"]!!.jsonArray.mapNotNull { it.asTextOrNull() }.forEach { targetList(it).clear() }
                }
            }
        }

        override suspend fun dislikeSyncGetListData(): String = dislikeRules

        override suspend fun dislikeSyncSetListData(rules: String) {
            dislikeRules = rules.trim()
        }

        override suspend fun dislikeSyncFinished() {
            dislikeFinished = true
        }

        override suspend fun onDislikeSyncAction(action: JsonObject) {
            when (action["action"].asTextOrNull()) {
                "dislike_data_overwrite" -> dislikeRules = action["data"].asTextOrNull().orEmpty().trim()
                "dislike_music_add" -> {
                    val added = (action["data"] as? JsonArray).orEmpty().mapNotNull { el ->
                        val obj = el as? JsonObject ?: return@mapNotNull null
                        "${obj["name"].asTextOrNull().orEmpty()}@${obj["singer"].asTextOrNull().orEmpty()}"
                    }
                    dislikeRules = (dislikeRules.lines().filter { it.isNotBlank() } + added).distinct().joinToString("\n")
                }
                "dislike_music_clear" -> dislikeRules = ""
            }
        }

        private fun targetList(id: String): MutableList<MusicInfo> = when (id) {
            PlaylistIds.DEFAULT -> defaultList
            PlaylistIds.LOVE -> loveList
            else -> userLists.getOrPut(id) { mutableListOf() }
        }

        private fun parseTracks(arr: JsonArray?): List<MusicInfo> = parseTracksArray(arr, syncProtocolJson)

        private fun encodeTracks(tracks: List<MusicInfo>): JsonArray = encodeTracksArray(tracks, syncProtocolJson)
    }
}
