package cn.toside.music.liquid.ui.adaptive

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.QueueMusic
import androidx.compose.material.icons.automirrored.rounded.ViewSidebar
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.ExpandMore
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.PushPin
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import cn.toside.music.liquid.data.model.LibraryPin
import cn.toside.music.liquid.data.model.PlaylistFolder
import cn.toside.music.liquid.data.model.UserPlaylist
import cn.toside.music.liquid.player.PlayerUiState
import cn.toside.music.liquid.ui.DetailRoute
import cn.toside.music.liquid.ui.components.DockSearchField
import cn.toside.music.liquid.ui.components.GlassCapsuleButton
import cn.toside.music.liquid.ui.components.LiquidFloatingDock
import cn.toside.music.liquid.ui.components.LiquidGlassSurface
import cn.toside.music.liquid.ui.components.LiquidGlassVariant
import cn.toside.music.liquid.ui.components.LiquidMiniPlayerCapsule
import cn.toside.music.liquid.ui.components.LiquidMotion
import cn.toside.music.liquid.ui.components.MainTab
import cn.toside.music.liquid.ui.components.primaryTabs
import cn.toside.music.liquid.ui.components.rememberLastPrimaryTab
import cn.toside.music.liquid.ui.theme.LocalHazeState
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.concentricRoundedShape
import dev.chrisbanes.haze.HazeState
import dev.chrisbanes.haze.haze

private val TopTabsInset = 5.dp
private val SidebarRadius = 28.dp
private val SidebarInset = 12.dp
private val SidebarItemShape = concentricRoundedShape(SidebarRadius, SidebarInset)
private val SidebarWidth = 256.dp
private val SidebarGutter = 16.dp
private val navigationTabs = primaryTabs + MainTab.SEARCH

@Composable
internal fun LiquidAdaptiveShell(
    window: LiquidWindowClass, hazeState: HazeState, activeTab: MainTab, detailRoute: DetailRoute?,
    playlists: List<UserPlaylist>, playerState: PlayerUiState, playerExpanded: Boolean,
    onSelectTab: (MainTab) -> Unit, onOpenPlaylist: (String) -> Unit, onOpenPlayer: () -> Unit,
    onTogglePlay: () -> Unit, onSkipNext: () -> Unit, onSkipPrevious: () -> Unit,
    content: @Composable (bottomClearanceDp: Float) -> Unit,
) = LiquidAdaptiveShell(
    window, hazeState, activeTab, detailRoute, playlists, playerState, playerExpanded,
    onSelectTab, onOpenPlaylist, onOpenPlayer, onTogglePlay, onSkipNext, onSkipPrevious,
    content, onOpenQueue = null,
)

