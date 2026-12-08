package cn.toside.music.liquid.player

import android.os.SystemClock
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.MusicSources
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

internal class PlaybackSessionCoordinator(
    private val scope: CoroutineScope,
    private val store: PlaybackSessionStore,
    private val state: MutableStateFlow<PlayerUiState>,
) {
    private val writes = Channel<PlaybackSession>(Channel.CONFLATED)
    private var debouncedWrite: Job? = null
    private var lastSaveMs = SystemClock.elapsedRealtime()
    private var restoredTrack: MusicInfo? = null
    var pendingResumeMs: Long = 0L
        private set
    var usesSettingsPlayMode = true
        private set

    init {
        scope.launch { for (snapshot in writes) store.save(snapshot) }
        scope.launch {
            state.distinctUntilChanged { previous, next ->
                previous.queue == next.queue && previous.queueIndex == next.queueIndex &&
                    previous.queueSourceName == next.queueSourceName && previous.playMode == next.playMode
            }.drop(1).collect { scheduleWrite() }
        }
    }

    suspend fun restore(canRestore: () -> Boolean) {
        val saved = store.load() ?: return
        if (!canRestore()) return
        val track = saved.queue[saved.queueIndex]
        restoredTrack = track
        state.update {
            it.copy(
                queue = saved.queue,
                queueIndex = saved.queueIndex,
                queueSourceName = saved.queueSourceName,
                currentTrack = track,
                resolvedCoverUrl = track.picUrl,
                activeSourceBadge = MusicSources.displayName(track.source),
                positionMs = saved.positionMs,
                durationMs = saved.durationMs.takeIf { duration -> duration > 0L } ?: parseIntervalToMs(track.interval),
                playMode = if (usesSettingsPlayMode) saved.playMode else it.playMode,
            )
        }
        usesSettingsPlayMode = false
    }

    fun useExplicitPlayMode() {
        usesSettingsPlayMode = false
    }

    fun selectTrack(track: MusicInfo, resumeRestored: Boolean): Long {
        if (resumeRestored && track === restoredTrack) return state.value.positionMs
        restoredTrack = null
        return 0L
    }

    fun prepareResume(positionMs: Long) {
        pendingResumeMs = positionMs
        if (positionMs == 0L) restoredTrack = null
    }

    fun finishResume(durationMs: Long): Long? {
        val position = pendingResumeMs.takeIf { it > 0L } ?: return null
        pendingResumeMs = 0L
        restoredTrack = null
        return if (durationMs > 0L && position >= durationMs - RESUME_END_GUARD_MS) 0L else position
    }

    fun cancelPreparation() {
        pendingResumeMs = 0L
    }

    fun saveIfDue() {
        if (SystemClock.elapsedRealtime() - lastSaveMs >= PROGRESS_SAVE_MS) saveNow()
    }

    fun saveNow(positionMs: Long = state.value.positionMs, clear: Boolean = false) {
        debouncedWrite?.cancel()
        val snapshot = state.value
        if (snapshot.queue.isEmpty() && !clear) return
        lastSaveMs = SystemClock.elapsedRealtime()
        writes.trySend(
            PlaybackSession(
                queue = snapshot.queue,
                queueIndex = snapshot.queueIndex,
                queueSourceName = snapshot.queueSourceName,
                currentTrackId = snapshot.currentTrack?.id,
                positionMs = positionMs,
                durationMs = snapshot.durationMs,
                playMode = snapshot.playMode,
                savedAt = System.currentTimeMillis(),
            ),
        )
    }

    private fun scheduleWrite() {
        debouncedWrite?.cancel()
        debouncedWrite = scope.launch {
            delay(STRUCTURE_SAVE_DELAY_MS)
            saveNow()
        }
    }

    private companion object {
        const val STRUCTURE_SAVE_DELAY_MS = 500L
        const val PROGRESS_SAVE_MS = 5_000L
        const val RESUME_END_GUARD_MS = 3_000L
    }
}
