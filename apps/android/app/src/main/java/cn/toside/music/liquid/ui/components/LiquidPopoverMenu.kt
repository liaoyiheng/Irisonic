package cn.toside.music.liquid.ui.components

import androidx.compose.animation.core.MutableTransitionState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.rememberTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupProperties
import cn.toside.music.liquid.ui.theme.LocalHazeState
import cn.toside.music.liquid.ui.theme.LocalLiquidColors

// Lets an existing anchored caller supply a preview without rebuilding its action list.
internal val LocalPopoverHeader = staticCompositionLocalOf<(@Composable () -> Unit)?> { null }

@Immutable
data class LiquidPopoverItem(
    val id: String,
    val title: String,
    val subtitle: String? = null,
    val icon: ImageVector? = null,
    val selected: Boolean = false,
    val destructive: Boolean = false,
    val showDividerAbove: Boolean = false,
    val onClick: () -> Unit,
)

private fun resolvePopoverTransformOrigin(alignment: Alignment): TransformOrigin = when (alignment) {
    Alignment.TopStart -> TransformOrigin(0.08f, 0.04f)
    Alignment.TopCenter -> TransformOrigin(0.5f, 0.04f)
    Alignment.TopEnd -> TransformOrigin(0.92f, 0.04f)
    Alignment.CenterStart -> TransformOrigin(0.08f, 0.5f)
    Alignment.Center -> TransformOrigin(0.5f, 0.5f)
    Alignment.CenterEnd -> TransformOrigin(0.92f, 0.5f)
    Alignment.BottomStart -> TransformOrigin(0.08f, 0.96f)
    Alignment.BottomCenter -> TransformOrigin(0.5f, 0.96f)
    Alignment.BottomEnd -> TransformOrigin(0.92f, 0.96f)
    else -> TransformOrigin(0.90f, 0.06f)
}

/** Anchored glass menu with an optional preview. Only in-window menus sample Haze. */
@Composable
fun LiquidPopoverMenu(
    expanded: Boolean,
    onDismissRequest: () -> Unit,
    items: List<LiquidPopoverItem>,
    modifier: Modifier = Modifier,
    alignment: Alignment = Alignment.TopEnd,
    anchorTransformOrigin: TransformOrigin? = null,
    offset: IntOffset = IntOffset(0, 0),
    width: Dp = 196.dp,
    darkOverride: Boolean? = null,
    usePopup: Boolean = true,
    dismissOnItemClick: Boolean = true,
    header: (@Composable () -> Unit)? = null,
) {
    val preview = header ?: LocalPopoverHeader.current
    if (items.isEmpty() && preview == null) return

    val visibility = remember { MutableTransitionState(false) }
    visibility.targetState = expanded
    val transition = rememberTransition(visibility, label = "liquid_popover")
    if (!visibility.currentState && !visibility.targetState && visibility.isIdle) return

    val scale by transition.animateFloat(
        transitionSpec = { if (targetState) LiquidMotion.springSnappy() else tween(140) },
        label = "popover_scale",
    ) { visible -> if (visible) 1f else 0.84f }
    val opacity by transition.animateFloat(
        transitionSpec = { tween(if (targetState) 150 else 130) },
        label = "popover_alpha",
    ) { visible -> if (visible) 1f else 0f }
    val origin = anchorTransformOrigin ?: resolvePopoverTransformOrigin(alignment)
    val content: @Composable () -> Unit = {
        LiquidPopoverSurface(
            items = items,
            width = width,
            darkOverride = darkOverride,
            useBlur = !usePopup,
            onDismissRequest = onDismissRequest,
            dismissOnItemClick = dismissOnItemClick,
            modifier = modifier.graphicsLayer {
                scaleX = scale
                scaleY = scale
                alpha = opacity
                transformOrigin = origin
            },
            header = preview,
        )
    }

    if (usePopup) {
        Popup(alignment, offset, onDismissRequest, PopupProperties(focusable = true)) {
            CompositionLocalProvider(LocalHazeState provides null) {
                Box(Modifier.padding(14.dp)) { content() }
            }
        }
    } else {
        Box(Modifier.fillMaxSize()) {
            Box(
                Modifier.matchParentSize().clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = onDismissRequest,
                ),
            )
            Box(Modifier.align(alignment).offset { offset }) { content() }
        }
    }
}

