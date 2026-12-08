package cn.toside.music.liquid.ui.screens

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import cn.toside.music.liquid.cloud.CloudAccountUiState
import cn.toside.music.liquid.cloud.CloudSourceItem
import cn.toside.music.liquid.data.model.AppLogEntry
import cn.toside.music.liquid.data.model.AppSettings
import cn.toside.music.liquid.data.model.DownloadRecord
import cn.toside.music.liquid.data.model.SyncState
import cn.toside.music.liquid.data.model.UserApiScript
import cn.toside.music.liquid.data.model.UserApiStatus
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.setDownloadDirectory
import cn.toside.music.liquid.ui.adaptive.LiquidWidthSizeClass
import cn.toside.music.liquid.ui.adaptive.LocalTopBarClearance

@Composable
fun SettingsScreen(
    vm: MainViewModel,
    bottomClearanceDp: Float = 170f,
    modifier: Modifier = Modifier,
) {
    val settings by vm.settings.collectAsState()
    val downloads by vm.downloads.collectAsState()
    val userApiScripts by vm.userApiScripts.collectAsState()
    val userApiStatus by vm.userApiStatus.collectAsState()
    val syncState by vm.syncState.collectAsState()
    val appLogs by vm.appLogs.collectAsState()
    val dislikeRules by vm.dislikeRules.collectAsState()
    val cloudAccount by vm.cloudAccount.collectAsState()
    val cloudUnreadShares by vm.cloudUnreadShares.collectAsState()
    val cloudSources by vm.cloudSources.collectAsState()

    val dialogs = remember { SettingsDialogs() }
    val importScriptLauncher = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) vm.importUserApiFromUri(uri)
    }
    val launchFileImport: () -> Unit = {
        importScriptLauncher.launch(
            arrayOf("application/javascript", "text/javascript", "text/plain", "*/*"),
        )
    }

    SettingsSections(
        vm = vm,
        settings = settings,
        downloads = downloads,
        scripts = userApiScripts,
        status = userApiStatus,
        syncState = syncState,
        cloudAccount = cloudAccount,
        cloudUnreadShares = cloudUnreadShares,
        cloudSourceCount = cloudSources.size,
        logCount = appLogs.size,
        dislikeRulesCount = dislikeRules.size,
        dialogs = dialogs,
        onImportScriptFile = launchFileImport,
        bottomClearanceDp = bottomClearanceDp,
        modifier = modifier,
    )
    SettingsDialogHost(
        vm = vm,
        settings = settings,
        scripts = userApiScripts,
        status = userApiStatus,
        cloudLoggedIn = cloudAccount.loggedIn,
        cloudSources = cloudSources,
        appLogs = appLogs,
        dislikeRules = dislikeRules,
        dialogs = dialogs,
        onImportFile = launchFileImport,
    )
}

private class SettingsDialogs {
    var showSourceManager by mutableStateOf(false)
    var showUrlImport by mutableStateOf(false)
    var showTextImport by mutableStateOf(false)
    var deleteScriptTarget by mutableStateOf<UserApiScript?>(null)
    var showOverlayPermission by mutableStateOf(false)
    var showSync by mutableStateOf(false)
    var showDislike by mutableStateOf(false)
    var showLogs by mutableStateOf(false)
}

