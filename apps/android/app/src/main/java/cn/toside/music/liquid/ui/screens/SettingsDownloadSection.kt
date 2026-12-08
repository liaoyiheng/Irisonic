package cn.toside.music.liquid.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.FolderOpen
import androidx.compose.material.icons.rounded.HighQuality
import androidx.compose.material.icons.rounded.OfflinePin
import androidx.compose.material.icons.rounded.RestartAlt
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.data.model.AppSettings
import cn.toside.music.liquid.data.model.AudioQuality
import cn.toside.music.liquid.data.model.DownloadRecord
import cn.toside.music.liquid.engine.DownloadStorage
import cn.toside.music.liquid.ui.MainViewModel
import cn.toside.music.liquid.ui.components.LiquidSegmentedControl
import cn.toside.music.liquid.ui.resetDownloadDirectory
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.concentricRoundedShape

@Composable
internal fun SettingsDownloadSection(
    vm: MainViewModel,
    settings: AppSettings,
    downloads: List<DownloadRecord>,
    onPickDownloadDir: () -> Unit,
) {
    val colors = LocalLiquidColors.current
    val dirLabel = settings.downloadDirLabel.ifBlank { DownloadStorage.defaultDisplayLabel() }
    val activeCount = remember(downloads) { downloads.count { it.isActive } }
    SettingsSectionTitle(title = "下载与离线", trailing = if (activeCount > 0) "$activeCount 首下载中" else null)
    SettingsGroup {
        Column(modifier = Modifier.fillMaxWidth()) {
            SettingsActionRow(
                icon = Icons.Rounded.FolderOpen,
                iconTint = Color(0xFF0A84FF),
                title = "下载目录",
                subtitle = dirLabel,
                onClick = onPickDownloadDir,
            )

            if (settings.downloadDirUri.isNotBlank()) {
                DownloadSettingsDivider()
                SettingsActionRow(
                    icon = Icons.Rounded.RestartAlt,
                    iconTint = colors.textSecondary,
                    title = "恢复默认目录",
                    subtitle = "切换回默认位置：${DownloadStorage.defaultDisplayLabel()}",
                    onClick = { vm.resetDownloadDirectory() },
                )
            }

            DownloadSettingsDivider()

            SettingsSwitchRow(
                icon = Icons.Rounded.OfflinePin,
                iconTint = Color(0xFF30D158),
                title = "优先播放已下载文件",
                subtitle = "离线免流，已下载歌曲直接零延迟本地播放",
                checked = settings.preferLocalDownload,
                onCheckedChange = { checked ->
                    vm.updateSettings { it.copy(preferLocalDownload = checked) }
                },
            )

            DownloadSettingsDivider()

            SettingsDownloadQuality(vm, settings)
        }
    }
    Text(
        "在资料库 → 已下载中查看已完成的歌曲和下载队列。",
        modifier = Modifier.padding(start = 12.dp, end = 12.dp, top = 8.dp),
        style = MaterialTheme.typography.bodySmall,
        color = colors.textSecondary,
    )
}

@Composable
private fun SettingsDownloadQuality(
    vm: MainViewModel,
    settings: AppSettings,
) {
    val colors = LocalLiquidColors.current
    val orderedQualities = remember {
        listOf(AudioQuality.Q128, AudioQuality.Q320, AudioQuality.FLAC, AudioQuality.FLAC24)
    }
    val qualityLabels = remember {
        listOf("128K", "320K", "FLAC", "Hi-Res")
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
                SettingsIconBadge(icon = Icons.Rounded.HighQuality, tint = Color(0xFF5E5CE6))
                Column {
                    Text(
                        text = "默认下载音质",
                        style = MaterialTheme.typography.titleMedium,
                        color = colors.textPrimary,
                    )
                    Text(
                        text = settings.downloadQuality.label,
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
                    text = settings.downloadQuality.badge,
                    style = MaterialTheme.typography.labelMedium,
                    color = colors.accent,
                )
            }
        }

        LiquidSegmentedControl(
            items = qualityLabels,
            selectedIndex = orderedQualities.indexOf(settings.downloadQuality).coerceAtLeast(0),
            onSelect = { idx ->
                val quality = orderedQualities.getOrElse(idx) { AudioQuality.FLAC }
                vm.updateSettings { it.copy(downloadQuality = quality) }
            },
            modifier = Modifier.fillMaxWidth(),
        )
    }
}

@Composable
private fun DownloadSettingsDivider() {
    HorizontalDivider(Modifier.padding(horizontal = 16.dp), 0.6.dp, LocalLiquidColors.current.separator)
}
