@file:JvmName("LiquidGlassComponentsKt")
@file:JvmMultifileClass

package cn.toside.music.liquid.ui.components

import android.os.Build
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.MoreHoriz
import androidx.compose.material.icons.rounded.MusicNote
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Shuffle
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.BlurredEdgeTreatment
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.concentricRoundedShape
import coil.compose.AsyncImage
import coil.compose.SubcomposeAsyncImage
import coil.request.ImageRequest
import kotlin.math.abs

private val CoverPlaceholderColors = listOf(
    Color(0xFFFA2D48) to Color(0xFFFF6B81), Color(0xFF5E5CE6) to Color(0xFF9F7AEA),
    Color(0xFF0A84FF) to Color(0xFF5AC8FA), Color(0xFFFF9F0A) to Color(0xFFFF5E3A),
    Color(0xFF30D158) to Color(0xFF2AC9B3), Color(0xFFBF5AF2) to Color(0xFFFF375F),
)

@Composable
fun CoverArt(
    url: String?, modifier: Modifier = Modifier, cornerRadius: Dp = 12.dp,
    placeholderSeed: String = "", contentDescription: String? = null,
    decodeSizePx: Int? = null, crossfade: Boolean = true,
) {
    val dark = LocalLiquidColors.current.isDark
    val neutralPlaceholder = dark && placeholderSeed.isEmpty()
    val brush = remember(placeholderSeed, dark) {
        if (neutralPlaceholder) {
            Brush.linearGradient(listOf(Color(0xFF282834), Color(0xFF1C1C26)))
        } else {
            val index = (placeholderSeed.hashCode() and Int.MAX_VALUE) % CoverPlaceholderColors.size
            val (start, end) = CoverPlaceholderColors[index]
            val palette = if (dark) {
                val shade = Color(0xFF1C1C26)
                listOf(lerp(start, shade, 0.56f), lerp(end, shade, 0.56f))
            } else listOf(start, end)
            Brush.linearGradient(palette)
        }
    }
    val context = LocalContext.current
    val request = remember(context, url, decodeSizePx, crossfade) {
        if (url.isNullOrBlank()) null else ImageRequest.Builder(context).data(url).apply {
            if (decodeSizePx != null) size(decodeSizePx)
            if (crossfade) crossfade(180) else crossfade(false)
        }.build()
    }
    Box(modifier.clip(RoundedCornerShape(cornerRadius)).background(brush), contentAlignment = Alignment.Center) {
        if (request == null) {
            CoverPlaceholder(28.dp, if (neutralPlaceholder) 0.42f else 0.85f)
        } else {
            AsyncImage(
                model = request,
                contentDescription = contentDescription,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
            )
        }
    }
}

@Composable
private fun CoverPlaceholder(size: Dp, opacity: Float) {
    Icon(Icons.Rounded.MusicNote, null, Modifier.size(size), tint = Color.White.copy(alpha = opacity))
}

