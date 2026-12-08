package cn.toside.music.liquid.ui.screens

import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ArrowDownward
import androidx.compose.material.icons.rounded.ExpandLess
import androidx.compose.material.icons.rounded.ExpandMore
import androidx.compose.material.icons.rounded.MusicNote
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Shuffle
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.data.model.MusicSources
import cn.toside.music.liquid.data.model.PlaylistIds
import cn.toside.music.liquid.data.model.UserPlaylist
import cn.toside.music.liquid.data.pickBestCoverUrl
import cn.toside.music.liquid.ui.DetailRoute
import cn.toside.music.liquid.ui.OnlineDetailUiState
import cn.toside.music.liquid.ui.components.CoverArt
import cn.toside.music.liquid.ui.components.liquidPress
import cn.toside.music.liquid.ui.theme.LiquidTypeScale
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
internal data class DetailHeroContent(
    val title: String,
    val eyebrow: String,
    val subtitle: String,
    val coverUrl: String?,
    val description: String?,
)

internal fun detailHeroContent(
    route: DetailRoute,
    localPlaylist: UserPlaylist?,
    online: OnlineDetailUiState,
    tracks: List<MusicInfo>,
): DetailHeroContent = when (route) {
    is DetailRoute.LocalPlaylist -> {
        val source = localPlaylist?.source?.takeIf { it.isNotBlank() }?.let(MusicSources::displayName)
        val (fallbackTitle, eyebrow) = when (route.playlistId) {
            PlaylistIds.DEFAULT -> "试听列表" to "LX COLLECTION · QUEUE"
            PlaylistIds.LOVE -> "我的收藏" to "LX COLLECTION · FAVORITES"
            else -> "歌单详情" to (source?.let { "COLLECTED · $it" } ?: "PERSONAL PLAYLIST")
        }
        DetailHeroContent(
            title = localPlaylist?.name ?: fallbackTitle, eyebrow = eyebrow,
            subtitle = listOfNotNull(source?.let { "来自 $it" }, "${tracks.size} 首歌曲").joinToString(" · "),
            coverUrl = pickBestCoverUrl(localPlaylist?.coverUrl) ?: tracks.firstTrackCover(),
            description = null,
        )
    }
    is DetailRoute.OnlineSongList -> DetailHeroContent(
        title = online.title.ifBlank { route.item.name },
        eyebrow = "CURATED PLAYLIST · ${MusicSources.displayName(online.source.ifBlank { route.item.source })}",
        subtitle = onlineDetailSubtitle(
            online.author.ifBlank { route.item.author },
            maxOf(online.total, tracks.size, route.item.total ?: 0),
            online.playCount.nonBlank() ?: route.item.playCount.nonBlank(),
        ),
        coverUrl = pickBestCoverUrl(online.coverUrl, route.item.img) ?: tracks.firstTrackCover(),
        description = online.description.nonBlank() ?: route.item.desc.nonBlank(),
    )
    is DetailRoute.Leaderboard -> DetailHeroContent(
        title = online.title.ifBlank { route.item.name },
        eyebrow = "OFFICIAL CHART · ${MusicSources.displayName(online.source.ifBlank { route.item.source })}",
        subtitle = onlineDetailSubtitle(
            online.author.ifBlank { "${MusicSources.displayName(route.item.source)}官方榜单" },
            maxOf(online.total, tracks.size),
            online.playCount.nonBlank(),
        ),
        coverUrl = pickBestCoverUrl(online.coverUrl, route.item.coverImg) ?: tracks.firstTrackCover(),
        description = online.description.nonBlank(),
    )
    DetailRoute.Downloads -> DetailHeroContent(
        title = "已下载",
        eyebrow = "OFFLINE LIBRARY",
        subtitle = "${tracks.size} 首歌曲",
        coverUrl = tracks.firstTrackCover(),
        description = null,
    )
    is DetailRoute.Album -> DetailHeroContent(route.album.name, "ALBUM", route.album.artistName, route.album.picUrl, null)
    is DetailRoute.Artist -> DetailHeroContent(route.artist.name, "ARTIST", "", route.artist.picUrl, null)
    is DetailRoute.ShareInbox -> DetailHeroContent("亲友分享", "IRISONIC CLOUD", "", null, null)
}

private fun String?.nonBlank(): String? = this?.takeIf { it.isNotBlank() }
private fun List<MusicInfo>.firstTrackCover(): String? = pickBestCoverUrl(firstNotNullOfOrNull { it.picUrl.nonBlank() })

