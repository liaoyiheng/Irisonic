package cn.toside.music.liquid.ui.screens

import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import cn.toside.music.liquid.player.dsp.AudioEffectSettings
import cn.toside.music.liquid.player.dsp.AutoEqParseException
import cn.toside.music.liquid.player.dsp.AutoEqProfileParser
import cn.toside.music.liquid.player.dsp.EQ_MAX_DB
import cn.toside.music.liquid.player.dsp.EQ_MIN_DB
import cn.toside.music.liquid.player.dsp.HeadphoneCompensation
import cn.toside.music.liquid.player.dsp.LoudnessMode
import cn.toside.music.liquid.player.dsp.MAX_PARAMETRIC_EQ_BANDS
import cn.toside.music.liquid.player.dsp.ParametricEqBand
import cn.toside.music.liquid.player.dsp.ParametricEqType
import cn.toside.music.liquid.player.dsp.toHeadphoneCompensation
import cn.toside.music.liquid.ui.components.LiquidSegmentedControl
import cn.toside.music.liquid.ui.theme.LocalLiquidColors
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.CodingErrorAction
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private const val MAX_AUTO_EQ_BYTES = 64 * 1024
private const val NEW_BAND = -1
private val frequencyRange = 10.0..24_000.0
private val gainRange = EQ_MIN_DB.toDouble()..EQ_MAX_DB.toDouble()
private val qRange = 0.1..20.0
private val filterLabels = listOf("峰值", "低架", "高架")
private val defaultBand = ParametricEqBand(ParametricEqType.PEAK, 1_000f, 0f, 1f)

internal data class AutoEqImportUi(val busy: Boolean, val error: String?, val open: () -> Unit)

private object OpenLocalAutoEqDocument : ActivityResultContracts.OpenDocument() {
    override fun createIntent(context: Context, input: Array<String>): Intent =
        super.createIntent(context, input).putExtra(Intent.EXTRA_LOCAL_ONLY, true)
}

// Keep the picker and import job above the lazy list so scrolling does not unregister or cancel them.
@Composable
internal fun rememberAutoEqImport(
    onTransform: ((AudioEffectSettings) -> AudioEffectSettings) -> Unit,
): AutoEqImportUi {
    val resolver = LocalContext.current.contentResolver
    val scope = rememberCoroutineScope()
    val transform by rememberUpdatedState(onTransform)
    var busy by remember { mutableStateOf(false) }
    var error by rememberSaveable { mutableStateOf<String?>(null) }
    val picker = rememberLauncherForActivityResult(OpenLocalAutoEqDocument) { uri ->
        if (uri != null && !busy) {
            busy = true
            error = null
            scope.launch {
                try {
                    val profile = withContext(Dispatchers.IO) { readAutoEqProfile(resolver, uri) }
                    transform { it.copy(headphoneCompensation = profile) }
                } catch (failure: AutoEqParseException) {
                    error = "AutoEq 解析失败：${failure.message}"
                } catch (_: CharacterCodingException) {
                    error = "文件不是有效的 UTF-8 文本。"
                } catch (_: SecurityException) {
                    error = "无法访问所选文件。"
                } catch (failure: IOException) {
                    error = failure.message ?: "无法读取所选文件。"
                } finally {
                    busy = false
                }
            }
        }
    }
    return AutoEqImportUi(busy, error) { picker.launch(arrayOf("*/*")) }
}

private fun readAutoEqProfile(resolver: ContentResolver, uri: Uri): HeadphoneCompensation {
    val bytes = ByteArray(MAX_AUTO_EQ_BYTES + 1)
    var size = 0
    resolver.openInputStream(uri)?.use { input ->
        while (size < bytes.size) {
            val count = input.read(bytes, size, bytes.size - size)
            if (count == -1) break
            size += count
        }
    } ?: throw IOException("无法打开所选文件。")
    if (size > MAX_AUTO_EQ_BYTES) throw IOException("AutoEq 文件不得超过 64 KiB。")
    val text = Charsets.UTF_8.newDecoder()
        .onMalformedInput(CodingErrorAction.REPORT)
        .onUnmappableCharacter(CodingErrorAction.REPORT)
        .decode(ByteBuffer.wrap(bytes, 0, size)).toString()
    val profile = AutoEqProfileParser.parse(text)
    val name = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
        val column = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
        if (column >= 0 && cursor.moveToFirst()) cursor.getString(column) else null
    }
    return profile.toHeadphoneCompensation(name?.takeIf { it.isNotBlank() } ?: "AutoEq").copy(enabled = false)
}

