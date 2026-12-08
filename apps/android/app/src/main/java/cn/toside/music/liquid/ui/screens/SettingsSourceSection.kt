package cn.toside.music.liquid.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.data.model.MusicSources
import cn.toside.music.liquid.data.model.UserApiScript
import cn.toside.music.liquid.data.model.UserApiStatus
import cn.toside.music.liquid.ui.components.bouncyClick
import cn.toside.music.liquid.ui.components.liquidPress
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.concentricRoundedShape

private val UserApiWarningDark = Color(0xFFFF9F0A)
private val UserApiReadyLight = Color(0xFF167934)
private val UserApiWarningLight = Color(0xFFA85800)
private val UserApiErrorLight = Color(0xFFC62828)
private val QuickImportShape = concentricRoundedShape(SettingsGroupRadius, 10.dp)
private val SummaryBadgeShape = concentricRoundedShape(SettingsGroupRadius, SettingsGroupInset)

internal enum class UserApiEngineState(val label: String) {
    READY("已就绪"),
    INITIALIZING("初始化中"),
    ERROR("异常"),
    INACTIVE("未启用"),
}

internal fun resolveUserApiState(status: UserApiStatus): UserApiEngineState = when {
    status.activeScriptId == null -> UserApiEngineState.INACTIVE
    status.initialized -> UserApiEngineState.READY
    status.errorMessage == null || status.errorMessage == "正在初始化..." -> UserApiEngineState.INITIALIZING
    else -> UserApiEngineState.ERROR
}

@Composable
internal fun userApiStateTint(state: UserApiEngineState): Color {
    val colors = LocalLiquidColors.current
    return when (state) {
        UserApiEngineState.READY -> if (colors.isDark) colors.success else UserApiReadyLight
        UserApiEngineState.INITIALIZING -> if (colors.isDark) UserApiWarningDark else UserApiWarningLight
        UserApiEngineState.ERROR -> if (colors.isDark) colors.destructive else UserApiErrorLight
        UserApiEngineState.INACTIVE -> colors.textSecondary
    }
}

internal fun isScriptActive(script: UserApiScript, status: UserApiStatus, activeScriptId: String?): Boolean =
    if (status.activeScriptId != null) status.activeScriptId == script.id
    else activeScriptId == script.id || script.enabled

@Composable
internal fun SettingsSourceSection(
    availableWidth: Dp,
    scripts: List<UserApiScript>,
    status: UserApiStatus,
    activeScriptId: String?,
    onOpenManager: () -> Unit,
    onImportFile: () -> Unit,
    onImportUrl: () -> Unit,
    onImportText: () -> Unit,
) {
    val colors = LocalLiquidColors.current
    SettingsSectionTitle(title = "自定义音源")
    SettingsGroup {
        Column(Modifier.fillMaxWidth()) {
            SourceSummaryRow(scripts, status, activeScriptId, onOpenManager)
            HorizontalDivider(Modifier.padding(horizontal = SettingsGroupInset), thickness = 0.5.dp, color = colors.separator)
            SourceQuickImportBar(availableWidth, onImportFile, onImportUrl, onImportText)
        }
    }
}

