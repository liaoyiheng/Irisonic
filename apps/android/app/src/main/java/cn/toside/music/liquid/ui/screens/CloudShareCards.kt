package cn.toside.music.liquid.ui.screens

import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.PlaylistAdd
import androidx.compose.material.icons.automirrored.rounded.Undo
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.FavoriteBorder
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material.icons.rounded.StarBorder
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import cn.toside.music.liquid.cloud.CloudInboxShare
import cn.toside.music.liquid.cloud.CloudSentRecipient
import cn.toside.music.liquid.cloud.CloudSentShare
import cn.toside.music.liquid.data.model.MusicInfo
import cn.toside.music.liquid.ui.components.CoverArt
import cn.toside.music.liquid.ui.components.LiquidGlassSurface
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.concentricRoundedShape
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

private val ShareCardRadius = 20.dp
private val SharePreviewShape = concentricRoundedShape(ShareCardRadius, 10.dp)

@Composable
internal fun ReceivedShareCard(
    item: CloudInboxShare,
    serverUrl: String,
    onPlay: () -> Unit,
    onSavePlaylist: () -> Unit,
    onToggleFavorite: (MusicInfo) -> Unit,
    onToggleReact: (Boolean) -> Unit,
    onDismiss: () -> Unit,
    favoriteIds: Set<String>,
    modifier: Modifier = Modifier,
) {
    val colors = LocalLiquidColors.current
    val senderName = item.sender.nickname.orEmpty().ifBlank { item.sender.username.ifBlank { "好友" } }
    val groupTag = item.groupName?.takeIf { it.isNotBlank() }?.let { "来自「$it」" } ?: "私发给你"
    val unread = !isTimestampSet(item.readAt)
    val playlist = item.shareType.equals("playlist", ignoreCase = true)
    val tracks = item.tracksPreview
    val track = tracks.firstOrNull()

    LiquidGlassSurface(shape = RoundedCornerShape(ShareCardRadius), dense = true, useBlur = false, modifier = modifier) {
        Column(Modifier.fillMaxWidth().padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                CloudAvatar(senderName, item.sender.avatarUrl, serverUrl, size = 36.dp)
                Column(Modifier.weight(1f)) {
                    Text(senderName, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Bold,
                        color = colors.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(groupTag, style = MaterialTheme.typography.labelSmall, color = colors.accent,
                        maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                if (unread) Box(Modifier.size(7.dp).clip(CircleShape).background(colors.accent))
                ShareMessageTime(item.createdAt)
                IconButton(onClick = onDismiss, modifier = Modifier.size(48.dp)) {
                    Icon(Icons.Rounded.Close, "移除此条分享", tint = colors.textSecondary, modifier = Modifier.size(18.dp))
                }
            }
            ShareMessageText(item.message)
            ShareMusicPreview(item.title, tracks, playlist, item.playlistMode, onPlay = onPlay.takeIf { track != null })
            val onSave: (() -> Unit)? = when {
                track == null -> null
                playlist -> onSavePlaylist
                else -> ({ onToggleFavorite(track) })
            }
            ReceivedShareActions(
                playlist, track != null && track.id in favoriteIds, onSave,
                isTimestampSet(item.reactedAt), onToggleReact,
            )
        }
    }
}

@Composable
private fun ReceivedShareActions(
    playlist: Boolean,
    favorite: Boolean,
    onSave: (() -> Unit)?,
    reacted: Boolean,
    onToggleReact: (Boolean) -> Unit,
) {
    val colors = LocalLiquidColors.current
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End, verticalAlignment = Alignment.CenterVertically) {
        if (onSave != null) {
            TextButton(onClick = onSave) {
                val icon = when {
                    playlist -> Icons.AutoMirrored.Rounded.PlaylistAdd
                    favorite -> Icons.Rounded.Star
                    else -> Icons.Rounded.StarBorder
                }
                Icon(icon, null, tint = colors.accent, modifier = Modifier.size(18.dp))
                Text(when {
                    playlist -> "转存歌单"
                    favorite -> "已喜爱"
                    else -> "喜爱"
                }, color = colors.accent, modifier = Modifier.padding(start = 4.dp))
            }
        }
        IconButton(onClick = { onToggleReact(!reacted) }, modifier = Modifier.size(48.dp)) {
            Icon(
                if (reacted) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder,
                if (reacted) "取消点赞" else "点赞",
                tint = if (reacted) colors.accent else colors.textSecondary,
                modifier = Modifier.size(20.dp),
            )
        }
    }
}

@Composable
internal fun SentShareCard(
    item: CloudSentShare,
    onPlay: () -> Unit,
    onRevoke: (() -> Unit)?,
    modifier: Modifier = Modifier,
) {
    val colors = LocalLiquidColors.current
    val revoked = isTimestampSet(item.revokedAt)
    val playlist = item.shareType.equals("playlist", ignoreCase = true)
    LiquidGlassSurface(
        shape = RoundedCornerShape(ShareCardRadius), dense = true, useBlur = false,
        tintOverride = colors.accentSoft.compositeOver(colors.surface), modifier = modifier.animateContentSize(),
    ) {
        Column(Modifier.fillMaxWidth().padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("我", Modifier.weight(1f), color = colors.textPrimary, style = MaterialTheme.typography.bodyMedium,
                    fontWeight = FontWeight.Bold)
                ShareMessageTime(item.createdAt)
            }
            ShareMessageText(item.message)
            ShareMusicPreview(
                item.title, item.tracksPreview, playlist, item.playlistMode,
                onPlay = onPlay.takeIf { !revoked && item.tracksPreview.isNotEmpty() },
                outgoing = true,
            )
            if (revoked || onRevoke != null) {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                    if (revoked) {
                        Text("已撤回", style = MaterialTheme.typography.labelSmall, color = colors.textSecondary)
                    } else if (onRevoke != null) {
                        TextButton(onClick = onRevoke) {
                            Icon(Icons.AutoMirrored.Rounded.Undo, null, tint = colors.destructive, modifier = Modifier.size(16.dp))
                            Text("撤回", color = colors.destructive, modifier = Modifier.padding(start = 4.dp))
                        }
                    }
                }
            }
            if (item.recipients.isNotEmpty()) ShareReceipts(item.recipients)
        }
    }
}