@Composable
fun LiquidPopoverSurface(
    items: List<LiquidPopoverItem>,
    onDismissRequest: () -> Unit,
    modifier: Modifier = Modifier,
    width: Dp = 196.dp,
    darkOverride: Boolean? = null,
    useBlur: Boolean = true,
    dismissOnItemClick: Boolean = true,
    header: (@Composable () -> Unit)? = null,
) {
    val colors = LocalLiquidColors.current
    val isDark = darkOverride ?: colors.isDark
    val shape = RoundedCornerShape(22.dp)
    val popoverTint = if (isDark) {
        if (useBlur) Color(0xCC282830) else Color(0xE02C2C32)
    } else {
        if (useBlur) Color(0xD8F6F7FF) else Color(0xEDFFFFFF)
    }
    val shadowColor = if (isDark) Color(0x88000000) else Color(0x2E0A0E1A)
    val dividerColor = if (isDark) Color(0x1EFFFFFF) else Color(0x14000000)
    val showLeadingIcon = items.any { it.icon != null || it.selected }

    LiquidGlassSurface(
        shape = shape,
        dense = true,
        darkOverride = isDark,
        blurRadius = 32.dp,
        borderWidth = 0.8.dp,
        useBlur = useBlur,
        refractionEnabled = true,
        tintOverride = popoverTint,
        modifier = modifier.width(width).shadow(
            elevation = 18.dp,
            shape = shape,
            clip = false,
            ambientColor = shadowColor,
            spotColor = shadowColor,
        ),
    ) {
        Column(Modifier.fillMaxWidth().padding(vertical = 6.dp)) {
            if (header != null) {
                header()
                if (items.isNotEmpty()) PopoverDivider(dividerColor, 14.dp)
            }
            items.forEachIndexed { index, item ->
                if (item.showDividerAbove && index > 0) {
                    PopoverDivider(dividerColor, if (showLeadingIcon) 46.dp else 16.dp)
                }
                PopoverItemRow(item, isDark, showLeadingIcon) {
                    item.onClick()
                    if (dismissOnItemClick) onDismissRequest()
                }
            }
        }
    }
}

@Composable
private fun PopoverDivider(color: Color, start: Dp) {
    HorizontalDivider(Modifier.padding(start = start, end = 14.dp), thickness = 0.5.dp, color = color)
}

@Composable
private fun PopoverItemRow(item: LiquidPopoverItem, isDark: Boolean, showLeadingIcon: Boolean, onClick: () -> Unit) {
    val colors = LocalLiquidColors.current
    val primary = if (isDark) Color(0xF0FFFFFF) else Color(0xFF1C1C1E)
    val secondary = if (isDark) Color(0x9EFFFFFF) else Color(0xFF636366)
    val itemTint = when {
        item.destructive -> colors.destructive
        item.selected -> colors.accent
        else -> primary
    }
    Row(
        modifier = Modifier.fillMaxWidth()
            .padding(horizontal = 6.dp)
            .liquidRowPress(immersiveOnDark = isDark, cornerRadius = 10.dp, haptic = true, onClick = onClick)
            .then(if (item.selected) Modifier.semantics { selected = true } else Modifier)
            .padding(horizontal = 10.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (showLeadingIcon) {
            val glyph = item.icon ?: Icons.Rounded.Check.takeIf { item.selected }
            Box(Modifier.width(20.dp), contentAlignment = Alignment.CenterStart) {
                if (glyph != null) Icon(glyph, null, Modifier.size(20.dp), tint = itemTint)
            }
            Spacer(Modifier.width(10.dp))
        }
        Column(Modifier.weight(1f)) {
            Text(
                text = item.title,
                style = MaterialTheme.typography.bodyMedium,
                fontSize = 14.sp,
                fontWeight = if (item.selected) FontWeight.Bold else FontWeight.Medium,
                color = itemTint,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (!item.subtitle.isNullOrBlank()) {
                Text(
                    text = item.subtitle,
                    style = MaterialTheme.typography.labelSmall,
                    fontSize = 11.sp,
                    color = secondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}