@Composable
private fun SourceSummaryRow(
    scripts: List<UserApiScript>,
    status: UserApiStatus,
    activeScriptId: String?,
    onClick: () -> Unit,
) {
    val colors = LocalLiquidColors.current
    val state = resolveUserApiState(status)
    val tint = userApiStateTint(state)
    val activeScript = remember(scripts, status.activeScriptId, activeScriptId) {
        scripts.firstOrNull { isScriptActive(it, status, activeScriptId) }
    }
    val title = if (state == UserApiEngineState.INACTIVE) {
        "未启用自定义音源"
    } else {
        status.activeScriptName?.takeIf { it.isNotBlank() } ?: activeScript?.name ?: "自定义音源"
    }
    val subtitle = remember(state, status) {
        when (state) {
            UserApiEngineState.READY -> if (status.supportedSources.isNotEmpty()) {
                val names = status.supportedSources.keys.joinToString("/") { MusicSources.displayName(it) }
                "${status.supportedSources.size} 个平台 · $names"
            } else {
                "引擎已就绪 · 点击管理音源"
            }
            UserApiEngineState.INITIALIZING -> status.errorMessage?.takeIf { it.isNotBlank() } ?: "正在加载音源运行环境..."
            UserApiEngineState.ERROR -> status.errorMessage?.takeIf { it.isNotBlank() } ?: "音源初始化异常，点击查看详情"
            UserApiEngineState.INACTIVE -> "点击管理或导入 .js 音源脚本"
        }
    }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .semantics { role = Role.Button }
            .bouncyClick(pressedScale = 0.988f, onClick = onClick)
            .padding(horizontal = SettingsGroupInset, vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        SourceStatusIconBadge(state, tint)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(
                    text = title, style = MaterialTheme.typography.titleMedium, fontSize = 15.sp,
                    color = colors.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                SourceStatusPill(state, tint)
            }
            Text(
                text = subtitle, style = MaterialTheme.typography.bodyMedium, fontSize = 12.sp,
                color = if (state == UserApiEngineState.ERROR) colors.destructive else colors.textSecondary,
                maxLines = 1, overflow = TextOverflow.Ellipsis,
            )
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(2.dp)) {
            if (scripts.isNotEmpty()) {
                Text("${scripts.size} 个", style = MaterialTheme.typography.bodyMedium, fontSize = 13.sp, color = colors.textSecondary)
            }
            Icon(Icons.Rounded.ChevronRight, null, tint = colors.textSecondary, modifier = Modifier.size(20.dp))
        }
    }
}

@Composable
private fun SourceStatusIconBadge(state: UserApiEngineState, tint: Color) {
    val colors = LocalLiquidColors.current
    val bg = if (state == UserApiEngineState.INACTIVE) colors.badgeBg else tint.copy(alpha = 0.14f)
    Box(Modifier.size(34.dp).clip(SummaryBadgeShape).background(bg), contentAlignment = Alignment.Center) {
        if (state == UserApiEngineState.INITIALIZING) {
            CircularProgressIndicator(Modifier.size(16.dp), strokeWidth = 2.dp, color = tint)
        } else {
            val icon = when (state) {
                UserApiEngineState.READY -> Icons.Rounded.CheckCircle
                UserApiEngineState.ERROR -> Icons.Rounded.ErrorOutline
                else -> Icons.Rounded.Code
            }
            Icon(icon, null, tint = tint, modifier = Modifier.size(19.dp))
        }
    }
}

@Composable
private fun SourceStatusPill(state: UserApiEngineState, tint: Color) {
    val colors = LocalLiquidColors.current
    val bg = if (state == UserApiEngineState.INACTIVE) colors.badgeBg else tint.copy(alpha = if (colors.isDark) 0.20f else 0.12f)
    Box(Modifier.clip(CircleShape).background(bg).padding(horizontal = 6.dp, vertical = 1.5.dp)) {
        Text(state.label, style = MaterialTheme.typography.labelSmall, fontSize = 10.5.sp, fontWeight = FontWeight.SemiBold, color = tint)
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun SourceQuickImportBar(
    availableWidth: Dp,
    onImportFile: () -> Unit,
    onImportUrl: () -> Unit,
    onImportText: () -> Unit,
) {
    FlowRow(
        modifier = Modifier.fillMaxWidth().padding(start = SettingsGroupInset, end = SettingsGroupInset, top = 10.dp, bottom = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
        maxItemsInEachRow = if (availableWidth < 290.dp) 1 else 3,
    ) {
        QuickImportChip(Icons.Rounded.FolderOpen, "导入文件", onImportFile, Modifier.weight(1f))
        QuickImportChip(Icons.Rounded.CloudDownload, "在线导入", onImportUrl, Modifier.weight(1f))
        QuickImportChip(Icons.Rounded.ContentPaste, "粘贴脚本", onImportText, Modifier.weight(1f))
    }
}

@Composable
internal fun QuickImportChip(icon: ImageVector, label: String, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val colors = LocalLiquidColors.current
    Box(
        modifier = modifier.height(38.dp).clip(QuickImportShape).background(colors.badgeBg)
            .liquidPress(shape = QuickImportShape, pressedScale = 0.97f, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.Center) {
            Icon(icon, null, tint = colors.accent, modifier = Modifier.size(15.dp))
            Spacer(Modifier.width(5.dp))
            Text(
                text = label, style = MaterialTheme.typography.labelMedium, fontSize = 12.sp,
                fontWeight = FontWeight.Medium, color = colors.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis,
            )
        }
    }
}
