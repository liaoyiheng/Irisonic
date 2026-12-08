package cn.toside.music.liquid

import android.app.Application
import androidx.test.core.app.ApplicationProvider
import cn.toside.music.liquid.data.db.AppDatabase
import cn.toside.music.liquid.data.db.DownloadEntity
import cn.toside.music.liquid.data.model.DownloadRecord
import cn.toside.music.liquid.data.model.DownloadStatus
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.engine.DownloadStorage
import java.io.File
import java.net.URI
import java.nio.file.Files
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.experimental.runners.Enclosed
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.SQLiteMode

@RunWith(Enclosed::class)
class DownloadStorageAndMigrationTest {
    class StorageAndProgress {
        @Test
        fun `file names drop separators, control characters and unsafe path edges`() {
            assertEquals("song a b", DownloadStorage.sanitizeFileName("../song\\a\u0000:b? \"<>|*\u0003."))
            assertEquals("song", DownloadStorage.sanitizeFileName("../../song"))
        }

        @Test
        fun `file names stay within the limit and unusable names use a fallback`() {
            assertEquals("a".repeat(100), DownloadStorage.sanitizeFileName("a".repeat(120)))
            assertEquals("track", DownloadStorage.sanitizeFileName(" . \t . "))
            assertEquals("unknown", DownloadStorage.sanitizeFileName(" ", "unknown"))
        }

        @Test
        fun `recognized response types take precedence over URL and quality guesses`() {
            assertEquals("flac" to "audio/flac", DownloadStorage.resolveExtensionAndMime("audio/flac", "https://host/a.mp3", "320k"))
            assertEquals("mp3" to "audio/mpeg", DownloadStorage.resolveExtensionAndMime("Audio/MPEG; charset=UTF-8", "https://host/a", "flac"))
        }

        @Test
        fun `generic response types fall back to URL path then audio quality`() {
            assertEquals("m4a" to "audio/mp4", DownloadStorage.resolveExtensionAndMime("application/octet-stream", "https://host/a.m4a?sign=1", "320k"))
            assertEquals("flac" to "audio/flac", DownloadStorage.resolveExtensionAndMime(null, "https://host/a", "flac24bit"))
            assertEquals("mp3" to "audio/mpeg", DownloadStorage.resolveExtensionAndMime(null, "https://host/a?name=.flac", "320k"))
        }

        @Test
        fun `playable URIs preserve provider and file URIs and encode raw paths`() {
            val contentUri = "content://provider/audio%2F42"
            val fileUri = "file:///music/track%20%2342.mp3"
            assertEquals(contentUri, DownloadStorage.toPlayableUri(contentUri))
            assertEquals(fileUri, DownloadStorage.toPlayableUri(fileUri))
            val raw = File("Music", "track #42.mp3").absoluteFile
            val encoded = DownloadStorage.toPlayableUri(raw.path)
            assertTrue("%20%2342.mp3" in encoded)
            assertEquals(raw, File(URI(encoded)))
        }

        @Test
        fun `byte sizes switch units at powers of 1024`() {
            assertEquals("0 B", DownloadStorage.formatByteSize(0))
            assertEquals("0 B", DownloadStorage.formatByteSize(-1))
            assertEquals("1023 B", DownloadStorage.formatByteSize(1023))
            assertEquals("1 KB", DownloadStorage.formatByteSize(1024))
            assertEquals("842 KB", DownloadStorage.formatByteSize(842L * 1024))
            assertEquals("31.4 MB", DownloadStorage.formatByteSize(32_925_286))
            assertEquals("1.02 GB", DownloadStorage.formatByteSize(1_095_216_660))
        }

        @Test
        fun `progress handles unknown totals and clamps byte counts to a ratio`() {
            val track = MusicInfo(id = "wy_1", name = "示例")
            val downloading = DownloadRecord(track.id, track, "flac", "无损", DownloadStatus.DOWNLOADING)
            assertEquals(0f, downloading.progress, 0f)
            assertEquals(0f, downloading.copy(downloadedBytes = -5, totalBytes = 10).progress, 0f)
            assertEquals(0.25f, downloading.copy(downloadedBytes = 5, totalBytes = 20).progress, 0f)
            assertEquals(1f, downloading.copy(downloadedBytes = 30, totalBytes = 20).progress, 0f)
            assertEquals(1f, downloading.copy(status = DownloadStatus.COMPLETED).progress, 0f)
        }

        @Test
        fun `cleanupStalePartFiles deletes stale audio part files and returns count`() {
            val dir = Files.createTempDirectory("lx-download-cleanup-").toFile()
            try {
                val part1 = File(dir, "audio-111.part").apply { writeText("partial-1") }
                val part2 = File(dir, "AUDIO-222.PART").apply { writeText("partial-2") }

                val removed = DownloadStorage.cleanupStalePartFiles(dir)

                assertEquals(2, removed)
                assertFalse(part1.exists())
                assertFalse(part2.exists())
            } finally {
                dir.deleteRecursively()
            }
        }

        @Test
        fun `cleanupStalePartFiles preserves active part files passed in activeFiles`() {
            val dir = Files.createTempDirectory("lx-download-active-").toFile()
            try {
                val stale = File(dir, "audio-stale.part").apply { writeText("stale") }
                val active = File(dir, "audio-active.part").apply { writeText("active") }
                val unnormalizedActive = File(dir, "./audio-active.part")

                val removed = DownloadStorage.cleanupStalePartFiles(dir, setOf(unnormalizedActive))

                assertEquals(1, removed)
                assertFalse(stale.exists())
                assertTrue(active.exists())
            } finally {
                dir.deleteRecursively()
            }
        }

