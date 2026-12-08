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
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.CleaningServices
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.rounded.MusicNote
import androidx.compose.material.icons.rounded.Palette
import androidx.compose.material.icons.rounded.Terminal
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.BuildConfig
import cn.toside.music.liquid.data.model.AppSettings
import cn.toside.music.liquid.data.model.MaterialStyle
import cn.toside.music.liquid.data.model.ThemeMode
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.components.LiquidSegmentedControl
import cn.toside.music.liquid.ui.components.bouncyClick
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.concentricRoundedShape

@Composable
internal fun SettingsAppearanceSection(vm: MainViewModel, settings: AppSettings) {
    val colors = LocalLiquidColors.current
    SettingsSectionTitle(title = "外观与液态玻璃材质")
    SettingsGroup {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(SettingsGroupInset),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            SettingsThemeMode(vm, settings)

            HorizontalDivider(color = colors.separator, thickness = 0.6.dp)

            SettingsMaterialStyle(vm, settings)
        }
    }
}

@Composable
private fun SettingsThemeMode(vm: MainViewModel, settings: AppSettings) {
    val colors = LocalLiquidColors.current
    val orderedThemeModes = remember {
        listOf(ThemeMode.SYSTEM, ThemeMode.LIGHT, ThemeMode.DARK)
    }
    val themeLabels = remember {
        listOf("跟随系统", "浅色", "深色")
    }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                SettingsIconBadge(icon = Icons.Rounded.Palette, tint = colors.accent)
                Text(
                    text = "主题模式",
                    style = MaterialTheme.typography.titleMedium,
                    color = colors.textPrimary,
                )
            }
            Text(
                text = settings.themeMode.label,
                style = MaterialTheme.typography.labelMedium,
                color = colors.textSecondary,
            )
        }

        LiquidSegmentedControl(
            items = themeLabels,
            selectedIndex = orderedThemeModes.indexOf(settings.themeMode).coerceAtLeast(0),
            onSelect = { idx ->
                val nextMode = orderedThemeModes.getOrElse(idx) { ThemeMode.SYSTEM }
                vm.updateSettings { it.copy(themeMode = nextMode) }
            },
            modifier = Modifier.fillMaxWidth(),
        )
    }
}

@Composable
private fun SettingsMaterialStyle(vm: MainViewModel, settings: AppSettings) {
    val colors = LocalLiquidColors.current
    val shape = concentricRoundedShape(SettingsGroupRadius, SettingsGroupInset)
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(
            text = "材质风格",
            style = MaterialTheme.typography.titleMedium,
            color = colors.textPrimary,
        )
        MaterialStyle.entries.forEach { style ->
            val selected = settings.materialStyle == style
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(shape)
                    .background(if (selected) colors.accentSoft else colors.badgeBg)
                    .border(
                        width = if (selected) 1.dp else 0.5.dp,
                        color = if (selected) colors.accent.copy(alpha = 0.45f) else colors.separator,
                        shape = shape,
                    )
                    .bouncyClick(pressedScale = 0.985f) {
                        vm.updateSettings { it.copy(materialStyle = style) }
                    }
                    .padding(horizontal = 14.dp, vertical = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = style.label,
                        style = MaterialTheme.typography.titleMedium,
                        fontSize = 14.5.sp,
                        color = if (selected) colors.accent else colors.textPrimary,
                    )
                    Spacer(Modifier.height(2.dp))
                    Text(
                        text = style.desc,
                        style = MaterialTheme.typography.bodyMedium,
                        fontSize = 12.sp,
                        color = colors.textSecondary,
                    )
                }
                Spacer(Modifier.width(10.dp))
                if (selected) {
                    Icon(
                        imageVector = Icons.Rounded.CheckCircle,
                        contentDescription = null,
                        tint = colors.accent,
                        modifier = Modifier.size(20.dp),
                    )
                } else {
                    Box(
                        modifier = Modifier
                            .size(20.dp)
                            .border(1.5.dp, colors.textTertiary.copy(alpha = 0.45f), CircleShape),
                    )
                }
            }
        }
    }
}

@Composable
internal fun SettingsStorageSection(vm: MainViewModel, logCount: Int, onShowLogs: () -> Unit) {
    val colors = LocalLiquidColors.current
    SettingsSectionTitle(title = "存储与诊断")
    SettingsGroup {
        Column(modifier = Modifier.fillMaxWidth()) {
            SettingsActionRow(
                icon = Icons.Rounded.CleaningServices,
                iconTint = Color(0xFFFF9F0A),
                title = "一键清空缓存",
                subtitle = "清理本地歌曲 URL、歌词与图片缓存",
                onClick = { vm.clearCaches() },
            )
            HorizontalDivider(
                color = colors.separator,
                thickness = 0.6.dp,
                modifier = Modifier.padding(horizontal = 16.dp),
            )
            SettingsActionRow(
                icon = Icons.Rounded.Terminal,
                iconTint = Color(0xFF5E5CE6),
                title = "查看运行日志",
                subtitle = "共 ${logCount} 条记录 · 支持一键复制",
                onClick = onShowLogs,
            )
        }
    }
}

@Composable
internal fun SettingsAboutSection() {
    val colors = LocalLiquidColors.current
    SettingsSectionTitle(title = "关于")
    SettingsGroup {
        Column {
            SettingsAboutIdentity()
            HorizontalDivider(
                color = colors.separator,
                thickness = 0.6.dp,
                modifier = Modifier.padding(horizontal = 16.dp),
            )
            SettingsAndroidUpdateRow()
        }
    }
}

@Composable
private fun SettingsAboutIdentity() {
    val colors = LocalLiquidColors.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(SettingsGroupInset),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Box(
            modifier = Modifier
                .size(52.dp)
                .clip(concentricRoundedShape(SettingsGroupRadius, SettingsGroupInset))
                .background(
                    Brush.linearGradient(listOf(colors.accent, Color(0xFFFF6B81)))
                ),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = Icons.Rounded.MusicNote,
                contentDescription = null,
                tint = Color.White,
                modifier = Modifier.size(28.dp),
            )
        }
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = "Irisonic",
                style = MaterialTheme.typography.titleMedium,
                color = colors.textPrimary,
            )
            Spacer(Modifier.height(3.dp))
            Text(
                text = "版本 ${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})",
                style = MaterialTheme.typography.bodyMedium,
                fontSize = 12.5.sp,
                color = colors.textSecondary,
            )
        }
        Icon(
            imageVector = Icons.Rounded.Info,
            contentDescription = null,
            tint = colors.textTertiary,
            modifier = Modifier.size(20.dp),
        )
    }
}
