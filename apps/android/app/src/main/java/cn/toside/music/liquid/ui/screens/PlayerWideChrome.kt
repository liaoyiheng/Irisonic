package cn.toside.music.liquid.ui.screens

import androidx.compose.animation.*
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.QueueMusic
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import cn.toside.music.liquid.data.model.PlayMode
import cn.toside.music.liquid.player.AudioOutputDevice
import cn.toside.music.liquid.player.PlayerUiState
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.components.*

private val WideHighlightShape = RoundedCornerShape(10.dp)
private val WideDarkInk = Color(0xFF14161A)

@Composable
internal fun WidePlayerTopGrabber(onDismiss: () -> Unit, modifier: Modifier = Modifier) {
    Box(modifier.fillMaxWidth().height(24.dp), contentAlignment = Alignment.Center) {
        Box(
            Modifier.requiredSize(width = 72.dp, height = 48.dp)
                .semantics { role = Role.Button; contentDescription = "收起播放页" }
                .liquidPress(pressedScale = 1.08f, highlightAlpha = 0f, onClick = onDismiss),
            contentAlignment = Alignment.Center,
        ) {
            Box(Modifier.size(width = 42.dp, height = 4.5.dp).background(Color.White.copy(alpha = 0.42f), CircleShape))
        }
    }
}

@Composable
internal fun WideTrackActionButtons(isFavorite: Boolean, onToggleFavorite: () -> Unit, onOpenMore: () -> Unit) {
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
        LiquidFavoriteHeartButton(
            isFavorite, onToggleFavorite, size = 38.dp, iconSize = 20.dp,
            modifier = Modifier.semantics { selected = isFavorite; role = Role.Button },
        )
        Box(
            Modifier.size(38.dp).clip(CircleShape)
                .background(Color.White.copy(alpha = 0.14f), CircleShape)
                .semantics { role = Role.Button; contentDescription = "更多操作" }
                .liquidPress(onClick = onOpenMore),
            contentAlignment = Alignment.Center,
        ) {
            Icon(Icons.Rounded.MoreVert, null, Modifier.size(20.dp), tint = Color.White.copy(alpha = 0.88f))
        }
    }
}

@Composable
internal fun WideFiveButtonTransport(vm: MainViewModel, player: PlayerUiState, compact: Boolean) {
    val sideSize = if (compact) 32.dp else 38.dp
    val playSize = if (compact) 54.dp else 66.dp
    val busy = player.isBuffering || player.isResolvingUrl
    val canPlay = player.currentTrack != null || player.queue.isNotEmpty()
    val shuffleActive = player.playMode == PlayMode.SHUFFLE
    val repeatActive = player.playMode == PlayMode.SINGLE || player.playMode == PlayMode.SINGLE_STOP
    val repeatIcon = when (player.playMode) {
        PlayMode.SINGLE -> Icons.Rounded.RepeatOne
        PlayMode.SINGLE_STOP -> Icons.Rounded.StopCircle
        else -> Icons.Rounded.Repeat
    }
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        WideTransportModeButton(Icons.Rounded.Shuffle, "随机播放", shuffleActive, Modifier.weight(1f)) {
            val next = if (shuffleActive) PlayMode.ORDER else PlayMode.SHUFFLE
            vm.player.setPlayMode(next); vm.showToast("播放模式：${next.label}")
        }
        PlayerIconButton(Icons.Rounded.SkipPrevious, "上一首", Modifier.weight(1f), sideSize,
            enabled = player.queue.isNotEmpty(), onClick = vm.player::skipPrevious)
        PlayerAction(Modifier.size(playSize).semantics {
            contentDescription = if (player.isResolvingUrl) "取消自动播放" else if (player.isPlaying) "暂停" else "播放"
            if (busy) stateDescription = "正在加载"
        }, enabled = canPlay, onClick = vm.player::togglePlayPause) {
            if (busy) CircularProgressIndicator(Modifier.size(28.dp), color = Color.White, strokeWidth = 2.8.dp)
            else Icon(if (player.isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, null,
                Modifier.size(playSize * 0.68f), tint = if (canPlay) Color.White else playerButtonTint(false, false))
        }
        PlayerIconButton(Icons.Rounded.SkipNext, "下一首", Modifier.weight(1f), sideSize,
            enabled = player.queue.isNotEmpty(), onClick = { vm.player.skipNext() })
        WideTransportModeButton(repeatIcon, "播放模式：${player.playMode.label}", repeatActive, Modifier.weight(1f)) {
            val next = if (repeatActive) PlayMode.ORDER else PlayMode.SINGLE
            vm.player.setPlayMode(next); vm.showToast("播放模式：${next.label}")
        }
    }
}

