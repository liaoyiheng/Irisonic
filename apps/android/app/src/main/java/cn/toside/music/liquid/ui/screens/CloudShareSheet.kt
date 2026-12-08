package cn.toside.music.liquid.ui.screens

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.cloud.CloudGroup
import cn.toside.music.liquid.cloud.CloudShareTarget
import cn.toside.music.liquid.cloud.CloudUser
import cn.toside.music.liquid.data.model.MusicSources
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.components.CoverArt
import cn.toside.music.liquid.ui.components.LiquidMotion
import cn.toside.music.liquid.ui.components.SyncModalSheetSystemBars
import cn.toside.music.liquid.ui.components.bouncyClick
import cn.toside.music.liquid.ui.components.liquidPress
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.concentricRoundedShape
import kotlinx.coroutines.delay

private val ShareSheetRadius = 28.dp
private val ShareCardShape = concentricRoundedShape(ShareSheetRadius, 12.dp)

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun CloudShareSheet(vm: MainViewModel, target: CloudShareTarget, onDismiss: () -> Unit) {
    val colors = LocalLiquidColors.current
    val account by vm.cloudAccount.collectAsState()
    val groups by vm.cloudGroups.collectAsState()
    val sending by vm.cloudShareSending.collectAsState()
    val maxHeight = (LocalConfiguration.current.screenHeightDp * 0.86f).dp

    val trackTarget = target as? CloudShareTarget.Track
    var selectedGroupIds by remember(target) { mutableStateOf(setOfNotNull(trackTarget?.groupId)) }
    var selectedUserIds by remember(target) { mutableStateOf(setOfNotNull(trackTarget?.userId)) }
    var message by remember { mutableStateOf("") }
    var playlistModeIdx by remember { mutableIntStateOf(0) }
    var errorMsg by remember { mutableStateOf<String?>(null) }
    var sentSuccess by remember { mutableStateOf(false) }

    LaunchedEffect(Unit) { if (account.loggedIn) vm.cloudRefreshGroups() }
    LaunchedEffect(sentSuccess) { if (sentSuccess) { delay(700L); onDismiss() } }

    val currentUserId = account.user?.id
    val members = remember(groups, currentUserId) {
        val seen = LinkedHashMap<String, CloudUser>()
        groups.forEach { g -> g.members.forEach { m -> if (m.id != currentUserId) seen.putIfAbsent(m.id, m) } }
        seen.values.toList()
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.surfaceElevated,
        shape = RoundedCornerShape(topStart = ShareSheetRadius, topEnd = ShareSheetRadius),
        dragHandle = { BottomSheetDefaults.DragHandle(color = colors.textTertiary.copy(alpha = 0.45f)) },
        contentWindowInsets = { WindowInsets(0, 0, 0, 0) },
    ) {
        SyncModalSheetSystemBars(darkSheetSurface = colors.isDark)
        Column(
            modifier = Modifier.fillMaxWidth().heightIn(max = maxHeight).navigationBarsPadding().imePadding()
                .verticalScroll(rememberScrollState()).padding(start = 18.dp, end = 18.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text("分享给亲友", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold, color = colors.textPrimary, modifier = Modifier.weight(1f))
                if (account.loggedIn) {
                    IconButton(onClick = vm::cloudRefreshGroups, modifier = Modifier.size(32.dp)) {
                        Icon(Icons.Rounded.Refresh, "刷新分组", tint = colors.textSecondary, modifier = Modifier.size(18.dp))
                    }
                }
                Spacer(Modifier.width(4.dp))
                Box(Modifier.size(32.dp).clip(CircleShape).background(colors.badgeBg).liquidPress(onClick = onDismiss), contentAlignment = Alignment.Center) {
                    Icon(Icons.Rounded.Close, "关闭", tint = colors.textSecondary, modifier = Modifier.size(17.dp))
                }
            }

            SharePreviewHeader(target = target)

            if (target is CloudShareTarget.Playlist) {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    CloudSegmentedTabs(tabs = listOf("歌单快照", "实时同步"), selectedIndex = playlistModeIdx, onSelect = { playlistModeIdx = it })
                    Text(
                        text = if (playlistModeIdx == 0) "分享当前曲目列表的静态副本" else "对方可查看歌单后续新增与调整",
                        style = MaterialTheme.typography.labelSmall, color = colors.textSecondary, modifier = Modifier.padding(horizontal = 4.dp),
                    )
                }
            }

            if (!account.loggedIn) {
                Column(
                    modifier = Modifier.fillMaxWidth().clip(ShareCardShape).background(colors.badgeBg).padding(16.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Text("请先登录 Irisonic 云端账号以分享给亲友分组", style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
                    Box(
                        modifier = Modifier.clip(CircleShape).background(colors.accent)
                            .liquidPress(shape = CircleShape) { onDismiss(); vm.openCloudAccountSheet() }
                            .padding(horizontal = 16.dp, vertical = 8.dp),
                    ) {
                        Text("去登录", style = MaterialTheme.typography.labelLarge, color = Color.White, fontWeight = FontWeight.SemiBold)
                    }
                }
            } else if (groups.isEmpty()) {
                Box(Modifier.fillMaxWidth().clip(ShareCardShape).background(colors.badgeBg).padding(16.dp), contentAlignment = Alignment.Center) {
                    Text("暂未加入任何亲友分组，请联系管理员在后台分配", style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
                }
            } else {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("发送到分组", style = MaterialTheme.typography.labelMedium, color = colors.textSecondary)
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        groups.forEach { group ->
                            ShareGroupChip(group, group.id in selectedGroupIds) {
                                selectedGroupIds = if (group.id in selectedGroupIds) selectedGroupIds - group.id else selectedGroupIds + group.id
                                errorMsg = null
                            }
                        }
                    }
                }

                if (members.isNotEmpty()) {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text("或私发给成员", style = MaterialTheme.typography.labelMedium, color = colors.textSecondary)
                        LazyRow(horizontalArrangement = Arrangement.spacedBy(12.dp), contentPadding = PaddingValues(horizontal = 2.dp)) {
                            items(members, key = { it.id }) { member ->
                                ShareMemberChip(member, account.serverUrl, member.id in selectedUserIds) {
                                    selectedUserIds = if (member.id in selectedUserIds) selectedUserIds - member.id else selectedUserIds + member.id
                                    errorMsg = null
                                }
                            }
                        }
                    }
                }

                OutlinedTextField(
                    value = message, onValueChange = { message = it },
                    placeholder = { Text("附言（可选），例如：这首超适合开车听") },
                    maxLines = 2, shape = RoundedCornerShape(14.dp), modifier = Modifier.fillMaxWidth(),
                )
                errorMsg?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = colors.destructive) }

                val totalSelected = selectedGroupIds.size + selectedUserIds.size
                val canSend = totalSelected > 0 && !sending && !sentSuccess
                val btnBg by animateColorAsState(
                    targetValue = when {
                        sentSuccess -> colors.success
                        canSend || sending -> colors.accent
                        else -> colors.badgeBg
                    },
                    animationSpec = tween(220),
                    label = "share_send_bg",
                )
                Box(
                    modifier = Modifier.fillMaxWidth().height(46.dp).clip(CircleShape).background(btnBg)
                        .liquidPress(enabled = canSend, shape = CircleShape, pressedScale = 0.97f) {
                            val mode = if (playlistModeIdx == 1) "live" else "snapshot"
                            vm.cloudSendShare(target, message.trim(), mode, selectedGroupIds.toList(), selectedUserIds.toList()) { ok, msg ->
                                if (ok) sentSuccess = true else errorMsg = msg.orEmpty().ifBlank { "发送失败，请重试" }
                            }
                        },
                    contentAlignment = Alignment.Center,
                ) {
                    AnimatedContent(
                        targetState = if (sentSuccess) 2 else if (sending) 1 else 0,
                        transitionSpec = { (fadeIn(tween(180)) + scaleIn(animationSpec = LiquidMotion.springBouncy(), initialScale = 0.75f)) togetherWith fadeOut(tween(120)) },
                        label = "share_send_morph",
                    ) { state ->
                        when (state) {
                            2 -> Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                Icon(Icons.Rounded.Check, null, tint = Color.White, modifier = Modifier.size(20.dp))
                                Text("已发送", style = MaterialTheme.typography.titleMedium, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = Color.White)
                            }
                            1 -> CircularProgressIndicator(Modifier.size(19.dp), color = Color.White, strokeWidth = 2.dp)
                            else -> Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                Icon(Icons.Rounded.Send, null, tint = if (canSend) Color.White else colors.textTertiary, modifier = Modifier.size(17.dp))
                                Text(
                                    text = if (totalSelected > 0) "发送给 $totalSelected 个对象" else "请选择分组或成员",
                                    style = MaterialTheme.typography.titleMedium, fontSize = 15.sp, fontWeight = FontWeight.Bold,
                                    color = if (canSend) Color.White else colors.textTertiary,
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun SharePreviewHeader(target: CloudShareTarget) {
    val colors = LocalLiquidColors.current
    val (cover, title, subtitle, tag) = when (target) {
        is CloudShareTarget.Track -> arrayOf(target.track.picUrl, target.track.name, "${target.track.singer.ifBlank { "未知艺人" }} · ${MusicSources.displayName(target.track.source)}", "单曲")
        is CloudShareTarget.Playlist -> arrayOf(target.tracks.firstOrNull { !it.picUrl.isNullOrBlank() }?.picUrl, target.title, "共 ${target.tracks.size} 首歌曲", "歌单")
    }
    Row(
        modifier = Modifier.fillMaxWidth().clip(ShareCardShape).background(colors.badgeBg).padding(10.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        CoverArt(url = cover, cornerRadius = 11.dp, placeholderSeed = title.orEmpty(), modifier = Modifier.size(50.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title.orEmpty(), style = MaterialTheme.typography.titleMedium, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = colors.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(subtitle.orEmpty(), style = MaterialTheme.typography.bodySmall, fontSize = 12.sp, color = colors.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Box(Modifier.clip(CircleShape).background(colors.accentSoft).padding(horizontal = 8.dp, vertical = 3.dp)) {
            Text(tag.orEmpty(), style = MaterialTheme.typography.labelSmall, color = colors.accent, fontWeight = FontWeight.Bold)
        }
    }
}

@Composable
private fun ShareGroupChip(group: CloudGroup, selected: Boolean, onToggle: () -> Unit) {
    val colors = LocalLiquidColors.current
    val popScale = remember { Animatable(1f) }
    LaunchedEffect(selected) { if (selected) { popScale.snapTo(0.9f); popScale.animateTo(1f, LiquidMotion.SpringBouncy) } }
    val border by animateColorAsState(if (selected) colors.accent else colors.separator, tween(160), label = "grp_b_${group.id}")
    val bg by animateColorAsState(if (selected) colors.accentSoft else colors.badgeBg, tween(160), label = "grp_bg_${group.id}")

    Row(
        modifier = Modifier.graphicsLayer { scaleX = popScale.value; scaleY = popScale.value }
            .clip(CircleShape).background(bg).border(if (selected) 1.4.dp else 0.6.dp, border, CircleShape)
            .bouncyClick(pressedScale = 0.94f, onClick = onToggle).padding(horizontal = 12.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Icon(if (selected) Icons.Rounded.Check else Icons.Rounded.Groups, null, tint = if (selected) colors.accent else colors.textSecondary, modifier = Modifier.size(15.dp))
        Text(group.name, style = MaterialTheme.typography.labelLarge, fontSize = 13.sp, color = if (selected) colors.accent else colors.textPrimary, fontWeight = FontWeight.SemiBold)
        Text("${group.members.size}", style = MaterialTheme.typography.labelSmall, color = colors.textSecondary)
    }
}

@Composable
private fun ShareMemberChip(user: CloudUser, serverUrl: String, selected: Boolean, onToggle: () -> Unit) {
    val colors = LocalLiquidColors.current
    val displayName = user.nickname.ifBlank { user.username }
    val scale by animateFloatAsState(if (selected) 1.07f else 1f, LiquidMotion.SpringBouncy, label = "mem_s_${user.id}")

    Column(
        modifier = Modifier.width(62.dp).bouncyClick(pressedScale = 0.93f, onClick = onToggle),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(5.dp),
    ) {
        Box(Modifier.graphicsLayer { scaleX = scale; scaleY = scale }) {
            CloudAvatar(name = displayName, avatarUrl = user.avatarUrl, serverUrl = serverUrl, size = 46.dp, ringColor = if (selected) colors.accent else null)
            if (selected) {
                Box(
                    modifier = Modifier.align(Alignment.BottomEnd).size(18.dp).clip(CircleShape).background(colors.accent)
                        .border(1.5.dp, colors.surfaceElevated, CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(Icons.Rounded.Check, null, tint = Color.White, modifier = Modifier.size(11.dp))
                }
            }
        }
        Text(displayName, style = MaterialTheme.typography.labelSmall, fontSize = 11.sp, color = if (selected) colors.accent else colors.textPrimary, fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}
