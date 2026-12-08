package cn.toside.music.liquid.ui.screens

import android.os.SystemClock
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.CardGiftcard
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Share
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import cn.toside.music.liquid.LxLiquidApp
import cn.toside.music.liquid.cloud.CloudRepository
import cn.toside.music.liquid.cloud.CloudShareConversationKey
import cn.toside.music.liquid.cloud.CloudShareDirectoryState
import cn.toside.music.liquid.cloud.CloudShareTarget
import cn.toside.music.liquid.cloud.CloudShareTimelineItem
import cn.toside.music.liquid.cloud.CloudShareTimelineState
import cn.toside.music.liquid.data.model.PlaylistIds
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.adaptive.LocalTopBarClearance
import cn.toside.music.liquid.ui.components.GlassCircleIconButton
import cn.toside.music.liquid.ui.components.LiquidGlassVariant
import cn.toside.music.liquid.ui.components.bouncyClick
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlinx.coroutines.delay

@Composable
fun CloudShareInboxScreen(
    vm: MainViewModel,
    bottomClearanceDp: Float,
    modifier: Modifier = Modifier,
    aroundShareId: String? = null,
) {
    val colors = LocalLiquidColors.current
    val account by vm.cloudAccount.collectAsState()
    val repository = (LocalContext.current.applicationContext as LxLiquidApp).cloudRepository
    val timeline by repository.shareTimeline.collectAsState()

    val directory by repository.shareConversations.collectAsState()
    val player by vm.player.state.collectAsState()
    val groups by vm.cloudGroups.collectAsState()
    val selected = directory.directory?.items?.firstOrNull { it.key == timeline.conversation }
    val showChat = timeline.opened || directory.legacy
    val unread = directory.directory?.unreadCount ?: timeline.unreadCount
    var filter by remember(account.serverUrl, account.user?.id) { mutableStateOf("") }

    DisposableEffect(repository, account.loggedIn, account.serverUrl, account.user?.id, aroundShareId) {
        if (account.loggedIn) repository.openShareConversations(aroundShareId)
        onDispose { repository.closeShareConversations() }
    }

    StandardPage(modifier = modifier, maxContentWidth = 1120.dp) { width, _ ->
        val split = width >= 680.dp && !directory.legacy
        val backToList = !split && showChat && !directory.legacy
        BackHandler(enabled = backToList) { repository.closeShareTimeline() }
        Column(Modifier.fillMaxSize().padding(top = LocalTopBarClearance.current + 8.dp)) {
            Row(
                Modifier.fillMaxWidth().padding(vertical = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                GlassCircleIconButton({ if (backToList) repository.closeShareTimeline() else vm.closeDetail() }, size = 40.dp, variant = LiquidGlassVariant.Regular) {
                    Icon(Icons.AutoMirrored.Rounded.ArrowBack, "返回", tint = colors.textPrimary)
                }
                Text(
                    text = selected?.name ?: if (unread > 0) "亲友分享 ($unread)" else "亲友分享",
                    style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold,
                    color = colors.textPrimary, modifier = Modifier.weight(1f), maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                val track = player.currentTrack
                val destination = selected?.key
                val groupId = destination?.takeIf { it.kind == "group" && groups.any { group -> group.id == it.id } }?.id
                val userId = destination?.takeIf { it.kind == "user" && groups.any { group -> group.members.any { member -> member.id == it.id } } }?.id
                if (track != null && (groupId != null || userId != null)) {
                    GlassCircleIconButton({ vm.openCloudShareSheet(CloudShareTarget.Track(track, groupId, userId)) },
                        size = 40.dp, variant = LiquidGlassVariant.Regular) {
                        Icon(Icons.Rounded.Share, "分享当前歌曲", tint = colors.textPrimary, modifier = Modifier.size(19.dp))
                    }
                }
                GlassCircleIconButton({
                    if (showChat) repository.openShareTimeline(timeline.conversation)
                    else repository.openShareConversations(aroundShareId)
                }, size = 40.dp, variant = LiquidGlassVariant.Regular) {
                    Icon(Icons.Rounded.Refresh, if (showChat) "跳到最新分享并刷新" else "刷新会话", tint = colors.textPrimary, modifier = Modifier.size(19.dp))
                }
            }
            Row(Modifier.weight(1f).fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                if (split || !showChat) ShareConversationList(
                    directory, timeline.conversation, account.serverUrl, bottomClearanceDp,
                    filter, onFilter = { filter = it }, onOpen = { repository.openShareTimeline(it) },
                    onRetry = { repository.openShareConversations(aroundShareId) },
                    modifier = if (split) Modifier.width(300.dp) else Modifier.weight(1f),
                )
                if (showChat) key(timeline.conversation, timeline.positionRequest) {
                    ShareTimelineList(timeline, repository, vm, account.serverUrl, bottomClearanceDp, Modifier.weight(1f))
                } else if (split) Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                    InboxEmptyState("选择会话", "查看与好友或群组的分享")
                }
            }
        }
    }
}

@Composable
private fun ShareConversationList(
    state: CloudShareDirectoryState,
    selected: CloudShareConversationKey?,
    serverUrl: String,
    bottomClearanceDp: Float,
    filter: String,
    onFilter: (String) -> Unit,
    onOpen: (CloudShareConversationKey) -> Unit,
    onRetry: () -> Unit,
    modifier: Modifier,
) {
    val colors = LocalLiquidColors.current
    val items = state.directory?.items.orEmpty().filter { filter.isEmpty() || it.key.kind == filter }
    Column(modifier) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            listOf("" to "全部", "user" to "好友", "group" to "群组").forEach { (kind, label) ->
                FilterChip(selected = filter == kind, onClick = { onFilter(kind) }, label = { Text(label) })
            }
        }
        state.error?.let { ShareTimelineStatus("$it · 点击重试", onRetry) }
        LazyColumn(contentPadding = PaddingValues(bottom = bottomClearanceDp.dp + 20.dp)) {
            items(items, key = { "${it.key.kind}:${it.key.id}" }) { entry ->
                Row(
                    Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp))
                        .background(if (entry.key == selected) colors.accentSoft else Color.Transparent)
                        .bouncyClick(onClick = { onOpen(entry.key) }).padding(10.dp),
                    horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically,
                ) {
                    CloudAvatar(entry.name, entry.avatarUrl, serverUrl, size = 42.dp)
                    Column(Modifier.weight(1f)) {
                        Text(entry.name, color = colors.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(entry.latestText ?: if (entry.key.kind == "group") "群组" else "好友",
                            color = colors.textSecondary, style = MaterialTheme.typography.bodySmall,
                            maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    Column(horizontalAlignment = Alignment.End) {
                        Text(formatCloudTimestamp(entry.latestAt), color = colors.textSecondary, style = MaterialTheme.typography.labelSmall)
                        if (entry.unreadCount > 0) Text("${entry.unreadCount} 未读", color = colors.accent, style = MaterialTheme.typography.labelSmall)
                    }
                }
            }
            if (items.isEmpty() && state.error == null) item {
                ShareTimelineStatus(if (state.loading) "正在加载会话…" else "暂无会话")
            }
        }
    }
}