@Composable
private fun WideTransportModeButton(
    icon: ImageVector, label: String, active: Boolean, modifier: Modifier, onClick: () -> Unit,
) {
    val bg by animateColorAsState(Color.White.copy(alpha = if (active) 0.24f else 0f), LiquidMotion.springSnappy(), label = "wideModeBg")
    val tint by animateColorAsState(Color.White.copy(alpha = if (active) 1f else 0.72f), LiquidMotion.springSnappy(), label = "wideModeTint")
    Box(
        modifier.heightIn(min = 48.dp)
            .semantics { role = Role.Button; contentDescription = label; selected = active }
            .liquidPress(shape = WideHighlightShape, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Box(Modifier.size(36.dp).clip(WideHighlightShape).background(bg), contentAlignment = Alignment.Center) {
            Icon(icon, null, Modifier.size(22.dp), tint = tint)
        }
    }
}

@Composable
internal fun WidePlayerBottomBar(
    player: PlayerUiState, view: PlayerOverlayView, split: Boolean,
    outputDevice: AudioOutputDevice,
    hasTranslation: Boolean, hasRoma: Boolean, showTranslation: Boolean, showRoma: Boolean,
    onSelect: (PlayerOverlayView) -> Unit, onComments: () -> Unit, onTimer: () -> Unit,
    onOpenAudioEffect: (() -> Unit)?, onOpenOutputSwitcher: () -> Unit,
    onToggleTranslation: () -> Unit, onToggleRoma: () -> Unit,
) {
    val minutes = (player.sleepTimerRemainingSec + 59) / 60
    val timerStatus = "剩余 $minutes 分钟".takeIf { minutes > 0 }
    val hasTrack = player.currentTrack != null
    AnimatedContent(
        targetState = split, modifier = Modifier.fillMaxWidth(),
        transitionSpec = { fadeIn(LiquidMotion.springGentle()) togetherWith fadeOut(LiquidMotion.springSnappy()) },
        label = "widePlayerBottomBar",
    ) { isSplit ->
        if (!isSplit) {
            WideCenteredBottomBar(
                outputDevice, hasTrack, minutes > 0, timerStatus,
                onSelect, onComments, onTimer, onOpenAudioEffect, onOpenOutputSwitcher,
            )
        } else {
            WideSplitBottomBar(
                view, outputDevice, hasTrack, minutes > 0, timerStatus, hasTranslation, hasRoma, showTranslation, showRoma,
                onSelect, onComments, onTimer, onOpenAudioEffect, onOpenOutputSwitcher, onToggleTranslation, onToggleRoma,
            )
        }
    }
}

@Composable
private fun WideCenteredBottomBar(
    outputDevice: AudioOutputDevice, hasTrack: Boolean, timerActive: Boolean, timerStatus: String?,
    onSelect: (PlayerOverlayView) -> Unit, onComments: () -> Unit, onTimer: () -> Unit,
    onOpenAudioEffect: (() -> Unit)?, onOpenOutputSwitcher: () -> Unit,
) {
    BoxWithConstraints(Modifier.fillMaxWidth().padding(horizontal = 24.dp)) {
        val compactChip = maxWidth < 740.dp
        AudioOutputRouteChip(outputDevice, compact = compactChip, onClick = onOpenOutputSwitcher, modifier = Modifier.align(Alignment.CenterStart))
        Row(
            Modifier.align(Alignment.Center),
            horizontalArrangement = Arrangement.spacedBy(if (compactChip) 6.dp else 18.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            WideBottomIconButton(Icons.Rounded.FormatQuote, "歌词") { onSelect(PlayerOverlayView.Lyrics) }
            WideBottomIconButton(Icons.Rounded.ChatBubbleOutline, "评论", enabled = hasTrack, onClick = onComments)
            onOpenAudioEffect?.let { WideBottomIconButton(Icons.Rounded.Equalizer, "音效", onClick = it) }
            WideBottomIconButton(Icons.Rounded.Timer, "定时", selected = timerActive, status = timerStatus, onClick = onTimer)
            WideBottomIconButton(Icons.AutoMirrored.Rounded.QueueMusic, "队列") { onSelect(PlayerOverlayView.Queue) }
        }
    }
}

@Composable
private fun WideSplitBottomBar(
    view: PlayerOverlayView, outputDevice: AudioOutputDevice, hasTrack: Boolean, timerActive: Boolean, timerStatus: String?,
    hasTranslation: Boolean, hasRoma: Boolean, showTranslation: Boolean, showRoma: Boolean,
    onSelect: (PlayerOverlayView) -> Unit, onComments: () -> Unit, onTimer: () -> Unit,
    onOpenAudioEffect: (() -> Unit)?, onOpenOutputSwitcher: () -> Unit,
    onToggleTranslation: () -> Unit, onToggleRoma: () -> Unit,
) {
    BoxWithConstraints(Modifier.fillMaxWidth().padding(horizontal = 24.dp)) {
        val compactChip = maxWidth < 740.dp
        Row(
            Modifier.align(Alignment.CenterStart),
            horizontalArrangement = Arrangement.spacedBy(if (compactChip) 4.dp else 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            AudioOutputRouteChip(outputDevice, compact = compactChip, onClick = onOpenOutputSwitcher)
            onOpenAudioEffect?.let { WideBottomIconButton(Icons.Rounded.Equalizer, "音效", onClick = it) }
            WideBottomIconButton(Icons.Rounded.Timer, "定时", selected = timerActive, status = timerStatus, onClick = onTimer)
            WideBottomIconButton(Icons.Rounded.ChatBubbleOutline, "评论", enabled = hasTrack, onClick = onComments)
        }
        if (view == PlayerOverlayView.Lyrics && (hasTranslation || hasRoma)) {
            Row(Modifier.align(Alignment.Center), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                if (hasTranslation) WideTranslatePill("译", "歌词翻译", showTranslation, onToggleTranslation)
                if (hasRoma) WideTranslatePill("音", "歌词音译", showRoma, onToggleRoma)
            }
        }
        Row(Modifier.align(Alignment.CenterEnd), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            WideBottomIconButton(Icons.Rounded.FormatQuote, "歌词", selected = view == PlayerOverlayView.Lyrics, brightPill = true) { onSelect(PlayerOverlayView.Lyrics) }
            WideBottomIconButton(Icons.AutoMirrored.Rounded.QueueMusic, "队列", selected = view == PlayerOverlayView.Queue, brightPill = true) { onSelect(PlayerOverlayView.Queue) }
        }
    }
}

@Composable
private fun WideBottomIconButton(
    icon: ImageVector, label: String, selected: Boolean = false, enabled: Boolean = true,
    brightPill: Boolean = false, status: String? = null, onClick: () -> Unit,
) {
    val bgAlpha = if (selected && brightPill) 0.86f else if (selected) 0.22f else 0f
    val bg by animateColorAsState(Color.White.copy(alpha = bgAlpha), LiquidMotion.springSnappy(), label = "wideBarBg")
    val tint = if (selected && brightPill) WideDarkInk else playerButtonTint(enabled, selected)
    Box(
        Modifier.size(48.dp)
            .semantics { role = Role.Button; contentDescription = label; this.selected = selected; status?.let { stateDescription = it } }
            .liquidPress(enabled = enabled, shape = WideHighlightShape, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Box(Modifier.size(38.dp).clip(WideHighlightShape).background(bg), contentAlignment = Alignment.Center) {
            Icon(icon, null, Modifier.size(22.dp), tint = tint)
        }
    }
}

@Composable
private fun WideTranslatePill(label: String, description: String, active: Boolean, onClick: () -> Unit) {
    val bg by animateColorAsState(Color.White.copy(alpha = if (active) 0.86f else 0.14f), LiquidMotion.springSnappy(), label = "wideTrBg")
    val border by animateColorAsState(Color.White.copy(alpha = if (active) 0.45f else 0.24f), LiquidMotion.springSnappy(), label = "wideTrBorder")
    val ink by animateColorAsState(if (active) WideDarkInk else Color.White.copy(alpha = 0.86f), LiquidMotion.springSnappy(), label = "wideTrInk")
    Box(
        Modifier.heightIn(min = 48.dp).widthIn(min = 48.dp)
            .semantics { role = Role.Button; selected = active; contentDescription = description }
            .liquidPress(shape = WideHighlightShape, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Box(
            Modifier.height(34.dp).widthIn(min = 42.dp).clip(WideHighlightShape)
                .background(bg).border(0.6.dp, border, WideHighlightShape).padding(horizontal = 12.dp),
            contentAlignment = Alignment.Center,
        ) {
            Text(label, color = ink, style = MaterialTheme.typography.labelLarge.copy(fontWeight = FontWeight.Bold))
        }
    }
}
