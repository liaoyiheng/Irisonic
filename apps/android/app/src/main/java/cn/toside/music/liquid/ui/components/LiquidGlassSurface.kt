@file:JvmName("LiquidGlassComponentsKt")
@file:JvmMultifileClass

package cn.toside.music.liquid.ui.components

import android.os.Build
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.colorspace.ColorSpaces
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import cn.toside.music.liquid.data.model.MaterialStyle
import cn.toside.music.liquid.ui.theme.LocalHazeState
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.LocalMaterialStyle
import dev.chrisbanes.haze.HazeStyle
import dev.chrisbanes.haze.HazeTint
import dev.chrisbanes.haze.hazeChild

enum class LiquidGlassVariant { Regular, Clear }

/** Media views can provide true when Clear controls need a dark scrim over bright artwork. */
val LocalBrightMediaBackdrop = compositionLocalOf { false }

/** Compatibility overload for existing trailing and positional content lambdas. */
@Composable
fun LiquidGlassSurface(
    modifier: Modifier = Modifier,
    shape: Shape = RoundedCornerShape(24.dp),
    dense: Boolean = false,
    darkOverride: Boolean? = null,
    blurRadius: Dp = 30.dp,
    borderWidth: Dp = 1.dp,
    useBlur: Boolean = true,
    tintOverride: Color? = null,
    blurRadiusOverride: Dp? = null,
    content: @Composable BoxScope.() -> Unit,
) = LiquidGlassSurface(
    modifier, shape, dense, darkOverride, blurRadius, borderWidth, useBlur,
    tintOverride, blurRadiusOverride, variant = LiquidGlassVariant.Regular, content = content,
)

/** Glass backdrop with an optional edge lens. The content is always drawn outside the lens. */
@Composable
fun LiquidGlassSurface(
    modifier: Modifier = Modifier,
    shape: Shape = RoundedCornerShape(24.dp),
    dense: Boolean = false,
    darkOverride: Boolean? = null,
    blurRadius: Dp = 30.dp,
    borderWidth: Dp = 1.dp,
    useBlur: Boolean = true,
    tintOverride: Color? = null,
    blurRadiusOverride: Dp? = null,
    variant: LiquidGlassVariant = LiquidGlassVariant.Regular,
    refractionEnabled: Boolean = false,
    brightMediaDimming: Boolean = false,
    content: @Composable BoxScope.() -> Unit,
) {
    val colors = LocalLiquidColors.current
    val materialStyle = LocalMaterialStyle.current
    val hazeState = LocalHazeState.current
    val dark = darkOverride ?: colors.isDark
    val clear = variant == LiquidGlassVariant.Clear && materialStyle == MaterialStyle.LIQUID_GLASS
    val effectiveBrightGuard = brightMediaDimming || (clear && LocalBrightMediaBackdrop.current)
    val blur = useBlur && hazeState != null && materialStyle != MaterialStyle.SOLID_MATTE &&
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !LocalInspectionMode.current
    val tier2 = Build.VERSION.SDK_INT in Build.VERSION_CODES.S..Build.VERSION_CODES.S_V2
    val tint = tintOverride ?: surfaceTint(materialStyle, dark, dense, blur, clear)
    val sheen = surfaceSheen(materialStyle, dark, clear, tintOverride)
    val refraction = refractionEnabled && materialStyle == MaterialStyle.LIQUID_GLASS
    val effectiveBlur = blurRadiusOverride ?: when (materialStyle) {
        MaterialStyle.LIQUID_GLASS -> if (dense) maxOf(blurRadius, colors.glassDenseBlurRadius) else blurRadius
        MaterialStyle.CLASSIC_FROST -> 16.dp
        MaterialStyle.SOLID_MATTE -> 0.dp
    }
    val backing = if (blur) {
        Modifier.hazeChild(
            state = hazeState,
            style = HazeStyle(
                backgroundColor = if (dark) Color(0xFF0E0E14) else Color(0xFFF6F6FA),
                tint = HazeTint(if (tier2) tint.withTier2Saturation() else tint),
                blurRadius = effectiveBlur,
                noiseFactor = if (!tier2 && materialStyle == MaterialStyle.LIQUID_GLASS && !clear) 0.045f else 0f,
                fallbackTint = HazeTint(fallbackTint(tintOverride, tint, dark, clear)),
            ),
        ) {
            // Haze 1.1.1 uses its uniform RenderEffect blur when no progressive ramp is set.
            progressive = null
        }
    } else {
        Modifier.background(tint)
    }
    val (highlight, shadow) = surfaceRim(dark, blur, clear)
    Box(
        modifier = modifier
            .border(0.5.dp, if (dark) Color(0x2E000000) else Color(0x14000000), shape)
            .clip(shape)
            .drawLiquidSpecularRim(
                shape, borderWidth, highlight, shadow,
                additive = materialStyle == MaterialStyle.LIQUID_GLASS && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU,
                dark = dark,
            ),
    ) {
        Box(
            Modifier.matchParentSize()
                .liquidGlassRefraction(shape, enabled = refraction, saturationBoost = if (dark) 1.45f else 1.38f)
                .then(backing)
                .background(sheen),
        )
        if (clear && effectiveBrightGuard) {
            Box(Modifier.matchParentSize().background(Color.Black.copy(alpha = 0.35f)))
        }
        if (blur) {
            // Each Haze source can only be sampled once along a nested surface chain.
            CompositionLocalProvider(LocalHazeState provides null) { content() }
        } else {
            content()
        }
    }
}