        @Test
        fun `cleanupStalePartFiles preserves completed audio, unrelated parts and subdirectories`() {
            val dir = Files.createTempDirectory("lx-download-keep-").toFile()
            try {
                val stale = File(dir, "audio-temp.part").apply { writeText("temp") }
                val flac = File(dir, "Artist - Song.flac").apply { writeText("flac") }
                val mp3 = File(dir, "Artist - Track.mp3").apply { writeText("mp3") }
                val otherPart = File(dir, "other.part").apply { writeText("other") }
                val subDir = File(dir, "audio-dir.part").apply { mkdirs() }
                val nestedPart = File(subDir, "audio-nested.part").apply { writeText("nested") }

                val removed = DownloadStorage.cleanupStalePartFiles(dir)

                assertEquals(1, removed)
                assertFalse(stale.exists())
                assertTrue(flac.exists())
                assertTrue(mp3.exists())
                assertTrue(otherPart.exists())
                assertTrue(subDir.isDirectory)
                assertTrue(nestedPart.exists())
            } finally {
                dir.deleteRecursively()
            }
        }

        @Test
        fun `cleanupStalePartFiles returns zero for non-existent directory`() {
            val parent = Files.createTempDirectory("lx-download-missing-").toFile()
            try {
                val missing = File(parent, "nonexistent")
                assertEquals(0, DownloadStorage.cleanupStalePartFiles(missing))
            } finally {
                parent.deleteRecursively()
            }
        }
    }

    @RunWith(RobolectricTestRunner::class)
    @Config(sdk = [34], application = Application::class)
    @SQLiteMode(SQLiteMode.Mode.NATIVE)
    class Migration {
        @Test
        fun `Room upgrades v1 in place and can read and write download rows`() = runBlocking {
            val context = ApplicationProvider.getApplicationContext<Application>()
            context.openOrCreateDatabase("lx_liquid.db", 0, null).use { v1 ->
                v1Schema.forEach { v1.execSQL(it) }
                v1.execSQL("INSERT INTO playlists (id, name, isBuiltIn, position, updatedAt) VALUES ('old', '保留歌单', 0, 0, 10)")
                v1.execSQL("INSERT INTO playlist_tracks VALUES ('old', 'wy_1', '{}', 1, 10)")
                v1.execSQL("INSERT INTO user_api_scripts VALUES ('script', '保留音源', '', '', '', '', 'module.exports = {}', 1, 10)")
                v1.version = 1
            }

            val db = AppDatabase.build(context)
            try {
                assertEquals("保留歌单", db.playlistDao().getPlaylist("old")?.name)
                assertEquals(listOf("wy_1"), db.playlistDao().getTrackIds("old"))
                assertTrue(db.userApiDao().getScript("script")?.enabled == true)
                assertEquals(2, db.openHelper.readableDatabase.version)
                db.openHelper.readableDatabase.query("PRAGMA index_list('downloads')").use { indexes ->
                    val names = buildSet {
                        val indexName = indexes.getColumnIndexOrThrow("name")
                        while (indexes.moveToNext()) add(indexes.getString(indexName))
                    }
                    assertTrue("index_downloads_status" in names)
                    assertTrue("index_downloads_updatedAt" in names)
                }
                val record = DownloadEntity(
                    trackId = "wy_1", source = "wy", name = "示例", singer = "歌手", albumName = "专辑",
                    musicJson = "{}", qualityKey = "flac", qualityBadge = "无损", status = "QUEUED",
                )
                db.downloadDao().upsert(record)
                assertEquals(record, db.downloadDao().getByTrackId(record.trackId))
                assertFalse(db.downloadDao().getByStatuses(listOf("QUEUED")).isEmpty())
            } finally {
                db.close()
            }
        }

        private val v1Schema = listOf(
            """CREATE TABLE playlists (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL, isBuiltIn INTEGER NOT NULL,
                source TEXT, sourceListId TEXT, coverUrl TEXT, position INTEGER NOT NULL, updatedAt INTEGER NOT NULL)""",
            """CREATE TABLE playlist_tracks (playlistId TEXT NOT NULL, trackId TEXT NOT NULL, musicJson TEXT NOT NULL,
                sortOrder INTEGER NOT NULL, addedAt INTEGER NOT NULL, PRIMARY KEY(playlistId, trackId))""",
            "CREATE INDEX index_playlist_tracks_playlistId ON playlist_tracks (playlistId)",
            "CREATE INDEX index_playlist_tracks_sortOrder ON playlist_tracks (sortOrder)",
            """CREATE TABLE user_api_scripts (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL, description TEXT NOT NULL,
                version TEXT NOT NULL, author TEXT NOT NULL, homepage TEXT NOT NULL, script TEXT NOT NULL,
                enabled INTEGER NOT NULL, createdAt INTEGER NOT NULL)""",
            "CREATE TABLE search_history (keyword TEXT NOT NULL PRIMARY KEY, updatedAt INTEGER NOT NULL)",
            "CREATE TABLE dislike_rules (rule TEXT NOT NULL PRIMARY KEY, createdAt INTEGER NOT NULL)",
            "CREATE TABLE kv_cache (cacheKey TEXT NOT NULL PRIMARY KEY, value TEXT NOT NULL, expiresAt INTEGER NOT NULL)",
            "CREATE INDEX index_kv_cache_expiresAt ON kv_cache (expiresAt)",
        )
    }
}
