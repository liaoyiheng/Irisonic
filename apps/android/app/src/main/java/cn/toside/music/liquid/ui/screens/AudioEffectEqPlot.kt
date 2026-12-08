package cn.toside.music.liquid.ui.screens

import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.player.dsp.*
import cn.toside.music.liquid.ui.components.LiquidMotion
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.tabularNums
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

private val SliderTrackHeight = 4.dp
private val SliderThumbSize = 20.dp
private val SliderTouchHeight = 32.dp
private val EqPlotHeight = 148.dp
private val EqPlotInset = 12.dp
private val EqKnobRestSize = 11.5.dp
private val EqKnobActiveSize = 15.dp
private val EqRange = EQ_MIN_DB..EQ_MAX_DB

@Composable
internal fun IosEffectSliderRow(label: String, value: Float, enabled: Boolean, onValueChange: (Float) -> Unit) {
    val colors = LocalLiquidColors.current
    var scrub by remember { mutableStateOf<Float?>(null) }
    val display = scrub ?: value
    val dragging = scrub != null
    fun change(next: Float) {
        val step = (next.coerceIn(0f, 1f) * 100).roundToInt() / 100f
        if (step != (scrub ?: value)) onValueChange(step)
        scrub = step
    }
    Column(Modifier.fillMaxWidth().padding(top = 12.dp, bottom = 6.dp)) {
        Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween, Alignment.CenterVertically) {
            Text(label, color = colors.textPrimary, style = MaterialTheme.typography.bodyMedium, fontSize = 15.sp, fontWeight = FontWeight.Medium)
            Text(percentLabel(display), color = if (dragging && enabled) colors.accent else colors.textSecondary,
                style = MaterialTheme.typography.bodyMedium.tabularNums(), fontSize = 14.sp,
                fontWeight = if (dragging) FontWeight.SemiBold else FontWeight.Normal)
        }
        Spacer(Modifier.height(2.dp))
        IosContinuousSlider(
            value = display, enabled = enabled, dragging = dragging,
            modifier = Modifier.fillMaxWidth().height(SliderTouchHeight)
                .effectProgress(label, display, percentLabel(display), 0f..1f, steps = 99) { change(it); scrub = null }
                .audioTrackGesture(inset = SliderThumbSize / 2, onValue = ::change, onEnd = { scrub = null }),
        )
    }
}

@Composable
private fun IosContinuousSlider(value: Float, enabled: Boolean, dragging: Boolean, modifier: Modifier = Modifier) {
    val colors = LocalLiquidColors.current
    val railColor = if (colors.isDark) Color(0x47FFFFFF) else colors.separator
    val activeColor = if (enabled) colors.accent else colors.textTertiary
    val thumbScale by animateFloatAsState(if (dragging) 1.12f else 1f, LiquidMotion.springSnappy(), label = "sliderThumbScale")
    val clamped = value.coerceIn(0f, 1f)
    BoxWithConstraints(modifier, contentAlignment = Alignment.CenterStart) {
        val thumbRadius = SliderThumbSize / 2
        val thumbOffsetX = (maxWidth - SliderThumbSize).coerceAtLeast(0.dp) * clamped
        Box(Modifier.fillMaxWidth().height(SliderTrackHeight).clip(CircleShape).background(railColor)) {
            if (clamped > 0f) {
                Box(Modifier.width(thumbOffsetX + thumbRadius).height(SliderTrackHeight).background(activeColor, CircleShape))
            }
        }
        val shadowColor = Color.Black.copy(alpha = if (colors.isDark) 0.42f else 0.22f)
        val thumbOutline = if (colors.isDark) Color.Transparent else Color(0x14000000)
        Box(
            Modifier.offset(x = thumbOffsetX).size(SliderThumbSize)
                .graphicsLayer { scaleX = thumbScale; scaleY = thumbScale }
                .shadow(3.dp, CircleShape, ambientColor = shadowColor, spotColor = shadowColor)
                .background(Color.White, CircleShape)
                .border(0.5.dp, thumbOutline, CircleShape),
        )
    }
}