@Composable
fun EditorialHeroHeader(
    title: String, eyebrow: String, subtitle: String, coverUrl: String?, description: String? = null,
    onPlayAll: () -> Unit, onShuffleAll: () -> Unit, trailingAction: (@Composable () -> Unit)? = null,
) {
    val colors = LocalLiquidColors.current
    val typography = MaterialTheme.typography
    Box(Modifier.fillMaxWidth()) {
        EditorialBackdrop(coverUrl)
        Column(
            Modifier.fillMaxWidth().statusBarsPadding().padding(top = 60.dp, start = 20.dp, end = 20.dp, bottom = 18.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            CoverArt(coverUrl, Modifier.size(216.dp).drawBehind {
                drawRoundRect(
                    color = colors.glassShadow.copy(alpha = if (colors.isDark) 0.55f else 0.24f),
                    topLeft = Offset(10f, 22f), size = Size(size.width - 20f, size.height - 10f),
                    cornerRadius = CornerRadius(24.dp.toPx()),
                )
            }, cornerRadius = 20.dp, placeholderSeed = title)
            Spacer(Modifier.height(18.dp))
            Text(eyebrow.uppercase(), color = colors.accent, style = typography.labelSmall,
                letterSpacing = 1.4.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Spacer(Modifier.height(6.dp))
            HeroText(title, typography.headlineMedium, colors.textPrimary, 2)
            if (subtitle.isNotBlank()) {
                Spacer(Modifier.height(5.dp))
                HeroText(subtitle, typography.bodyMedium, colors.textSecondary, 1)
            }
            if (!description.isNullOrBlank()) {
                Spacer(Modifier.height(8.dp))
                HeroText(description.trim(), typography.bodyMedium, colors.textSecondary, 2, Modifier.padding(horizontal = 8.dp))
            }
            Spacer(Modifier.height(20.dp))
            EditorialActions(onPlayAll, onShuffleAll)
            if (trailingAction != null) {
                Spacer(Modifier.height(10.dp))
                trailingAction()
            }
        }
    }
}

@Composable
private fun HeroText(text: String, style: TextStyle, color: Color, lines: Int, modifier: Modifier = Modifier) {
    Text(text, modifier, color = color, style = style, textAlign = TextAlign.Center, maxLines = lines, overflow = TextOverflow.Ellipsis)
}

@Composable
private fun EditorialBackdrop(coverUrl: String?) {
    val colors = LocalLiquidColors.current
    Box(Modifier.fillMaxWidth().height(410.dp)) {
        if (coverUrl.isNullOrBlank()) {
            val glow = colors.accent.copy(alpha = if (colors.isDark) 0.32f else 0.18f)
            Box(Modifier.fillMaxSize().background(Brush.radialGradient(listOf(glow, Color.Transparent))))
        } else {
            val blur = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) Modifier.blur(48.dp, BlurredEdgeTreatment.Unbounded) else Modifier
            SubcomposeAsyncImage(model = coverUrl, contentDescription = null, contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize().then(blur).graphicsLayer { alpha = if (colors.isDark) 0.48f else 0.34f })
        }
        val base = colors.background
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0f to base.copy(alpha = 0.18f),
            0.55f to base.copy(alpha = 0.72f), 1f to base)))
    }
}

@Composable
private fun EditorialActions(onPlayAll: () -> Unit, onShuffleAll: () -> Unit) {
    val accent = LocalLiquidColors.current.accent
    val shape = RoundedCornerShape(16.dp)
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Box(Modifier.weight(1f).height(48.dp).clip(shape).background(accent)
            .liquidPress(pressedScale = 0.95f, highlightAlpha = 0.18f, shape = shape, onClick = onPlayAll), contentAlignment = Alignment.Center) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Icon(Icons.Rounded.PlayArrow, null, Modifier.size(22.dp), tint = Color.White)
                Text("播放", color = Color.White, fontWeight = FontWeight.Bold, fontSize = 15.5.sp)
            }
        }
        LiquidGlassSurface(shape = shape, modifier = Modifier.weight(1f).height(48.dp)
            .liquidPress(pressedScale = 0.95f, highlightAlpha = 0.14f, shape = shape, onClick = onShuffleAll)) {
            Row(Modifier.fillMaxSize(), horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Rounded.Shuffle, null, Modifier.size(19.dp), tint = accent)
                Spacer(Modifier.width(6.dp))
                Text("随机播放", color = accent, fontWeight = FontWeight.Bold, fontSize = 15.5.sp)
            }
        }
    }
}

