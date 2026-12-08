package cn.toside.music.liquid.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import cn.toside.music.liquid.player.dsp.*
import cn.toside.music.liquid.ui.components.LiquidSegmentedControl
import cn.toside.music.liquid.ui.components.liquidPress
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import cn.toside.music.liquid.ui.theme.tabularNums
import kotlin.math.roundToInt

private val presetTabs = listOf("基础", "曲风", "我的预设")
private val presetTileShape = RoundedCornerShape(12.dp)
private const val EQ_STEP_DB = 0.5f

@Composable
internal fun ManualEqualizerPage(
    settings: AudioEffectSettings,
    sharedPresets: List<SharedAudioPreset>,
    portablePreset: PortableEqPresetUi,
    onTransform: ((AudioEffectSettings) -> AudioEffectSettings) -> Unit,
    onSelectPreset: (AudioEffectPreset) -> Unit,
    onSavePreset: (String) -> Unit,
    onDeletePreset: (String) -> Unit,
) {
    val colors = LocalLiquidColors.current
    var showSaveDialog by rememberSaveable { mutableStateOf(false) }
    var presetToDelete by rememberSaveable { mutableStateOf<String?>(null) }
    EffectGroupedCard(Modifier.padding(horizontal = 14.dp, vertical = 6.dp)) {
        EffectToggle("手动均衡器", settings.manualEqEnabled) { checked ->
            onTransform { it.copy(manualEqEnabled = checked) }
        }
        Text(if (settings.manualEqEnabled && settings.mode == AudioEffectMode.IRISONIC)
            "手动调音可与听感音效叠加。" else "可编辑和导入；需开启手动均衡器并选择 Irisonic 模式才会应用。",
            Modifier.padding(bottom = 8.dp), color = colors.textSecondary, style = MaterialTheme.typography.bodySmall)
    }
    EqualizerSection(settings, onTransform)
    EffectGroupedCard(Modifier.padding(horizontal = 14.dp, vertical = 6.dp)) {
        PreampControls(settings.preampDb) { gain -> onTransform { it.copy(preampDb = gain).asCustom() } }
        HorizontalDivider(color = colors.separator)
        IosEffectSliderRow("低音增强", settings.bassBoost, true) { value ->
            onTransform { it.copy(bassBoost = value).asCustom() }
        }
        HorizontalDivider(color = colors.separator)
        IosEffectSliderRow("人声清晰", settings.vocalClarity, true) { value ->
            onTransform { it.copy(vocalClarity = value).asCustom() }
        }
    }
    ManualPresetSection(settings, sharedPresets, onTransform, onSelectPreset, { presetToDelete = it }) {
        showSaveDialog = true
    }
    ParametricEqSection(settings, onTransform)
    EqPresetFileSection(portablePreset)

    if (showSaveDialog) SaveAudioPresetDialog(onCancel = { showSaveDialog = false }) { name ->
        onSavePreset(name)
        showSaveDialog = false
    }
    settings.customPresets.find { it.id == presetToDelete }?.let { preset ->
        DeleteAudioPresetDialog(preset.name, onCancel = { presetToDelete = null }) {
            onDeletePreset(preset.id)
            presetToDelete = null
        }
    }
}

@Composable
private fun PreampControls(value: Float, onChange: (Float) -> Unit) {
    val colors = LocalLiquidColors.current
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text("前置增益", color = colors.textPrimary, style = MaterialTheme.typography.titleSmall)
            Text(decibelLabel(value), color = colors.textSecondary, style = MaterialTheme.typography.bodySmall.tabularNums())
        }
        EffectAction("−", Modifier.semantics { contentDescription = "降低前置增益 0.5 分贝" }, enabled = value > EQ_MIN_DB) {
            onChange((value - EQ_STEP_DB).coerceAtLeast(EQ_MIN_DB))
        }
        EffectAction("+", Modifier.semantics { contentDescription = "提高前置增益 0.5 分贝" }, enabled = value < EQ_MAX_DB) {
            onChange((value + EQ_STEP_DB).coerceAtMost(EQ_MAX_DB))
        }
    }
}

