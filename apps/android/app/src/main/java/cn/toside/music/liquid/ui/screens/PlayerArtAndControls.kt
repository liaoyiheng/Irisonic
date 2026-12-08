package cn.toside.music.liquid.ui.screens

import android.database.ContentObserver
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Log
import androidx.compose.animation.core.*
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.QueueMusic
import androidx.compose.material.icons.automirrored.rounded.VolumeDown
import androidx.compose.material.icons.automirrored.rounded.VolumeUp
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.data.model.PlayMode
import cn.toside.music.liquid.player.DefaultMeshPalette
import cn.toside.music.liquid.player.PlayerUiState
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.components.*
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.tabularNums
import kotlin.math.abs
import kotlin.math.roundToInt

@Composable
internal fun PlayerCoverStage(
    vm: MainViewModel,
    player: PlayerUiState,
    coverUrl: String?,
    activeEffectLabel: String?,
    onOpenAudioEffect: (() -> Unit)?,
    onToggleLyrics: () -> Unit = {},
    wide: Boolean = false,
    modifier: Modifier = Modifier,
) {
    BoxWithConstraints(modifier.fillMaxHeight().padding(horizontal = if (wide) 16.dp else 12.dp)) {
        val short = maxHeight < 330.dp
        val stackArtwork = !short || maxWidth < 205.dp
        val artworkSize = when {
            wide && !short -> minOf((maxWidth - 4.dp).coerceAtLeast(0.dp), maxHeight * 0.56f,
                (maxHeight - 210.dp).coerceAtLeast(100.dp))
            !short -> minOf((maxWidth - 8.dp).coerceAtLeast(0.dp), maxHeight * 0.49f,
                (maxHeight - 236.dp).coerceAtLeast(76.dp))
            stackArtwork -> minOf(maxWidth * 0.88f, (maxHeight - 256.dp).coerceAtLeast(76.dp))
            else -> minOf(maxWidth * 0.36f, (maxHeight - 158.dp).coerceIn(64.dp, 174.dp))
        }
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).heightIn(min = maxHeight)
                .padding(vertical = if (short) 4.dp else 8.dp),
            verticalArrangement = if (short) Arrangement.Center else Arrangement.SpaceBetween,
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            val togglePlay: () -> Unit = { if (player.currentTrack != null) vm.player.togglePlayPause() }
            if (stackArtwork) {
                PlayerArtwork(player, coverUrl, artworkSize, togglePlay, onToggleLyrics)
                PlayerTrackInfo(vm, player, compact = short, showMore = wide,
                    modifier = Modifier.padding(top = if (short) 8.dp else 10.dp))
            } else {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    PlayerArtwork(player, coverUrl, artworkSize, togglePlay, onToggleLyrics)
                    Spacer(Modifier.width(12.dp))
                    PlayerTrackInfo(vm, player, compact = true, modifier = Modifier.weight(1f))
                }
            }
            player.statusMessage?.takeIf(String::isNotBlank)?.let {
                Text(it, color = Color(0xFFFFD166), style = MaterialTheme.typography.labelMedium,
                    maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.fillMaxWidth())
            }
            PlayerScrubber(player, vm.player::seekTo, showTimes = true, activeEffectLabel, onOpenAudioEffect)
            if (wide && !short) WideFiveButtonTransport(vm, player, short) else FullTransport(vm, player, short)
            if (!short) PlayerVolumeSlider()
        }
    }
}

