package cn.toside.music.liquid.ui.screens

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.Logout
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.cloud.CloudAccountUiState
import cn.toside.music.liquid.cloud.CloudSession
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.components.LiquidMotion
import cn.toside.music.liquid.ui.components.SyncModalSheetSystemBars
import cn.toside.music.liquid.ui.components.bouncyClick
import cn.toside.music.liquid.ui.components.liquidPress
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.concentricRoundedShape
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private val AccountSheetRadius = 28.dp
private val AccountCardShape = concentricRoundedShape(AccountSheetRadius, 12.dp)
private val AccountFieldShape = RoundedCornerShape(14.dp)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CloudAccountSheet(vm: MainViewModel, onDismiss: () -> Unit) {
    val colors = LocalLiquidColors.current
    val account by vm.cloudAccount.collectAsState()
    val sessions by vm.cloudSessions.collectAsState()
    val maxHeight = (LocalConfiguration.current.screenHeightDp * 0.86f).dp
    var loginSuccessHold by remember { mutableStateOf(false) }

    LaunchedEffect(account.loggedIn) { if (account.loggedIn) vm.cloudRefreshSessions() }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.surfaceElevated,
        shape = RoundedCornerShape(topStart = AccountSheetRadius, topEnd = AccountSheetRadius),
        dragHandle = { BottomSheetDefaults.DragHandle(color = colors.textTertiary.copy(alpha = 0.45f)) },
        contentWindowInsets = { WindowInsets(0, 0, 0, 0) },
    ) {
        SyncModalSheetSystemBars(darkSheetSurface = colors.isDark)
        Column(Modifier.fillMaxWidth().heightIn(max = maxHeight).navigationBarsPadding().imePadding().padding(horizontal = 18.dp)) {
            val showProfile = account.loggedIn && account.user != null && !loginSuccessHold
            AnimatedContent(
                targetState = showProfile,
                transitionSpec = {
                    (fadeIn(tween(220)) + scaleIn(animationSpec = LiquidMotion.springGentle(), initialScale = 0.96f)) togetherWith fadeOut(tween(150))
                },
                label = "cloud_account_view_transition",
            ) { profileMode ->
                if (profileMode && account.user != null) {
                    CloudProfileContent(account = account, sessions = sessions, vm = vm, onDismiss = onDismiss)
                } else {
                    CloudLoginContent(
                        account = account,
                        loginSuccessHold = loginSuccessHold,
                        onLogin = { serverUrl, username, password, onDone ->
                            vm.cloudLogin(serverUrl, username, password) { ok, err ->
                                if (ok) loginSuccessHold = true
                                onDone(ok, err)
                            }
                        },
                        onSuccessHoldFinished = { loginSuccessHold = false },
                        onDismiss = onDismiss,
                    )
                }
            }
        }
    }
}