private fun onlineDetailSubtitle(author: String, count: Int, playCount: String?): String = buildList {
    if (author.isNotBlank()) add(author)
    if (count > 0) add("$count 首")
    if (playCount != null) add("$playCount 播放")
}.joinToString(" · ")

@Composable
internal fun DetailHeroHeader(
    content: DetailHeroContent,
    horizontal: Boolean,
    short: Boolean,
    split: Boolean,
    hasTracks: Boolean,
    onPlayAll: () -> Unit,
    onShuffleAll: () -> Unit,
    scrollOffset: () -> Int,
    pullDistance: () -> Float,
    modifier: Modifier = Modifier,
    fullBleedInset: Dp? = null,
    fadeTargetColor: Color? = null,
    onDownloadAll: () -> Unit = {},
) {
    val details: @Composable (Modifier) -> Unit = {
        DetailHeroText(
            content, horizontal || split, short, hasTracks,
            onPlayAll, onShuffleAll, onDownloadAll, it, fullBleedInset != null,
        )
    }
    val topPadding = if (fullBleedInset == null) 8.dp else 0.dp
    BoxWithConstraints(modifier.fillMaxWidth().padding(top = topPadding, bottom = 20.dp)) {
        if (fullBleedInset != null) {
            val height = maxWidth.coerceIn(320.dp, 440.dp)
            Column {
                FullBleedCover(content.coverUrl, content.title, height, scrollOffset, pullDistance, fadeTargetColor)
                details(Modifier.fillMaxWidth().padding(horizontal = fullBleedInset))
            }
        } else if (horizontal) {
            val coverSize = if (short) 120.dp else (maxWidth * 0.33f).coerceIn(146.dp, 204.dp)
            Row(
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(if (short) 16.dp else 24.dp),
            ) {
                DetailCover(content.coverUrl, content.title, Modifier.size(coverSize))
                details(Modifier.weight(1f))
            }
        } else {
            val coverSize = when {
                short && split -> 112.dp
                short -> 114.dp
                else -> maxWidth.coerceAtMost(340.dp)
            }
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                Box(Modifier.graphicsLayer { clip = !split && scrollOffset() > 0 }) {
                    DetailCover(content.coverUrl, content.title, Modifier.size(coverSize))
                }
                Spacer(Modifier.height(if (short) 8.dp else 16.dp))
                details(Modifier.fillMaxWidth())
            }
        }
    }
}

@Composable
internal fun FullBleedCover(
    coverUrl: String?,
    title: String,
    height: Dp,
    scrollOffset: () -> Int,
    pull: () -> Float,
    fadeTargetColor: Color?,
    placeholder: (@Composable (Modifier) -> Unit)? = null,
) {
    val pageColor = fadeTargetColor ?: LocalLiquidColors.current.background
    val topScrim = Brush.verticalGradient(0f to Color.Black.copy(alpha = 0.26f), 0.22f to Color.Transparent)
    val bottomFade = remember(pageColor) {
        Brush.verticalGradient(
            0.60f to pageColor.copy(alpha = 0f), 0.82f to pageColor.copy(alpha = 0.58f),
            0.95f to pageColor.copy(alpha = 0.92f), 1f to pageColor,
        )
    }
    Box(Modifier.fillMaxWidth().height(height).clipToBounds()) {
        val artModifier = Modifier.matchParentSize().graphicsLayer {
            val scale = 1f + (pull() / size.height.coerceAtLeast(1f)).coerceIn(0f, 0.22f)
            transformOrigin = TransformOrigin(0.5f, 0f)
            translationY = scrollOffset() * 0.45f
            scaleX = scale
            scaleY = scale
        }
        if (coverUrl.isNullOrBlank() && placeholder != null) placeholder(artModifier)
        else DetailCover(coverUrl, title, artModifier, cornerRadius = 0.dp)
        // Keep the fade attached to the viewport so the seam stays covered during motion.
        Box(Modifier.matchParentSize().background(topScrim).background(bottomFade))
    }
}

