package cn.toside.music.liquid.ui.screens

import android.os.Build
import android.os.SystemClock
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.ResolvedTextDirection
import androidx.compose.ui.unit.*
import cn.toside.music.liquid.data.model.LyricLine
import cn.toside.music.liquid.ui.components.LiquidMotion
import cn.toside.music.liquid.ui.components.formatMillis
import cn.toside.music.liquid.ui.components.liquidPress
import cn.toside.music.liquid.ui.theme.tabularNums
import kotlin.math.PI
import kotlin.math.sin

internal const val LYRIC_CLOCK_MAX_LEAD_MS = 120L
private const val UPCOMING_WORD_ALPHA = 0.42f
private const val FEATHER_WIDTH_DP = 18f
private const val SUSTAINED_WORD_MIN_MS = 450L
private const val BLOOM_TAIL_HOLD_MS = 260L

internal val FOCUS_LYRIC_SHADOW = Shadow(color = Color.White.copy(alpha = 0.28f), blurRadius = 16f)

internal data class LyricPlaybackSample(val positionMs: Long, val sampledAtMs: Long)

private data class WordSweepSegment(
    val bounds: Rect, val lineTop: Float, val lineBottom: Float,
    val rtl: Boolean, val isRowStart: Boolean, val isRowEnd: Boolean, val bloomLayout: TextLayoutResult?,
)

@Composable
internal fun TimedLyricText(
    line: LyricLine, style: TextStyle, highlightShadow: Shadow?,
    playback: State<LyricPlaybackSample>, playing: Boolean,
) {
    var layout by remember(line, style.fontSize) { mutableStateOf<TextLayoutResult?>(null) }
    val textMeasurer = rememberTextMeasurer()
    val frameTime = remember { mutableLongStateOf(0L) }
    LaunchedEffect(playing) {
        if (!playing || Build.FINGERPRINT.equals("robolectric", ignoreCase = true)) return@LaunchedEffect
        if ((coroutineContext[MotionDurationScale]?.scaleFactor ?: 1f) <= 0f) return@LaunchedEffect
        while (true) withFrameMillis { frameTime.longValue = SystemClock.elapsedRealtime() }
    }
    Text(line.text, color = Color.White.copy(alpha = UPCOMING_WORD_ALPHA), style = style, onTextLayout = { layout = it },
        modifier = Modifier.drawWithCache {
            val textLayout = layout ?: return@drawWithCache onDrawWithContent { drawContent() }
            val segments = textLayout.wordSweepSegments(line, style, textMeasurer)
            val featherPx = FEATHER_WIDTH_DP.dp.toPx().coerceAtLeast(1f)
            val layerPaint = Paint()
            val dstInPaint = Paint().apply { blendMode = BlendMode.DstIn }
            val layerBounds = Rect(-16f, -16f, size.width + 16f, size.height + 16f)
            onDrawWithContent {
                val sample = playback.value
                val elapsed = if (playing) (frameTime.longValue - sample.sampledAtMs).coerceIn(0L, LYRIC_CLOCK_MAX_LEAD_MS) else 0L
                val positionMs = sample.positionMs + elapsed
                drawContent()
                if (line.words.none { positionMs >= it.startMs }) return@onDrawWithContent
                drawWordBlooms(line, segments, positionMs)
                drawContext.canvas.saveLayer(layerBounds, layerPaint)
                try {
                    drawText(textLayout, color = Color.White, shadow = highlightShadow)
                    drawContext.canvas.saveLayer(layerBounds, dstInPaint)
                    try {
                        line.words.forEachIndexed { index, word ->
                            if (positionMs < word.startMs) return@forEachIndexed
                            val fraction = if (word.durationMs == 0L) 1f
                                else ((positionMs - word.startMs).toFloat() / word.durationMs).coerceIn(0f, 1f)
                            drawWordSweepMask(segments[index], fraction, featherPx)
                        }
                    } finally { drawContext.canvas.restore() }
                } finally { drawContext.canvas.restore() }
            }
        })
}