private fun surfaceTint(style: MaterialStyle, dark: Boolean, dense: Boolean, blur: Boolean, clear: Boolean): Color =
    when (style) {
        MaterialStyle.LIQUID_GLASS -> when {
            clear && dark -> Color(0x4016161F)
            clear -> Color(0x38FFFFFF)
            blur && dark && dense -> Color(0xD81A1A24)
            blur && dark -> Color(0xB416161F)
            blur && dense -> Color(0xEBFFFFFF)
            blur -> Color(0xD6FFFFFF)
            dark && dense -> Color(0xE01C1C24)
            dark -> Color(0xC8181822)
            dense -> Color(0xF6FFFFFF)
            else -> Color(0xEBFFFFFF)
        }
        MaterialStyle.CLASSIC_FROST -> if (dark) Color(0xD4181822) else Color(0xF0FFFFFF)
        MaterialStyle.SOLID_MATTE -> if (dark) Color(0xFF1C1C1F) else Color.White
    }

private fun Color.withTier2Saturation(): Color {
    if (this == Color.Unspecified) return this
    val srgb = convert(ColorSpaces.Srgb)
    val luma = 0.2126f * srgb.red + 0.7152f * srgb.green + 0.0722f * srgb.blue
    fun boost(channel: Float) = (luma + (channel - luma) * 1.20f).coerceIn(0f, 1f)
    return Color(boost(srgb.red), boost(srgb.green), boost(srgb.blue), srgb.alpha).convert(colorSpace)
}

private fun fallbackTint(override: Color?, tint: Color, dark: Boolean, clear: Boolean): Color = when {
    clear -> tint
    override != null -> override.copy(alpha = override.alpha.coerceAtLeast(0.86f))
    dark -> Color(0xE0181822)
    else -> Color(0xEEFFFFFF)
}

private fun surfaceSheen(style: MaterialStyle, dark: Boolean, clear: Boolean, tintOverride: Color?): Brush = when {
    style == MaterialStyle.SOLID_MATTE -> Brush.verticalGradient(listOf(Color.Transparent, Color.Transparent))
    tintOverride != null && tintOverride.alpha >= 0.9f ->
        Brush.verticalGradient(0f to Color(0x18FFFFFF), 0.28f to Color.Transparent, 1f to Color(0x0A000000))
    clear -> Brush.verticalGradient(0f to Color(0x20FFFFFF), 0.5f to Color.Transparent, 1f to Color(0x0A000000))
    dark -> Brush.verticalGradient(0f to Color(0x22FFFFFF), 0.42f to Color(0x05FFFFFF), 1f to Color(0x0E000000))
    else -> Brush.verticalGradient(0f to Color(0x44FFFFFF), 0.42f to Color(0x08FFFFFF), 1f to Color(0x04000000))
}

private fun surfaceRim(dark: Boolean, blur: Boolean, clear: Boolean): Pair<Color, Color> = when {
    clear -> Color(0x73FFFFFF) to Color(0x26FFFFFF)
    dark -> (if (blur) Color(0x5CFFFFFF) else Color(0x3DFFFFFF)) to Color(0x1AFFFFFF)
    else -> Color(0xFAFFFFFF) to (if (blur) Color(0x3CD0D4E2) else Color(0x28BCC2D2))
}

enum class ScrollEdgeStyle { Soft, Hard }

/** Compatibility overload for existing named and positional edge arguments. */
@Composable
fun LiquidScrollEdgeEffect(
    isTop: Boolean,
    style: ScrollEdgeStyle = ScrollEdgeStyle.Soft,
    visibleAlpha: Float = 1f,
    tintColor: Color = LocalLiquidColors.current.background,
    modifier: Modifier = Modifier,
) = LiquidScrollEdgeEffect(modifier, style, visibleAlpha, tintColor, fromTop = isTop)

/** A non-interactive fade from the specified top or bottom edge into scrolling content. */
@Composable
fun LiquidScrollEdgeEffect(
    modifier: Modifier = Modifier,
    style: ScrollEdgeStyle = ScrollEdgeStyle.Soft,
    visibleAlpha: Float = 1f,
    tintColor: Color = LocalLiquidColors.current.background,
    fromTop: Boolean = true,
) {
    val alpha = visibleAlpha.coerceIn(0f, 1f) * tintColor.alpha
    val soft = style == ScrollEdgeStyle.Soft
    Box(
        modifier.fillMaxWidth().height(if (soft) 28.dp else 12.dp).drawWithCache {
            val solid = tintColor.copy(alpha = alpha)
            val middle = tintColor.copy(alpha = alpha * if (soft) 0.42f else 0.85f)
            val clear = tintColor.copy(alpha = 0f)
            val midpoint = if (soft) 0.5f else 0.68f
            val brush = if (fromTop) Brush.verticalGradient(0f to solid, midpoint to middle, 1f to clear)
                else Brush.verticalGradient(0f to clear, 1f - midpoint to middle, 1f to solid)
            onDrawBehind { if (alpha > 0f) drawRect(brush) }
        },
    )
}