@Composable
private fun DetailHeroText(
    content: DetailHeroContent,
    alignStart: Boolean,
    short: Boolean,
    hasTracks: Boolean,
    onPlayAll: () -> Unit,
    onShuffleAll: () -> Unit,
    onDownloadAll: () -> Unit,
    modifier: Modifier,
    fullBleed: Boolean,
) {
    val colors = LocalLiquidColors.current
    val secondary = if (fullBleed) colors.textSecondary.copy(alpha = 1f) else colors.textSecondary
    val eyebrowColor = if (fullBleed) secondary else colors.accent
    val alignment = if (alignStart) Alignment.Start else Alignment.CenterHorizontally
    val textAlign = if (alignStart) TextAlign.Start else TextAlign.Center
    Column(modifier, horizontalAlignment = alignment) {
        val titleStyle = if (short) MaterialTheme.typography.titleLarge else MaterialTheme.typography.headlineSmall
        Text(
            content.eyebrow, style = MaterialTheme.typography.labelSmall, color = eyebrowColor,
            letterSpacing = 0.9.sp, maxLines = 1, overflow = TextOverflow.Ellipsis,
        )
        Spacer(Modifier.height(4.dp))
        Text(
            content.title, style = titleStyle.copy(fontWeight = FontWeight.Bold), color = colors.textPrimary,
            textAlign = textAlign, maxLines = 2, overflow = TextOverflow.Ellipsis,
        )
        if (content.subtitle.isNotBlank()) {
            Spacer(Modifier.height(4.dp))
            Text(
                content.subtitle, style = MaterialTheme.typography.bodyMedium, color = secondary,
                textAlign = textAlign, maxLines = 1, overflow = TextOverflow.Ellipsis,
            )
        }
        Spacer(Modifier.height(if (short) 8.dp else 14.dp))
        DetailHeroActions(hasTracks, short, alignStart, onPlayAll, onShuffleAll, onDownloadAll)
        content.description?.let { DetailDescription(content.title, it, textAlign, secondary, eyebrowColor, if (short) 8.dp else 12.dp) }
    }
}

private val DescriptionLineBreak = Regex("<br\\s*/?>|</(?:p|div)>", RegexOption.IGNORE_CASE)
private val DescriptionTag = Regex("<[^>]+>")
private val DescriptionEntity = Regex("&(?:nbsp|amp|quot|#39|apos|lt|gt);")
private val DescriptionBlankLines = Regex("\n{3,}")

private fun sanitizeDescription(raw: String): String {
    val text = raw.replace(DescriptionLineBreak, "\n").replace(DescriptionTag, "")
    return text.replace(DescriptionEntity) { entity ->
        when (entity.value) {
            "&nbsp;" -> " "
            "&amp;" -> "&"
            "&quot;" -> "\""
            "&#39;", "&apos;" -> "'"
            "&lt;" -> "<"
            "&gt;" -> ">"
            else -> entity.value
        }
    }.lineSequence().joinToString("\n") { it.trim() }
        .trim().replace(DescriptionBlankLines, "\n\n")
}

@Composable
private fun DetailDescription(
    title: String, description: String, textAlign: TextAlign, textColor: Color, actionColor: Color, spacing: Dp,
) {
    val plainText = remember(description) { sanitizeDescription(description) }
    if (plainText.isBlank()) return

    var expanded by rememberSaveable(title, plainText) { mutableStateOf(false) }
    var overflows by remember(plainText) { mutableStateOf(false) }
    Spacer(Modifier.height(spacing))
    Column(Modifier.fillMaxWidth().animateContentSize()) {
        Text(
            plainText, Modifier.fillMaxWidth(), color = textColor, textAlign = textAlign,
            style = MaterialTheme.typography.bodyMedium, maxLines = if (expanded) Int.MAX_VALUE else 2,
            overflow = TextOverflow.Ellipsis, onTextLayout = { if (!expanded) overflows = it.hasVisualOverflow },
        )
        if (overflows || expanded) {
            val toggle = Modifier.align(Alignment.End).heightIn(min = 40.dp)
                .liquidPress { expanded = !expanded }.padding(horizontal = 6.dp)
            Row(toggle, verticalAlignment = Alignment.CenterVertically) {
                val icon = if (expanded) Icons.Rounded.ExpandLess else Icons.Rounded.ExpandMore
                Text(if (expanded) "收起" else "更多", color = actionColor, style = MaterialTheme.typography.labelMedium)
                Icon(icon, null, Modifier.size(16.dp), tint = actionColor)
            }
        }
    }
}

