@file:JvmName("LiquidGlassComponentsKt")
@file:JvmMultifileClass

package cn.toside.music.liquid.ui.components

import android.graphics.Bitmap
import android.graphics.drawable.BitmapDrawable
import android.os.Build
import android.util.Log
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameMillis
import androidx.compose.ui.Modifier
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.colorspace.ColorSpaces
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.platform.LocalContext
import coil.imageLoader
import coil.request.ImageRequest
import coil.request.SuccessResult
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin

@Immutable
data class CoverPaletteColors(
    val primary: Color,
    val secondary: Color,
    val darkMuted: Color,
    val darkVibrant: Color,
    val dominant: Color,
    val vibrant: Color,
    val accent: Color,
    val onBackground: Color = Color.White,
    val isFromCover: Boolean = false,
) {
    val meshColors: List<Color>
        get() = listOf(vibrant, darkVibrant, dominant, darkMuted)
}

private const val COVER_SAMPLE_SIZE = 32
private const val COVER_LOAD_TIMEOUT_MS = 5_000L
private const val MESH_COLOR_CROSSFADE_MS = 850
private const val MESH_FRAME_INTERVAL_MS = 33L
private const val MESH_PERIOD_MS = 16_000L
private const val MESH_LOOP_MS = MESH_PERIOD_MS * 10
private val MeshBase = Color(0xFF0E0E15)
private val MeshDefaults = listOf(Color(0xFF4A2545), Color(0xFF223354), Color(0xFF7B2846), Color(0xFF1D2436))
private val CoverFallbackDark = CoverPaletteColors(
    primary = Color(0xFF3A1A28), secondary = Color(0xFF1A1426), darkMuted = Color(0xFF1D2436),
    darkVibrant = Color(0xFF4A2545), dominant = Color(0xFF32233C), vibrant = Color(0xFF7B2846),
    accent = Color(0xFFFF375F),
)
private val CoverFallbackLight = CoverPaletteColors(
    primary = Color(0xFF4F1828), secondary = Color(0xFF231629), darkMuted = Color(0xFF283044),
    darkVibrant = Color(0xFF6B223B), dominant = Color(0xFF44283D), vibrant = Color(0xFF9E2B4E),
    accent = Color(0xFFFA2D48),
)

