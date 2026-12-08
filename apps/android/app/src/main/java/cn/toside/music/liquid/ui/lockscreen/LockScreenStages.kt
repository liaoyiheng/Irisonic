package cn.toside.music.liquid.ui.lockscreen

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.player.PlayerUiState
import cn.toside.music.liquid.ui.components.CoverArt
import cn.toside.music.liquid.ui.components.bouncyClick

private val LockArtworkRadius = 28.dp
private val LockLyricRowRadius = 14.dp

@Composable
internal fun LockScreenArtworkStage(
    playerState: PlayerUiState,
    onToggleLyrics: () -> Unit,
) {
    val track = playerState.currentTrack
    val coverUrl = playerState.resolvedCoverUrl ?: track?.picUrl
    val artworkShape = RoundedCornerShape(LockArtworkRadius)
    val artScale by animateFloatAsState(
        targetValue = if (playerState.isPlaying) 1f else 0.87f,
        animationSpec = spring(
            dampingRatio = 0.62f,
            stiffness = Spring.StiffnessLow,
        ),
        label = "lock_art_scale",
    )
    val artShadow by animateDpAsState(
        targetValue = if (playerState.isPlaying) 28.dp else 10.dp,
        animationSpec = spring(stiffness = Spring.StiffnessLow),
        label = "lock_art_shadow",
    )

    val activeLine = playerState.lyrics.getOrNull(playerState.activeLyricIndex)

    Column(
        modifier = Modifier.fillMaxSize(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth(0.76f)
                .aspectRatio(1f)
                .graphicsLayer {
                    scaleX = artScale
                    scaleY = artScale
                }
                .shadow(
                    elevation = artShadow,
                    shape = artworkShape,
                    ambientColor = Color.Black.copy(alpha = 0.65f),
                    spotColor = Color.Black.copy(alpha = 0.72f),
                )
                .clip(artworkShape)
                .border(0.9.dp, Color.White.copy(alpha = 0.24f), artworkShape)
                .bouncyClick(pressedScale = 0.96f, onClick = onToggleLyrics),
        ) {
            CoverArt(
                url = coverUrl,
                contentDescription = track?.name,
                cornerRadius = 0.dp,
                placeholderSeed = track?.id ?: "lock",
                modifier = Modifier.fillMaxSize(),
            )
        }

        Spacer(Modifier.height(16.dp))

        // Live 2-line floating lyric preview below artwork
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(48.dp)
                .bouncyClick(pressedScale = 0.98f, onClick = onToggleLyrics),
            contentAlignment = Alignment.Center,
        ) {
            AnimatedContent(
                targetState = activeLine,
                transitionSpec = {
                    fadeIn(tween(240)) togetherWith fadeOut(tween(180))
                },
                label = "lock_mini_lyric",
            ) { line ->
                if (line != null && line.text.isNotBlank()) {
                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        Text(
                            text = line.text,
                            style = MaterialTheme.typography.bodyLarge.copy(
                                fontWeight = FontWeight.SemiBold,
                                fontSize = 15.sp,
                            ),
                            color = Color.White.copy(alpha = 0.94f),
                            textAlign = TextAlign.Center,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        if (!line.translation.isNullOrBlank()) {
                            Spacer(Modifier.height(2.dp))
                            Text(
                                text = line.translation,
                                style = MaterialTheme.typography.bodySmall,
                                color = Color.White.copy(alpha = 0.64f),
                                textAlign = TextAlign.Center,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                } else {
                    Text(
                        text = if (track != null) "轻点封面切换沉浸歌词" else "当前暂无播放曲目",
                        style = MaterialTheme.typography.bodySmall,
                        color = Color.White.copy(alpha = 0.52f),
                    )
                }
            }
        }
    }
}

@Composable
internal fun LockScreenLyricsStage(
    playerState: PlayerUiState,
    onSeekTo: (Long) -> Unit,
    onToggleArtwork: () -> Unit,
) {
    val listState = rememberLazyListState()
    val lyrics = playerState.lyrics
    val activeIdx = playerState.activeLyricIndex

    LaunchedEffect(activeIdx) {
        if (activeIdx >= 0 && activeIdx < lyrics.size) {
            runCatching {
                listState.animateScrollToItem(index = activeIdx, scrollOffset = -180)
            }
        }
    }

    if (lyrics.isEmpty()) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .bouncyClick(pressedScale = 0.98f, onClick = onToggleArtwork),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = "暂无同步歌词\n轻点返回专辑封面",
                style = MaterialTheme.typography.titleMedium,
                color = Color.White.copy(alpha = 0.62f),
                textAlign = TextAlign.Center,
            )
        }
        return
    }

    LazyColumn(
        state = listState,
        contentPadding = PaddingValues(vertical = 84.dp, horizontal = 8.dp),
        verticalArrangement = Arrangement.spacedBy(18.dp),
        modifier = Modifier
            .fillMaxSize()
            .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
            .drawWithContent {
                drawContent()
                drawRect(
                    brush = Brush.verticalGradient(
                        0.0f to Color.Transparent,
                        0.15f to Color.Black,
                        0.85f to Color.Black,
                        1.0f to Color.Transparent,
                    ),
                    blendMode = BlendMode.DstIn,
                )
            },
    ) {
        itemsIndexed(lyrics) { idx, line ->
            val isActive = idx == activeIdx
            val scale by animateFloatAsState(
                targetValue = if (isActive) 1.05f else 0.96f,
                animationSpec = spring(dampingRatio = 0.72f, stiffness = Spring.StiffnessMedium),
                label = "lock_lrc_scale",
            )
            val textAlpha by animateFloatAsState(
                targetValue = if (isActive) 1f else 0.42f,
                animationSpec = tween(260),
                label = "lock_lrc_alpha",
            )
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .graphicsLayer {
                        scaleX = scale
                        scaleY = scale
                        alpha = textAlpha
                    }
                    .clip(RoundedCornerShape(LockLyricRowRadius))
                    .bouncyClick(pressedScale = 0.97f) {
                        onSeekTo(line.timeMs)
                    }
                    .padding(horizontal = 8.dp, vertical = 4.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Text(
                    text = line.text,
                    fontSize = if (isActive) 21.sp else 18.sp,
                    lineHeight = if (isActive) 28.sp else 24.sp,
                    fontWeight = if (isActive) FontWeight.ExtraBold else FontWeight.SemiBold,
                    color = Color.White,
                    textAlign = TextAlign.Center,
                )
                if (!line.translation.isNullOrBlank()) {
                    Spacer(Modifier.height(3.dp))
                    Text(
                        text = line.translation,
                        fontSize = 13.5.sp,
                        fontWeight = FontWeight.Medium,
                        color = Color.White.copy(alpha = 0.78f),
                        textAlign = TextAlign.Center,
                    )
                }
            }
        }
    }
}