@Composable
private fun CloudLoginContent(
    account: CloudAccountUiState,
    loginSuccessHold: Boolean,
    onLogin: (String, String, String, (Boolean, String?) -> Unit) -> Unit,
    onSuccessHoldFinished: () -> Unit,
    onDismiss: () -> Unit,
) {
    val colors = LocalLiquidColors.current
    val scope = rememberCoroutineScope()
    var serverUrl by remember(account.serverUrl) { mutableStateOf(account.serverUrl) }
    var serverExpanded by remember { mutableStateOf(account.serverUrl.isBlank()) }
    var username by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var passwordVisible by remember { mutableStateOf(false) }
    var localError by remember { mutableStateOf<String?>(null) }
    var errorFlash by remember { mutableStateOf(false) }
    val shakeOffset = remember { Animatable(0f) }
    val checkScale = remember { Animatable(0f) }

    LaunchedEffect(loginSuccessHold) {
        if (loginSuccessHold) {
            checkScale.snapTo(0f)
            checkScale.animateTo(1f, LiquidMotion.SpringBouncy)
            delay(420L)
            onSuccessHoldFinished()
        }
    }

    val triggerErrorShake: (String) -> Unit = { msg ->
        localError = msg
        errorFlash = true
        scope.launch {
            listOf(14f, -12f, 8f, -4f, 0f).forEach { shakeOffset.animateTo(it, tween(42)) }
            delay(900L)
            errorFlash = false
        }
    }

    val submit: () -> Unit = {
        val url = serverUrl.trim()
        val user = username.trim()
        when {
            url.isEmpty() -> { serverExpanded = true; triggerErrorShake("请填写服务器地址") }
            user.isEmpty() || password.isEmpty() -> triggerErrorShake("请输入账号和密码")
            else -> {
                localError = null
                onLogin(url, user, password) { ok, err ->
                    if (!ok) triggerErrorShake(err.orEmpty().ifBlank { "登录失败，请检查账号或服务器地址" })
                }
            }
        }
    }

    val formBorder by animateColorAsState(if (errorFlash) colors.destructive else colors.separator, tween(180), label = "login_err_border")

    Column(
        modifier = Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(bottom = 24.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(38.dp).clip(CircleShape).background(colors.accentSoft), contentAlignment = Alignment.Center) {
                Icon(Icons.Rounded.CloudQueue, null, tint = colors.accent, modifier = Modifier.size(20.dp))
            }
            Spacer(Modifier.width(10.dp))
            Text("登录 Irisonic 云端", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold, color = colors.textPrimary, modifier = Modifier.weight(1f))
            Box(Modifier.size(32.dp).clip(CircleShape).background(colors.badgeBg).liquidPress(onClick = onDismiss), contentAlignment = Alignment.Center) {
                Icon(Icons.Rounded.Close, "关闭", tint = colors.textSecondary, modifier = Modifier.size(17.dp))
            }
        }

        if (loginSuccessHold) {
            Column(Modifier.fillMaxWidth().padding(vertical = 36.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Box(
                    modifier = Modifier.size(64.dp).graphicsLayer { scaleX = checkScale.value; scaleY = checkScale.value }
                        .clip(CircleShape).background(colors.success),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(Icons.Rounded.Check, null, tint = Color.White, modifier = Modifier.size(34.dp))
                }
                Text("登录成功", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = colors.textPrimary)
            }
            return
        }

        Row(
            modifier = Modifier.fillMaxWidth().clip(AccountCardShape).background(colors.badgeBg).padding(horizontal = 12.dp, vertical = 9.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Icon(Icons.Rounded.Info, null, tint = colors.accent, modifier = Modifier.size(16.dp))
            Text("账号由管理员在网页后台创建并分配分组", style = MaterialTheme.typography.bodySmall, fontSize = 12.sp, color = colors.textSecondary)
        }

        Column(
            modifier = Modifier.fillMaxWidth().graphicsLayer { translationX = shakeOffset.value }.clip(AccountCardShape)
                .background(if (colors.isDark) colors.surface else colors.groupedBackground)
                .border(if (errorFlash) 1.5.dp else 0.6.dp, formBorder, AccountCardShape).padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).bouncyClick { serverExpanded = !serverExpanded }.padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Rounded.Dns, null, tint = colors.textSecondary, modifier = Modifier.size(16.dp))
                Spacer(Modifier.width(6.dp))
                Text(if (serverExpanded) "服务器地址" else "服务器：${serverUrl.ifBlank { "点击填写" }}", style = MaterialTheme.typography.labelMedium, color = colors.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                Icon(if (serverExpanded) Icons.Rounded.ExpandLess else Icons.Rounded.ExpandMore, null, tint = colors.textTertiary, modifier = Modifier.size(18.dp))
            }
            AnimatedVisibility(visible = serverExpanded, enter = expandVertically() + fadeIn(), exit = shrinkVertically() + fadeOut()) {
                OutlinedTextField(
                    value = serverUrl, onValueChange = { serverUrl = it }, label = { Text("服务器地址") },
                    placeholder = { Text("https://music.example.com") }, singleLine = true, shape = AccountFieldShape,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri, imeAction = ImeAction.Next),
                    modifier = Modifier.fillMaxWidth(),
                )
            }
            OutlinedTextField(
                value = username, onValueChange = { username = it; localError = null }, label = { Text("用户名") },
                singleLine = true, shape = AccountFieldShape, keyboardOptions = KeyboardOptions(imeAction = ImeAction.Next),
                modifier = Modifier.fillMaxWidth(),
            )
            OutlinedTextField(
                value = password, onValueChange = { password = it; localError = null }, label = { Text("密码") },
                singleLine = true, shape = AccountFieldShape,
                visualTransformation = if (passwordVisible) VisualTransformation.None else PasswordVisualTransformation(),
                trailingIcon = {
                    IconButton(onClick = { passwordVisible = !passwordVisible }) {
                        Icon(if (passwordVisible) Icons.Rounded.VisibilityOff else Icons.Rounded.Visibility, null, modifier = Modifier.size(19.dp))
                    }
                },
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password, imeAction = ImeAction.Done),
                keyboardActions = KeyboardActions(onDone = { submit() }),
                modifier = Modifier.fillMaxWidth(),
            )
            val errText = localError ?: account.error.orEmpty().takeIf { it.isNotBlank() }
            if (!errText.isNullOrBlank()) Text(errText, style = MaterialTheme.typography.bodySmall, fontSize = 12.sp, color = colors.destructive)
        }

        Box(
            modifier = Modifier.fillMaxWidth().height(46.dp).clip(CircleShape)
                .background(if (account.busy) colors.accent.copy(alpha = 0.65f) else colors.accent)
                .liquidPress(enabled = !account.busy, shape = CircleShape, pressedScale = 0.97f, onClick = submit),
            contentAlignment = Alignment.Center,
        ) {
            if (account.busy) CircularProgressIndicator(Modifier.size(19.dp), color = Color.White, strokeWidth = 2.dp)
            else Text("登录", style = MaterialTheme.typography.titleMedium, fontSize = 15.sp, fontWeight = FontWeight.Bold, color = Color.White)
        }
    }
}

