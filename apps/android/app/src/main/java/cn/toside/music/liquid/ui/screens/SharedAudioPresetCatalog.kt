package cn.toside.music.liquid.ui.screens

import android.content.res.AssetManager
import cn.toside.music.liquid.engine.AppLogger
import cn.toside.music.liquid.player.dsp.EQ_BAND_LABELS
import cn.toside.music.liquid.player.dsp.EQ_MAX_DB
import cn.toside.music.liquid.player.dsp.EQ_MIN_DB
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.io.IOException

@Serializable
internal data class SharedAudioPreset(
    val id: String,
    val name: String,
    @SerialName("graphic_gains_db") val bandGainsDb: List<Float>,
)

@Serializable
private data class SharedAudioPresetCatalog(
    @SerialName("schema_version") val schemaVersion: Int,
    val presets: List<SharedAudioPreset>,
)

private val presetJson = Json { ignoreUnknownKeys = true }

internal fun loadSharedAudioPresets(assets: AssetManager): List<SharedAudioPreset> = try {
    val text = assets.open("presets.json").bufferedReader().use { it.readText() }
    val catalog = presetJson.decodeFromString<SharedAudioPresetCatalog>(text)
    require(catalog.schemaVersion == 1) { "Unsupported preset schema: ${catalog.schemaVersion}" }
    require(catalog.presets.map { it.id }.toSet().size == catalog.presets.size) { "Duplicate preset IDs" }
    require(catalog.presets.all { preset ->
        preset.id.startsWith("irisonic_") && preset.name.isNotBlank() &&
            preset.bandGainsDb.size == EQ_BAND_LABELS.size &&
            preset.bandGainsDb.all { it in EQ_MIN_DB..EQ_MAX_DB }
    }) { "Invalid shared audio preset" }
    catalog.presets
} catch (error: IOException) {
    AppLogger.warn("AudioEffect", "无法读取共享调音预设：${error.message}")
    emptyList()
} catch (error: IllegalArgumentException) {
    AppLogger.warn("AudioEffect", "共享调音预设无效：${error.message}")
    emptyList()
}
