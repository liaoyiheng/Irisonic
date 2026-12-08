package cn.toside.music.liquid.ui.components

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateOffsetAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.QueueMusic
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.Lyrics
import androidx.compose.material.icons.rounded.OpenInFull
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Repeat
import androidx.compose.material.icons.rounded.RepeatOne
import androidx.compose.material.icons.rounded.Shuffle
import androidx.compose.material.icons.rounded.SkipNext
import androidx.compose.material.icons.rounded.SkipPrevious
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.PlayMode
import cn.toside.music.liquid.player.PlayerUiState
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import kotlin.math.abs

@Composable
internal fun LiquidMiniPlayerCapsule(
    playerState: PlayerUiState,
    onMiniPlayerClick: () -> Unit,
    onTogglePlay: () -> Unit,
    onSkipNext: () -> Unit,
    onSwipeNext: () -> Unit,
    onSwipePrevious: () -> Unit,
    immersiveTint: Color?,
    modifier: Modifier = Modifier,
    inline: Boolean = false,
    wide: Boolean = false,
    height: Dp = 56.dp,
    compactCollapsed: Boolean = false,
    onOpenQueue: (() -> Unit)? = null,
    onOpenAudioEffect: (() -> Unit)? = null,
    onToggleShuffle: (() -> Unit)? = null,
    onCyclePlayMode: (() -> Unit)? = null,
    onOpenLyrics: (() -> Unit)? = null,
) {
    val track = playerState.currentTrack ?: return
    val colors = LocalLiquidColors.current
    val immersive = immersiveTint != null
    val glassTint = immersiveTint?.let { lerp(Color(0xD6141620), it.copy(alpha = 1f), 0.36f).copy(alpha = 0.84f) }
    val animatedTint by animateColorAsState(glassTint ?: colors.glassTint, LiquidMotion.springFluid(), label = "mini_player_tint")
    val primary = if (immersive) colors.immersiveTextPrimary else colors.textPrimary
    val secondary = if (immersive) colors.immersiveTextSecondary else colors.textSecondary
    val halo = if (immersive || colors.isDark) Color(0x33FFFFFF) else Color(0x1A000000)
    val wideLayout = wide && !compactCollapsed
    val openPlayer = Modifier.liquidPress(pressedScale = 0.975f, onClick = onMiniPlayerClick)
    val gesture = miniPlayerSwipe(track.id, !compactCollapsed, onMiniPlayerClick, onSwipeNext, onSwipePrevious)

    LiquidGlassSurface(
        shape = CircleShape,
        variant = LiquidGlassVariant.Regular,
        refractionEnabled = true,
        darkOverride = true.takeIf { immersive },
        tintOverride = animatedTint.takeIf { immersive },
        modifier = modifier.fillMaxWidth().height(height).then(gesture)
            .then(if (wideLayout) Modifier else openPlayer),
    ) {
        val progressTrack = if (immersive) colors.immersiveDivider else colors.divider
        BoxWithConstraints(Modifier.fillMaxSize()) {
            val showPlayModes = maxWidth >= WidePlayModesMinWidth
            Row(
                modifier = Modifier.fillMaxSize().padding(horizontal = if (wideLayout) 14.dp else 10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                if (wideLayout) WidePlaybackControls(
                    playerState, primary, halo, onSwipePrevious, onTogglePlay, onSkipNext,
                    onToggleShuffle.takeIf { showPlayModes }, onCyclePlayMode.takeIf { showPlayModes },
                )
                MiniTrackInfo(
                    track, playerState, wideLayout, compactCollapsed, primary, secondary,
                    lyricTint = if (immersive) Color(0xFFFF6E87) else colors.accent,
                    progressTrack = progressTrack,
                    modifier = Modifier.weight(1f).then(if (wideLayout) openPlayer else Modifier)
                        .padding(horizontal = if (wideLayout) 10.dp else 0.dp),
                )
                if (wideLayout) {
                    WideMiniPlayerTools(primary, halo, onOpenLyrics, onOpenQueue, onOpenAudioEffect, onMiniPlayerClick)
                } else {
                    MiniPlayPause(playerState, primary, halo, onTogglePlay)
                    if (!inline && !compactCollapsed) {
                        MiniControl(Icons.Rounded.SkipNext, "下一首", primary, halo, onSkipNext)
                    }
                }
            }
            if (!wideLayout && !compactCollapsed) MiniPlayerProgress(
                playerState, progressTrack, colors.accent,
                modifier = Modifier.align(Alignment.BottomCenter).padding(horizontal = 22.dp),
                height = 1.8.dp,
            )
        }
    }
}

private val WidePlayModesMinWidth = 440.dp

@Composable
private fun WidePlaybackControls(
    state: PlayerUiState,
    tint: Color,
    halo: Color,
    onPrevious: () -> Unit,
    onTogglePlay: () -> Unit,
    onNext: () -> Unit,
    onToggleShuffle: (() -> Unit)?,
    onCyclePlayMode: (() -> Unit)?,
) {
    val accent = LocalLiquidColors.current.accent
    if (onToggleShuffle != null) {
        val enabled = state.playMode == PlayMode.SHUFFLE
        MiniControl(Icons.Rounded.Shuffle, if (enabled) "关闭随机播放" else "开启随机播放",
            if (enabled) accent else tint, halo, onToggleShuffle)
    }
    MiniControl(Icons.Rounded.SkipPrevious, "上一首", tint, halo, onPrevious)
    MiniPlayPause(state, tint, halo, onTogglePlay)
    MiniControl(Icons.Rounded.SkipNext, "下一首", tint, halo, onNext)
    if (onCyclePlayMode != null) {
        val icon = if (state.playMode == PlayMode.SINGLE) Icons.Rounded.RepeatOne else Icons.Rounded.Repeat
        MiniControl(icon, "切换播放模式 · ${state.playMode.label}",
            if (state.playMode == PlayMode.ORDER) tint else accent, halo, onCyclePlayMode)
    }
}

@Composable
private fun MiniTrackInfo(
    track: MusicInfo,
    state: PlayerUiState,
    wide: Boolean,
    collapsed: Boolean,
    primary: Color,
    secondary: Color,
    lyricTint: Color,
    progressTrack: Color,
    modifier: Modifier = Modifier,
) {
    Row(modifier.fillMaxHeight(), verticalAlignment = Alignment.CenterVertically) {
        CoverArt(
            url = state.resolvedCoverUrl ?: track.picUrl,
            cornerRadius = 10.dp,
            placeholderSeed = track.id,
            modifier = Modifier.size(38.dp),
        )
        Column(Modifier.weight(1f).padding(start = 10.dp, end = 4.dp)) {
            Text(
                track.name, color = primary, fontSize = 13.5.sp,
                fontWeight = if (wide) FontWeight.Bold else FontWeight.SemiBold,
                maxLines = 1, overflow = TextOverflow.Ellipsis,
            )
            if (wide) {
                WideMiniSubtitle(track.singer, state.activeQualityBadge, secondary)
                MiniPlayerProgress(state, progressTrack, LocalLiquidColors.current.accent, Modifier.padding(top = 3.dp))
            } else if (!collapsed) {
                CompactMiniSubtitle(track.singer, state, secondary, lyricTint)
            }
        }
    }
}

@Composable
private fun WideMiniSubtitle(singer: String, quality: String, tint: Color) {
    val colors = LocalLiquidColors.current
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(
            singer.ifBlank { "未知歌手" }, color = tint, fontSize = 11.sp,
            maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false),
        )
        if (quality.isNotBlank()) {
            Text(
                quality, color = colors.accent, style = MaterialTheme.typography.labelSmall,
                maxLines = 1, overflow = TextOverflow.Ellipsis,
                modifier = Modifier.padding(start = 6.dp).background(colors.accentSoft, CircleShape)
                    .padding(horizontal = 5.dp),
            )
        }
    }
}