@Composable
internal fun AudioEffectEqPlot(
    gains: List<Float>, activeBand: Int, enabled: Boolean, onBandChange: (Int, Float) -> Unit, onBandEnd: () -> Unit,
) {
    val colors = LocalLiquidColors.current
    val eqAccent = if (enabled) colors.accent else colors.textTertiary
    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
        Row(Modifier.fillMaxWidth()) {
            EqScaleAxis()
            Box(Modifier.weight(1f)) {
                EqPlotCanvas(gains, eqAccent, colors.separator.copy(alpha = 0.65f), colors.separator)
                Row(Modifier.fillMaxWidth()) {
                    EQ_BAND_LABELS.forEachIndexed { index, label ->
                        EqBandFader(label, gains[index], activeBand == index, enabled, Modifier.weight(1f),
                            onChange = { onBandChange(index, it) }, onEnd = onBandEnd)
                    }
                }
            }
        }
    }
}

@Composable
private fun EqScaleAxis() {
    val colors = LocalLiquidColors.current
    val style = MaterialTheme.typography.labelSmall.tabularNums().copy(fontSize = 9.5.sp, fontWeight = FontWeight.Medium)
    Box(Modifier.width(24.dp).height(EqPlotHeight).padding(end = 4.dp)) {
        Text("+12", Modifier.align(Alignment.TopEnd).padding(top = 6.dp), color = colors.textTertiary, style = style, textAlign = TextAlign.End)
        Text("0", Modifier.align(Alignment.CenterEnd), color = colors.textTertiary, style = style, textAlign = TextAlign.End)
        Text("-12", Modifier.align(Alignment.BottomEnd).padding(bottom = 6.dp), color = colors.textTertiary, style = style, textAlign = TextAlign.End)
    }
}

@Composable
private fun EqPlotCanvas(gains: List<Float>, accent: Color, railColor: Color, baselineColor: Color) {
    Canvas(Modifier.fillMaxWidth().height(EqPlotHeight)) {
        val baseline = center.y
        val inset = EqPlotInset.toPx()
        val span = (size.height - 2f * inset).coerceAtLeast(1f)
        val step = size.width / gains.size
        val points = gains.mapIndexed { index, gain ->
            Offset(step * (index + 0.5f), inset + span * (EQ_MAX_DB - gain) / (EQ_MAX_DB - EQ_MIN_DB))
        }
        drawLine(baselineColor.copy(alpha = 0.35f), Offset(0f, inset), Offset(size.width, inset), strokeWidth = 0.75.dp.toPx())
        drawLine(baselineColor, Offset(0f, baseline), Offset(size.width, baseline), strokeWidth = 1.dp.toPx())
        drawLine(baselineColor.copy(alpha = 0.35f), Offset(0f, size.height - inset), Offset(size.width, size.height - inset), strokeWidth = 0.75.dp.toPx())
        val railWidth = 2.dp.toPx()
        val activeRailWidth = 2.4.dp.toPx()
        points.forEach { pt ->
            drawLine(railColor, Offset(pt.x, inset), Offset(pt.x, size.height - inset), railWidth, StrokeCap.Round)
            if (abs(pt.y - baseline) > 1f) drawLine(accent.copy(alpha = 0.48f), Offset(pt.x, baseline), Offset(pt.x, pt.y), activeRailWidth, StrokeCap.Round)
        }
        fun Path.traceCurve() {
            moveTo(points.first().x, points.first().y)
            points.zipWithNext().forEach { (l, r) -> val m = (l.x + r.x) / 2f; cubicTo(m, l.y, m, r.y, r.x, r.y) }
        }
        val fillPath = Path().apply { traceCurve(); lineTo(points.last().x, baseline); lineTo(points.first().x, baseline); close() }
        drawPath(fillPath, Brush.verticalGradient(0f to accent.copy(alpha = 0.18f), 0.5f to Color.Transparent, 1f to accent.copy(alpha = 0.18f)))
        drawPath(Path().apply { traceCurve() }, accent, style = Stroke(width = 2.dp.toPx(), cap = StrokeCap.Round))
    }
}

