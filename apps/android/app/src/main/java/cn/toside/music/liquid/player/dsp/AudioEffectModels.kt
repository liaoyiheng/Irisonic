package cn.toside.music.liquid.player.dsp

import kotlinx.serialization.Serializable
import kotlinx.serialization.Transient
import kotlin.math.sqrt

val EQ_BAND_FREQUENCIES_HZ = intArrayOf(31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000)
val EQ_BAND_LABELS = listOf("31", "62", "125", "250", "500", "1K", "2K", "4K", "8K", "16K")
const val EQ_MIN_DB = -12f
const val EQ_MAX_DB = 12f
private const val EQ_BAND_COUNT = 10
internal const val MAX_PARAMETRIC_EQ_BANDS = 20
internal val GRAPHIC_EQ_Q = sqrt(2f)

@Serializable
enum class PresetCategory { SCENE, GENRE, CUSTOM }

@Serializable
data class AudioEffectPreset(
    val id: String,
    val name: String,
    val category: PresetCategory,
    val bandGainsDb: List<Float>,
    val bassBoost: Float = 0f,
    val vocalClarity: Float = 0f,
    val spatialWidth: Float = 0f,
    val isBuiltIn: Boolean = true,
)

@Serializable
enum class AudioEffectMode { OFF, SYSTEM, IRISONIC }

@Serializable
enum class LoudnessMode { OFF, TRACK, ALBUM }

@Serializable
data class AudioEffectSettings(
    val enabled: Boolean = false,
    val activePresetId: String = "off",
    val bandGainsDb: List<Float> = List(EQ_BAND_COUNT) { 0f },
    val bassBoost: Float = 0f,
    val vocalClarity: Float = 0f,
    val spatialWidth: Float = 0f,
    val preampDb: Float = 0f,
    val customPresets: List<AudioEffectPreset> = emptyList(),
    // Serialization uses this default only for legacy settings that have no mode.
    val mode: AudioEffectMode = if (enabled) AudioEffectMode.IRISONIC else AudioEffectMode.OFF,
    val parametricBands: List<ParametricEqBand> = emptyList(),
    val headphoneCompensation: HeadphoneCompensation = HeadphoneCompensation(),
    val nightCompressionEnabled: Boolean = false,
    val loudnessMode: LoudnessMode = LoudnessMode.OFF,
    // Old persisted settings have only the enabled alias; copies and mode changes keep this toggle.
    val manualEqEnabled: Boolean = enabled,
    val listeningEffectId: String = ORIGINAL_LISTENING_EFFECT_ID,
    @Transient internal val replayGain: ReplayGainSelection? = null,
    @Transient internal val resolvedListeningEffect: ListeningEffectPreset? = null,
) {
    fun withMode(mode: AudioEffectMode): AudioEffectSettings = copy(
        mode = mode,
        enabled = mode == AudioEffectMode.IRISONIC,
    )

    fun normalized(): AudioEffectSettings = copy(
        enabled = mode == AudioEffectMode.IRISONIC,
        bandGainsDb = List(EQ_BAND_COUNT) { index ->
            (bandGainsDb.getOrNull(index) ?: 0f).clampControl(EQ_MIN_DB, EQ_MAX_DB)
        },
        bassBoost = bassBoost.clampControl(0f, 1f),
        vocalClarity = vocalClarity.clampControl(0f, 1f),
        spatialWidth = spatialWidth.clampControl(0f, 1f),
        preampDb = preampDb.clampControl(EQ_MIN_DB, EQ_MAX_DB),
        parametricBands = parametricBands.take(MAX_PARAMETRIC_EQ_BANDS),
        headphoneCompensation = headphoneCompensation.normalized(),
    )

    fun withPreset(preset: AudioEffectPreset): AudioEffectSettings = copy(
        activePresetId = preset.id,
        bandGainsDb = preset.bandGainsDb,
        bassBoost = preset.bassBoost,
        vocalClarity = preset.vocalClarity,
    ).normalized()
}

private fun Float.clampControl(min: Float, max: Float): Float =
    if (isNaN()) 0f else coerceIn(min, max)

object BuiltInAudioPresets {
    private val scene = PresetCategory.SCENE
    private val genre = PresetCategory.GENRE

