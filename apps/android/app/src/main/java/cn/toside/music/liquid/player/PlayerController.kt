package cn.toside.music.liquid.player

import android.content.ComponentName
import android.content.Context
import android.os.SystemClock
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import cn.toside.music.liquid.data.MusicRepository
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.MusicSources
import cn.toside.music.liquid.data.model.PlayMode
import cn.toside.music.liquid.data.model.PlaylistIds
import cn.toside.music.liquid.data.model.SongTransitionMode
import cn.toside.music.liquid.engine.AppLogger
import cn.toside.music.liquid.engine.DesktopLyricManager
import cn.toside.music.liquid.engine.LyricParser
import cn.toside.music.liquid.engine.StatusBarLyricManager
import coil.ImageLoader
import java.io.File
import java.util.Collections
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.guava.await
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin
import kotlin.random.Random

private const val NEXT_TRACK_PRELOAD_LEAD_MS = 6_000L
private const val CROSSFADE_HANDOFF_MS = 350L
private const val PLAYING_PROGRESS_INTERVAL_MS = 120L
private const val IDLE_PROGRESS_INTERVAL_MS = 350L

class PlayerController(
    context: Context,
    private val repository: MusicRepository,
    imageLoader: ImageLoader,
    private val desktopLyricManager: DesktopLyricManager,
    private val statusBarLyricManager: StatusBarLyricManager,
) : PlaybackSessionDelegate {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val resolver = TrackUrlResolver(repository)
    private val metadataLoader = PlaybackMetadataLoader(context, repository, imageLoader)
    private val _state = MutableStateFlow(PlayerUiState())
    val state: StateFlow<PlayerUiState> = _state.asStateFlow()
    override val uiState: StateFlow<PlayerUiState> get() = state
    private val session = PlaybackSessionCoordinator(scope, PlaybackSessionStore(File(context.filesDir, "playback-session.json")), _state)
    private var mediaController: MediaController? = null
    private val sessionToken = SessionToken(context, ComponentName(context, LxPlaybackService::class.java))
    private val controllerFuture = MediaController.Builder(context, sessionToken).buildAsync()
    private val playGeneration = AtomicLong(0L)
    private var activeMediaGeneration = -1L
    private var activeMediaTrackId: String? = null
    private var currentAudioUrl: String? = null
    private var lastNotificationSubtitle: String? = null
    private var streamRefreshAttempts = 0
    private var consecutiveErrorCount = 0

    private var playJob: Job? = null
    private var playJobIsCrossfade = false
    private var playWhenResolved = true
    private var nextTrackJob: Job? = null
    private var nextPreload: Deferred<PreparedTrack>? = null
    private var fadeInJob: Job? = null
    private var crossfadeTriggeredTrackId: String? = null
    private var pendingFadeInMs = 0L
    private var metadataJob: Job? = null
    private var sleepTimerJob: Job? = null

    private data class PreparedTrack(val index: Int, val audio: ResolvedAudio?)

    init { PlaybackCommandBridge.delegate = this }

    private val controllerConnection = scope.async {
        try {
            controllerFuture.await().also { controller ->
                mediaController = controller
                attachPlayerListener(controller)
            }
        } catch (e: Exception) {
            currentCoroutineContext().ensureActive()
            AppLogger.error("Player", "连接 Media3 播放服务失败", e)
            null
        }
    }

    init {
        observeSettings()
        scope.launch { session.restore { playGeneration.get() == 0L } }
        startProgressTicker()
    }

    override fun hasQueue() = _state.value.queue.isNotEmpty()
    override fun isFavorite() = _state.value.isFavorite
    override fun playMode() = _state.value.playMode
    override fun skipNextFromSystem() = skipNext()
    override fun skipPreviousFromSystem() = skipPrevious()
    override fun toggleFavoriteFromSystem() = toggleCurrentFavorite()
    override fun cyclePlayModeFromSystem() = cyclePlayMode()

    internal fun savePlaybackSession() {
        val controller = mediaController?.takeIf(::ownsMedia)
        val position = if (session.pendingResumeMs > 0L) session.pendingResumeMs
            else controller?.currentPosition?.coerceAtLeast(0L) ?: _state.value.positionMs
        session.saveNow(position)
    }

    internal fun release() {
        statusBarLyricManager.clear()
        resetCrossfade()
        scope.cancel()
        if (PlaybackCommandBridge.delegate === this) PlaybackCommandBridge.delegate = null
        MediaController.releaseFuture(controllerFuture)
        mediaController = null
    }

    private fun isCurrent(gen: Long, trackId: String) =
        playGeneration.get() == gen && _state.value.currentTrack?.id == trackId

    private fun resolutionStatus(gen: Long): (String) -> Unit = { message ->
        _state.update { if (playGeneration.get() == gen) it.copy(statusMessage = message) else it }
    }

    private fun ownsMedia(controller: MediaController): Boolean {
        val st = _state.value
        val trackId = st.currentTrack?.id ?: return false
        if (st.isResolvingUrl || activeMediaTrackId != trackId) return false
        val item = controller.currentMediaItem ?: return false
        // The outgoing item still owns progress until a crossfade handoff commits.
        return item.mediaId == trackId &&
            item.mediaMetadata.extras?.getLong(MEDIA_GENERATION) == activeMediaGeneration
    }

    private fun attachPlayerListener(controller: MediaController) {
        controller.addListener(object : Player.Listener {
            override fun onIsPlayingChanged(isPlaying: Boolean) {
                if (!ownsMedia(controller) || isPlaying != controller.isPlaying) return
                _state.update { it.copy(isPlaying = isPlaying) }
                syncStatusBarLyric(controller, repository.settingsStore.settings.value.showLyricTranslation)
                if (isPlaying) startFadeIn(controller)
            }
            override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
                if (playWhenReady || controller.playWhenReady || !ownsMedia(controller)) return
                cancelAdvance()
                savePlaybackSession()
            }
            override fun onPositionDiscontinuity(oldPosition: Player.PositionInfo, newPosition: Player.PositionInfo, reason: Int) {
                if (reason == Player.DISCONTINUITY_REASON_SEEK && ownsMedia(controller)) cancelAdvance()
            }
            override fun onPlaybackStateChanged(playbackState: Int) {
                if (!ownsMedia(controller) || playbackState != controller.playbackState) return
                val ready = playbackState == Player.STATE_READY
                val ended = playbackState == Player.STATE_ENDED
                if (ready) consecutiveErrorCount = 0
                val duration = controller.duration.takeIf { ready && it > 0L }
                _state.update { it.copy(isBuffering = playbackState == Player.STATE_BUFFERING,
                    isPlaying = controller.isPlaying, durationMs = duration ?: it.durationMs) }
                if (ready) {
                    finishRestoredResume(controller, duration)
                    startFadeIn(controller)
                }
                if (playbackState == Player.STATE_IDLE) {
                    cancelAdvance()
                    savePlaybackSession()
                }
                if (ended && crossfadeTriggeredTrackId == null && nextTrackJob?.isActive != true) skipNext(autoTriggered = true)
            }
            override fun onPlayerError(error: PlaybackException) {
                if (ownsMedia(controller) && controller.playerError === error) handleStreamError(controller, error)
            }
        })
    }

    private fun handleStreamError(controller: MediaController, error: PlaybackException) {
        val track = _state.value.currentTrack ?: return
        cancelAdvance()
        clearPreload()
        val errorGen = playGeneration.get()
        val restoredPositionMs = session.pendingResumeMs
        val resumePositionMs = controller.currentPosition.coerceAtLeast(0L)
        if (restoredPositionMs == 0L) playWhenResolved = controller.playWhenReady
        val failure = "音频流播放失败 (${error.errorCodeName})"
        AppLogger.error("Player", failure, error)
        stopActiveMedia()
        playJob?.cancel()
        if (streamRefreshAttempts >= 1 || !track.meta.filePath.isNullOrBlank()) {
            finishStreamError(errorGen, failure)
            return
        }
        streamRefreshAttempts++
        _state.update { it.copy(isResolvingUrl = true, isBuffering = true, isPlaying = false, statusMessage = "正在刷新播放链接") }
        playJob = scope.launch {
            val audio = resolver.resolve(track, isRefresh = true, onStatus = resolutionStatus(errorGen))
            if (!isCurrent(errorGen, track.id)) return@launch
            if (audio == null) finishStreamError(errorGen, failure)
            else startMedia(controller, track, audio, errorGen, playWhenResolved, resumePositionMs, restoredPositionMs)
        }
    }

    private fun finishStreamError(errorGen: Long, failure: String) {
        val canSkip = ++consecutiveErrorCount <= 2 && _state.value.queue.size > 1 && _state.value.playMode != PlayMode.SINGLE_STOP
        _state.update {
            it.copy(isResolvingUrl = false, isBuffering = false, isPlaying = false,
                statusMessage = if (canSkip) "$failure，尝试切换下一首" else failure)
        }
        if (!canSkip) return
        nextTrackJob = scope.launch {
            delay(1_000L)
            if (playGeneration.get() == errorGen) skipNext(autoTriggered = true)
        }
    }

    private fun observeSettings() = scope.launch {
        repository.settingsStore.settings.collectLatest { s ->
            val modeChanged = session.usesSettingsPlayMode && s.playMode != _state.value.playMode
            if (s.transitionMode != SongTransitionMode.CROSSFADE || modeChanged) {
                resetCrossfade()
                clearPreload()
            }
            if (modeChanged) _state.update { it.copy(playMode = s.playMode) }
            desktopLyricManager.applyConfig(s.desktopLyric)
            if (!s.notificationShowLyric) updateNotificationLyric(null)
            statusBarLyricManager.applyEnabled(s.statusBarLyricEnabled)
            if (s.statusBarLyricEnabled) {
                mediaController?.takeIf(::ownsMedia)?.let { syncStatusBarLyric(it, s.showLyricTranslation) }
            }
        }
    }

    private fun syncStatusBarLyric(controller: MediaController, showTranslation: Boolean) {
        if (!controller.isPlaying) {
            statusBarLyricManager.updatePlayback(false, null, null)
            return
        }
        val st = _state.value
        val index = LyricParser.findActiveIndex(st.lyrics, controller.currentPosition.coerceAtLeast(0L))
        statusBarLyricManager.updatePlayback(true, st.currentTrack?.name, st.lyrics.getOrNull(index), showTranslation)
    }

    private fun resetCrossfade(cancelAdvance: Boolean = true) {
        if (cancelAdvance && crossfadeTriggeredTrackId != null) {
            nextTrackJob?.cancel()
            if (playJobIsCrossfade) playJob?.cancel()
        }
        crossfadeTriggeredTrackId = null
        playJobIsCrossfade = false
        pendingFadeInMs = 0L
        fadeInJob?.cancel()
        if (mediaController?.volume != 1f) mediaController?.volume = 1f
        _state.update { it.copy(isCrossfading = false) }
    }

    private fun startFadeIn(controller: MediaController) {
        if (!controller.isPlaying || pendingFadeInMs == 0L) return
        val durationMs = pendingFadeInMs
        pendingFadeInMs = 0L
        _state.update { it.copy(isCrossfading = true) }
        fadeInJob = scope.launch {
            val startedAt = SystemClock.elapsedRealtime()
            do {
                val progress = (SystemClock.elapsedRealtime() - startedAt).toDouble() / durationMs
                controller.volume = 0.08f + 0.92f * sin(progress.coerceAtMost(1.0) * PI / 2).toFloat()
                if (progress < 1.0) delay(32L)
            } while (progress < 1.0)
            _state.update { it.copy(isCrossfading = false) }
        }
    }

    private fun updateCrossfade(controller: MediaController, positionMs: Long, durationMs: Long) {
        val st = _state.value
        val settings = repository.settingsStore.settings.value
        if (!controller.isPlaying || fadeInJob?.isActive == true || nextTrackJob?.isActive == true) return
        if (settings.transitionMode != SongTransitionMode.CROSSFADE || st.playMode == PlayMode.SINGLE_STOP || st.sleepAtTrackEnd) return
        if (crossfadeTriggeredTrackId != null || !controller.isCommandAvailable(Player.COMMAND_SET_VOLUME)) return
        val windowMs = settings.crossfadeSeconds.coerceIn(1, 12) * 1_000L
        val remainingMs = durationMs - positionMs
        if (durationMs <= windowMs + 3_000L) return
        if (remainingMs <= windowMs + NEXT_TRACK_PRELOAD_LEAD_MS && nextPreload == null && st.playMode != PlayMode.SINGLE) {
            nextPreload = scope.async {
                val index = pickNextIndex(st, repository::isDisliked)
                PreparedTrack(index, st.queue.getOrNull(index)?.let { resolver.resolve(it) })
            }
        }
        if (remainingMs > windowMs) return
        if (!st.isCrossfading) _state.update { it.copy(isCrossfading = true) }
        val fraction = (remainingMs.toDouble() / windowMs).coerceIn(0.0, 1.0)
        controller.volume = cos((1.0 - fraction) * PI / 2).toFloat().coerceAtLeast(0.06f)
        if (remainingMs > CROSSFADE_HANDOFF_MS) return
        crossfadeTriggeredTrackId = st.currentTrack?.id
        advanceTrack(autoTriggered = true, fadeInMs = minOf(windowMs / 2, 1_800L))
    }

    private fun clearPreload() {
        nextPreload?.cancel()
        nextPreload = null
    }

    private fun startProgressTicker() = scope.launch {
        while (isActive) {
            mediaController?.let { if (ownsMedia(it)) updateProgress(it, _state.value) }
            delay(if (_state.value.isPlaying) PLAYING_PROGRESS_INTERVAL_MS else IDLE_PROGRESS_INTERVAL_MS)
        }
    }

    private fun updateProgress(controller: MediaController, st: PlayerUiState) {
        val position = controller.currentPosition.coerceAtLeast(0L)
        val duration = controller.duration
        val effectiveDuration = duration.takeIf { it > 0L } ?: st.durationMs
        val lyricIndex = LyricParser.findActiveIndex(st.lyrics, position)
        if (lyricIndex != st.activeLyricIndex) {
            val line = st.lyrics.getOrNull(lyricIndex)
            desktopLyricManager.updateLyricLine(line)
            val settings = repository.settingsStore.settings.value
            if (settings.notificationShowLyric) updateNotificationLyric(line?.text?.takeIf { it.isNotBlank() })
            statusBarLyricManager.updatePlayback(controller.isPlaying, st.currentTrack?.name, line, settings.showLyricTranslation)
        }
        if (session.pendingResumeMs == 0L && (position != st.positionMs || effectiveDuration != st.durationMs || lyricIndex != st.activeLyricIndex)) {
            _state.update { it.copy(positionMs = position, durationMs = effectiveDuration, activeLyricIndex = lyricIndex) }
        }
        if (controller.isPlaying) session.saveIfDue()
        updateCrossfade(controller, position, duration)
    }

    fun playList(
        tracks: List<MusicInfo>,
        startIndex: Int = 0,
        sourceName: String = "播放队列",
        shuffle: Boolean = false,
        recordAudition: Boolean = false,
    ) {
        if (tracks.isEmpty()) return
        val index = if (shuffle) Random.nextInt(tracks.size) else startIndex.coerceIn(0, tracks.lastIndex)
        if (recordAudition) recordAuditionTrack(tracks[index])
        if (shuffle) setPlayMode(PlayMode.SHUFFLE)
        _state.update { it.copy(queue = tracks, queueSourceName = sourceName) }
        playTrackAtIndex(index)
    }

    fun playSingleTrack(track: MusicInfo, sourceName: String = "试听队列") {
        recordAuditionTrack(track)
        val st = _state.value
        val existing = st.queue.indexOfFirst { it.id == track.id }
        if (existing >= 0) return playTrackAtIndex(existing)
        val index = (st.queueIndex + 1).coerceIn(0, st.queue.size)
        val queue = st.queue.toMutableList().apply { add(index, track) }
        _state.update { it.copy(queue = queue, queueSourceName = sourceName) }
        playTrackAtIndex(index)
    }

    private fun recordAuditionTrack(track: MusicInfo) {
        if (track.id.isBlank()) return
        scope.launch {
            try {
                repository.addTracksToPlaylist(PlaylistIds.DEFAULT, listOf(track))
            } catch (e: Exception) {
                currentCoroutineContext().ensureActive()
                AppLogger.warn("Player", "保存试听记录失败: ${track.id}: ${e.message}")
            }
        }
    }

    fun enqueueNext(track: MusicInfo) {
        val st = _state.value
        if (st.queue.isEmpty()) return playSingleTrack(track)
        if (st.currentTrack?.id == track.id) return
        resetCrossfade()
        clearPreload()
        val queue = st.queue.filter { it.id != track.id }.toMutableList()
        val index = queue.indexOfFirst { it.id == st.currentTrack?.id }.coerceAtLeast(0)
        queue.add((index + 1).coerceAtMost(queue.size), track)
        _state.update { it.copy(queue = queue, queueIndex = index) }
    }

    fun moveQueueIndex(index: Int, step: Int) {
        val st = _state.value
        if ((step != -1 && step != 1) || index !in st.queue.indices) return
        val target = index + step
        if (target !in st.queue.indices) return

        cancelAdvance()
        clearPreload()
        val queue = st.queue.toMutableList()
        Collections.swap(queue, index, target)
        val current = when (st.queueIndex) {
            index -> target
            target -> index
            else -> st.queueIndex
        }
        _state.update { it.copy(queue = queue, queueIndex = current) }
    }

    fun removeFromQueue(index: Int) {
        val st = _state.value
        if (index !in st.queue.indices) return
        val queue = st.queue.toMutableList().apply { removeAt(index) }
        if (queue.isEmpty()) return clearQueue()
        resetCrossfade()
        clearPreload()
        val current = (st.queueIndex - if (index < st.queueIndex) 1 else 0).coerceAtMost(queue.lastIndex)
        _state.update { it.copy(queue = queue, queueIndex = current) }
        if (index == st.queueIndex) playTrackAtIndex(current)
    }

    fun clearQueue() {
        playGeneration.incrementAndGet()
        cancelAdvance()
        playJob?.cancel()
        metadataJob?.cancel()
        clearPreload()
        stopActiveMedia()
        desktopLyricManager.updateLyricLine(null)
        _state.update { PlayerUiState(playMode = it.playMode, sleepTimerRemainingSec = it.sleepTimerRemainingSec, queueSourceName = it.queueSourceName) }
        session.saveNow(clear = true)
    }

    fun playTrackAtIndex(index: Int) {
        cancelAdvance()
        loadTrackAtIndex(index, resumeRestored = index == _state.value.queueIndex)
    }

    private fun stopActiveMedia() {
        activeMediaTrackId = null
        session.cancelPreparation()
        statusBarLyricManager.clear()
        currentAudioUrl = null
        lastNotificationSubtitle = null
        mediaController?.stop()
        mediaController?.clearMediaItems()
    }

    private fun loadTrackAtIndex(index: Int, fadeInMs: Long = 0L, prepared: PreparedTrack? = null, resumeRestored: Boolean = false) {
        val track = _state.value.queue.getOrNull(index) ?: return
        val restoredPositionMs = session.selectTrack(track, resumeRestored)
        val gen = playGeneration.incrementAndGet()
        playJob?.cancel()
        clearPreload()
        playJobIsCrossfade = fadeInMs > 0L
        if (!playJobIsCrossfade) {
            stopActiveMedia()
            playWhenResolved = true
            selectTrack(track, index, gen, restoredPositionMs)
        }
        playJob = scope.launch {
            val audio = prepared?.audio ?: resolver.resolve(track, onStatus = resolutionStatus(gen))
            val controller = if (audio == null) null else controllerConnection.await()
            if (playGeneration.get() != gen) return@launch
            if (fadeInMs > 0L && crossfadeTriggeredTrackId == null) return@launch
            if (fadeInMs > 0L) {
                playWhenResolved = controller?.playWhenReady == true
                if (controller == null) stopActiveMedia()
                selectTrack(track, index, gen)
            }
            crossfadeTriggeredTrackId = null
            playJobIsCrossfade = false
            if (audio == null || controller == null) {
                resetCrossfade()
                failLoad(track, serviceUnavailable = audio != null)
                return@launch
            }
            pendingFadeInMs = fadeInMs
            if (fadeInMs > 0L && playWhenResolved) controller.volume = 0.08f
            startMedia(controller, track, audio, gen, playWhenResolved, restoredPositionMs = restoredPositionMs)
        }
    }

    private fun selectTrack(track: MusicInfo, index: Int, gen: Long, restoredPositionMs: Long = 0L) {
        streamRefreshAttempts = 0
        metadataJob?.cancel()
        lastNotificationSubtitle = null
        _state.update {
            it.copy(currentTrack = track, queueIndex = index, resolvedCoverUrl = track.picUrl, isResolvingUrl = true,
                isBuffering = true, isPlaying = false, positionMs = restoredPositionMs,
                durationMs = if (restoredPositionMs > 0L) it.durationMs else parseIntervalToMs(track.interval),
                lyrics = emptyList(), activeLyricIndex = -1, activeSourceBadge = MusicSources.displayName(track.source),
                activeQualityBadge = "", isFavorite = false, meshColors = DefaultMeshPalette, statusMessage = null)
        }
        session.saveNow()
        desktopLyricManager.updateLyricLine(null)
        statusBarLyricManager.clear()
        metadataJob = scope.launch {
            launch { loadCoverAndPalette(track, gen) }
            launch { loadLyrics(track, gen) }
            repository.observeIsFavorite(track.id).collectLatest { favorite ->
                if (isCurrent(gen, track.id)) _state.update { it.copy(isFavorite = favorite) }
            }
        }
    }

    private fun failLoad(track: MusicInfo, serviceUnavailable: Boolean) {
        val message = when {
            serviceUnavailable -> "播放器服务未就绪，请重试"
            repository.userApi.status.value.initialized -> "当前音源无法解析《${track.name}》，可尝试在更多菜单中换源"
            else -> "未启用自定义音源：请前往「设置 → 自定义音源」导入 .js 音源脚本"
        }
        _state.update { it.copy(isResolvingUrl = false, isBuffering = false, isPlaying = false, statusMessage = message) }
    }

    private fun startMedia(
        controller: MediaController,
        track: MusicInfo,
        audio: ResolvedAudio,
        gen: Long,
        play: Boolean,
        positionMs: Long = 0L,
        restoredPositionMs: Long = 0L,
    ) {
        session.prepareResume(restoredPositionMs)
        _state.update {
            it.copy(isResolvingUrl = false, positionMs = maxOf(positionMs, restoredPositionMs),
                activeQualityBadge = audio.qualityBadge, activeSourceBadge = MusicSources.displayName(audio.source),
                statusMessage = null)
        }
        val item = buildPlaybackMediaItem(track, audio.url, _state.value.resolvedCoverUrl, lastNotificationSubtitle, gen)
        currentAudioUrl = audio.url
        activeMediaTrackId = track.id
        activeMediaGeneration = gen
        controller.setMediaItem(item, positionMs)
        controller.playWhenReady = play && restoredPositionMs == 0L
        controller.prepare()
    }

    private fun finishRestoredResume(controller: MediaController, durationMs: Long?) {
        val position = session.finishResume(durationMs ?: _state.value.durationMs) ?: return
        if (position > 0L) controller.seekTo(position)
        _state.update { it.copy(positionMs = position) }
        controller.playWhenReady = playWhenResolved
        session.saveNow()
    }

    private fun updateNotificationLyric(text: String?) {
        if (lastNotificationSubtitle == text) return
        lastNotificationSubtitle = text
        syncActiveMediaMetadata()
    }

    private fun syncActiveMediaMetadata() {
        val controller = mediaController?.takeIf(::ownsMedia) ?: return
        val track = _state.value.currentTrack ?: return
        val url = currentAudioUrl ?: return
        val item = buildPlaybackMediaItem(track, url, _state.value.resolvedCoverUrl, lastNotificationSubtitle, activeMediaGeneration)
        controller.replaceMediaItem(0, item)
    }

    private suspend fun loadCoverAndPalette(track: MusicInfo, gen: Long) {
        val url = metadataLoader.coverUrl(track)
        if (!isCurrent(gen, track.id) || url.isNullOrBlank()) return
        _state.update { it.copy(resolvedCoverUrl = url) }
        syncActiveMediaMetadata()
        val colors = metadataLoader.palette(track, url) ?: DefaultMeshPalette
        if (isCurrent(gen, track.id)) _state.update { it.copy(meshColors = colors) }
    }

    private suspend fun loadLyrics(track: MusicInfo, gen: Long) {
        val parsed = metadataLoader.lyrics(track) ?: return
        if (isCurrent(gen, track.id)) _state.update { it.copy(lyrics = parsed, activeLyricIndex = -1) }
    }

    fun togglePlayPause() {
        val controller = mediaController
        val index = _state.value.queueIndex
        when {
            _state.value.isResolvingUrl || session.pendingResumeMs > 0L -> {
                playWhenResolved = !playWhenResolved
                if (!playWhenResolved) savePlaybackSession()
            }
            controller?.playWhenReady == true && (controller.playbackState != Player.STATE_IDLE || crossfadeTriggeredTrackId != null) -> {
                cancelAdvance()
                controller.pause()
            }
            controller == null || controller.playbackState == Player.STATE_IDLE -> {
                cancelAdvance()
                loadTrackAtIndex(index, resumeRestored = true)
            }
            else -> controller.play()
        }
    }

    fun seekTo(positionMs: Long) {
        cancelAdvance()
        val controller = mediaController ?: return
        if (!ownsMedia(controller)) return
        val position = positionMs.coerceAtLeast(0L)
        controller.seekTo(position)
        _state.update { it.copy(positionMs = position) }
    }

    private fun cancelAdvance() {
        nextTrackJob?.cancel()
        resetCrossfade()
    }

    fun skipNext(autoTriggered: Boolean = false) {
        cancelAdvance()
        advanceTrack(autoTriggered, fadeInMs = 0L)
    }

    private fun advanceTrack(autoTriggered: Boolean, fadeInMs: Long) {
        val st = _state.value
        if (st.queue.isEmpty()) return
        val controller = mediaController
        if (autoTriggered && (st.sleepAtTrackEnd || st.playMode == PlayMode.SINGLE_STOP)) {
            if (st.sleepAtTrackEnd) _state.update { it.copy(sleepAtTrackEnd = false, statusMessage = "本曲已播完，已暂停播放") }
            controller?.pause()
            return
        }
        if (autoTriggered && st.playMode == PlayMode.SINGLE && controller != null && ownsMedia(controller)) {
            seekTo(0L)
            pendingFadeInMs = fadeInMs
            startFadeIn(controller)
            return controller.play()
        }
        val gen = playGeneration.get()
        nextTrackJob = scope.launch {
            val prepared = if (autoTriggered) nextPreload?.await() else null
            val index = prepared?.index ?: pickNextIndex(st, repository::isDisliked)
            if (playGeneration.get() != gen || _state.value.queue != st.queue) return@launch
            loadTrackAtIndex(index, fadeInMs, prepared)
        }
    }

    fun skipPrevious() {
        val st = _state.value
        if (st.queue.isEmpty()) return
        if (st.positionMs > 4_000L && mediaController?.let(::ownsMedia) == true) return seekTo(0L)
        playTrackAtIndex(if (st.queueIndex <= 0) st.queue.lastIndex else st.queueIndex - 1)
    }

    fun cyclePlayMode() = setPlayMode(_state.value.playMode.next())

    fun setPlayMode(mode: PlayMode) {
        cancelAdvance()
        clearPreload()
        session.useExplicitPlayMode()
        _state.update { it.copy(playMode = mode) }
        scope.launch { repository.settingsStore.update { it.copy(playMode = mode) } }
    }

    fun toggleCurrentFavorite() {
        val track = _state.value.currentTrack ?: return
        val gen = playGeneration.get()
        scope.launch {
            val favorite = repository.toggleFavorite(track)
            if (isCurrent(gen, track.id)) _state.update { it.copy(isFavorite = favorite) }
        }
    }

    fun setSleepTimerAtTrackEnd() {
        sleepTimerJob?.cancel()
        cancelAdvance()
        _state.update { it.copy(sleepTimerRemainingSec = 0, sleepAtTrackEnd = true) }
    }

    fun setSleepTimerMinutes(minutes: Int) {
        sleepTimerJob?.cancel()
        val seconds = minutes.coerceAtLeast(0) * 60
        _state.update { it.copy(sleepTimerRemainingSec = seconds, sleepAtTrackEnd = false) }
        if (seconds == 0) return
        sleepTimerJob = scope.launch {
            for (remaining in seconds - 1 downTo 0) {
                delay(1_000L)
                _state.update { it.copy(sleepTimerRemainingSec = remaining) }
            }
            cancelAdvance()
            playWhenResolved = false
            mediaController?.pause()
            _state.update { it.copy(statusMessage = "定时关闭已触发，已暂停播放") }
        }
    }

    fun clearStatusMessage() = _state.update { it.copy(statusMessage = null) }

    fun replaceCurrentTrackWithAlternate(alternate: MusicInfo) {
        val st = _state.value
        if (st.queueIndex !in st.queue.indices) return playSingleTrack(alternate)
        _state.update { it.copy(queue = st.queue.toMutableList().apply { set(st.queueIndex, alternate) }) }
        playTrackAtIndex(st.queueIndex)
    }

}
