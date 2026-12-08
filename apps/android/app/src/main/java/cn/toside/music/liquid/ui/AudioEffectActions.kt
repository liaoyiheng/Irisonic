package cn.toside.music.liquid.ui

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.media.audiofx.AudioEffect
import android.provider.Settings
import androidx.annotation.MainThread
import cn.toside.music.liquid.engine.AppLogger
import cn.toside.music.liquid.player.dsp.AudioEffectLiveBus
import cn.toside.music.liquid.player.dsp.AudioEffectMode
import cn.toside.music.liquid.player.dsp.AudioEffectPreset
import cn.toside.music.liquid.player.dsp.AudioEffectSettings
import cn.toside.music.liquid.player.dsp.PresetCategory
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.io.IOException
import java.util.UUID

private const val MAX_CUSTOM_PRESETS = 20
private const val UNSAVED_PRESET_ID = "custom"
private const val AUDIO_EFFECT_PERSIST_DEBOUNCE_MS = 220L
private const val MIUI_SOUND_PACKAGE = "com.miui.misound"

fun MainViewModel.updateAudioEffect(settings: AudioEffectSettings) = editAudioEffect(persistImmediately = false) {
    settings.copy(customPresets = it.customPresets)
}

fun MainViewModel.transformAudioEffect(transform: (AudioEffectSettings) -> AudioEffectSettings) =
    editAudioEffect(persistImmediately = false) { current ->
        transform(current.normalized()).copy(customPresets = current.customPresets)
    }

fun MainViewModel.selectAudioEffectPreset(preset: AudioEffectPreset) = editAudioEffect(persistImmediately = true) {
    it.withPreset(preset)
}

fun MainViewModel.saveCustomAudioEffectPreset(name: String) {
    val trimmedName = name.trim()
    if (trimmedName.isEmpty()) {
        showToast("请输入预设名称")
        return
    }
    editAudioEffect(persistImmediately = true, successMessage = "已保存音效预设「$trimmedName」") { current ->
        current.savePreset(trimmedName)
    }
}

private fun AudioEffectSettings.savePreset(name: String): AudioEffectSettings {
    val existing = customPresets.firstOrNull { it.name.equals(name, ignoreCase = true) }
    val preset = AudioEffectPreset(
        id = existing?.id ?: "custom_${UUID.randomUUID()}",
        name = name,
        category = PresetCategory.CUSTOM,
        bandGainsDb = bandGainsDb,
        bassBoost = bassBoost,
        vocalClarity = vocalClarity,
        isBuiltIn = false,
    )
    val presets = customPresets.filterNot { it.name.equals(name, ignoreCase = true) } + preset
    return copy(activePresetId = preset.id, customPresets = presets.takeLast(MAX_CUSTOM_PRESETS))
}

fun MainViewModel.deleteCustomAudioEffectPreset(presetId: String) = editAudioEffect(persistImmediately = true) { current ->
    if (current.customPresets.none { it.id == presetId }) return@editAudioEffect current
    current.copy(
        activePresetId = if (current.activePresetId == presetId) UNSAVED_PRESET_ID else current.activePresetId,
        customPresets = current.customPresets.filterNot { it.id == presetId },
    )
}

fun MainViewModel.resetAudioEffect() = editAudioEffect(persistImmediately = true) { current ->
    AudioEffectSettings(customPresets = current.customPresets).withMode(current.mode)
}

fun MainViewModel.activeAudioEffectLabel(settings: AudioEffectSettings): String? = when (settings.mode) {
    AudioEffectMode.OFF -> null
    AudioEffectMode.SYSTEM -> "系统音效模式"
    AudioEffectMode.IRISONIC -> "Irisonic 模式（仅支持的 PCM）"
}

@MainThread
private fun MainViewModel.editAudioEffect(
    persistImmediately: Boolean,
    successMessage: String? = null,
    transform: (AudioEffectSettings) -> AudioEffectSettings,
) {
    val store = app.settingsStore
    val current = AudioEffectLiveBus.live.value ?: store.settings.value.audioEffect
    val next = transform(current).normalized()
    AudioEffectLiveBus.publish(next)
    AudioEffectPersistScheduler.schedule(persistImmediately || next.mode != current.mode) {
        try {
            store.update { it.copy(audioEffect = next) }
            successMessage?.let(::showToast)
        } catch (error: IOException) {
            AppLogger.warn("AudioEffect", "音效设置保存失败 (${error.javaClass.simpleName})")
            if (AudioEffectLiveBus.live.value == next) showToast("音效设置保存失败")
        }
    }
}

@MainThread
private object AudioEffectPersistScheduler {
    // The live settings and the store are shared; also keep the final drag write across activity recreation.
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var debounceJob: Job? = null

    fun schedule(immediately: Boolean, persist: suspend () -> Unit) {
        debounceJob?.cancel()
        debounceJob = null
        if (immediately) {
            scope.launch { persist() }
            return
        }
        debounceJob = scope.launch {
            delay(AUDIO_EFFECT_PERSIST_DEBOUNCE_MS)
            debounceJob = null
            persist()
        }
    }
}

fun launchSystemAudioEffectPanel(context: Context, audioSessionId: Int): Boolean {
    if (audioSessionId > 0) {
        val panel = Intent(AudioEffect.ACTION_DISPLAY_AUDIO_EFFECT_CONTROL_PANEL).apply {
            putExtra(AudioEffect.EXTRA_AUDIO_SESSION, audioSessionId)
            putExtra(AudioEffect.EXTRA_PACKAGE_NAME, context.packageName)
            putExtra(AudioEffect.EXTRA_CONTENT_TYPE, AudioEffect.CONTENT_TYPE_MUSIC)
        }
        if (context.tryOpenAudioSettings(panel)) return true
    }
    // Launching by package also works when Android 11+ filters package manager queries.
    val miSound = context.packageManager.getLaunchIntentForPackage(MIUI_SOUND_PACKAGE)
        ?: Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER).setPackage(MIUI_SOUND_PACKAGE)
    if (context.tryOpenAudioSettings(miSound)) return true
    return context.tryOpenAudioSettings(Intent(Settings.ACTION_SOUND_SETTINGS))
}

private fun Context.tryOpenAudioSettings(intent: Intent): Boolean {
    if (this !is Activity) intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    return try {
        startActivity(intent)
        true
    } catch (_: ActivityNotFoundException) {
        false
    } catch (error: SecurityException) {
        AppLogger.warn("AudioEffect", "系统音效面板无法打开 (${error.javaClass.simpleName})")
        false
    }
}
