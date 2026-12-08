package cn.toside.music.liquid.ui.screens

import android.content.ActivityNotFoundException
import android.content.Context
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.SystemUpdate
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.update.AndroidUpdate
import cn.toside.music.liquid.update.AndroidUpdateCheck
import cn.toside.music.liquid.update.AndroidUpdateClient
import cn.toside.music.liquid.update.AndroidUpdateException
import cn.toside.music.liquid.update.androidUpdatePermissionIntent
import cn.toside.music.liquid.update.canInstallAndroidUpdate
import cn.toside.music.liquid.update.launchAndroidUpdateInstaller
import cn.toside.music.liquid.update.verifiedAndroidUpdateApk
import java.io.IOException
import kotlinx.coroutines.launch

private enum class UpdateOperation { CHECKING, DOWNLOADING }

@Composable
internal fun SettingsAndroidUpdateRow() {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var operation by remember { mutableStateOf<UpdateOperation?>(null) }
    var available by remember { mutableStateOf<AndroidUpdate?>(null) }
    var message by remember { mutableStateOf<String?>(null) }
    var awaitingPermission by rememberSaveable { mutableStateOf(false) }

    val install = { message = installVerifiedUpdate(context) }
    SettingsUpdatePermission(
        awaitingPermission = awaitingPermission,
        onDismiss = { awaitingPermission = false },
        onGranted = install,
        onError = { message = it },
    )

    SettingsActionRow(
        icon = Icons.Rounded.SystemUpdate,
        iconTint = LocalLiquidColors.current.accent,
        title = "检查更新",
        subtitle = when (operation) {
            UpdateOperation.CHECKING -> "正在检查…"
            UpdateOperation.DOWNLOADING -> "正在下载并校验安装包…"
            null -> "从 Irisonic 官方服务检查新版本"
        },
        onClick = {
            if (operation == null && !awaitingPermission) {
                operation = UpdateOperation.CHECKING
                scope.launch {
                    try {
                        when (val result = AndroidUpdateClient.check(context.applicationContext)) {
                            AndroidUpdateCheck.UpToDate -> message = "当前已是最新版本。"
                            AndroidUpdateCheck.Unpublished -> message = "官方服务暂未发布 Android 更新。"
                            AndroidUpdateCheck.UnsupportedAbi -> message = "新版本暂无适用于此设备架构的安装包。"
                            is AndroidUpdateCheck.Available -> available = result.update
                        }
                    } catch (error: IOException) {
                        message = error.updateMessage("检查更新失败，请稍后重试。")
                    } finally {
                        operation = null
                    }
                }
            }
        },
    )

    available?.let { update ->
        UpdateConfirmationDialog(update, onDismiss = { available = null }) {
            if (operation != null) return@UpdateConfirmationDialog
            available = null
            operation = UpdateOperation.DOWNLOADING
            scope.launch {
                try {
                    AndroidUpdateClient.download(context.applicationContext, update)
                    if (canInstallAndroidUpdate(context)) install()
                    else awaitingPermission = true
                } catch (error: IOException) {
                    message = error.updateMessage("下载失败，请检查网络和可用存储空间后重试。")
                } finally {
                    operation = null
                }
            }
        }
    }
    message?.let { text ->
        AlertDialog(
            onDismissRequest = { message = null },
            title = { Text("应用更新") },
            text = { Text(text) },
            confirmButton = { TextButton(onClick = { message = null }) { Text("确定") } },
        )
    }
}

@Composable
private fun UpdateConfirmationDialog(update: AndroidUpdate, onDismiss: () -> Unit, onConfirm: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("发现新版本 ${update.version}") },
        text = {
            Column(Modifier.heightIn(max = 280.dp).verticalScroll(rememberScrollState())) {
                Text(update.notes.ifBlank { "此版本未提供更新说明。" })
            }
        },
        confirmButton = { TextButton(onClick = onConfirm) { Text("下载并安装") } },
        dismissButton = { TextButton(onClick = onDismiss) { Text("取消") } },
    )
}

@Composable
private fun SettingsUpdatePermission(
    awaitingPermission: Boolean,
    onDismiss: () -> Unit,
    onGranted: () -> Unit,
    onError: (String) -> Unit,
) {
    val context = LocalContext.current
    val permissionLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.StartActivityForResult(),
    ) {
        if (awaitingPermission) {
            onDismiss()
            if (canInstallAndroidUpdate(context)) onGranted()
            else onError("未授权安装未知应用，更新未安装。")
        }
    }
    if (!awaitingPermission) return

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("允许安装更新") },
        text = { Text("安装包已校验。请在系统设置中允许 Irisonic 安装未知应用。") },
        confirmButton = {
            TextButton(onClick = {
                try {
                    if (canInstallAndroidUpdate(context)) {
                        onDismiss()
                        onGranted()
                    } else {
                        permissionLauncher.launch(androidUpdatePermissionIntent(context))
                    }
                } catch (_: ActivityNotFoundException) {
                    onDismiss()
                    onError("此设备无法打开未知应用安装设置。")
                } catch (_: SecurityException) {
                    onDismiss()
                    onError("系统阻止了访问未知应用安装设置。")
                }
            }) { Text("打开设置") }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("取消") } },
    )
}

private fun installVerifiedUpdate(context: Context): String? {
    val apk = verifiedAndroidUpdateApk(context)
    if (!apk.isFile) return "缓存中的安装包已被清理，请重新检查并下载。"
    return try {
        launchAndroidUpdateInstaller(context, apk)
        null
    } catch (_: ActivityNotFoundException) {
        "此设备没有可用的系统安装程序。"
    } catch (_: SecurityException) {
        "系统阻止了安装，请检查设备的安装权限。"
    }
}

private fun IOException.updateMessage(fallback: String): String =
    (this as? AndroidUpdateException)?.message ?: fallback
