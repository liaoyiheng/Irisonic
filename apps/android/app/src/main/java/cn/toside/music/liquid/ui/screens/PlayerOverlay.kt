package cn.toside.music.liquid.ui.screens

import androidx.compose.animation.*
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.MoreHoriz
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import cn.toside.music.liquid.data.model.MusicSources
import cn.toside.music.liquid.player.*
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.adaptive.LocalLiquidWindowClass
import cn.toside.music.liquid.ui.components.FluidMeshBackground
import cn.toside.music.liquid.ui.components.LiquidMotion
import cn.toside.music.liquid.ui.components.LocalBrightMediaBackdrop
import cn.toside.music.liquid.ui.theme.LocalHazeState
import dev.chrisbanes.haze.HazeState
import dev.chrisbanes.haze.haze

/** Presentation selected when a MiniPlayer opens Now Playing. */
enum class PlayerOverlayView { Cover, Lyrics, Queue }

/** Retains trailing-lambda calls with or without an initial view. */
@Composable
fun PlayerOverlay(
    vm: MainViewModel,
    initialView: PlayerOverlayView = PlayerOverlayView.Cover,
    onDismiss: () -> Unit,
) = PlayerOverlay(vm, initialView, onDismiss, onOpenAudioEffect = null)

@Composable
fun PlayerOverlay(vm: MainViewModel, onDismiss: () -> Unit) =
    PlayerOverlay(vm, PlayerOverlayView.Cover, onDismiss, onOpenAudioEffect = null)

