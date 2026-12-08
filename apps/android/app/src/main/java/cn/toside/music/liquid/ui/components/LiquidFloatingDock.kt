package cn.toside.music.liquid.ui.components

import android.os.Build
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Equalizer
import androidx.compose.material.icons.rounded.LibraryMusic
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.AwaitPointerEventScope
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerInputChange
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.data.model.MaterialStyle
import cn.toside.music.liquid.player.PlayerUiState
import cn.toside.music.liquid.ui.theme.LocalHazeState
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.LocalMaterialStyle
import cn.toside.music.liquid.ui.theme.concentricRoundedShape
import dev.chrisbanes.haze.HazeState
import dev.chrisbanes.haze.HazeStyle
import dev.chrisbanes.haze.HazeTint
import dev.chrisbanes.haze.hazeChild
import kotlinx.coroutines.delay
import kotlin.math.roundToInt

enum class MainTab(val label: String, val icon: ImageVector) {
    LIBRARY("资料库", Icons.Rounded.LibraryMusic),
    DISCOVER("发现", Icons.Rounded.AutoAwesome),
    CHARTS("排行", Icons.Rounded.Equalizer),
    SETTINGS("设置", Icons.Rounded.Tune),
    SEARCH("搜索", Icons.Rounded.Search),
}

val primaryTabs = listOf(MainTab.LIBRARY, MainTab.DISCOVER, MainTab.CHARTS, MainTab.SETTINGS)
val DockPillTabs = primaryTabs

private val DockRowHeight = 58.dp
private val CollapsedDockHeight = 56.dp
private val DockGap = 10.dp
private val LensInset = 4.dp
private const val DockScrubHoldMillis = 260L
private const val DockSearchPlaceholder = "艺人、歌曲、歌词及更多内容"

@Composable
internal fun rememberLastPrimaryTab(activeTab: MainTab): MainTab {
    var lastTab by rememberSaveable { mutableStateOf(activeTab.takeIf { it in primaryTabs } ?: MainTab.DISCOVER) }
    if (activeTab in primaryTabs && activeTab != lastTab) SideEffect { lastTab = activeTab }
    return lastTab
}

