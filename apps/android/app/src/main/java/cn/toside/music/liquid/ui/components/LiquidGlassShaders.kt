package cn.toside.music.liquid.ui.components

import android.graphics.RenderEffect as AndroidRenderEffect
import android.graphics.RuntimeShader
import android.os.Build
import android.util.Log
import androidx.annotation.RequiresApi
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.RenderEffect
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.asComposeRenderEffect
import androidx.compose.ui.graphics.drawOutline
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.layer.GraphicsLayer
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

private const val SHADER_TAG = "LiquidGlassRefraction"
private const val DEFAULT_SATURATION_BOOST = 1.42f
private const val LIQUID_REFRACTION_AGSL = """
    uniform shader content;
    uniform float2 layerSize;
    uniform float4 corners;
    uniform float refractionHeight;
    uniform float refractionAmount;
    uniform float dispersion;
    uniform float saturationBoost;

    // Shader samples are premultiplied; preserve alpha when adjusting RGB.
    half4 saturateSample(half4 color) {
        if (color.a <= 0.0) return color;
        float3 rgb = float3(color.rgb) / float(color.a);
        float luma = dot(rgb, float3(0.2126, 0.7152, 0.0722));
        float3 boosted = clamp(mix(float3(luma), rgb, saturationBoost), 0.0, 1.0);
        return half4(half3(boosted) * color.a, color.a);
    }

    float sdRoundedRect(float2 p, float2 halfSize, float4 radius) {
        float top = p.x < 0.0 ? radius.x : radius.y;
        float bottom = p.x < 0.0 ? radius.w : radius.z;
        float r = min(p.y < 0.0 ? top : bottom, min(halfSize.x, halfSize.y));
        float2 q = abs(p) - halfSize + r;
        return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
    }

    half4 main(float2 coord) {
        float2 halfSize = layerSize * 0.5;
        float2 p = coord - halfSize;
        float sd = sdRoundedRect(p, halfSize, corners);
        if (-sd >= refractionHeight || sd > 0.0) return saturateSample(content.eval(coord));

        float x = clamp(1.0 + sd / refractionHeight, 0.0, 1.0);
        float d = (1.0 - sqrt(max(0.0, 1.0 - x * x))) * (-refractionAmount);
        float2 gradient = float2(
            sdRoundedRect(p + float2(0.5, 0.0), halfSize, corners)
                - sdRoundedRect(p - float2(0.5, 0.0), halfSize, corners),
            sdRoundedRect(p + float2(0.0, 0.5), halfSize, corners)
                - sdRoundedRect(p - float2(0.0, 0.5), halfSize, corners)
        );
        float2 shift = d * gradient / max(length(gradient), 0.001);
        float2 lo = float2(0.5);
        float2 hi = layerSize - lo;
        half4 middle = content.eval(clamp(coord + shift, lo, hi));
        if (dispersion <= 0.0) return saturateSample(middle);

        half4 red = content.eval(clamp(coord + shift * (1.0 + dispersion), lo, hi));
        half4 blue = content.eval(clamp(coord + shift * (1.0 - dispersion), lo, hi));
        return saturateSample(half4(min(red.r, middle.a), middle.g, min(blue.b, middle.a), middle.a));
    }
"""

/** Refracts the layer's pixels near the rounded edge. Apply to a backdrop layer to keep labels sharp. */
fun Modifier.liquidGlassRefraction(
    cornerRadius: Dp,
    refractionHeight: Dp = 14.dp,
    refractionAmount: Dp = 18.dp,
    dispersion: Float = 0f,
    enabled: Boolean = true,
): Modifier = liquidGlassRefraction(RoundedCornerShape(cornerRadius), refractionHeight, refractionAmount, dispersion, enabled)

internal fun Modifier.liquidGlassRefraction(
    shape: Shape,
    refractionHeight: Dp = 14.dp,
    refractionAmount: Dp = 18.dp,
    dispersion: Float = 0f,
    enabled: Boolean = true,
    saturationBoost: Float = DEFAULT_SATURATION_BOOST,
): Modifier {
    if (!enabled || !refractionHeight.value.isFinite() || refractionHeight <= 0.dp ||
        !refractionAmount.value.isFinite() || refractionAmount <= 0.dp ||
        Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || Build.FINGERPRINT.equals("robolectric", ignoreCase = true)
    ) return this
    return composed {
        if (LocalInspectionMode.current) Modifier
        else hardwareRefraction(shape, refractionHeight, refractionAmount, dispersion, saturationBoost)
    }
}

