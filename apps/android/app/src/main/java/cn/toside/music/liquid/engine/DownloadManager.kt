package cn.toside.music.liquid.engine

import android.content.Context
import cn.toside.music.liquid.data.MusicRepository
import cn.toside.music.liquid.data.db.DownloadEntity
import cn.toside.music.liquid.data.model.AppSettings
import cn.toside.music.liquid.data.model.AudioQuality
import cn.toside.music.liquid.data.model.DownloadEnqueueResult
import cn.toside.music.liquid.data.model.DownloadRecord
import cn.toside.music.liquid.data.model.DownloadStatus
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.MusicMeta
import cn.toside.music.liquid.player.ResolvedAudio
import cn.toside.music.liquid.player.TrackUrlResolver
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import okhttp3.Call
import okhttp3.Request
import okhttp3.Response

class DownloadManager(private val context: Context, private val repository: MusicRepository) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val dao = repository.db.downloadDao()
    private val resolver = TrackUrlResolver(repository)
    private val slots = Semaphore(3)
    private val commands = Mutex()
    private val jobs = ConcurrentHashMap<String, Job>()
    private val liveProgress = MutableStateFlow<Map<String, LiveProgress>>(emptyMap())
    private val json = Json { ignoreUnknownKeys = true }
    private val recovery = scope.async {
        val interrupted = dao.getByStatuses(listOf(DownloadStatus.QUEUED.name, DownloadStatus.DOWNLOADING.name))
        val now = System.currentTimeMillis()
        if (interrupted.isNotEmpty()) {
            dao.upsertAll(interrupted.map {
                it.copy(status = DownloadStatus.FAILED.name, errorMessage = "上次下载未完成，点击重试", updatedAt = now)
            })
        }
        try {
            val removedParts = DownloadStorage.cleanupStalePartFiles(context)
            if (removedParts > 0) {
                AppLogger.info("Download", "启动清理未完成的下载残片: $removedParts 个")
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            AppLogger.warn("Download", "启动清理未完成的下载残片失败 (${e.javaClass.simpleName})")
        }
    }

    val records: StateFlow<List<DownloadRecord>> = dao.observeAll()
        .map { entities -> entities.map(::toRecord) }
        .combine(liveProgress) { rows, progress ->
            rows.map { row ->
                val live = progress[row.trackId]
                if (row.status != DownloadStatus.DOWNLOADING || live == null) row
                else row.copy(downloadedBytes = maxOf(row.downloadedBytes, live.downloaded), totalBytes = live.total)
            }
        }
        .stateIn(scope, SharingStarted.Eagerly, emptyList())

    val completedTrackIds: StateFlow<Set<String>> = dao.observeCompletedIds()
        .map { it.toSet() }
        .stateIn(scope, SharingStarted.Eagerly, emptySet())

    suspend fun enqueue(track: MusicInfo): DownloadEnqueueResult = enqueueBatch(listOf(track))

    suspend fun enqueueBatch(tracks: List<MusicInfo>): DownloadEnqueueResult = runCommand {
        enqueueLocked(tracks)
    }

    fun cancel(trackId: String) {
        val job = jobs[trackId]
        if (job != null) {
            job.cancel()
        } else {
            // Room can publish QUEUED before enqueue has registered its job.
            launchCommand("取消下载") { jobs[trackId]?.cancel() }
        }
    }

    fun retry(trackId: String) = launchCommand("重试下载") {
        val entity = dao.getByTrackId(trackId) ?: return@launchCommand
        if (entity.status == DownloadStatus.FAILED.name || entity.status == DownloadStatus.CANCELED.name) {
            jobs[trackId]?.join()
            enqueueLocked(listOf(toTrack(entity)))
        }
    }

    fun retryAllFailed() = launchCommand("重试失败下载") {
        val failed = dao.getByStatuses(listOf(DownloadStatus.FAILED.name))
        failed.forEach { jobs[it.trackId]?.join() }
        enqueueLocked(failed.map(::toTrack))
    }

    private suspend fun enqueueLocked(tracks: List<MusicInfo>): DownloadEnqueueResult {
        val rows = linkedMapOf<String, Pair<MusicInfo, DownloadEntity>>()
        var skippedCompleted = 0
        var skippedActive = 0
        val settings = repository.settingsStore.settings.value
        for (track in tracks) {
            val existing = dao.getByTrackId(track.id)
            when {
                rows.containsKey(track.id) || jobs[track.id]?.isCompleted == false || isActive(existing?.status) -> skippedActive++
                existing?.status == DownloadStatus.COMPLETED.name && DownloadStorage.exists(context, existing.localUri) -> skippedCompleted++
                else -> rows[track.id] = track to queuedEntity(track, settings.downloadQuality, existing?.createdAt)
            }
        }
        if (rows.isNotEmpty()) withContext(NonCancellable) {
            dao.upsertAll(rows.values.map { it.second })
            rows.values.forEach { (track, _) -> startDownload(track, settings) }
        }
        return DownloadEnqueueResult(rows.size, skippedCompleted, skippedActive)
    }

    suspend fun delete(trackId: String, deleteFile: Boolean = true): Unit = runCommand {
        val job = jobs[trackId]
        job?.cancel()
        job?.join()
        withContext(NonCancellable) {
            val entity = dao.getByTrackId(trackId) ?: return@withContext
            if (deleteFile && entity.localUri.isNotBlank() && !DownloadStorage.delete(context, entity.localUri) &&
                DownloadStorage.exists(context, entity.localUri)
            ) {
                throw IOException("无法删除下载文件，请检查目录权限后重试")
            }
            dao.deleteByTrackId(trackId)
        }
    }

    suspend fun clearFailed(): Unit = runCommand {
        dao.deleteByStatuses(listOf(DownloadStatus.FAILED.name))
    }

    private suspend fun <T> runCommand(block: suspend () -> T): T = withContext(Dispatchers.IO) {
        recovery.await()
        commands.withLock { block() }
    }

    private fun launchCommand(action: String, block: suspend () -> Unit) {
        scope.launch {
            try {
                runCommand(block)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                AppLogger.warn("Download", "$action 失败 (${e.javaClass.simpleName})")
            }
        }
    }

    @OptIn(ExperimentalCoroutinesApi::class)
    private fun startDownload(track: MusicInfo, settings: AppSettings) {
        // Even a job canceled before it reaches a slot must enter runDownload to persist CANCELED.
        val job = scope.launch(start = CoroutineStart.ATOMIC) { runDownload(track, settings) }
        jobs[track.id] = job
        job.invokeOnCompletion { jobs.remove(track.id, job) }
    }

    private suspend fun runDownload(track: MusicInfo, settings: AppSettings) {
        try {
            slots.withPermit {
                currentCoroutineContext().ensureActive()
                dao.updateProgress(track.id, DownloadStatus.DOWNLOADING.name, 0L, 0L, System.currentTimeMillis())
                val audio = resolveAudio(track, settings.downloadQuality)
                download(track, audio, settings.downloadDirUri)
                prefetchLyric(track)
            }
        } catch (e: CancellationException) {
            recordFailure(track.id, DownloadStatus.CANCELED, null)
            throw e
        } catch (e: Exception) {
            val canceled = try {
                currentCoroutineContext().ensureActive()
                null
            } catch (cancellation: CancellationException) {
                cancellation
            }
            if (canceled != null) {
                recordFailure(track.id, DownloadStatus.CANCELED, null)
                throw canceled
            }
            AppLogger.warn("Download", "下载失败: ${track.id} (${e.javaClass.simpleName})")
            val message = when (e) {
                is DownloadFailure, is DownloadStorageException -> e.message
                else -> "下载中断，请检查网络和存储空间后重试"
            }
            recordFailure(track.id, DownloadStatus.FAILED, message)
        } finally {
            liveProgress.update { it - track.id }
        }
    }

    private suspend fun recordFailure(trackId: String, status: DownloadStatus, message: String?) = withContext(NonCancellable) {
        try {
            // A cancellation racing the final commit must not replace a completed record.
            if (isActive(dao.getByTrackId(trackId)?.status)) {
                dao.updateFailed(trackId, status.name, message, System.currentTimeMillis())
            }
        } catch (e: Exception) {
            AppLogger.warn("Download", "无法保存下载状态: $trackId (${e.javaClass.simpleName})")
        }
    }

    private suspend fun resolveAudio(track: MusicInfo, quality: AudioQuality): ResolvedAudio {
        val audio = resolver.resolve(track, isRefresh = false, preferredQualityOverride = quality, skipLocalDownload = true)
        if (audio == null) {
            val message = if (repository.userApi.status.value.initialized) "当前音源无法解析下载链接"
            else "请先在设置中启用可用的自定义音源"
            throw DownloadFailure(message)
        }
        if (!audio.url.startsWith("https://") && !audio.url.startsWith("http://")) {
            throw DownloadFailure("该歌曲已是本地文件，无需下载")
        }
        return audio
    }

    private suspend fun download(track: MusicInfo, audio: ResolvedAudio, treeUri: String) {
        val request = Request.Builder().url(audio.url).get().build()
        val call = HttpClientProvider.mediaOkHttpClient.newCall(request)
        call.timeout().timeout(20, TimeUnit.MINUTES)
        var target: DownloadOutputTarget? = null
        var committed = false
        try {
            val result = call.withCancellation { response ->
                val body = response.body ?: throw DownloadFailure("音源未返回音频数据")
                val mime = body.contentType()?.let { "${it.type}/${it.subtype}" }
                val (ext, mimeType) = DownloadStorage.resolveExtensionAndMime(mime, response.request.url.toString(), audio.qualityKey)
                val baseName = listOf(track.singer, track.name).filter { it.isNotBlank() }.joinToString(" - ")
                val output = DownloadStorage.openOutputTarget(context, treeUri, baseName, ext, mimeType)
                target = output
                val received = output.openStream().use { out ->
                    body.byteStream().use { input -> copyAudio(track.id, input, out, body.contentLength()) }
                }
                TransferResult(output, mimeType, received)
            }
            currentCoroutineContext().ensureActive()
            withContext(NonCancellable) {
                val file = result.target.commit()
                dao.updateCompleted(
                    track.id, audio.qualityKey, audio.qualityBadge, file.localUri, file.fileName,
                    result.mimeType, result.bytes, System.currentTimeMillis(),
                )
                committed = true
            }
        } finally {
            if (!committed) target?.abort()
        }
    }

    private suspend fun <T> Call.withCancellation(read: suspend (Response) -> T): T = coroutineScope {
        // The watcher closes the socket even if execute() or a body read is blocked.
        val watcher = launch(start = CoroutineStart.UNDISPATCHED) {
            try {
                awaitCancellation()
            } finally {
                this@withCancellation.cancel()
            }
        }
        try {
            currentCoroutineContext().ensureActive()
            execute().use { response ->
                if (!response.isSuccessful) throw DownloadFailure("下载请求失败（HTTP ${response.code}）")
                val type = response.body?.contentType()
                if (type != null && (type.type == "text" || type.subtype == "json" || type.subtype.endsWith("+json"))) {
                    throw DownloadFailure("音源返回了错误页面，无法下载音频")
                }
                read(response)
            }
        } finally {
            watcher.cancel()
        }
    }

    private suspend fun copyAudio(trackId: String, input: InputStream, output: OutputStream, contentLength: Long): Long {
        val buffer = ByteArray(COPY_BUFFER_BYTES)
        val total = contentLength.coerceAtLeast(0L)
        var received = 0L
        var lastSaved = 0L
        var lastPublished = System.nanoTime() - PROGRESS_INTERVAL_NANOS
        while (true) {
            currentCoroutineContext().ensureActive()
            val count = input.read(buffer)
            if (count == -1) break
            output.write(buffer, 0, count)
            received += count
            val now = System.nanoTime()
            if (now - lastPublished >= PROGRESS_INTERVAL_NANOS) {
                liveProgress.update { it + (trackId to LiveProgress(received, total)) }
                lastPublished = now
            }
            if (received - lastSaved >= PROGRESS_CHECKPOINT_BYTES) {
                dao.updateProgress(trackId, DownloadStatus.DOWNLOADING.name, received, total, System.currentTimeMillis())
                lastSaved = received
            }
        }
        if (received == 0L || (total > 0L && received != total)) throw DownloadFailure("音源返回的音频数据不完整")
        return received
    }

    private fun prefetchLyric(track: MusicInfo) {
        scope.launch {
            runCatching { repository.getCachedLyric(track) }.onFailure {
                if (it is CancellationException) throw it
                AppLogger.warn("Download", "预缓存歌词失败: ${track.id} (${it.javaClass.simpleName})")
            }
        }
    }

    private fun queuedEntity(track: MusicInfo, quality: AudioQuality, createdAt: Long?): DownloadEntity {
        val now = System.currentTimeMillis()
        return DownloadEntity(
            trackId = track.id, source = track.source, name = track.name, singer = track.singer,
            albumName = track.albumName, picUrl = track.picUrl, musicJson = json.encodeToString(track),
            qualityKey = quality.key, qualityBadge = quality.badge, status = DownloadStatus.QUEUED.name,
            createdAt = createdAt ?: now, updatedAt = now,
        )
    }

    private fun toTrack(entity: DownloadEntity): MusicInfo = try {
        json.decodeFromString<MusicInfo>(entity.musicJson)
    } catch (e: IllegalArgumentException) {
        AppLogger.warn("Download", "歌曲信息无法读取: ${entity.trackId} (${e.javaClass.simpleName})")
        MusicInfo(
            id = entity.trackId, name = entity.name, singer = entity.singer, source = entity.source,
            meta = MusicMeta(albumName = entity.albumName, picUrl = entity.picUrl),
        )
    }

    private fun toRecord(entity: DownloadEntity): DownloadRecord = DownloadRecord(
        trackId = entity.trackId, track = toTrack(entity), qualityKey = entity.qualityKey, qualityBadge = entity.qualityBadge,
        status = DownloadStatus.entries.firstOrNull { it.name == entity.status } ?: DownloadStatus.FAILED,
        downloadedBytes = entity.downloadedBytes, totalBytes = entity.totalBytes, localUri = entity.localUri,
        fileName = entity.fileName, mimeType = entity.mimeType, errorMessage = entity.errorMessage,
        createdAt = entity.createdAt, updatedAt = entity.updatedAt,
    )

    private fun isActive(status: String?): Boolean = status == DownloadStatus.QUEUED.name || status == DownloadStatus.DOWNLOADING.name

    private data class LiveProgress(val downloaded: Long, val total: Long)
    private data class TransferResult(val target: DownloadOutputTarget, val mimeType: String, val bytes: Long)
    private class DownloadFailure(message: String) : IOException(message)

    private companion object {
        const val COPY_BUFFER_BYTES = 32 * 1024
        const val PROGRESS_CHECKPOINT_BYTES = 1024L * 1024L
        const val PROGRESS_INTERVAL_NANOS = 150_000_000L
    }
}
