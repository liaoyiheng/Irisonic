package cn.toside.music.liquid.ui.screens

import android.os.Build
import android.os.SystemClock
import androidx.compose.animation.*
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.basicMarquee
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.nestedscroll.*
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import cn.toside.music.liquid.data.model.LyricLine
import cn.toside.music.liquid.engine.LyricParser
import cn.toside.music.liquid.player.PlayerUiState
import cn.toside.music.liquid.ui.components.*
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlin.math.abs

private const val CREDIT_MAX_LINE_INDEX = 12
private const val CREDIT_MAX_TEXT_LENGTH = 48
private const val CREDIT_LATE_MAX_LENGTH = 26
private val CREDIT_LINE_REGEX = Regex(
    """^(作词|作曲|词曲|编曲|配唱制作人|制作人|制作|词|曲|演唱|原唱|歌手|混音师|混音|母带|录音室|录音|吉他|贝斯|鼓|键盘|钢琴|弦乐编写|弦乐|和声编写|和声|和音|配唱|统筹|监制|企划|出品|发行|版权|OP/SP|OP|SP)\s*[:：]""",
    RegexOption.IGNORE_CASE,
)
private val LYRIC_SIZE_PRESETS = listOf("小" to 18f, "标准" to 22f, "大" to 26f, "特大" to 30f)

@Composable
internal fun PlayerLyricsStage(
    player: PlayerUiState, coverUrl: String?, wide: Boolean, veryShort: Boolean,
    immersive: Boolean, lyricFontSizeSp: Float, showTranslation: Boolean, showRoma: Boolean,
    onToggleImmersive: () -> Unit, onBackToCover: () -> Unit, onToggleFavorite: () -> Unit,
    onOpenMore: () -> Unit, onLyricFontSizeChange: (Float) -> Unit,
    onToggleTranslation: () -> Unit, onToggleRoma: () -> Unit, onSeek: (Long) -> Unit,
    showFloatingTranslate: Boolean = !wide,
) {
    val lyrics = player.lyrics
    val (hasTranslation, hasRoma) = remember(lyrics) {
        lyrics.any { !it.translation.isNullOrBlank() } to lyrics.any { !it.romaji.isNullOrBlank() }
    }
    val toggleImmersive by rememberUpdatedState(onToggleImmersive)
    val lyricsBody: @Composable (Modifier) -> Unit = { mod ->
        if (lyrics.isEmpty()) {
            val tapMod = if (!wide) Modifier.pointerInput(Unit) { detectTapGestures { toggleImmersive() } } else Modifier
            PlayerPanelEmpty("暂无同步歌词", mod.then(tapMod))
        } else {
            LyricsViewport(
                lyrics, player.positionMs, player.isPlaying, wide, immersive, lyricFontSizeSp,
                hasTranslation, hasRoma, showTranslation, showRoma, showFloatingTranslate,
                onToggleImmersive, onToggleTranslation, onToggleRoma, onSeek, mod,
            )
        }
    }
    if (wide) {
        Box(Modifier.fillMaxSize().padding(horizontal = 8.dp)) {
            lyricsBody(Modifier.fillMaxSize())
            LyricsOptionsMenuButton(
                lyricFontSizeSp, hasTranslation, hasRoma, showTranslation, showRoma, player.currentTrack != null,
                onLyricFontSizeChange, onToggleTranslation, onToggleRoma, onOpenMore,
                Modifier.align(Alignment.TopEnd).padding(top = 4.dp, end = 4.dp),
            )
        }
    } else {
        Column(Modifier.fillMaxSize().padding(horizontal = 18.dp)) {
            LyricsHeader(
                player, coverUrl, veryShort, lyricFontSizeSp, hasTranslation, hasRoma,
                showTranslation, showRoma, onBackToCover, onToggleFavorite, onOpenMore,
                onLyricFontSizeChange, onToggleTranslation, onToggleRoma,
            )
            lyricsBody(Modifier.weight(1f))
        }
    }
}