@Composable
internal fun LiquidAdaptiveShell(
    window: LiquidWindowClass, hazeState: HazeState, activeTab: MainTab, detailRoute: DetailRoute?,
    playlists: List<UserPlaylist>, playerState: PlayerUiState, playerExpanded: Boolean,
    onSelectTab: (MainTab) -> Unit, onOpenPlaylist: (String) -> Unit, onOpenPlayer: () -> Unit,
    onTogglePlay: () -> Unit, onSkipNext: () -> Unit, onSkipPrevious: () -> Unit,
    content: @Composable (bottomClearanceDp: Float) -> Unit,
    onOpenQueue: (() -> Unit)? = null, onOpenAudioEffect: (() -> Unit)? = null,
    pins: List<LibraryPin> = emptyList(), folders: List<PlaylistFolder> = emptyList(),
    onExecutePin: ((LibraryPin) -> Unit)? = null, searchQuery: String = "",
    onSearchQueryChange: ((String) -> Unit)? = null, onSearchSubmit: (() -> Unit)? = null,
    onExitSearch: (() -> Unit)? = null, onToggleShuffle: (() -> Unit)? = null,
    onCyclePlayMode: (() -> Unit)? = null, onOpenLyrics: (() -> Unit)? = null,
    onEditLibrary: (() -> Unit)? = null, onSidebarExpandedChange: ((Boolean) -> Unit)? = null,
) {
    var sidebarExpanded by rememberSaveable { mutableStateOf(false) }
    var overlayOpen by rememberSaveable(window.widthSizeClass, window.isCompactHeight) { mutableStateOf(false) }
    var playlistsExpanded by rememberSaveable { mutableStateOf(true) }
    val mode = window.resolveNavigationMode(sidebarExpanded)
    val compact = mode == LiquidNavigationMode.BottomDock
    val sidebarPinned = mode == LiquidNavigationMode.LeftSidebar
    val density = LocalDensity.current
    val keyboardVisible = WindowInsets.ime.getBottom(density) > 0
    val inlineSearch = activeTab == MainTab.SEARCH && onSearchQueryChange != null && !sidebarPinned
    val showChrome = !playerExpanded && (!keyboardVisible || inlineSearch)
    val showOverlay = showChrome && !keyboardVisible && !compact && !sidebarPinned && overlayOpen
    val showSidebar = showChrome && (sidebarPinned || showOverlay)
    val reportSidebarExpanded by rememberUpdatedState(onSidebarExpandedChange)
    LaunchedEffect(sidebarPinned) { reportSidebarExpanded?.invoke(sidebarPinned) }
    val hasTrack = playerState.currentTrack != null
    var dockCollapsed by remember(mode, detailRoute, activeTab == MainTab.SEARCH && !inlineSearch) { mutableStateOf(false) }
    val immersiveTint = remember(detailRoute) { mutableStateOf<Color?>(null) }
    val reportTint: (Color?) -> Unit = remember(immersiveTint) { { immersiveTint.value = it } }
    val scrollConnection = remember(density, showChrome, compact, inlineSearch, activeTab, detailRoute) {
        if (showChrome && compact && !inlineSearch) DockScrollConnection(
            with(density) { 32.dp.toPx() }, with(density) { 16.dp.toPx() }, { dockCollapsed }, { dockCollapsed = it },
        ) else null
    }
    val lastPrimaryTab = rememberLastPrimaryTab(activeTab)
    val exitSearch = onExitSearch ?: { onSelectTab(lastPrimaryTab) }
    val metrics = resolveShellMetrics(window, mode, keyboardVisible, inlineSearch, dockCollapsed, hasTrack)
    val topClearance = if (showChrome) metrics.topClearance else 0.dp

    BackHandler(enabled = showOverlay) { overlayOpen = false }
    CompositionLocalProvider(LocalLiquidWindowClass provides window) {
        Box(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Horizontal))) {
            ShellPageContent(hazeState, metrics.sidebarSpace, topClearance, scrollConnection, reportTint, metrics.bottomClearance, content)
            if (!showChrome) return@Box
            if (compact) LiquidFloatingDock(
                activeTab, onSelectTab, playerState, onOpenPlayer, onTogglePlay, onSkipNext, onSkipPrevious,
                // Unconditional: toggling imePadding before navigationBarsPadding grew UnionInsets unboundedly (ANR).
                modifier = Modifier.align(Alignment.BottomCenter).imePadding(),
                immersiveTint = immersiveTint.value, isCollapsed = dockCollapsed, onExpand = { dockCollapsed = false },
                searchQuery = searchQuery, onSearchQueryChange = onSearchQueryChange,
                onSearchSubmit = onSearchSubmit, onExitSearch = exitSearch,
            )
            if (mode == LiquidNavigationMode.TopFloatingTabs) LiquidTopTabs(
                activeTab, onSelectTab, onShowSidebar = { overlayOpen = true },
                height = metrics.topHeight, useBlur = !showOverlay, searchQuery = searchQuery,
                onSearchQueryChange = onSearchQueryChange, onSearchSubmit = onSearchSubmit, onExitSearch = exitSearch,
                modifier = Modifier.align(Alignment.TopCenter).statusBarsPadding()
                    .padding(top = metrics.topMargin, start = 16.dp, end = 16.dp),
            )
            if (!compact && hasTrack && !keyboardVisible) ShellWideMiniPlayer(
                window, metrics.sidebarSpace, metrics.widePlayerHeight, playerState, immersiveTint.value,
                onOpenPlayer, onTogglePlay, onSkipNext, onSkipPrevious, onOpenQueue, onOpenAudioEffect,
                onToggleShuffle, onCyclePlayMode, onOpenLyrics, Modifier.align(Alignment.BottomCenter),
            )
            ShellSidebarLayer(showOverlay, showSidebar, onDismissOverlay = { overlayOpen = false }) {
                LiquidSidebar(
                    activeTab, (detailRoute as? DetailRoute.LocalPlaylist)?.playlistId, playlists,
                    onSelectTab = { overlayOpen = false; onSelectTab(it) },
                    onOpenPlaylist = { overlayOpen = false; onOpenPlaylist(it) },
                    onHideSidebar = { overlayOpen = false; sidebarExpanded = false },
                    playlistsExpanded = playlistsExpanded, onTogglePlaylists = { playlistsExpanded = !playlistsExpanded },
                    pins = pins, folders = folders, onExecutePin = { pin -> overlayOpen = false; onExecutePin?.invoke(pin) },
                    onEditLibrary = onEditLibrary?.let { edit -> { overlayOpen = false; edit() } },
                )
            }
        }
    }
}

