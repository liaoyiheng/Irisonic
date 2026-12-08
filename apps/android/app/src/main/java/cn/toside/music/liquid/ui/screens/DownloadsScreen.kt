package cn.toside.music.liquid.ui.screens

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.QueueMusic
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.data.model.DownloadRecord
import cn.toside.music.liquid.data.model.DownloadStatus
import cn.toside.music.liquid.engine.DownloadStorage
import cn.toside.music.liquid.ui.*
import cn.toside.music.liquid.ui.adaptive.LocalTopBarClearance
import cn.toside.music.liquid.ui.components.*
import cn.toside.music.liquid.ui.theme.LiquidTypeScale
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.concentricRoundedShape
import cn.toside.music.liquid.ui.theme.tabularNums

private val BannerRadius = 18.dp
private val BannerInset = 12.dp
private val BannerGradient = listOf(Color(0xFF0A84FF), Color(0xFF32ADE6))

@Composable
internal fun LibraryDownloadsBanner(
    downloads: List<DownloadRecord>,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = LocalLiquidColors.current
    val completedCount = remember(downloads) { downloads.count { it.isCompleted } }
    val activeCount = remember(downloads) { downloads.count { it.isActive } }
    val failedCount = remember(downloads) { downloads.count { it.status == DownloadStatus.FAILED } }
    val subtitle = when {
        completedCount > 0 && activeCount > 0 -> "共 $completedCount 首 · $activeCount 首下载中"
        activeCount > 0 -> "$activeCount 首下载中 · 完成后可离线播放"
        completedCount > 0 && failedCount > 0 -> "共 $completedCount 首 · $failedCount 首失败"
        completedCount > 0 -> "共 $completedCount 首 · 离线免流本地播放"
        failedCount > 0 -> "$failedCount 首下载失败 · 点击查看"
        else -> "离线免流 · 优先播放本地文件"
    }
    Row(
        modifier = modifier.fillMaxWidth().clip(RoundedCornerShape(BannerRadius)).background(colors.surfaceElevated)
            .liquidRowPress(cornerRadius = BannerRadius, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = BannerInset),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(
            Modifier.size(44.dp).clip(concentricRoundedShape(BannerRadius, BannerInset))
                .background(Brush.linearGradient(BannerGradient)),
            contentAlignment = Alignment.Center,
        ) {
            if (activeCount > 0) {
                CircularProgressIndicator(
                    modifier = Modifier.size(26.dp), color = Color.White, strokeWidth = 2.2.dp,
                    trackColor = Color.White.copy(alpha = 0.28f), strokeCap = StrokeCap.Round,
                )
                Icon(Icons.Rounded.ArrowDownward, null, Modifier.size(13.dp), tint = Color.White)
            } else {
                Icon(Icons.Rounded.DownloadDone, null, Modifier.size(22.dp), tint = Color.White)
            }
        }
        Column(Modifier.weight(1f)) {
            Text("已下载", style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.SemiBold),
                color = colors.textPrimary, maxLines = 1)
            Text(subtitle, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary,
                maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        if (completedCount > 0 || activeCount > 0) {
            Box(Modifier.clip(CircleShape).background(if (activeCount > 0) colors.accentSoft else colors.chipBackground)
                .padding(horizontal = 9.dp, vertical = 3.dp)) {
                Text(
                    if (activeCount > 0) "$activeCount 进行中" else "$completedCount",
                    style = MaterialTheme.typography.labelSmall.tabularNums().copy(fontWeight = FontWeight.SemiBold),
                    color = if (activeCount > 0) colors.accent else colors.textSecondary,
                )
            }
        }
        Icon(Icons.Rounded.ChevronRight, null, Modifier.size(20.dp), tint = colors.textTertiary)
    }
}

@Composable
fun DownloadsScreen(vm: MainViewModel, bottomClearanceDp: Float, modifier: Modifier = Modifier) {
    val downloads by vm.downloads.collectAsState()
    val settings by vm.settings.collectAsState()
    val playerState by vm.player.state.collectAsState()
    val completed = remember(downloads) { downloads.filter { it.isCompleted }.sortedByDescending { it.updatedAt } }
    val queueItems = remember(downloads) { downloads.filterNot { it.isCompleted }.sortedByDescending { it.updatedAt } }
    val failedCount = remember(queueItems) {
        queueItems.count { it.status == DownloadStatus.FAILED || it.status == DownloadStatus.CANCELED }
    }
    val hasActive = remember(queueItems) { queueItems.any { it.isActive } }
    val dirLabel = settings.downloadDirLabel.ifBlank { DownloadStorage.defaultDisplayLabel() }

    var userSwitchedTab by rememberSaveable { mutableStateOf(false) }
    var selectedTab by rememberSaveable { mutableIntStateOf(if (completed.isEmpty() && hasActive) 1 else 0) }
    LaunchedEffect(completed.isEmpty(), hasActive, userSwitchedTab) {
        if (!userSwitchedTab && completed.isEmpty() && hasActive) selectedTab = 1
    }

    StandardPage(modifier = modifier, maxContentWidth = 860.dp) { _, _ ->
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(top = LocalTopBarClearance.current + 6.dp, bottom = bottomClearanceDp.dp + 20.dp)) {
            item("top-bar") { DownloadsTopBar(failedCount > 0, vm::closeDetail, vm::retryAllFailedDownloads) }
            item("segments") {
                LiquidSegmentedControl(
                    items = listOf("已完成 (${completed.size})", "下载队列 (${queueItems.size})"),
                    selectedIndex = selectedTab,
                    onSelect = { selectedTab = it; userSwitchedTab = true },
                    modifier = Modifier.fillMaxWidth().padding(top = 6.dp, bottom = 14.dp),
                )
            }
            if (selectedTab == 0) {
                completedDownloadItems(vm, completed, dirLabel, playerState.currentTrack?.id, playerState.isPlaying)
            } else {
                queueDownloadItems(vm, queueItems, failedCount > 0)
            }
        }
    }
}