@Composable
private fun CloudProfileContent(
    account: CloudAccountUiState,
    sessions: List<CloudSession>,
    vm: MainViewModel,
    onDismiss: () -> Unit,
) {
    val colors = LocalLiquidColors.current
    val user = account.user ?: return
    val displayName = user.nickname.ifBlank { user.username }
    var selectedTab by remember { mutableIntStateOf(0) }
    val avatarPicker = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        if (uri != null) vm.cloudUploadAvatar(uri)
    }

    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(bottom = 26.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.bouncyClick { avatarPicker.launch("image/*") }) {
                CloudAvatar(name = displayName, avatarUrl = user.avatarUrl, serverUrl = account.serverUrl, size = 64.dp)
                Box(
                    modifier = Modifier.align(Alignment.BottomEnd).size(22.dp).clip(CircleShape).background(colors.accent)
                        .border(1.5.dp, colors.surfaceElevated, CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(Icons.Rounded.PhotoCamera, "更换头像", tint = Color.White, modifier = Modifier.size(12.dp))
                }
            }
            Spacer(Modifier.width(14.dp))
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(displayName, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold, color = colors.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text("@${user.username}", style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
                    Box(Modifier.size(6.dp).clip(CircleShape).background(if (account.wsConnected) colors.success else colors.textTertiary))
                    Text(if (account.wsConnected) "实时在线" else "离线", style = MaterialTheme.typography.labelSmall, color = if (account.wsConnected) colors.success else colors.textTertiary)
                }
            }
            Box(Modifier.size(32.dp).clip(CircleShape).background(colors.badgeBg).liquidPress(onClick = onDismiss), contentAlignment = Alignment.Center) {
                Icon(Icons.Rounded.Close, "关闭", tint = colors.textSecondary, modifier = Modifier.size(17.dp))
            }
        }

        CloudSegmentedTabs(tabs = listOf("个人资料", "设备会话"), selectedIndex = selectedTab, onSelect = { selectedTab = it })

        if (selectedTab == 0) CloudProfileTab(account = account, initialNickname = user.nickname, vm = vm)
        else CloudDevicesTab(sessions = sessions, onRefresh = vm::cloudRefreshSessions, onRevoke = vm::cloudRevokeSession)
    }
}

