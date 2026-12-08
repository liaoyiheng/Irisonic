package cn.toside.music.liquid.player.dsp

import android.util.AtomicFile
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File
import java.io.IOException

/** Playback-only cache. All file access and analysis happen on IO, one request at a time. */
internal class LocalLoudnessCache(cacheFile: File) {
    private val storage = AtomicFile(cacheFile)

    suspend fun measure(file: File): ReplayGainSelection? = withContext(Dispatchers.IO) {
        mutex.withLock {
            val identity = LocalLoudnessFileIdentity.read(file) ?: return@withLock null
            val entries = readEntries()
            val cached = entries[identity]
            val result = cached ?: withTimeoutOrNull(ANALYSIS_TIMEOUT_MS) {
                analyzeLocalLoudness(File(identity.path))
            } ?: return@withLock null
            coroutineContext.ensureActive()
            // Re-resolve the original path as well: it may have been replaced during IO.
            if (LocalLoudnessFileIdentity.read(file) != identity || !result.isUsable()) return@withLock null
            if (cached == null) {
                entries.keys.removeAll { it.path == identity.path }
                entries[identity] = result
                if (entries.size > MAX_ENTRIES) entries.remove(entries.keys.first())
                writeEntries(entries)
            }
            ReplayGainSelection(ReplayGainMode.Track, TARGET_LUFS - result.integratedLufs, result.samplePeak)
        }
    }

    private fun readEntries(): LinkedHashMap<LocalLoudnessFileIdentity, IntegratedLoudnessMeter.Result> = try {
        DataInputStream(storage.openRead().buffered()).use { input ->
            val version = input.readInt()
            val count = input.readInt()
            if (version != ANALYSIS_VERSION || count !in 0..MAX_ENTRIES) return@use linkedMapOf()
            val entries = linkedMapOf<LocalLoudnessFileIdentity, IntegratedLoudnessMeter.Result>()
            repeat(count) {
                val identity = LocalLoudnessFileIdentity(input.readUTF(), input.readLong(), input.readLong())
                val result = IntegratedLoudnessMeter.Result(input.readDouble(), input.readDouble())
                if (result.isUsable()) entries[identity] = result
            }
            entries
        }
    } catch (_: IOException) {
        linkedMapOf() // A missing or unreadable cache is a cache miss.
    }

    private fun writeEntries(entries: Map<LocalLoudnessFileIdentity, IntegratedLoudnessMeter.Result>) {
        val stream = try {
            storage.startWrite()
        } catch (_: IOException) {
            return // A measurement is still usable when it cannot be persisted.
        }
        try {
            val output = DataOutputStream(stream.buffered())
            output.writeInt(ANALYSIS_VERSION)
            output.writeInt(entries.size)
            for ((identity, result) in entries) {
                output.writeUTF(identity.path)
                output.writeLong(identity.length)
                output.writeLong(identity.modifiedAt)
                output.writeDouble(result.integratedLufs)
                output.writeDouble(result.samplePeak)
            }
            output.flush()
            storage.finishWrite(stream)
        } catch (_: IOException) {
            storage.failWrite(stream)
        }
    }

    private fun IntegratedLoudnessMeter.Result.isUsable(): Boolean =
        integratedLufs.isFinite() && samplePeak.isFinite() && samplePeak > 0.0

    private companion object {
        // Also serialize across service recreation while a cancelled write winds down.
        val mutex = Mutex()
        const val ANALYSIS_TIMEOUT_MS = 120_000L
        // Bump when the decoder/meter or cache format changes; identity is scoped by this header.
        const val ANALYSIS_VERSION = 1
        const val MAX_ENTRIES = 256 // Evict oldest insertions, not least-recent reads.
        const val TARGET_LUFS = -18.0
    }
}

/** File metadata, not a content hash: same-path rewrites preserving length/mtime are not detected. */
internal data class LocalLoudnessFileIdentity(val path: String, val length: Long, val modifiedAt: Long) {
    companion object {
        fun read(file: File): LocalLoudnessFileIdentity? = try {
            val canonical = file.canonicalFile
            if (!canonical.isFile) null else {
                val length = canonical.length()
                val modifiedAt = canonical.lastModified()
                if (length > 0 && modifiedAt > 0) LocalLoudnessFileIdentity(canonical.path, length, modifiedAt) else null
            }
        } catch (_: IOException) {
            null
        } catch (_: SecurityException) {
            null
        }
    }
}