private fun LazyListScope.completedDownloadItems(
    vm: MainViewModel,
    completed: List<DownloadRecord>,
    dirLabel: String,
    currentTrackId: String?,
    isPlaying: Boolean,
) {
    val tracks = completed.map { it.track }
    val totalBytes = completed.sumOf { it.totalBytes.coerceAtLeast(0L) }
    item("completed-header") {
        DownloadsPlaybackHeader(
            hasTracks = tracks.isNotEmpty(), dirLabel = dirLabel, totalBytes = totalBytes,
            onPlayAll = { vm.player.playList(tracks, 0, "已下载", shuffle = false) },
            onShuffleAll = { vm.player.playList(tracks, 0, "已下载", shuffle = true) },
        )
    }
    if (completed.isEmpty()) {
        item("completed-empty") { DownloadsEmptyState(isQueue = false) }
        return
    }
    itemsIndexed(completed, key = { _, r -> r.trackId }) { idx, record ->
        val isCurrent = currentTrackId == record.track.id
        CompletedDownloadRow(
            record = record, isCurrent = isCurrent, isPlaying = isPlaying, showDivider = idx < completed.lastIndex,
            onClick = { if (isCurrent) vm.player.togglePlayPause() else vm.player.playList(tracks, idx, "已下载") },
            onEnqueueNext = { vm.player.enqueueNext(record.track); vm.showToast("已加入下一首播放") },
            onOpenActions = { vm.openTrackActions(record.track) },
            onDeleteWithFile = { vm.deleteDownload(record.trackId, deleteFile = true) },
            onRemoveRecordOnly = { vm.deleteDownload(record.trackId, deleteFile = false) },
        )
    }
}

private fun LazyListScope.queueDownloadItems(vm: MainViewModel, queueItems: List<DownloadRecord>, hasFailed: Boolean) {
    if (hasFailed) item("queue-actions") { QueueActionsBar(vm::retryAllFailedDownloads, vm::clearFailedDownloads) }
    if (queueItems.isEmpty()) {
        item("queue-empty") { DownloadsEmptyState(isQueue = true) }
        return
    }
    items(queueItems, key = { it.trackId }) { record ->
        QueueDownloadCard(
            record = record,
            onCancel = { vm.cancelDownload(record.trackId) },
            onRetry = { vm.retryDownload(record.trackId) },
            onRemove = { vm.deleteDownload(record.trackId, deleteFile = false) },
            modifier = Modifier.padding(vertical = 5.dp),
        )
    }
}