@Composable
private fun LyricsHeader(
    player: PlayerUiState, coverUrl: String?, veryShort: Boolean,
    lyricFontSizeSp: Float, hasTranslation: Boolean, hasRoma: Boolean,
    showTranslation: Boolean, showRoma: Boolean, onBackToCover: () -> Unit,
    onToggleFavorite: () -> Unit, onOpenMore: () -> Unit, onLyricFontSizeChange: (Float) -> Unit,
    onToggleTranslation: () -> Unit, onToggleRoma: () -> Unit,
) {
    val track = player.currentTrack
    Row(
        Modifier.fillMaxWidth().padding(bottom = if (veryShort) 4.dp else 6.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        CoverArt(
            url = coverUrl, contentDescription = "返回封面", cornerRadius = 8.dp,
            modifier = Modifier.size(46.dp)
                .border(0.6.dp, Color.White.copy(alpha = 0.22f), RoundedCornerShape(8.dp))
                .semantics { role = Role.Button }
                .bouncyClick(pressedScale = 0.94f, onClick = onBackToCover),
        )
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            MarqueeLyricsTitle(track?.name ?: "歌词", MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold))
            if (!veryShort && !track?.singer.isNullOrBlank()) {
                Text(track?.singer.orEmpty(), color = Color.White.copy(alpha = 0.72f),
                    style = MaterialTheme.typography.bodySmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
        if (track != null) LyricsFavoriteButton(player.isFavorite, onToggleFavorite)
        LyricsOptionsMenuButton(
            lyricFontSizeSp, hasTranslation, hasRoma, showTranslation, showRoma, track != null,
            onLyricFontSizeChange, onToggleTranslation, onToggleRoma, onOpenMore,
        )
    }
}

@Composable
private fun LyricsOptionsMenuButton(
    lyricFontSizeSp: Float, hasTranslation: Boolean, hasRoma: Boolean, showTranslation: Boolean,
    showRoma: Boolean, hasTrack: Boolean, onLyricFontSizeChange: (Float) -> Unit,
    onToggleTranslation: () -> Unit, onToggleRoma: () -> Unit, onOpenMore: () -> Unit,
    modifier: Modifier = Modifier,
) {
    var showMenu by remember { mutableStateOf(false) }
    val density = LocalDensity.current
    Box(modifier) {
        Box(
            Modifier.size(34.dp).clip(CircleShape)
                .background(Color.White.copy(alpha = if (showMenu) 0.26f else 0.14f), CircleShape)
                .semantics { role = Role.Button; contentDescription = "歌词选项与更多" }
                .liquidPress(onClick = { showMenu = true }),
            contentAlignment = Alignment.Center,
        ) {
            Icon(Icons.Rounded.MoreHoriz, null, Modifier.size(19.dp), tint = Color.White.copy(alpha = 0.90f))
        }
        LiquidPopoverMenu(
            expanded = showMenu, onDismissRequest = { showMenu = false },
            alignment = Alignment.TopEnd, offset = IntOffset(0, with(density) { 40.dp.roundToPx() }),
            width = 236.dp, darkOverride = true,
            header = { LyricFontSizeSelector(lyricFontSizeSp, onLyricFontSizeChange) },
            items = buildLyricsMenuItems(hasTranslation, hasRoma, showTranslation, showRoma,
                onToggleTranslation, onToggleRoma, onOpenMore, hasTrack),
        )
    }
}

@Composable
private fun MarqueeLyricsTitle(text: String, style: TextStyle) {
    var boxWidth by remember { mutableIntStateOf(0) }
    var textWidth by remember(text) { mutableIntStateOf(0) }
    val overflows = boxWidth > 0 && textWidth > boxWidth
    Box(Modifier.fillMaxWidth().onSizeChanged { boxWidth = it.width }.horizontalEdgeFade(enabled = overflows)) {
        Text(
            text = text, color = Color.White, style = style, maxLines = 1,
            onTextLayout = { textWidth = it.size.width },
            modifier = Modifier.semantics { heading() }
                .basicMarquee(iterations = Int.MAX_VALUE, initialDelayMillis = 1200, velocity = 32.dp),
        )
    }
}

@Composable
private fun LyricsFavoriteButton(isFavorite: Boolean, onClick: () -> Unit) {
    val scale by animateFloatAsState(if (isFavorite) 1.06f else 1f, LiquidMotion.springBouncy(), label = "lyricFavScale")
    val tint = if (isFavorite) LocalLiquidColors.current.accent else Color.White.copy(alpha = 0.90f)
    Box(
        Modifier.size(34.dp).clip(CircleShape)
            .background(if (isFavorite) Color.White else Color.White.copy(alpha = 0.16f), CircleShape)
            .semantics { role = Role.Button; selected = isFavorite; contentDescription = if (isFavorite) "取消收藏" else "收藏歌曲" }
            .liquidPress(onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Icon(if (isFavorite) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder, null,
            tint = tint, modifier = Modifier.size(18.dp).graphicsLayer { scaleX = scale; scaleY = scale })
    }
}

@Composable
private fun LyricFontSizeSelector(currentSize: Float, onSelect: (Float) -> Unit) {
    val accent = LocalLiquidColors.current.accent
    Column(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text("歌词字号", style = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.SemiBold),
            color = Color.White.copy(alpha = 0.68f))
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            LYRIC_SIZE_PRESETS.forEach { (label, size) ->
                val active = abs(currentSize - size) < 1.5f
                Column(
                    Modifier.weight(1f).clip(RoundedCornerShape(10.dp))
                        .background(if (active) accent.copy(alpha = 0.26f) else Color.White.copy(alpha = 0.08f))
                        .border(0.6.dp, if (active) accent else Color.White.copy(alpha = 0.12f), RoundedCornerShape(10.dp))
                        .liquidPress(onClick = { onSelect(size) }).padding(vertical = 6.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text(label, style = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.SemiBold),
                        color = if (active) Color.White else Color.White.copy(alpha = 0.85f))
                    Text("${size.toInt()}", style = MaterialTheme.typography.labelSmall,
                        color = if (active) Color.White.copy(alpha = 0.86f) else Color.White.copy(alpha = 0.54f))
                }
            }
        }
    }
}

private fun buildLyricsMenuItems(
    hasTranslation: Boolean, hasRoma: Boolean, showTranslation: Boolean, showRoma: Boolean,
    onToggleTranslation: () -> Unit, onToggleRoma: () -> Unit, onOpenMore: () -> Unit, hasTrack: Boolean,
): List<LiquidPopoverItem> = buildList {
    add(LiquidPopoverItem("lyric_translation", "显示翻译",
        subtitle = "此曲暂无翻译".takeIf { !hasTranslation }, selected = showTranslation && hasTranslation,
        onClick = { if (hasTranslation) onToggleTranslation() }))
    add(LiquidPopoverItem("lyric_roma", "显示音译",
        subtitle = "此曲暂无音译".takeIf { !hasRoma }, selected = showRoma && hasRoma,
        onClick = { if (hasRoma) onToggleRoma() }))
    if (hasTrack) {
        add(LiquidPopoverItem("lyric_more_track", "更多曲目操作…", icon = Icons.Rounded.MoreHoriz,
            showDividerAbove = true, onClick = onOpenMore))
    }
}

@Composable
private fun LyricsViewport(
    lyrics: List<LyricLine>, positionMs: Long, playing: Boolean, wide: Boolean, immersive: Boolean,
    lyricFontSizeSp: Float, hasTranslation: Boolean, hasRoma: Boolean, showTranslation: Boolean,
    showRoma: Boolean, showFloatingTranslate: Boolean, onToggleImmersive: () -> Unit,
    onToggleTranslation: () -> Unit, onToggleRoma: () -> Unit, onSeek: (Long) -> Unit, modifier: Modifier,
) {
    val active = LyricParser.findActiveIndex(lyrics, positionMs)
    val effectiveFocus = if (active >= 0) active else 0
    val creditFlags = remember(lyrics) { lyrics.mapIndexed { index, line -> isMetadataCreditLine(line.text, index) } }
    val playback = rememberUpdatedState(remember(positionMs) { LyricPlaybackSample(positionMs, SystemClock.elapsedRealtime()) })
    val intervalMs = (lyrics.getOrNull(active + 1)?.timeMs?.minus(lyrics.getOrNull(active)?.timeMs ?: 0L) ?: 0L).coerceAtLeast(0L)
    val list = rememberLazyListState()
    var browsing by remember { mutableStateOf(false) }
    var seekIndex by remember { mutableStateOf<Int?>(null) }
    val density = LocalDensity.current
    val haptic = LocalHapticFeedback.current
    val targetOffsetPx = remember(density) { with(density) { 22.dp.roundToPx() } }
    val scrubIndex by remember(list, lyrics, targetOffsetPx) {
        derivedStateOf {
            list.layoutInfo.visibleItemsInfo
                .minByOrNull { abs((it.offset + it.size / 2) - targetOffsetPx) }
                ?.index?.coerceIn(0, lyrics.lastIndex) ?: effectiveFocus
        }
    }
    var lastHapticIndex by remember { mutableIntStateOf(-1) }
    LaunchedEffect(browsing, scrubIndex) {
        if (!browsing) { lastHapticIndex = -1; return@LaunchedEffect }
        if (lastHapticIndex >= 0 && lastHapticIndex != scrubIndex) {
            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
        }
        lastHapticIndex = scrubIndex
    }
    val manualScroll = remember {
        object : NestedScrollConnection {
            override fun onPreScroll(available: Offset, source: NestedScrollSource): Offset {
                if (source == NestedScrollSource.UserInput && available.y != 0f) browsing = true
                return Offset.Zero
            }
        }
    }
    LaunchedEffect(list) {
        snapshotFlow { browsing to list.isScrollInProgress }.collectLatest { (m, moving) ->
            if (m && !moving) { delay(3200L); browsing = false }
        }
    }
    val blurAvailable = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !Build.FINGERPRINT.equals("robolectric", ignoreCase = true)
    val toggleImmersiveState by rememberUpdatedState(onToggleImmersive)
    val focusLine = if (browsing) scrubIndex else effectiveFocus
    BoxWithConstraints(modifier.fillMaxWidth()) {
        val anchor = (maxHeight * if (wide) 0.22f else 0.18f).coerceIn(32.dp, if (wide) 128.dp else 96.dp)
        val rowSpacing = if (maxHeight < 220.dp) 11.dp else if (wide) 24.dp else 20.dp
        val bottomPad = (maxHeight - anchor - 48.dp).coerceAtLeast(maxHeight * 0.56f)
        FollowLyrics(list, seekIndex ?: effectiveFocus, intervalMs, browsing, seekIndex != null,
            showTranslation, showRoma, lyricFontSizeSp) { seekIndex = null }
        val bgTap = if (!wide) Modifier.pointerInput(Unit) {
            detectTapGestures { browsing = false; toggleImmersiveState() }
        } else Modifier
        LazyColumn(
            state = list,
            contentPadding = PaddingValues(start = if (wide) 8.dp else 6.dp, end = if (wide) 24.dp else 12.dp, top = anchor, bottom = bottomPad),
            modifier = Modifier.fillMaxSize().nestedScroll(manualScroll).then(bgTap).lyricEdgeFade(),
        ) {
            itemsIndexed(lyrics, key = { index, line -> "${line.timeMs}_$index" }) { index, line ->
                val isCredit = creditFlags[index]
                val spacing = lyricRowBottomSpacing(isCredit, creditFlags.getOrElse(index + 1) { false }, rowSpacing, maxHeight)
                LyricRow(
                    line, index, active, focusLine, abs(index - focusLine), browsing || seekIndex != null,
                    playing, wide, immersive, blurAvailable, isCredit, lyricFontSizeSp, showTranslation, showRoma,
                    playback, Modifier.padding(bottom = spacing),
                ) {
                    if (!wide) { browsing = false; toggleImmersiveState() }
                }
            }
        }
        val targetLine = lyrics.getOrNull(scrubIndex)
        LyricScrollSeekIndicator(
            visible = browsing && targetLine != null,
            timeMs = targetLine?.timeMs ?: 0L,
            onSeek = {
                targetLine?.let { line ->
                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                    seekIndex = scrubIndex
                    browsing = false
                    onSeek(line.timeMs)
                }
            },
            modifier = Modifier.align(Alignment.TopStart).offset(y = (anchor - 22.dp).coerceAtLeast(2.dp)),
        )
        FloatingTranslateButton(
            visible = showFloatingTranslate && !immersive && (hasTranslation || hasRoma), hasTranslation = hasTranslation, hasRoma = hasRoma,
            showTranslation = showTranslation, showRoma = showRoma,
            onToggleTranslation = onToggleTranslation, onToggleRoma = onToggleRoma,
            modifier = Modifier.align(Alignment.BottomStart).padding(start = 2.dp, bottom = 6.dp),
        )
    }
}

@Composable
private fun FloatingTranslateButton(
    visible: Boolean, hasTranslation: Boolean, hasRoma: Boolean, showTranslation: Boolean, showRoma: Boolean,
    onToggleTranslation: () -> Unit, onToggleRoma: () -> Unit, modifier: Modifier = Modifier,
) {
    var menuOpen by remember { mutableStateOf(false) }
    val active = (hasTranslation && showTranslation) || (hasRoma && showRoma)
    val density = LocalDensity.current
    val bgColor by animateColorAsState(Color.White.copy(alpha = if (active) 0.80f else 0.14f), LiquidMotion.springSnappy(), label = "trBg")
    val borderColor by animateColorAsState(Color.White.copy(alpha = if (active) 0.45f else 0.24f), LiquidMotion.springSnappy(), label = "trBorder")
    val iconTint by animateColorAsState(
        if (active) Color(0xFF16181C).copy(alpha = 0.88f) else Color.White.copy(alpha = 0.82f),
        LiquidMotion.springSnappy(), label = "trIcon",
    )
    AnimatedVisibility(visible, modifier = modifier, enter = fadeIn(LiquidMotion.springSnappy()), exit = fadeOut(LiquidMotion.springSnappy())) {
        Box {
            Box(
                Modifier.size(38.dp).clip(CircleShape)
                    .background(bgColor, CircleShape)
                    .border(if (active) 0.6.dp else 0.7.dp, borderColor, CircleShape)
                    .semantics { role = Role.Button; selected = active; contentDescription = "歌词翻译与音译" }
                    .liquidPress(onClick = {
                        when {
                            hasTranslation && hasRoma -> menuOpen = true
                            hasTranslation -> onToggleTranslation()
                            else -> onToggleRoma()
                        }
                    }),
                contentAlignment = Alignment.Center,
            ) {
                BilingualTranslateIcon(tint = iconTint, modifier = Modifier.size(20.dp))
            }
            if (hasTranslation && hasRoma) {
                LiquidPopoverMenu(
                    expanded = menuOpen, onDismissRequest = { menuOpen = false }, alignment = Alignment.BottomStart,
                    offset = IntOffset(0, -with(density) { 44.dp.roundToPx() }), width = 168.dp, darkOverride = true,
                    items = listOf(
                        LiquidPopoverItem("tr", "显示翻译", selected = showTranslation, onClick = onToggleTranslation),
                        LiquidPopoverItem("rm", "显示音译", selected = showRoma, onClick = onToggleRoma),
                    ),
                )
            }
        }
    }
}

@Composable
private fun FollowLyrics(
    list: LazyListState, focus: Int, intervalMs: Long, browsing: Boolean, seeking: Boolean,
    showTranslation: Boolean, showRoma: Boolean, lyricFontSizeSp: Float, onAlignedAfterSeek: () -> Unit,
) {
    var lastFocus by remember(list) { mutableStateOf<Int?>(null) }
    LaunchedEffect(list, focus, browsing, seeking, showTranslation, showRoma, lyricFontSizeSp) {
        if (browsing) return@LaunchedEffect
        val focusedItem = list.layoutInfo.visibleItemsInfo.firstOrNull { it.index == focus }
        val previous = lastFocus
        lastFocus = focus
        when {
            previous == null || seeking || abs(previous - focus) > 1 -> list.scrollToItem(focus)
            focusedItem != null -> list.animateScrollBy(focusedItem.offset.toFloat(), LiquidMotion.lyricPosYSpring(intervalMs))
            else -> list.animateScrollToItem(focus)
        }
        if (seeking) onAlignedAfterSeek()
    }
}

@Composable
private fun LyricRow(
    line: LyricLine, index: Int, activeIndex: Int, effectiveFocus: Int, distance: Int,
    direct: Boolean, playing: Boolean, wide: Boolean, immersive: Boolean, blurAvailable: Boolean,
    isCredit: Boolean, lyricFontSizeSp: Float, showTranslation: Boolean, showRoma: Boolean,
    playback: State<LyricPlaybackSample>, modifier: Modifier, onTap: () -> Unit,
) {
    val isActive = index == activeIndex
    val emphasize = index == effectiveFocus
    val scale by animateFloatAsState(if (emphasize && !direct) 1.025f else if (emphasize) 1.015f else 1f, LiquidMotion.springGentle(), label = "lyricScale")
    val alpha by animateFloatAsState(lyricTargetAlpha(index, effectiveFocus, distance, direct, isCredit),
        LiquidMotion.springGentle(), label = "lyricAlpha")
    val blur by animateDpAsState(lyricTargetBlur(index, effectiveFocus, distance, direct, playing, blurAvailable),
        LiquidMotion.springGentle(), label = "lyricBlur")
    val showGlow = emphasize && !direct && !isCredit
    val baseFontSize = (lyricFontSizeSp.coerceIn(16f, 30f) + 2f) + if (wide) 4f else 0f
    val subFontSize = (baseFontSize * 0.58f).coerceIn(12f, 17f)
    Column(
        modifier.fillMaxWidth().graphicsLayer {
            scaleX = scale; scaleY = scale; this.alpha = alpha; transformOrigin = TransformOrigin(0f, 0.5f)
        }.semantics {
            selected = isActive
            if (!wide) {
                role = Role.Button
                onClick(label = if (immersive) "退出沉浸歌词" else "进入沉浸歌词") { onTap(); true }
            }
        }.blur(blur, edgeTreatment = BlurredEdgeTreatment.Unbounded)
            .padding(vertical = if (isCredit) 2.dp else 3.dp),
    ) {
        val style = lyricTextStyle(baseFontSize, isCredit, glow = showGlow)
        if (isActive && !direct && line.words.isNotEmpty()) {
            TimedLyricText(line, style.copy(shadow = null), if (showGlow) FOCUS_LYRIC_SHADOW else null, playback, playing)
        } else {
            Text(line.text, color = Color.White, style = style)
        }
        line.romaji?.takeIf { showRoma && it.isNotBlank() }?.let { text ->
            Text(text, color = Color.White.copy(alpha = 0.54f),
                style = MaterialTheme.typography.bodySmall.copy(
                    fontSize = subFontSize.sp, lineHeight = (subFontSize * 1.30f).sp, fontWeight = FontWeight.Medium),
                modifier = Modifier.padding(top = 3.dp))
        }
        line.translation?.takeIf { showTranslation && it.isNotBlank() }?.let { text ->
            Text(text, color = Color.White.copy(alpha = 0.56f),
                style = MaterialTheme.typography.bodyMedium.copy(
                    fontSize = subFontSize.sp, lineHeight = (subFontSize * 1.30f).sp, fontWeight = FontWeight.Medium),
                modifier = Modifier.padding(top = 3.dp))
        }
    }
}

private fun isMetadataCreditLine(text: String, index: Int): Boolean {
    val trimmed = text.trim()
    if (trimmed.isEmpty() || trimmed.length > CREDIT_MAX_TEXT_LENGTH) return false
    if (index >= CREDIT_MAX_LINE_INDEX && trimmed.length > CREDIT_LATE_MAX_LENGTH) return false
    return CREDIT_LINE_REGEX.containsMatchIn(trimmed)
}

private fun lyricRowBottomSpacing(isCredit: Boolean, nextIsCredit: Boolean, rowSpacing: Dp, viewportHeight: Dp): Dp = when {
    !isCredit -> rowSpacing
    nextIsCredit -> 6.dp
    else -> if (viewportHeight < 220.dp) 8.dp else 14.dp
}

private fun lyricTargetAlpha(index: Int, effectiveFocus: Int, distance: Int, direct: Boolean, isCredit: Boolean): Float = when {
    isCredit && index == effectiveFocus -> 0.84f
    isCredit && direct -> 0.46f
    isCredit -> 0.30f
    index == effectiveFocus -> 1f
    direct -> 0.50f
    index == effectiveFocus + 1 -> 0.36f
    index == effectiveFocus - 1 -> 0.24f
    distance == 2 -> 0.22f
    else -> 0.16f
}

private fun lyricTargetBlur(
    index: Int, effectiveFocus: Int, distance: Int, direct: Boolean, playing: Boolean, blurAvailable: Boolean,
): Dp {
    if (!blurAvailable || direct || index == effectiveFocus) return 0.dp
    val base = when {
        index == effectiveFocus + 1 -> 1.0f
        index == effectiveFocus - 1 -> 1.8f
        distance == 2 -> 2.4f
        else -> (3.2f + (distance - 3).coerceAtLeast(0) * 0.2f).coerceAtMost(3.6f)
    }
    return (if (playing) base else base * 0.65f).dp
}

@Composable
private fun lyricTextStyle(fontSizeSp: Float, isCredit: Boolean, glow: Boolean): TextStyle = if (isCredit) {
    MaterialTheme.typography.bodyMedium.copy(fontSize = 14.sp, lineHeight = 19.sp, fontWeight = FontWeight.Medium)
} else {
    MaterialTheme.typography.headlineSmall.copy(
        fontSize = fontSizeSp.sp, lineHeight = (fontSizeSp * 1.20f).sp,
        fontWeight = FontWeight.ExtraBold, letterSpacing = (-0.5).sp,
        shadow = if (glow) FOCUS_LYRIC_SHADOW else null,
    )
}

private fun Modifier.lyricEdgeFade(): Modifier = graphicsLayer(compositingStrategy = CompositingStrategy.Offscreen)
    .drawWithContent {
        drawContent()
        drawRect(Brush.verticalGradient(
            0f to Color.Transparent, 0.03f to Color.Black.copy(alpha = 0.38f),
            0.07f to Color.Black.copy(alpha = 0.86f), 0.10f to Color.Black,
            0.80f to Color.Black, 0.88f to Color.Black.copy(alpha = 0.64f),
            0.95f to Color.Black.copy(alpha = 0.22f), 1f to Color.Transparent,
        ), blendMode = BlendMode.DstIn)
    }