@Composable
private fun CloudProfileTab(account: CloudAccountUiState, initialNickname: String, vm: MainViewModel) {
    val colors = LocalLiquidColors.current
    var nickname by remember(initialNickname) { mutableStateOf(initialNickname) }
    var pwdExpanded by remember { mutableStateOf(false) }
    var oldPwd by remember { mutableStateOf("") }
    var newPwd by remember { mutableStateOf("") }
    var revokeOthers by remember { mutableStateOf(true) }
    var pwdMessage by remember { mutableStateOf<Pair<Boolean, String>?>(null) }
    val syncing = account.syncStatus == "syncing"
    val spin by rememberInfiniteTransition(label = "profile_sync_spin").animateFloat(
        initialValue = 0f, targetValue = 360f,
        animationSpec = infiniteRepeatable(tween(950, easing = LinearEasing), RepeatMode.Restart),
        label = "profile_sync_deg",
    )

    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedTextField(nickname, { nickname = it }, label = { Text("显示昵称") }, singleLine = true, shape = AccountFieldShape, modifier = Modifier.weight(1f))
            val canSave = nickname.trim().isNotEmpty() && nickname.trim() != initialNickname.trim()
            Box(
                modifier = Modifier.height(48.dp).clip(AccountFieldShape).background(if (canSave) colors.accent else colors.badgeBg)
                    .liquidPress(enabled = canSave, shape = AccountFieldShape) { vm.cloudUpdateNickname(nickname.trim()) }
                    .padding(horizontal = 16.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text("保存", style = MaterialTheme.typography.labelLarge, color = if (canSave) Color.White else colors.textTertiary, fontWeight = FontWeight.SemiBold)
            }
        }

        Row(
            modifier = Modifier.fillMaxWidth().clip(AccountCardShape).background(colors.badgeBg).padding(horizontal = 14.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(Icons.Rounded.Sync, null, tint = colors.accent, modifier = Modifier.size(20.dp).rotate(if (syncing) spin else 0f))
            Spacer(Modifier.width(10.dp))
            Column(Modifier.weight(1f)) {
                Text(if (syncing) "正在同步云端数据…" else "云端同步就绪", style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = colors.textPrimary)
                val ts = formatCloudTimestamp(account.lastSyncedAt)
                Text(if (ts.isNotEmpty()) "上次同步：$ts" else "点击立即与云端同步", style = MaterialTheme.typography.labelSmall, color = colors.textSecondary)
            }
            Box(
                modifier = Modifier.clip(CircleShape).background(colors.accentSoft)
                    .liquidPress(enabled = !syncing, shape = CircleShape, onClick = vm::cloudSyncNow).padding(horizontal = 12.dp, vertical = 6.dp),
            ) {
                Text("立即同步", style = MaterialTheme.typography.labelMedium, color = colors.accent, fontWeight = FontWeight.SemiBold)
            }
        }

        Column(Modifier.fillMaxWidth().clip(AccountCardShape).background(colors.badgeBg).padding(horizontal = 14.dp, vertical = 10.dp)) {
            Row(Modifier.fillMaxWidth().bouncyClick { pwdExpanded = !pwdExpanded }.padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Rounded.Lock, null, tint = colors.textSecondary, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(8.dp))
                Text("修改密码", style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = colors.textPrimary, modifier = Modifier.weight(1f))
                Icon(if (pwdExpanded) Icons.Rounded.ExpandLess else Icons.Rounded.ExpandMore, null, tint = colors.textTertiary, modifier = Modifier.size(19.dp))
            }
            AnimatedVisibility(visible = pwdExpanded) {
                Column(Modifier.padding(top = 10.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(oldPwd, { oldPwd = it }, label = { Text("原密码") }, singleLine = true, shape = AccountFieldShape, visualTransformation = PasswordVisualTransformation(), modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(newPwd, { newPwd = it }, label = { Text("新密码") }, singleLine = true, shape = AccountFieldShape, visualTransformation = PasswordVisualTransformation(), modifier = Modifier.fillMaxWidth())
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        Text("踢下其他设备", style = MaterialTheme.typography.bodySmall, color = colors.textPrimary, modifier = Modifier.weight(1f))
                        Switch(checked = revokeOthers, onCheckedChange = { revokeOthers = it }, colors = SwitchDefaults.colors(checkedThumbColor = Color.White, checkedTrackColor = colors.accent))
                    }
                    pwdMessage?.let { (ok, msg) -> Text(msg, style = MaterialTheme.typography.bodySmall, color = if (ok) colors.success else colors.destructive) }
                    val valid = oldPwd.isNotBlank() && newPwd.length >= 6
                    Box(
                        modifier = Modifier.fillMaxWidth().height(40.dp).clip(CircleShape)
                            .background(if (valid) colors.accent else colors.textTertiary.copy(alpha = 0.25f))
                            .liquidPress(enabled = valid, shape = CircleShape) {
                                vm.cloudChangePassword(oldPwd, newPwd, revokeOthers) { ok, msg ->
                                    pwdMessage = ok to msg.orEmpty().ifBlank { if (ok) "密码已修改" else "修改失败" }
                                    if (ok) { oldPwd = ""; newPwd = "" }
                                }
                            },
                        contentAlignment = Alignment.Center,
                    ) {
                        Text("确认修改", style = MaterialTheme.typography.labelLarge, color = Color.White, fontWeight = FontWeight.SemiBold)
                    }
                }
            }
        }

        Row(
            modifier = Modifier.fillMaxWidth().height(44.dp).clip(CircleShape).background(colors.destructive.copy(alpha = 0.12f))
                .liquidPress(shape = CircleShape, pressedScale = 0.97f, onClick = vm::cloudLogout),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.Center,
        ) {
            Icon(Icons.AutoMirrored.Rounded.Logout, null, tint = colors.destructive, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(6.dp))
            Text("退出登录", style = MaterialTheme.typography.labelLarge, color = colors.destructive, fontWeight = FontWeight.Bold)
        }
    }
}

