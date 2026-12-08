package cn.toside.music.liquid.player.dsp

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

@Serializable
enum class ParametricEqType {
    @SerialName("peak") PEAK,
    @SerialName("low_shelf") LOW_SHELF,
    @SerialName("high_shelf") HIGH_SHELF,
}

@Serializable
data class ParametricEqBand(
    val type: ParametricEqType,
    val frequencyHz: Float,
    val gainDb: Float,
    val q: Float,
    val enabled: Boolean = true,
) {
    fun isActiveAt(sampleRate: Int): Boolean = enabled && gainDb != 0f &&
        frequencyHz in 10f..24_000f && frequencyHz < sampleRate * 0.5 &&
        gainDb in EQ_MIN_DB..EQ_MAX_DB && q in 0.1f..20f
}

@Serializable
data class HeadphoneCompensation(
    val enabled: Boolean = false,
    val name: String = "",
    val preampDb: Float = 0f,
    val bands: List<ParametricEqBand> = emptyList(),
) {
    internal fun normalized(): HeadphoneCompensation = copy(
        preampDb = preampDb.takeIf { it in EQ_MIN_DB..EQ_MAX_DB } ?: 0f,
        bands = bands.take(MAX_PARAMETRIC_EQ_BANDS),
    )
}

/** A parsed profile is stored independently and requires a separate opt-in to apply. */
fun AutoEqProfile.toHeadphoneCompensation(name: String): HeadphoneCompensation = HeadphoneCompensation(
    name = name,
    preampDb = preampDb.toFloat(),
    bands = filters.map { filter ->
        ParametricEqBand(
            type = when (filter.type) {
                AutoEqFilterType.PK -> ParametricEqType.PEAK
                AutoEqFilterType.LS -> ParametricEqType.LOW_SHELF
                AutoEqFilterType.HS -> ParametricEqType.HIGH_SHELF
            },
            frequencyHz = filter.frequencyHz.toFloat(),
            gainDb = filter.gainDb.toFloat(),
            q = filter.q.toFloat(),
            enabled = filter.enabled,
        )
    },
)
