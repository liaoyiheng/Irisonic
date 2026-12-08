package cn.toside.music.liquid.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.PlaylistAdd
import androidx.compose.material.icons.automirrored.rounded.QueueMusic
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Block
import androidx.compose.material.icons.rounded.ChatBubbleOutline
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.DownloadDone
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.FavoriteBorder
import androidx.compose.material.icons.rounded.MoreHoriz
import androidx.compose.material.icons.rounded.MusicNote
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Share
import androidx.compose.material.icons.rounded.SwapHoriz
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import cn.toside.music.liquid.cloud.CloudShareTarget
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.MusicSources
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.downloadTrack
import cn.toside.music.liquid.ui.adaptive.LocalLiquidWindowClass
import cn.toside.music.liquid.ui.components.CoverArt
import cn.toside.music.liquid.ui.components.LiquidPopoverItem
import cn.toside.music.liquid.ui.components.LiquidPopoverMenu
import cn.toside.music.liquid.ui.components.SyncModalSheetSystemBars
import cn.toside.music.liquid.ui.components.bouncyClick
import cn.toside.music.liquid.ui.components.liquidRowPress
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.concentricCornerRadius
import cn.toside.music.liquid.ui.theme.concentricRoundedShape

private val SheetTopRadius = 28.dp
internal val TrackSheetInset = 20.dp
internal val TrackSheetItemRadius = concentricCornerRadius(SheetTopRadius, TrackSheetInset)
internal val TrackSheetItemShape = concentricRoundedShape(SheetTopRadius, TrackSheetInset)
private val PlaylistRowInset = 8.dp
private val PlaylistCoverRadius = concentricCornerRadius(TrackSheetItemRadius, PlaylistRowInset, minimum = 6.dp)
private val TrackPreviewCoverRadius = 10.dp
private val TrackActionInset = 16.dp

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun TrackModalSheet(onDismiss: () -> Unit, content: @Composable ColumnScope.() -> Unit) {
    val colors = LocalLiquidColors.current
    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.surfaceElevated,
        shape = RoundedCornerShape(topStart = SheetTopRadius, topEnd = SheetTopRadius),
    ) {
        SyncModalSheetSystemBars(darkSheetSurface = colors.isDark)
        content()
    }
}

@Composable
fun GlobalSheetsHost(vm: MainViewModel) {
    val actionTrack by vm.actionTrack.collectAsState()
    val pickerTrack by vm.playlistPickerTrack.collectAsState()
    val commentsState by vm.comments.collectAsState()
    val alternatesTrack by vm.findAlternatesTrack.collectAsState()
    val showSleepTimer by vm.showSleepTimer.collectAsState()

    actionTrack?.let { track ->
        TrackActionSheet(vm = vm, track = track)
    }
    pickerTrack?.let { track ->
        PlaylistPickerSheet(vm = vm, track = track)
    }
    if (commentsState.music != null) {
        CommentsSheet(vm = vm)
    }
    alternatesTrack?.let { track ->
        AlternateSourcesSheet(vm = vm, track = track)
    }
    if (showSleepTimer) {
        SleepTimerSheet(vm = vm)
    }
}

/** Anchored to the detail row's overflow button. Other callers keep the global scrollable sheet. */
@Composable
internal fun DetailTrackActionPopover(
    vm: MainViewModel,
    track: MusicInfo,
    onDismiss: () -> Unit,
) {
    val actions = trackActionItems(vm, track, onDismiss)
    val window = LocalLiquidWindowClass.current
    val density = LocalDensity.current
    // Keep the anchored menu compact and reserve the complete list for a scrollable sheet.
    val compactActions = actions.take(3) + actions.first { it.id == "comments" } + LiquidPopoverItem(
        id = "more",
        title = "全部曲目操作",
        icon = Icons.Rounded.MoreHoriz,
        showDividerAbove = true,
        onClick = { vm.openTrackActions(track) },
    )
    val comfortableWindow = window.heightDp >= 540.dp && density.fontScale < 1.25f
    LiquidPopoverMenu(
        expanded = true,
        onDismissRequest = onDismiss,
        alignment = Alignment.CenterEnd,
        width = (window.widthDp - 32.dp).coerceIn(160.dp, 258.dp),
        items = if (comfortableWindow) actions else compactActions,
    )
}