@Composable
private fun DetailHeroActions(
    enabled: Boolean,
    short: Boolean,
    alignStart: Boolean,
    onPlayAll: () -> Unit,
    onShuffleAll: () -> Unit,
    onDownloadAll: () -> Unit,
) {
    val colors = LocalLiquidColors.current
    val buttonSize = if (short) 42.dp else 48.dp
    val playBg = if (colors.isDark) {
        Color.White.copy(alpha = if (enabled) 1f else 0.34f)
    } else {
        Color(0xFF1C1C1E).copy(alpha = if (enabled) 1f else 0.32f)
    }
    val playFg = if (colors.isDark) {
        Color(0xFF121214).copy(alpha = if (enabled) 1f else 0.55f)
    } else {
        Color.White.copy(alpha = if (enabled) 0.98f else 0.65f)
    }
    Row(
        modifier = Modifier.widthIn(max = if (alignStart) 320.dp else 308.dp).fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(if (short) 12.dp else 16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        DetailHeroCircleAction(
            icon = Icons.Rounded.Shuffle,
            contentDescription = "随机播放",
            size = buttonSize,
            enabled = enabled,
            onClick = onShuffleAll,
        )
        Box(
            modifier = Modifier
                .weight(1f)
                .height(buttonSize)
                .semantics {
                    role = Role.Button
                    contentDescription = "播放"
                }
                .liquidPress(
                    enabled = enabled,
                    pressedScale = 0.96f,
                    shape = CircleShape,
                    onClick = onPlayAll,
                )
                .clip(CircleShape)
                .background(playBg),
            contentAlignment = Alignment.Center,
        ) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.Center) {
                Icon(Icons.Rounded.PlayArrow, null, Modifier.size(if (short) 20.dp else 22.dp), tint = playFg)
                Spacer(Modifier.width(5.dp))
                Text(
                    "播放",
                    color = playFg,
                    style = LiquidTypeScale.headline.copy(fontWeight = FontWeight.Bold),
                    maxLines = 1,
                )
            }
        }
        DetailHeroCircleAction(
            icon = Icons.Rounded.ArrowDownward,
            contentDescription = "下载全部",
            size = buttonSize,
            enabled = enabled,
            onClick = onDownloadAll,
        )
    }
}

@Composable
private fun DetailHeroCircleAction(
    icon: ImageVector,
    contentDescription: String,
    size: Dp,
    enabled: Boolean,
    onClick: () -> Unit,
) {
    val colors = LocalLiquidColors.current
    val bg = if (colors.isDark) Color.White.copy(alpha = 0.14f) else Color.Black.copy(alpha = 0.08f)
    val borderColor = if (colors.isDark) Color.White.copy(alpha = 0.18f) else Color.White.copy(alpha = 0.65f)
    val iconTint = if (colors.isDark) {
        Color.White.copy(alpha = if (enabled) 0.94f else 0.36f)
    } else {
        colors.textPrimary.copy(alpha = if (enabled) 0.92f else 0.34f)
    }
    Box(
        modifier = Modifier
            .size(size)
            .semantics {
                role = Role.Button
                this.contentDescription = contentDescription
            }
            .liquidPress(
                enabled = enabled,
                pressedScale = 0.94f,
                shape = CircleShape,
                onClick = onClick,
            )
            .clip(CircleShape)
            .background(bg)
            .border(0.7.dp, borderColor, CircleShape),
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            imageVector = icon,
            contentDescription = null,
            modifier = Modifier.size(if (size <= 42.dp) 19.dp else 21.dp),
            tint = iconTint,
        )
    }
}

@Composable
private fun DetailCover(url: String?, title: String, modifier: Modifier, cornerRadius: Dp = 20.dp) {
    val shape = RoundedCornerShape(cornerRadius)
    val frame = if (cornerRadius > 0.dp) {
        modifier.border(0.8.dp, Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.30f), Color.Transparent)), shape)
    } else modifier
    Box(frame) {
        if (url.isNullOrBlank()) GlassPlaceholderCover(Modifier.fillMaxSize().clip(shape))
        else CoverArt(url, Modifier.fillMaxSize(), cornerRadius, placeholderSeed = title)
    }
}

@Composable
private fun GlassPlaceholderCover(modifier: Modifier) {
    val colors = LocalLiquidColors.current
    val stops = if (colors.isDark) listOf(Color(0xFF36363E), Color(0xFF212126))
        else listOf(Color(0xFFF1F1F4), Color(0xFFDCDCE3))
    val noteTint = if (colors.isDark) Color.White.copy(alpha = 0.72f) else colors.textSecondary
    Box(modifier.background(Brush.linearGradient(stops)), contentAlignment = Alignment.Center) {
        Icon(Icons.Rounded.MusicNote, contentDescription = null, modifier = Modifier.size(38.dp), tint = noteTint)
    }
}