@Composable
private fun PlayerArtwork(
    player: PlayerUiState, coverUrl: String?, size: Dp, onTapPlayPause: () -> Unit, onSwipeLyrics: () -> Unit,
) {
    val scale by animateFloatAsState(if (player.isPlaying) 1f else 0.86f, LiquidMotion.springGentle(), label = "artworkScale")
    val ambient = player.meshColors.firstOrNull() ?: DefaultMeshPalette[0]
    val corners = minOf(24.dp, size * 0.13f)
    val shape = RoundedCornerShape(corners)
    val tapAction by rememberUpdatedState(onTapPlayPause)
    val swipeAction by rememberUpdatedState(onSwipeLyrics)
    val swipeThreshold = with(LocalDensity.current) { 48.dp.toPx() }
    CoverArt(
        url = coverUrl,
        contentDescription = player.currentTrack?.name?.let { "${it}的封面" },
        cornerRadius = corners,
        modifier = Modifier.size(size).graphicsLayer { scaleX = scale; scaleY = scale }
            .shadow(16.dp, shape, clip = false, ambientColor = ambient, spotColor = ambient)
            .border(0.6.dp, Color.White.copy(alpha = 0.21f), shape)
            .semantics { role = Role.Button; stateDescription = if (player.isPlaying) "播放中，轻点暂停" else "已暂停，轻点播放" }
            .pointerInput(Unit) { detectTapGestures(onTap = { tapAction() }) }
            .pointerInput(swipeThreshold) {
                var dragX = 0f
                detectHorizontalDragGestures(
                    onDragStart = { dragX = 0f },
                    onHorizontalDrag = { _, dx -> dragX += dx },
                    onDragEnd = { if (abs(dragX) >= swipeThreshold) swipeAction() },
                )
            },
    )
}