@Composable
fun LiquidFloatingDock(
    activeTab: MainTab,
    onSelectTab: (MainTab) -> Unit,
    playerState: PlayerUiState,
    onMiniPlayerClick: () -> Unit,
    onTogglePlay: () -> Unit,
    onSkipNext: () -> Unit,
    onSkipPrevious: () -> Unit = {},
    modifier: Modifier = Modifier,
    immersiveTint: Color? = null,
    isSearchActive: Boolean = false,
    searchQuery: String = "",
    onSearchQueryChange: ((String) -> Unit)? = null,
    onSearchSubmit: (() -> Unit)? = null,
    onOpenSearch: () -> Unit = { onSelectTab(MainTab.SEARCH) },
    onCloseSearch: () -> Unit = {
        if (activeTab == MainTab.SEARCH) onSelectTab(MainTab.DISCOVER)
    },
    onSwipePrevious: (() -> Unit)? = null,
    onSwipeNext: (() -> Unit)? = null,
    searchPlaceholder: String = DockSearchPlaceholder,
    autoFocusSearch: Boolean = false,
    showDockBar: Boolean = true,
    isCollapsed: Boolean = false,
    onExpand: () -> Unit = {},
    onExitSearch: (() -> Unit)? = null,
) {
    val lastPrimaryTab = rememberLastPrimaryTab(activeTab)
    val searchActive = isSearchActive || (activeTab == MainTab.SEARCH && onSearchQueryChange != null)
    val colors = LocalLiquidColors.current
    val scrim by animateColorAsState(immersiveTint ?: colors.background, LiquidMotion.springFluid(), label = "dock_scrim")
    val tint = immersiveTint?.let { lerp(Color(0xD414161F), it.copy(alpha = 1f), 0.34f).copy(alpha = 0.80f) }
    val searchMorph by animateFloatAsState(
        if (searchActive) 1f else 0f,
        LiquidMotion.prototypeTween(LiquidMotion.DockCapsuleTransitionMs),
        label = "dock_search_morph",
    )
    AnimatedContent(
        targetState = isCollapsed && showDockBar && !searchActive,
        modifier = modifier.fillMaxWidth().background(
            Brush.verticalGradient(
                0f to Color.Transparent,
                0.42f to scrim.copy(alpha = if (tint != null) 0.38f else if (colors.isDark) 0.42f else 0.56f),
                1f to scrim.copy(alpha = if (tint != null) 0.82f else if (colors.isDark) 0.78f else 0.92f),
            ),
        ).navigationBarsPadding().padding(horizontal = 16.dp, vertical = 10.dp),
        contentAlignment = Alignment.BottomCenter,
        transitionSpec = {
            val duration = LiquidMotion.DockTransitionMs
            val fadeScaleSpec = LiquidMotion.prototypeTween<Float>(duration)
            val enter = fadeIn(fadeScaleSpec) + scaleIn(fadeScaleSpec, initialScale = 0.94f)
            val exit = fadeOut(fadeScaleSpec) + scaleOut(fadeScaleSpec, targetScale = 0.94f)
            (enter togetherWith exit).using(SizeTransform(clip = false) { _, _ -> LiquidMotion.prototypeTween(duration) })
        },
        label = "dock_collapse",
    ) { collapsed ->
        val miniPlayer: @Composable (Modifier) -> Unit = { miniModifier ->
            LiquidMiniPlayerCapsule(
                playerState, onMiniPlayerClick, onTogglePlay, onSkipNext,
                onSwipeNext ?: onSkipNext, onSwipePrevious ?: onSkipPrevious, immersiveTint,
                modifier = miniModifier, compactCollapsed = collapsed,
            )
        }
        val exit = onExitSearch ?: { if (isSearchActive) onCloseSearch() else onSelectTab(lastPrimaryTab) }
        if (collapsed) {
            CollapsedDock(activeTab, playerState.currentTrack != null, tint, onExpand, onOpenSearch, onSelectTab, miniPlayer)
        } else {
            Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(DockGap)) {
                AnimatedVisibility(
                    visible = playerState.currentTrack != null,
                    enter = fadeIn(LiquidMotion.prototypeTween(LiquidMotion.DockCapsuleTransitionMs)) +
                        slideInVertically(LiquidMotion.prototypeTween(LiquidMotion.DockCapsuleTransitionMs)) { it / 2 },
                    exit = fadeOut(LiquidMotion.prototypeTween(LiquidMotion.DockCapsuleTransitionMs)) +
                        slideOutVertically(LiquidMotion.prototypeTween(LiquidMotion.DockCapsuleTransitionMs)) { it / 2 },
                ) { miniPlayer(Modifier) }
                if (showDockBar) ExpandedDock(activeTab, onSelectTab, tint, searchActive, searchMorph, onOpenSearch) { progress, fieldModifier ->
                    LiquidFloatingSearchDock(
                        lastPrimaryTab, searchQuery, { onSearchQueryChange?.invoke(it) }, onSearchSubmit ?: {}, exit,
                        fieldModifier, tint, searchPlaceholder, autoFocusSearch, searchActive, progress,
                    )
                }
            }
        }
    }
}

@Composable
private fun CollapsedDock(
    tab: MainTab,
    hasTrack: Boolean,
    tint: Color?,
    onExpand: () -> Unit,
    onOpenSearch: () -> Unit,
    onSelectTab: (MainTab) -> Unit,
    miniPlayer: @Composable (Modifier) -> Unit,
) {
    val expand by rememberUpdatedState(onExpand)
    var hovered by remember { mutableStateOf<MainTab?>(null) }
    BoxWithConstraints(Modifier.fillMaxWidth().height(CollapsedDockHeight)) {
        val dockWidth = maxWidth
        Row(
            modifier = Modifier.fillMaxSize().pointerInput(Unit) {
                var travel = 0f
                detectVerticalDragGestures(
                    onDragStart = { travel = 0f },
                    onVerticalDrag = { _, delta -> travel += delta },
                    onDragEnd = { if (travel <= -12.dp.toPx()) expand() },
                )
            },
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(DockGap, Alignment.Start),
        ) {
            DockOrb((hovered ?: tab).icon, "展开导航 · ${(hovered ?: tab).label}", tint, selected = hovered != null,
                onClick = onExpand, modifier = Modifier.size(CollapsedDockHeight)
                    .collapsedTabScrub(tab, dockWidth, { hovered = it }, onSelectTab))
            if (hasTrack) miniPlayer(Modifier.weight(1f))
            else Spacer(Modifier.weight(1f))
            DockOrb(MainTab.SEARCH.icon, MainTab.SEARCH.label, tint, onClick = onOpenSearch,
                modifier = Modifier.size(CollapsedDockHeight))
        }
        CollapsedScrubLens(hovered, maxWidth / primaryTabs.size, tint)
    }
}

