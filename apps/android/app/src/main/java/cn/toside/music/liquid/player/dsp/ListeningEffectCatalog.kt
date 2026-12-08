package cn.toside.music.liquid.player.dsp

import android.content.res.AssetManager
import cn.toside.music.liquid.engine.AppLogger
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.io.IOException

internal const val ORIGINAL_LISTENING_EFFECT_ID = "original"

@Serializable
data class ListeningEffectPreset(
    val id: String,
    val category: String,
    val name: String,
    val description: String,
    @SerialName("graphic_gains_db") val graphicGainsDb: List<Float>,
    @SerialName("stereo_width_ratio") val stereoWidthRatio: Float,
    val dynamics: ListeningDynamics = ListeningDynamics.NONE,
    val space: ListeningSpace = ListeningSpace.NONE,
)

@Serializable
enum class ListeningDynamics {
    @SerialName("none") NONE,
    @SerialName("voice") VOICE,
    @SerialName("speech") SPEECH,
    @SerialName("night") NIGHT,
}

@Serializable
enum class ListeningSpace {
    @SerialName("none") NONE,
    @SerialName("crossfeed") CROSSFEED,
    @SerialName("room") ROOM,
    @SerialName("hall") HALL,
}

@Serializable
private data class ListeningEffectsDocument(
    @SerialName("schema_version") val schemaVersion: Int,
    val effects: List<ListeningEffectPreset>,
)

private val listeningEffectsJson = Json { ignoreUnknownKeys = true }
private val effectCategories = setOf("original", "daily", "scene", "genre", "spatial", "legacy")

internal fun loadListeningEffects(assets: AssetManager): List<ListeningEffectPreset> = try {
    val text = assets.open("listening-effects.json").bufferedReader().use { it.readText() }
    parseListeningEffects(text)
} catch (error: IOException) {
    AppLogger.warn("AudioEffect", "无法读取听感音效：${error.message}")
    emptyList()
} catch (error: IllegalArgumentException) {
    AppLogger.warn("AudioEffect", "听感音效目录无效：${error.message}")
    emptyList()
}

internal fun parseListeningEffects(text: String): List<ListeningEffectPreset> {
    val document = listeningEffectsJson.decodeFromString<ListeningEffectsDocument>(text)
    val effects = document.effects
    require(document.schemaVersion == 2) { "Unsupported listening effect schema: ${document.schemaVersion}" }
    require(effects.distinctBy { it.id }.size == effects.size) { "Duplicate listening effect IDs" }
    require(effects.all {
        it.id.isNotBlank() && it.category in effectCategories && it.name.isNotBlank() &&
            it.description.isNotBlank() && it.graphicGainsDb.size == EQ_BAND_FREQUENCIES_HZ.size &&
            it.graphicGainsDb.all { gain -> gain in EQ_MIN_DB..EQ_MAX_DB } &&
            it.stereoWidthRatio.isFinite() && it.stereoWidthRatio > 0f
    }) { "Invalid listening effect" }
    val original = effects.firstOrNull { it.id == ORIGINAL_LISTENING_EFFECT_ID }
    require(original != null && original.category == "original" &&
        original.stereoWidthRatio == 1f && original.graphicGainsDb.all { it == 0f } &&
        original.dynamics == ListeningDynamics.NONE && original.space == ListeningSpace.NONE
    ) { "Missing neutral listening effect" }
    return effects
}