@Composable
fun LiquidSegmentedControl(items: List<String>, selectedIndex: Int, onSelect: (Int) -> Unit, modifier: Modifier = Modifier) {
    if (items.isEmpty()) return
    val colors = LocalLiquidColors.current
    val haptic = LocalHapticFeedback.current
    val target = selectedIndex.coerceIn(items.indices)
    val radius = 20.dp
    val inset = 3.dp
    val indicatorShape = concentricRoundedShape(outerRadius = radius, padding = inset)
    BoxWithConstraints(modifier.height(40.dp).clip(RoundedCornerShape(radius))
        .background(if (colors.isDark) Color(0xFF1D1D28) else Color(0x14000000)).padding(inset)) {
        val width = maxWidth / items.size
        val animatedIndex by animateFloatAsState(target.toFloat(), LiquidMotion.springSnappy(), label = "segment_slide_idx")
        val travel = abs(target - animatedIndex).coerceIn(0f, 1.2f)
        Box(Modifier.offset(x = width * animatedIndex).width(width).fillMaxHeight().graphicsLayer {
            scaleX = 1f + travel * 0.12f
            scaleY = 1f - travel * 0.03f
        }.clip(indicatorShape).background(if (colors.isDark) Color(0xFF2E2E3E) else Color.White)
            .border(0.5.dp, if (colors.isDark) Color(0x28FFFFFF) else Color(0x14000000), indicatorShape))
        Row(Modifier.fillMaxSize().selectableGroup()) {
            items.forEachIndexed { index, label ->
                val active = index == target
                Box(Modifier.weight(1f).fillMaxHeight().selectable(
                    selected = active, role = Role.Tab,
                    interactionSource = remember { MutableInteractionSource() }, indication = null,
                ) {
                    if (!active) haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                    onSelect(index)
                }, contentAlignment = Alignment.Center) {
                    Text(label, color = if (active) colors.textPrimary else colors.textSecondary, fontSize = 13.5.sp,
                        fontWeight = if (active) FontWeight.Bold else FontWeight.Medium, maxLines = 1)
                }
            }
        }
    }
}

@Composable
fun PlayingEqualizer(isPlaying: Boolean = true, color: Color = LocalLiquidColors.current.accent, modifier: Modifier = Modifier) {
    val motion = rememberInfiniteTransition(label = "eq")
    val weight by animateFloatAsState(if (isPlaying) 1f else 0f, LiquidMotion.springGentle(), label = "eq_active_weight")
    val bars = listOf(
        Triple(0.28f, 0.92f, 380), Triple(0.86f, 0.28f, 470), Triple(0.42f, 1.0f, 340),
        Triple(0.90f, 0.26f, 520), Triple(0.32f, 0.78f, 410),
    )
    Row(modifier.height(14.dp), horizontalArrangement = Arrangement.spacedBy(1.8.dp), verticalAlignment = Alignment.Bottom) {
        bars.forEachIndexed { index, (start, end, duration) ->
            val live by motion.animateFloat(start, end, infiniteRepeatable(tween(duration, easing = FastOutSlowInEasing),
                RepeatMode.Reverse), label = "eq_$index")
            val fraction = (0.17f + (live - 0.17f) * weight).coerceIn(0.17f, 1f)
            Box(Modifier.width(2.2.dp).fillMaxHeight(fraction).background(color, CircleShape))
        }
    }
}

@Composable
fun TrackRow(
    music: MusicInfo, index: Int? = null, isCurrent: Boolean, isPlaying: Boolean,
    showAlbum: Boolean = true, showDuration: Boolean = true, onClick: () -> Unit, onMoreClick: () -> Unit,
    modifier: Modifier = Modifier, showArtwork: Boolean = true, isPopular: Boolean = false,
    immersiveOnDark: Boolean = false, showDivider: Boolean = true, onLongClick: (() -> Unit)? = null,
) = TrackRow(music, index, isCurrent, isPlaying, showAlbum, showDuration, onClick, onMoreClick, modifier,
    showArtwork, isPopular, immersiveOnDark, showDivider, onLongClick, showRankOverlayOnCover = false)

