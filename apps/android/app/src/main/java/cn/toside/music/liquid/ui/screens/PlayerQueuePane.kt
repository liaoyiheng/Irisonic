package cn.toside.music.liquid.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.DeleteSweep
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.KeyboardArrowUp
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.player.PlayerUiState
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.components.CoverArt
import cn.toside.music.liquid.ui.components.PlayingEqualizer
import cn.toside.music.liquid.ui.components.bouncyClick
import cn.toside.music.liquid.ui.theme.tabularNums

private val QueueRowShape = RoundedCornerShape(14.dp)
private val QueueThumbShape = RoundedCornerShape(10.dp)
private val QueueTrackInset = 8.dp

@Composable
internal fun PlayerQueueStage(vm: MainViewModel, player: PlayerUiState, veryShort: Boolean) {
    val queue = player.queue
    val listState = rememberLazyListState(initialFirstVisibleItemIndex = player.queueIndex.coerceIn(0, queue.lastIndex.coerceAtLeast(0)))
    Column(Modifier.fillMaxSize().padding(horizontal = 16.dp)) {
        QueueHeader(vm, player, veryShort)
        if (queue.isEmpty()) {
            PlayerPanelEmpty("播放队列为空", Modifier.weight(1f))
        } else {
            LazyColumn(
                state = listState,
                modifier = Modifier.weight(1f).queueEdgeFade(),
                contentPadding = PaddingValues(top = 8.dp, bottom = 22.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                itemsIndexed(queue, key = { index, item -> "${item.source}_${item.id}_$index" }) { index, item ->
                    QueueTrackRow(
                        item = item,
                        current = index == player.queueIndex,
                        playing = player.isPlaying,
                        onPlay = { vm.player.playTrackAtIndex(index) },
                        onMoveUp = if (index > 0) ({ vm.player.moveQueueIndex(index, -1) }) else null,
                        onMoveDown = if (index < queue.lastIndex) ({ vm.player.moveQueueIndex(index, 1) }) else null,
                        onRemove = { vm.player.removeFromQueue(index) },
                    )
                }
            }
        }
    }
}

@Composable
private fun QueueHeader(vm: MainViewModel, player: PlayerUiState, veryShort: Boolean) {
    val count = "共 ${player.queue.size} 首"
    Row(Modifier.fillMaxWidth().padding(bottom = if (veryShort) 2.dp else 4.dp),
        horizontalArrangement = Arrangement.spacedBy(2.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f).padding(start = 4.dp)) {
            Text(
                text = if (veryShort) "待播清单 · $count" else "待播清单",
                style = (if (veryShort) MaterialTheme.typography.titleMedium else MaterialTheme.typography.titleLarge)
                    .copy(fontWeight = FontWeight.Bold).tabularNums(),
                color = Color.White,
                modifier = Modifier.semantics { heading() },
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (!veryShort) {
                Text("${player.queueSourceName} · $count", style = MaterialTheme.typography.labelMedium.tabularNums(),
                    color = Color.White.copy(alpha = 0.68f), maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
        PlayerIconButton(playModeIcon(player.playMode), "播放模式：${player.playMode.label}",
            glass = true, onClick = { cyclePlayerMode(vm) })
        PlayerIconButton(Icons.Rounded.DeleteSweep, "清空队列", glass = true, enabled = player.queue.isNotEmpty(),
            onClick = { vm.player.clearQueue() })
    }
}

@Composable
private fun QueueTrackRow(
    item: MusicInfo,
    current: Boolean,
    playing: Boolean,
    onPlay: () -> Unit,
    onMoveUp: (() -> Unit)?,
    onMoveDown: (() -> Unit)?,
    onRemove: () -> Unit,
) {
    val rowSurface = if (current) {
        Modifier.clip(QueueRowShape).background(Color.White.copy(alpha = 0.14f))
            .border(0.5.dp, Color.White.copy(alpha = 0.20f), QueueRowShape)
    } else Modifier.clip(QueueRowShape)
    Row(Modifier.fillMaxWidth().then(rowSurface), verticalAlignment = Alignment.CenterVertically) {
        Row(
            Modifier.weight(1f).semantics { selected = current; onClick(label = "播放 ${item.name}", action = null) }
                .bouncyClick(pressedScale = 0.98f, onClick = onPlay)
                .padding(start = QueueTrackInset, end = 4.dp, top = 7.dp, bottom = 7.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(Modifier.size(46.dp).clip(QueueThumbShape).border(0.5.dp, Color.White.copy(alpha = 0.14f), QueueThumbShape)) {
                CoverArt(item.picUrl, contentDescription = null, cornerRadius = 0.dp, placeholderSeed = item.id,
                    modifier = Modifier.fillMaxSize())
                if (current) {
                    Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.45f)),
                        contentAlignment = Alignment.Center) { PlayingEqualizer(isPlaying = playing, color = Color.White) }
                }
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(item.name, style = MaterialTheme.typography.bodyLarge.copy(
                    fontWeight = if (current) FontWeight.Bold else FontWeight.Medium),
                    color = if (current) Color.White else Color.White.copy(alpha = 0.94f),
                    maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(item.singer.ifBlank { "未知艺人" }, style = MaterialTheme.typography.bodySmall,
                    color = Color.White.copy(alpha = if (current) 0.78f else 0.62f),
                    maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            item.interval?.takeIf(String::isNotBlank)?.let { duration ->
                Text(duration, style = MaterialTheme.typography.labelMedium.tabularNums(),
                    color = Color.White.copy(alpha = if (current) 0.76f else 0.56f))
            }
        }
        PlayerIconButton(Icons.Rounded.KeyboardArrowUp, "上移 ${item.name}", Modifier.size(44.dp),
            iconSize = 18.dp, enabled = onMoveUp != null, onClick = { onMoveUp?.invoke() })
        PlayerIconButton(Icons.Rounded.KeyboardArrowDown, "下移 ${item.name}", Modifier.size(44.dp),
            iconSize = 18.dp, enabled = onMoveDown != null, onClick = { onMoveDown?.invoke() })
        QueueRemoveButton(trackName = item.name, onRemove = onRemove)
    }
}

@Composable
private fun QueueRemoveButton(trackName: String, onRemove: () -> Unit) {
    PlayerAction(modifier = Modifier.size(44.dp), onClick = onRemove) {
        Icon(Icons.Rounded.Close, contentDescription = "从队列移除 $trackName",
            modifier = Modifier.size(16.dp), tint = Color.White.copy(alpha = 0.38f))
    }
}

private fun Modifier.queueEdgeFade(): Modifier = graphicsLayer(compositingStrategy = CompositingStrategy.Offscreen)
    .drawWithContent {
        drawContent()
        drawRect(Brush.verticalGradient(0f to Color.Transparent, 0.05f to Color.Black,
            0.88f to Color.Black, 1f to Color.Transparent), blendMode = BlendMode.DstIn)
    }

@Composable
internal fun PlayerPanelEmpty(text: String, modifier: Modifier = Modifier) {
    Box(modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
        Text(text, style = MaterialTheme.typography.titleMedium, color = Color.White.copy(alpha = 0.75f))
    }
}