@Composable
private fun BoxScope.ShellSidebarLayer(
    showOverlay: Boolean, showSidebar: Boolean, onDismissOverlay: () -> Unit, sidebarContent: @Composable () -> Unit,
) {
    AnimatedVisibility(visible = showOverlay, enter = fadeIn(tween(180)), exit = fadeOut(tween(150))) {
        SidebarScrim(onDismissOverlay)
    }
    AnimatedVisibility(
        visible = showSidebar,
        enter = slideInHorizontally(LiquidMotion.springGentle()) { -it } + fadeIn(tween(180)),
        exit = slideOutHorizontally(LiquidMotion.springSnappy()) { -it } + fadeOut(tween(140)),
        modifier = Modifier.align(Alignment.TopStart).statusBarsPadding().navigationBarsPadding()
            .padding(start = 12.dp, top = 10.dp, bottom = 10.dp),
    ) { sidebarContent() }
}

private data class ShellMetrics(
    val sidebarSpace: Dp, val topHeight: Dp, val topMargin: Dp, val topClearance: Dp,
    val widePlayerHeight: Dp, val bottomClearance: Dp,
)

@Composable
private fun resolveShellMetrics(
    window: LiquidWindowClass, mode: LiquidNavigationMode, keyboardVisible: Boolean,
    inlineSearch: Boolean, dockCollapsed: Boolean, hasTrack: Boolean,
): ShellMetrics {
    val compact = mode == LiquidNavigationMode.BottomDock
    val navBottom = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
    val topHeight = if (window.isCompactHeight) 48.dp else 54.dp
    val topMargin = if (window.isCompactHeight) 6.dp else 10.dp
    val widePlayerHeight = if (window.isCompactHeight) 48.dp else 56.dp
    val bottomClearance = when {
        keyboardVisible && inlineSearch && compact -> if (hasTrack) 144.dp else 78.dp
        keyboardVisible -> 0.dp
        compact && hasTrack -> navBottom + 144.dp
        compact -> navBottom + 78.dp
        hasTrack -> navBottom + widePlayerHeight + 16.dp
        else -> navBottom
    }
    return ShellMetrics(
        sidebarSpace = if (mode == LiquidNavigationMode.LeftSidebar && !keyboardVisible) SidebarWidth + SidebarGutter else 0.dp,
        topHeight = topHeight, topMargin = topMargin,
        topClearance = if (mode == LiquidNavigationMode.TopFloatingTabs) topHeight + topMargin + 8.dp else 0.dp,
        widePlayerHeight = widePlayerHeight, bottomClearance = bottomClearance,
    )
}