@Composable
fun PlayerOverlay(
    vm: MainViewModel,
    initialView: PlayerOverlayView = PlayerOverlayView.Cover,
    onDismiss: () -> Unit,
    onOpenAudioEffect: (() -> Unit)? = null,
    activeEffectLabel: String? = null,
    openRequestId: Int = 0,
) {
    val player by vm.player.state.collectAsState()
    val brightMedia = remember(player.meshColors) {
        player.meshColors.map { it.luminance() }.average() > 0.55f
    }
    val settings by vm.settings.collectAsState()
    val window = LocalLiquidWindowClass.current
    val dismiss by rememberUpdatedState(onDismiss)
    var requestedView by rememberSaveable(initialView, openRequestId) { mutableStateOf(initialView) }
    var immersiveLyrics by rememberSaveable { mutableStateOf(false) }
    var dragY by remember(openRequestId) { mutableFloatStateOf(0f) }
    var dragging by remember(openRequestId) { mutableStateOf(false) }
    var dismissedByDrag by remember(openRequestId) { mutableStateOf(false) }
    val settledY by animateFloatAsState(
        dragY,
        if (dragging || dismissedByDrag) snap() else LiquidMotion.prototypeTween(LiquidMotion.NowPlayingTransitionMs),
        label = "playerDismissOffset",
    )
    val density = LocalDensity.current
    val displayedY = if (dragging || dismissedByDrag) dragY else settledY
    val dragProgress = (displayedY / with(density) { 280.dp.toPx() }).coerceIn(0f, 1f)
    val track = player.currentTrack
    val coverUrl = player.resolvedCoverUrl ?: track?.picUrl
    val haze = remember { HazeState() }
    val context = LocalContext.current
    val audioOutput = rememberAudioOutputState()
    var showOutputSheet by remember { mutableStateOf(false) }
    val openOutputSwitcher: () -> Unit = { if (!openAudioOutputSwitcher(context)) showOutputSheet = true }

    DisposableEffect(vm) {
        vm.app.desktopLyricManager.setSuppressed("player_overlay", true)
        onDispose { vm.app.desktopLyricManager.setSuppressed("player_overlay", false) }
    }

    BoxWithConstraints(
        Modifier.fillMaxSize().graphicsLayer {
            translationY = displayedY
            scaleX = 1f - dragProgress * 0.045f
            scaleY = scaleX
            transformOrigin = TransformOrigin(0.5f, 0f)
        }.clip(RoundedCornerShape(topStart = 28.dp * dragProgress, topEnd = 28.dp * dragProgress)),
    ) {
        val safeArea = WindowInsets.safeDrawing.asPaddingValues()
        val direction = LocalLayoutDirection.current
        val safeWidth = maxWidth - safeArea.calculateLeftPadding(direction) - safeArea.calculateRightPadding(direction)
        val safeHeight = maxHeight - safeArea.calculateTopPadding() - safeArea.calculateBottomPadding()
        val short = safeHeight < 440.dp
        val wide = window.prefersTwoPanePlayer && safeWidth >= 584.dp
        val veryShort = !wide && safeWidth >= 360.dp && safeHeight <= 280.dp
        val alwaysSplit = wide && (short || window.isCompactHeight)
        val activeView = if (alwaysSplit && requestedView == PlayerOverlayView.Cover) PlayerOverlayView.Lyrics else requestedView
        LaunchedEffect(wide, activeView) { if (wide || activeView != PlayerOverlayView.Lyrics) immersiveLyrics = false }
        val controlsInHeader = veryShort || alwaysSplit
        val useWideChrome = wide && !controlsInHeader
        val useMinimalLyricsHeader = !wide && !controlsInHeader && activeView == PlayerOverlayView.Lyrics
        val isImmersiveLyrics = useMinimalLyricsHeader && immersiveLyrics
        val hasTranslation = remember(player.lyrics) { player.lyrics.any { !it.translation.isNullOrBlank() } }
        val hasRoma = remember(player.lyrics) { player.lyrics.any { !it.romaji.isNullOrBlank() } }
        val selectView: (PlayerOverlayView) -> Unit = { target ->
            requestedView = when {
                target != activeView -> target
                !alwaysSplit -> PlayerOverlayView.Cover
                activeView == PlayerOverlayView.Queue -> PlayerOverlayView.Lyrics
                else -> activeView
            }
        }
        val dismissGesture = Modifier.pointerInput(openRequestId, dismissedByDrag) {
            if (dismissedByDrag) return@pointerInput
            val dismissDistance = 90.dp.toPx()
            var startY = 0f
            var travel = 0f
            detectVerticalDragGestures(
                onDragStart = {
                    startY = settledY
                    travel = 0f
                    dragging = true
                },
                onVerticalDrag = { _, delta ->
                    travel += delta
                    dragY = (startY + travel).coerceAtLeast(0f)
                },
                onDragCancel = { dragY = 0f; dragging = false },
                onDragEnd = {
                    dismissedByDrag = travel > dismissDistance
                    dragging = false
                    if (dismissedByDrag) dismiss() else dragY = 0f
                },
            )
        }
        PlayerBackdrop(player, coverUrl, activeView, haze)
        CompositionLocalProvider(LocalHazeState provides haze, LocalBrightMediaBackdrop provides brightMedia) {
            PlayerOverlayLayout(
                modifier = Modifier.windowInsetsPadding(WindowInsets.safeDrawing),
                wide = wide, short = short, controlsInHeader = controlsInHeader,
                canSwipeCloseSplit = !alwaysSplit,
                onBackToCover = { requestedView = PlayerOverlayView.Cover },
                activeView = activeView, immersiveLyrics = isImmersiveLyrics,
                header = { toolbar ->
                    when {
                        useWideChrome -> WidePlayerTopGrabber(dismiss, dismissGesture)
                        useMinimalLyricsHeader -> LyricsGrabberPill(dismissGesture)
                        else -> PlayerHeader(player, veryShort, dismiss, { track?.let(vm::openTrackActions) }, toolbar, dismissGesture)
                    }
                },
                utilities = {
                    if (useWideChrome) {
                        WidePlayerBottomBar(
                            player = player, view = activeView, split = activeView != PlayerOverlayView.Cover,
                            outputDevice = audioOutput.activeDevice,
                            hasTranslation = hasTranslation, hasRoma = hasRoma,
                            showTranslation = settings.showLyricTranslation, showRoma = settings.showLyricRoma,
                            onSelect = selectView, onComments = { track?.let(vm::openComments) },
                            onTimer = vm::openSleepTimer, onOpenAudioEffect = onOpenAudioEffect,
                            onOpenOutputSwitcher = openOutputSwitcher,
                            onToggleTranslation = { vm.updateSettings { it.copy(showLyricTranslation = !it.showLyricTranslation) } },
                            onToggleRoma = { vm.updateSettings { it.copy(showLyricRoma = !it.showLyricRoma) } },
                        )
                    } else {
                        Column(horizontalAlignment = Alignment.CenterHorizontally) {
                            if (!wide && !short) AudioOutputRouteChip(audioOutput.activeDevice, compact = true, onClick = openOutputSwitcher)
                            PlayerUtilities(
                                player, activeView, onSelect = selectView,
                                onComments = { track?.let(vm::openComments) }, onTimer = vm::openSleepTimer,
                                onOpenAudioEffect = onOpenAudioEffect,
                                showLabels = !wide && !short && activeView == PlayerOverlayView.Cover,
                            )
                        }
                    }
                },
                cover = { modifier ->
                    PlayerCoverStage(
                        vm, player, coverUrl, activeEffectLabel, onOpenAudioEffect,
                        onToggleLyrics = {
                            requestedView = when {
                                activeView != PlayerOverlayView.Lyrics -> PlayerOverlayView.Lyrics
                                !alwaysSplit -> PlayerOverlayView.Cover
                                else -> activeView
                            }
                        },
                        wide = useWideChrome,
                        modifier = modifier,
                    )
                },
                compactControls = { page ->
                    CompactPlayerControls(
                        vm, player, short, veryShort, activeEffectLabel, onOpenAudioEffect,
                        showVolumeSlider = page == PlayerOverlayView.Lyrics,
                    )
                },
                details = { panel, inSplit ->
                    PlayerDetailPanel(
                        vm, player, coverUrl, panel, inSplit, veryShort, isImmersiveLyrics, settings,
                        showFloatingTranslate = !useWideChrome,
                        onToggleImmersive = { if (!inSplit && !controlsInHeader) immersiveLyrics = !immersiveLyrics },
                        onBackToCover = { requestedView = PlayerOverlayView.Cover },
                    )
                },
            )
        }
    }
    if (showOutputSheet) {
        AudioOutputRouteSheet(
            state = audioOutput,
            onOpenSystemVolumePanel = { showOutputSheet = false; openSystemVolumePanel(context) },
            onOpenBluetoothSettings = { showOutputSheet = false; openBluetoothOutputSettings(context) },
            onDismiss = { showOutputSheet = false },
        )
    }
}