@RequiresApi(Build.VERSION_CODES.TIRAMISU)
private fun Modifier.hardwareRefraction(
    shape: Shape,
    height: Dp,
    amount: Dp,
    dispersion: Float,
    saturationBoost: Float,
) = drawWithCache {
    val outline = shape.createOutline(size, layoutDirection, this)
    val corners = when (outline) {
        is Outline.Rounded -> outline.roundRect.run {
            floatArrayOf(topLeftCornerRadius.x, topRightCornerRadius.x, bottomRightCornerRadius.x, bottomLeftCornerRadius.x)
        }
        is Outline.Rectangle -> FloatArray(4)
        is Outline.Generic -> null
    }
    if (corners == null || size.minDimension < 1f) return@drawWithCache onDrawWithContent { drawContent() }

    val width = size.width
    val layerHeight = size.height
    val band = height.toPx()
    val strength = amount.toPx()
    // Lazily allocate the layer only after observing a hardware Canvas.
    var source: GraphicsLayer? = null
    var available = true
    onDrawWithContent {
        if (!available || !drawContext.canvas.nativeCanvas.isHardwareAccelerated) {
            drawContent()
            return@onDrawWithContent
        }
        val layer = source ?: runCatching {
            obtainGraphicsLayer().apply {
                renderEffect = refractionEffect(width, layerHeight, corners, band, strength, dispersion, saturationBoost)
            }
        }.onFailure { Log.w(SHADER_TAG, "Runtime refraction unavailable", it) }.getOrNull()
        if (layer == null) {
            available = false
            drawContent()
            return@onDrawWithContent
        }
        source = layer
        layer.record { this@onDrawWithContent.drawContent() }
        runCatching { drawLayer(layer) }.onFailure {
            available = false
            Log.w(SHADER_TAG, "Could not draw refracted layer", it)
            drawContent()
        }
    }
}

@RequiresApi(Build.VERSION_CODES.TIRAMISU)
private fun refractionEffect(
    width: Float,
    height: Float,
    corners: FloatArray,
    band: Float,
    amount: Float,
    dispersion: Float,
    saturationBoost: Float,
): RenderEffect {
    val shader = RuntimeShader(LIQUID_REFRACTION_AGSL).apply {
        setFloatUniform("layerSize", width, height)
        setFloatUniform("corners", corners)
        setFloatUniform("refractionHeight", band)
        setFloatUniform("refractionAmount", amount)
        setFloatUniform("dispersion", dispersion.coerceIn(0f, 0.15f))
        setFloatUniform("saturationBoost", saturationBoost)
    }
    return AndroidRenderEffect.createRuntimeShaderEffect(shader, "content").asComposeRenderEffect()
}

/** Directional rim drawn inside the surface's clip, without a platform shader. */
internal fun Modifier.drawLiquidSpecularRim(
    shape: Shape,
    width: Dp,
    highlight: Color,
    shadow: Color,
    additive: Boolean = false,
    dark: Boolean = false,
): Modifier {
    if (width <= 0.dp) return this
    return drawWithCache {
        val outline = shape.createOutline(size, layoutDirection, this)
        val extent = (size.width + size.height) / 2f
        val intensity = when {
            !additive -> 1f
            dark -> 0.62f
            else -> 0.20f
        }
        val peak = highlight.copy(alpha = highlight.alpha * intensity)
        val brush = Brush.linearGradient(
            0f to peak,
            0.45f to peak.copy(alpha = peak.alpha * 0.36f),
            0.82f to shadow.copy(alpha = shadow.alpha * intensity),
            1f to peak.copy(alpha = peak.alpha * 0.60f),
            start = Offset.Zero,
            end = Offset(extent, extent),
        )
        val stroke = Stroke(width = 2 * width.toPx())
        val blendMode = if (additive) BlendMode.Plus else BlendMode.SrcOver
        onDrawWithContent {
            drawContent()
            drawOutline(outline, brush, style = stroke, blendMode = blendMode)
        }
    }
}
