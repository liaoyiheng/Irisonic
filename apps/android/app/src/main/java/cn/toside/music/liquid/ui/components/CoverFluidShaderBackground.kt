package cn.toside.music.liquid.ui.components

import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Canvas as AndroidCanvas
import android.graphics.Paint as AndroidPaint
import android.graphics.Rect
import android.graphics.RuntimeShader
import android.graphics.Shader
import android.graphics.drawable.BitmapDrawable
import android.os.Build
import android.util.Log
import androidx.annotation.RequiresApi
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameMillis
import androidx.compose.ui.Modifier
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalInspectionMode
import coil.imageLoader
import coil.request.ImageRequest
import coil.request.SuccessResult
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.math.PI
import kotlin.math.min
import kotlin.math.roundToInt

private const val FLUID_SHADER_TAG = "CoverFluidShader"
internal const val FLUID_TEX_SIZE = 64
private const val FLUID_LOAD_SIZE = 96
private const val FLUID_LOAD_TIMEOUT_MS = 5_000L
private const val FLUID_BLUR_RADIUS = 5
private const val FLUID_BLUR_PASSES = 3
private const val FLUID_FRAME_INTERVAL_MS = 33L
private const val FLUID_PERIOD_MS = 64_000L
private const val FLUID_INTRO_MS = 650
private const val FLUID_CROSSFADE_MS = 900

private const val COVER_FLUID_AGSL = """
    uniform shader coverCurrent;
    uniform shader coverPrevious;
    uniform float2 resolution;
    uniform float texSize;
    uniform float phase;
    uniform float mixFactor;
    uniform float lyricScrim;

    float2 fluidUv(float2 p, float angle, float zoom, float2 drift, float warpAmp, float warpPhase) {
        float c = cos(angle);
        float s = sin(angle);
        float2 q = float2(p.x * c - p.y * s, p.x * s + p.y * c) * zoom;
        float2 warp = float2(
            sin(q.y * 3.1 + warpPhase),
            cos(q.x * 2.9 - warpPhase * 0.85)
        ) * warpAmp;
        return (q + warp + 0.5 + drift) * texSize;
    }

    float3 blendFluidLayers(float3 baseCol, float3 midCol, float3 hiCol, float3 deepCol, float2 p) {
        float3 col = mix(baseCol, midCol, 0.48);
        float upperMask = smoothstep(-0.65, 0.45, -p.y) * 0.34 + 0.14;
        float3 screenCol = 1.0 - (1.0 - col) * (1.0 - hiCol * 0.72);
        col = mix(col, screenCol, upperMask);
        float depthMask = smoothstep(-0.25, 0.68, p.y) * 0.34 + 0.12;
        return mix(col, deepCol * 0.78, depthMask);
    }

    float3 gradeFluid(float3 col, float2 normUv, float scrim) {
        float luma = dot(col, float3(0.2126, 0.7152, 0.0722));
        col = clamp(mix(float3(luma), col, 1.34), 0.0, 1.0);
        float3 curve = clamp((col + 0.04) / 1.08, 0.0, 1.0);
        col = curve * curve * (3.0 - 2.0 * curve);

        float gradedLuma = dot(col, float3(0.2126, 0.7152, 0.0722));
        if (gradedLuma > 0.42) {
            float targetLuma = 0.42 + (gradedLuma - 0.42) * 0.40;
            col *= targetLuma / max(gradedLuma, 0.001);
        }

        float2 centered = normUv - 0.5;
        float vignette = 1.0 - dot(centered, centered) * 0.36;
        float verticalShade = mix(0.92, 0.72, smoothstep(0.0, 1.0, normUv.y));
        col = col * vignette * verticalShade + float3(0.020, 0.020, 0.028);

        float scrimFactor = mix(1.0, 0.72, clamp(scrim, 0.0, 1.0));
        return clamp(col * scrimFactor, 0.0, 1.0);
    }

    half4 main(float2 fragCoord) {
        float2 safeRes = max(resolution, float2(1.0));
        float2 normUv = fragCoord / safeRes;
        float2 p = (fragCoord - safeRes * 0.5) / max(safeRes.x, safeRes.y);

        float2 uv0 = fluidUv(p,  phase,              0.64, float2(sin(phase), cos(phase)) * 0.09,                    0.055,  phase * 2.0);
        float2 uv1 = fluidUv(p, -phase * 2.0 + 1.15, 0.76, float2(cos(phase * 2.0), sin(phase)) * 0.11,              0.080, -phase * 3.0 + 1.7);
        float2 uv2 = fluidUv(p,  phase * 3.0 + 2.35, 0.56, float2(sin(phase * 2.0 + 1.0), -cos(phase * 2.0)) * 0.13, 0.065,  phase * 3.0 + 3.1);
        float2 uv3 = fluidUv(p, -phase + 4.05,       0.86, float2(-cos(phase), sin(phase * 2.0 + 0.8)) * 0.08,       0.045, -phase * 2.0 + 4.4);

        float3 cur = blendFluidLayers(
            float3(coverCurrent.eval(uv0).rgb),
            float3(coverCurrent.eval(uv1).rgb),
            float3(coverCurrent.eval(uv2).rgb),
            float3(coverCurrent.eval(uv3).rgb),
            p
        );

        float3 col = cur;
        if (mixFactor < 0.999) {
            float3 prev = blendFluidLayers(
                float3(coverPrevious.eval(uv0).rgb),
                float3(coverPrevious.eval(uv1).rgb),
                float3(coverPrevious.eval(uv2).rgb),
                float3(coverPrevious.eval(uv3).rgb),
                p
            );
            float t = clamp(mixFactor, 0.0, 1.0);
            col = mix(prev, cur, t * t * (3.0 - 2.0 * t));
        }

        col = gradeFluid(col, normUv, lyricScrim);
        float dither = fract(52.9829189 * fract(dot(fragCoord, float2(0.06711056, 0.00583715)))) - 0.5;
        col = clamp(col + dither / 255.0, 0.0, 1.0);
        return half4(half3(col), 1.0);
    }
"""