@Composable
private fun PlayerDetailPanel(
    vm: MainViewModel, player: PlayerUiState, coverUrl: String?, panel: PlayerOverlayView,
    inSplit: Boolean, veryShort: Boolean, immersiveLyrics: Boolean,
    settings: cn.toside.music.liquid.data.model.AppSettings,
    showFloatingTranslate: Boolean,
    onToggleImmersive: () -> Unit, onBackToCover: () -> Unit,
) {
    val track = player.currentTrack
    when (panel) {
        PlayerOverlayView.Cover -> Unit
        PlayerOverlayView.Lyrics -> {
            val backThreshold = with(LocalDensity.current) { 64.dp.toPx() }
            val swipeBack = if (!inSplit) {
                Modifier.pointerInput(backThreshold) {
                    var dragX = 0f
                    detectHorizontalDragGestures(
                        onDragStart = { dragX = 0f },
                        onHorizontalDrag = { _, dx -> dragX += dx },
                        onDragEnd = { if (dragX >= backThreshold) onBackToCover() },
                    )
                }
            } else Modifier
            Box(swipeBack.fillMaxSize()) {
                key(track?.source, track?.id) {
                    PlayerLyricsStage(
                        player, coverUrl, inSplit, veryShort, immersiveLyrics, settings.lyricFontSizeSp,
                        settings.showLyricTranslation, settings.showLyricRoma, onToggleImmersive, onBackToCover,
                        onToggleFavorite = { vm.player.toggleCurrentFavorite() },
                        onOpenMore = { track?.let(vm::openTrackActions) },
                        onLyricFontSizeChange = { s -> vm.updateSettings { it.copy(lyricFontSizeSp = s.coerceIn(16f, 30f)) } },
                        onToggleTranslation = { vm.updateSettings { it.copy(showLyricTranslation = !it.showLyricTranslation) } },
                        onToggleRoma = { vm.updateSettings { it.copy(showLyricRoma = !it.showLyricRoma) } },
                        onSeek = vm.player::seekTo,
                        showFloatingTranslate = showFloatingTranslate,
                    )
                }
            }
        }
        PlayerOverlayView.Queue -> PlayerQueueStage(vm, player, veryShort)
    }
}

