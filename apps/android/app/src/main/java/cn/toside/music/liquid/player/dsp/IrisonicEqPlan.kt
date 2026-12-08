package cn.toside.music.liquid.player.dsp

import kotlin.math.log10
import kotlin.math.pow

internal class IrisonicEqPlan(settings: AudioEffectSettings, sampleRate: Int, stereo: Boolean) {
    // Fixed layer slots keep the unaffected filters' positions and histories during edits.
    val bands = arrayOfNulls<ParametricEqBand>(FILTER_COUNT)
    private val listeningEffect = settings.resolvedListeningEffect?.takeIf {
        it.id == settings.listeningEffectId && it.id != ORIGINAL_LISTENING_EFFECT_ID
    }
    val width = settings.spatialWidth.takeIf { stereo && it > 0.01f } ?: 0f
    val listeningWidthRatio = if (stereo) listeningEffect?.stereoWidthRatio ?: 1f else 1f
    val preamp: Float
    private val dynamics = listeningEffect?.dynamics ?: ListeningDynamics.NONE
    val deEssing = sampleRate >= 16_000 && (dynamics == ListeningDynamics.VOICE || dynamics == ListeningDynamics.SPEECH)
    val compression = when {
        dynamics == ListeningDynamics.NIGHT -> CompressionProfile.NIGHT
        dynamics == ListeningDynamics.SPEECH -> CompressionProfile.SPEECH
        settings.nightCompressionEnabled -> CompressionProfile.NIGHT
        else -> CompressionProfile.NONE
    }
    val space = if (stereo) listeningEffect?.space ?: ListeningSpace.NONE else ListeningSpace.NONE
    val isActive: Boolean

    init {
        if (settings.manualEqEnabled) {
            setGraphic(0, settings.bandGainsDb, sampleRate)
            setContours(settings, sampleRate)
            setLayer(CONTOUR_END, settings.parametricBands, sampleRate)
        }
        val headphone = settings.headphoneCompensation
        if (headphone.enabled) setLayer(CONTOUR_END + MAX_PARAMETRIC_EQ_BANDS, headphone.bands, sampleRate)
        listeningEffect?.let { setGraphic(LISTENING_OFFSET, it.graphicGainsDb, sampleRate) }

        val manualPreampDb = if (settings.manualEqEnabled) settings.preampDb else 0f
        val userPreampDb = manualPreampDb + if (headphone.enabled) headphone.preampDb else 0f
        val filterBoostDb = bands.sumOf { it?.maximumBoostDb() ?: 0.0 }
        val widthBoostDb = 20.0 * (log10(1.0 + 0.42 * width) + log10(maxOf(1.0, listeningWidthRatio.toDouble())))
        val replayGain = settings.replayGain
        val peakDb = replayGain?.peak?.takeIf { it.isFinite() && it > 0.0 }?.let { 20.0 * log10(it) }
        val requestedDb = replayGain?.gainDb?.takeIf { it.isFinite() }?.coerceIn(-12.0, 12.0) ?: 0.0
        // Peak protection clips a boost, never adds attenuation to a cut.
        val peakRoomDb = peakDb?.let { maxOf(0.0, REPLAY_GAIN_CEILING_DB - it) }
        val gainDb = if (requestedDb > 0.0 && peakRoomDb != null) minOf(requestedDb, peakRoomDb) else requestedDb
        val totalPreampDb = userPreampDb + gainDb
        // A tagged low peak can support the ReplayGain boost, not relax existing EQ/width headroom.
        val peakCreditDb = if (peakRoomDb != null && gainDb > 0.0) gainDb else 0.0
        val spaceBoostDb = 20.0 * log10(StereoSceneSpace.maximumGain(space))
        val headroomDb = maxOf(0.0, totalPreampDb + filterBoostDb + widthBoostDb + spaceBoostDb - peakCreditDb)
        preamp = 10.0.pow((totalPreampDb - headroomDb) / 20.0).toFloat()
        isActive = preamp != 1f || width != 0f || listeningWidthRatio != 1f || deEssing ||
            compression != CompressionProfile.NONE || space != ListeningSpace.NONE || bands.any { it != null }
    }

    private fun setGraphic(offset: Int, gains: List<Float>, sampleRate: Int) {
        for (i in EQ_BAND_FREQUENCIES_HZ.indices) {
            setBand(offset + i, ParametricEqType.PEAK, EQ_BAND_FREQUENCIES_HZ[i], gains[i], GRAPHIC_EQ_Q, sampleRate)
        }
    }

    private fun setContours(settings: AudioEffectSettings, sampleRate: Int) {
        val bass = settings.bassBoost
        val vocal = settings.vocalClarity
        val first = EQ_BAND_FREQUENCIES_HZ.size
        setBand(first, ParametricEqType.LOW_SHELF, 58, 7.5f * bass, 0.707f, sampleRate)
        setBand(first + 1, ParametricEqType.PEAK, 220, -1.8f * bass, 0.9f, sampleRate)
        setBand(first + 2, ParametricEqType.PEAK, 210, -2.8f * vocal, 1f, sampleRate)
        setBand(first + 3, ParametricEqType.PEAK, 3_000, 4f * vocal, 1f, sampleRate)
        setBand(first + 4, ParametricEqType.HIGH_SHELF, 7_500, 2.2f * vocal, 0.707f, sampleRate)
    }

    private fun setBand(index: Int, type: ParametricEqType, hz: Int, db: Float, q: Float, sampleRate: Int) {
        bands[index] = ParametricEqBand(type, hz.toFloat(), db, q).takeIf { it.isActiveAt(sampleRate) }
    }

    private fun setLayer(offset: Int, layer: List<ParametricEqBand>, sampleRate: Int) {
        for (i in 0 until minOf(layer.size, MAX_PARAMETRIC_EQ_BANDS)) {
            bands[offset + i] = layer[i].takeIf { it.isActiveAt(sampleRate) }
        }
    }

    private fun ParametricEqBand.maximumBoostDb(): Double {
        if (type == ParametricEqType.PEAK) return maxOf(0.0, gainDb.toDouble())
        // Shelves with resonant Q can exceed both end gains, including cuts.
        // For warped squared frequency x, the denominator is (x - 1)^2 + x / Q².
        // Subtracting the larger endpoint's squared gain times the denominator leaves
        // at most `excess * x` in the numerator. High shelves invert the frequency axis.
        val aSquared = 10.0.pow(gainDb / 20.0)
        val endpointSquared = maxOf(1.0, aSquared * aSquared)
        val qSquared = q.toDouble() * q
        val excess = maxOf(0.0, (aSquared - endpointSquared) * (1.0 / qSquared - 2.0))
        return 10.0 * log10(endpointSquared + excess * qSquared)
    }

    companion object {
        private const val REPLAY_GAIN_CEILING_DB = -1.0
        private val CONTOUR_END = EQ_BAND_FREQUENCIES_HZ.size + 5
        private val LISTENING_OFFSET = CONTOUR_END + 2 * MAX_PARAMETRIC_EQ_BANDS
        val FILTER_COUNT = LISTENING_OFFSET + EQ_BAND_FREQUENCIES_HZ.size
    }
}
