package cn.toside.music.liquid.ui.screens

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import cn.toside.music.liquid.data.model.UserApiScript
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.theme.LocalLiquidColors

@Composable
internal fun SettingsSourceUrlDialog(vm: MainViewModel, onDismiss: () -> Unit) {
    val colors = LocalLiquidColors.current
    var urlInput by remember { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = { onDismiss() },
        containerColor = colors.surfaceElevated,
        shape = RoundedCornerShape(SettingsDialogRadius),
        title = {
            Text(
                text = "在线导入自定义音源",
                style = MaterialTheme.typography.titleLarge,
                color = colors.textPrimary,
            )
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    text = "输入洛雪自定义音源脚本 (.js) 的直链 URL，导入后将自动启用。",
                    style = MaterialTheme.typography.bodyMedium,
                    color = colors.textSecondary,
                )
                OutlinedTextField(
                    value = urlInput,
                    onValueChange = { urlInput = it },
                    label = { Text("脚本 URL") },
                    placeholder = { Text("https://example.com/lx-source.js") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                    shape = SettingsDialogContentShape,
                )
            }
        },
        confirmButton = {
            TextButton(
                onClick = {
                    val trimmed = urlInput.trim()
                    if (trimmed.isNotEmpty()) {
                        vm.importUserApiFromUrl(trimmed)
                        onDismiss()
                    } else {
                        vm.showToast("请输入有效的脚本 URL")
                    }
                },
            ) {
                Text("导入并启用", color = colors.accent, fontWeight = FontWeight.Bold)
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
internal fun SettingsSourceTextDialog(vm: MainViewModel, onDismiss: () -> Unit) {
    val colors = LocalLiquidColors.current
    var scriptName by remember { mutableStateOf("") }
    var scriptCode by remember { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = { onDismiss() },
        containerColor = colors.surfaceElevated,
        shape = RoundedCornerShape(SettingsDialogRadius),
        title = {
            Text(
                text = "粘贴音源脚本代码",
                style = MaterialTheme.typography.titleLarge,
                color = colors.textPrimary,
            )
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlinedTextField(
                    value = scriptName,
                    onValueChange = { scriptName = it },
                    label = { Text("脚本名称（可选）") },
                    placeholder = { Text("例如：我的自定义音源") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                    shape = SettingsDialogContentShape,
                )
                OutlinedTextField(
                    value = scriptCode,
                    onValueChange = { scriptCode = it },
                    label = { Text("JavaScript 脚本内容") },
                    placeholder = { Text("// @name ...\nconst { EVENT_NAMES, on, send } = globalThis.lx") },
                    minLines = 6,
                    maxLines = 10,
                    modifier = Modifier.fillMaxWidth(),
                    shape = SettingsDialogContentShape,
                )
            }
        },
        confirmButton = {
            TextButton(
                onClick = {
                    if (scriptCode.isNotBlank()) {
                        vm.importUserApiFromText(
                            rawScript = scriptCode,
                            fallbackName = scriptName.trim().ifBlank { "自定义音源" },
                        )
                        onDismiss()
                    } else {
                        vm.showToast("请先粘贴脚本代码")
                    }
                },
            ) {
                Text("导入并启用", color = colors.accent, fontWeight = FontWeight.Bold)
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
internal fun SettingsDeleteSourceDialog(vm: MainViewModel, target: UserApiScript, onDismiss: () -> Unit) {
    val colors = LocalLiquidColors.current
    AlertDialog(
        onDismissRequest = { onDismiss() },
        containerColor = colors.surfaceElevated,
        shape = RoundedCornerShape(SettingsDialogRadius),
        title = {
            Text(
                text = "删除自定义音源",
                style = MaterialTheme.typography.titleLarge,
                color = colors.textPrimary,
            )
        },
        text = {
            Text(
                text = "确认删除音源脚本「${target.name}」吗？此操作不可撤销。",
                style = MaterialTheme.typography.bodyMedium,
                color = colors.textSecondary,
            )
        },
        confirmButton = {
            TextButton(
                onClick = {
                    vm.deleteUserApi(target.id)
                    onDismiss()
                },
            ) {
                Text("删除", color = colors.destructive, fontWeight = FontWeight.Bold)
            }
        },
        dismissButton = {
            TextButton(onClick = { onDismiss() }) {
                Text("取消", color = colors.textSecondary)
            }
        },
    )
}