@Composable
private fun PlayerBackdrop(player: PlayerUiState, coverUrl: String?, activeView: PlayerOverlayView, haze: HazeState) {
    Box(Modifier.fillMaxSize()) {
        FluidMeshBackground(
            colors = player.meshColors,
            isPlaying = player.isPlaying,
            lyricScrim = if (activeView == PlayerOverlayView.Lyrics) 0.55f else 0f,
            coverUrl = coverUrl,
            modifier = Modifier.fillMaxSize().haze(state = haze),
        )
        val veilAlpha = if (activeView == PlayerOverlayView.Cover) 0.12f else 0.20f
        Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = veilAlpha)))
    }
}

@Composable
private fun PlayerOverlayLayout(
    modifier: Modifier,
    wide: Boolean,
    short: Boolean,
    controlsInHeader: Boolean,
    canSwipeCloseSplit: Boolean,
    onBackToCover: () -> Unit,
    activeView: PlayerOverlayView,
    immersiveLyrics: Boolean,
    header: @Composable ((@Composable () -> Unit)?) -> Unit,
    utilities: @Composable () -> Unit,
    cover: @Composable (Modifier) -> Unit,
    compactControls: @Composable (PlayerOverlayView) -> Unit,
    details: @Composable (PlayerOverlayView, Boolean) -> Unit,
) {
    Column(modifier.fillMaxSize()) {
        header(if (controlsInHeader) utilities else null)
        Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
            if (wide) {
                WidePlayerStage(activeView, canSwipeCloseSplit, onBackToCover, cover, details)
            } else {
                AnimatedContent(
                    targetState = activeView,
                    modifier = Modifier.fillMaxHeight().widthIn(max = 520.dp).fillMaxWidth(),
                    transitionSpec = { LiquidMotion.tabSwitchTransition() },
                    label = "phonePlayerView",
                ) { page ->
                    if (page == PlayerOverlayView.Cover) {
                        cover(Modifier.fillMaxWidth())
                    } else {
                        Column(Modifier.fillMaxSize()) {
                            Box(Modifier.weight(1f).fillMaxWidth()) { details(page, false) }
                            AnimatedVisibility(
                                visible = !(page == PlayerOverlayView.Lyrics && immersiveLyrics),
                                enter = fadeIn(LiquidMotion.springGentle()) + expandVertically(LiquidMotion.springGentle()),
                                exit = fadeOut(LiquidMotion.springSnappy()) + shrinkVertically(LiquidMotion.springSnappy()),
                            ) { compactControls(page) }
                        }
                    }
                }
            }
        }
        if (!controlsInHeader) {
            AnimatedVisibility(
                visible = !immersiveLyrics,
                enter = fadeIn(LiquidMotion.springGentle()) + expandVertically(LiquidMotion.springGentle()),
                exit = fadeOut(LiquidMotion.springSnappy()) + shrinkVertically(LiquidMotion.springSnappy()),
            ) {
                Box(
                    Modifier.fillMaxWidth().padding(bottom = if (short) 0.dp else 8.dp),
                    contentAlignment = Alignment.Center,
                ) { utilities() }
            }
        }
    }
}

@Composable
private fun LyricsGrabberPill(modifier: Modifier = Modifier) {
    Box(modifier.fillMaxWidth().padding(top = 6.dp, bottom = 10.dp), contentAlignment = Alignment.Center) {
        Box(Modifier.width(36.dp).height(5.dp).background(Color.White.copy(alpha = 0.34f), CircleShape))
    }
}