@Composable
internal fun ParametricEqSection(
    settings: AudioEffectSettings,
    onTransform: ((AudioEffectSettings) -> AudioEffectSettings) -> Unit,
) {
    val colors = LocalLiquidColors.current
    val bands = settings.parametricBands
    var editingIndex by rememberSaveable { mutableStateOf<Int?>(null) }
    Column {
        EffectSectionHeader("参数均衡器（${bands.size}/$MAX_PARAMETRIC_EQ_BANDS）")
        EffectGroupedCard(Modifier.padding(12.dp)) {
            Text("设定仅用于支持的 PCM；超出当前采样率有效范围的频段将跳过。",
                color = colors.textSecondary, style = MaterialTheme.typography.bodySmall)
            bands.forEachIndexed { index, band ->
                val label = filterLabels[band.type.ordinal]
                EffectAction("编辑 ${index + 1}. $label · ${band.frequencyHz} Hz · ${decibelLabel(band.gainDb)} · Q ${band.q}" +
                    if (band.enabled) "" else " · 已关闭", Modifier.fillMaxWidth()) { editingIndex = index }
            }
            EffectAction("添加滤波段", enabled = bands.size < MAX_PARAMETRIC_EQ_BANDS) { editingIndex = NEW_BAND }
        }
    }
    val index = editingIndex ?: return
    val original = if (index == NEW_BAND) defaultBand else bands.getOrNull(index) ?: return
    ParametricBandDialog(original, isNew = index == NEW_BAND, onDismiss = { editingIndex = null }) { updated ->
        onTransform { current -> current.updateParametricBand(index, original, updated) }
        editingIndex = null
    }
}

private fun AudioEffectSettings.updateParametricBand(
    index: Int,
    original: ParametricEqBand,
    updated: ParametricEqBand?,
): AudioEffectSettings {
    val next = parametricBands.toMutableList()
    if (index == NEW_BAND) {
        if (updated == null || next.size >= MAX_PARAMETRIC_EQ_BANDS) return this
        next.add(updated)
    } else {
        if (next.getOrNull(index) != original) return this
        if (updated == null) next.removeAt(index) else next[index] = updated
    }
    return copy(parametricBands = next).asCustom()
}

@Composable
internal fun PlaybackToolsPage(
    settings: AudioEffectSettings,
    autoEqImport: AutoEqImportUi,
    onTransform: ((AudioEffectSettings) -> AudioEffectSettings) -> Unit,
) {
    val colors = LocalLiquidColors.current
    Text("播放工具可独立使用，不受手动均衡器开关影响。应用内处理仅在 Irisonic 模式下生效。",
        color = colors.textSecondary, style = MaterialTheme.typography.bodySmall)
    Column {
        EffectSectionHeader("音量与动态")
        EffectGroupedCard(Modifier.padding(14.dp)) {
            Text("音量平衡", color = colors.textPrimary, style = MaterialTheme.typography.titleSmall)
            Spacer(Modifier.height(6.dp))
            LiquidSegmentedControl(listOf("关闭", "曲目", "专辑"), settings.loudnessMode.ordinal, { index ->
                onTransform { it.copy(loudnessMode = LoudnessMode.entries[index]) }
            }, Modifier.fillMaxWidth())
            Text("优先使用 ReplayGain 标签；无可用标签时，可对本地或已下载文件做整首测量。没有可靠数据时不补偿。",
                Modifier.padding(vertical = 8.dp), color = colors.textSecondary, style = MaterialTheme.typography.bodySmall)
            HorizontalDivider(color = colors.separator)
            EffectToggle("夜间压缩", settings.nightCompressionEnabled) { enabled ->
                onTransform { it.copy(nightCompressionEnabled = enabled) }
            }
            Text("缩小一首歌内轻声和响声的差距；不改变曲目间的音量平衡。",
                color = colors.textSecondary, style = MaterialTheme.typography.bodySmall)
        }
    }
    Column {
        EffectSectionHeader("AutoEq")
        EffectGroupedCard(Modifier.padding(horizontal = 14.dp, vertical = 6.dp)) {
            HeadphoneCompensationControls(settings.headphoneCompensation, autoEqImport) { enabled ->
                onTransform { current ->
                    current.copy(headphoneCompensation = current.headphoneCompensation.copy(enabled = enabled))
                }
            }
        }
    }
    Column {
        EffectSectionHeader("兼容调音")
        EffectGroupedCard(Modifier.padding(horizontal = 14.dp, vertical = 6.dp)) {
            IosEffectSliderRow("双声道宽度（旧版）", settings.spatialWidth, true) { width ->
                onTransform { it.copy(spatialWidth = width) }
            }
            Text("保留旧版宽度设置，与听感音效分开；0% 为关闭。不添加混响。",
                Modifier.padding(bottom = 8.dp), color = colors.textSecondary, style = MaterialTheme.typography.bodySmall)
        }
    }
}