private fun DrawScope.drawWordBlooms(line: LyricLine, segments: List<List<WordSweepSegment>>, positionMs: Long) {
    line.words.forEachIndexed { index, word ->
        if (index != line.words.lastIndex && word.durationMs < SUSTAINED_WORD_MIN_MS) return@forEachIndexed
        val windowMs = (word.durationMs + BLOOM_TAIL_HOLD_MS).coerceAtLeast(1L)
        val elapsedMs = positionMs - word.startMs
        if (elapsedMs !in 0L..windowMs) return@forEachIndexed
        val bloom = sin(PI * (elapsedMs.toFloat() / windowMs)).toFloat().coerceIn(0f, 1f)
        if (bloom <= 0.01f) return@forEachIndexed
        val glowShadow = Shadow(color = Color.White.copy(alpha = 0.72f * bloom), blurRadius = 24f)
        for (seg in segments[index]) {
            val haloRadius = (maxOf(seg.bounds.width, seg.bounds.height) * 0.95f).coerceAtLeast(24f)
            val haloBrush = Brush.radialGradient(
                listOf(Color.White.copy(alpha = 0.28f * bloom), Color.White.copy(alpha = 0.09f * bloom), Color.Transparent),
                center = seg.bounds.center, radius = haloRadius,
            )
            drawCircle(haloBrush, radius = haloRadius, center = seg.bounds.center)
            seg.bloomLayout?.let { wordLayout ->
                drawText(wordLayout, color = Color.White.copy(alpha = (0.88f * bloom).coerceIn(0f, 1f)),
                    topLeft = Offset(seg.bounds.left, seg.lineTop), shadow = glowShadow)
            }
        }
    }
}

private fun DrawScope.drawWordSweepMask(segments: List<WordSweepSegment>, fraction: Float, featherPx: Float) {
    val totalWidth = segments.sumOf { it.bounds.width.toDouble() }.toFloat()
    if (totalWidth <= 0f || fraction <= 0f) return
    var remaining = totalWidth * fraction.coerceIn(0f, 1f)
    for (seg in segments) {
        if (remaining <= 0f) break
        val segWidth = seg.bounds.width
        if (segWidth <= 0f) continue
        drawSegmentSweepMask(seg, (remaining / segWidth).coerceIn(0f, 1f), featherPx)
        remaining -= segWidth
    }
}

private fun DrawScope.drawSegmentSweepMask(seg: WordSweepSegment, segFraction: Float, featherPx: Float) {
    val top = seg.lineTop - 10f
    val height = (seg.lineBottom + 10f) - top
    val leftPad = if (seg.isRowStart) 14f else 0f
    val rightPad = if (seg.isRowEnd) 14f else 0f
    if (segFraction >= 0.999f) {
        drawRect(Color.White, Offset(seg.bounds.left - leftPad, top), Size((seg.bounds.right + rightPad) - (seg.bounds.left - leftPad), height))
        return
    }
    val travel = seg.bounds.width + featherPx
    val rectLeft: Float
    val rectRight: Float
    val brush: Brush
    if (!seg.rtl) {
        val fadeEnd = seg.bounds.left + travel * segFraction
        rectLeft = seg.bounds.left - leftPad
        rectRight = fadeEnd.coerceAtMost(seg.bounds.right + rightPad)
        brush = Brush.horizontalGradient(listOf(Color.White, Color.Transparent), fadeEnd - featherPx, fadeEnd)
    } else {
        val fadeStart = seg.bounds.right - travel * segFraction
        rectLeft = fadeStart.coerceAtLeast(seg.bounds.left - leftPad)
        rectRight = seg.bounds.right + rightPad
        brush = Brush.horizontalGradient(listOf(Color.Transparent, Color.White), fadeStart, fadeStart + featherPx)
    }
    if (rectRight > rectLeft) drawRect(brush, Offset(rectLeft, top), Size(rectRight - rectLeft, height))
}