@Composable
private fun WidePlayerStage(
    view: PlayerOverlayView,
    canSwipeClose: Boolean,
    onBackToCover: () -> Unit,
    cover: @Composable (Modifier) -> Unit,
    details: @Composable (PlayerOverlayView, Boolean) -> Unit,
) {
    val split = view != PlayerOverlayView.Cover
    val splitProgress by animateFloatAsState(
        targetValue = if (split) 1f else 0f,
        animationSpec = LiquidMotion.springGentle(),
        label = "widePlayerSplit",
    )
    val closeThreshold = with(LocalDensity.current) { 64.dp.toPx() }
    val closeAction by rememberUpdatedState(onBackToCover)
    BoxWithConstraints(
        Modifier.fillMaxHeight().widthIn(max = 1260.dp).fillMaxWidth().padding(horizontal = 20.dp).clipToBounds(),
    ) {
        val gap = if (maxWidth >= 780.dp) 36.dp else 16.dp
        val available = maxWidth - gap
        val centeredWidth = minOf(maxWidth, 480.dp)
        val progress = splitProgress.coerceIn(0f, 1f)
        val coverWidth = centeredWidth + (available * 0.43f - centeredWidth) * progress
        val coverOffset = (maxWidth - centeredWidth) / 2 * (1f - progress)
        cover(Modifier.offset(x = coverOffset).width(coverWidth))
        val swipeClose = if (canSwipeClose) {
            Modifier.pointerInput(closeThreshold) {
                var dragX = 0f
                detectHorizontalDragGestures(
                    onDragStart = { dragX = 0f },
                    onHorizontalDrag = { _, dx -> dragX += dx },
                    onDragEnd = { if (dragX >= closeThreshold) closeAction() },
                )
            }
        } else Modifier
        AnimatedVisibility(
            visible = split,
            modifier = Modifier.align(Alignment.CenterEnd).width(available * 0.57f).fillMaxHeight()
                .clipToBounds().then(swipeClose),
            enter = fadeIn(LiquidMotion.SpringGentle),
            exit = fadeOut(LiquidMotion.SpringSnappy),
        ) {
            var detailView by remember { mutableStateOf(view) }
            if (split) detailView = view
            AnimatedContent(
                targetState = detailView,
                modifier = Modifier.fillMaxSize(),
                transitionSpec = { LiquidMotion.tabSwitchTransition() },
                label = "widePlayerDetails",
            ) { panel -> details(panel, true) }
        }
    }
}

@Composable
private fun PlayerHeader(
    player: PlayerUiState,
    veryShort: Boolean,
    onDismiss: () -> Unit,
    onActions: () -> Unit,
    toolbar: (@Composable () -> Unit)?,
    modifier: Modifier = Modifier,
) {
    Column(modifier.fillMaxWidth().padding(horizontal = if (veryShort) 4.dp else 12.dp)) {
        if (!veryShort) {
            Box(Modifier.fillMaxWidth().height(14.dp), contentAlignment = Alignment.Center) {
                Box(Modifier.width(36.dp).height(4.dp).background(Color.White.copy(alpha = 0.48f), CircleShape))
            }
        }
        Row(
            Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(if (veryShort) 0.dp else 6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            PlayerIconButton(Icons.Rounded.KeyboardArrowDown, "收起播放页", glass = true, onClick = onDismiss)
            Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                player.currentTrack?.let { track ->
                    Text(
                        MusicSources.displayName(player.activeSourceBadge.ifBlank { track.source }),
                        modifier = Modifier.clip(CircleShape).background(Color.White.copy(alpha = 0.13f))
                            .padding(horizontal = 12.dp, vertical = 6.dp),
                        color = Color.White.copy(alpha = 0.92f),
                        style = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.SemiBold),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
            toolbar?.invoke()
            PlayerIconButton(
                Icons.Rounded.MoreHoriz, "更多操作", glass = true,
                enabled = player.currentTrack != null, onClick = onActions,
            )
        }
    }
}
