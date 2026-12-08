package cn.toside.music.liquid.ui.screens

import androidx.compose.animation.Crossfade
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.CloudDownload
import androidx.compose.material.icons.rounded.CloudQueue
import androidx.compose.material.icons.rounded.Computer
import androidx.compose.material.icons.rounded.Devices
import androidx.compose.material.icons.rounded.Language
import androidx.compose.material.icons.rounded.People
import androidx.compose.material.icons.rounded.PhoneAndroid
import androidx.compose.material.icons.rounded.PhoneIphone
import androidx.compose.material.icons.rounded.Sync
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.cloud.CloudAccountUiState
import cn.toside.music.liquid.ui.components.LiquidGlassSurface
import cn.toside.music.liquid.ui.components.LiquidMotion
import cn.toside.music.liquid.ui.components.bouncyClick
import cn.toside.music.liquid.ui.components.liquidPress
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.concentricRoundedShape
import coil.compose.AsyncImage
import coil.request.ImageRequest
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

private val AvatarGradients = listOf(
    Color(0xFFFA2D48) to Color(0xFFFF6B81),
    Color(0xFF5E5CE6) to Color(0xFF9F7AEA),
    Color(0xFF0A84FF) to Color(0xFF5AC8FA),
    Color(0xFF30D158) to Color(0xFF2AC9B3),
    Color(0xFFFF9F0A) to Color(0xFFFF5E3A),
)

internal fun resolveCloudAvatarUrl(serverUrl: String, avatarUrl: String?): String? {
    val raw = avatarUrl?.trim()?.takeIf { it.isNotEmpty() } ?: return null
    if (raw.startsWith("http://") || raw.startsWith("https://")) return raw
    val base = serverUrl.trim().trimEnd('/')
    if (base.isEmpty()) return null
    return if (raw.startsWith("/")) "$base$raw" else "$base/$raw"
}

internal fun isTimestampSet(raw: Any?): Boolean = when (raw) {
    null -> false
    is Long -> raw > 0L
    is Int -> raw > 0
    is String -> raw.isNotBlank()
    else -> true
}

internal fun formatCloudTimestamp(raw: Any?): String {
    val ms = when (raw) {
        is Long -> raw
        is Int -> raw.toLong()
        is String -> raw.toLongOrNull() ?: return raw.take(16).replace('T', ' ')
        else -> return ""
    }
    if (ms <= 0L) return ""
    val diff = (System.currentTimeMillis() - ms).coerceAtLeast(0L)
    return when {
        diff < 60_000L -> "刚刚"
        diff < 3_600_000L -> "${diff / 60_000L} 分钟前"
        diff < 86_400_000L -> "${diff / 3_600_000L} 小时前"
        else -> SimpleDateFormat("MM-dd HH:mm", Locale.getDefault()).format(Date(ms))
    }
}

internal fun cloudPlatformIcon(platform: String): ImageVector {
    val p = platform.lowercase(Locale.ROOT)
    return when {
        "android" in p -> Icons.Rounded.PhoneAndroid
        "ios" in p || "iphone" in p || "ipad" in p -> Icons.Rounded.PhoneIphone
        "win" in p || "mac" in p || "linux" in p || "desktop" in p -> Icons.Rounded.Computer
        "web" in p -> Icons.Rounded.Language
        else -> Icons.Rounded.Devices
    }
}

internal fun cloudPlatformLabel(platform: String): String {
    val p = platform.lowercase(Locale.ROOT)
    return when {
        "android" in p -> "Android"
        "ios" in p -> "iOS"
        "mac" in p -> "macOS"
        "win" in p -> "Windows"
        "linux" in p -> "Linux"
        "web" in p -> "网页端"
        else -> platform.ifBlank { "未知设备" }
    }
}

@Composable
internal fun CloudAvatar(
    name: String,
    avatarUrl: String?,
    serverUrl: String,
    size: Dp,
    modifier: Modifier = Modifier,
    ringColor: Color? = null,
) {
    val resolvedUrl = remember(serverUrl, avatarUrl) { resolveCloudAvatarUrl(serverUrl, avatarUrl) }
    val initial = remember(name) { name.trim().firstOrNull()?.uppercaseChar()?.toString() ?: "I" }
    val gradient = remember(name) {
        val idx = (name.hashCode() and Int.MAX_VALUE) % AvatarGradients.size
        val (a, b) = AvatarGradients[idx]
        Brush.linearGradient(listOf(a, b))
    }
    val context = LocalContext.current

    Box(
        modifier = modifier
            .size(size)
            .then(if (ringColor != null) Modifier.border(2.dp, ringColor, CircleShape).padding(2.dp) else Modifier)
            .clip(CircleShape)
            .background(gradient),
        contentAlignment = Alignment.Center,
    ) {
        Crossfade(targetState = resolvedUrl, animationSpec = tween(220), label = "cloud_avatar_crossfade") { url ->
            if (url == null) {
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    Text(
                        text = initial,
                        color = Color.White,
                        fontSize = (size.value * 0.42f).sp,
                        fontWeight = FontWeight.Bold,
                    )
                }
            } else {
                val request = remember(context, url) {
                    ImageRequest.Builder(context).data(url).crossfade(180).build()
                }
                AsyncImage(
                    model = request,
                    contentDescription = name,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize(),
                )
            }
        }
    }
}

