package cn.toside.music.liquid.ui

import android.database.sqlite.SQLiteException
import androidx.lifecycle.viewModelScope
import cn.toside.music.liquid.data.model.AppSettings
import cn.toside.music.liquid.data.model.LeaderboardItem
import cn.toside.music.liquid.data.model.LibraryPin
import cn.toside.music.liquid.data.model.LibraryPinType
import cn.toside.music.liquid.data.model.MAX_LIBRARY_PINS
import cn.toside.music.liquid.data.model.MusicSources
import cn.toside.music.liquid.data.model.PinTapAction
import cn.toside.music.liquid.data.model.PlayMode
import cn.toside.music.liquid.data.model.PlaylistFolder
import cn.toside.music.liquid.data.model.SongListItem
import cn.toside.music.liquid.engine.AppLogger
import kotlinx.coroutines.Job
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import java.io.IOException
import java.util.UUID
import java.util.WeakHashMap

private const val PLAYLIST_LOAD_TIMEOUT_MS = 5_000L

// Accessed on the main dispatcher by executeLibraryPin.
private val pendingPinPlayback = WeakHashMap<MainViewModel, Job>()

fun MainViewModel.isLibraryPinned(pinId: String): Boolean = settings.value.libraryPins.any { it.id == pinId }

fun MainViewModel.toggleLibraryPin(pin: LibraryPin) = editLibraryOrganization { current ->
    val pins = current.libraryPins
    when {
        pins.any { it.id == pin.id } -> LibraryEdit(
            current.copy(libraryPins = pins.filterNot { it.id == pin.id }),
            "已取消置顶「${pin.title}」",
        )
        pins.size >= MAX_LIBRARY_PINS -> LibraryEdit(current, "最多可置顶 $MAX_LIBRARY_PINS 项内容")
        else -> LibraryEdit(current.copy(libraryPins = pins + pin), "已置顶「${pin.title}」")
    }
}

fun MainViewModel.unpinLibraryItem(pinId: String) = editLibraryOrganization { current ->
    LibraryEdit(current.copy(libraryPins = current.libraryPins.filterNot { it.id == pinId }))
}

fun MainViewModel.updateLibraryPinTapAction(pinId: String, action: PinTapAction) = editLibraryOrganization { current ->
    LibraryEdit(current.copy(libraryPins = current.libraryPins.map { pin ->
        if (pin.id == pinId) pin.copy(tapAction = action) else pin
    }))
}

fun MainViewModel.executeLibraryPin(pin: LibraryPin) {
    viewModelScope.launch {
        pendingPinPlayback.remove(this@executeLibraryPin)?.cancel()
        if (pin.targetId.isBlank()) {
            showToast("无法打开此置顶内容")
            return@launch
        }
        when (pin.type) {
            LibraryPinType.LOCAL_PLAYLIST -> {
                if (playlists.value.none { it.id == pin.targetId }) {
                    unpinLibraryItem(pin.id)
                    showToast("置顶歌单已不存在，已自动移除")
                    return@launch
                }
                if (pin.tapAction == PinTapAction.OPEN) {
                    openLocalPlaylist(pin.targetId)
                } else {
                    val request = coroutineContext.job
                    pendingPinPlayback[this@executeLibraryPin] = request
                    try {
                        playPinnedPlaylist(pin)
                    } finally {
                        if (pendingPinPlayback[this@executeLibraryPin] === request) {
                            pendingPinPlayback.remove(this@executeLibraryPin)
                        }
                    }
                }
            }
            LibraryPinType.ONLINE_PLAYLIST, LibraryPinType.LEADERBOARD -> openRemotePin(pin)
        }
    }
}

private suspend fun MainViewModel.playPinnedPlaylist(pin: LibraryPin) {
    val tracks = try {
        withTimeoutOrNull(PLAYLIST_LOAD_TIMEOUT_MS) { repo.getPlaylistTracks(pin.targetId) }
    } catch (error: SQLiteException) {
        AppLogger.warn("LibraryOrganization", "读取置顶歌单失败 (${error.javaClass.simpleName})")
        showToast("读取置顶歌单失败")
        return
    }
    if (tracks == null) {
        showToast("读取置顶歌单超时")
        return
    }
    if (tracks.isEmpty()) {
        showToast("此歌单没有可播放的歌曲")
        return
    }
    val shuffle = pin.tapAction == PinTapAction.SHUFFLE
    if (!shuffle && player.state.value.playMode != PlayMode.ORDER) player.setPlayMode(PlayMode.ORDER)
    player.playList(tracks, sourceName = pin.title, shuffle = shuffle)
}