@Composable
private fun trackActionItems(
    vm: MainViewModel,
    track: MusicInfo,
    close: () -> Unit,
): List<LiquidPopoverItem> {
    val clipboard = LocalClipboardManager.current
    var isFav by remember(track.source, track.id) { mutableStateOf(false) }
    val isDownloaded = vm.downloadedTrackIds.collectAsState().value.contains(track.id)
    LaunchedEffect(track.source, track.id) {
        isFav = vm.repo.isFavorite(track.id)
    }
    return listOf(
        LiquidPopoverItem(id = "play", title = "立即播放", icon = Icons.Rounded.PlayArrow) {
            close()
            vm.player.playSingleTrack(track)
        },
        LiquidPopoverItem(id = "next", title = "下一首播放", icon = Icons.AutoMirrored.Rounded.QueueMusic) {
            vm.player.enqueueNext(track)
            vm.showToast("已加入下一首播放")
            close()
        },
        LiquidPopoverItem(
            id = "favorite",
            title = if (isFav) "取消喜爱" else "添加到我的喜爱",
            icon = if (isFav) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder,
            selected = isFav,
            showDividerAbove = true,
        ) {
            vm.toggleFavoriteTrack(track)
            close()
        },
        LiquidPopoverItem(id = "collect", title = "收藏到歌单", icon = Icons.AutoMirrored.Rounded.PlaylistAdd) {
            close()
            vm.openPlaylistPicker(track)
        },
        LiquidPopoverItem(id = "share_cloud", title = "分享给亲友", icon = Icons.Rounded.Share) {
            close()
            vm.openCloudShareSheet(CloudShareTarget.Track(track))
        },
        LiquidPopoverItem(
            id = "download",
            title = if (isDownloaded) "已下载（查看本地）" else "下载到本地",
            icon = if (isDownloaded) Icons.Rounded.DownloadDone else Icons.Rounded.Download,
            selected = isDownloaded,
        ) {
            if (isDownloaded) { close(); vm.openDownloads() } else { vm.downloadTrack(track); close() }
        },
        LiquidPopoverItem(id = "comments", title = "查看歌曲评论", icon = Icons.Rounded.ChatBubbleOutline) {
            close()
            vm.openComments(track)
        },
        LiquidPopoverItem(id = "alternate", title = "跨平台换源", icon = Icons.Rounded.SwapHoriz) {
            close()
            vm.openAlternateSources(track)
        },
        LiquidPopoverItem(id = "copy", title = "复制歌曲名与歌手", icon = Icons.Rounded.ContentCopy) {
            clipboard.setText(AnnotatedString("${track.name} - ${track.singer}"))
            vm.showToast("已复制到剪贴板")
            close()
        },
    ) + catalogTrackActionItems(vm, track, close) + listOf(
        LiquidPopoverItem(
            id = "dislike",
            title = "不喜欢这首歌",
            subtitle = "以后自动跳过",
            icon = Icons.Rounded.Block,
            destructive = true,
            showDividerAbove = true,
        ) {
            vm.addDislike(track)
            close()
        },
    )
}

