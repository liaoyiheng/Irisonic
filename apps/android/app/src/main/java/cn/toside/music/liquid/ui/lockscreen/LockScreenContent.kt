package cn.toside.music.liquid.ui.lockscreen

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.player.PlayerController
import cn.toside.music.liquid.player.PlayerUiState
import cn.toside.music.liquid.ui.components.FluidMeshBackground
import cn.toside.music.liquid.ui.components.bouncyClick
import dev.chrisbanes.haze.HazeState
import dev.chrisbanes.haze.haze
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlinx.coroutines.delay

@Composable
internal fun LockScreenRoot(
    player: PlayerController,
    playerState: PlayerUiState,
    hazeState: HazeState,
    isPreviewMode: Boolean,
    onUnlock: () -> Unit,
    onOpenFullPlayer: () -> Unit,
) {
    val haptic = LocalHapticFeedback.current
    var showLyricsStage by remember { mutableStateOf(false) }
    var dragOffsetY by remember { mutableFloatStateOf(0f) }

    val animatedDragY by animateFloatAsState(
        targetValue = dragOffsetY,
        animationSpec = spring(
            dampingRatio = 0.76f,
            stiffness = Spring.StiffnessMedium,
        ),
        label = "lockscreen_drag_y",
    )
    val dismissFraction = (-animatedDragY / 420f).coerceIn(0f, 1f)

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black)
            .pointerInput(Unit) {
                detectVerticalDragGestures(
                    onDragEnd = {
                        if (dragOffsetY < -140f) {
                            haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                            onUnlock()
                        }
                        dragOffsetY = 0f
                    },
                    onDragCancel = { dragOffsetY = 0f },
                    onVerticalDrag = { _, dragAmount ->
                        // Allow gentle upward drag to unlock
                        val next = (dragOffsetY + dragAmount).coerceIn(-360f, 32f)
                        dragOffsetY = next
                    },
                )
            },
    ) {
        // Layer 1: Fluid cover/mesh background feeds HazeState so bottom control deck refracts it in real time
        FluidMeshBackground(
            colors = playerState.meshColors,
            isPlaying = playerState.isPlaying,
            coverUrl = playerState.resolvedCoverUrl ?: playerState.currentTrack?.picUrl,
            modifier = Modifier
                .fillMaxSize()
                .haze(state = hazeState),
        )

        LockScreenBackgroundScrim()

        // Layer 2: Interactive LockScreen Content
        Column(
            modifier = Modifier
                .fillMaxSize()
                .graphicsLayer {
                    translationY = animatedDragY * 0.65f
                    alpha = 1f - dismissFraction * 0.42f
                    val s = 1f - dismissFraction * 0.04f
                    scaleX = s
                    scaleY = s
                }
                .statusBarsPadding()
                .navigationBarsPadding()
                .padding(horizontal = 22.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Spacer(Modifier.height(10.dp))

            LockScreenHeader(isPreviewMode, onUnlock)

            Spacer(Modifier.height(10.dp))

            LockScreenStage(
                playerState = playerState,
                showLyricsStage = showLyricsStage,
                onShowLyrics = { showLyricsStage = true },
                onShowArtwork = { showLyricsStage = false },
                onSeekTo = { player.seekTo(it) },
                modifier = Modifier.weight(1f),
            )

            Spacer(Modifier.height(14.dp))

            // Bottom Liquid Glass Control Deck (real-time GPU blur over fluid background)
            LockScreenControlDeck(
                player = player,
                playerState = playerState,
                showLyricsStage = showLyricsStage,
                onToggleLyricsStage = { showLyricsStage = !showLyricsStage },
                onOpenFullPlayer = onOpenFullPlayer,
            )

            Spacer(Modifier.height(12.dp))

            // Subtle breathing swipe-up unlock affordance
            SwipeUpUnlockHint(
                isPreviewMode = isPreviewMode,
                onClick = onUnlock,
            )

            Spacer(Modifier.height(6.dp))
        }
    }
}