@Composable
private fun SettingsSections(
    vm: MainViewModel,
    settings: AppSettings,
    downloads: List<DownloadRecord>,
    scripts: List<UserApiScript>,
    status: UserApiStatus,
    syncState: SyncState,
    cloudAccount: CloudAccountUiState,
    cloudUnreadShares: Int,
    cloudSourceCount: Int,
    logCount: Int,
    dislikeRulesCount: Int,
    dialogs: SettingsDialogs,
    onImportScriptFile: () -> Unit,
    bottomClearanceDp: Float,
    modifier: Modifier,
) {
    val pickDownloadDirLauncher = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri ->
        if (uri != null) vm.setDownloadDirectory(uri)
    }
    val exportBackupLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.CreateDocument("application/octet-stream"),
    ) { uri ->
        if (uri != null) vm.exportBackup(uri)
    }
    val importBackupLauncher = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) vm.importBackup(uri)
    }

    StandardPage(modifier = modifier, maxContentWidth = 680.dp) { availableWidth, window ->
        val settingsWidth = if (window.widthSizeClass == LiquidWidthSizeClass.Medium) 640.dp else 680.dp
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
            LazyColumn(
                modifier = Modifier.widthIn(max = settingsWidth).fillMaxWidth().fillMaxHeight(),
                contentPadding = PaddingValues(top = LocalTopBarClearance.current + 8.dp, bottom = bottomClearanceDp.dp + 16.dp),
            ) {
                item("heading") { PageHeading("设置") }
                item("cloud_account") {
                    SettingsCloudAccountSection(
                        account = cloudAccount,
                        unreadShares = cloudUnreadShares,
                        cloudSourceCount = cloudSourceCount,
                        onOpenAccountSheet = vm::openCloudAccountSheet,
                        onOpenShareInbox = vm::openCloudShareInbox,
                        onOpenCloudSources = {
                            if (cloudAccount.loggedIn) vm.cloudRefreshSources()
                            dialogs.showSourceManager = true
                        },
                        onSyncNow = vm::cloudSyncNow,
                    )
                }
                item {
                    SettingsSourceSection(
                        availableWidth = availableWidth,
                        scripts = scripts,
                        status = status,
                        activeScriptId = settings.activeUserApiId,
                        onOpenManager = { dialogs.showSourceManager = true },
                        onImportFile = onImportScriptFile,
                        onImportUrl = { dialogs.showUrlImport = true },
                        onImportText = { dialogs.showTextImport = true },
                    )
                }
                item { SettingsAppearanceSection(vm, settings) }
                item {
                    SettingsPlaybackSection(vm, settings, onOverlayPermissionNeeded = { dialogs.showOverlayPermission = true })
                }
                item {
                    SettingsDownloadSection(vm, settings, downloads) { pickDownloadDirLauncher.launch(null) }
                }
                item { SettingsSyncSection(vm, settings, syncState, onConfigure = { dialogs.showSync = true }) }
                item {
                    SettingsBackupSection(
                        dislikeRulesCount = dislikeRulesCount,
                        onExport = { exportBackupLauncher.launch("lx-music-backup.lxmc") },
                        onImport = { importBackupLauncher.launch(arrayOf("*/*")) },
                        onEditDislikeRules = { dialogs.showDislike = true },
                    )
                }
                item { SettingsStorageSection(vm, logCount, onShowLogs = { dialogs.showLogs = true }) }
                item { SettingsAboutSection() }
            }
        }
    }
}

@Composable
private fun SettingsDialogHost(
    vm: MainViewModel,
    settings: AppSettings,
    scripts: List<UserApiScript>,
    status: UserApiStatus,
    cloudLoggedIn: Boolean,
    cloudSources: List<CloudSourceItem>,
    appLogs: List<AppLogEntry>,
    dislikeRules: List<String>,
    dialogs: SettingsDialogs,
    onImportFile: () -> Unit,
) {
    if (dialogs.showSourceManager) {
        SettingsSourceManagerSheet(
            scripts = scripts,
            status = status,
            activeScriptId = settings.activeUserApiId,
            onActivate = vm::activateUserApi,
            onDelete = { dialogs.deleteScriptTarget = it },
            onImportFile = onImportFile,
            onImportUrl = { dialogs.showUrlImport = true },
            onImportText = { dialogs.showTextImport = true },
            onDismiss = { dialogs.showSourceManager = false },
            cloudLoggedIn = cloudLoggedIn,
            cloudSources = cloudSources,
            onRefreshCloudSources = vm::cloudRefreshSources,
            onActivateCloudSource = vm::cloudActivateSource,
        )
    }
    if (dialogs.showUrlImport) {
        SettingsSourceUrlDialog(vm, onDismiss = { dialogs.showUrlImport = false })
    }
    if (dialogs.showTextImport) {
        SettingsSourceTextDialog(vm, onDismiss = { dialogs.showTextImport = false })
    }
    dialogs.deleteScriptTarget?.let { target ->
        SettingsDeleteSourceDialog(vm, target, onDismiss = { dialogs.deleteScriptTarget = null })
    }
    if (dialogs.showOverlayPermission) {
        SettingsOverlayPermissionDialog(vm, onDismiss = { dialogs.showOverlayPermission = false })
    }
    if (dialogs.showSync) {
        SettingsSyncDialog(vm, settings, onDismiss = { dialogs.showSync = false })
    }
    if (dialogs.showDislike) {
        SettingsDislikeDialog(vm, dislikeRules, onDismiss = { dialogs.showDislike = false })
    }
    if (dialogs.showLogs) {
        SettingsLogDialog(vm, appLogs, onDismiss = { dialogs.showLogs = false })
    }
}