private fun MainViewModel.openRemotePin(pin: LibraryPin) {
    val source = pin.source?.takeIf { it in MusicSources.ONLINE }
    if (source == null) {
        showToast("无法打开此置顶内容：来源无效")
        return
    }
    if (pin.type == LibraryPinType.ONLINE_PLAYLIST) {
        openOnlineSongList(SongListItem(id = pin.targetId, name = pin.title, img = pin.coverUrl, source = source))
    } else {
        openLeaderboard(LeaderboardItem(
            id = pin.targetId,
            name = pin.title,
            bangid = pin.targetId,
            coverImg = pin.coverUrl,
            source = source,
        ))
    }
}

fun MainViewModel.createPlaylistFolder(name: String) {
    val trimmedName = name.trim()
    if (trimmedName.isEmpty()) {
        showToast("请输入文件夹名称")
        return
    }
    val folder = PlaylistFolder(UUID.randomUUID().toString(), trimmedName, createdAt = System.currentTimeMillis())
    editLibraryOrganization { current ->
        if (current.playlistFolders.hasFolderNamed(trimmedName)) {
            return@editLibraryOrganization LibraryEdit(current, "已存在同名文件夹")
        }
        LibraryEdit(current.copy(playlistFolders = current.playlistFolders + folder), "已创建文件夹「$trimmedName」")
    }
}

fun MainViewModel.renamePlaylistFolder(folderId: String, newName: String) {
    val trimmedName = newName.trim()
    if (trimmedName.isEmpty()) {
        showToast("请输入文件夹名称")
        return
    }
    editLibraryOrganization { current ->
        val folders = current.playlistFolders
        if (folders.hasFolderNamed(trimmedName, excludingId = folderId)) {
            return@editLibraryOrganization LibraryEdit(current, "已存在同名文件夹")
        }
        LibraryEdit(current.copy(playlistFolders = folders.map { folder ->
            if (folder.id == folderId) folder.copy(name = trimmedName) else folder
        }))
    }
}

fun MainViewModel.deletePlaylistFolder(folderId: String) = editLibraryOrganization { current ->
    LibraryEdit(current.copy(playlistFolders = current.playlistFolders.filterNot { it.id == folderId }))
}

fun MainViewModel.assignPlaylistToFolder(playlistId: String, folderId: String?) = editLibraryOrganization { current ->
    val folders = current.playlistFolders
    if (folderId != null && folders.none { it.id == folderId }) {
        return@editLibraryOrganization LibraryEdit(current, "文件夹不存在")
    }
    val updatedFolders = folders.map { folder ->
        if (folder.id == folderId && playlistId in folder.playlistIds) return@map folder
        val remaining = folder.playlistIds.filterNot { it == playlistId }
        folder.copy(playlistIds = if (folder.id == folderId) remaining + playlistId else remaining)
    }
    LibraryEdit(current.copy(playlistFolders = updatedFolders))
}

private fun List<PlaylistFolder>.hasFolderNamed(name: String, excludingId: String? = null): Boolean =
    any { it.id != excludingId && it.name.equals(name, ignoreCase = true) }

private data class LibraryEdit(val settings: AppSettings, val message: String? = null)

private fun MainViewModel.editLibraryOrganization(transform: (AppSettings) -> LibraryEdit) {
    viewModelScope.launch {
        try {
            var message: String? = null
            app.settingsStore.update { current ->
                val edit = transform(current)
                message = edit.message
                edit.settings
            }
            message?.let(::showToast)
        } catch (error: IOException) {
            AppLogger.warn("LibraryOrganization", "资料库设置保存失败 (${error.javaClass.simpleName})")
            showToast("资料库设置保存失败")
        }
    }
}