@Composable
private fun Modifier.collapsedTabScrub(
    tab: MainTab, dockWidth: Dp, onHover: (MainTab?) -> Unit, onSelectTab: (MainTab) -> Unit,
): Modifier {
    val haptic = LocalHapticFeedback.current
    val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val select by rememberUpdatedState(onSelectTab)
    val hover by rememberUpdatedState(onHover)
    return pointerInput(tab, dockWidth, rtl, haptic) {
        val width = dockWidth.roundToPx()
        awaitEachGesture {
            val down = awaitFirstDown(pass = PointerEventPass.Initial)
            var canScrub = true
            val first = withTimeoutOrNull(DockScrubHoldMillis) {
                var change = nextDockPointer(down)
                while (change != null && change.pressed && !hasHeldDockTab(down, change) &&
                    (change.position - down.position).getDistance() <= viewConfiguration.touchSlop) {
                    change = nextDockPointer(down)
                }
                canScrub = change != null && change.pressed && hasHeldDockTab(down, change)
                change
            }
            if (!canScrub) return@awaitEachGesture
            val active = tab.takeIf { it in primaryTabs } ?: MainTab.DISCOVER
            haptic.performHapticFeedback(HapticFeedbackType.LongPress)
            try {
                scrubCollapsedTabs(down, first, active, width, rtl, hover) {
                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                }?.let(select)
            } finally {
                hover(null)
            }
        }
    }
}

private fun hasHeldDockTab(down: PointerInputChange, change: PointerInputChange): Boolean =
    change.uptimeMillis - down.uptimeMillis >= DockScrubHoldMillis

private suspend fun AwaitPointerEventScope.nextDockPointer(down: PointerInputChange): PointerInputChange? =
    awaitPointerEvent(PointerEventPass.Initial).changes.singleOrNull()?.takeIf { it.id == down.id && !it.isConsumed }

private suspend fun AwaitPointerEventScope.scrubCollapsedTabs(
    down: PointerInputChange, initial: PointerInputChange?, active: MainTab, width: Int, rtl: Boolean,
    onHover: (MainTab?) -> Unit, tick: () -> Unit,
): MainTab? {
    var hovered = active
    var scrubbing = false
    val slop = viewConfiguration.touchSlop
    onHover(hovered)
    var change = initial ?: nextDockPointer(down)
    while (change != null) {
        if (!change.pressed) {
            change.consume()
            return hovered.takeIf { scrubbing }
        }
        val (x, y) = change.position - down.position
        if (!scrubbing && kotlin.math.abs(y) > slop && kotlin.math.abs(y) > kotlin.math.abs(x)) return null
        if (scrubbing || kotlin.math.abs(x) > slop) {
            scrubbing = true
            change.consume()
            val dockX = if (rtl) change.position.x + width - size.width else change.position.x
            val next = primaryTabs[dockLensIndex(dockX, width, rtl).roundToInt()]
            if (next != hovered) {
                hovered = next
                onHover(next)
                tick()
            }
        }
        change = nextDockPointer(down)
    }
    return null
}

@Composable
private fun CollapsedScrubLens(hovered: MainTab?, slotWidth: Dp, tint: Color?) {
    var lastHover by remember { mutableStateOf(MainTab.DISCOVER) }
    if (hovered != null && hovered != lastHover) SideEffect { lastHover = hovered }
    val tab = hovered ?: lastHover
    val x by animateDpAsState(slotWidth * primaryTabs.indexOf(tab), LiquidMotion.springSnappy(), label = "dock_scrub_x")
    AnimatedVisibility(
        visible = hovered != null, modifier = Modifier.offset(x = x, y = -42.dp),
        enter = fadeIn(LiquidMotion.springSnappy()) + scaleIn(LiquidMotion.springSnappy(), initialScale = 0.9f),
        exit = fadeOut(LiquidMotion.springSnappy()) + scaleOut(LiquidMotion.springSnappy(), targetScale = 0.9f),
    ) {
        LiquidGlassSurface(Modifier.width(slotWidth).height(36.dp), CircleShape, tintOverride = tint,
            darkOverride = true.takeIf { tint != null }, variant = LiquidGlassVariant.Regular, refractionEnabled = true) {
            Row(Modifier.fillMaxSize().padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterHorizontally)) {
                val accent = LocalLiquidColors.current.accent
                Icon(tab.icon, null, Modifier.size(17.dp), tint = accent)
                Text(tab.label, color = accent, style = MaterialTheme.typography.labelMedium, maxLines = 1)
            }
        }
    }
}

