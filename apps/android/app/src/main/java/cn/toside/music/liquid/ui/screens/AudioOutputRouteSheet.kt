package cn.toside.music.liquid.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.VolumeUp
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.toside.music.liquid.player.*
import cn.toside.music.liquid.ui.components.SyncModalSheetSystemBars
import cn.toside.music.liquid.ui.components.liquidPress
import cn.toside.music.liquid.ui.theme.LocalLiquidColors

private val OutputSheetShape = RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp)
private val OutputCardShape = RoundedCornerShape(20.dp)
private val OutputRowShape = RoundedCornerShape(14.dp)
private val OutputSheetBg = Color(0xFF1A1B1F)
private val OutputCardBg = Color(0xFF24262C)
private val OutputPillBg = Color(0xFF2F323A)
private val OutputInkPrimary = Color(0xFFF6F7FB)
private val OutputInkSecondary = Color(0xFFA4A8B4)
private val OutputStroke = Color(0x1FFFFFFF)

@Composable
fun AudioOutputRouteChip(
    device: AudioOutputDevice, compact: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier,
) {
    val external = device.kind != AudioOutputKind.SPEAKER
    val ink = Color.White.copy(alpha = if (external) 0.90f else 0.78f)
    Box(
        modifier.heightIn(min = 48.dp)
            .semantics { role = Role.Button; contentDescription = "切换音频输出，当前：${device.name}" }
            .liquidPress(shape = CircleShape, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Row(
            Modifier.padding(horizontal = if (compact) 8.dp else 6.dp, vertical = 6.dp),
            horizontalArrangement = Arrangement.spacedBy(if (compact) 5.dp else 7.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(audioOutputIcon(device.kind), null, Modifier.size(if (compact) 16.dp else 18.dp), tint = ink)
            Text(
                device.name, Modifier.widthIn(max = if (compact) 128.dp else 176.dp), color = ink,
                style = if (compact) MaterialTheme.typography.labelMedium else MaterialTheme.typography.labelLarge,
                fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AudioOutputRouteSheet(
    state: AudioOutputState,
    onOpenSystemVolumePanel: () -> Unit,
    onOpenBluetoothSettings: () -> Unit,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val accent = LocalLiquidColors.current.accent
    val maxHeight = (LocalConfiguration.current.screenHeightDp * 0.72f).dp
    ModalBottomSheet(
        onDismissRequest = onDismiss, modifier = modifier,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = OutputSheetBg, contentColor = OutputInkPrimary,
        scrimColor = Color.Black.copy(alpha = 0.56f), shape = OutputSheetShape,
        dragHandle = null, contentWindowInsets = { WindowInsets(0, 0, 0, 0) },
    ) {
        SyncModalSheetSystemBars(darkSheetSurface = true)
        Column(Modifier.fillMaxWidth().heightIn(max = maxHeight).navigationBarsPadding().padding(horizontal = 16.dp)) {
            OutputSheetHeader(onDismiss)
            Text(
                "当前连接设备（${state.connectedDevices.size}）",
                Modifier.padding(start = 6.dp, bottom = 8.dp).semantics { heading() },
                color = OutputInkSecondary, style = MaterialTheme.typography.labelMedium, fontSize = 13.sp,
            )
            LazyColumn(
                Modifier.fillMaxWidth().weight(1f, fill = false).clip(OutputCardShape)
                    .background(OutputCardBg, OutputCardShape).border(0.6.dp, OutputStroke, OutputCardShape),
                contentPadding = PaddingValues(8.dp), verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                items(state.connectedDevices, key = { "${it.kind.name}:${it.name}" }) { device ->
                    AudioOutputDeviceRow(device, accent, onOpenSystemVolumePanel)
                }
            }
            Spacer(Modifier.height(14.dp))
            Row(Modifier.fillMaxWidth().padding(bottom = 18.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                OutputActionCapsule(Icons.AutoMirrored.Rounded.VolumeUp, "媒体输出 / 音量", true, accent, Modifier.weight(1f), onOpenSystemVolumePanel)
                OutputActionCapsule(Icons.Rounded.Bluetooth, "蓝牙设备设置", false, accent, Modifier.weight(1f), onOpenBluetoothSettings)
            }
        }
    }
}

@Composable
private fun OutputSheetHeader(onDismiss: () -> Unit) {
    Column(Modifier.fillMaxWidth()) {
        Box(Modifier.align(Alignment.CenterHorizontally).padding(top = 10.dp, bottom = 6.dp)
            .size(36.dp, 5.dp).background(Color.White.copy(alpha = 0.24f), CircleShape))
        Row(Modifier.fillMaxWidth().padding(top = 2.dp, bottom = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            Text("音频输出", Modifier.weight(1f).semantics { heading() }, color = OutputInkPrimary,
                style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold, maxLines = 1)
            Box(Modifier.size(32.dp).clip(CircleShape).background(OutputPillBg)
                .semantics { role = Role.Button }.liquidPress(shape = CircleShape, onClick = onDismiss),
                contentAlignment = Alignment.Center) {
                Icon(Icons.Rounded.Close, "关闭音频输出面板", Modifier.size(17.dp), tint = OutputInkPrimary)
            }
        }
    }
}

@Composable
private fun AudioOutputDeviceRow(device: AudioOutputDevice, accent: Color, onClick: () -> Unit) {
    val active = device.isActive
    val rowBg = if (active) accent.copy(alpha = 0.14f) else Color.Transparent
    val rowBorder = if (active) accent.copy(alpha = 0.36f) else Color.Transparent
    Row(
        Modifier.fillMaxWidth().heightIn(min = 56.dp).clip(OutputRowShape)
            .background(rowBg, OutputRowShape).border(0.8.dp, rowBorder, OutputRowShape)
            .semantics { role = Role.Button; selected = active; stateDescription = if (active) "当前音频输出" else "前往系统切换" }
            .liquidPress(shape = OutputRowShape, onClick = onClick).padding(horizontal = 12.dp, vertical = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(34.dp).clip(CircleShape).background(if (active) accent.copy(alpha = 0.22f) else OutputPillBg),
            contentAlignment = Alignment.Center) {
            Icon(audioOutputIcon(device.kind), null, Modifier.size(18.dp), tint = if (active) accent else OutputInkSecondary)
        }
        Column(Modifier.weight(1f)) {
            Text(device.name, color = OutputInkPrimary, style = MaterialTheme.typography.bodyLarge,
                fontWeight = if (active) FontWeight.SemiBold else FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(if (active) "当前输出 · ${audioOutputKindLabel(device.kind)}" else audioOutputKindLabel(device.kind),
                color = if (active) accent else OutputInkSecondary, style = MaterialTheme.typography.bodySmall,
                fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        if (active) Icon(Icons.Rounded.Check, null, Modifier.size(20.dp), tint = accent)
    }
}

@Composable
private fun OutputActionCapsule(
    icon: ImageVector, label: String, emphasized: Boolean, accent: Color, modifier: Modifier, onClick: () -> Unit,
) {
    val bg = if (emphasized) accent.copy(alpha = 0.18f) else OutputPillBg
    val border = if (emphasized) accent.copy(alpha = 0.42f) else OutputStroke
    Row(
        modifier.heightIn(min = 48.dp).clip(CircleShape).background(bg, CircleShape).border(0.7.dp, border, CircleShape)
            .semantics { role = Role.Button }.liquidPress(shape = CircleShape, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(7.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, null, Modifier.size(18.dp), tint = if (emphasized) accent else OutputInkSecondary)
        Text(label, color = OutputInkPrimary, style = MaterialTheme.typography.labelLarge,
            fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

private fun audioOutputIcon(kind: AudioOutputKind): ImageVector = when (kind) {
    AudioOutputKind.BLUETOOTH -> Icons.Rounded.BluetoothAudio
    AudioOutputKind.USB_AUDIO, AudioOutputKind.WIRED_HEADSET -> Icons.Rounded.Headphones
    AudioOutputKind.SPEAKER -> Icons.Rounded.Speaker
    AudioOutputKind.OTHER -> Icons.Rounded.Cast
}

private fun audioOutputKindLabel(kind: AudioOutputKind): String = when (kind) {
    AudioOutputKind.BLUETOOTH -> "蓝牙音频"
    AudioOutputKind.USB_AUDIO -> "USB 音频"
    AudioOutputKind.WIRED_HEADSET -> "有线耳机"
    AudioOutputKind.SPEAKER -> "本机扬声器"
    AudioOutputKind.OTHER -> "外部输出设备"
}