    // Broad bass shelves and smooth presence boosts inspired by Harman-style target curves.
    // Leave headroom for the bass, voice, and space contours layered on top of the base EQ.
    val all: List<AudioEffectPreset> = listOf(
        preset(scene, "off", "原声关闭", 0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f),
        preset(scene, "cinema", "影院环绕", 2f, 2.5f, 1f, -0.75f, -1f, -0.25f, 0.75f, 1.25f, 0.5f, -0.75f,
            bass = 0.35f, vocal = 0.20f, width = 0.90f),
        preset(scene, "live", "Live 现场", -1f, 0f, 0.75f, -0.5f, -0.75f, 0.5f, 1.5f, 1.75f, 1f, 0.25f,
            vocal = 0.15f, width = 0.70f),
        preset(scene, "late_night", "深夜柔听", -4f, -3.5f, -2f, -0.75f, 0.5f, 1.5f, 0.75f, -0.75f, -2.25f, -3.25f,
            vocal = 0.15f),
        preset(scene, "clear_vocal", "清澈人声", -2.5f, -2f, -1.25f, -1.25f, -0.5f, 0.75f, 1.5f, 1.75f, 0.75f, -0.5f,
            vocal = 0.75f, width = 0.10f),
        preset(scene, "vinyl_warm", "黑胶暖声", -0.5f, 0.75f, 1.75f, -0.5f, 0.25f, -0.25f, -0.75f, -1.5f, -2.5f, -3.5f,
            bass = 0.10f),
        preset(genre, "pop", "流行", 0.75f, 1.25f, 0.75f, -0.75f, -0.75f, 0f, 0.75f, 1.5f, 1f, 0.25f,
            vocal = 0.25f, width = 0.25f),
        preset(genre, "rock", "摇滚", 0.5f, 1.75f, 1.5f, -1f, -1.5f, -0.75f, 0.75f, 2.25f, 1.5f, 0.5f,
            bass = 0.15f, width = 0.30f),
        preset(genre, "electronic", "电子 / EDM", 2.75f, 2.75f, 1.25f, -1.25f, -1.5f, -0.75f, 0f, 0.75f, 1.75f, 1.75f,
            bass = 0.25f, width = 0.65f),
        preset(genre, "hip_hop", "说唱 / Hip-Hop", 2.5f, 2.25f, 0.75f, -1.25f, -0.75f, 0.75f, 1.5f, 0.75f, -0.5f, -1.5f,
            bass = 0.35f, vocal = 0.35f),
        preset(genre, "classical", "古典", 0f, 0f, -0.5f, -0.5f, 0f, 0f, 0.25f, 0.75f, 1.5f, 1f,
            width = 0.45f),
        preset(genre, "jazz", "爵士", -0.5f, 0.75f, 1.5f, -0.5f, -0.5f, 0f, 0.5f, 1f, 1.5f, 0.5f,
            width = 0.35f),
        preset(genre, "rnb", "R&B", 1f, 1.75f, 1f, -0.75f, -0.75f, 0f, 0.75f, 0.5f, -0.25f, -0.25f,
            bass = 0.25f, vocal = 0.25f, width = 0.20f),
        preset(genre, "acg", "ACG / 轻音乐", -0.75f, -0.25f, 0f, -0.75f, -0.75f, 0f, 1.25f, 1.75f, 1.25f, 1.25f,
            vocal = 0.25f, width = 0.50f),
        preset(genre, "bass_boost", "低音增强", 1.75f, 2.25f, 1.75f, -0.75f, -0.75f, -0.25f, 0f, 0f, 0f, 0f,
            bass = 0.50f),
        preset(genre, "treble_boost", "高音增强", -0.75f, -0.75f, -0.75f, -0.5f, 0f, 0.25f, 1f, 1.75f, 2.5f, 2.75f),
        preset(genre, "acoustic", "原声吉他", -2.25f, -1.25f, -0.25f, -0.5f, 0.5f, 0.5f, 1.25f, 1.75f, 1f, -0.25f,
            vocal = 0.10f, width = 0.15f),
    )

    fun findById(id: String): AudioEffectPreset? = all.firstOrNull { it.id == id }

    private fun preset(
        category: PresetCategory,
        id: String,
        name: String,
        vararg gains: Float,
        bass: Float = 0f,
        vocal: Float = 0f,
        width: Float = 0f,
    ) = AudioEffectPreset(id, name, category, gains.toList(), bass, vocal, width)
}