@Composable
private fun ExpandedDock(
    tab: MainTab,
    onSelectTab: (MainTab) -> Unit,
    tint: Color?,
    searchActive: Boolean,
    morph: Float,
    onOpenSearch: () -> Unit,
    searchDock: @Composable (progress: Float, modifier: Modifier) -> Unit,
) {
    BoxWithConstraints(Modifier.fillMaxWidth().height(DockRowHeight)) {
        val progress = morph.coerceIn(0f, 1f)
        val orbSize = DockRowHeight.coerceAtMost(maxWidth)
        val pillWidth = (maxWidth - orbSize - DockGap).coerceAtLeast(0.dp)
        val layoutDirection = LocalLayoutDirection.current
        val capsuleAlpha = (1f - progress * 1.45f).coerceAtLeast(0f)
        if (capsuleAlpha > 0f) {
            DockTabs(tab, onSelectTab, tint, enabled = !searchActive, modifier = Modifier.width(pillWidth).fillMaxHeight()
                .graphicsLayer {
                    alpha = capsuleAlpha
                    scaleX = 1f - progress * 0.22f
                    scaleY = 1f - progress * 0.10f
                    transformOrigin = TransformOrigin(if (layoutDirection == LayoutDirection.Ltr) 0f else 1f, 0.5f)
                })
        }
        if (progress == 0f && !searchActive) {
            DockOrb(MainTab.SEARCH.icon, MainTab.SEARCH.label, tint, tab == MainTab.SEARCH, onOpenSearch,
                Modifier.align(Alignment.CenterEnd).size(orbSize))
        } else searchDock(progress, Modifier.fillMaxSize())
    }
}

@Composable
fun LiquidFloatingSearchDock(
    backTab: MainTab,
    query: String,
    onQueryChange: (String) -> Unit,
    onSubmit: () -> Unit,
    onExit: () -> Unit,
    modifier: Modifier = Modifier,
    tint: Color? = null,
    placeholder: String = DockSearchPlaceholder,
    autoFocus: Boolean = false,
    enabled: Boolean = true,
    progress: Float = 1f,
) {
    val focusManager = LocalFocusManager.current
    val colors = LocalLiquidColors.current
    BoxWithConstraints(modifier.height(DockRowHeight)) {
        val orb = DockRowHeight.coerceAtMost(maxWidth)
        val fieldWidth = (maxWidth - orb - DockGap).coerceAtLeast(0.dp)
        val offset = (maxWidth - orb) * (1f - progress) + (orb + DockGap) * progress
        val fieldAlpha = ((progress - 0.16f) / 0.54f).coerceIn(0f, 1f)
        val backAlpha = ((progress - 0.35f) / 0.65f).coerceIn(0f, 1f)
        if (backAlpha > 0f) {
            DockOrb(Icons.AutoMirrored.Rounded.ArrowBack, "返回${backTab.label}", tint, onClick = {
                focusManager.clearFocus()
                onExit()
            }, modifier = Modifier.size(orb).graphicsLayer { alpha = backAlpha }, enabled = enabled)
        }
        LiquidGlassSurface(
            Modifier.offset(x = offset).width(orb + (fieldWidth - orb) * progress).fillMaxHeight(),
            shape = CircleShape, dense = true, tintOverride = tint, darkOverride = true.takeIf { tint != null },
            variant = LiquidGlassVariant.Regular, refractionEnabled = true,
        ) {
            if (fieldAlpha < 1f) Icon(MainTab.SEARCH.icon, null,
                Modifier.align(Alignment.Center).size(24.dp).graphicsLayer { alpha = 1f - fieldAlpha },
                tint = if (tint == null) colors.textPrimary else colors.immersiveTextPrimary)
            if (fieldAlpha > 0f) {
                Box(Modifier.fillMaxSize().graphicsLayer { alpha = fieldAlpha }
                    .border(1.dp, colors.accentSoft.copy(alpha = fieldAlpha * colors.accentSoft.alpha), CircleShape)) {
                    DockSearchField(query, onQueryChange, onSubmit, placeholder, enabled, autoFocus, tint != null)
                }
            }
        }
    }
}