@Composable
private fun ShellWideMiniPlayer(
    window: LiquidWindowClass, sidebarSpace: Dp, height: Dp, playerState: PlayerUiState, immersiveTint: Color?,
    onOpenPlayer: () -> Unit, onTogglePlay: () -> Unit, onSkipNext: () -> Unit, onSkipPrevious: () -> Unit,
    onOpenQueue: (() -> Unit)?, onOpenAudioEffect: (() -> Unit)?,
    onToggleShuffle: (() -> Unit)?, onCyclePlayMode: (() -> Unit)?, onOpenLyrics: (() -> Unit)?,
    modifier: Modifier = Modifier,
) {
    Box(
        modifier.fillMaxWidth().padding(start = sidebarSpace).navigationBarsPadding()
            .padding(horizontal = window.horizontalMargin, vertical = 8.dp),
        contentAlignment = Alignment.Center,
    ) {
        LiquidMiniPlayerCapsule(
            playerState, onOpenPlayer, onTogglePlay, onSkipNext, onSkipNext, onSkipPrevious, immersiveTint,
            modifier = Modifier.widthIn(max = if (window.widthSizeClass == LiquidWidthSizeClass.Medium) 600.dp else 760.dp),
            wide = true, height = height, onOpenQueue = onOpenQueue, onOpenAudioEffect = onOpenAudioEffect,
            onToggleShuffle = onToggleShuffle, onCyclePlayMode = onCyclePlayMode, onOpenLyrics = onOpenLyrics,
        )
    }
}

@Composable
private fun ShellPageContent(
    hazeState: HazeState, sidebarSpace: Dp, topClearance: Dp, scrollConnection: NestedScrollConnection?,
    reportTint: (Color?) -> Unit, bottomClearance: Dp, content: @Composable (Float) -> Unit,
) {
    // Chrome is a sibling of the Haze source; pages consume LocalTopBarClearance so scrolling flows behind floating pills.
    Box(Modifier.fillMaxSize().haze(hazeState).background(LocalLiquidColors.current.background)) {
        CompositionLocalProvider(
            LocalHazeState provides null,
            LocalTopBarClearance provides topClearance,
            LocalImmersiveTintReporter provides reportTint,
        ) {
            Box(
                Modifier.fillMaxSize().padding(start = sidebarSpace).imePadding()
                    .let { if (scrollConnection != null) it.nestedScroll(scrollConnection) else it },
            ) { content(bottomClearance.value) }
        }
    }
}

private class DockScrollConnection(
    private val collapseThreshold: Float,
    private val expandThreshold: Float,
    private val isCollapsed: () -> Boolean,
    private val setCollapsed: (Boolean) -> Unit,
) : NestedScrollConnection {
    private var distance = 0f
    private var lastCollapsed = isCollapsed()

    override fun onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource): Offset {
        if (source != NestedScrollSource.UserInput) return Offset.Zero
        val collapsed = isCollapsed()
        if (lastCollapsed != collapsed) {
            distance = 0f
            lastCollapsed = collapsed
        }
        if (collapsed && available.y > 0f && consumed.y >= 0f) {
            setCollapsed(false)
            lastCollapsed = false
            distance = 0f
            return Offset.Zero
        }
        val delta = if (collapsed) consumed.y else -consumed.y
        if (delta < 0f) distance = 0f
        if (delta > 0f) {
            distance += delta
            val threshold = if (collapsed) expandThreshold else collapseThreshold
            if (distance >= threshold) {
                setCollapsed(!collapsed)
                lastCollapsed = !collapsed
                distance = 0f
            }
        }
        return Offset.Zero
    }
}

