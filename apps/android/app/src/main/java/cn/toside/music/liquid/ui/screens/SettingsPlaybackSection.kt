package cn.toside.music.liquid.ui.screens

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.widget.Toast
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.HighQuality
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.NotificationsActive
import androidx.compose.material.icons.rounded.PhoneIphone
import androidx.compose.material.icons.rounded.Preview
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Subtitles
import androidx.compose.material.icons.rounded.SwapHoriz
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import cn.toside.music.liquid.data.model.AppSettings
import cn.toside.music.liquid.data.model.AudioQuality
import cn.toside.music.liquid.data.model.DesktopLyricConfig
import cn.toside.music.liquid.data.model.SongTransitionMode
import cn.toside.music.liquid.engine.AppLogger
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.activeAudioEffectLabel
import cn.toside.music.liquid.ui.components.LiquidSegmentedControl
import cn.toside.music.liquid.ui.lockscreen.LockScreenActivity
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.concentricRoundedShape
import cn.toside.music.liquid.ui.theme.tabularNums
import kotlin.math.abs
import kotlin.math.roundToInt

@Composable
internal fun SettingsPlaybackSection(
    vm: MainViewModel,
    settings: AppSettings,
    onOverlayPermissionNeeded: () -> Unit,
) {
    SettingsSectionTitle(title = "播放与音质")
    SettingsGroup {
        Column(modifier = Modifier.fillMaxWidth()) {
            SettingsAudioQuality(vm, settings)

            PlaybackSettingsDivider()

            SettingsActionRow(
                icon = Icons.Rounded.GraphicEq,
                iconTint = Color(0xFFFF2D55),
                title = "音效与均衡器",
                subtitle = vm.activeAudioEffectLabel(settings.audioEffect) ?: "已关闭应用内音效",
                onClick = vm::openAudioEffectSheet,
            )

            SongTransitionsSetting(
                mode = settings.transitionMode,
                seconds = settings.crossfadeSeconds,
                onModeChange = { mode -> vm.updateSettings { it.copy(transitionMode = mode) } },
                onSecondsChange = { seconds -> vm.updateSettings { it.copy(crossfadeSeconds = seconds) } },
            )

            PlaybackSettingsDivider()

            SettingsSwitchRow(
                icon = Icons.Rounded.SwapHoriz,
                iconTint = Color(0xFF30D158),
                title = "播放失败自动换源",
                subtitle = "当前音源不可用时自动匹配同曲目可用音源",
                checked = settings.autoFallbackSource,
                onCheckedChange = { checked ->
                    vm.updateSettings { it.copy(autoFallbackSource = checked) }
                },
            )

            PlaybackSettingsDivider()

            SettingsSwitchRow(
                icon = Icons.Rounded.Search,
                iconTint = Color(0xFFFF9F0A),
                title = "搜索联想建议",
                subtitle = "输入关键词时实时展示热门联想词条",
                checked = settings.enableSearchTips,
                onCheckedChange = { checked ->
                    vm.updateSettings { it.copy(enableSearchTips = checked) }
                },
            )

            PlaybackSettingsDivider()

            SettingsDesktopLyrics(vm, settings, onOverlayPermissionNeeded)
            PlaybackSettingsDivider()
            PlayerLyricFontSize(settings.lyricFontSizeSp) { size ->
                vm.updateSettings { it.copy(lyricFontSizeSp = size) }
            }
            PlaybackSettingsDivider()
            SettingsLockScreenPlayback(vm, settings)

            PlaybackSettingsDivider()

            SettingsSwitchRow(
                icon = Icons.Rounded.NotificationsActive,
                iconTint = Color(0xFF5E5CE6),
                title = "通知栏显示实时歌词",
                subtitle = "将系统通知栏与锁屏媒体卡片副标题实时同步为当前歌词",
                checked = settings.notificationShowLyric,
                onCheckedChange = { checked ->
                    vm.updateSettings { it.copy(notificationShowLyric = checked) }
                },
            )

            PlaybackSettingsDivider()
            SettingsStatusBarLyrics(vm, settings)
        }
    }
}