@Composable
fun rememberCoverPalette(imageUrl: String?, isDark: Boolean = true): CoverPaletteColors {
    val context = LocalContext.current
    val fallback = if (isDark) CoverFallbackDark else CoverFallbackLight
    var target by remember(context, isDark) { mutableStateOf(fallback) }
    LaunchedEffect(context, imageUrl, isDark) {
        target = if (imageUrl.isNullOrBlank()) fallback else withContext(Dispatchers.IO) {
            val request = ImageRequest.Builder(context).data(imageUrl).size(128)
                .allowHardware(false).bitmapConfig(Bitmap.Config.ARGB_8888).build()
            try {
                val result = withTimeoutOrNull(COVER_LOAD_TIMEOUT_MS) { context.imageLoader.execute(request) }
                val bitmap = ((result as? SuccessResult)?.drawable as? BitmapDrawable)?.bitmap
                if (bitmap == null || bitmap.isRecycled) fallback else extractCoverPalette(bitmap, isDark) ?: fallback
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (error: RuntimeException) {
                Log.w("LiquidCoverPalette", "Could not sample cover pixels", error)
                fallback
            }
        }
    }
    return target.copy(
        primary = animateMeshColor(target.primary, "cover_primary").value,
        secondary = animateMeshColor(target.secondary, "cover_secondary").value,
        darkMuted = animateMeshColor(target.darkMuted, "cover_dark_muted").value,
        darkVibrant = animateMeshColor(target.darkVibrant, "cover_dark_vibrant").value,
        dominant = animateMeshColor(target.dominant, "cover_dominant").value,
        vibrant = animateMeshColor(target.vibrant, "cover_vibrant").value,
        accent = animateMeshColor(target.accent, "cover_accent").value,
    )
}

// Compose's Color vector converter interpolates in OkLab before converting to the target color space.
@Composable
private fun animateMeshColor(color: Color, label: String) = animateColorAsState(
    targetValue = color,
    animationSpec = tween(MESH_COLOR_CROSSFADE_MS, easing = FastOutSlowInEasing),
    label = label,
)

internal fun extractCoverPalette(bitmap: Bitmap, dark: Boolean = true): CoverPaletteColors? {
    val pixels = sampleCoverPixels(bitmap) ?: return null
    val colors = pixels.mapNotNullColors().ifEmpty { pixels.mapNotNullGrayscaleFallback() }
    if (colors.isEmpty()) return null
    val (base, saturated, depth, contrast) = dominantColors(colors)
    return CoverPaletteColors(
        primary = base.tone(if (dark) 0.34f else 0.40f, 0.10f),
        secondary = depth.tone(if (dark) 0.27f else 0.31f, 0.08f),
        darkMuted = contrast.tone(0.33f, 0.08f),
        darkVibrant = depth.tone(0.40f, 0.13f),
        dominant = base.tone(0.46f, 0.13f),
        vibrant = saturated.tone(0.56f, 0.17f),
        accent = saturated.tone(0.68f, 0.22f),
        isFromCover = true,
    )
}

private fun sampleCoverPixels(bitmap: Bitmap): IntArray? {
    val readable = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && bitmap.config == Bitmap.Config.HARDWARE) {
        bitmap.copy(Bitmap.Config.ARGB_8888, false) ?: return null
    } else {
        bitmap
    }
    try {
        val sample = Bitmap.createScaledBitmap(readable, COVER_SAMPLE_SIZE, COVER_SAMPLE_SIZE, true)
        try {
            return IntArray(COVER_SAMPLE_SIZE * COVER_SAMPLE_SIZE).also {
                sample.getPixels(it, 0, COVER_SAMPLE_SIZE, 0, 0, COVER_SAMPLE_SIZE, COVER_SAMPLE_SIZE)
            }
        } finally {
            if (sample !== readable) sample.recycle()
        }
    } finally {
        if (readable !== bitmap) readable.recycle()
    }
}

private fun IntArray.mapNotNullColors(): List<LabColor> = mapNotNullPixel { pixel ->
    val source = Color(pixel)
    if (source.alpha < 0.5f || minOf(source.red, source.green, source.blue) >= 0.94f) {
        return@mapNotNullPixel null
    }
    val r = contrast(source.red, 0.4f)
    val g = contrast(source.green, 0.4f)
    val b = contrast(source.blue, 0.4f)
    val luma = 0.2126f * r + 0.7152f * g + 0.0722f * b
    fun process(channel: Float): Float = (contrast(luma + 3f * (channel - luma), 1.7f) * 0.75f).coerceIn(0f, 1f)
    val lab = Color(process(r), process(g), process(b)).convert(ColorSpaces.Oklab)
    LabColor(lab.red, lab.green, lab.blue).takeIf { it.chroma >= 0.025f && it.l >= 0.12f }
}

private fun IntArray.mapNotNullGrayscaleFallback(): List<LabColor> = mapNotNullPixel { pixel ->
    val source = Color(pixel)
    if (source.alpha < 0.5f) return@mapNotNullPixel null
    val lab = source.convert(ColorSpaces.Oklab)
    LabColor(lab.red.coerceIn(0.18f, 0.72f), 0f, 0f)
}

private inline fun IntArray.mapNotNullPixel(transform: (Int) -> LabColor?): List<LabColor> = buildList {
    for (pixel in this@mapNotNullPixel) transform(pixel)?.let(::add)
}

private fun contrast(value: Float, factor: Float): Float = (value - 0.5f) * factor + 0.5f

private data class LabColor(val l: Float, val a: Float, val b: Float) {
    val chroma: Float get() = hypot(a, b)

    fun distanceSquared(other: LabColor): Float {
        val ld = (l - other.l) * 0.65f
        val ad = a - other.a
        val bd = b - other.b
        return ld * ld + ad * ad + bd * bd
    }