@Composable
private fun ShareTimelineList(
    timeline: CloudShareTimelineState,
    repository: CloudRepository,
    vm: MainViewModel,
    serverUrl: String,
    bottomClearanceDp: Float,
    modifier: Modifier = Modifier,
) {
    val favorites by remember(vm) { vm.repo.observePlaylistTracks(PlaylistIds.LOVE) }.collectAsState(emptyList())
    val favoriteIds = remember(favorites) { favorites.mapTo(mutableSetOf()) { it.id } }
    val formatter = remember { SimpleDateFormat("yyyy年M月d日", Locale.getDefault()) }
    val dates = remember(timeline.items) { timeline.items.map { formatter.format(Date(it.createdAt)) } }
    val initialIndex = remember {
        val index = timeline.items.indexOfFirst { it.shareId == timeline.requestedAnchor }.coerceAtLeast(0)
        index + (0 until index).count { dates[it] != dates[it + 1] } + if (timeline.hasNewer) 1 else 0
    }
    val listState = rememberLazyListState(initialFirstVisibleItemIndex = initialIndex)
    LaunchedEffect(listState, timeline.nextCursor, timeline.loading, timeline.error) {
        if (timeline.nextCursor == null || timeline.loading || timeline.error != null) return@LaunchedEffect
        snapshotFlow {
            val layout = listState.layoutInfo
            layout.visibleItemsInfo.any { it.index >= layout.totalItemsCount - 3 }
        }.collect { nearTop -> if (nearTop) repository.loadOlderShareTimeline() }
    }

    LazyColumn(
        modifier = modifier.fillMaxWidth(),
        state = listState,
        reverseLayout = true,
        contentPadding = PaddingValues(top = 8.dp, bottom = bottomClearanceDp.dp + 20.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp, Alignment.Bottom),
    ) {
        if (timeline.hasNewer) item("newer") {
            ShareTimelineStatus("有更新的分享 · 跳到最新") { repository.openShareTimeline(timeline.conversation) }
        }
        timeline.items.forEachIndexed { index, message ->
            item("share:${message.shareId}") {
                ShareTimelineRow(message, vm, serverUrl, timeline.serverClockOffset, favoriteIds)
            }
            val date = dates[index]
            if (date != dates.getOrNull(index + 1)) item("date:$date") { ShareTimelineStatus(date) }
        }
        when {
            timeline.loading -> item("loading") { ShareTimelineStatus("正在加载…") }
            timeline.error != null -> item("error") {
                ShareTimelineStatus("${timeline.error} · 点击重试", repository::retryShareTimeline)
            }
            timeline.items.isEmpty() -> item("empty") {
                InboxEmptyState(title = "暂无分享", subtitle = "收到和发出的歌曲或歌单会显示在这里")
            }
        }
    }
}

