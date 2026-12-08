package cn.toside.music.liquid.data.model

import kotlinx.serialization.Serializable

@Serializable
enum class DownloadStatus(val label: String) {
    QUEUED("等待中"),
    DOWNLOADING("下载中"),
    COMPLETED("已下载"),
    FAILED("下载失败"),
    CANCELED("已取消"),
}

data class DownloadRecord(
    val trackId: String,
    val track: MusicInfo,
    val qualityKey: String,
    val qualityBadge: String,
    val status: DownloadStatus,
    val downloadedBytes: Long = 0L,
    val totalBytes: Long = 0L,
    val localUri: String = "",
    val fileName: String = "",
    val mimeType: String = "",
    val errorMessage: String? = null,
    val createdAt: Long = 0L,
    val updatedAt: Long = 0L,
) {
    val isCompleted: Boolean get() = status == DownloadStatus.COMPLETED && localUri.isNotBlank()
    val isActive: Boolean get() = status == DownloadStatus.QUEUED || status == DownloadStatus.DOWNLOADING
    val progress: Float
        get() = when {
            status == DownloadStatus.COMPLETED -> 1f
            totalBytes > 0L -> (downloadedBytes.toFloat() / totalBytes.toFloat()).coerceIn(0f, 1f)
            else -> 0f
        }
}

data class DownloadEnqueueResult(
    val addedCount: Int,
    val skippedCompletedCount: Int,
    val skippedActiveCount: Int,
)

data class DownloadedAudioInfo(
    val trackId: String,
    val playableUri: String,
    val qualityKey: String,
    val qualityBadge: String,
)