@Composable
private fun PlayerTrackInfo(
    vm: MainViewModel, player: PlayerUiState, compact: Boolean, showMore: Boolean = false, modifier: Modifier = Modifier,
) {
    val track = player.currentTrack
    Row(modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(track?.name ?: "未在播放", color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis,
                style = (if (compact) MaterialTheme.typography.titleMedium else MaterialTheme.typography.headlineSmall)
                    .copy(fontWeight = FontWeight.ExtraBold))
            if (track != null) {
                Text(listOf(track.singer.ifBlank { "未知艺人" }, track.albumName).filter(String::isNotBlank).joinToString(" · "),
                    style = if (compact) MaterialTheme.typography.bodySmall else MaterialTheme.typography.bodyMedium,
                    color = Color.White.copy(alpha = 0.78f), maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
        if (track != null && showMore) {
            WideTrackActionButtons(player.isFavorite, { vm.player.toggleCurrentFavorite() }, { vm.openTrackActions(track) })
        } else if (track != null) {
            LiquidFavoriteHeartButton(player.isFavorite, { vm.player.toggleCurrentFavorite() }, size = 48.dp,
                modifier = Modifier.semantics { selected = player.isFavorite; role = Role.Button })
        }
    }
}

@Composable
private fun PlayerQualityBadge(player: PlayerUiState, activeEffectLabel: String?, onClick: (() -> Unit)?) {
    // Only display resolved playback quality; avoid claiming FLAC/Hi-Res before actual audio URL resolution succeeds.
    val quality = player.activeQualityBadge.takeIf(String::isNotBlank)
    val effect = activeEffectLabel?.takeIf(String::isNotBlank)
    val label = when {
        player.isCrossfading -> "Mixing"
        quality == "无损" && effect != null -> "无损 · $effect"
        quality == "无损" -> "无损"
        else -> listOfNotNull(quality, effect).joinToString(" · ")
    }.ifBlank { if (onClick == null) return else "音效" }
    val showLosslessIcon = !player.isCrossfading && (quality == "无损" || quality?.contains("Hi-Res", ignoreCase = true) == true)
    var showQualityInfo by remember { mutableStateOf(false) }
    val handleClick: () -> Unit = {
        if (quality != null) showQualityInfo = true else onClick?.invoke()
    }
    Box(
        Modifier.padding(horizontal = 6.dp).widthIn(max = 176.dp).heightIn(min = 24.dp)
            .semantics { role = Role.Button; contentDescription = "音质与音效信息" }
            .liquidPress(onClick = handleClick),
        contentAlignment = Alignment.Center,
    ) {
        Row(
            Modifier.background(Color.White.copy(alpha = 0.14f), RoundedCornerShape(6.dp))
                .padding(horizontal = 7.dp, vertical = 2.5.dp),
            horizontalArrangement = Arrangement.spacedBy(4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (player.isCrossfading) MixingIndicator()
            else if (showLosslessIcon) {
                Icon(Icons.Rounded.GraphicEq, null, Modifier.size(12.dp), tint = Color.White.copy(alpha = 0.88f))
            }
            Text(label, color = Color.White.copy(alpha = 0.88f), maxLines = 1, overflow = TextOverflow.Ellipsis,
                style = MaterialTheme.typography.labelSmall.copy(fontSize = 10.sp, fontWeight = FontWeight.SemiBold))
        }
    }
    if (showQualityInfo) {
        val sourceLabel = player.activeSourceBadge.ifBlank {
            cn.toside.music.liquid.data.model.MusicSources.displayName(player.currentTrack?.source.orEmpty())
        }
        androidx.compose.material3.AlertDialog(
            onDismissRequest = { showQualityInfo = false },
            title = { Text("当前播放音质") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text("已解析音质：${quality ?: "标准"}", style = MaterialTheme.typography.bodyMedium)
                    Text("实际音源平台：$sourceLabel", style = MaterialTheme.typography.bodyMedium)
                    Text("当前音效：${effect ?: "原声关闭"}", style = MaterialTheme.typography.bodyMedium)
                }
            },
            confirmButton = {
                onClick?.let { openEffect ->
                    androidx.compose.material3.TextButton(onClick = { showQualityInfo = false; openEffect() }) { Text("调节音效") }
                }
            },
            dismissButton = { androidx.compose.material3.TextButton(onClick = { showQualityInfo = false }) { Text("关闭") } },
        )
    }
}

@Composable
private fun MixingIndicator() {
    val pulse = rememberInfiniteTransition(label = "qualityMixing").animateFloat(
        0.60f, 1f, infiniteRepeatable(tween(650), RepeatMode.Reverse), label = "mixingDotOpacity",
    )
    Box(Modifier.size(6.dp).graphicsLayer { alpha = pulse.value }
        .background(LocalLiquidColors.current.accent, CircleShape))
}

@Composable
private fun PlayerScrubber(
    player: PlayerUiState,
    onSeek: (Long) -> Unit,
    showTimes: Boolean,
    activeEffectLabel: String? = null,
    onOpenAudioEffect: (() -> Unit)? = null,
    modifier: Modifier = Modifier,
) {
    val duration = player.durationMs.coerceAtLeast(0L)
    val fraction = if (duration > 0) (player.positionMs.toFloat() / duration).coerceIn(0f, 1f) else 0f
    val seek: (Float) -> Unit = { if (duration > 0) onSeek((it.coerceIn(0f, 1f) * duration).toLong()) }
    key(player.currentTrack?.source, player.currentTrack?.id) {
        LiquidPlaybackScrubber(
            progress = fraction, onScrubbingChange = { _, _ -> }, onScrubFinished = seek,
            durationMs = duration.takeIf { showTimes }, positionMs = player.positionMs, showRemainingTime = true,
            centerBadge = if (showTimes) { { PlayerQualityBadge(player, activeEffectLabel, onOpenAudioEffect) } } else null,
            modifier = modifier.semantics {
                contentDescription = "播放进度"
                progressBarRangeInfo = ProgressBarRangeInfo(fraction, 0f..1f)
                stateDescription = "${formatMillis(player.positionMs)} / ${formatMillis(duration)}"
                if (duration > 0) setProgress { seek(it); true }
            },
        )
    }
}

@Composable
internal fun CompactPlayerControls(
    vm: MainViewModel,
    player: PlayerUiState,
    short: Boolean,
    veryShort: Boolean,
    activeEffectLabel: String? = null,
    onOpenAudioEffect: (() -> Unit)? = null,
    showVolumeSlider: Boolean = false,
) {
    if (veryShort) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            TransportButtons(vm, player, compact = true)
            Spacer(Modifier.width(12.dp))
            PlayerScrubber(player, vm.player::seekTo, showTimes = false, modifier = Modifier.weight(1f))
        }
    } else {
        Column(Modifier.fillMaxWidth().padding(horizontal = 24.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            PlayerScrubber(player, vm.player::seekTo, showTimes = !short, activeEffectLabel, onOpenAudioEffect)
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(32.dp, Alignment.CenterHorizontally),
                verticalAlignment = Alignment.CenterVertically) { TransportButtons(vm, player, compact = true) }
            if (showVolumeSlider && !short) PlayerVolumeSlider(trackHeight = 28.dp)
        }
    }
}

