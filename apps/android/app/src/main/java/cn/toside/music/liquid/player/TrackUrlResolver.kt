package cn.toside.music.liquid.player

import android.content.Context
import android.graphics.drawable.BitmapDrawable
import android.net.Uri
import android.os.Bundle
import androidx.compose.ui.graphics.Color
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import cn.toside.music.liquid.data.MusicRepository
import cn.toside.music.liquid.data.model.AudioQuality
import cn.toside.music.liquid.data.model.LyricLine
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.MusicSources
import cn.toside.music.liquid.data.model.PlayMode
import cn.toside.music.liquid.engine.AppLogger
import cn.toside.music.liquid.engine.LyricParser
import cn.toside.music.liquid.ui.components.extractCoverPalette
import coil.ImageLoader
import coil.request.ImageRequest
import coil.request.SuccessResult
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.random.Random

internal data class ResolvedAudio(
    val url: String,
    val qualityKey: String,
    val qualityBadge: String,
    val source: String,
    val resolvedTrackId: String,
)

internal class TrackUrlResolver(private val repository: MusicRepository) {
    suspend fun resolve(
        track: MusicInfo,
        isRefresh: Boolean = false,
        preferredQualityOverride: AudioQuality? = null,
        skipLocalDownload: Boolean = false,
        onStatus: (String) -> Unit = {},
    ): ResolvedAudio? = withContext(Dispatchers.IO) {
        try {
            resolveOnlineOrLocal(track, isRefresh, preferredQualityOverride, skipLocalDownload, onStatus)
        } catch (e: Exception) {
            currentCoroutineContext().ensureActive()
            AppLogger.warn("Player", "无法解析播放链接: ${track.id}: ${e.message}")
            null
        }
    }

    private suspend fun resolveOnlineOrLocal(
        track: MusicInfo,
        isRefresh: Boolean,
        preferredQualityOverride: AudioQuality?,
        skipLocalDownload: Boolean,
        onStatus: (String) -> Unit,
    ): ResolvedAudio? {
        track.meta.filePath?.takeIf { it.isNotBlank() }?.let { path ->
            return ResolvedAudio(path, "local", "本地", MusicSources.LOCAL, track.id)
        }
        if (!skipLocalDownload && !isRefresh) {
            repository.resolveValidDownloadedAudio(track)?.let { local ->
                return ResolvedAudio(
                    url = local.playableUri,
                    qualityKey = local.qualityKey,
                    qualityBadge = local.qualityBadge.takeIf { it.isNotBlank() }?.let { "本地·$it" } ?: "本地",
                    source = MusicSources.LOCAL,
                    resolvedTrackId = track.id,
                )
            }
        }
        if (!repository.userApi.awaitInitialized(5_000L)) return null

        val settings = repository.settingsStore.settings.value
        val preferred = preferredQualityOverride ?: settings.preferredQuality
        val primary = withTimeoutOrNull(PRIMARY_BUDGET_MS) {
            if (isRefresh) repository.invalidateCachedMusicUrl(track.id)
            tryResolveOnSource(
                track, preferred, maxAttempts = 2, isRefresh = isRefresh,
                attemptTimeoutMs = PRIMARY_ATTEMPT_TIMEOUT_MS, stopAfterTimeout = true,
            )
        }
        if (primary != null || !settings.autoFallbackSource) return primary

        return withTimeoutOrNull(FALLBACK_BUDGET_MS) {
            resolveFallback(track, preferred, isRefresh, onStatus)
        }
    }