@Composable
private fun SettingsStatusBarLyrics(vm: MainViewModel, settings: AppSettings) {
    val context = LocalContext.current
    SettingsSwitchRow(
        icon = Icons.Rounded.Subtitles,
        iconTint = Color(0xFF5E5CE6),
        title = "状态栏 / 流体云实时歌词",
        subtitle = "支持魅族、OPPO / 一加流体云、Android 16 实时胶囊及第三方状态栏歌词模块；小米原生超级岛受系统白名单限制",
        checked = settings.statusBarLyricEnabled,
        onCheckedChange = { checked ->
            if (checked && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
            ) {
                vm.showToast("请先在系统设置中开启应用通知权限")
            } else {
                vm.updateSettings { it.copy(statusBarLyricEnabled = checked) }
            }
        },
    )
}

@Composable
private fun SettingsAudioQuality(vm: MainViewModel, settings: AppSettings) {
    val colors = LocalLiquidColors.current
    val orderedQualities = remember {
        listOf(AudioQuality.Q128, AudioQuality.Q320, AudioQuality.FLAC, AudioQuality.FLAC24)
    }
    val qualityLabels = remember {
        listOf("128k", "320k", "FLAC", "Hi-Res")
    }
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(SettingsGroupInset),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                SettingsIconBadge(icon = Icons.Rounded.HighQuality, tint = Color(0xFF0A84FF))
                Column {
                    Text(
                        text = "默认音质",
                        style = MaterialTheme.typography.titleMedium,
                        color = colors.textPrimary,
                    )
                    Text(
                        text = settings.preferredQuality.label,
                        style = MaterialTheme.typography.bodyMedium,
                        fontSize = 12.sp,
                        color = colors.textSecondary,
                    )
                }
            }
            Box(
                modifier = Modifier
                    .clip(concentricRoundedShape(SettingsGroupRadius, SettingsGroupInset))
                    .background(colors.accentSoft)
                    .padding(horizontal = 8.dp, vertical = 3.dp),
            ) {
                Text(
                    text = settings.preferredQuality.badge,
                    style = MaterialTheme.typography.labelMedium,
                    color = colors.accent,
                )
            }
        }

        LiquidSegmentedControl(
            items = qualityLabels,
            selectedIndex = orderedQualities.indexOf(settings.preferredQuality).coerceAtLeast(0),
            onSelect = { idx ->
                val quality = orderedQualities.getOrElse(idx) { AudioQuality.FLAC }
                vm.updateSettings { it.copy(preferredQuality = quality) }
            },
            modifier = Modifier.fillMaxWidth(),
        )
    }
}

@Composable
private fun SettingsDesktopLyrics(
    vm: MainViewModel,
    settings: AppSettings,
    onOverlayPermissionNeeded: () -> Unit,
) {
    val colors = LocalLiquidColors.current
    val context = LocalContext.current
    val config = settings.desktopLyric
    fun updateDesktopLyric(transform: (DesktopLyricConfig) -> DesktopLyricConfig) {
        vm.updateSettings { it.copy(desktopLyric = transform(it.desktopLyric)) }
        vm.app.desktopLyricManager.applyConfig(transform(config))
    }

    SettingsSwitchRow(
        icon = Icons.Rounded.Subtitles,
        iconTint = Color(0xFFBF5AF2),
        title = "桌面悬浮歌词",
        subtitle = if (config.enabled) "已在桌面顶层显示实时歌词" else "在桌面或其它应用上方显示悬浮歌词",
        checked = config.enabled,
        onCheckedChange = { checked ->
            if (checked && !Settings.canDrawOverlays(context)) onOverlayPermissionNeeded()
            else updateDesktopLyric { it.copy(enabled = checked) }
        },
    )
    AnimatedVisibility(visible = config.enabled) {
        Column {
            PlaybackSettingsDivider()
            SettingsSwitchRow(
                icon = Icons.Rounded.Lock,
                iconTint = colors.textSecondary,
                title = "锁定悬浮歌词位置",
                subtitle = "锁定后悬浮窗将穿透触摸事件，不再响应拖动",
                checked = config.locked,
                onCheckedChange = { locked -> updateDesktopLyric { it.copy(locked = locked) } },
            )
            SettingsSwitchRow(
                icon = Icons.Rounded.Subtitles,
                iconTint = colors.textSecondary,
                title = "紧凑毛玻璃胶囊背景",
                subtitle = "关闭时为无底框纯白描边浮字，更清爽不遮挡",
                checked = config.showBackground,
                onCheckedChange = { show -> updateDesktopLyric { it.copy(showBackground = show) } },
            )
            DesktopLyricFontSize(config.fontSizeSp) { size -> updateDesktopLyric { it.copy(fontSizeSp = size) } }
        }
    }
}