@Composable
private fun DockTabs(active: MainTab, onSelect: (MainTab) -> Unit, tint: Color?, enabled: Boolean, modifier: Modifier) {
    val haptic = LocalHapticFeedback.current
    val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val select by rememberUpdatedState(onSelect)
    var dragIndex by remember { mutableStateOf<Float?>(null) }
    val selectedIndex = primaryTabs.indexOf(active)
    val isDragging = dragIndex != null
    val refractionActive = isDragging && LocalMaterialStyle.current == MaterialStyle.LIQUID_GLASS
    val hasHardwareLens = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && !LocalInspectionMode.current
    val hazeState = LocalHazeState.current.takeIf { refractionActive && hasHardwareLens }
    Box(modifier.clip(CircleShape)) {
        // Only one layer in the tab pill samples the backdrop at a time.
        LiquidGlassSurface(
            modifier = Modifier.matchParentSize(), shape = CircleShape, variant = LiquidGlassVariant.Regular,
            refractionEnabled = true, useBlur = hazeState == null,
            tintOverride = tint, darkOverride = true.takeIf { tint != null },
        ) {}
        BoxWithConstraints(Modifier.fillMaxSize().padding(LensInset).then(
            if (!enabled) Modifier else Modifier.pointerInput(rtl, haptic) {
                try {
                    detectHorizontalDragGestures(
                        onDragStart = { dragIndex = dockLensIndex(it.x, size.width, rtl) },
                        onHorizontalDrag = { change, _ -> dragIndex = dockLensIndex(change.position.x, size.width, rtl) },
                        onDragCancel = { dragIndex = null },
                        onDragEnd = {
                            val index = dragIndex?.roundToInt()
                            dragIndex = null
                            if (index != null) {
                                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                select(primaryTabs[index])
                            }
                        },
                    )
                } finally {
                    dragIndex = null
                }
            },
        )) {
            DockLens(
                target = dragIndex ?: selectedIndex.coerceAtLeast(0).toFloat(), dragging = isDragging,
                selected = selectedIndex >= 0, immersive = tint != null, slotWidth = maxWidth / primaryTabs.size,
                hazeState = hazeState, disperse = refractionActive,
            )
            Row(Modifier.fillMaxSize().selectableGroup()) {
                primaryTabs.forEach { tab ->
                    DockTab(tab, tab == active, tint != null, enabled, Modifier.weight(1f)) {
                        if (tab != active) haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                        onSelect(tab)
                    }
                }
            }
        }
    }
}

private fun dockLensIndex(x: Float, width: Int, rtl: Boolean): Float {
    val fraction = x / width.coerceAtLeast(1)
    val startFraction = if (rtl) 1f - fraction else fraction
    return (startFraction * primaryTabs.size - 0.5f).coerceIn(0f, primaryTabs.lastIndex.toFloat())
}

@Composable
private fun DockLens(
    target: Float,
    dragging: Boolean,
    selected: Boolean,
    immersive: Boolean,
    slotWidth: Dp,
    hazeState: HazeState?,
    disperse: Boolean,
) {
    val colors = LocalLiquidColors.current
    val index by animateFloatAsState(target, LiquidMotion.springFluid(), label = "dock_lens_index")
    val lift by animateFloatAsState(if (dragging) 1f else 0f, LiquidMotion.springFluid(), label = "dock_lens_lift")
    val alpha by animateFloatAsState(if (selected || dragging) 1f else 0f, LiquidMotion.springFluid(), label = "dock_lens_alpha")
    val shape = concentricRoundedShape(DockRowHeight / 2, LensInset)
    val fill = if (immersive) Color(0x2AFFFFFF) else colors.glassPillActive
    val dark = immersive || colors.isDark
    val backdrop = if (hazeState != null) {
        val tint = HazeTint(fill.copy(alpha = 0.48f))
        Modifier.hazeChild(hazeState, style = HazeStyle(
            backgroundColor = if (dark) Color(0xFF0E0E14) else Color(0xFFF6F6FA),
            tint = tint, blurRadius = 22.dp, noiseFactor = 0f, fallbackTint = tint,
        ))
    } else Modifier
    Box(Modifier.offset(x = slotWidth * index).width(slotWidth).fillMaxHeight().graphicsLayer {
        this.alpha = alpha
        scaleX = 1f + 0.08f * lift
        scaleY = 1f + 0.06f * lift
    }.clip(shape).border(0.6.dp, if (dark) Color(0x34FFFFFF) else Color(0x28FFFFFF), shape)) {
        Box(Modifier.matchParentSize().liquidGlassRefraction(shape, dispersion = 0.25f, enabled = disperse)
            .then(backdrop).background(Brush.verticalGradient(listOf(lerp(fill, Color(0x42FFFFFF), lift), fill)), shape))
    }
}