@Composable
internal fun CloudSegmentedTabs(
    tabs: List<String>,
    selectedIndex: Int,
    onSelect: (Int) -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = LocalLiquidColors.current
    val shape = CircleShape
    BoxWithConstraints(
        modifier = modifier
            .fillMaxWidth()
            .height(38.dp)
            .clip(shape)
            .background(colors.badgeBg)
            .padding(3.dp),
    ) {
        val count = tabs.size.coerceAtLeast(1)
        val tabWidth = maxWidth / count
        val indicatorOffset by animateDpAsState(
            targetValue = tabWidth * selectedIndex.coerceIn(0, count - 1),
            animationSpec = LiquidMotion.springSnappy(),
            label = "cloud_segment_offset",
        )
        Box(
            modifier = Modifier
                .offset(x = indicatorOffset)
                .width(tabWidth)
                .fillMaxHeight()
                .clip(shape)
                .background(if (colors.isDark) colors.surfaceElevated else Color.White)
                .border(0.5.dp, colors.glassBorder, shape),
        )
        Row(Modifier.fillMaxSize()) {
            tabs.forEachIndexed { idx, label ->
                val active = idx == selectedIndex
                val textColor by animateColorAsState(
                    targetValue = if (active) colors.textPrimary else colors.textSecondary,
                    animationSpec = tween(160),
                    label = "cloud_segment_text_$idx",
                )
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxHeight()
                        .clip(shape)
                        .bouncyClick(pressedScale = 0.97f) { onSelect(idx) },
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = label,
                        style = MaterialTheme.typography.labelLarge,
                        fontSize = 13.sp,
                        fontWeight = if (active) FontWeight.SemiBold else FontWeight.Medium,
                        color = textColor,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
    }
}

@Composable
internal fun SettingsCloudAccountSection(
    account: CloudAccountUiState,
    unreadShares: Int,
    cloudSourceCount: Int,
    onOpenAccountSheet: () -> Unit,
    onOpenShareInbox: () -> Unit,
    onOpenCloudSources: () -> Unit,
    onSyncNow: () -> Unit,
) {
    val colors = LocalLiquidColors.current
    val cardShape = RoundedCornerShape(SettingsGroupRadius)
    val syncing = account.syncStatus == "syncing"
    val spinAngle by rememberInfiniteTransition(label = "cloud_sync_spin").animateFloat(
        initialValue = 0f,
        targetValue = 360f,
        animationSpec = infiniteRepeatable(tween(950, easing = LinearEasing), RepeatMode.Restart),
        label = "cloud_sync_angle",
    )

    SettingsSectionTitle(title = "Irisonic 云端")
    LiquidGlassSurface(shape = cardShape, dense = true, useBlur = false, modifier = Modifier.fillMaxWidth()) {
        if (account.loggedIn && account.user != null) {
            val user = account.user
            val displayName = user.nickname.orEmpty().ifBlank { user.username }
            val syncedAt = formatCloudTimestamp(account.lastSyncedAt)
            val statusLine = when {
                syncing -> "正在同步云端数据…"
                syncedAt.isNotEmpty() -> if (account.wsConnected) "实时在线 · 上次同步 $syncedAt" else "上次同步 $syncedAt"
                account.wsConnected -> "实时在线 · 已连接云端服务"
                else -> "已登录 · 等待连接"
            }

            Column(Modifier.fillMaxWidth()) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .bouncyClick(pressedScale = 0.99f, onClick = onOpenAccountSheet)
                        .padding(horizontal = SettingsGroupInset, vertical = 14.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Box {
                        CloudAvatar(name = displayName, avatarUrl = user.avatarUrl, serverUrl = account.serverUrl, size = 50.dp)
                        Box(
                            modifier = Modifier
                                .align(Alignment.BottomEnd)
                                .size(13.dp)
                                .clip(CircleShape)
                                .background(colors.surfaceElevated)
                                .padding(2.dp)
                                .clip(CircleShape)
                                .background(if (account.wsConnected) colors.success else colors.textTertiary),
                        )
                    }
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            Text(
                                text = displayName,
                                style = MaterialTheme.typography.titleMedium,
                                fontWeight = FontWeight.Bold,
                                color = colors.textPrimary,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Text(
                                text = "@${user.username}",
                                style = MaterialTheme.typography.labelSmall,
                                color = colors.textSecondary,
                                maxLines = 1,
                            )
                        }
                        Text(
                            text = statusLine,
                            style = MaterialTheme.typography.bodySmall,
                            fontSize = 12.sp,
                            color = if (account.wsConnected) colors.textSecondary else colors.textTertiary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                    Icon(Icons.Rounded.ChevronRight, null, tint = colors.textSecondary, modifier = Modifier.size(20.dp))
                }

                HorizontalDivider(Modifier.padding(horizontal = SettingsGroupInset), thickness = 0.5.dp, color = colors.separator)

                Row(
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 10.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    CloudQuickActionPill(
                        icon = Icons.Rounded.People,
                        label = "亲友分享",
                        badge = unreadShares.takeIf { it > 0 }?.let { if (it > 99) "99+" else "$it" },
                        highlight = unreadShares > 0,
                        onClick = onOpenShareInbox,
                        modifier = Modifier.weight(1f),
                    )
                    CloudQuickActionPill(
                        icon = Icons.Rounded.CloudDownload,
                        label = "云端音源",
                        badge = cloudSourceCount.takeIf { it > 0 }?.let { if (it > 99) "99+" else "$it" },
                        highlight = false,
                        onClick = onOpenCloudSources,
                        modifier = Modifier.weight(1f),
                    )
                    CloudQuickActionPill(
                        icon = Icons.Rounded.Sync,
                        label = if (syncing) "同步中" else "立即同步",
                        badge = null,
                        highlight = false,
                        iconRotation = if (syncing) spinAngle else 0f,
                        onClick = onSyncNow,
                        modifier = Modifier.weight(1f),
                    )
                }
            }
        } else {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .bouncyClick(pressedScale = 0.99f, onClick = onOpenAccountSheet)
                    .padding(horizontal = SettingsGroupInset, vertical = 16.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Box(
                    modifier = Modifier
                        .size(44.dp)
                        .clip(CircleShape)
                        .background(colors.accentSoft),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(Icons.Rounded.CloudQueue, null, tint = colors.accent, modifier = Modifier.size(23.dp))
                }
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(
                        text = "登录 Irisonic 云端账号",
                        style = MaterialTheme.typography.titleMedium,
                        fontSize = 15.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = colors.textPrimary,
                    )
                    Text(
                        text = "多端同步歌单与设置 · 亲友群组分享 · 云端音源",
                        style = MaterialTheme.typography.bodySmall,
                        fontSize = 12.sp,
                        color = colors.textSecondary,
                        maxLines = 2,
                    )
                }
                Box(
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(colors.accent)
                        .liquidPress(shape = CircleShape, pressedScale = 0.95f, onClick = onOpenAccountSheet)
                        .padding(horizontal = 14.dp, vertical = 7.dp),
                ) {
                    Text("登录", style = MaterialTheme.typography.labelLarge, fontSize = 13.sp, color = Color.White, fontWeight = FontWeight.SemiBold)
                }
            }
        }
    }
}

@Composable
private fun CloudQuickActionPill(
    icon: ImageVector,
    label: String,
    badge: String?,
    highlight: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    iconRotation: Float = 0f,
) {
    val colors = LocalLiquidColors.current
    val pillShape = concentricRoundedShape(SettingsGroupRadius, 10.dp)
    Row(
        modifier = modifier
            .height(38.dp)
            .clip(pillShape)
            .background(if (highlight) colors.accentSoft else colors.badgeBg)
            .liquidPress(shape = pillShape, pressedScale = 0.96f, onClick = onClick)
            .padding(horizontal = 5.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.Center,
    ) {
        Icon(
            imageVector = icon,
            contentDescription = null,
            tint = if (highlight) colors.accent else colors.textPrimary,
            modifier = Modifier.size(16.dp).rotate(iconRotation),
        )
        Spacer(Modifier.width(5.dp))
        Text(
            text = label,
            modifier = Modifier.weight(1f, fill = false),
            style = MaterialTheme.typography.labelMedium,
            fontSize = 12.sp,
            color = if (highlight) colors.accent else colors.textPrimary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
        if (!badge.isNullOrBlank()) {
            Spacer(Modifier.width(4.dp))
            Box(
                modifier = Modifier
                    .clip(CircleShape)
                    .background(if (highlight) colors.accent else colors.textTertiary.copy(alpha = 0.28f))
                    .padding(horizontal = 5.dp, vertical = 1.dp),
            ) {
                Text(
                    text = badge,
                    maxLines = 1,
                    softWrap = false,
                    fontSize = 10.sp,
                    fontWeight = FontWeight.Bold,
                    color = if (highlight) Color.White else colors.textPrimary,
                )
            }
        }
    }
}