@Composable
private fun EqBandFader(
    label: String, gain: Float, active: Boolean, enabled: Boolean, modifier: Modifier, onChange: (Float) -> Unit, onEnd: () -> Unit,
) {
    val colors = LocalLiquidColors.current
    val fraction = ((EQ_MAX_DB - gain) / (EQ_MAX_DB - EQ_MIN_DB)).coerceIn(0f, 1f)
    val knobSize by animateDpAsState(if (active) EqKnobActiveSize else EqKnobRestSize, LiquidMotion.springSnappy(), label = "eqKnobSize")
    val ringColor = if (enabled) colors.accent else colors.textTertiary
    val shadowColor = Color.Black.copy(alpha = if (colors.isDark) 0.45f else 0.24f)
    Column(modifier, horizontalAlignment = Alignment.CenterHorizontally) {
        Box(
            Modifier.fillMaxWidth().height(EqPlotHeight)
                .effectProgress("$label 频段", gain, decibelLabel(gain), EqRange, steps = 47) { onChange(it); onEnd() }
                .audioTrackGesture(vertical = true, inset = EqPlotInset, onEnd = onEnd) { onChange(EQ_MAX_DB - it * (EQ_MAX_DB - EQ_MIN_DB)) },
            contentAlignment = Alignment.TopCenter,
        ) {
            Box(Modifier.offset(y = EqPlotInset + (EqPlotHeight - EqPlotInset * 2) * fraction - knobSize / 2).size(knobSize)
                .shadow(if (active) 4.dp else 2.dp, CircleShape, ambientColor = shadowColor, spotColor = shadowColor)
                .background(if (enabled) Color.White else Color.White.copy(alpha = 0.85f), CircleShape)
                .border(if (active) 2.dp else 1.5.dp, ringColor, CircleShape))
        }
        Spacer(Modifier.height(6.dp))
        Text(label, color = if (active) colors.accent else colors.textTertiary,
            style = MaterialTheme.typography.labelSmall.tabularNums(), fontSize = 10.sp,
            fontWeight = if (active) FontWeight.Bold else FontWeight.Medium, maxLines = 1)
    }
}

internal fun Modifier.effectProgress(
    label: String, value: Float, status: String, range: ClosedFloatingPointRange<Float>, steps: Int, onChange: (Float) -> Unit,
) = semantics {
    contentDescription = label
    stateDescription = status
    progressBarRangeInfo = ProgressBarRangeInfo(value, range, steps)
    setProgress { next -> next.isFinite() && next.coerceIn(range) != value && run { onChange(next); true } }
}

@Composable
internal fun EffectCapsuleTrack(value: Float, dragging: Boolean, activeHeight: Dp, rail: Color, fill: Color, modifier: Modifier) {
    val thickness by animateDpAsState(if (dragging) activeHeight else 6.dp, LiquidMotion.springSnappy(), label = "capsuleHeight")
    Box(modifier, contentAlignment = Alignment.CenterStart) {
        Box(Modifier.fillMaxWidth().height(thickness).clip(CircleShape).background(rail)) {
            Box(Modifier.fillMaxWidth(value).height(thickness).background(fill, CircleShape))
        }
    }
}

@Composable
internal fun Modifier.audioTrackGesture(
    vertical: Boolean = false, inset: Dp = 0.dp, onEnd: () -> Unit = {}, onValue: (Float) -> Unit,
): Modifier {
    val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val change by rememberUpdatedState(onValue)
    val end by rememberUpdatedState(onEnd)
    return pointerInput(vertical, rtl, inset) {
        awaitEachGesture {
            val down = awaitFirstDown()
            val padding = inset.toPx()
            fun emit(position: Offset) {
                val length = if (vertical) size.height else size.width
                val coordinate = if (vertical) position.y else position.x
                val fraction = ((coordinate - padding) / (length - 2 * padding).coerceAtLeast(1f)).coerceIn(0f, 1f)
                change(if (!vertical && rtl) 1f - fraction else fraction)
            }
            var claimed = vertical
            try {
                if (claimed) { down.consume(); emit(down.position) }
                while (true) {
                    val pointer = awaitPointerEvent().changes.firstOrNull { it.id == down.id } ?: break
                    if (pointer.isConsumed) break
                    val delta = pointer.position - down.position
                    if (!claimed && abs(delta.y) > viewConfiguration.touchSlop && abs(delta.y) > abs(delta.x)) break
                    if (claimed || !pointer.pressed || abs(delta.x) > viewConfiguration.touchSlop) {
                        pointer.consume()
                        if (!claimed || pointer.position != pointer.previousPosition) emit(pointer.position)
                        claimed = true
                    }
                    if (!pointer.pressed) break
                }
            } finally {
                if (claimed) end()
            }
        }
    }
}

internal fun bandFrequencyReadout(index: Int): String =
    EQ_BAND_FREQUENCIES_HZ.getOrElse(index) { 1000 }.let { if (it >= 1000) "${it / 1000} kHz" else "$it Hz" }

internal fun percentLabel(value: Float): String = "${(value * 100).roundToInt()}%"
internal fun decibelLabel(value: Float): String = String.format(Locale.ROOT, "%+.1f dB", value)