@Composable
private fun ManualPresetSection(
    settings: AudioEffectSettings, sharedPresets: List<SharedAudioPreset>,
    onTransform: ((AudioEffectSettings) -> AudioEffectSettings) -> Unit,
    onSelect: (AudioEffectPreset) -> Unit, onDelete: (String) -> Unit, onSave: () -> Unit,
) {
    var tab by rememberSaveable { mutableIntStateOf(0) }
    val legacy = remember { BuiltInAudioPresets.all.filter { it.id != "off" } }
    Column {
        EffectSectionHeader("均衡器预设")
        EffectGroupedCard(Modifier.padding(12.dp)) {
            LiquidSegmentedControl(presetTabs, tab, { tab = it }, Modifier.fillMaxWidth().selectableGroup())
            Spacer(Modifier.height(10.dp))
            when (tab) {
                0 -> {
                    val tiles = sharedPresets.map { Triple(it.id, it.name) {
                        onTransform { current -> current.copy(activePresetId = it.id, bandGainsDb = it.bandGainsDb) }
                    } } + legacy.filter { it.category == PresetCategory.SCENE }.map { preset ->
                        val label = if (preset.id == "cinema") "影院曲线" else preset.name
                        Triple(preset.id, label) { onSelect(preset) }
                    }
                    PresetGrid(settings.activePresetId, tiles)
                }
                1 -> PresetGrid(settings.activePresetId, legacy.filter { it.category == PresetCategory.GENRE }.map { preset ->
                    Triple(preset.id, preset.name) { onSelect(preset) }
                })
                else -> CustomPresetsList(settings, onSelect, onDelete, onSave)
            }
        }
    }
}