@Composable
private fun LiquidTopTabs(
    activeTab: MainTab,
    onSelectTab: (MainTab) -> Unit,
    onShowSidebar: () -> Unit,
    height: Dp,
    useBlur: Boolean,
    searchQuery: String,
    onSearchQueryChange: ((String) -> Unit)?,
    onSearchSubmit: (() -> Unit)?,
    onExitSearch: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val editSearchQuery = onSearchQueryChange.takeIf { activeTab == MainTab.SEARCH }
    val innerSize = (height - TopTabsInset * 2).coerceAtLeast(38.dp)
    BoxWithConstraints(modifier) {
        val searchWidth by animateDpAsState(
            if (editSearchQuery != null) minOf(272.dp, maxWidth * 0.42f) else innerSize,
            LiquidMotion.springSnappy(), label = "top_search_width",
        )
        val tabWidth = ((maxWidth - searchWidth - innerSize - 24.dp) / primaryTabs.size).coerceAtLeast(0.dp)
        LiquidGlassSurface(
            shape = CircleShape, dense = true, useBlur = useBlur,
            variant = LiquidGlassVariant.Regular, refractionEnabled = true,
        ) {
            Row(
                modifier = Modifier.height(height).padding(TopTabsInset).selectableGroup(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(2.dp),
            ) {
                SidebarToggle(expanded = false, onClick = onShowSidebar, shape = CircleShape, size = innerSize, subtle = true)
                primaryTabs.forEach { tab ->
                    ShellNavigationItem(tab.icon, tab.label, tab == activeTab, { onSelectTab(tab) },
                        Modifier.widthIn(max = tabWidth).fillMaxHeight(), horizontalPadding = 12.dp, shape = CircleShape)
                }
                val searchModifier = Modifier.width(searchWidth).fillMaxHeight()
                if (editSearchQuery != null) {
                    TopSearchInput(searchQuery, editSearchQuery, onSearchSubmit ?: {}, onExitSearch, searchModifier)
                } else {
                    ShellNavigationItem(MainTab.SEARCH.icon, MainTab.SEARCH.label, activeTab == MainTab.SEARCH,
                        { onSelectTab(MainTab.SEARCH) }, searchModifier, iconOnly = true, horizontalPadding = 0.dp, shape = CircleShape)
                }
            }
        }
    }
}

@Composable
private fun TopSearchInput(
    query: String, onQueryChange: (String) -> Unit, onSubmit: () -> Unit, onExit: () -> Unit, modifier: Modifier,
) {
    val colors = LocalLiquidColors.current
    val focusManager = LocalFocusManager.current
    Row(modifier.clip(CircleShape).background(colors.accentSoft), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.weight(1f).fillMaxHeight()) {
            DockSearchField(query, onQueryChange, onSubmit, showClearButton = false)
        }
        Box(Modifier.size(40.dp).clip(CircleShape).clickable(role = Role.Button, onClick = {
            focusManager.clearFocus()
            onExit()
        }), contentAlignment = Alignment.Center) {
            Icon(Icons.Rounded.Close, "关闭搜索", Modifier.size(18.dp), tint = colors.textPrimary)
        }
    }
}

@Composable
private fun SidebarScrim(onDismiss: () -> Unit) {
    Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.32f)).clickable(
        interactionSource = remember { MutableInteractionSource() }, indication = null,
        onClickLabel = "收起侧栏", onClick = onDismiss,
    ))
}

@Composable
private fun LiquidSidebar(
    activeTab: MainTab, selectedPlaylistId: String?, playlists: List<UserPlaylist>,
    onSelectTab: (MainTab) -> Unit, onOpenPlaylist: (String) -> Unit, onHideSidebar: () -> Unit,
    playlistsExpanded: Boolean, onTogglePlaylists: () -> Unit, pins: List<LibraryPin>,
    folders: List<PlaylistFolder>, onExecutePin: (LibraryPin) -> Unit,
    onEditLibrary: (() -> Unit)?, modifier: Modifier = Modifier,
) {
    val colors = LocalLiquidColors.current
    var showEditHint by rememberSaveable { mutableStateOf(false) }
    var pinsExpanded by rememberSaveable { mutableStateOf(true) }
    var expandedFolders by rememberSaveable { mutableStateOf(arrayListOf<String>()) }
    val playlistsById = remember(playlists) { playlists.associateBy { it.id } }
    val rootPlaylists = remember(playlists, folders) {
        val assignedIds = folders.flatMap { it.playlistIds }.toSet()
        playlists.filterNot { it.id in assignedIds }
    }
    LiquidGlassSurface(
        modifier = modifier.width(SidebarWidth).fillMaxHeight().pointerInput(Unit) {
            // Keep taps on blank areas of the sidebar from reaching the dismiss scrim.
            awaitEachGesture { awaitFirstDown(requireUnconsumed = false) }
        },
        shape = RoundedCornerShape(SidebarRadius), dense = true,
        variant = LiquidGlassVariant.Regular, refractionEnabled = true,
    ) {
        Column(Modifier.fillMaxSize().padding(SidebarInset)) {
            SidebarHeader(
                editing = showEditHint && onEditLibrary == null,
                onEditClick = { onEditLibrary?.invoke() ?: run { showEditHint = !showEditHint } },
                onHideSidebar = onHideSidebar,
            )
            AnimatedVisibility(visible = showEditHint && onEditLibrary == null) {
                Text(
                    text = "前往「资料库」编辑置顶、歌单与文件夹",
                    color = colors.textSecondary, style = MaterialTheme.typography.labelSmall,
                    modifier = Modifier.fillMaxWidth().padding(top = 6.dp).clip(SidebarItemShape)
                        .background(colors.chipBackground).clickable { showEditHint = false }
                        .padding(horizontal = 10.dp, vertical = 6.dp),
                )
            }
            LazyColumn(
                modifier = Modifier.fillMaxWidth().weight(1f).selectableGroup(),
                verticalArrangement = Arrangement.spacedBy(3.dp),
                contentPadding = PaddingValues(top = 6.dp, bottom = 4.dp),
            ) {
                items(navigationTabs, key = { "tab:${it.name}" }) { tab ->
                    ShellNavigationItem(tab.icon, tab.label, selectedPlaylistId == null && tab == activeTab,
                        { onSelectTab(tab) }, Modifier.fillMaxWidth().heightIn(min = 48.dp), solidHighlight = true)
                }
                sidebarLibrarySections(
                    pins, pinsExpanded, { pinsExpanded = !pinsExpanded }, onExecutePin,
                    playlists, folders, playlistsExpanded, onTogglePlaylists, expandedFolders,
                    { id -> expandedFolders = ArrayList(if (id in expandedFolders) expandedFolders - id else expandedFolders + id) },
                    playlistsById, rootPlaylists, selectedPlaylistId, onOpenPlaylist,
                )
            }
        }
    }
}