@Composable
private fun DockTab(tab: MainTab, selected: Boolean, immersive: Boolean, enabled: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val colors = LocalLiquidColors.current
    val color = when {
        selected -> colors.accent
        immersive -> colors.immersiveTextSecondary
        else -> colors.textSecondary
    }
    val scale by animateFloatAsState(
        if (selected) 1.08f else 0.96f,
        LiquidMotion.prototypeTween(LiquidMotion.DockTabTransitionMs),
        label = "dock_tab_icon",
    )
    Column(
        modifier.fillMaxHeight().selectable(selected, enabled = enabled, role = Role.Tab, onClick = onClick),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(1.5.dp, Alignment.CenterVertically),
    ) {
        Icon(tab.icon, null, Modifier.size(21.dp).graphicsLayer { scaleX = scale; scaleY = scale }, tint = color)
        Text(tab.label, color = color, fontSize = 10.sp, maxLines = 1, overflow = TextOverflow.Ellipsis,
            fontWeight = if (selected) FontWeight.Bold else FontWeight.SemiBold)
    }
}

@Composable
private fun DockOrb(
    icon: ImageVector, label: String, tint: Color?, selected: Boolean = false,
    onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true,
) {
    val colors = LocalLiquidColors.current
    LiquidGlassSurface(
        modifier = modifier.liquidPress(enabled = enabled, pressedScale = 0.89f, onClick = onClick),
        shape = CircleShape, tintOverride = tint, darkOverride = true.takeIf { tint != null },
        variant = LiquidGlassVariant.Regular, refractionEnabled = true,
    ) {
        Box(Modifier.fillMaxSize().background(if (selected) colors.accentSoft else Color.Transparent), Alignment.Center) {
            val foreground = if (tint != null) colors.immersiveTextPrimary else colors.textPrimary
            Icon(icon, label, Modifier.size(23.dp), tint = if (selected) colors.accent else foreground)
        }
    }
}

@Composable
internal fun DockSearchField(
    query: String, onQueryChange: (String) -> Unit, onSubmit: () -> Unit,
    placeholder: String = DockSearchPlaceholder, enabled: Boolean = true, autoFocus: Boolean = false,
    immersive: Boolean = false, showClearButton: Boolean = true,
) {
    val colors = LocalLiquidColors.current
    val focusManager = LocalFocusManager.current
    val focusRequester = remember { FocusRequester() }
    val foreground = if (immersive) colors.immersiveTextPrimary else colors.textPrimary
    val hint = if (immersive) colors.immersiveTextSecondary else colors.textTertiary
    LaunchedEffect(enabled, autoFocus) {
        if (enabled && autoFocus) {
            delay(120L)
            focusRequester.requestFocus()
        }
    }
    Row(
        Modifier.fillMaxSize().padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(DockGap),
    ) {
        Icon(Icons.Rounded.Search, null, Modifier.size(19.dp), tint = hint)
        BasicTextField(
            value = query, onValueChange = onQueryChange, singleLine = true, enabled = enabled,
            modifier = Modifier.weight(1f).focusRequester(focusRequester),
            textStyle = MaterialTheme.typography.bodyMedium.copy(color = foreground, fontWeight = FontWeight.Medium),
            cursorBrush = SolidColor(colors.accent), keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
            keyboardActions = KeyboardActions(onSearch = { focusManager.clearFocus(); onSubmit() }),
            decorationBox = { field ->
                Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.CenterStart) {
                    if (query.isEmpty()) Text(placeholder, color = hint, style = MaterialTheme.typography.bodyMedium,
                        maxLines = 1, overflow = TextOverflow.Ellipsis)
                    field()
                }
            },
        )
        if (showClearButton && query.isNotEmpty()) {
            Box(Modifier.size(32.dp).liquidPress(enabled = enabled, pressedScale = 0.85f) { onQueryChange("") }, Alignment.Center) {
                Icon(Icons.Rounded.Close, "清空搜索", Modifier.size(16.dp), tint = foreground)
            }
        }
    }
}