@Composable
private fun PresetGrid(activeId: String, tiles: List<Triple<String, String, () -> Unit>>) {
    val colors = LocalLiquidColors.current
    Column(Modifier.selectableGroup(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        tiles.chunked(3).forEach { rowTiles ->
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(7.dp)) {
                rowTiles.forEach { (id, label, onClick) ->
                    val active = id == activeId
                    Box(Modifier.weight(1f).heightIn(min = 48.dp)
                        .liquidPress(shape = presetTileShape, pressedScale = 0.96f, onClick = onClick)
                        .semantics { selected = active; role = Role.RadioButton }
                        .background(if (active) colors.accentSoft else colors.chipBackground, presetTileShape)
                        .padding(horizontal = 6.dp, vertical = 6.dp), contentAlignment = Alignment.Center) {
                        Text(label, color = if (active) colors.accent else colors.textPrimary,
                            style = MaterialTheme.typography.bodySmall, textAlign = TextAlign.Center,
                            fontWeight = if (active) FontWeight.Bold else FontWeight.Medium)
                    }
                }
                repeat(3 - rowTiles.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

@Composable
private fun CustomPresetsList(settings: AudioEffectSettings, onSelect: (AudioEffectPreset) -> Unit,
    onDelete: (String) -> Unit, onSave: () -> Unit,
) {
    val colors = LocalLiquidColors.current
    if (settings.customPresets.isEmpty()) {
        Text("暂无自定义预设，调好参数后可保存复用。", Modifier.padding(vertical = 10.dp),
            color = colors.textSecondary, style = MaterialTheme.typography.bodySmall)
    }
    Column(Modifier.selectableGroup()) {
        settings.customPresets.forEach { preset ->
            val active = preset.id == settings.activePresetId
            Row(verticalAlignment = Alignment.CenterVertically) {
                Row(Modifier.weight(1f).heightIn(min = 48.dp)
                    .liquidPress(shape = presetTileShape) { onSelect(preset) }
                    .semantics { selected = active; role = Role.RadioButton }.padding(horizontal = 8.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(preset.name, Modifier.weight(1f), color = if (active) colors.accent else colors.textPrimary,
                        style = MaterialTheme.typography.bodyMedium)
                    if (active) Icon(Icons.Rounded.Check, null, Modifier.size(18.dp), tint = colors.accent)
                }
                Box(Modifier.size(48.dp).semantics { role = Role.Button }
                    .liquidPress { onDelete(preset.id) }, contentAlignment = Alignment.Center) {
                    Icon(Icons.Rounded.Close, "删除预设 ${preset.name}", Modifier.size(17.dp), tint = colors.textSecondary)
                }
            }
            HorizontalDivider(color = colors.separator)
        }
    }
    EffectAction("+ 保存当前调音", Modifier.fillMaxWidth(), onClick = onSave)
}

@Composable
private fun EqualizerSection(settings: AudioEffectSettings, onTransform: ((AudioEffectSettings) -> AudioEffectSettings) -> Unit) {
    val colors = LocalLiquidColors.current
    var scrub by remember { mutableStateOf<Pair<Int, Float>?>(null) }
    val activeBand = scrub?.first ?: -1
    fun displayedGain(index: Int) = scrub?.takeIf { it.first == index }?.second ?: settings.bandGainsDb[index]
    val gains = EQ_BAND_LABELS.indices.map(::displayedGain)
    fun change(index: Int, requested: Float) {
        val value = (requested.coerceIn(EQ_MIN_DB, EQ_MAX_DB) / EQ_STEP_DB).roundToInt() * EQ_STEP_DB
        val previous = displayedGain(index)
        scrub = index to value
        if (value == previous) return
        onTransform { current ->
            val updated = current.bandGainsDb.toMutableList().apply { set(index, value) }
            current.copy(bandGainsDb = updated).asCustom()
        }
    }
    val readout = when {
        activeBand >= 0 -> "${bandFrequencyReadout(activeBand)} · ${decibelLabel(gains[activeBand])}"
        gains.all { it == 0f } -> "平直"
        else -> "±12 dB"
    }
    Column {
        EffectSectionHeader("10 段均衡器") {
            Text(readout, Modifier.background(if (activeBand >= 0) colors.accentSoft else colors.chipBackground, CircleShape)
                .padding(horizontal = 9.dp, vertical = 3.dp),
                color = if (activeBand >= 0) colors.accent else colors.textSecondary,
                style = MaterialTheme.typography.labelSmall.tabularNums())
        }
        EffectGroupedCard(Modifier.padding(start = 6.dp, end = 12.dp, top = 14.dp, bottom = 12.dp)) {
            AudioEffectEqPlot(gains, activeBand, enabled = true, onBandChange = ::change, onBandEnd = { scrub = null })
        }
    }
}

@Composable
private fun EqPresetFileSection(preset: PortableEqPresetUi) {
    val colors = LocalLiquidColors.current
    Column {
        EffectSectionHeader("均衡器预设文件")
        EffectGroupedCard(Modifier.padding(12.dp)) {
            Text("JSON 仅包含前置增益和均衡器参数；导入会替换当前参数，不会启用均衡器或保存到「我的预设」。",
                color = colors.textSecondary, style = MaterialTheme.typography.bodySmall)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                EffectAction("导入 JSON", enabled = !preset.busy, onClick = preset.importPreset)
                EffectAction("导出 JSON", enabled = !preset.busy, onClick = preset.exportPreset)
            }
            val message = if (preset.busy) "正在处理预设文件…" else preset.feedback
            if (message != null) Text(message, Modifier.semantics { liveRegion = LiveRegionMode.Polite },
                color = if (!preset.busy && preset.isError) colors.destructive else colors.textSecondary,
                style = MaterialTheme.typography.bodySmall)
        }
    }
}

@Composable
private fun SaveAudioPresetDialog(onCancel: () -> Unit, onSave: (String) -> Unit) {
    var name by rememberSaveable { mutableStateOf("") }
    LiquidEffectDialog(
        title = "保存当前调音",
        onDismiss = onCancel,
        actions = {
            EffectAction("取消", onClick = onCancel)
            EffectAction("保存", enabled = name.isNotBlank()) { onSave(name.trim()) }
        },
    ) {
        EffectTextInput("预设名称", name) { name = it }
    }
}

@Composable
private fun DeleteAudioPresetDialog(name: String, onCancel: () -> Unit, onDelete: () -> Unit) {
    val colors = LocalLiquidColors.current
    LiquidEffectDialog(
        title = "删除预设",
        onDismiss = onCancel,
        actions = {
            EffectAction("取消", onClick = onCancel)
            EffectAction("删除", destructive = true, onClick = onDelete)
        },
    ) {
        Text("确定删除预设“$name”吗？", color = colors.textSecondary, style = MaterialTheme.typography.bodyMedium)
    }
}