@Composable
private fun DownloadsTopBar(showRetryAll: Boolean, onBack: () -> Unit, onRetryAll: () -> Unit) {
    val colors = LocalLiquidColors.current
    Row(Modifier.fillMaxWidth().padding(vertical = 6.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        GlassCircleIconButton(onBack, size = 40.dp, variant = LiquidGlassVariant.Regular, refractionEnabled = true) {
            Icon(Icons.AutoMirrored.Rounded.ArrowBack, "返回", Modifier.size(20.dp), tint = colors.textPrimary)
        }
        Text("已下载", style = MaterialTheme.typography.headlineMedium.copy(fontWeight = FontWeight.Bold),
            color = colors.textPrimary, modifier = Modifier.weight(1f), maxLines = 1)
        if (showRetryAll) {
            GlassCircleIconButton(onRetryAll, size = 40.dp, variant = LiquidGlassVariant.Regular) {
                Icon(Icons.Rounded.Replay, "重试全部失败", Modifier.size(20.dp), tint = colors.accent)
            }
        }
    }
}

@Composable
private fun DownloadsPlaybackHeader(
    hasTracks: Boolean, dirLabel: String, totalBytes: Long, onPlayAll: () -> Unit, onShuffleAll: () -> Unit,
) {
    val colors = LocalLiquidColors.current
    val circleBg = if (colors.isDark) Color.White.copy(alpha = 0.14f) else Color.Black.copy(alpha = 0.08f)
    val circleBorder = if (colors.isDark) Color.White.copy(alpha = 0.18f) else Color.White.copy(alpha = 0.65f)
    val shuffleTint = if (colors.isDark) Color.White.copy(alpha = if (hasTracks) 0.94f else 0.36f)
        else colors.textPrimary.copy(alpha = if (hasTracks) 0.92f else 0.34f)
    Column(Modifier.fillMaxWidth().padding(bottom = 12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Box(
                Modifier.size(46.dp).semantics { role = Role.Button; contentDescription = "随机播放" }
                    .liquidPress(enabled = hasTracks, pressedScale = 0.94f, shape = CircleShape, onClick = onShuffleAll)
                    .clip(CircleShape).background(circleBg).border(0.7.dp, circleBorder, CircleShape),
                contentAlignment = Alignment.Center,
            ) { Icon(Icons.Rounded.Shuffle, null, Modifier.size(20.dp), tint = shuffleTint) }
            Box(
                Modifier.weight(1f).height(46.dp).semantics { role = Role.Button; contentDescription = "播放全部" }
                    .liquidPress(enabled = hasTracks, pressedScale = 0.96f, shape = CircleShape, onClick = onPlayAll)
                    .clip(CircleShape).background(colors.accent.copy(alpha = if (hasTracks) 1f else 0.45f)),
                contentAlignment = Alignment.Center,
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Rounded.PlayArrow, null, Modifier.size(22.dp), tint = Color.White)
                    Spacer(Modifier.width(5.dp))
                    Text("播放全部", color = Color.White,
                        style = LiquidTypeScale.headline.copy(fontWeight = FontWeight.Bold), maxLines = 1)
                }
            }
        }
        Row(Modifier.fillMaxWidth().padding(horizontal = 4.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
            Icon(Icons.Rounded.FolderOpen, null, Modifier.size(14.dp), tint = colors.textTertiary)
            Text("存储目录：$dirLabel", style = MaterialTheme.typography.labelSmall, color = colors.textSecondary,
                maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
            if (totalBytes > 0L) {
                Text(DownloadStorage.formatByteSize(totalBytes),
                    style = MaterialTheme.typography.labelSmall.tabularNums(), color = colors.textTertiary)
            }
        }
    }
}

@Composable
private fun CompletedDownloadRow(
    record: DownloadRecord, isCurrent: Boolean, isPlaying: Boolean, showDivider: Boolean,
    onClick: () -> Unit, onEnqueueNext: () -> Unit, onOpenActions: () -> Unit,
    onDeleteWithFile: () -> Unit, onRemoveRecordOnly: () -> Unit,
) {
    val colors = LocalLiquidColors.current
    var menuOpen by remember(record.trackId) { mutableStateOf(false) }
    val sizeText = if (record.totalBytes > 0L) DownloadStorage.formatByteSize(record.totalBytes) else ""
    Column(Modifier.fillMaxWidth()) {
        Row(
            modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp))
                .background(if (isCurrent) colors.accentSoft else Color.Transparent)
                .liquidRowPress(cornerRadius = 12.dp, onLongClick = { menuOpen = true }, onClick = onClick)
                .padding(horizontal = 8.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(11.dp),
        ) {
            DownloadTrackMetaRow(record, isCurrent, isPlaying, sizeText, Modifier.weight(1f))
            Box {
                DownloadActionIcon(Icons.Rounded.MoreHoriz, "更多操作", colors.textSecondary) { menuOpen = true }
                LiquidPopoverMenu(
                    expanded = menuOpen, onDismissRequest = { menuOpen = false }, alignment = Alignment.CenterEnd, width = 208.dp,
                    items = listOf(
                        LiquidPopoverItem("next", "下一首播放", icon = Icons.AutoMirrored.Rounded.QueueMusic, onClick = onEnqueueNext),
                        LiquidPopoverItem("actions", "歌曲操作", icon = Icons.Rounded.MoreHoriz, onClick = onOpenActions),
                        LiquidPopoverItem("delete-all", "删除本地文件与记录", icon = Icons.Rounded.DeleteOutline,
                            destructive = true, showDividerAbove = true, onClick = onDeleteWithFile),
                        LiquidPopoverItem("remove-only", "仅移除记录", icon = Icons.Rounded.Close, onClick = onRemoveRecordOnly),
                    ),
                )
            }
        }
        if (showDivider) HorizontalDivider(Modifier.padding(start = 63.dp, end = 8.dp), 0.5.dp, colors.separator)
    }
}