@Composable
private fun LockScreenBackgroundScrim() {
    // Subtle atmospheric vertical scrim for ultra-crisp white typography contrast
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(
                Brush.verticalGradient(
                    0.0f to Color.Black.copy(alpha = 0.24f),
                    0.38f to Color.Transparent,
                    0.76f to Color.Black.copy(alpha = 0.28f),
                    1.0f to Color.Black.copy(alpha = 0.46f),
                ),
            ),
    )
}

@Composable
private fun LockScreenHeader(isPreviewMode: Boolean, onUnlock: () -> Unit) {
    // Live wall clock updating cleanly every second
    var nowMillis by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(Unit) {
        while (true) {
            nowMillis = System.currentTimeMillis()
            delay(1000L)
        }
    }
    val timeText = remember(nowMillis / 1000L) {
        SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(nowMillis))
    }
    val dateText = remember(nowMillis / 60_000L) {
        SimpleDateFormat("M月d日  EEEE", Locale.CHINESE).format(Date(nowMillis))
    }

    // Top Preview Banner (only when invoked from Settings preview)
    if (isPreviewMode) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(
                modifier = Modifier
                    .clip(CircleShape)
                    .background(Color.White.copy(alpha = 0.16f))
                    .border(0.6.dp, Color.White.copy(alpha = 0.28f), CircleShape)
                    .padding(horizontal = 12.dp, vertical = 5.dp),
            ) {
                Text(
                    text = "锁屏播放页预览",
                    style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.SemiBold),
                    color = Color.White.copy(alpha = 0.92f),
                )
            }
            Box(
                modifier = Modifier
                    .size(34.dp)
                    .clip(CircleShape)
                    .background(Color.White.copy(alpha = 0.16f))
                    .bouncyClick { onUnlock() },
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = Icons.Rounded.Close,
                    contentDescription = "关闭预览",
                    tint = Color.White,
                    modifier = Modifier.size(18.dp),
                )
            }
        }
        Spacer(Modifier.height(4.dp))
    }

    // Minimalist iOS 26 Lock Screen Clock & Date
    Text(
        text = dateText,
        style = MaterialTheme.typography.bodyMedium.copy(
            fontWeight = FontWeight.Medium,
            letterSpacing = 0.4.sp,
        ),
        color = Color.White.copy(alpha = 0.78f),
    )
    Text(
        text = timeText,
        fontSize = 62.sp,
        lineHeight = 66.sp,
        fontWeight = FontWeight.Bold,
        letterSpacing = (-2.2).sp,
        color = Color.White.copy(alpha = 0.94f),
    )
}

@Composable
private fun LockScreenStage(
    playerState: PlayerUiState,
    showLyricsStage: Boolean,
    onShowLyrics: () -> Unit,
    onShowArtwork: () -> Unit,
    onSeekTo: (Long) -> Unit,
    modifier: Modifier,
) {
    // Center Interactive Stage: Tap to flip Artwork <-> Live Lyrics
    Box(
        modifier = modifier.fillMaxWidth(),
        contentAlignment = Alignment.Center,
    ) {
        AnimatedContent(
            targetState = showLyricsStage,
            transitionSpec = {
                (fadeIn(tween(260)) + scaleIn(initialScale = 0.94f, animationSpec = spring(stiffness = Spring.StiffnessMediumLow))) togetherWith
                    (fadeOut(tween(180)) + scaleOut(targetScale = 0.95f))
            },
            label = "lockscreen_stage_switch",
            modifier = Modifier.fillMaxSize(),
        ) { lyricsMode ->
            if (!lyricsMode) {
                LockScreenArtworkStage(
                    playerState = playerState,
                    onToggleLyrics = onShowLyrics,
                )
            } else {
                LockScreenLyricsStage(
                    playerState = playerState,
                    onSeekTo = onSeekTo,
                    onToggleArtwork = onShowArtwork,
                )
            }
        }
    }
}
