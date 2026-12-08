package cn.toside.music.liquid.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.DeleteOutline
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.data.model.AppLogEntry
import cn.toside.music.liquid.engine.AppLogger
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

@Composable
internal fun SettingsLogDialog(vm: MainViewModel, appLogs: List<AppLogEntry>, onDismiss: () -> Unit) {
    val colors = LocalLiquidColors.current
    val clipboard = LocalClipboardManager.current
    val timeFormatter = remember { SimpleDateFormat("HH:mm:ss", Locale.getDefault()) }
    AlertDialog(
        onDismissRequest = { onDismiss() },
        containerColor = colors.surfaceElevated,
        shape = RoundedCornerShape(SettingsDialogRadius),
        title = {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Text(
                    text = "运行日志 (${appLogs.size})",
                    style = MaterialTheme.typography.titleLarge,
                    color = colors.textPrimary,
                )
                Row {
                    IconButton(
                        onClick = {
                            val text = appLogs.joinToString("\n") { entry ->
                                "[${timeFormatter.format(Date(entry.timestamp))}] [${entry.level}/${entry.tag}] ${entry.message}"
                            }
                            clipboard.setText(AnnotatedString(text))
                            vm.showToast("已复制 ${appLogs.size} 条日志到剪贴板")
                        },
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.ContentCopy,
                            contentDescription = "复制日志",
                            tint = colors.accent,
                        )
                    }
                    IconButton(
                        onClick = {
                            AppLogger.clear()
                            vm.showToast("已清空运行日志")
                        },
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.DeleteOutline,
                            contentDescription = "清空日志",
                            tint = colors.textSecondary,
                        )
                    }
                }
            }
        },
        text = {
            if (appLogs.isEmpty()) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(140.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = "暂无运行日志",
                        style = MaterialTheme.typography.bodyMedium,
                        color = colors.textTertiary,
                    )
                }
            } else {
                LazyColumn(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(max = 360.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    items(appLogs.asReversed()) { entry ->
                        LogEntryItem(entry = entry, formatter = timeFormatter)
                    }
                }
            }
        },
        confirmButton = {
            TextButton(
                onClick = {
                    val text = appLogs.joinToString("\n") { entry ->
                        "[${timeFormatter.format(Date(entry.timestamp))}] [${entry.level}/${entry.tag}] ${entry.message}"
                    }
                    clipboard.setText(AnnotatedString(text))
                    vm.showToast("已复制运行日志到剪贴板")
                },
            ) {
                Text("一键复制", color = colors.accent, fontWeight = FontWeight.Bold)
            }
        },
        dismissButton = {
            TextButton(onClick = { onDismiss() }) {
                Text("关闭", color = colors.textSecondary)
            }
        },
    )
}

@Composable
private fun LogEntryItem(
    entry: AppLogEntry,
    formatter: SimpleDateFormat,
) {
    val colors = LocalLiquidColors.current
    val levelColor = when (entry.level) {
        "ERROR" -> colors.destructive
        "WARN" -> Color(0xFFFF9F0A)
        else -> colors.accent
    }
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(SettingsDialogContentShape)
            .background(colors.badgeBg)
            .padding(horizontal = 10.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(3.dp),
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Text(
                text = entry.level,
                style = MaterialTheme.typography.labelSmall,
                color = levelColor,
            )
            Text(
                text = entry.tag,
                style = MaterialTheme.typography.labelSmall,
                color = colors.textPrimary,
            )
            Text(
                text = formatter.format(Date(entry.timestamp)),
                style = MaterialTheme.typography.labelSmall,
                color = colors.textTertiary,
            )
        }
        Text(
            text = entry.message,
            fontFamily = FontFamily.Monospace,
            fontSize = 11.5.sp,
            lineHeight = 16.sp,
            color = colors.textSecondary,
        )
    }
}
