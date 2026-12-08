@file:JvmName("LiquidGlassComponentsKt")
@file:JvmMultifileClass

package cn.toside.music.liquid.ui.components

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import cn.toside.music.liquid.ui.theme.LocalLiquidColors

/** Spring press feedback for existing callers of this modifier. */
fun Modifier.bouncyClick(
    pressedScale: Float = 0.955f,
    enabled: Boolean = true,
    onClick: () -> Unit,
): Modifier = composed {
    val interactionSource = remember { MutableInteractionSource() }
    val pressed by interactionSource.collectIsPressedAsState()
    val scale by animateFloatAsState(
        targetValue = if (pressed && enabled) pressedScale else 1f,
        animationSpec = LiquidMotion.springBouncy(),
        label = "bouncy_scale",
    )
    this.graphicsLayer {
        scaleX = scale
        scaleY = scale
    }.clickable(interactionSource = interactionSource, indication = null, enabled = enabled, onClick = onClick)
}

@Composable
fun GlassCircleIconButton(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    size: Dp = 40.dp,
    darkOverride: Boolean? = null,
    blurRadius: Dp = 30.dp,
    useBlur: Boolean = true,
    tintOverride: Color? = null,
    content: @Composable BoxScope.() -> Unit,
) = GlassCircleIconButton(
    onClick, modifier, size, darkOverride, blurRadius, useBlur, tintOverride,
    variant = LiquidGlassVariant.Regular, content = content,
)

@Composable
fun GlassCircleIconButton(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    size: Dp = 40.dp,
    darkOverride: Boolean? = null,
    blurRadius: Dp = 30.dp,
    useBlur: Boolean = true,
    tintOverride: Color? = null,
    prominent: Boolean = false,
    variant: LiquidGlassVariant = LiquidGlassVariant.Clear,
    refractionEnabled: Boolean = false,
    brightMediaDimming: Boolean = false,
    content: @Composable BoxScope.() -> Unit,
) {
    LiquidGlassSurface(
        shape = CircleShape,
        darkOverride = darkOverride,
        blurRadius = blurRadius,
        useBlur = useBlur && !prominent,
        tintOverride = tintOverride ?: if (prominent) LocalLiquidColors.current.accent else null,
        variant = if (prominent) LiquidGlassVariant.Regular else variant,
        refractionEnabled = refractionEnabled && !prominent,
        brightMediaDimming = brightMediaDimming,
        modifier = modifier.size(size).liquidPress(
            pressedScale = if (prominent) 0.96f else 1.04f,
            highlightAlpha = 0.18f,
            shape = CircleShape,
            haptic = true,
            onClick = onClick,
        ),
    ) {
        Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center, content = content)
    }
}

@Composable
fun GlassCapsuleButton(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    height: Dp = 38.dp,
    enabled: Boolean = true,
    darkOverride: Boolean? = null,
    dense: Boolean = false,
    blurRadius: Dp = 30.dp,
    useBlur: Boolean = true,
    tintOverride: Color? = null,
    contentPadding: PaddingValues = PaddingValues(horizontal = 14.dp),
    content: @Composable RowScope.() -> Unit,
) = GlassCapsuleButton(
    onClick, modifier, height, enabled, darkOverride, dense, blurRadius, useBlur,
    tintOverride, contentPadding, variant = LiquidGlassVariant.Regular, content = content,
)

@Composable
fun GlassCapsuleButton(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    height: Dp = 38.dp,
    enabled: Boolean = true,
    darkOverride: Boolean? = null,
    dense: Boolean = false,
    blurRadius: Dp = 30.dp,
    useBlur: Boolean = true,
    tintOverride: Color? = null,
    contentPadding: PaddingValues = PaddingValues(horizontal = 14.dp),
    prominent: Boolean = false,
    variant: LiquidGlassVariant = LiquidGlassVariant.Regular,
    refractionEnabled: Boolean = false,
    brightMediaDimming: Boolean = false,
    content: @Composable RowScope.() -> Unit,
) {
    LiquidGlassSurface(
        shape = CircleShape,
        dense = dense,
        darkOverride = if (prominent) true else darkOverride,
        blurRadius = blurRadius,
        borderWidth = if (prominent) 0.75.dp else 1.dp,
        useBlur = useBlur && !prominent,
        tintOverride = tintOverride ?: if (prominent) LocalLiquidColors.current.accent else null,
        variant = if (prominent) LiquidGlassVariant.Regular else variant,
        refractionEnabled = refractionEnabled && !prominent,
        brightMediaDimming = brightMediaDimming,
        modifier = modifier.height(height).graphicsLayer { alpha = if (enabled) 1f else 0.55f }.liquidPress(
            enabled = enabled,
            pressedScale = if (prominent) 0.97f else 1.03f,
            highlightAlpha = 0.16f,
            shape = CircleShape,
            haptic = true,
            onClick = onClick,
        ),
    ) {
        Row(
            modifier = Modifier.align(Alignment.Center).fillMaxHeight().padding(contentPadding),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.Center,
            content = content,
        )
    }
}
