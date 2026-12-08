package cn.toside.music.liquid.ui.screens

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import cn.toside.music.liquid.cloud.CloudAccountUiState
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.components.LiquidGlassSurface
import cn.toside.music.liquid.ui.components.LiquidMotion
import cn.toside.music.liquid.ui.components.bouncyClick
import cn.toside.music.liquid.ui.components.liquidPress
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.concentricRoundedShape

private data class MergeStrategyOption(val key: String, val title: String, val subtitle: String, val icon: ImageVector)

private val MergeOptions = listOf(
    MergeStrategyOption("merge", "智能合并（推荐）", "保留本机与云端的全部歌单和收藏，自动去重融合", Icons.Rounded.AutoAwesome),
    MergeStrategyOption("cloud_wins", "以云端为准", "使用云端最新数据覆盖本机歌单与配置", Icons.Rounded.CloudDownload),
    MergeStrategyOption("local_wins", "以本机为准", "将本机歌单与配置上传并覆盖云端数据", Icons.Rounded.PhoneAndroid),
)

@Composable
fun CloudGlobalSheetsHost(vm: MainViewModel) {
    val account by vm.cloudAccount.collectAsState()
    val accountSheetOpen by vm.cloudAccountSheetOpen.collectAsState()
    val shareTarget by vm.cloudShareTarget.collectAsState()

    if (accountSheetOpen) CloudAccountSheet(vm = vm, onDismiss = vm::closeCloudAccountSheet)
    if (account.mergePromptPending) CloudMergeDialog(account = account, onResolve = vm::cloudResolveMerge)
    shareTarget?.let { CloudShareSheet(vm = vm, target = it, onDismiss = vm::closeCloudShareSheet) }
}

@Composable
fun CloudMergeDialog(account: CloudAccountUiState, onResolve: (String) -> Unit) {
    val colors = LocalLiquidColors.current
    var selected by remember { mutableStateOf("merge") }
    val dialogRadius = 26.dp

    Dialog(onDismissRequest = {}, properties = DialogProperties(dismissOnBackPress = false, dismissOnClickOutside = false)) {
        LiquidGlassSurface(shape = RoundedCornerShape(dialogRadius), dense = true, useBlur = false, modifier = Modifier.fillMaxWidth()) {
            Column(Modifier.fillMaxWidth().padding(20.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Box(Modifier.size(38.dp).clip(CircleShape).background(colors.accentSoft), contentAlignment = Alignment.Center) {
                        Icon(Icons.Rounded.Sync, null, tint = colors.accent, modifier = Modifier.size(20.dp))
                    }
                    Column {
                        Text("选择首次同步方式", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = colors.textPrimary)
                        val countNote = if (account.localMergeCount > 0) "本机已有 ${account.localMergeCount} 项数据" else "本机已有本地音乐数据"
                        Text(countNote, style = MaterialTheme.typography.bodySmall, fontSize = 12.sp, color = colors.textSecondary)
                    }
                }

                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    MergeOptions.forEach { opt ->
                        MergeStrategyCard(opt, selected == opt.key, dialogRadius) { if (!account.busy) selected = opt.key }
                    }
                }

                Spacer(Modifier.height(2.dp))
                Box(
                    modifier = Modifier.fillMaxWidth().height(44.dp).clip(CircleShape)
                        .background(if (account.busy) colors.accent.copy(alpha = 0.65f) else colors.accent)
                        .liquidPress(enabled = !account.busy, shape = CircleShape, pressedScale = 0.97f) { onResolve(selected) },
                    contentAlignment = Alignment.Center,
                ) {
                    if (account.busy) CircularProgressIndicator(Modifier.size(18.dp), color = Color.White, strokeWidth = 2.dp)
                    else Text("确认并开始同步", style = MaterialTheme.typography.labelLarge, fontWeight = FontWeight.Bold, color = Color.White)
                }
            }
        }
    }
}

@Composable
private fun MergeStrategyCard(option: MergeStrategyOption, selected: Boolean, dialogRadius: Dp, onClick: () -> Unit) {
    val colors = LocalLiquidColors.current
    val shape = concentricRoundedShape(dialogRadius, 12.dp)
    val borderColor by animateColorAsState(if (selected) colors.accent else colors.separator, tween(180), label = "m_b_${option.key}")
    val bgColor by animateColorAsState(if (selected) colors.accentSoft else colors.badgeBg, tween(180), label = "m_bg_${option.key}")
    val scale by animateFloatAsState(if (selected) 1.015f else 1f, LiquidMotion.SpringSnappy, label = "m_s_${option.key}")

    Row(
        modifier = Modifier.fillMaxWidth().graphicsLayer { scaleX = scale; scaleY = scale }
            .clip(shape).background(bgColor).border(if (selected) 1.4.dp else 0.6.dp, borderColor, shape)
            .bouncyClick(pressedScale = 0.985f, onClick = onClick).padding(horizontal = 12.dp, vertical = 11.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(option.icon, null, tint = if (selected) colors.accent else colors.textSecondary, modifier = Modifier.size(20.dp))
        Spacer(Modifier.width(10.dp))
        Column(Modifier.weight(1f)) {
            Text(option.title, style = MaterialTheme.typography.bodyMedium, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = colors.textPrimary)
            Text(option.subtitle, style = MaterialTheme.typography.labelSmall, fontSize = 11.5.sp, fontWeight = FontWeight.Normal, color = colors.textSecondary)
        }
        Spacer(Modifier.width(8.dp))
        Box(
            modifier = Modifier.size(20.dp).clip(CircleShape)
                .then(if (selected) Modifier.background(colors.accent) else Modifier.border(1.4.dp, colors.textTertiary, CircleShape)),
            contentAlignment = Alignment.Center,
        ) {
            if (selected) Icon(Icons.Rounded.Check, null, tint = Color.White, modifier = Modifier.size(13.dp))
        }
    }
}