    fun tone(lightness: Float, minChroma: Float): Color {
        if (chroma < 0.001f) {
            return Color(lightness, 0f, 0f, colorSpace = ColorSpaces.Oklab).convert(ColorSpaces.Srgb)
        }
        val boost = minChroma.coerceAtLeast(chroma) / chroma
        return Color(lightness, a * boost, b * boost, colorSpace = ColorSpaces.Oklab).convert(ColorSpaces.Srgb)
    }
}

private class LabCluster {
    var count = 0
        private set
    private var l = 0f
    private var a = 0f
    private var b = 0f

    fun add(color: LabColor) {
        count++
        l += color.l
        a += color.a
        b += color.b
    }

    fun mean() = LabColor(l / count, a / count, b / count)
}

private fun dominantColors(colors: List<LabColor>): List<LabColor> {
    val seed = colors.maxBy { it.chroma }
    var centers: List<LabColor> = buildList {
        add(seed)
        repeat(3) {
            add(colors.maxBy { color -> minOf { center -> center.distanceSquared(color) } })
        }
    }
    var sorted = centers
    repeat(6) {
        val clusters = List(4) { LabCluster() }
        for (color in colors) {
            val index = centers.indices.minBy { centers[it].distanceSquared(color) }
            clusters[index].add(color)
        }
        centers = centers.mapIndexed { i, center -> clusters[i].meanOr(center) }
        sorted = clusters.sortedByDescending { it.count }.map { it.meanOr(seed) }
    }
    val base = sorted[0]
    val vibrant = sorted.maxBy { it.chroma }
    val depth = sorted.drop(1).firstOrNull { it.distanceSquared(base) > 0.001f } ?: base
    val contrast = sorted.maxBy { it.distanceSquared(base) + it.distanceSquared(depth) }
    return listOf(base, vibrant, depth, contrast)
}

private fun LabCluster.meanOr(fallback: LabColor): LabColor = if (count == 0) fallback else mean().let {
    if (it.chroma < 0.025f) fallback else it
}

/** Opaque cover-derived ambient background. Pausing freezes the motion phase until playback resumes. */
@Composable
fun FluidMeshBackground(
    colors: List<Color>,
    modifier: Modifier = Modifier,
    animateMovement: Boolean = true,
) = FluidMeshBackground(colors, modifier, animateMovement, isPlaying = true, lyricScrim = 0f, coverUrl = null)

@Composable
fun FluidMeshBackground(
    colors: List<Color>,
    modifier: Modifier = Modifier,
    animateMovement: Boolean = true,
    isPlaying: Boolean = true,
    lyricScrim: Float = 0f,
    coverUrl: String? = null,
) {
    if (!coverUrl.isNullOrBlank() && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && canUseCoverFluidShader()) {
        CoverFluidBackground(
            coverUrl = coverUrl,
            fallbackColors = colors,
            isPlaying = isPlaying,
            animateMovement = animateMovement,
            lyricScrim = lyricScrim,
            modifier = modifier,
        )
    } else {
        FluidMeshFallbackCanvas(colors, animateMovement, isPlaying, lyricScrim, modifier)
    }
}