@Composable
private fun FullTransport(vm: MainViewModel, player: PlayerUiState, short: Boolean) {
    val track = player.currentTrack
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        PlayerIconButton(playModeIcon(player.playMode), "播放模式：${player.playMode.label}",
            modifier = Modifier.weight(1f), onClick = { cyclePlayerMode(vm) })
        TransportButtons(vm, player, compact = short, sideModifier = Modifier.weight(1f))
        PlayerAction(Modifier.weight(1f), enabled = track != null, onClick = { track?.let(vm::openAlternateSources) }) {
            Text("换源", color = playerButtonTint(track != null, false), style = MaterialTheme.typography.labelMedium)
        }
    }
}

@Composable
private fun TransportButtons(vm: MainViewModel, player: PlayerUiState, compact: Boolean, sideModifier: Modifier = Modifier.size(48.dp)) {
    val sideSize = if (compact) 34.dp else 36.dp
    val playSize = if (compact) 54.dp else 64.dp
    val busy = player.isBuffering || player.isResolvingUrl
    PlayerIconButton(Icons.Rounded.SkipPrevious, "上一首", modifier = sideModifier, iconSize = sideSize,
        enabled = player.queue.isNotEmpty(), onClick = vm.player::skipPrevious)
    val canPlay = player.currentTrack != null || player.queue.isNotEmpty()
    PlayerAction(Modifier.size(playSize).semantics {
        contentDescription = if (player.isResolvingUrl) "取消自动播放" else if (player.isPlaying) "暂停" else "播放"
        if (busy) stateDescription = "正在加载"
    }, enabled = canPlay, onClick = vm.player::togglePlayPause) {
        if (busy) {
            CircularProgressIndicator(Modifier.size(26.dp), color = Color.White, strokeWidth = 2.6.dp)
        } else {
            Icon(if (player.isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, null,
                Modifier.size(playSize * 0.66f), tint = if (canPlay) Color.White else playerButtonTint(false, false))
        }
    }
    PlayerIconButton(Icons.Rounded.SkipNext, "下一首", modifier = sideModifier, iconSize = sideSize,
        enabled = player.queue.isNotEmpty(), onClick = { vm.player.skipNext() })
}

@Composable
private fun PlayerVolumeSlider(trackHeight: Dp = 38.dp) {
    val context = LocalContext.current
    val preview = LocalInspectionMode.current
    val audio = remember(context, preview) {
        if (preview) null else runCatching { context.getSystemService(AudioManager::class.java) }.getOrNull()
    }
    var volume by remember(audio) { mutableStateOf(readMediaVolume(audio)) }
    var scrub by remember(audio) { mutableStateOf<Float?>(null) }
    val haptic = LocalHapticFeedback.current
    if (audio != null) {
        DisposableEffect(context, audio) {
            val resolver = context.contentResolver
            val observer = object : ContentObserver(Handler(Looper.getMainLooper())) {
                override fun onChange(selfChange: Boolean) {
                    if (scrub == null) volume = readMediaVolume(audio)
                }
            }
            val registered = runCatching { resolver.registerContentObserver(Settings.System.CONTENT_URI, true, observer) }
                .onFailure { Log.w("PlayerVolume", "Unable to observe media volume", it) }.isSuccess
            volume = readMediaVolume(audio)
            onDispose { if (registered) resolver.unregisterContentObserver(observer) }
        }
    }
    fun changeVolume(value: Float): Boolean {
        if (!value.isFinite() || audio == null || volume == null) return false
        val (current, max) = volume ?: return false
        val target = (value.coerceIn(0f, 1f) * max).roundToInt()
        if (target == current) return false
        return runCatching { audio.setStreamVolume(AudioManager.STREAM_MUSIC, target, 0) }
            .onFailure { Log.w("PlayerVolume", "Unable to change media volume", it) }
            .onSuccess {
                volume = target to max
                if (target == 0 || target == max) haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
            }.isSuccess
    }
    val dragging = scrub != null
    val fraction = (scrub ?: volume?.let { (current, max) -> current.toFloat() / max } ?: 0.7f).coerceIn(0f, 1f)
    val iconLift by animateFloatAsState(if (dragging) 1f else 0f, LiquidMotion.springSnappy(), label = "volumeIconLift")
    val barHeight by animateDpAsState(if (dragging) 8.dp else 4.dp, LiquidMotion.springSnappy(), label = "volumeBarHeight")
    Row(Modifier.fillMaxWidth().padding(horizontal = 4.dp), horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.CenterVertically) {
        VolumeIcon(Icons.AutoMirrored.Rounded.VolumeDown, iconLift)
        Box(
            Modifier.weight(1f).height(trackHeight).semantics {
                contentDescription = "媒体音量"
                val steps = ((volume?.second ?: 1) - 1).coerceAtLeast(0)
                progressBarRangeInfo = ProgressBarRangeInfo(fraction, 0f..1f, steps)
                if (volume != null) setProgress { changeVolume(it).also { volume = readMediaVolume(audio) } }
            }.then(if (volume != null) Modifier.audioTrackGesture(onValue = {
                scrub = it
                changeVolume(it)
            }, onEnd = {
                scrub = null
                volume = readMediaVolume(audio)
            }) else Modifier),
            contentAlignment = Alignment.CenterStart,
        ) {
            Box(Modifier.fillMaxWidth().height(barHeight).clip(CircleShape)
                .background(Color.White.copy(alpha = if (dragging) 0.30f else 0.20f))) {
                Box(Modifier.fillMaxHeight().fillMaxWidth(fraction.coerceAtLeast(0.01f)).clip(CircleShape)
                    .background(Color.White.copy(alpha = if (dragging) 0.96f else 0.86f)))
            }
        }
        VolumeIcon(Icons.AutoMirrored.Rounded.VolumeUp, iconLift)
    }
}

@Composable
private fun VolumeIcon(icon: ImageVector, lift: Float) {
    Icon(icon, null, Modifier.size(16.dp).graphicsLayer {
        scaleX = 1f + 0.12f * lift
        scaleY = scaleX
    }, tint = Color.White.copy(alpha = (0.58f + 0.32f * lift).coerceIn(0f, 1f)))
}

private fun readMediaVolume(audio: AudioManager?): Pair<Int, Int>? = audio?.let {
    runCatching {
        val max = it.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
        if (max <= 0 || it.isVolumeFixed) null
        else it.getStreamVolume(AudioManager.STREAM_MUSIC).coerceIn(0, max) to max
    }.getOrNull()
}

@Composable
internal fun PlayerUtilities(
    player: PlayerUiState, view: PlayerOverlayView, onSelect: (PlayerOverlayView) -> Unit,
    onComments: () -> Unit, onTimer: () -> Unit, onOpenAudioEffect: (() -> Unit)?, showLabels: Boolean,
) {
    val minutes = (player.sleepTimerRemainingSec + 59) / 60
    Row(Modifier.widthIn(max = 360.dp).then(if (showLabels) Modifier.fillMaxWidth() else Modifier),
        horizontalArrangement = if (showLabels) Arrangement.SpaceEvenly else Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically) {
        PlayerUtilityButton(Icons.Rounded.FormatQuote, "歌词", showLabels, selected = view == PlayerOverlayView.Lyrics) {
            onSelect(PlayerOverlayView.Lyrics)
        }
        PlayerUtilityButton(Icons.Rounded.ChatBubbleOutline, "评论", showLabels,
            enabled = player.currentTrack != null, onClick = onComments)
        if (onOpenAudioEffect != null) {
            PlayerUtilityButton(Icons.Rounded.Equalizer, "音效", showLabels, onClick = onOpenAudioEffect)
        }
        PlayerUtilityButton(Icons.Rounded.Timer, "定时", showLabels, selected = minutes > 0,
            status = "剩余 $minutes 分钟".takeIf { minutes > 0 }, visibleLabel = if (minutes > 0) "${minutes}m" else "定时",
            onClick = onTimer)
        PlayerUtilityButton(Icons.AutoMirrored.Rounded.QueueMusic, "队列", showLabels, selected = view == PlayerOverlayView.Queue) {
            onSelect(PlayerOverlayView.Queue)
        }
    }
}

@Composable
private fun PlayerUtilityButton(
    icon: ImageVector, label: String, showLabel: Boolean, selected: Boolean = false, enabled: Boolean = true,
    status: String? = null, visibleLabel: String = label, onClick: () -> Unit,
) {
    PlayerAction(Modifier.width(48.dp).semantics {
        if (!showLabel || visibleLabel != label) contentDescription = label
        this.selected = selected
        status?.let { stateDescription = it }
    }, chosen = selected, enabled = enabled, onClick = onClick) {
        val tint = playerButtonTint(enabled, selected)
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Icon(icon, contentDescription = null, modifier = Modifier.size(22.dp), tint = tint)
            if (showLabel) Text(visibleLabel, style = MaterialTheme.typography.labelSmall.tabularNums(), color = tint)
        }
    }
}

