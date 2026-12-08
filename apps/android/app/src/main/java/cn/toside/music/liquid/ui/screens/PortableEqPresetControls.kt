package cn.toside.music.liquid.ui.screens

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ContentResolver
import android.content.Intent
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import cn.toside.music.liquid.player.dsp.AudioEffectSettings
import cn.toside.music.liquid.player.dsp.PortableEqPreset
import java.io.IOException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

internal data class PortableEqPresetUi(
    val busy: Boolean,
    val feedback: String?,
    val isError: Boolean,
    val importPreset: () -> Unit,
    val exportPreset: () -> Unit,
)

private enum class PresetFileAction(val intentAction: String, val failure: String) {
    IMPORT(Intent.ACTION_OPEN_DOCUMENT, "无法读取所选文件。"),
    EXPORT(Intent.ACTION_CREATE_DOCUMENT, "无法写入所选文件。"),
}

// Keep the picker and I/O scope at sheet level, independent of the lazy item's lifecycle.
@Composable
internal fun rememberPortableEqPresetUi(
    settings: AudioEffectSettings,
    onTransform: ((AudioEffectSettings) -> AudioEffectSettings) -> Unit,
): PortableEqPresetUi {
    val resolver = LocalContext.current.contentResolver
    val scope = rememberCoroutineScope()
    val transform by rememberUpdatedState(onTransform)
    val currentSettings by rememberUpdatedState(settings)
    var pendingAction by rememberSaveable { mutableStateOf<PresetFileAction?>(null) }
    var working by remember { mutableStateOf(false) }
    var feedback by rememberSaveable { mutableStateOf<String?>(null) }
    var isError by rememberSaveable { mutableStateOf(false) }
    fun report(message: String, error: Boolean = true) {
        feedback = message
        isError = error
    }

    val contract = remember { ActivityResultContracts.StartActivityForResult() }
    val picker = rememberLauncherForActivityResult(contract) { result ->
        val action = pendingAction
        pendingAction = null
        if (action == null || result.resultCode != Activity.RESULT_OK || working) return@rememberLauncherForActivityResult
        val uri = result.data?.data
        if (uri == null) {
            report(action.failure)
            return@rememberLauncherForActivityResult
        }
        working = true
        val snapshot = currentSettings
        scope.launch {
            try {
                when (action) {
                    PresetFileAction.IMPORT -> {
                        val preset = withContext(Dispatchers.IO) { readPortableEqPreset(resolver, uri) }
                        transform { current ->
                            current.copy(
                                preampDb = preset.preampDb,
                                bandGainsDb = preset.graphicGainsDb,
                                parametricBands = preset.parametricBands,
                            ).asCustom()
                        }
                        report("已应用均衡器预设。", error = false)
                    }
                    PresetFileAction.EXPORT -> {
                        withContext(Dispatchers.IO) { writePortableEqPreset(resolver, uri, snapshot) }
                        report("已导出均衡器预设。", error = false)
                    }
                }
            } catch (failure: InvalidPresetDocument) {
                report(failure.userMessage)
            } catch (_: IOException) {
                report(action.failure)
            } catch (_: SecurityException) {
                report(action.failure)
            } catch (_: IllegalArgumentException) {
                report(action.failure)
            } finally {
                working = false
            }
        }
    }
    fun open(action: PresetFileAction) {
        if (pendingAction != null || working) return
        pendingAction = action
        try {
            picker.launch(action.documentIntent())
        } catch (_: ActivityNotFoundException) {
            pendingAction = null
            report("系统没有可用的文件选择器。")
        } catch (_: SecurityException) {
            pendingAction = null
            report("无法打开系统文件选择器。")
        }
    }
    return PortableEqPresetUi(working || pendingAction != null, feedback, isError,
        { open(PresetFileAction.IMPORT) }, { open(PresetFileAction.EXPORT) })
}

private fun PresetFileAction.documentIntent() = Intent(intentAction).apply {
    addCategory(Intent.CATEGORY_OPENABLE)
    putExtra(Intent.EXTRA_LOCAL_ONLY, true)
    if (this@documentIntent == PresetFileAction.EXPORT) {
        type = "application/json"
        putExtra(Intent.EXTRA_TITLE, "irisonic-eq-preset.json")
    } else {
        // Local providers may classify .json as plain text or a generic binary file.
        type = "*/*"
    }
}

private class InvalidPresetDocument(val userMessage: String) : IOException()

private fun readPortableEqPreset(resolver: ContentResolver, uri: Uri): PortableEqPreset {
    val bytes = ByteArray(PortableEqPreset.MAX_BYTES + 1)
    var size = 0
    val stream = resolver.openInputStream(uri) ?: throw IOException()
    stream.use { input ->
        while (size < bytes.size) {
            val count = input.read(bytes, size, bytes.size - size)
            if (count < 0) break
            if (count == 0) throw IOException()
            size += count
        }
    }
    if (size > PortableEqPreset.MAX_BYTES) throw InvalidPresetDocument("预设文件不得超过 64 KiB。")
    return PortableEqPreset.decode(bytes.copyOf(size))
        ?: throw InvalidPresetDocument("文件不是有效的 Irisonic 均衡器预设 JSON。")
}

private fun writePortableEqPreset(resolver: ContentResolver, uri: Uri, settings: AudioEffectSettings) {
    val bytes = PortableEqPreset.encode(PortableEqPreset(
        name = "Irisonic 均衡器预设",
        preampDb = settings.preampDb,
        graphicGainsDb = settings.bandGainsDb,
        parametricBands = settings.parametricBands,
    )) ?: throw InvalidPresetDocument("当前均衡器设置无法导出。")
    val stream = resolver.openOutputStream(uri, "wt") ?: throw IOException()
    stream.use { it.write(bytes) }
}
