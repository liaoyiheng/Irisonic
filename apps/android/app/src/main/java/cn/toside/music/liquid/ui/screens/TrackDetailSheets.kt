package cn.toside.music.liquid.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.ThumbUp
import androidx.compose.material.icons.rounded.Timer
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.data.model.CommentItem
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.MusicSources
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.components.CoverArt
import cn.toside.music.liquid.ui.components.LiquidSegmentedControl
import cn.toside.music.liquid.ui.components.bouncyClick
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.concentricRoundedShape
import cn.toside.music.liquid.ui.theme.tabularNums

private val CommentCardInset = 14.dp
private val AlternateRowInset = 12.dp
private val CommentAvatarRadius = 18.dp

@Composable
internal fun CommentsSheet(vm: MainViewModel) {
    val colors = LocalLiquidColors.current
    val state by vm.comments.collectAsState()
    val track = state.music ?: return

    TrackModalSheet(vm::closeComments) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .fillMaxHeight(0.82f)
                .padding(horizontal = TrackSheetInset),
        ) {
            Text(
                text = "歌曲评论",
                style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.Bold),
                color = colors.textPrimary,
            )
            Text(
                text = "${track.name} · ${track.singer} (${state.total})",
                style = MaterialTheme.typography.bodySmall,
                color = colors.textSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Spacer(Modifier.height(12.dp))

            LiquidSegmentedControl(
                items = listOf("热门评论", "最新评论"),
                selectedIndex = state.tabIndex,
                onSelect = { vm.switchCommentsTab(it) },
                modifier = Modifier.fillMaxWidth(),
            )
            Spacer(Modifier.height(12.dp))

            if (state.loading && state.comments.isEmpty()) {
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth(),
                    contentAlignment = Alignment.Center,
                ) {
                    CircularProgressIndicator(color = colors.accent, strokeWidth = 2.4.dp)
                }
            } else if (state.comments.isEmpty()) {
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth(),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = state.error ?: "暂无评论",
                        color = colors.textSecondary,
                    )
                }
            } else {
                LazyColumn(
                    modifier = Modifier.weight(1f),
                    contentPadding = PaddingValues(bottom = 28.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    itemsIndexed(state.comments, key = { idx, c -> "${c.id}_$idx" }) { idx, c ->
                        if (idx >= state.comments.lastIndex - 2 && state.page < state.maxPage && !state.loading) {
                            LaunchedEffect(state.comments.size) {
                                vm.loadMoreComments()
                            }
                        }
                        CommentCard(comment = c)
                    }
                    if (state.loading) {
                        item {
                            Box(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(vertical = 14.dp),
                                contentAlignment = Alignment.Center,
                            ) {
                                CircularProgressIndicator(
                                    modifier = Modifier.size(20.dp),
                                    color = colors.accent,
                                    strokeWidth = 2.dp,
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun CommentCard(comment: CommentItem) {
    val colors = LocalLiquidColors.current
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(TrackSheetItemShape)
            .background(colors.chipBackground)
            .padding(CommentCardInset),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            CoverArt(
                url = comment.avatar,
                contentDescription = comment.userName,
                cornerRadius = CommentAvatarRadius,
                modifier = Modifier.size(34.dp),
            )
            Spacer(Modifier.width(10.dp))
            Column(Modifier.weight(1f)) {
                Text(
                    text = comment.userName.ifBlank { "匿名乐迷" },
                    style = MaterialTheme.typography.labelLarge.copy(fontWeight = FontWeight.SemiBold),
                    color = colors.textPrimary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                if (comment.timeStr.isNotBlank()) {
                    Text(
                        text = comment.timeStr,
                        style = MaterialTheme.typography.labelSmall,
                        color = colors.textTertiary,
                    )
                }
            }
            if (comment.likedCount > 0) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(
                        imageVector = Icons.Rounded.ThumbUp,
                        contentDescription = null,
                        tint = colors.textTertiary,
                        modifier = Modifier.size(13.dp),
                    )
                    Spacer(Modifier.width(4.dp))
                    Text(
                        text = "${comment.likedCount}",
                        style = MaterialTheme.typography.labelSmall,
                        color = colors.textSecondary,
                    )
                }
            }
        }
        Spacer(Modifier.height(8.dp))
        Text(
            text = comment.text,
            style = MaterialTheme.typography.bodyMedium.copy(lineHeight = 21.sp),
            color = colors.textPrimary,
        )
        if (comment.reply.isNotEmpty()) {
            Spacer(Modifier.height(8.dp))
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(concentricRoundedShape(TrackSheetItemRadius, CommentCardInset, minimum = 6.dp))
                    .background(colors.background.copy(alpha = 0.55f))
                    .padding(10.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                comment.reply.take(3).forEach { r ->
                    Text(
                        text = "${r.userName}: ${r.text}",
                        style = MaterialTheme.typography.bodySmall.copy(lineHeight = 18.sp),
                        color = colors.textSecondary,
                    )
                }
            }
        }
    }
}

@Composable
internal fun AlternateSourcesSheet(vm: MainViewModel, track: MusicInfo) {
    val colors = LocalLiquidColors.current
    val candidates by vm.alternatesList.collectAsState()
    val loading by vm.alternatesLoading.collectAsState()

    TrackModalSheet(vm::closeAlternateSources) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(start = TrackSheetInset, end = TrackSheetInset, bottom = 28.dp),
        ) {
            Text(
                text = "跨平台换源",
                style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.Bold),
                color = colors.textPrimary,
            )
            Text(
                text = "为《${track.name}》查找其他平台可播版本",
                style = MaterialTheme.typography.bodySmall,
                color = colors.textSecondary,
            )
            Spacer(Modifier.height(14.dp))

            if (loading) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(180.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    CircularProgressIndicator(color = colors.accent, strokeWidth = 2.4.dp)
                }
            } else if (candidates.isEmpty()) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(vertical = 48.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text("未在其他平台找到匹配版本", color = colors.textSecondary)
                }
            } else {
                LazyColumn(
                    modifier = Modifier.fillMaxWidth(),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    items(candidates, key = { "${it.source}_${it.id}" }) { alt ->
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(TrackSheetItemShape)
                                .background(colors.chipBackground)
                                .bouncyClick {
                                    vm.closeAlternateSources()
                                    vm.player.playSingleTrack(alt, "换源播放")
                                }
                                .padding(AlternateRowInset),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Box(
                                modifier = Modifier
                                    .clip(concentricRoundedShape(TrackSheetItemRadius, AlternateRowInset))
                                    .background(colors.accentSoft)
                                    .padding(horizontal = 8.dp, vertical = 4.dp),
                            ) {
                                Text(
                                    text = MusicSources.displayName(alt.source),
                                    style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.Bold),
                                    color = colors.accent,
                                )
                            }
                            Spacer(Modifier.width(12.dp))
                            Column(Modifier.weight(1f)) {
                                Text(
                                    text = alt.name,
                                    style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold),
                                    color = colors.textPrimary,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                                Text(
                                    text = "${alt.singer} ${alt.interval ?: ""}".trim(),
                                    style = MaterialTheme.typography.labelSmall,
                                    color = colors.textSecondary,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                            Text(
                                text = alt.highestQualityBadge(),
                                style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.Bold),
                                color = colors.accent,
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
internal fun SleepTimerSheet(vm: MainViewModel) {
    val colors = LocalLiquidColors.current
    val playerState by vm.player.state.collectAsState()
    val options = listOf(15, 30, 45, 60, 90)
    val stopAtEnd = playerState.sleepAtTrackEnd

    TrackModalSheet(vm::closeSleepTimer) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(start = TrackSheetInset, end = TrackSheetInset, bottom = 28.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(
                    imageVector = Icons.Rounded.Timer,
                    contentDescription = null,
                    tint = colors.accent,
                    modifier = Modifier.size(22.dp),
                )
                Spacer(Modifier.width(8.dp))
                Text(
                    text = "定时停止播放",
                    style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.Bold),
                    color = colors.textPrimary,
                )
            }
            if (playerState.sleepTimerRemainingSec > 0) {
                val mins = playerState.sleepTimerRemainingSec / 60
                val secs = playerState.sleepTimerRemainingSec % 60
                Text(
                    text = "当前倒计时：%02d:%02d".format(mins, secs),
                    style = MaterialTheme.typography.bodySmall.tabularNums().copy(fontWeight = FontWeight.SemiBold),
                    color = colors.accent,
                    modifier = Modifier.padding(top = 4.dp),
                )
            }
            Spacer(Modifier.height(14.dp))

            options.forEach { min ->
                SleepTimerOption("$min 分钟后停止播放") {
                    vm.player.setSleepTimerMinutes(min)
                    vm.showToast("已设置 $min 分钟后停止播放")
                    vm.closeSleepTimer()
                }
            }
            if (playerState.currentTrack != null) {
                SleepTimerOption(
                    label = "播完本曲",
                    selected = stopAtEnd,
                ) {
                    vm.player.setSleepTimerAtTrackEnd()
                    vm.showToast("已设置播完本曲后停止播放")
                    vm.closeSleepTimer()
                }
            }
            SleepTimerOption("关闭定时", selected = playerState.sleepTimerRemainingSec == 0 && !stopAtEnd) {
                vm.player.setSleepTimerMinutes(0)
                vm.showToast("已关闭倒计时")
                vm.closeSleepTimer()
            }
        }
    }
}

@Composable
private fun SleepTimerOption(
    label: String,
    selected: Boolean = false,
    description: String? = null,
    onClick: () -> Unit,
) {
    val colors = LocalLiquidColors.current
    Row(
        modifier = Modifier.fillMaxWidth().clip(TrackSheetItemShape).bouncyClick(onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Column(Modifier.weight(1f)) {
            Text(
                text = label,
                style = MaterialTheme.typography.bodyLarge.copy(
                    fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium,
                ),
                color = if (selected) colors.accent else colors.textPrimary,
            )
            if (description != null) {
                Text(description, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
            }
        }
        if (selected) Icon(Icons.Rounded.Check, "当前已选", Modifier.size(18.dp), tint = colors.accent)
    }
}