@Composable
internal fun PlayerIconButton(
    icon: ImageVector, label: String, modifier: Modifier = Modifier.size(48.dp), iconSize: Dp = 22.dp,
    glass: Boolean = false, enabled: Boolean = true, onClick: () -> Unit,
) {
    PlayerAction(modifier, glass = glass, enabled = enabled, onClick = onClick) {
        Icon(icon, label, Modifier.size(iconSize), tint = playerButtonTint(enabled, false))
    }
}

@Composable
internal fun PlayerAction(
    modifier: Modifier, glass: Boolean = false, enabled: Boolean = true, chosen: Boolean = false,
    actionRole: Role = Role.Button, onClick: () -> Unit, content: @Composable () -> Unit,
) {
    Box(modifier.heightIn(min = 48.dp).semantics { role = actionRole }.liquidPress(enabled = enabled, onClick = onClick),
        contentAlignment = Alignment.Center) {
        if (glass || chosen) {
            LiquidGlassSurface(
                modifier = Modifier.matchParentSize().padding(4.dp),
                shape = CircleShape,
                variant = LiquidGlassVariant.Clear,
                darkOverride = true,
                useBlur = false,
                tintOverride = Color.White.copy(alpha = if (chosen) 0.21f else 0.12f),
                brightMediaDimming = LocalBrightMediaBackdrop.current,
            ) {}
        }
        content()
    }
}

internal fun playerButtonTint(enabled: Boolean, selected: Boolean): Color = Color.White.copy(alpha = when {
    !enabled -> 0.38f
    selected -> 1f
    else -> 0.84f
})

internal fun cyclePlayerMode(vm: MainViewModel) {
    vm.player.cyclePlayMode()
    vm.showToast("播放模式：${vm.player.state.value.playMode.label}")
}

internal fun playModeIcon(mode: PlayMode): ImageVector = when (mode) {
    PlayMode.ORDER -> Icons.Rounded.Repeat
    PlayMode.SHUFFLE -> Icons.Rounded.Shuffle
    PlayMode.SINGLE -> Icons.Rounded.RepeatOne
    PlayMode.SINGLE_STOP -> Icons.Rounded.StopCircle
}