@Composable
private fun PlaybackSettingsDivider() {
    HorizontalDivider(Modifier.padding(horizontal = 16.dp), 0.6.dp, LocalLiquidColors.current.separator)
}

@Composable
private fun DesktopLyricFontSize(fontSize: Float, onSizeChange: (Float) -> Unit) {
    val colors = LocalLiquidColors.current
    var selected by remember(fontSize) { mutableFloatStateOf(fontSize.coerceIn(13f, 26f)) }
    Column(Modifier.fillMaxWidth().padding(horizontal = SettingsGroupInset)) {
        LyricFontSizeLabel("悬浮歌词字号", selected)
        Slider(
            value = selected,
            onValueChange = { selected = it },
            onValueChangeFinished = { if (selected != fontSize) onSizeChange(selected) },
            valueRange = 13f..26f,
            steps = 12,
            colors = SliderDefaults.colors(thumbColor = colors.accent, activeTrackColor = colors.accent),
        )
    }
}

private val PlayerLyricFontSizes = listOf(18f, 22f, 26f, 30f)

@Composable
private fun PlayerLyricFontSize(fontSize: Float, onSizeChange: (Float) -> Unit) {
    val selectedIndex = PlayerLyricFontSizes.indices.minBy { abs(PlayerLyricFontSizes[it] - fontSize) }
    Column(Modifier.fillMaxWidth().padding(SettingsGroupInset), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        LyricFontSizeLabel("播放页歌词字号", fontSize)
        LiquidSegmentedControl(listOf("小", "标准", "大", "特大"), selectedIndex,
            onSelect = { onSizeChange(PlayerLyricFontSizes[it]) }, modifier = Modifier.fillMaxWidth())
    }
}

@Composable
private fun LyricFontSizeLabel(title: String, size: Float) {
    val colors = LocalLiquidColors.current
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(title, Modifier.weight(1f), color = colors.textPrimary, style = MaterialTheme.typography.titleMedium)
        Text("${size.roundToInt()} sp", color = colors.textSecondary, textAlign = TextAlign.End,
            style = MaterialTheme.typography.labelMedium.tabularNums())
    }
}

@Composable
private fun SettingsLockScreenPlayback(vm: MainViewModel, settings: AppSettings) {
    val context = LocalContext.current
    SettingsSwitchRow(
        icon = Icons.Rounded.PhoneIphone,
        iconTint = Color(0xFFFF375F),
        title = "液态玻璃锁屏播放页",
        subtitle = if (settings.lockScreenEnabled) {
            "小米 / HyperOS 等国产系统需在应用权限中开启「锁屏显示」和「后台弹出界面」"
        } else {
            "关闭后仅保留系统锁屏媒体卡片控制"
        },
        checked = settings.lockScreenEnabled,
        onCheckedChange = { checked ->
            vm.updateSettings { it.copy(lockScreenEnabled = checked) }
            if (checked && !Settings.canDrawOverlays(context)) {
                vm.showToast("已开启锁屏页，授权悬浮窗权限可确保 Android 12+ 息屏稳定唤起")
            }
        },
    )

    if (settings.lockScreenEnabled) {
        PlaybackSettingsDivider()
        SettingsActionRow(
            icon = Icons.Rounded.Lock,
            iconTint = Color(0xFFFF375F),
            title = "开启锁屏显示与后台弹出权限",
            subtitle = "前往系统应用权限设置",
            onClick = { openLockScreenPermissions(context, vm::showToast) },
        )
    }
    PlaybackSettingsDivider()
    SettingsActionRow(
        icon = Icons.Rounded.Preview,
        iconTint = Color(0xFF64D2FF),
        title = "预览锁屏播放页",
        subtitle = "无需锁屏，立即体验液态玻璃锁屏时钟、封面与实时歌词交互",
        onClick = {
            runCatching {
                context.startActivity(LockScreenActivity.createPreviewIntent(context))
            }.onFailure {
                vm.showToast("无法打开锁屏预览: ${it.message}")
            }
        },
    )
}