@Composable
private fun CloudDevicesTab(sessions: List<CloudSession>, onRefresh: () -> Unit, onRevoke: (String) -> Unit) {
    val colors = LocalLiquidColors.current
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text("活跃设备 (${sessions.size})", style = MaterialTheme.typography.labelMedium, color = colors.textSecondary, modifier = Modifier.weight(1f))
            IconButton(onClick = onRefresh, modifier = Modifier.size(32.dp)) {
                Icon(Icons.Rounded.Refresh, "刷新设备", tint = colors.textSecondary, modifier = Modifier.size(18.dp))
            }
        }
        if (sessions.isEmpty()) {
            Text("暂无在线设备记录", style = MaterialTheme.typography.bodySmall, color = colors.textSecondary, modifier = Modifier.padding(vertical = 16.dp))
        } else {
            sessions.forEach { session ->
                Row(
                    modifier = Modifier.fillMaxWidth().clip(AccountCardShape).background(colors.badgeBg).padding(horizontal = 12.dp, vertical = 11.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Box(Modifier.size(36.dp).clip(CircleShape).background(colors.surfaceElevated), contentAlignment = Alignment.Center) {
                        Icon(cloudPlatformIcon(session.platform), null, tint = if (session.isCurrent) colors.accent else colors.textSecondary, modifier = Modifier.size(19.dp))
                    }
                    Column(Modifier.weight(1f)) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            Text(session.deviceName.ifBlank { cloudPlatformLabel(session.platform) }, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = colors.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
                            if (session.isCurrent) {
                                Box(Modifier.clip(CircleShape).background(colors.accentSoft).padding(horizontal = 6.dp, vertical = 1.dp)) {
                                    Text("当前设备", fontSize = 10.sp, fontWeight = FontWeight.Bold, color = colors.accent)
                                }
                            }
                        }
                        val activeStr = formatCloudTimestamp(session.lastActiveAt).ifEmpty { "活跃" }
                        Text("${cloudPlatformLabel(session.platform)} · $activeStr", style = MaterialTheme.typography.labelSmall, color = colors.textSecondary)
                    }
                    if (!session.isCurrent) {
                        Box(
                            modifier = Modifier.clip(CircleShape).background(colors.destructive.copy(alpha = 0.12f))
                                .liquidPress(shape = CircleShape, pressedScale = 0.95f) { onRevoke(session.id) }
                                .padding(horizontal = 10.dp, vertical = 5.dp),
                        ) {
                            Text("踢下线", style = MaterialTheme.typography.labelSmall, color = colors.destructive, fontWeight = FontWeight.SemiBold)
                        }
                    }
                }
            }
        }
    }
}