@Composable
fun TrackRow(
    music: MusicInfo, index: Int? = null, isCurrent: Boolean, isPlaying: Boolean,
    showAlbum: Boolean = true, showDuration: Boolean = true, onClick: () -> Unit, onMoreClick: () -> Unit,
    modifier: Modifier = Modifier, showArtwork: Boolean = true, isPopular: Boolean = false,
    immersiveOnDark: Boolean = false, showDivider: Boolean = true, onLongClick: (() -> Unit)? = null,
    showRankOverlayOnCover: Boolean = false,
) {
    val colors = LocalLiquidColors.current
    val primary = if (immersiveOnDark) colors.immersiveTextPrimary else colors.textPrimary
    val secondary = if (immersiveOnDark) colors.immersiveTextSecondary else colors.textSecondary
    val tertiary = if (immersiveOnDark) colors.immersiveTextTertiary else colors.textTertiary
    val marker = if (immersiveOnDark) Color.White else colors.accent
    val active = if (immersiveOnDark) Color(0xFFFF6E87) else colors.accent
    val leading = index != null || isPopular
    val overlay = showArtwork && isCurrent && (index == null || showRankOverlayOnCover)
    val verticalPadding = if (showArtwork) 8.dp else 9.dp
    Column(modifier.fillMaxWidth()) {
        Row(Modifier.fillMaxWidth().liquidRowPress(immersiveOnDark = immersiveOnDark, cornerRadius = 10.dp,
            highlightHorizontalInset = 8.dp, onLongClick = onLongClick, onClick = onClick)
            .padding(start = if (leading && !showArtwork) 12.dp else 16.dp, end = 14.dp,
                top = verticalPadding, bottom = verticalPadding), verticalAlignment = Alignment.CenterVertically) {
            if (leading) TrackLeading(index, isPopular, isCurrent && !overlay, isPlaying, marker, secondary, immersiveOnDark)
            if (showArtwork) {
                TrackArtwork(music, overlay, isPlaying)
                Spacer(Modifier.width(12.dp))
            } else if (isCurrent && index == null) {
                PlayingEqualizer(isPlaying, marker, Modifier.padding(end = 10.dp))
            }
            TrackLabels(music, isCurrent, showAlbum, showDuration, if (isCurrent) active else primary, secondary, Modifier.weight(1f))
            Spacer(Modifier.width(6.dp))
            Box(Modifier.size(34.dp).clip(CircleShape).liquidPress(pressedScale = 0.86f,
                highlightAlpha = if (immersiveOnDark) 0.18f else 0.12f, shape = CircleShape, onClick = onMoreClick),
                contentAlignment = Alignment.Center) {
                Icon(Icons.Rounded.MoreHoriz, "更多", Modifier.size(19.dp), tint = if (immersiveOnDark) Color.White.copy(alpha = 0.78f) else secondary)
            }
        }
        if (showDivider) {
            val indent = when {
                showArtwork && leading -> 114.dp
                showArtwork -> 74.dp
                index != null -> 56.dp
                isPopular -> 32.dp
                else -> 16.dp
            }
            HorizontalDivider(Modifier.padding(start = indent, end = 16.dp), 0.5.dp,
                if (immersiveOnDark) colors.immersiveDivider else colors.divider)
        }
    }
}

@Composable
private fun TrackLeading(index: Int?, popular: Boolean, equalizer: Boolean, playing: Boolean, marker: Color, text: Color, immersive: Boolean) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.width(10.dp), contentAlignment = Alignment.Center) {
            if (popular) Box(Modifier.size(4.5.dp).background(marker.copy(alpha = if (immersive) 0.72f else 0.85f), CircleShape))
        }
        if (index != null) Box(Modifier.width(24.dp), contentAlignment = Alignment.Center) {
            if (equalizer) PlayingEqualizer(playing, marker)
            else Text("${index + 1}", color = text, fontSize = 14.sp, fontWeight = FontWeight.Medium,
                style = MaterialTheme.typography.bodyMedium.copy(fontFeatureSettings = "tnum"))
        }
        Spacer(Modifier.width(8.dp))
    }
}

