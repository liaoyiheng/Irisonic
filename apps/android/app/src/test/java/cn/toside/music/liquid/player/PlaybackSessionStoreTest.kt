package cn.toside.music.liquid.player

import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.MusicMeta
import cn.toside.music.liquid.data.model.PlayMode
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

class PlaybackSessionStoreTest {
    @get:Rule val folder = TemporaryFolder()

    private val file get() = File(folder.root, "playback-session.json")
    private fun store() = PlaybackSessionStore(file)

    @Test
    fun `a new store restores all saved session fields`() = runBlocking {
        val songs = listOf(
            MusicInfo("1", "第一首", source = "kw"),
            MusicInfo("2", "第二首", singer = "歌手", interval = "4:02", meta = MusicMeta(albumName = "专辑")),
        )
        val original = PlaybackSession(
            queue = songs, queueIndex = 1, queueSourceName = "每日推荐", currentTrackId = "2",
            positionMs = 57_250L, durationMs = 242_000L, playMode = PlayMode.SHUFFLE, savedAt = 123456789L,
        )
        store().save(original)
        assertEquals(original, store().load())

        val updated = original.copy(positionMs = 58_000L)
        store().save(updated)
        assertEquals(updated, store().load())
    }

    @Test
    fun `missing and corrupt files restore no session`() = runBlocking {
        assertNull(store().load())
        file.writeText("{invalid json")
        assertNull(store().load())
    }

    @Test
    fun `oversized queue is windowed around the current track`() = runBlocking {
        val queue = List(3_500) { MusicInfo("$it", "Track $it") }
        store().save(PlaybackSession(queue = queue, queueIndex = 1_600, currentTrackId = "1600"))
        val restored = checkNotNull(store().load())
        assertEquals(2_000, restored.queue.size)
        assertEquals("600", restored.queue.first().id)
        assertEquals("2599", restored.queue.last().id)
        assertEquals(1_000, restored.queueIndex)
        assertEquals("1600", restored.queue[restored.queueIndex].id)
    }

    @Test
    fun `restore uses a matching track ID or clamps the saved index`() = runBlocking {
        val cases = listOf(Triple(99, "b", 1), Triple(99, "missing", 2), Triple(-7, null, 0))
        for ((index, id, expected) in cases) {
            file.writeText(
                """{"version":1,"queue":[{"id":"a","name":"A"},{"id":"b","name":"B"},{"id":"c","name":"C"}],"queueIndex":$index,"currentTrackId":${id?.let { "\"$it\"" } ?: "null"},"positionMs":35000}""",
            )
            val restored = checkNotNull(store().load())
            assertEquals(expected, restored.queueIndex)
            assertEquals(if (id == "b") 35_000L else 0L, restored.positionMs)
        }
    }

    @Test
    fun `empty queue clears the stored session`() = runBlocking {
        store().save(PlaybackSession(queue = listOf(MusicInfo("a", "A")), queueIndex = 0))
        store().save(PlaybackSession())
        assertNull(store().load())
    }
}