internal fun isCoverFluidShaderSupported(
    sdkInt: Int = Build.VERSION.SDK_INT,
    fingerprint: String? = Build.FINGERPRINT,
): Boolean = sdkInt >= Build.VERSION_CODES.TIRAMISU && !fingerprint.equals("robolectric", ignoreCase = true)

@Composable
internal fun canUseCoverFluidShader(): Boolean = !LocalInspectionMode.current && isCoverFluidShaderSupported()

@RequiresApi(Build.VERSION_CODES.TIRAMISU)
private class FluidCoverTexture(val url: String, val bitmap: Bitmap) {
    val shader: BitmapShader = BitmapShader(bitmap, Shader.TileMode.MIRROR, Shader.TileMode.MIRROR).apply {
        filterMode = BitmapShader.FILTER_MODE_LINEAR
    }
}

@RequiresApi(Build.VERSION_CODES.TIRAMISU)
private class FluidCoverTransitionState {
    var current by mutableStateOf<FluidCoverTexture?>(null)
    var previous by mutableStateOf<FluidCoverTexture?>(null)
    val introAlpha = Animatable(0f)
    val crossfade = Animatable(1f)

    suspend fun transitionTo(loaded: FluidCoverTexture?, reduceMotion: Boolean) {
        if (loaded == null) {
            if (current == null) return
            if (reduceMotion) introAlpha.snapTo(0f)
            else introAlpha.animateTo(0f, tween(FLUID_INTRO_MS, easing = FastOutSlowInEasing))
            current = null
            previous = null
            return
        }
        val prev = current
        if (prev == null) {
            current = loaded
            previous = null
            crossfade.snapTo(1f)
            if (reduceMotion) introAlpha.snapTo(1f)
            else introAlpha.animateTo(1f, tween(FLUID_INTRO_MS, easing = FastOutSlowInEasing))
            return
        }
        previous = prev
        current = loaded
        if (reduceMotion) {
            crossfade.snapTo(1f)
            previous = null
            return
        }
        crossfade.snapTo(0f)
        crossfade.animateTo(1f, tween(FLUID_CROSSFADE_MS, easing = FastOutSlowInEasing))
        previous = null
    }
}