private fun TextLayoutResult.wordSweepSegments(
    line: LyricLine, style: TextStyle, textMeasurer: TextMeasurer,
): List<List<WordSweepSegment>> {
    var offset = 0
    return line.words.mapIndexed { wordIndex, word ->
        val start = offset
        val end = (start + word.text.length).coerceAtMost(line.text.length)
        offset = end
        if (start == end) return@mapIndexed emptyList()
        val bloomEligible = wordIndex == line.words.lastIndex || word.durationMs >= SUSTAINED_WORD_MIN_MS
        (getLineForOffset(start)..getLineForOffset(end - 1)).mapNotNull { row ->
            val lineStart = getLineStart(row)
            val lineVisibleEnd = getLineEnd(row, visibleEnd = true)
            val from = maxOf(start, lineStart)
            val to = minOf(end, lineVisibleEnd)
            if (from >= to) return@mapNotNull null
            val sliceLayout = if (bloomEligible) textMeasurer.measure(line.text.substring(from, to), style, softWrap = false) else null
            WordSweepSegment(getPathForRange(from, to).getBounds(), getLineTop(row), getLineBottom(row),
                getBidiRunDirection(from) == ResolvedTextDirection.Rtl, from == lineStart, to == lineVisibleEnd, sliceLayout)
        }
    }
}

internal fun Modifier.horizontalEdgeFade(enabled: Boolean, leftFade: Dp = 8.dp, rightFade: Dp = 18.dp): Modifier {
    if (!enabled) return this
    return graphicsLayer(compositingStrategy = CompositingStrategy.Offscreen).drawWithContent {
        drawContent()
        val width = size.width
        if (width <= 0f) return@drawWithContent
        val leftStop = (leftFade.toPx() / width).coerceIn(0f, 0.25f)
        val rightStop = (1f - rightFade.toPx() / width).coerceIn(0.75f, 1f)
        drawRect(Brush.horizontalGradient(0f to Color.Transparent, leftStop to Color.Black, rightStop to Color.Black, 1f to Color.Transparent),
            blendMode = BlendMode.DstIn)
    }
}