@Composable
private fun QueueActionsBar(onRetryAll: () -> Unit, onClearFailed: () -> Unit) {
    val colors = LocalLiquidColors.current
    Row(Modifier.fillMaxWidth().padding(bottom = 8.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
        QueuePillAction(Icons.Rounded.Replay, "重试全部失败", colors.accent, colors.accentSoft, onRetryAll)
        QueuePillAction(Icons.Rounded.DeleteSweep, "清空失败记录", colors.textSecondary, colors.chipBackground, onClearFailed)
    }
}

@Composable
private fun QueuePillAction(icon: ImageVector, label: String, tint: Color, bg: Color, onClick: () -> Unit) {
    Row(
        Modifier.clip(CircleShape).background(bg).liquidPress(pressedScale = 0.96f, shape = CircleShape, onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 7.dp),
        Arrangement.spacedBy(5.dp), Alignment.CenterVertically,
    ) {
        Icon(icon, null, Modifier.size(15.dp), tint = tint)
        Text(label, style = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.SemiBold), color = tint)
    }
}

@Composable
private fun QueueDownloadCard(
    record: DownloadRecord, onCancel: () -> Unit, onRetry: () -> Unit, onRemove: () -> Unit, modifier: Modifier = Modifier,
) {
    val colors = LocalLiquidColors.current
    Column(
        modifier = modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(colors.surfaceElevated).padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(11.dp)) {
            DownloadTrackMetaRow(record, isCurrent = false, isPlaying = false, trailingLabel = "", Modifier.weight(1f))
            if (record.isActive) {
                DownloadActionIcon(Icons.Rounded.Close, "取消下载", colors.textSecondary, onCancel)
            } else {
                Row(horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                    DownloadActionIcon(Icons.Rounded.Replay, "重试下载", colors.accent, onRetry)
                    DownloadActionIcon(Icons.Rounded.DeleteOutline, "移除记录", colors.textSecondary, onRemove)
                }
            }
        }
        QueueStatusSection(record)
    }
}