@RequiresApi(Build.VERSION_CODES.TIRAMISU)
@Composable
internal fun CoverFluidBackground(
    coverUrl: String,
    fallbackColors: List<Color>,
    isPlaying: Boolean,
    animateMovement: Boolean,
    lyricScrim: Float,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val coverState = remember { FluidCoverTransitionState() }
    var shaderFailed by remember { mutableStateOf(false) }
    var elapsedMs by remember { mutableLongStateOf(0L) }

    LaunchedEffect(context, coverUrl) {
        if (coverState.current?.url == coverUrl) return@LaunchedEffect
        val loaded = loadBlurredCoverTexture(context, coverUrl)
        val motionScale = coroutineContext[MotionDurationScale]?.scaleFactor ?: 1f
        coverState.transitionTo(loaded, reduceMotion = !animateMovement || motionScale <= 0f)
    }

    LaunchedEffect(isPlaying, animateMovement, coverState.current != null, shaderFailed) {
        if (!isPlaying || !animateMovement || coverState.current == null || shaderFailed) return@LaunchedEffect
        val motionScale = coroutineContext[MotionDurationScale]?.scaleFactor ?: 1f
        if (motionScale <= 0f) return@LaunchedEffect
        var lastDraw = withFrameMillis { it }
        while (true) {
            val now = withFrameMillis { it }
            val delta = now - lastDraw
            if (delta < FLUID_FRAME_INTERVAL_MS) continue
            elapsedMs = (elapsedMs + delta) % FLUID_PERIOD_MS
            lastDraw = now
        }
    }

    val active = coverState.current
    val showFallback = shaderFailed || active == null || coverState.introAlpha.value < 0.999f
    Box(modifier.fillMaxSize()) {
        if (showFallback) {
            FluidMeshFallbackCanvas(
                colors = fallbackColors,
                animateMovement = animateMovement,
                isPlaying = isPlaying,
                lyricScrim = lyricScrim,
                modifier = Modifier.fillMaxSize(),
            )
        }
        if (active != null && !shaderFailed) {
            CoverFluidShaderCanvas(
                current = active,
                previous = coverState.previous ?: active,
                fallbackColors = fallbackColors,
                phase = (0.7f + elapsedMs * (2.0 * PI / FLUID_PERIOD_MS)).toFloat(),
                mixFactor = coverState.crossfade.value,
                alpha = coverState.introAlpha.value,
                lyricScrim = lyricScrim,
                onShaderFailure = { shaderFailed = true },
            )
        }
    }
}

@RequiresApi(Build.VERSION_CODES.TIRAMISU)
@Composable
private fun CoverFluidShaderCanvas(
    current: FluidCoverTexture,
    previous: FluidCoverTexture,
    fallbackColors: List<Color>,
    phase: Float,
    mixFactor: Float,
    alpha: Float,
    lyricScrim: Float,
    onShaderFailure: () -> Unit,
) {
    val runtimeShader = remember {
        runCatching { RuntimeShader(COVER_FLUID_AGSL) }
            .onFailure { Log.w(FLUID_SHADER_TAG, "RuntimeShader init failed", it) }
            .getOrNull()
    }
    val paint = remember { AndroidPaint(AndroidPaint.ANTI_ALIAS_FLAG) }
    if (runtimeShader == null) {
        LaunchedEffect(Unit) { onShaderFailure() }
        return
    }
    Canvas(Modifier.fillMaxSize()) {
        if (size.minDimension <= 0f) return@Canvas
        val nativeCanvas = drawContext.canvas.nativeCanvas
        if (!nativeCanvas.isHardwareAccelerated) {
            drawFluidMeshSnapshot(fallbackColors, phase, lyricScrim.coerceIn(0f, 1f))
            return@Canvas
        }
        runCatching {
            runtimeShader.setInputShader("coverCurrent", current.shader)
            runtimeShader.setInputShader("coverPrevious", previous.shader)
            runtimeShader.setFloatUniform("resolution", size.width, size.height)
            runtimeShader.setFloatUniform("texSize", FLUID_TEX_SIZE.toFloat())
            runtimeShader.setFloatUniform("phase", phase)
            runtimeShader.setFloatUniform("mixFactor", mixFactor.coerceIn(0f, 1f))
            runtimeShader.setFloatUniform("lyricScrim", lyricScrim.coerceIn(0f, 1f))
            paint.shader = runtimeShader
            paint.alpha = (alpha.coerceIn(0f, 1f) * 255f).roundToInt()
            nativeCanvas.drawRect(0f, 0f, size.width, size.height, paint)
        }.onFailure {
            Log.w(FLUID_SHADER_TAG, "RuntimeShader draw failed", it)
            drawFluidMeshSnapshot(fallbackColors, phase, lyricScrim.coerceIn(0f, 1f))
            onShaderFailure()
        }
    }
}

@RequiresApi(Build.VERSION_CODES.TIRAMISU)
private suspend fun loadBlurredCoverTexture(
    context: android.content.Context,
    coverUrl: String,
): FluidCoverTexture? = withContext(Dispatchers.IO) {
    val request = ImageRequest.Builder(context)
        .data(coverUrl)
        .size(FLUID_LOAD_SIZE)
        .allowHardware(false)
        .bitmapConfig(Bitmap.Config.ARGB_8888)
        .build()
    try {
        val result = withTimeoutOrNull(FLUID_LOAD_TIMEOUT_MS) { context.imageLoader.execute(request) }
        val bitmap = ((result as? SuccessResult)?.drawable as? BitmapDrawable)?.bitmap
        if (bitmap == null || bitmap.isRecycled) return@withContext null
        prepareFluidCoverBitmap(bitmap)?.let { FluidCoverTexture(coverUrl, it) }
    } catch (cancelled: CancellationException) {
        throw cancelled
    } catch (error: RuntimeException) {
        Log.w(FLUID_SHADER_TAG, "Could not prepare fluid cover bitmap", error)
        null
    }
}