@Composable
internal fun LyricScrollSeekIndicator(
    visible: Boolean,
    timeMs: Long,
    onSeek: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val label = formatMillis(timeMs)
    AnimatedVisibility(
        visible = visible,
        modifier = modifier.fillMaxWidth(),
        enter = fadeIn(LiquidMotion.springSnappy()),
        exit = fadeOut(LiquidMotion.springSnappy()),
    ) {
        Row(
            Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Box(
                Modifier.weight(1f).height(0.8.dp).background(
                    Brush.horizontalGradient(
                        0f to Color.Transparent,
                        0.28f to Color.White.copy(alpha = 0.28f),
                        1f to Color.White.copy(alpha = 0.42f),
                    ),
                ),
            )
            Row(
                Modifier.clip(CircleShape)
                    .background(Color.White.copy(alpha = 0.22f), CircleShape)
                    .border(0.7.dp, Color.White.copy(alpha = 0.36f), CircleShape)
                    .semantics { role = Role.Button; contentDescription = "跳转到 $label 播放" }
                    .liquidPress(onClick = onSeek)
                    .padding(start = 7.dp, end = 10.dp, top = 5.dp, bottom = 5.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(3.dp),
            ) {
                Icon(Icons.Rounded.PlayArrow, null, Modifier.size(16.dp), tint = Color.White)
                Text(
                    text = label,
                    color = Color.White.copy(alpha = 0.96f),
                    style = MaterialTheme.typography.labelSmall.tabularNums().copy(fontWeight = FontWeight.SemiBold),
                )
            }
        }
    }
}

@Composable
internal fun BilingualTranslateIcon(
    tint: Color,
    modifier: Modifier = Modifier.size(20.dp),
) {
    val paths = remember { BilingualTranslateIconPaths() }
    Canvas(modifier.graphicsLayer(compositingStrategy = CompositingStrategy.Offscreen)) {
        val scale = size.minDimension / 24f
        val offsetX = (size.width - 24f * scale) * 0.5f
        val offsetY = (size.height - 24f * scale) * 0.5f
        withTransform({
            translate(left = offsetX, top = offsetY)
            scale(scaleX = scale, scaleY = scale, pivot = Offset.Zero)
        }) {
            drawPath(
                path = paths.backBubble,
                color = tint,
                style = Stroke(width = 1.55f, cap = StrokeCap.Round, join = StrokeJoin.Round),
            )
            drawPath(
                path = paths.letterA,
                color = tint,
                style = Stroke(width = 1.35f, cap = StrokeCap.Round, join = StrokeJoin.Round),
            )
            drawRoundRect(
                color = Color.Black,
                topLeft = Offset(9.3f, 9.0f),
                size = Size(13.8f, 12.0f),
                cornerRadius = CornerRadius(3.6f, 3.6f),
                blendMode = BlendMode.Clear,
            )
            drawPath(path = paths.frontBubble, color = tint)
            drawPath(
                path = paths.wenGlyph,
                color = Color.Black,
                style = Stroke(width = 1.32f, cap = StrokeCap.Round, join = StrokeJoin.Round),
                blendMode = BlendMode.Clear,
            )
        }
    }
}

private class BilingualTranslateIconPaths {
    val backBubble: Path = Path().apply {
        moveTo(4.4f, 1.8f)
        lineTo(10.6f, 1.8f)
        arcTo(Rect(7.6f, 1.8f, 13.6f, 7.8f), startAngleDegrees = -90f, sweepAngleDegrees = 90f, forceMoveTo = false)
        lineTo(13.6f, 9.2f)
        arcTo(Rect(7.6f, 6.2f, 13.6f, 12.2f), startAngleDegrees = 0f, sweepAngleDegrees = 90f, forceMoveTo = false)
        lineTo(5.6f, 12.2f)
        quadraticTo(4.0f, 12.2f, 2.2f, 13.8f)
        quadraticTo(2.8f, 12.15f, 1.943f, 10.921f)
        arcTo(Rect(1.4f, 6.2f, 7.4f, 12.2f), startAngleDegrees = 145f, sweepAngleDegrees = 35f, forceMoveTo = false)
        lineTo(1.4f, 4.8f)
        arcTo(Rect(1.4f, 1.8f, 7.4f, 7.8f), startAngleDegrees = 180f, sweepAngleDegrees = 90f, forceMoveTo = false)
        close()
    }

    val letterA: Path = Path().apply {
        moveTo(4.9f, 9.2f)
        lineTo(6.8f, 4.4f)
        lineTo(8.7f, 9.2f)
        moveTo(5.6f, 7.8f)
        lineTo(8.0f, 7.8f)
    }

    val frontBubble: Path = Path().apply {
        moveTo(13.6f, 10.2f)
        lineTo(19.6f, 10.2f)
        arcTo(Rect(16.6f, 10.2f, 22.6f, 16.2f), startAngleDegrees = -90f, sweepAngleDegrees = 90f, forceMoveTo = false)
        lineTo(22.6f, 17.6f)
        arcTo(Rect(16.6f, 14.6f, 22.6f, 20.6f), startAngleDegrees = 0f, sweepAngleDegrees = 35f, forceMoveTo = false)
        quadraticTo(21.25f, 20.47f, 21.92f, 21.86f)
        quadraticTo(22.06f, 22.22f, 21.62f, 22.10f)
        quadraticTo(20.0f, 20.6f, 18.4f, 20.6f)
        lineTo(13.6f, 20.6f)
        arcTo(Rect(10.6f, 14.6f, 16.6f, 20.6f), startAngleDegrees = 90f, sweepAngleDegrees = 90f, forceMoveTo = false)
        lineTo(10.6f, 13.2f)
        arcTo(Rect(10.6f, 10.2f, 16.6f, 16.2f), startAngleDegrees = 180f, sweepAngleDegrees = 90f, forceMoveTo = false)
        close()
    }

    val wenGlyph: Path = Path().apply {
        moveTo(16.6f, 12.0f)
        lineTo(16.6f, 12.9f)
        moveTo(13.4f, 13.6f)
        lineTo(19.8f, 13.6f)
        moveTo(18.0f, 13.7f)
        quadraticTo(17.0f, 16.9f, 13.9f, 18.7f)
        moveTo(15.1f, 14.3f)
        quadraticTo(16.3f, 16.9f, 19.3f, 18.7f)
    }
}
