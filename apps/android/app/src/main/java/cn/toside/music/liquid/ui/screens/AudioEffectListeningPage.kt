package cn.toside.music.liquid.ui.screens

import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.toggleableState
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import cn.toside.music.liquid.player.dsp.AudioEffectMode
import cn.toside.music.liquid.player.dsp.AudioEffectSettings
import cn.toside.music.liquid.player.dsp.ListeningEffectPreset
import cn.toside.music.liquid.player.dsp.ORIGINAL_LISTENING_EFFECT_ID
import cn.toside.music.liquid.ui.components.LiquidMotion
import cn.toside.music.liquid.ui.components.liquidPress
import cn.toside.music.liquid.ui.theme.LocalLiquidColors

private val listeningCategories = linkedMapOf(
    "daily" to "日常", "scene" to "场景", "genre" to "曲风", "spatial" to "空间",
)

@Composable
internal fun ListeningEffectsPage(
    effects: List<ListeningEffectPreset>?,
    settings: AudioEffectSettings,
    comparingOriginal: Boolean,
    onCompareOriginal: (Boolean) -> Unit,
    onOpenSystem: () -> Unit,
    onSelect: (String) -> Unit,
) {
    val colors = LocalLiquidColors.current
    val inIrisonic = settings.mode == AudioEffectMode.IRISONIC
    val original = effects?.firstOrNull { it.id == ORIGINAL_LISTENING_EFFECT_ID }
    val preset = effects?.firstOrNull { it.id == settings.listeningEffectId } ?: original
    val selectedId = if (inIrisonic) preset?.id ?: ORIGINAL_LISTENING_EFFECT_ID else null
    val groups = remember(effects) { effects.orEmpty().groupBy { it.category } }
    var chosenCategory by rememberSaveable { mutableStateOf<String?>(null) }
    val category = chosenCategory ?: preset?.category?.takeIf(listeningCategories::containsKey) ?: "daily"
    val legacy = preset?.takeIf { it.category == "legacy" && inIrisonic }

    CurrentListeningEffect(settings.mode, preset, original, comparingOriginal, onCompareOriginal)
    if (settings.mode == AudioEffectMode.SYSTEM) EffectModeNotice(settings.mode, onOpenSystem)
    if (effects.isNullOrEmpty()) {
        Text(if (effects == null) "正在读取听感音效…" else "无法读取听感音效目录。",
            Modifier.semantics { liveRegion = LiveRegionMode.Polite },
            color = colors.textSecondary, style = MaterialTheme.typography.bodySmall)
    }
    if (!effects.isNullOrEmpty()) {
        Row(Modifier.fillMaxWidth().selectableGroup(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            listeningCategories.forEach { (id, title) ->
                ListeningChoice(title, category == id, Role.Tab, Modifier.weight(1f)) { chosenCategory = id }
            }
        }
    }
    Column(Modifier.selectableGroup(), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        ListeningEffectCard(original?.name ?: "原声", original?.description ?: "旁路听感音效",
            selectedId == ORIGINAL_LISTENING_EFFECT_ID) { onSelect(ORIGINAL_LISTENING_EFFECT_ID) }
        if (legacy != null) {
            ListeningEffectCard(legacy.name, legacy.description, active = true, detail = "保留的旧版音效") {
                onSelect(legacy.id)
            }
        }
        groups[category].orEmpty().forEach { effect ->
            ListeningEffectCard(effect.name, effect.description, selectedId == effect.id, effect.listeningDetail()) {
                onSelect(effect.id)
            }
        }
    }
}

private fun ListeningEffectPreset.listeningDetail(): String? = when {
    id == "headphone_front" -> "建议戴耳机 · 仅双声道"
    category == "spatial" -> "仅双声道"
    else -> null
}

@Composable
private fun CurrentListeningEffect(
    mode: AudioEffectMode,
    preset: ListeningEffectPreset?,
    original: ListeningEffectPreset?,
    comparingOriginal: Boolean,
    onCompareOriginal: (Boolean) -> Unit,
) {
    val colors = LocalLiquidColors.current
    val currentPreset = if (comparingOriginal) original else preset
    val currentName = when (mode) {
        AudioEffectMode.OFF -> "已关闭"
        AudioEffectMode.SYSTEM -> "系统音效"
        AudioEffectMode.IRISONIC -> currentPreset?.name ?: "原声"
    }
    val description = when (mode) {
        AudioEffectMode.OFF -> "选择下方音效即可启用 Irisonic。"
        AudioEffectMode.SYSTEM -> "选择下方音效即可切换到 Irisonic。"
        AudioEffectMode.IRISONIC -> if (comparingOriginal) "仅旁路听感模式，响度可能不同。"
            else currentPreset?.description ?: "旁路听感音效"
    }
    Column(Modifier.fillMaxWidth().background(
        Brush.horizontalGradient(listOf(colors.accentSoft, colors.surfaceElevated)), EffectCardShape,
    ).border(0.5.dp, colors.accent.copy(alpha = 0.3f), EffectCardShape).padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Column(Modifier.weight(1f).semantics { liveRegion = LiveRegionMode.Polite }) {
                Text(if (mode == AudioEffectMode.IRISONIC) "当前听感 · 仅支持的 PCM" else "当前听感",
                    color = colors.textSecondary, style = MaterialTheme.typography.labelMedium)
                Text(currentName, Modifier.semantics { heading() }, color = colors.textPrimary,
                    style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                Text(description, color = colors.textSecondary, style = MaterialTheme.typography.bodySmall)
                currentPreset?.takeIf { mode == AudioEffectMode.IRISONIC }?.listeningDetail()?.let { detail ->
                    Text(detail, color = colors.accent, style = MaterialTheme.typography.labelSmall)
                }
            }
            ListeningWaveform()
        }
        if (mode == AudioEffectMode.IRISONIC && preset != null && preset.id != ORIGINAL_LISTENING_EFFECT_ID) {
            Row(Modifier.fillMaxWidth().selectableGroup(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                ListeningChoice("A · 音效", !comparingOriginal, Role.RadioButton, Modifier.weight(1f)) {
                    onCompareOriginal(false)
                }
                ListeningChoice("B · 原声", comparingOriginal, Role.RadioButton, Modifier.weight(1f)) {
                    onCompareOriginal(true)
                }
            }
            if (comparingOriginal) {
                Text("结束试听后恢复「${preset.name}」。",
                    color = colors.textSecondary, style = MaterialTheme.typography.bodySmall)
            } else {
                Text("原声对照仅旁路听感模式，响度可能不同。",
                    color = colors.textSecondary, style = MaterialTheme.typography.bodySmall)
            }
        }
    }
}

@Composable
private fun ListeningWaveform() {
    val accent = LocalLiquidColors.current.accent
    Canvas(Modifier.size(width = 44.dp, height = 32.dp)) {
        val amplitudes = listOf(0.20f, 0.52f, 0.32f, 0.84f, 0.55f, 0.36f, 0.21f)
        amplitudes.forEachIndexed { index, amplitude ->
            val x = size.width * (index + 0.5f) / amplitudes.size
            val halfHeight = size.height * amplitude / 2f
            drawLine(accent.copy(alpha = 0.65f), Offset(x, center.y - halfHeight),
                Offset(x, center.y + halfHeight), strokeWidth = 2.dp.toPx(), cap = StrokeCap.Round)
        }
    }
}

@Composable
private fun ListeningChoice(label: String, active: Boolean, choiceRole: Role, modifier: Modifier, onClick: () -> Unit) {
    val colors = LocalLiquidColors.current
    val highlight by animateFloatAsState(if (active) 1f else 0f, LiquidMotion.SpringSnappy, label = "listening_choice")
    Box(modifier.heightIn(min = 48.dp)
        .liquidPress(pressedScale = 0.96f, shape = CircleShape, onClick = onClick)
        .semantics { selected = active; role = choiceRole }
        .background(lerp(colors.chipBackground, colors.accentSoft, highlight.coerceIn(0f, 1f)), CircleShape)
        .border(0.5.dp, if (active) colors.accent.copy(alpha = 0.55f) else colors.separator, CircleShape)
        .padding(horizontal = 4.dp, vertical = 6.dp), contentAlignment = Alignment.Center) {
        Text(label, color = if (active) colors.accent else colors.textSecondary,
            style = MaterialTheme.typography.labelLarge, fontWeight = if (active) FontWeight.Bold else FontWeight.Medium)
    }
}

@Composable
private fun ListeningEffectCard(
    name: String, description: String, active: Boolean, detail: String? = null, onClick: () -> Unit,
) {
    val colors = LocalLiquidColors.current
    val highlight by animateFloatAsState(if (active) 1f else 0f, LiquidMotion.SpringSnappy, label = "effect_selection")
    val progress = highlight.coerceIn(0f, 1f)
    Row(Modifier.fillMaxWidth().heightIn(min = 56.dp)
        .liquidPress(pressedScale = 0.98f, shape = EffectCardShape, onClick = onClick)
        .semantics { selected = active; role = Role.RadioButton }
        .background(lerp(colors.surfaceElevated, colors.accentSoft, progress), EffectCardShape)
        .border(0.5.dp, lerp(colors.separator, colors.accent.copy(alpha = 0.60f), progress), EffectCardShape)
        .padding(horizontal = 14.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Column(Modifier.weight(1f)) {
            Text(name, color = if (active) colors.accent else colors.textPrimary,
                style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
            Text(description, color = colors.textSecondary, style = MaterialTheme.typography.bodySmall)
            if (detail != null) Text(detail, color = colors.accent, style = MaterialTheme.typography.labelSmall)
        }
        if (active) Icon(Icons.Rounded.Check, null, Modifier.size(19.dp), tint = colors.accent)
    }
}

@Composable
internal fun EffectToggle(label: String, checked: Boolean, enabled: Boolean = true, onToggle: (Boolean) -> Unit) {
    val colors = LocalLiquidColors.current
    val track = if (checked && enabled) colors.accent else colors.chipBackground
    val thumb by animateDpAsState(if (checked) 18.dp else 0.dp, LiquidMotion.springSnappy(), label = "effect_toggle_thumb")
    Row(Modifier.fillMaxWidth().heightIn(min = 48.dp)
        .semantics { role = Role.Switch; toggleableState = ToggleableState(checked) }
        .liquidPress(enabled = enabled, shape = EffectCardShape, pressedScale = 0.98f) { onToggle(!checked) },
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(label, Modifier.weight(1f), color = if (enabled) colors.textPrimary else colors.textTertiary,
            style = MaterialTheme.typography.titleSmall)
        Box(Modifier.size(44.dp, 26.dp).background(track, CircleShape).border(0.5.dp, colors.separator, CircleShape)
            .padding(3.dp), contentAlignment = Alignment.CenterStart) {
            Box(Modifier.offset(x = thumb.coerceIn(0.dp, 18.dp)).size(20.dp)
                .background(if (checked && enabled) colors.surface else colors.textSecondary, CircleShape))
        }
    }
}

@Composable
internal fun EffectAction(
    label: String, modifier: Modifier = Modifier, enabled: Boolean = true, destructive: Boolean = false, onClick: () -> Unit,
) {
    val colors = LocalLiquidColors.current
    val tint = when {
        !enabled -> colors.textTertiary
        destructive -> colors.destructive
        else -> colors.accent
    }
    Box(modifier.sizeIn(minWidth = 48.dp, minHeight = 48.dp).semantics { role = Role.Button }
        .liquidPress(enabled = enabled, shape = EffectCardShape, pressedScale = 0.96f, onClick = onClick)
        .padding(horizontal = 12.dp, vertical = 6.dp), contentAlignment = Alignment.Center) {
        Text(label, color = tint, style = MaterialTheme.typography.labelLarge)
    }
}