    private suspend fun resolveFallback(
        track: MusicInfo,
        preferred: AudioQuality,
        isRefresh: Boolean,
        onStatus: (String) -> Unit,
    ): ResolvedAudio? {
        onStatus("当前源不可用，正在自动换源...")
        val candidates = repository.findOtherSourcesCached(track).asSequence()
            .filter { it.source != track.source && repository.userApi.supportsAction(it.source, "musicUrl") }
            .distinctBy { it.source }
            .take(3)
        for (candidate in candidates) {
            currentCoroutineContext().ensureActive()
            onStatus("正在尝试自动换源：${MusicSources.displayName(candidate.source)}...")
            if (isRefresh) repository.invalidateCachedMusicUrl(candidate.id)
            val audio = tryResolveOnSource(
                candidate, preferred, maxAttempts = 2, isRefresh = isRefresh,
                attemptTimeoutMs = FALLBACK_ATTEMPT_TIMEOUT_MS,
            ) ?: continue
            repository.saveCachedMusicUrl(track.id, audio.qualityKey, audio.url)
            return audio
        }
        return null
    }

    private fun selectCandidateQualities(
        track: MusicInfo,
        preferred: AudioQuality,
        supportedQualities: Collection<String>,
    ): List<String> {
        val advertised = track.meta.qualityMap.keys + track.meta.qualitys.map { it.type }
        return AudioQuality.fallbackOrder(preferred)
            .filter { supportedQualities.isEmpty() || it in supportedQualities }
            .filter { advertised.isEmpty() || it in advertised || it == AudioQuality.Q128.key }
    }

    private suspend fun tryResolveOnSource(
        track: MusicInfo,
        preferred: AudioQuality,
        maxAttempts: Int,
        isRefresh: Boolean,
        attemptTimeoutMs: Long,
        stopAfterTimeout: Boolean = false,
    ): ResolvedAudio? {
        val api = repository.userApi
        val supported = api.status.value.supportedSources[track.source].orEmpty()
        val qualities = selectCandidateQualities(track, preferred, supported).take(maxAttempts)
        val primary = qualities.firstOrNull() ?: return null
        if (!isRefresh) cachedAudio(track, primary)?.let { return it }
        if (!api.supportsAction(track.source, "musicUrl")) return null

        for (quality in qualities) {
            currentCoroutineContext().ensureActive()
            if (!isRefresh && quality != primary) cachedAudio(track, quality)?.let { return it }
            val url = try {
                withTimeoutOrNull(attemptTimeoutMs) { api.getMusicUrl(track, quality) }
            } catch (e: Exception) {
                currentCoroutineContext().ensureActive()
                val message = e.message.orEmpty()
                AppLogger.warn("Player", "解析音频链接失败: ${track.id}/$quality: $message")
                if (SOURCE_FAILURE_MESSAGES.any { it in message }) return null
                continue
            }
            if (url == null) {
                if (stopAfterTimeout) return null
                continue
            }
            if (!url.startsWith("https://") && !url.startsWith("http://")) continue
            currentCoroutineContext().ensureActive()
            repository.saveCachedMusicUrl(track.id, quality, url)
            return audio(track, quality, url)
        }
        return null
    }

    private suspend fun cachedAudio(track: MusicInfo, quality: String): ResolvedAudio? =
        repository.getCachedMusicUrl(track.id, quality)?.let { audio(track, quality, it) }

    private fun audio(track: MusicInfo, quality: String, url: String) =
        ResolvedAudio(url, quality, AudioQuality.fromKey(quality).badge, track.source, track.id)

    private companion object {
        const val PRIMARY_BUDGET_MS = 22_000L
        const val PRIMARY_ATTEMPT_TIMEOUT_MS = 14_000L
        const val FALLBACK_BUDGET_MS = 36_000L
        const val FALLBACK_ATTEMPT_TIMEOUT_MS = 12_000L
        val SOURCE_FAILURE_MESSAGES = listOf("所有音源均失败", "不支持", "未启用", "无法获取", "版权", "付费", "不存在", "无可用")
    }
}