@Composable
private fun CompactMiniSubtitle(singer: String, state: PlayerUiState, tint: Color, lyricTint: Color) {
    val lyric = state.lyrics.getOrNull(state.activeLyricIndex)?.text?.takeIf { state.isPlaying && it.isNotBlank() }
    val fallback = listOf(singer.ifBlank { "未知歌手" }, state.activeQualityBadge).filter { it.isNotBlank() }
        .joinToString(" · ")
    AnimatedContent(
        targetState = lyric?.let { it to lyricTint } ?: (fallback to tint),
        transitionSpec = { fadeIn(tween(220)) togetherWith fadeOut(tween(160)) },
        label = "mini_player_subtitle",
    ) { (line, color) ->
        Text(line, color = color, fontSize = 11.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
private fun WideMiniPlayerTools(
    tint: Color,
    halo: Color,
    onOpenLyrics: (() -> Unit)?,
    onOpenQueue: (() -> Unit)?,
    onOpenAudioEffect: (() -> Unit)?,
    onOpenPlayer: () -> Unit,
) {
    if (onOpenLyrics != null) MiniControl(Icons.Rounded.Lyrics, "歌词", tint, halo, onOpenLyrics)
    if (onOpenQueue != null) {
        MiniControl(Icons.AutoMirrored.Rounded.QueueMusic, "播放队列", tint, halo, onOpenQueue)
    } else {
        MiniControl(Icons.Rounded.OpenInFull, "打开播放页", tint, halo, onOpenPlayer)
    }
    if (onOpenAudioEffect != null) MiniControl(Icons.Rounded.GraphicEq, "音效", tint, halo, onOpenAudioEffect)
}

@Composable
private fun MiniControl(icon: ImageVector, label: String, tint: Color, halo: Color, onClick: () -> Unit) {
    LiquidPlaybackControlButton(
        icon = icon, contentDescription = label, onClick = onClick,
        iconSize = 23.dp, buttonSize = 40.dp, haloSize = 36.dp,
        tint = tint, haloColor = halo, animateIconChange = false,
    )
}

@Composable
private fun MiniPlayPause(state: PlayerUiState, tint: Color, halo: Color, onClick: () -> Unit) {
    LiquidPlaybackControlButton(
        icon = if (state.isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow,
        contentDescription = if (state.isPlaying) "暂停" else "播放",
        onClick = onClick, iconSize = 25.dp, buttonSize = 40.dp, haloSize = 38.dp,
        tint = tint, haloColor = halo, isLoading = state.isResolvingUrl || state.isBuffering,
        loadingTint = LocalLiquidColors.current.accent,
    )
}

@Composable
private fun MiniPlayerProgress(
    state: PlayerUiState, trackColor: Color, fillColor: Color, modifier: Modifier, height: Dp = 2.dp,
) {
    val progress = if (state.durationMs > 0L) (state.positionMs.toFloat() / state.durationMs).coerceIn(0f, 1f) else 0f
    Box(modifier.fillMaxWidth().height(height).clip(CircleShape).background(trackColor)) {
        Box(Modifier.fillMaxHeight().fillMaxWidth(progress).clip(CircleShape).background(fillColor))
    }
}

private enum class MiniSwipe { Horizontal, Up }

@Composable
private fun miniPlayerSwipe(
    trackId: String,
    expandOnSwipe: Boolean,
    onOpen: () -> Unit,
    onNext: () -> Unit,
    onPrevious: () -> Unit,
): Modifier {
    val open by rememberUpdatedState(onOpen)
    val next by rememberUpdatedState(onNext)
    val previous by rememberUpdatedState(onPrevious)
    val haptic = LocalHapticFeedback.current
    var dragOffset by remember { mutableStateOf<Offset?>(null) }
    val settledOffset by animateOffsetAsState(
        targetValue = dragOffset ?: Offset.Zero,
        animationSpec = if (dragOffset != null) snap() else LiquidMotion.prototypeTween(LiquidMotion.DockCapsuleTransitionMs),
        label = "mini_player_swipe_offset",
    )

    return Modifier
        .pointerInput(trackId, expandOnSwipe, haptic) {
            val horizontalThreshold = 48.dp.toPx()
            val verticalThreshold = 37.5.dp.toPx()
            val maxHorizontalOffset = 48.dp.toPx()
            val maxVerticalOffset = 30.dp.toPx()
            awaitEachGesture {
                val down = awaitFirstDown(requireUnconsumed = false)
                var axis: MiniSwipe? = null
                var displacement = Offset.Zero
                var signaled = false
                try {
                    while (true) {
                        val change = awaitPointerEvent().changes.firstOrNull { it.id == down.id } ?: break
                        if (change.isConsumed) break
                        displacement += change.positionChange()
                        if (!change.pressed) {
                            if (axis != null) change.consume()
                            when (axis) {
                                MiniSwipe.Horizontal -> when {
                                    displacement.x < -horizontalThreshold -> next()
                                    displacement.x > horizontalThreshold -> previous()
                                    else -> Unit
                                }
                                MiniSwipe.Up -> if (displacement.y <= -verticalThreshold) open()
                                null -> Unit
                            }
                            break
                        }
                        axis = axis ?: miniSwipeAxis(displacement, viewConfiguration.touchSlop, expandOnSwipe)
                        val acceptedAxis = axis ?: continue
                        change.consume()
                        dragOffset = when (acceptedAxis) {
                            MiniSwipe.Horizontal -> Offset((displacement.x * 0.56f).coerceIn(-maxHorizontalOffset, maxHorizontalOffset), 0f)
                            MiniSwipe.Up -> Offset(0f, (displacement.y * 0.48f).coerceIn(-maxVerticalOffset, 0f))
                        }
                        val crossedThreshold = when (acceptedAxis) {
                            MiniSwipe.Horizontal -> abs(displacement.x) > horizontalThreshold
                            MiniSwipe.Up -> displacement.y <= -verticalThreshold
                        }
                        if (!signaled && crossedThreshold) {
                            signaled = true
                            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                        }
                    }
                } finally {
                    dragOffset = null
                }
            }
        }
        .graphicsLayer {
            val offset = dragOffset ?: settledOffset
            translationX = offset.x
            translationY = offset.y
        }
}

private fun miniSwipeAxis(delta: Offset, slop: Float, expandOnSwipe: Boolean): MiniSwipe? = when {
    abs(delta.x) > slop && abs(delta.x) >= abs(delta.y) -> MiniSwipe.Horizontal
    expandOnSwipe && delta.y < -slop && abs(delta.y) > abs(delta.x) -> MiniSwipe.Up
    else -> null
}