@Composable
private fun TrackActionSheet(vm: MainViewModel, track: MusicInfo) {
    val colors = LocalLiquidColors.current
    val close = vm::closeTrackActions
    val actions = trackActionItems(vm, track, close)
    val actionRadius = concentricCornerRadius(SheetTopRadius, TrackActionInset)
    TrackModalSheet(close) {
        LazyColumn(
            modifier = Modifier.fillMaxWidth(),
            contentPadding = PaddingValues(start = TrackActionInset, end = TrackActionInset, bottom = 18.dp),
        ) {
            item(key = "track_preview") {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(start = 8.dp, end = 8.dp, bottom = 12.dp),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    CoverArt(url = track.picUrl, cornerRadius = TrackPreviewCoverRadius, modifier = Modifier.size(48.dp))
                    Column(Modifier.weight(1f)) {
                        Text(
                            text = track.name,
                            style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold),
                            color = colors.textPrimary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        Text(
                            text = "${track.singer.ifBlank { "未知艺人" }} · ${MusicSources.displayName(track.source)}",
                            style = MaterialTheme.typography.bodySmall,
                            color = colors.textSecondary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
                HorizontalDivider(color = colors.separator, thickness = 0.5.dp)
            }
            items(actions, key = { it.id }) { action ->
                if (action.showDividerAbove) {
                    HorizontalDivider(
                        color = colors.separator,
                        thickness = 0.5.dp,
                        modifier = Modifier.padding(start = 44.dp, end = 8.dp),
                    )
                }
                val tint = when {
                    action.destructive -> colors.destructive
                    action.selected || action.id == "play" -> colors.accent
                    else -> colors.textPrimary
                }
                Row(
                    modifier = Modifier.fillMaxWidth()
                        .heightIn(min = 48.dp)
                        .liquidRowPress(cornerRadius = actionRadius, haptic = true, onClick = action.onClick)
                        .padding(horizontal = 10.dp, vertical = 8.dp),
                    horizontalArrangement = Arrangement.spacedBy(14.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    action.icon?.let { Icon(it, null, tint = tint, modifier = Modifier.size(21.dp)) }
                    Column {
                        Text(action.title, style = MaterialTheme.typography.bodyLarge, color = tint)
                        action.subtitle?.let {
                            Text(it, style = MaterialTheme.typography.labelSmall, color = colors.textSecondary)
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun PlaylistPickerSheet(
    vm: MainViewModel,
    track: MusicInfo,
) {
    val colors = LocalLiquidColors.current
    val playlists by vm.playlists.collectAsState()
    var creating by remember { mutableStateOf(false) }
    var newName by remember { mutableStateOf("") }

    TrackModalSheet(vm::closePlaylistPicker) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(start = TrackSheetInset, end = TrackSheetInset, bottom = 28.dp),
        ) {
            Text(
                text = "收藏到歌单",
                style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.Bold),
                color = colors.textPrimary,
            )
            Text(
                text = "${track.name} - ${track.singer}",
                style = MaterialTheme.typography.bodySmall,
                color = colors.textSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Spacer(Modifier.height(14.dp))

            if (creating) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    OutlinedTextField(
                        value = newName,
                        onValueChange = { newName = it },
                        placeholder = { Text("输入新歌单名称") },
                        singleLine = true,
                        modifier = Modifier.weight(1f),
                        shape = TrackSheetItemShape,
                    )
                    Spacer(Modifier.width(8.dp))
                    TextButton(
                        onClick = {
                            if (newName.isNotBlank()) {
                                vm.createPlaylist(newName, initialTrack = track)
                                vm.closePlaylistPicker()
                            }
                        }
                    ) {
                        Text("创建", color = colors.accent, fontWeight = FontWeight.Bold)
                    }
                }
            } else {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(TrackSheetItemShape)
                        .background(colors.accentSoft)
                        .bouncyClick { creating = true }
                        .padding(horizontal = 14.dp, vertical = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Add,
                        contentDescription = null,
                        tint = colors.accent,
                        modifier = Modifier.size(20.dp),
                    )
                    Spacer(Modifier.width(10.dp))
                    Text(
                        text = "新建歌单并收藏",
                        style = MaterialTheme.typography.bodyLarge.copy(fontWeight = FontWeight.SemiBold),
                        color = colors.accent,
                    )
                }
            }

            Spacer(Modifier.height(10.dp))

            LazyColumn(
                modifier = Modifier.fillMaxWidth(),
                contentPadding = PaddingValues(vertical = 4.dp),
            ) {
                items(playlists, key = { it.id }) { pl ->
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(TrackSheetItemShape)
                            .bouncyClick {
                                vm.addTrackToPlaylist(pl.id, track, pl.name)
                                vm.closePlaylistPicker()
                            }
                            .padding(horizontal = PlaylistRowInset, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Box(
                            modifier = Modifier
                                .size(42.dp)
                                .clip(concentricRoundedShape(TrackSheetItemRadius, PlaylistRowInset, minimum = 6.dp))
                                .background(colors.chipBackground),
                            contentAlignment = Alignment.Center,
                        ) {
                            if (!pl.coverUrl.isNullOrBlank()) {
                                CoverArt(
                                    url = pl.coverUrl,
                                    contentDescription = pl.name,
                                    cornerRadius = PlaylistCoverRadius,
                                    modifier = Modifier.size(42.dp),
                                )
                            } else {
                                Icon(
                                    imageVector = Icons.Rounded.MusicNote,
                                    contentDescription = null,
                                    tint = colors.accent,
                                    modifier = Modifier.size(20.dp),
                                )
                            }
                        }
                        Spacer(Modifier.width(12.dp))
                        Column(Modifier.weight(1f)) {
                            Text(
                                text = pl.name,
                                style = MaterialTheme.typography.bodyLarge.copy(fontWeight = FontWeight.Medium),
                                color = colors.textPrimary,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Text(
                                text = "${pl.trackCount} 首歌曲",
                                style = MaterialTheme.typography.labelSmall,
                                color = colors.textSecondary,
                            )
                        }
                    }
                }
            }
        }
    }
}