private fun LazyListScope.sidebarLibrarySections(
    pins: List<LibraryPin>, pinsExpanded: Boolean, onTogglePins: () -> Unit, onExecutePin: (LibraryPin) -> Unit,
    playlists: List<UserPlaylist>, folders: List<PlaylistFolder>, playlistsExpanded: Boolean,
    onTogglePlaylists: () -> Unit, expandedFolders: List<String>, onToggleFolder: (String) -> Unit,
    playlistsById: Map<String, UserPlaylist>, rootPlaylists: List<UserPlaylist>,
    selectedPlaylistId: String?, onOpenPlaylist: (String) -> Unit,
) {
    if (pins.isNotEmpty()) {
        item(key = "pins") { SidebarSectionHeader("已置顶", pinsExpanded, onTogglePins) }
        if (pinsExpanded) items(pins, key = { "pin:${it.id}" }) { pin ->
            ShellNavigationItem(Icons.Rounded.PushPin, pin.title, false, { onExecutePin(pin) },
                Modifier.fillMaxWidth().heightIn(min = 48.dp), solidHighlight = true)
        }
    }
    if (playlists.isNotEmpty() || folders.isNotEmpty()) {
        item(key = "playlists") { SidebarSectionHeader("本地歌单", playlistsExpanded, onTogglePlaylists) }
        if (playlistsExpanded) {
            folders.forEach { folder ->
                val expanded = folder.id in expandedFolders
                item(key = "folder:${folder.id}") {
                    SidebarSectionHeader(folder.name, expanded, { onToggleFolder(folder.id) }, Icons.Rounded.Folder)
                }
                if (expanded) sidebarPlaylistRows(folder.playlistIds.mapNotNull(playlistsById::get),
                    selectedPlaylistId, onOpenPlaylist, indent = 20.dp)
            }
            sidebarPlaylistRows(rootPlaylists, selectedPlaylistId, onOpenPlaylist)
        }
    }
}

