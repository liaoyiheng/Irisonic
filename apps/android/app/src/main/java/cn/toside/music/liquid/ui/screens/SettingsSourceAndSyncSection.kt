package cn.toside.music.liquid.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Block
import androidx.compose.material.icons.rounded.CloudDone
import androidx.compose.material.icons.rounded.CloudOff
import androidx.compose.material.icons.rounded.FileDownload
import androidx.compose.material.icons.rounded.FileUpload
import androidx.compose.material.icons.rounded.Sync
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.data.model.AppSettings
import cn.toside.music.liquid.data.model.SyncState
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.components.bouncyClick
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.concentricRoundedShape
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

@Composable
internal fun SettingsSyncSection(
    vm: MainViewModel,
    settings: AppSettings,
    syncState: SyncState,
    onConfigure: () -> Unit,
) {
    val colors = LocalLiquidColors.current
    val buttonShape = concentricRoundedShape(SettingsGroupRadius, SettingsGroupInset)
    SettingsSectionTitle(title = "数据同步")
    SettingsGroup {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(SettingsGroupInset),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            SyncStatusHeader(syncState = syncState, savedServerUrl = settings.syncServerUrl)

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .height(42.dp)
                        .clip(buttonShape)
                        .background(colors.accent)
                        .bouncyClick { onConfigure() },
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = "配置并连接",
                        style = MaterialTheme.typography.labelMedium,
                        fontSize = 13.5.sp,
                        color = Color.White,
                    )
                }

                val canDisconnect = syncState.connected || syncState.connecting || settings.syncEnabled
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .height(42.dp)
                        .clip(buttonShape)
                        .background(if (canDisconnect) colors.badgeBg else colors.badgeBg.copy(alpha = 0.45f))
                        .border(0.6.dp, colors.separator, buttonShape)
                        .bouncyClick(enabled = canDisconnect) { vm.disconnectSync() },
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = "断开连接",
                        style = MaterialTheme.typography.labelMedium,
                        fontSize = 13.5.sp,
                        color = if (canDisconnect) colors.destructive else colors.textTertiary,
                    )
                }
            }
        }
    }
}

@Composable
internal fun SettingsBackupSection(
    dislikeRulesCount: Int,
    onExport: () -> Unit,
    onImport: () -> Unit,
    onEditDislikeRules: () -> Unit,
) {
    val colors = LocalLiquidColors.current
    SettingsSectionTitle(title = "备份与恢复")
    SettingsGroup {
        Column(modifier = Modifier.fillMaxWidth()) {
            SettingsActionRow(
                icon = Icons.Rounded.FileUpload,
                iconTint = Color(0xFF0A84FF),
                title = "导出歌单备份",
                subtitle = "保存全部歌单、收藏与不喜欢规则 (.lxmc)",
                onClick = onExport,
            )
            HorizontalDivider(
                color = colors.separator,
                thickness = 0.6.dp,
                modifier = Modifier.padding(horizontal = 16.dp),
            )
            SettingsActionRow(
                icon = Icons.Rounded.FileDownload,
                iconTint = Color(0xFF30D158),
                title = "导入歌单备份",
                subtitle = "从本地 .lxmc 或 JSON 备份文件恢复歌单",
                onClick = onImport,
            )
            HorizontalDivider(
                color = colors.separator,
                thickness = 0.6.dp,
                modifier = Modifier.padding(horizontal = 16.dp),
            )
            SettingsActionRow(
                icon = Icons.Rounded.Block,
                iconTint = colors.destructive,
                title = "不喜欢列表规则",
                subtitle = "已配置 ${dislikeRulesCount} 条过滤规则，每行一条",
                onClick = onEditDislikeRules,
            )
        }
    }
}