@Composable
private fun HeadphoneCompensationControls(
    profile: HeadphoneCompensation,
    importer: AutoEqImportUi,
    onToggle: (Boolean) -> Unit,
) {
    val colors = LocalLiquidColors.current
    val hasProfile = profile.name.isNotBlank()
    Column {
        EffectToggle("耳机补偿", profile.enabled, hasProfile && !importer.busy, onToggle)
        val summary = if (hasProfile) {
            "${profile.name} · ${profile.bands.size} 段 · 前置增益 ${decibelLabel(profile.preampDb)}"
        } else {
            "尚未导入 AutoEq 配置。"
        }
        Text(summary, color = colors.textSecondary, style = MaterialTheme.typography.bodySmall)
        Text("导入的配置默认关闭，可单独开启。", color = colors.textSecondary,
            style = MaterialTheme.typography.bodySmall)
        val actionLabel = when {
            importer.busy -> "正在读取…"
            hasProfile -> "替换 AutoEq 文件"
            else -> "导入 AutoEq 文件"
        }
        EffectAction(actionLabel, enabled = !importer.busy, onClick = importer.open)
        importer.error?.let { message ->
            Text(message, Modifier.semantics { liveRegion = LiveRegionMode.Polite },
                color = colors.destructive, style = MaterialTheme.typography.bodySmall)
        }
    }
}

@Composable
private fun ParametricBandDialog(
    original: ParametricEqBand,
    isNew: Boolean,
    onDismiss: () -> Unit,
    onSave: (ParametricEqBand?) -> Unit,
) {
    var typeIndex by rememberSaveable(original) { mutableIntStateOf(original.type.ordinal) }
    var frequency by rememberSaveable(original) { mutableStateOf(original.frequencyHz.toString()) }
    var gain by rememberSaveable(original) { mutableStateOf(original.gainDb.toString()) }
    var q by rememberSaveable(original) { mutableStateOf(original.q.toString()) }
    var enabled by rememberSaveable(original) { mutableStateOf(original.enabled) }
    val frequencyValue = frequency.toDoubleOrNull()?.takeIf { it in frequencyRange }
    val gainValue = gain.toDoubleOrNull()?.takeIf { it in gainRange }
    val qValue = q.toDoubleOrNull()?.takeIf { it in qRange }
    val updated = if (frequencyValue != null && gainValue != null && qValue != null) {
        ParametricEqBand(ParametricEqType.entries[typeIndex], frequencyValue.toFloat(), gainValue.toFloat(), qValue.toFloat(), enabled)
    } else null
    LiquidEffectDialog(
        title = if (isNew) "添加滤波段" else "编辑滤波段",
        onDismiss = onDismiss,
        actions = {
            if (!isNew) EffectAction("移除", destructive = true) { onSave(null) }
            EffectAction("取消", onClick = onDismiss)
            EffectAction("保存", enabled = updated != null) { updated?.let(onSave) }
        },
    ) {
        LiquidSegmentedControl(filterLabels, typeIndex, { typeIndex = it }, Modifier.fillMaxWidth())
        BandNumberField("中心频率 Fc（10–24000 Hz）", frequency, frequencyValue != null) { frequency = it }
        BandNumberField("增益（−12 至 +12 dB）", gain, gainValue != null, KeyboardType.Ascii) { gain = it }
        BandNumberField("Q（0.1–20）", q, qValue != null) { q = it }
        EffectToggle("启用此滤波段", enabled) { enabled = it }
    }
}

@Composable
private fun BandNumberField(
    label: String, value: String, valid: Boolean, keyboardType: KeyboardType = KeyboardType.Decimal,
    onChange: (String) -> Unit,
) {
    EffectTextInput(label, value, keyboardOptions = KeyboardOptions(keyboardType = keyboardType),
        errorMessage = if (valid) null else "请输入范围内的数值", onValueChange = onChange)
}