@Composable
private fun QueueStatusSection(record: DownloadRecord) {
    val colors = LocalLiquidColors.current
    val animatedProgress by animateFloatAsState(record.progress.coerceIn(0f, 1f), tween(180), label = "dl_progress")
    when (record.status) {
        DownloadStatus.DOWNLOADING -> {
            val percent = (record.progress.coerceIn(0f, 1f) * 100f).toInt()
            val sizeText = when {
                record.totalBytes > 0L ->
                    "${DownloadStorage.formatByteSize(record.downloadedBytes)} / ${DownloadStorage.formatByteSize(record.totalBytes)}"
                record.downloadedBytes > 0L -> DownloadStorage.formatByteSize(record.downloadedBytes)
                else -> "正在连接..."
            }
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                Text("下载中 · $percent%", style = MaterialTheme.typography.labelSmall.tabularNums(), color = colors.accent)
                Text(sizeText, style = MaterialTheme.typography.labelSmall.tabularNums(), color = colors.textSecondary)
            }
            val barModifier = Modifier.fillMaxWidth().height(5.dp).clip(CircleShape)
            if (record.totalBytes > 0L) {
                LinearProgressIndicator(
                    progress = { animatedProgress }, modifier = barModifier, color = colors.accent,
                    trackColor = colors.chipBackground, strokeCap = StrokeCap.Round, drawStopIndicator = {},
                )
            } else {
                LinearProgressIndicator(
                    modifier = barModifier, color = colors.accent,
                    trackColor = colors.chipBackground, strokeCap = StrokeCap.Round,
                )
            }
        }
        DownloadStatus.QUEUED -> Text("等待下载...", style = MaterialTheme.typography.labelSmall, color = colors.textSecondary)
        DownloadStatus.FAILED -> Text(
            record.errorMessage?.takeIf { it.isNotBlank() } ?: "下载失败，请点击重试",
            style = MaterialTheme.typography.labelSmall, color = colors.destructive, maxLines = 2, overflow = TextOverflow.Ellipsis,
        )
        DownloadStatus.CANCELED -> Text("已取消，点击右侧按钮可重新下载", style = MaterialTheme.typography.labelSmall, color = colors.textSecondary)
        DownloadStatus.COMPLETED -> Text("已下载完成", style = MaterialTheme.typography.labelSmall, color = colors.success)
    }
}

@Composable
private fun DownloadTrackMetaRow(
    record: DownloadRecord, isCurrent: Boolean, isPlaying: Boolean, trailingLabel: String, modifier: Modifier = Modifier,
) {
    val colors = LocalLiquidColors.current
    val badge = record.qualityBadge.ifBlank { record.track.highestQualityBadge() }
    Row(modifier, Arrangement.spacedBy(11.dp), Alignment.CenterVertically) {
        Box(Modifier.size(44.dp).clip(RoundedCornerShape(8.dp)), contentAlignment = Alignment.Center) {
            CoverArt(record.track.picUrl, Modifier.fillMaxSize(), 8.dp, record.track.name, decodeSizePx = 160, crossfade = false)
            if (isCurrent) {
                Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.46f)))
                PlayingEqualizer(isPlaying = isPlaying, color = Color.White)
            }
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(record.track.name, style = MaterialTheme.typography.bodyLarge,
                fontWeight = if (isCurrent) FontWeight.Bold else FontWeight.SemiBold,
                color = if (isCurrent) colors.accent else colors.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(record.track.singer.ifBlank { "未知艺人" }, style = MaterialTheme.typography.bodySmall,
                    color = colors.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
                Box(Modifier.clip(RoundedCornerShape(5.dp)).background(colors.accentSoft).padding(horizontal = 5.dp, vertical = 1.dp)) {
                    Text(badge, style = MaterialTheme.typography.labelSmall.copy(fontSize = 10.sp, fontWeight = FontWeight.Bold),
                        color = colors.accent, maxLines = 1)
                }
                if (trailingLabel.isNotEmpty()) {
                    Text(trailingLabel, style = MaterialTheme.typography.labelSmall.tabularNums(), color = colors.textTertiary, maxLines = 1)
                }
            }
        }
    }
}

@Composable
private fun DownloadActionIcon(icon: ImageVector, description: String, tint: Color, onClick: () -> Unit) {
    Box(
        Modifier.size(36.dp).clip(CircleShape).liquidPress(pressedScale = 0.88f, shape = CircleShape, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) { Icon(icon, description, Modifier.size(20.dp), tint = tint) }
}

@Composable
private fun DownloadsEmptyState(isQueue: Boolean) {
    val colors = LocalLiquidColors.current
    Column(Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 52.dp),
        Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
        Box(Modifier.size(56.dp).clip(RoundedCornerShape(16.dp)).background(colors.surfaceElevated), Alignment.Center) {
            Icon(if (isQueue) Icons.Rounded.ArrowDownward else Icons.Rounded.DownloadDone, null, Modifier.size(26.dp), tint = colors.textTertiary)
        }
        Text(if (isQueue) "下载队列为空" else "暂无已下载歌曲",
            style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.SemiBold), color = colors.textPrimary)
        Text(
            if (isQueue) "新加入的下载任务会在这里实时展示进度" else "可在歌单、榜单详情页点击 ↓ 按钮，或在歌曲菜单中选择「下载到本地」",
            style = MaterialTheme.typography.bodySmall, color = colors.textSecondary, textAlign = TextAlign.Center,
        )
    }
}