@Composable
private fun TrackArtwork(music: MusicInfo, overlay: Boolean, playing: Boolean) {
    Box(Modifier.size(46.dp), contentAlignment = Alignment.Center) {
        CoverArt(music.picUrl, Modifier.fillMaxSize(), 9.dp, music.id, decodeSizePx = 160, crossfade = false)
        if (overlay) Box(Modifier.fillMaxSize().background(Color(0x66000000), RoundedCornerShape(9.dp)), contentAlignment = Alignment.Center) {
            PlayingEqualizer(playing, Color.White)
        }
    }
}

@Composable
private fun TrackLabels(music: MusicInfo, current: Boolean, showAlbum: Boolean, showDuration: Boolean, title: Color, detail: Color, modifier: Modifier) {
    Column(modifier) {
        Text(music.name, color = title, fontSize = 15.sp, fontWeight = if (current) FontWeight.SemiBold else FontWeight.Medium,
            style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Spacer(Modifier.height(2.dp))
        val subtitle = buildString {
            append(music.singer.ifBlank { "未知歌手" })
            if (showAlbum && music.albumName.isNotBlank()) append(" · ").append(music.albumName)
            if (showDuration && !music.interval.isNullOrBlank()) append(" · ").append(music.interval)
        }
        Text(subtitle, color = detail, fontSize = 12.5.sp, style = MaterialTheme.typography.bodyMedium.copy(fontFeatureSettings = "tnum"),
            maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

fun formatMillis(ms: Long): String {
    val totalSec = ms.coerceAtLeast(0L) / 1000L
    return "%d:%02d".format(totalSec / 60L, totalSec % 60L)
}

@Composable
fun LiquidPlaybackScrubber(
    progress: Float, onScrubbingChange: (isScrubbing: Boolean, fraction: Float) -> Unit, onScrubFinished: (fraction: Float) -> Unit,
    modifier: Modifier = Modifier, activeColor: Color = Color.White, trackColor: Color = Color.White.copy(alpha = 0.24f),
    durationMs: Long? = null, positionMs: Long? = null, showRemainingTime: Boolean = true, centerBadge: (@Composable () -> Unit)? = null,
) {
    val haptic = LocalHapticFeedback.current
    val currentProgress by rememberUpdatedState(progress)
    val notify by rememberUpdatedState(onScrubbingChange)
    val finish by rememberUpdatedState(onScrubFinished)
    var dragging by remember { mutableStateOf(false) }
    var fraction by remember { mutableFloatStateOf(0f) }
    val display = (if (dragging) fraction else progress).coerceIn(0f, 1f)
    val isRtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val gesture = Modifier.scrubGesture(isRtl, onPress = { haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove) }, onChange = { inProgress, value ->
        dragging = inProgress
        fraction = value ?: currentProgress.coerceIn(0f, 1f)
        notify(dragging, fraction)
    }, onFinish = { finish(it) })
    Column(modifier.fillMaxWidth()) {
        ScrubberTrack(display, dragging, activeColor, trackColor, gesture)
        if (durationMs != null) {
            val duration = durationMs.coerceAtLeast(0L)
            val position = if (dragging || positionMs == null) (display * duration).toLong() else positionMs.coerceIn(0L, duration)
            val end = if (showRemainingTime) "-${formatMillis(duration - position)}" else formatMillis(duration)
            ScrubberLabels(formatMillis(position), end, dragging, activeColor, centerBadge)
        }
    }
}

@Composable
private fun Modifier.scrubGesture(
    isRtl: Boolean, onPress: () -> Unit, onChange: (Boolean, Float?) -> Unit, onFinish: (Float) -> Unit,
): Modifier {
    val press by rememberUpdatedState(onPress)
    val change by rememberUpdatedState(onChange)
    val finish by rememberUpdatedState(onFinish)
    return pointerInput(isRtl) {
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false)
            fun fraction(x: Float): Float {
                val position = (x / size.width.coerceAtLeast(1)).coerceIn(0f, 1f)
                return if (isRtl) 1f - position else position
            }
            down.consume()
            var committed = false
            try {
                press()
                change(true, fraction(down.position.x))
                while (true) {
                    val pointer = awaitPointerEvent().changes.firstOrNull { it.id == down.id } ?: break
                    if (pointer.isConsumed) break
                    val value = fraction(pointer.position.x)
                    if (!pointer.pressed) {
                        pointer.consume()
                        committed = true
                        change(false, value)
                        finish(value)
                        break
                    }
                    pointer.consume()
                    change(true, value)
                }
            } finally {
                if (!committed) change(false, null)
            }
        }
    }
}

@Composable
private fun ScrubberTrack(progress: Float, dragging: Boolean, active: Color, track: Color, gesture: Modifier) {
    val height by animateDpAsState(if (dragging) 8.dp else 4.dp, LiquidMotion.springSnappy(), label = "scrubber_height")
    val glow by animateFloatAsState(if (dragging) 1f else 0f,
        tween(if (dragging) 80 else LiquidMotion.HighlightFadeOutMs), label = "scrubber_glow")
    val opacity by animateFloatAsState(if (dragging) 1f else 0.90f, tween(140), label = "scrubber_alpha")
    Box(Modifier.fillMaxWidth().height(26.dp).then(gesture), contentAlignment = Alignment.CenterStart) {
        Box(Modifier.fillMaxWidth().height(height).drawBehind {
            if (glow > 0.01f) {
                val pad = 3.dp.toPx()
                val glowHeight = size.height + 2 * pad
                val glowWidth = (size.width * progress).coerceAtLeast(size.height)
                val left = if (layoutDirection == LayoutDirection.Rtl) size.width - glowWidth else 0f
                drawRoundRect(active.copy(alpha = 0.28f * glow), Offset(left, -pad),
                    Size(glowWidth, glowHeight), CornerRadius(glowHeight / 2f))
            }
        }.clip(CircleShape).background(if (dragging) track.copy(alpha = (track.alpha + 0.10f).coerceAtMost(0.45f)) else track)) {
            Box(Modifier.fillMaxHeight().fillMaxWidth(progress.coerceAtLeast(0.008f)).clip(CircleShape)
                .background(Brush.horizontalGradient(listOf(active.copy(alpha = opacity * 0.86f), active.copy(alpha = opacity)))))
        }
    }
}

@Composable
private fun ScrubberLabels(start: String, end: String, dragging: Boolean, tint: Color, centerBadge: (@Composable () -> Unit)?) {
    val scale by animateFloatAsState(if (dragging) 1.07f else 1f, LiquidMotion.springSnappy(), label = "scrubber_time_scale")
    val opacity by animateFloatAsState(if (dragging) 0.96f else 0.68f, tween(140), label = "scrubber_time_alpha")
    val textStyle = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.Medium, fontFeatureSettings = "tnum")
    fun labelScale(origin: Float) = Modifier.graphicsLayer {
        scaleX = scale
        scaleY = scale
        transformOrigin = TransformOrigin(origin, 0.5f)
    }
    Spacer(Modifier.height(2.dp))
    Row(Modifier.fillMaxWidth().padding(horizontal = 2.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.weight(1f), contentAlignment = Alignment.CenterStart) {
            Text(start, labelScale(0f), color = tint.copy(alpha = opacity), style = textStyle)
        }
        centerBadge?.invoke()
        Box(Modifier.weight(1f), contentAlignment = Alignment.CenterEnd) {
            Text(end, labelScale(1f), color = tint.copy(alpha = opacity), style = textStyle)
        }
    }
}
