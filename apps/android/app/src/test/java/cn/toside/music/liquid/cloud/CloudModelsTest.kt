package cn.toside.music.liquid.cloud

import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.MusicMeta
import cn.toside.music.liquid.data.model.QualityItem
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CloudModelsTest {

    @Test
    fun `Android MusicInfo roundtrips losslessly through canonical cloud track JSON`() {
        val original = MusicInfo(
            id = "tx_001abc",
            name = "夜曲",
            singer = "周杰伦",
            source = "tx",
            interval = "03:46",
            meta = MusicMeta(
                songId = "001abc",
                albumName = "十一月的萧邦",
                picUrl = "https://y.gtimg.cn/music/photo_new/T002R500x500M000albummid.jpg",
                qualitys = listOf(
                    QualityItem(type = "128k", size = "3.4MB"),
                    QualityItem(type = "flac", size = "26.8MB", hash = "FLAC_HASH_99"),
                ),
                qualityMap = mapOf(
                    "128k" to mapOf("size" to "3.4MB"),
                    "flac" to mapOf("size" to "26.8MB", "hash" to "FLAC_HASH_99"),
                ),
                albumId = "alb_100",
                hash = "MAIN_HASH",
                strMediaMid = "MEDIA_MID_77",
                albumMid = "albummid",
                copyrightId = "CP_42",
                lrcUrl = "https://example.com/1.lrc",
                mrcUrl = "https://example.com/1.mrc",
                trcUrl = "https://example.com/1.trc",
            ),
        )

        val canonical = original.toCloudTrackJson()
        assertEquals("tx_001abc", canonical["id"]?.jsonPrimitive?.content)
        assertEquals("tx", canonical["source"]?.jsonPrimitive?.content)
        assertEquals("001abc", canonical["songId"]?.jsonPrimitive?.content)
        assertEquals(226_000L, canonical["durationMs"]?.jsonPrimitive?.long)
        assertEquals("03:46", canonical["interval"]?.jsonPrimitive?.content)
        assertEquals(2, canonical["qualitys"]?.jsonArray?.size)

        val restored = cloudTrackJsonToMusicInfo(canonical)
        assertEquals(original, restored)
    }

    @Test
    fun `Qt-originated flat track JSON decodes cleanly and derives interval from durationMs`() {
        val qtJson = cloudJson.parseToJsonElement(
            """
            {
              "id": "kg_98765",
              "source": "kg",
              "songId": "98765",
              "name": "晴天",
              "singer": "周杰伦",
              "albumName": "叶惠美",
              "albumId": "album_9",
              "interval": "",
              "durationMs": 269000,
              "picUrl": "https://img.example.com/cover.jpg",
              "hash": "KG_MAIN_HASH",
              "strMediaMid": "",
              "albumMid": "",
              "copyrightId": "",
              "lrcUrl": "",
              "mrcUrl": "",
              "trcUrl": "",
              "qualitys": [
                {"type": "320k", "size": "10.2MB", "hash": "KG_320_HASH"}
              ],
              "qualityMap": {
                "320k": {"size": "10.2MB", "hash": "KG_320_HASH"}
              }
            }
            """.trimIndent(),
        ).jsonObject

        val track = cloudTrackJsonToMusicInfo(qtJson)
        assertEquals("kg_98765", track.id)
        assertEquals("kg", track.source)
        assertEquals("98765", track.meta.songId)
        assertEquals("晴天", track.name)
        assertEquals("04:29", track.interval)
        assertEquals("KG_MAIN_HASH", track.meta.hash)
        assertNull(track.meta.strMediaMid)
        assertEquals("KG_320_HASH", track.meta.qualitys.single().hash)
        assertEquals("10.2MB", track.meta.qualityMap.getValue("320k")["size"])
    }

    @Test
    fun `interval and durationMs helpers parse mm-ss and hh-mm-ss accurately`() {
        assertEquals(0L, parseCloudIntervalToMs(null))
        assertEquals(0L, parseCloudIntervalToMs(""))
        assertEquals(0L, parseCloudIntervalToMs("bad"))
        assertEquals(255_000L, parseCloudIntervalToMs("04:15"))
        assertEquals(3_723_000L, parseCloudIntervalToMs("1:02:03"))

        assertEquals("", formatCloudDurationMs(0L))
        assertEquals("04:15", formatCloudDurationMs(255_000L))
        assertEquals("62:03", formatCloudDurationMs(3_723_000L))
        assertEquals(0L, parseCloudIntervalToMs("9223372036854775807:00"))
    }

    @Test
    fun `avatar URL resolution prefixes relative server paths and keeps absolute URLs`() {
        assertEquals(
            "https://irisonic.novelver.xyz/api/v1/avatars/u1.png",
            resolveCloudAvatarUrl("https://irisonic.novelver.xyz/", "/api/v1/avatars/u1.png"),
        )
        assertEquals(
            "https://cdn.example.com/a.png",
            resolveCloudAvatarUrl("https://irisonic.novelver.xyz", "https://cdn.example.com/a.png"),
        )
        assertNull(resolveCloudAvatarUrl("https://irisonic.novelver.xyz", "  "))
    }

    @Test
    fun `sent share previews use the inbox payload formats and preserve old receipts`() {
        val server = "https://example.com"
        val single = cloudJson.parseToJsonElement(
            """{"payload":{"id":"wy_1","name":"Song A","singer":"Artist A","picUrl":"https://example.com/cover"}}""",
        ).jsonObject
        val track = parseCloudSentShare(single, server).tracksPreview.single()
        assertEquals(parseCloudInboxShare(single, server).trackPreview, track)
        assertEquals("wy_1", track.id)
        assertEquals("Song A", track.name)
        assertEquals("Artist A", track.singer)
        assertEquals("https://example.com/cover", track.picUrl)

        val playlist = cloudJson.parseToJsonElement(
            """{"share_type":"playlist","payload_json":"{\"tracks\":[{\"songId\":\"1\"},{\"songId\":\"2\"}]}"}""",
        ).jsonObject
        assertEquals(listOf("wy_1", "wy_2"), parseCloudSentShare(playlist, server).tracksPreview.map { it.id })

        val legacy = cloudJson.parseToJsonElement(
            """{"title":"旧分享","message":"试听","recipients":[{"user":{"id":"u1"},"read_at":11,"reacted_at":12}]}""",
        ).jsonObject
        val sent = parseCloudSentShare(legacy, server)
        assertTrue(sent.tracksPreview.isEmpty())
        assertEquals("旧分享", sent.title)
        assertEquals("试听", sent.message)
        assertEquals(11L, sent.recipients.single().readAt)
        assertEquals(12L, sent.recipients.single().reactedAt)

        val incomplete = cloudJson.parseToJsonElement("""{"payload":{"track":{"name":"无曲目 ID"}}}""").jsonObject
        assertTrue(parseCloudSentShare(incomplete, server).tracksPreview.isEmpty())
    }

    @Test
    fun `server DTO parsers deserialize auth, sessions, sources, shares, handoff and WS events`() {
        val server = "https://irisonic.novelver.xyz"

        val authObj = cloudJson.parseToJsonElement(
            """
            {
              "access_token": "acc_1",
              "refresh_token": "ref_2",
              "expires_in": 3600,
              "user": {
                "id": "u1",
                "username": "alice",
                "nickname": "Alice",
                "avatar_url": "/api/v1/avatars/u1.png",
                "role": "member"
              }
            }
            """.trimIndent(),
        ).jsonObject
        val auth = parseCloudAuthResult(authObj, server)
        assertEquals("acc_1", auth.accessToken)
        assertEquals("ref_2", auth.refreshToken)
        assertEquals(3600L, auth.expiresIn)
        assertEquals("$server/api/v1/avatars/u1.png", auth.user.avatarUrl)

        val sessionObj = cloudJson.parseToJsonElement(
            """
            {
              "id": "sess_1",
              "device_id": "android-123",
              "device_name": "Pixel 9",
              "platform": "android",
              "is_current": true,
              "last_active_at": 1700000100000,
              "created_at": 1700000000000
            }
            """.trimIndent(),
        ).jsonObject
        val session = parseCloudSession(sessionObj)
        assertTrue(session.isCurrent)
        assertEquals("Pixel 9", session.deviceName)

        val inboxObj = cloudJson.parseToJsonElement(
            """
            {
              "delivery_id": "del_1",
              "share_id": "sh_1",
              "share_type": "playlist",
              "title": "晚安歌单",
              "message": "听听看",
              "playlist_mode": "snapshot",
              "target_type": "group",
              "group_id": "g1",
              "group_name": "好友组",
              "sender": {"id": "u2", "username": "bob", "nickname": "Bob", "avatar_url": "/api/v1/avatars/u2.png"},
              "payload": {
                "name": "晚安歌单",
                "tracks": [
                  {"id": "wy_1", "source": "wy", "songId": "1", "name": "Song A", "singer": "Artist A", "durationMs": 185000},
                  {"id": "wy_2", "source": "wy", "songId": "2", "name": "Song B", "singer": "Artist B", "interval": "04:00"}
                ]
              },
              "created_at": 1700000200000
            }
            """.trimIndent(),
        ).jsonObject
        val inbox = parseCloudInboxShare(inboxObj, server)
        assertEquals("del_1", inbox.deliveryId)
        assertEquals("好友组", inbox.groupName)
        assertEquals("$server/api/v1/avatars/u2.png", inbox.sender.avatarUrl)
        assertEquals(2, inbox.tracksPreview.size)
        assertEquals("03:05", inbox.trackPreview?.interval)
        assertEquals("Song B", inbox.tracksPreview[1].name)

        val handoffObj = cloudJson.parseToJsonElement(
            """
            {
              "state": {
                "device_id": "win-desktop-1",
                "device_name": "Windows Desktop",
                "platform": "windows",
                "track": {"id": "wy_99", "source": "wy", "songId": "99", "name": "稻香", "singer": "周杰伦", "durationMs": 223000},
                "position_ms": 64200,
                "duration_ms": 223000,
                "is_playing": true,
                "queue_preview": [
                  {"id": "wy_99", "source": "wy", "songId": "99", "name": "稻香", "singer": "周杰伦", "durationMs": 223000}
                ],
                "updated_at": 1700000500000
              }
            }
            """.trimIndent(),
        ).jsonObject
        val handoff = parseCloudHandoffState(handoffObj)
        assertNotNull(handoff)
        assertEquals("Windows Desktop", handoff!!.deviceName)
        assertEquals(64_200L, handoff.positionMs)
        assertEquals("03:43", handoff.track.interval)
        assertEquals(1, handoff.queuePreview.size)

        val emptyHandoff = parseCloudHandoffState(
            cloudJson.parseToJsonElement("""{"state": null}""").jsonObject,
        )
        assertNull(emptyHandoff)

        val wsEvent = parseCloudWsEvent("""{"event":"share_received","data":{"share_id":"sh_1"}}""")
        assertNotNull(wsEvent)
        assertEquals("share_received", wsEvent!!.event)
        assertEquals("sh_1", wsEvent.data.str("share_id"))
        assertNull(parseCloudWsEvent("""{"type":"pong"}"""))

        val syncObj = cloudJson.parseToJsonElement(
            """
            {
              "cursor": 42,
              "items": [
                {"entity_type": "favorite", "entity_id": "wy_1", "cursor": 41, "payload": {"id":"wy_1","name":"A"}, "version": 2, "deleted": false, "updated_at": 1700000001},
                {"entity_type": "favorite", "entity_id": "wy_2", "cursor": 42, "payload": null, "version": 3, "deleted": true, "deleted_at": 1700000002, "updated_at": 1700000002}
              ]
            }
            """.trimIndent(),
        ).jsonObject
        val syncRes = parseCloudSyncResponse(syncObj)
        assertEquals(42L, syncRes.cursor)
        assertEquals(2, syncRes.items.size)
        assertFalse(syncRes.items[0].deleted)
        assertTrue(syncRes.items[1].deleted)
    }
}