@Composable
internal fun FluidMeshFallbackCanvas(
    colors: List<Color>,
    animateMovement: Boolean,
    isPlaying: Boolean,
    lyricScrim: Float,
    modifier: Modifier = Modifier,
) {
    val targetColors = remember(colors) {
        List(4) { i -> colors.getOrElse(i) { MeshDefaults[i] } }
    }
    var displayedColors by remember { mutableStateOf(targetColors) }
    var lastCommittedTargets by remember { mutableStateOf(targetColors) }
    var motionDisabled by remember { mutableStateOf(false) }
    val latestTargets by rememberUpdatedState(targetColors)
    var elapsed by remember { mutableLongStateOf(0L) }

    // If tracks change while paused or animations disabled, reflect the new cover palette immediately without snapping mid-pause.
    LaunchedEffect(targetColors, isPlaying, animateMovement, motionDisabled) {
        if ((!isPlaying || !animateMovement || motionDisabled) && targetColors != lastCommittedTargets) {
            displayedColors = targetColors
            lastCommittedTargets = targetColors
        }
    }

    LaunchedEffect(isPlaying, animateMovement) {
        if (!isPlaying || !animateMovement) return@LaunchedEffect
        val motionScale = coroutineContext[MotionDurationScale]?.scaleFactor ?: 1f
        motionDisabled = motionScale <= 0f
        if (motionDisabled) {
            displayedColors = latestTargets
            lastCommittedTargets = latestTargets
            return@LaunchedEffect
        }
        var lastDraw = withFrameMillis { it }
        while (true) {
            val now = withFrameMillis { it }
            val frameDelta = now - lastDraw
            if (frameDelta < MESH_FRAME_INTERVAL_MS) continue
            elapsed = (elapsed + frameDelta) % MESH_LOOP_MS
            val targets = latestTargets
            val blend = (frameDelta / 220f).coerceIn(0f, 1f)
            if (displayedColors != targets) {
                var allSettled = true
                displayedColors = List(4) { i ->
                    val c = displayedColors[i]
                    val t = targets[i]
                    if (kotlin.math.abs(c.red - t.red) + kotlin.math.abs(c.green - t.green) + kotlin.math.abs(c.blue - t.blue) < 0.012f) {
                        t
                    } else {
                        allSettled = false
                        lerp(c, t, blend)
                    }
                }
                if (allSettled) lastCommittedTargets = targets
            }
            lastDraw = now
        }
    }
    Canvas(modifier.fillMaxSize()) {
        if (size.minDimension > 0f) {
            val phase = 0.7f + elapsed * (2.0 * PI / MESH_PERIOD_MS).toFloat()
            drawMesh(
                displayedColors[0],
                displayedColors[1],
                displayedColors[2],
                displayedColors[3],
                phase,
                lyricScrim.coerceIn(0f, 1f),
            )
        }
    }
}

internal fun DrawScope.drawFluidMeshSnapshot(colors: List<Color>, phase: Float, lyricScrim: Float) {
    drawMesh(
        colors.getOrElse(0) { MeshDefaults[0] },
        colors.getOrElse(1) { MeshDefaults[1] },
        colors.getOrElse(2) { MeshDefaults[2] },
        colors.getOrElse(3) { MeshDefaults[3] },
        phase,
        lyricScrim,
    )
}

private fun DrawScope.drawMesh(c0: Color, c1: Color, c2: Color, c3: Color, p: Float, lyricScrim: Float) {
    val w = size.width
    val h = size.height
    drawRect(Brush.verticalGradient(0f to c3.copy(alpha = 1f), 0.5f to c0.copy(alpha = 1f), 1f to MeshBase))
    drawMeshBlob(c0, Offset(w * (0.24f + 0.18f * cos(p)), h * (0.20f + 0.12f * sin(p))), 0.74f, 0.88f)
    drawMeshBlob(c1, Offset(w * (0.78f + 0.16f * sin(p * 0.8f + 1.1f)), h * (0.33f + 0.15f * cos(p * 0.8f + 0.4f))), 0.70f, 0.84f)
    drawMeshBlob(c2, Offset(w * (0.34f + 0.20f * sin(p * 1.1f + 2.3f)), h * (0.75f + 0.14f * cos(p * 0.9f))), 0.68f, 0.78f)
    drawMeshBlob(c3, Offset(w * (0.75f + 0.15f * cos(p * 0.7f + 3.1f)), h * (0.83f + 0.10f * sin(p * 1.2f))), 0.64f, 0.68f)
    drawRect(Brush.verticalGradient(0f to Color(0x28000000), 0.5f to Color(0x1C000000), 1f to Color(0x52000000)))
    if (lyricScrim > 0f) drawRect(Brush.verticalGradient(
        0f to Color.Black.copy(alpha = lyricScrim * 0.24f),
        0.5f to Color.Black.copy(alpha = lyricScrim * 0.45f),
        1f to Color.Black.copy(alpha = lyricScrim * 0.30f),
    ))
}

private fun DrawScope.drawMeshBlob(color: Color, center: Offset, spread: Float, opacity: Float) {
    val radius = size.maxDimension * spread
    val brush = Brush.radialGradient(
        listOf(color.copy(alpha = opacity), color.copy(alpha = opacity * 0.26f), color.copy(alpha = 0f)),
        center = center,
        radius = radius,
    )
    drawCircle(brush, radius, center)
}