private fun openLockScreenPermissions(context: Context, showError: (String) -> Unit) {
    val manufacturer = Build.MANUFACTURER
    if (listOf("xiaomi", "redmi", "poco").any { manufacturer.contains(it, ignoreCase = true) }) {
        val editor = Intent("miui.intent.action.APP_PERM_EDITOR").apply {
            setPackage("com.miui.securitycenter")
            putExtra("extra_pkgname", context.packageName)
        }
        val opened = runCatching { context.startActivity(editor) }
            .onFailure { AppLogger.warn("LockScreen", "无法打开小米权限编辑器: ${it.message}") }
        if (opened.isSuccess) return
    }
    val details = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${context.packageName}"))
    runCatching { context.startActivity(details) }.onSuccess {
        Toast.makeText(context, "请查找并开启「锁屏显示」和「后台弹出界面」（名称因系统而异）", Toast.LENGTH_LONG).show()
    }.onFailure { showError("无法打开应用权限设置，请在系统设置中手动查找") }
}

@Composable
internal fun SettingsOverlayPermissionDialog(vm: MainViewModel, onDismiss: () -> Unit) {
    val colors = LocalLiquidColors.current
    val context = LocalContext.current
    AlertDialog(
        onDismissRequest = { onDismiss() },
        containerColor = colors.surfaceElevated,
        shape = RoundedCornerShape(SettingsDialogRadius),
        title = {
            Text(
                text = "需要悬浮窗权限",
                style = MaterialTheme.typography.titleLarge,
                color = colors.textPrimary,
            )
        },
        text = {
            Text(
                text = "开启桌面悬浮歌词需要系统「显示在其他应用上层」权限。请前往系统设置授权后返回再打开开关。",
                style = MaterialTheme.typography.bodyMedium,
                color = colors.textSecondary,
            )
        },
        confirmButton = {
            TextButton(
                onClick = {
                    onDismiss()
                    val intent = Intent(
                        Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                        Uri.parse("package:${context.packageName}"),
                    ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    runCatching { context.startActivity(intent) }
                        .onFailure { vm.showToast("无法打开悬浮窗权限设置页") }
                },
            ) {
                Text("前往授权", color = colors.accent, fontWeight = FontWeight.Bold)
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
private fun SongTransitionsSetting(
    mode: SongTransitionMode,
    seconds: Int,
    onModeChange: (SongTransitionMode) -> Unit,
    onSecondsChange: (Int) -> Unit,
) {
    val colors = LocalLiquidColors.current
    val modes = SongTransitionMode.entries
    val enabled = mode == SongTransitionMode.CROSSFADE
    var selectedSeconds by remember(seconds) { mutableIntStateOf(seconds.coerceIn(1, 12)) }
    Column(Modifier.fillMaxWidth().padding(horizontal = SettingsGroupInset, vertical = 10.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            SettingsIconBadge(Icons.Rounded.GraphicEq, colors.accent)
            Column {
                Text("歌曲过渡", style = MaterialTheme.typography.titleMedium, color = colors.textPrimary)
                Text(if (enabled) "曲末淡入淡出 · $selectedSeconds 秒" else "已关闭",
                    style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
            }
        }
        LiquidSegmentedControl(modes.map { it.label }, mode.ordinal,
            onSelect = { index -> onModeChange(modes[index]) }, modifier = Modifier.fillMaxWidth())
        if (enabled) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Slider(
                    value = selectedSeconds.toFloat(),
                    onValueChange = { selectedSeconds = it.roundToInt() },
                    onValueChangeFinished = { if (selectedSeconds != seconds) onSecondsChange(selectedSeconds) },
                    valueRange = 1f..12f,
                    steps = 10,
                    modifier = Modifier.weight(1f),
                    colors = SliderDefaults.colors(thumbColor = colors.accent, activeTrackColor = colors.accent),
                )
                Text("${selectedSeconds}s", modifier = Modifier.width(32.dp),
                    style = MaterialTheme.typography.labelMedium.tabularNums(), color = colors.textSecondary)
            }
        }
    }
}