@Composable
private fun ShareTimelineStatus(message: String, onClick: (() -> Unit)? = null) {
    val modifier = if (onClick == null) Modifier else Modifier.bouncyClick(onClick = onClick)
    Box(modifier.fillMaxWidth().padding(vertical = 12.dp), contentAlignment = Alignment.Center) {
        Text(message, color = LocalLiquidColors.current.textSecondary, style = MaterialTheme.typography.bodySmall)
    }
}

@Composable
private fun ShareTimelineRow(
    item: CloudShareTimelineItem,
    vm: MainViewModel,
    serverUrl: String,
    clockOffset: Long?,
    favoriteIds: Set<String>,
) {
    Box(Modifier.fillMaxWidth()) {
        when (item) {
            is CloudShareTimelineItem.Incoming -> {
                val share = remember(item.share) {
                    val incoming = item.share
                    val tracks = incoming.tracksPreview.ifEmpty { listOfNotNull(incoming.trackPreview) }
                        .filter { it.id.isNotBlank() }
                    incoming.copy(trackPreview = tracks.firstOrNull(), tracksPreview = tracks)
                }
                ReceivedShareCard(
                    item = share,
                    serverUrl = serverUrl,
                    onPlay = { vm.cloudPlaySharedTrack(share) },
                    onSavePlaylist = { vm.cloudSaveSharedPlaylist(share) },
                    onToggleFavorite = vm::toggleFavoriteTrack,
                    onToggleReact = { reacted ->
                        if (!isTimestampSet(share.readAt)) vm.cloudMarkShareRead(share.deliveryId)
                        vm.cloudToggleShareReact(share.deliveryId, reacted)
                    },
                    onDismiss = { vm.cloudDismissInboxShare(share.deliveryId) },
                    favoriteIds = favoriteIds,
                    modifier = Modifier.align(Alignment.CenterStart).widthIn(max = 400.dp).fillMaxWidth(0.9f),
                )
            }
            is CloudShareTimelineItem.Outgoing -> SentShareCard(
                item = item.share,
                onPlay = {
                    val tracks = item.share.tracksPreview
                    val sourceName = "我的分享"
                    if (tracks.size > 1) {
                        vm.player.playList(tracks, sourceName = sourceName, recordAudition = true)
                    } else {
                        tracks.firstOrNull()?.let { vm.player.playSingleTrack(it, sourceName) }
                    }
                },
                onRevoke = shareRevokeAction(item, clockOffset) { vm.cloudRevokeSentShare(item.shareId) },
                modifier = Modifier.align(Alignment.CenterEnd).widthIn(max = 400.dp).fillMaxWidth(0.9f),
            )
        }
    }
}

@Composable
private fun shareRevokeAction(item: CloudShareTimelineItem.Outgoing, clockOffset: Long?, revoke: () -> Unit): (() -> Unit)? {
    val deadline = item.revokeDeadline ?: (item.createdAt + 180_000L)
    fun now() = clockOffset?.plus(SystemClock.elapsedRealtime()) ?: System.currentTimeMillis()
    var expired by remember(deadline, clockOffset) { mutableStateOf(now() >= deadline) }
    LaunchedEffect(deadline, clockOffset) {
        delay((deadline - now()).coerceAtLeast(0))
        expired = true
    }
    if (expired || item.createdAt <= 0L || isTimestampSet(item.share.revokedAt)) return null
    return { if (now() < deadline) revoke() }
}

@Composable
private fun InboxEmptyState(title: String, subtitle: String) {
    val colors = LocalLiquidColors.current
    Column(
        modifier = Modifier.fillMaxWidth().padding(vertical = 52.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Box(Modifier.size(54.dp).clip(CircleShape).background(colors.badgeBg), contentAlignment = Alignment.Center) {
            Icon(Icons.Rounded.CardGiftcard, null, tint = colors.textSecondary, modifier = Modifier.size(26.dp))
        }
        Text(title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold, color = colors.textPrimary)
        Text(subtitle, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
    }
}