data class PlayerUiState(
    val currentTrack: MusicInfo? = null,
    val resolvedCoverUrl: String? = null,
    val queue: List<MusicInfo> = emptyList(),
    val queueSourceName: String = "播放队列",
    val queueIndex: Int = -1,
    val isPlaying: Boolean = false,
    val isBuffering: Boolean = false,
    val isResolvingUrl: Boolean = false,
    val positionMs: Long = 0L,
    val durationMs: Long = 0L,
    val playMode: PlayMode = PlayMode.ORDER,
    val activeQualityBadge: String = "",
    val activeSourceBadge: String = "",
    val lyrics: List<LyricLine> = emptyList(),
    val activeLyricIndex: Int = -1,
    val isFavorite: Boolean = false,
    val statusMessage: String? = null,
    val sleepTimerRemainingSec: Int = 0,
    val sleepAtTrackEnd: Boolean = false,
    val meshColors: List<Color> = DefaultMeshPalette,
    val isCrossfading: Boolean = false,
)

val DefaultMeshPalette = listOf(Color(0xFF4A2545), Color(0xFF223354), Color(0xFF7B2846), Color(0xFF1D2436))

internal const val MEDIA_GENERATION = "cn.toside.music.liquid.playGeneration"

internal class PlaybackMetadataLoader(
    private val context: Context,
    private val repository: MusicRepository,
    private val imageLoader: ImageLoader,
) {
    suspend fun coverUrl(track: MusicInfo): String? = readMetadata(track, "封面") {
        repository.resolvePicUrl(track)
    }

    suspend fun palette(track: MusicInfo, url: String): List<Color>? = readMetadata(track, "色板") {
        withContext(Dispatchers.IO) {
            val request = ImageRequest.Builder(context).data(url).size(32).allowHardware(false).build()
            val result = imageLoader.execute(request) as? SuccessResult
            val bitmap = (result?.drawable as? BitmapDrawable)?.bitmap
            bitmap?.let { extractCoverPalette(it, dark = true)?.meshColors }
        }
    }

    suspend fun lyrics(track: MusicInfo): List<LyricLine>? = readMetadata(track, "歌词") {
        val data = repository.getCachedLyric(track)
        withContext(Dispatchers.Default) { LyricParser.parse(data) }
    }

    private suspend fun <T> readMetadata(track: MusicInfo, label: String, read: suspend () -> T): T? = try {
        read()
    } catch (e: Exception) {
        currentCoroutineContext().ensureActive()
        AppLogger.warn("Player", "加载$label 失败: ${track.id}: ${e.message}")
        null
    }
}

internal fun buildPlaybackMediaItem(track: MusicInfo, url: String, cover: String?, subtitle: String?, gen: Long): MediaItem {
    val albumName = track.albumName.takeIf { it.isNotBlank() }
    val metadata = MediaMetadata.Builder()
        .setTitle(track.name)
        .setDisplayTitle(track.name)
        .setArtist(subtitle ?: track.singer.ifBlank { "未知歌手" })
        .setSubtitle(subtitle ?: albumName)
        .setAlbumTitle(albumName)
        .setArtworkUri(cover?.takeIf { it.isNotBlank() }?.let(Uri::parse))
        .setExtras(Bundle().apply { putLong(MEDIA_GENERATION, gen) })
        .build()
    return MediaItem.Builder().setMediaId(track.id).setUri(url).setMediaMetadata(metadata).build()
}

internal suspend fun pickNextIndex(st: PlayerUiState, isDisliked: suspend (MusicInfo) -> Boolean): Int {
    val size = st.queue.size
    val sequential = if (size <= 1) return 0 else (st.queueIndex + 1) % size
    return withTimeoutOrNull(1_000L) {
        var candidate = st.queueIndex
        repeat(minOf(size, 8)) {
            candidate = if (st.playMode == PlayMode.SHUFFLE) (st.queueIndex + Random.nextInt(1, size)) % size else (candidate + 1) % size
            if (!isDisliked(st.queue[candidate])) return@withTimeoutOrNull candidate
        }
        sequential
    } ?: sequential
}

internal fun parseIntervalToMs(interval: String?): Long {
    val parts = interval?.split(':') ?: return 0L
    if (parts.size !in 2..3) return 0L
    return parts.fold(0L) { seconds, part -> seconds * 60L + (part.trim().toLongOrNull() ?: return 0L) } * 1_000L
}
