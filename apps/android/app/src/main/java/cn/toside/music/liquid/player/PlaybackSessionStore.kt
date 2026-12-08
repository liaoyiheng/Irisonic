package cn.toside.music.liquid.player

import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.PlayMode
import cn.toside.music.liquid.engine.AppLogger
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import okio.FileSystem
import okio.Path.Companion.toOkioPath
import java.io.File
import java.io.IOException

private const val SESSION_VERSION = 1
private const val MAX_SAVED_TRACKS = 2_000

@Serializable
internal data class PlaybackSession(
    val version: Int = SESSION_VERSION,
    val queue: List<MusicInfo> = emptyList(),
    val queueIndex: Int = -1,
    val queueSourceName: String = "播放队列",
    val currentTrackId: String? = null,
    val positionMs: Long = 0L,
    val durationMs: Long = 0L,
    val playMode: PlayMode = PlayMode.ORDER,
    val savedAt: Long = 0L,
) {
    fun normalized(): PlaybackSession {
        if (queue.isEmpty()) return copy(queueIndex = -1, currentTrackId = null, positionMs = 0L, durationMs = 0L)
        val matchingIndex = when {
            currentTrackId == null -> -1
            queue.getOrNull(queueIndex)?.id == currentTrackId -> queueIndex
            else -> queue.indexOfFirst { it.id == currentTrackId }
        }
        val index = if (matchingIndex >= 0) matchingIndex else queueIndex.coerceIn(0, queue.lastIndex)
        val windowSize = minOf(queue.size, MAX_SAVED_TRACKS)
        val start = (index - windowSize / 2).coerceIn(0, queue.size - windowSize)
        return copy(
            queue = queue.subList(start, start + windowSize),
            queueIndex = index - start,
            currentTrackId = queue[index].id,
            positionMs = if (matchingIndex >= 0) positionMs.coerceAtLeast(0L) else 0L,
            durationMs = if (matchingIndex >= 0) durationMs.coerceAtLeast(0L) else 0L,
        )
    }
}

internal class PlaybackSessionStore(private val file: File) {
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }

    suspend fun load(): PlaybackSession? = withContext(Dispatchers.IO) {
        try {
            val session = json.decodeFromString<PlaybackSession>(file.readText())
            require(session.version == SESSION_VERSION) { "Unsupported session version ${session.version}" }
            session.normalized().takeIf { it.queue.isNotEmpty() }
        } catch (error: IOException) {
            AppLogger.warn(TAG, "Playback session unavailable: ${error.javaClass.simpleName}")
            null
        } catch (error: IllegalArgumentException) {
            AppLogger.warn(TAG, "Playback session ignored: ${error.javaClass.simpleName}")
            null
        }
    }

    suspend fun save(session: PlaybackSession) = withContext(Dispatchers.IO) {
        try {
            if (session.queue.isEmpty()) {
                FileSystem.SYSTEM.delete(file.toOkioPath())
            } else {
                writeAtomically(session.normalized())
            }
        } catch (error: IOException) {
            AppLogger.warn(TAG, "Playback session could not be saved: ${error.javaClass.simpleName}")
        }
    }

    private fun writeAtomically(session: PlaybackSession) {
        val tempFile = File.createTempFile("playback-session-", ".tmp", file.parentFile)
        try {
            val content = json.encodeToString(session).toByteArray(Charsets.UTF_8)
            tempFile.outputStream().use { stream ->
                stream.write(content)
                stream.fd.sync()
            }
            FileSystem.SYSTEM.atomicMove(tempFile.toOkioPath(), file.toOkioPath())
        } finally {
            FileSystem.SYSTEM.delete(tempFile.toOkioPath())
        }
    }

    private companion object {
        const val TAG = "PlaybackSession"
    }
}