@Composable
private fun SyncStatusHeader(
    syncState: SyncState,
    savedServerUrl: String,
) {
    val colors = LocalLiquidColors.current
    val timeFormatter = remember { SimpleDateFormat("HH:mm:ss", Locale.getDefault()) }
    val tint = when {
        syncState.connected -> colors.success
        syncState.connecting -> Color(0xFFFF9F0A)
        else -> colors.textTertiary
    }
    val icon = when {
        syncState.connected -> Icons.Rounded.CloudDone
        syncState.connecting -> Icons.Rounded.Sync
        else -> Icons.Rounded.CloudOff
    }

    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        SettingsIconBadge(icon = icon, tint = tint)
        Column(modifier = Modifier.weight(1f)) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text(
                    text = "LX Sync Server",
                    style = MaterialTheme.typography.titleMedium,
                    color = colors.textPrimary,
                )
                Box(
                    modifier = Modifier
                        .clip(concentricRoundedShape(SettingsGroupRadius, SettingsGroupInset))
                        .background(tint.copy(alpha = 0.16f))
                        .padding(horizontal = 7.dp, vertical = 2.dp),
                ) {
                    Text(
                        text = when {
                            syncState.connected -> "已连接"
                            syncState.connecting -> "连接中"
                            else -> "未连接"
                        },
                        style = MaterialTheme.typography.labelSmall,
                        color = tint,
                    )
                }
            }
            Spacer(Modifier.height(2.dp))
            Text(
                text = syncState.statusText,
                style = MaterialTheme.typography.bodyMedium,
                fontSize = 12.5.sp,
                color = colors.textSecondary,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            if (savedServerUrl.isNotBlank() || syncState.lastSyncedAt > 0L) {
                val extra = buildList {
                    if (savedServerUrl.isNotBlank()) add(savedServerUrl)
                    if (syncState.lastSyncedAt > 0L) {
                        add("最近同步 ${timeFormatter.format(Date(syncState.lastSyncedAt))}")
                    }
                }.joinToString(" · ")
                Text(
                    text = extra,
                    style = MaterialTheme.typography.labelMedium,
                    fontSize = 11.sp,
                    color = colors.textTertiary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

@Composable
internal fun SettingsSyncDialog(vm: MainViewModel, settings: AppSettings, onDismiss: () -> Unit) {
    val colors = LocalLiquidColors.current
    var serverUrl by remember(settings.syncServerUrl) { mutableStateOf(settings.syncServerUrl) }
    var authCode by remember(settings.syncAuthCode) { mutableStateOf(settings.syncAuthCode) }
    AlertDialog(
        onDismissRequest = { onDismiss() },
        containerColor = colors.surfaceElevated,
        shape = RoundedCornerShape(SettingsDialogRadius),
        title = {
            Text(
                text = "配置 LX Sync Server",
                style = MaterialTheme.typography.titleLarge,
                color = colors.textPrimary,
            )
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    text = "连接桌面端或自托管的洛雪同步服务端（LX Sync v4）。",
                    style = MaterialTheme.typography.bodyMedium,
                    color = colors.textSecondary,
                )
                OutlinedTextField(
                    value = serverUrl,
                    onValueChange = { serverUrl = it },
                    label = { Text("服务器地址") },
                    placeholder = { Text("http://192.168.1.100:9527") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                    shape = SettingsDialogContentShape,
                )
                OutlinedTextField(
                    value = authCode,
                    onValueChange = { authCode = it },
                    label = { Text("认证码（首次连接必填）") },
                    placeholder = { Text("请输入同步认证码") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                    shape = SettingsDialogContentShape,
                )
            }
        },
        confirmButton = {
            TextButton(
                onClick = {
                    val cleanUrl = serverUrl.trim()
                    if (cleanUrl.isNotEmpty()) {
                        vm.connectSync(cleanUrl, authCode.trim())
                        onDismiss()
                    } else {
                        vm.showToast("请填写同步服务器地址")
                    }
                },
            ) {
                Text("连接", color = colors.accent, fontWeight = FontWeight.Bold)
            }
        },
        dismissButton = {
            TextButton(onClick = { onDismiss() }) {
                Text("取消", color = colors.textSecondary)
            }
        },
    )
}

@Composable
internal fun SettingsDislikeDialog(vm: MainViewModel, dislikeRules: List<String>, onDismiss: () -> Unit) {
    val colors = LocalLiquidColors.current
    var rulesText by remember(dislikeRules) {
        mutableStateOf(dislikeRules.joinToString("\n"))
    }
    AlertDialog(
        onDismissRequest = { onDismiss() },
        containerColor = colors.surfaceElevated,
        shape = RoundedCornerShape(SettingsDialogRadius),
        title = {
            Text(
                text = "不喜欢列表规则",
                style = MaterialTheme.typography.titleLarge,
                color = colors.textPrimary,
            )
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    text = "每行一条过滤规则，支持歌名、歌手或「歌名@歌手」格式，匹配的曲目将自动跳过或屏蔽。",
                    style = MaterialTheme.typography.bodyMedium,
                    color = colors.textSecondary,
                )
                OutlinedTextField(
                    value = rulesText,
                    onValueChange = { rulesText = it },
                    label = { Text("规则列表") },
                    placeholder = { Text("例如：\n某首不想听的歌\n歌名@歌手") },
                    minLines = 6,
                    maxLines = 12,
                    modifier = Modifier.fillMaxWidth(),
                    shape = SettingsDialogContentShape,
                )
            }
        },
        confirmButton = {
            TextButton(
                onClick = {
                    vm.saveDislikeRules(rulesText)
                    onDismiss()
                },
            ) {
                Text("保存规则", color = colors.accent, fontWeight = FontWeight.Bold)
            }
        },
        dismissButton = {
            TextButton(onClick = { onDismiss() }) {
                Text("取消", color = colors.textSecondary)
            }
        },
    )
}