@Composable
private fun ShareMessageTime(createdAt: Long) {
    if (createdAt <= 0L) return
    val configuration = LocalConfiguration.current
    val timeZone = TimeZone.getDefault()
    val time = remember(createdAt, configuration, timeZone) {
        SimpleDateFormat("HH:mm", Locale.getDefault()).apply { this.timeZone = timeZone }.format(Date(createdAt))
    }
    Text(time, color = LocalLiquidColors.current.textSecondary, style = MaterialTheme.typography.labelSmall)
}

@Composable
private fun ShareMessageText(message: String) {
    if (message.isBlank()) return
    Text(message, color = LocalLiquidColors.current.textPrimary, style = MaterialTheme.typography.bodyMedium)
}

@Composable
private fun ShareMusicPreview(
    shareTitle: String,
    tracks: List<MusicInfo>,
    playlist: Boolean,
    playlistMode: String,
    onPlay: (() -> Unit)?,
    outgoing: Boolean = false,
) {
    val colors = LocalLiquidColors.current
    val fallback = shareTitle.ifBlank { if (playlist) "歌单分享" else "单曲分享" }
    val track = tracks.firstOrNull()
    if (track == null) {
        Text(fallback, color = colors.textSecondary, style = MaterialTheme.typography.bodyMedium)
        return
    }
    val title = if (playlist) fallback else track.name.ifBlank { fallback }
    val subtitle = if (playlist) {
        val mode = if (playlistMode == "live") "实时同步" else "歌单快照"
        "${tracks.size} 首歌曲 · $mode"
    } else {
        track.singer.ifBlank { "单曲分享" }
    }
    Row(
        modifier = Modifier.fillMaxWidth().clip(SharePreviewShape)
            .background(if (outgoing || colors.isDark) colors.surface else colors.groupedBackground).padding(8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        val coverUrl = tracks.firstNotNullOfOrNull { it.picUrl }
        CoverArt(url = coverUrl, cornerRadius = 8.dp, placeholderSeed = title, modifier = Modifier.size(44.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = MaterialTheme.typography.titleSmall, color = colors.textPrimary,
                maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(subtitle, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary,
                maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        if (onPlay != null) {
            FilledIconButton(
                onClick = onPlay,
                modifier = Modifier.size(48.dp),
                shape = CircleShape,
                colors = IconButtonDefaults.filledIconButtonColors(containerColor = colors.accent, contentColor = Color.White),
            ) {
                Icon(Icons.Rounded.PlayArrow, "播放")
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ShareReceipts(recipients: List<CloudSentRecipient>) {
    val colors = LocalLiquidColors.current
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        recipients.forEach { recipient ->
            val name = recipient.user.nickname.orEmpty().ifBlank { recipient.user.username }
            Row(
                modifier = Modifier.clip(CircleShape).background(colors.badgeBg)
                    .border(0.5.dp, colors.separator, CircleShape).padding(horizontal = 9.dp, vertical = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Text(name, style = MaterialTheme.typography.labelSmall, color = colors.textPrimary)
                if (isTimestampSet(recipient.readAt)) {
                    Icon(Icons.Rounded.Check, "已读", tint = colors.success, modifier = Modifier.size(12.dp))
                }
                if (isTimestampSet(recipient.reactedAt)) {
                    Icon(Icons.Rounded.Favorite, "已点赞", tint = colors.accent, modifier = Modifier.size(12.dp))
                }
            }
        }
    }
}
