package cn.toside.music.liquid.ui

import android.net.Uri
import androidx.lifecycle.viewModelScope
import cn.toside.music.liquid.data.model.DownloadEnqueueResult
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.engine.AppLogger
import cn.toside.music.liquid.engine.DownloadStorage
import kotlinx.coroutines.launch

fun MainViewModel.downloadTrack(track: MusicInfo) {
    viewModelScope.launch {
        runCatching { downloadManager.enqueue(track) }
            .onSuccess { res ->
                val message = when {
                    res.addedCount > 0 -> "已开始下载《${track.name}》"
                    res.skippedCompletedCount > 0 -> "《${track.name}》已下载"
                    res.skippedActiveCount > 0 -> "《${track.name}》已在下载队列中"
                    else -> "无法加入下载队列"
                }
                showToast(message)
            }
            .onFailure { error ->
                AppLogger.warn("DownloadActions", "加入单曲下载失败 (${error.javaClass.simpleName}): ${error.message}")
                showToast("加入下载失败：${error.message ?: "请稍后重试"}")
            }
    }
}

fun MainViewModel.downloadTracks(tracks: List<MusicInfo>) {
    if (tracks.isEmpty()) {
        showToast("当前列表暂无可下载歌曲")
        return
    }
    viewModelScope.launch {
        runCatching { downloadManager.enqueueBatch(tracks) }
            .onSuccess { res -> showToast(formatBatchEnqueueToast(res)) }
            .onFailure { error ->
                AppLogger.warn("DownloadActions", "批量加入下载失败 (${error.javaClass.simpleName}): ${error.message}")
                showToast("批量下载失败：${error.message ?: "请稍后重试"}")
            }
    }
}

fun MainViewModel.cancelDownload(trackId: String) {
    downloadManager.cancel(trackId)
    showToast("已取消下载")
}

fun MainViewModel.retryDownload(trackId: String) {
    downloadManager.retry(trackId)
    showToast("已重新加入下载队列")
}

fun MainViewModel.retryAllFailedDownloads() {
    downloadManager.retryAllFailed()
    showToast("正在重试全部失败任务")
}

fun MainViewModel.deleteDownload(trackId: String, deleteFile: Boolean = true) {
    viewModelScope.launch {
        runCatching { downloadManager.delete(trackId, deleteFile) }
            .onSuccess {
                showToast(if (deleteFile) "已删除下载记录与本地文件" else "已移除下载记录")
            }
            .onFailure { error ->
                AppLogger.warn("DownloadActions", "删除下载记录失败 (${error.javaClass.simpleName}): ${error.message}")
                showToast("删除失败：${error.message ?: "请稍后重试"}")
            }
    }
}

fun MainViewModel.clearFailedDownloads() {
    viewModelScope.launch {
        runCatching { downloadManager.clearFailed() }
            .onSuccess { showToast("已清空失败记录") }
            .onFailure { error ->
                AppLogger.warn("DownloadActions", "清空失败记录失败 (${error.javaClass.simpleName}): ${error.message}")
                showToast("清空失败：${error.message ?: "请稍后重试"}")
            }
    }
}

fun MainViewModel.setDownloadDirectory(uri: Uri) {
    viewModelScope.launch {
        val granted = DownloadStorage.persistTreePermission(app, uri)
        if (!granted) {
            showToast("无法获取该目录的持久化读写权限，请重新选择")
            return@launch
        }
        val label = DownloadStorage.formatTreeUriLabel(uri)
        runCatching {
            app.settingsStore.update { it.copy(downloadDirUri = uri.toString(), downloadDirLabel = label) }
        }.onSuccess {
            showToast("下载目录已设为：$label")
        }.onFailure { error ->
            AppLogger.warn("DownloadActions", "保存下载目录失败 (${error.javaClass.simpleName}): ${error.message}")
            showToast("保存下载目录失败")
        }
    }
}

fun MainViewModel.resetDownloadDirectory() {
    viewModelScope.launch {
        runCatching {
            app.settingsStore.update { it.copy(downloadDirUri = "", downloadDirLabel = "") }
        }.onSuccess {
            showToast("已恢复默认下载目录")
        }.onFailure { error ->
            AppLogger.warn("DownloadActions", "恢复默认下载目录失败 (${error.javaClass.simpleName}): ${error.message}")
            showToast("恢复默认目录失败")
        }
    }
}

private fun formatBatchEnqueueToast(res: DownloadEnqueueResult): String {
    val skippedParts = buildList {
        if (res.skippedCompletedCount > 0) add("跳过 ${res.skippedCompletedCount} 首已下载")
        if (res.skippedActiveCount > 0) add("${res.skippedActiveCount} 首已在队列中")
    }
    return when {
        res.addedCount > 0 && skippedParts.isNotEmpty() ->
            "已加入 ${res.addedCount} 首到下载队列（${skippedParts.joinToString("，")}）"
        res.addedCount > 0 ->
            "已加入 ${res.addedCount} 首到下载队列"
        res.skippedCompletedCount > 0 && res.skippedActiveCount > 0 ->
            "歌曲已全部下载 (${res.skippedCompletedCount} 首) 或在队列中 (${res.skippedActiveCount} 首)"
        res.skippedCompletedCount > 0 ->
            "当前列表歌曲均已下载"
        res.skippedActiveCount > 0 ->
            "当前列表歌曲均已在下载队列中"
        else ->
            "当前列表暂无可下载歌曲"
    }
}