internal fun prepareFluidCoverBitmap(source: Bitmap, targetSize: Int = FLUID_TEX_SIZE): Bitmap? {
    if (source.isRecycled || source.width <= 0 || source.height <= 0 || targetSize <= 0) return null
    val readable = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && source.config == Bitmap.Config.HARDWARE) {
        source.copy(Bitmap.Config.ARGB_8888, false) ?: return null
    } else {
        source
    }
    try {
        val out = Bitmap.createBitmap(targetSize, targetSize, Bitmap.Config.ARGB_8888)
        val side = min(readable.width, readable.height)
        val left = (readable.width - side) / 2
        val top = (readable.height - side) / 2
        val srcRect = Rect(left, top, left + side, top + side)
        val dstRect = Rect(0, 0, targetSize, targetSize)
        val paint = AndroidPaint(AndroidPaint.FILTER_BITMAP_FLAG)
        AndroidCanvas(out).drawBitmap(readable, srcRect, dstRect, paint)
        val pixels = IntArray(targetSize * targetSize)
        out.getPixels(pixels, 0, targetSize, 0, 0, targetSize, targetSize)
        blurArgbBuffer(pixels, targetSize, targetSize, FLUID_BLUR_RADIUS, FLUID_BLUR_PASSES)
        out.setPixels(pixels, 0, targetSize, 0, 0, targetSize, targetSize)
        return out
    } finally {
        if (readable !== source) readable.recycle()
    }
}

/** Separable mirrored box blur approximated to Gaussian across multiple passes. */
internal fun blurArgbBuffer(
    pixels: IntArray,
    width: Int,
    height: Int,
    radius: Int,
    passes: Int = 3,
) {
    if (width <= 1 || height <= 1 || radius <= 0 || passes <= 0 || pixels.size < width * height) return
    val scratch = IntArray(width * height)
    repeat(passes) {
        blurHorizontal(pixels, scratch, width, height, radius)
        blurVertical(scratch, pixels, width, height, radius)
    }
}

private fun blurHorizontal(src: IntArray, dst: IntArray, width: Int, height: Int, radius: Int) {
    val window = radius * 2 + 1
    for (y in 0 until height) {
        val row = y * width
        var sumR = 0
        var sumG = 0
        var sumB = 0
        for (k in -radius..radius) {
            val px = src[row + mirrorIndex(k, width)]
            sumR += (px shr 16) and 0xFF
            sumG += (px shr 8) and 0xFF
            sumB += px and 0xFF
        }
        for (x in 0 until width) {
            dst[row + x] = (0xFF shl 24) or ((sumR / window) shl 16) or ((sumG / window) shl 8) or (sumB / window)
            val addPx = src[row + mirrorIndex(x + radius + 1, width)]
            val subPx = src[row + mirrorIndex(x - radius, width)]
            sumR += ((addPx shr 16) and 0xFF) - ((subPx shr 16) and 0xFF)
            sumG += ((addPx shr 8) and 0xFF) - ((subPx shr 8) and 0xFF)
            sumB += (addPx and 0xFF) - (subPx and 0xFF)
        }
    }
}

private fun blurVertical(src: IntArray, dst: IntArray, width: Int, height: Int, radius: Int) {
    val window = radius * 2 + 1
    for (x in 0 until width) {
        var sumR = 0
        var sumG = 0
        var sumB = 0
        for (k in -radius..radius) {
            val px = src[mirrorIndex(k, height) * width + x]
            sumR += (px shr 16) and 0xFF
            sumG += (px shr 8) and 0xFF
            sumB += px and 0xFF
        }
        for (y in 0 until height) {
            dst[y * width + x] = (0xFF shl 24) or ((sumR / window) shl 16) or ((sumG / window) shl 8) or (sumB / window)
            val addPx = src[mirrorIndex(y + radius + 1, height) * width + x]
            val subPx = src[mirrorIndex(y - radius, height) * width + x]
            sumR += ((addPx shr 16) and 0xFF) - ((subPx shr 16) and 0xFF)
            sumG += ((addPx shr 8) and 0xFF) - ((subPx shr 8) and 0xFF)
            sumB += (addPx and 0xFF) - (subPx and 0xFF)
        }
    }
}

internal fun mirrorIndex(index: Int, size: Int): Int {
    if (size <= 1) return 0
    var i = index
    while (i < 0 || i >= size) {
        i = if (i < 0) -i else 2 * size - 2 - i
    }
    return i
}