@Composable
private fun SidebarHeader(editing: Boolean, onEditClick: () -> Unit, onHideSidebar: () -> Unit) {
    val colors = LocalLiquidColors.current
    val editTint = if (editing) colors.accent else colors.textPrimary
    Row(
        modifier = Modifier.fillMaxWidth().padding(start = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Icon(Icons.Rounded.GraphicEq, contentDescription = null, tint = colors.accent)
        Text("Irisonic", Modifier.weight(1f), color = colors.textPrimary, maxLines = 1,
            overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
        GlassCapsuleButton(
            onClick = onEditClick, height = 34.dp, useBlur = false,
            tintOverride = if (editing) colors.accentSoft else colors.chipBackground,
            contentPadding = PaddingValues(horizontal = 10.dp), variant = LiquidGlassVariant.Regular,
        ) {
            Icon(Icons.Rounded.Edit, null, Modifier.size(14.dp), tint = editTint)
            Text("编辑", Modifier.padding(start = 4.dp), color = editTint,
                style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold, maxLines = 1)
        }
        SidebarToggle(expanded = true, onClick = onHideSidebar)
    }
}

private fun LazyListScope.sidebarPlaylistRows(
    playlists: List<UserPlaylist>, selectedId: String?, onOpenPlaylist: (String) -> Unit, indent: Dp = 0.dp,
) {
    items(playlists, key = { "playlist:${it.id}" }) { playlist ->
        ShellNavigationItem(Icons.AutoMirrored.Rounded.QueueMusic, playlist.name, playlist.id == selectedId,
            { onOpenPlaylist(playlist.id) }, Modifier.fillMaxWidth().padding(start = indent).heightIn(min = 48.dp),
            solidHighlight = true)
    }
}

@Composable
private fun SidebarSectionHeader(label: String, expanded: Boolean, onClick: () -> Unit, icon: ImageVector? = null) {
    val colors = LocalLiquidColors.current
    val rotation by animateFloatAsState(if (expanded) 0f else -90f, LiquidMotion.springGentle(), label = "sidebar_section")
    Row(
        Modifier.fillMaxWidth().heightIn(min = 44.dp).clip(SidebarItemShape)
            .clickable(role = Role.Button, onClickLabel = if (expanded) "收起$label" else "展开$label", onClick = onClick)
            .padding(horizontal = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Icon(Icons.Rounded.ExpandMore, null, Modifier.size(18.dp).rotate(rotation), tint = colors.textSecondary)
        if (icon != null) Icon(icon, null, Modifier.size(18.dp), tint = colors.accent)
        Text(label, color = colors.textSecondary, style = MaterialTheme.typography.labelMedium,
            maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
private fun SidebarToggle(
    expanded: Boolean, onClick: () -> Unit, shape: RoundedCornerShape = SidebarItemShape,
    size: Dp = 44.dp, subtle: Boolean = false,
) {
    val colors = LocalLiquidColors.current
    Box(
        modifier = Modifier.size(size).clip(shape)
            .background(if (subtle) Color.Transparent else colors.chipBackground)
            .clickable(role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Icon(Icons.AutoMirrored.Rounded.ViewSidebar, if (expanded) "收起侧栏" else "展开侧栏",
            Modifier.size(21.dp), tint = colors.textPrimary)
    }
}

@Composable
private fun ShellNavigationItem(
    icon: ImageVector, label: String, selected: Boolean, onClick: () -> Unit,
    modifier: Modifier = Modifier, iconOnly: Boolean = false, horizontalPadding: Dp = 12.dp,
    shape: RoundedCornerShape = SidebarItemShape, solidHighlight: Boolean = false,
) {
    val colors = LocalLiquidColors.current
    val glassPill = if (colors.isDark) Color.White.copy(alpha = 0.16f) else Color.White.copy(alpha = 0.82f)
    val bg by animateColorAsState(
        if (!selected) Color.Transparent else if (solidHighlight) colors.accent else glassPill,
        LiquidMotion.springSnappy(), label = "shell_nav_bg",
    )
    val tint by animateColorAsState(
        if (!selected) colors.textPrimary else if (solidHighlight) Color.White else colors.accent,
        LiquidMotion.springSnappy(), label = "shell_nav_tint",
    )
    Row(
        modifier = modifier.clip(shape).background(bg)
            .selectable(selected = selected, role = Role.Tab, onClick = onClick)
            .padding(horizontal = if (iconOnly) 0.dp else horizontalPadding),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = if (iconOnly) Arrangement.Center else Arrangement.spacedBy(7.dp),
    ) {
        Icon(icon, if (iconOnly) label else null, Modifier.size(21.dp), tint = tint)
        if (!iconOnly) Text(
            label, color = tint, style = MaterialTheme.typography.labelLarge,
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
            maxLines = 1, overflow = TextOverflow.Ellipsis,
        )
    }
}
