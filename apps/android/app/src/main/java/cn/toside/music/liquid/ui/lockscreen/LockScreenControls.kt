package cn.toside.music.liquid.ui.lockscreen

import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.OpenInNew
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.FavoriteBorder
import androidx.compose.material.icons.rounded.FormatQuote
import androidx.compose.material.icons.rounded.KeyboardArrowUp
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Repeat
import androidx.compose.material.icons.rounded.RepeatOne
import androidx.compose.material.icons.rounded.Shuffle
import androidx.compose.material.icons.rounded.SkipNext
import androidx.compose.material.icons.rounded.SkipPrevious
import androidx.compose.material.icons.rounded.StopCircle
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.data.model.PlayMode
import cn.toside.music.liquid.player.PlayerController
import cn.toside.music.liquid.player.PlayerUiState
import cn.toside.music.liquid.ui.components.LiquidGlassSurface
import cn.toside.music.liquid.ui.components.LiquidPlaybackScrubber
import cn.toside.music.liquid.ui.components.bouncyClick
import cn.toside.music.liquid.ui.components.formatMillis
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.concentricRoundedShape
import cn.toside.music.liquid.ui.theme.tabularNums

private val LockDockRadius = 30.dp
private val LockDockHorizontalInset = 20.dp

@Composable
internal fun LockScreenControlDeck(
    player: PlayerController,
    playerState: PlayerUiState,
    showLyricsStage: Boolean,
    onToggleLyricsStage: () -> Unit,
    onOpenFullPlayer: () -> Unit,
) {
    LiquidGlassSurface(
        shape = RoundedCornerShape(LockDockRadius),
        dense = true,
        darkOverride = true,
        blurRadius = 32.dp,
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = LockDockHorizontalInset, vertical = 18.dp),
        ) {
            LockScreenTrackMetadata(player, playerState)
            Spacer(Modifier.height(10.dp))
            LockScreenProgress(player, playerState)
            Spacer(Modifier.height(12.dp))
            LockScreenTransport(player, playerState, showLyricsStage, onToggleLyricsStage)
            Spacer(Modifier.height(6.dp))
            LockScreenOpenFullPlayer(onOpenFullPlayer)
        }
    }
}

@Composable
private fun LockScreenTrackMetadata(player: PlayerController, playerState: PlayerUiState) {
    val colors = LocalLiquidColors.current
    val track = playerState.currentTrack
    // Track Meta + Favorite Heart
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text(
                    text = track?.name ?: "Irisonic",
                    style = MaterialTheme.typography.titleLarge.copy(
                        fontWeight = FontWeight.Bold,
                        letterSpacing = (-0.3).sp,
                    ),
                    color = Color.White,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                if (playerState.activeQualityBadge.isNotBlank()) {
                    Box(
                        modifier = Modifier
                            .clip(concentricRoundedShape(LockDockRadius, LockDockHorizontalInset))
                            .background(Color.White.copy(alpha = 0.16f))
                            .padding(horizontal = 6.dp, vertical = 2.dp),
                    ) {
                        Text(
                            text = playerState.activeQualityBadge,
                            fontSize = 10.sp,
                            fontWeight = FontWeight.Bold,
                            color = Color.White.copy(alpha = 0.92f),
                        )
                    }
                }
            }
            Spacer(Modifier.height(2.dp))
            Text(
                text = track?.singer?.ifBlank { "未知艺人" } ?: "选择一首喜欢的歌开始播放",
                style = MaterialTheme.typography.bodyMedium,
                color = Color.White.copy(alpha = 0.72f),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }

        Spacer(Modifier.width(10.dp))

        Box(
            modifier = Modifier
                .size(38.dp)
                .clip(CircleShape)
                .background(Color.White.copy(alpha = 0.14f))
                .bouncyClick(pressedScale = 0.86f) { player.toggleCurrentFavorite() },
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = if (playerState.isFavorite) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder,
                contentDescription = "收藏",
                tint = if (playerState.isFavorite) colors.accent else Color.White,
                modifier = Modifier.size(20.dp),
            )
        }
    }
}

@Composable
private fun LockScreenProgress(player: PlayerController, playerState: PlayerUiState) {
    var isSeeking by remember { mutableStateOf(false) }
    var seekFraction by remember { mutableFloatStateOf(0f) }

    val durationMs = playerState.durationMs.coerceAtLeast(1L)
    val currentFraction = if (isSeeking) {
        seekFraction
    } else {
        (playerState.positionMs.toFloat() / durationMs.toFloat()).coerceIn(0f, 1f)
    }

    // Shared Apple Music Elastic Scrubber
    LiquidPlaybackScrubber(
        progress = currentFraction,
        onScrubbingChange = { scrubbing, frac ->
            isSeeking = scrubbing
            seekFraction = frac
        },
        onScrubFinished = { frac ->
            val targetMs = (frac * durationMs).toLong()
            player.seekTo(targetMs)
            isSeeking = false
        },
        modifier = Modifier.fillMaxWidth(),
    )

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 2.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        val displayPos = if (isSeeking) (seekFraction * durationMs).toLong() else playerState.positionMs
        Text(
            text = formatMillis(displayPos),
            style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.Medium).tabularNums(),
            color = Color.White.copy(alpha = 0.68f),
        )
        Text(
            text = formatMillis(playerState.durationMs),
            style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.Medium).tabularNums(),
            color = Color.White.copy(alpha = 0.68f),
        )
    }
}

@Composable
private fun LockScreenTransport(
    player: PlayerController,
    playerState: PlayerUiState,
    showLyricsStage: Boolean,
    onToggleLyricsStage: () -> Unit,
) {
    // Main Transport Row: Mode · Prev · Play/Pause · Next · Lyrics/App
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        val modeIcon = when (playerState.playMode) {
            PlayMode.ORDER -> Icons.Rounded.Repeat
            PlayMode.SHUFFLE -> Icons.Rounded.Shuffle
            PlayMode.SINGLE -> Icons.Rounded.RepeatOne
            PlayMode.SINGLE_STOP -> Icons.Rounded.StopCircle
        }
        Box(
            modifier = Modifier
                .size(40.dp)
                .clip(CircleShape)
                .bouncyClick(pressedScale = 0.85f) { player.cyclePlayMode() },
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = modeIcon,
                contentDescription = playerState.playMode.label,
                tint = Color.White.copy(alpha = 0.80f),
                modifier = Modifier.size(22.dp),
            )
        }

        Box(
            modifier = Modifier
                .size(48.dp)
                .clip(CircleShape)
                .bouncyClick(pressedScale = 0.84f) { player.skipPrevious() },
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = Icons.Rounded.SkipPrevious,
                contentDescription = "上一首",
                tint = Color.White,
                modifier = Modifier.size(34.dp),
            )
        }

        Box(
            modifier = Modifier
                .size(64.dp)
                .clip(CircleShape)
                .background(Color.White.copy(alpha = 0.94f))
                .bouncyClick(pressedScale = 0.88f) { player.togglePlayPause() },
            contentAlignment = Alignment.Center,
        ) {
            if (playerState.isResolvingUrl || playerState.isBuffering) {
                CircularProgressIndicator(
                    modifier = Modifier.size(24.dp),
                    strokeWidth = 2.4.dp,
                    color = Color(0xFF141416),
                )
            } else {
                Icon(
                    imageVector = if (playerState.isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow,
                    contentDescription = "播放/暂停",
                    tint = Color(0xFF141416),
                    modifier = Modifier.size(34.dp),
                )
            }
        }

        Box(
            modifier = Modifier
                .size(48.dp)
                .clip(CircleShape)
                .bouncyClick(pressedScale = 0.84f) { player.skipNext() },
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = Icons.Rounded.SkipNext,
                contentDescription = "下一首",
                tint = Color.White,
                modifier = Modifier.size(34.dp),
            )
        }

        Row(horizontalArrangement = Arrangement.spacedBy(2.dp)) {
            Box(
                modifier = Modifier
                    .size(40.dp)
                    .clip(CircleShape)
                    .background(if (showLyricsStage) Color.White.copy(alpha = 0.22f) else Color.Transparent)
                    .bouncyClick(pressedScale = 0.86f, onClick = onToggleLyricsStage),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = Icons.Rounded.FormatQuote,
                    contentDescription = "切换歌词",
                    tint = Color.White.copy(alpha = if (showLyricsStage) 1f else 0.78f),
                    modifier = Modifier.size(22.dp),
                )
            }
        }
    }
}

@Composable
private fun LockScreenOpenFullPlayer(onOpenFullPlayer: () -> Unit) {
    // Quick open full player subtle action
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.Center,
    ) {
        Row(
            modifier = Modifier
                .clip(CircleShape)
                .background(Color.White.copy(alpha = 0.10f))
                .bouncyClick(pressedScale = 0.94f, onClick = onOpenFullPlayer)
                .padding(horizontal = 12.dp, vertical = 5.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Icon(
                imageVector = Icons.AutoMirrored.Rounded.OpenInNew,
                contentDescription = null,
                tint = Color.White.copy(alpha = 0.74f),
                modifier = Modifier.size(13.dp),
            )
            Text(
                text = "进入完整播放页",
                fontSize = 11.5.sp,
                fontWeight = FontWeight.Medium,
                color = Color.White.copy(alpha = 0.78f),
            )
        }
    }
}

@Composable
internal fun SwipeUpUnlockHint(
    isPreviewMode: Boolean,
    onClick: () -> Unit,
) {
    val infinite = rememberInfiniteTransition(label = "unlock_hint_pulse")
    val bounceY by infinite.animateFloat(
        initialValue = 0f,
        targetValue = -5f,
        animationSpec = infiniteRepeatable(
            animation = tween(1400),
            repeatMode = RepeatMode.Reverse,
        ),
        label = "unlock_chevron_y",
    )

    Column(
        modifier = Modifier
            .bouncyClick(pressedScale = 0.94f, onClick = onClick)
            .padding(horizontal = 24.dp, vertical = 4.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Icon(
            imageVector = Icons.Rounded.KeyboardArrowUp,
            contentDescription = null,
            tint = Color.White.copy(alpha = 0.72f),
            modifier = Modifier
                .size(20.dp)
                .graphicsLayer { translationY = bounceY },
        )
        Text(
            text = if (isPreviewMode) "向上轻滑关闭预览" else "向上轻滑解锁",
            style = MaterialTheme.typography.labelSmall.copy(
                fontWeight = FontWeight.Medium,
                letterSpacing = 0.6.sp,
            ),
            color = Color.White.copy(alpha = 0.64f),
        )
    }
}
