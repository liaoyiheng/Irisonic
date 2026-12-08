package cn.toside.music.liquid.player.dsp

enum class ReplayGainMode { Track, Album }

/** Raw metadata for one scope; [peak] is a linear ratio, not a gain in dB. */
data class ReplayGainSelection(val source: ReplayGainMode, val gainDb: Double, val peak: Double?)

/** Parsed ReplayGain fields before any playback policy or peak protection. */
data class ReplayGainTags(
    val trackGainDb: Double?,
    val trackPeak: Double?,
    val albumGainDb: Double?,
    val albumPeak: Double?,
) {
    /**
     * Album mode falls back to track only when album gain is missing or invalid. The peak
     * is optional and comes from the same scope as the gain; a peak alone never selects it.
     */
    fun select(mode: ReplayGainMode): ReplayGainSelection? {
        if (mode == ReplayGainMode.Album && albumGainDb != null) {
            return ReplayGainSelection(ReplayGainMode.Album, albumGainDb, albumPeak)
        }
        return trackGainDb?.let { ReplayGainSelection(ReplayGainMode.Track, it, trackPeak) }
    }

    companion object {
        private const val DECIMAL = "[+-]?(?:[0-9]+(?:\\.[0-9]*)?|\\.[0-9]+)(?:[eE][+-]?[0-9]+)?"
        private val gainPattern = Regex("($DECIMAL)(?:\\s*dB)?", RegexOption.IGNORE_CASE)
        private val peakPattern = Regex(DECIMAL)

        /** Accepts standard dB gain text and bare decimal gain values; first valid value wins. */
        fun parse(tags: Iterable<Pair<String, String>>): ReplayGainTags {
            var trackGainDb: Double? = null
            var trackPeak: Double? = null
            var albumGainDb: Double? = null
            var albumPeak: Double? = null

            for ((key, value) in tags) {
                when (key.trim().uppercase()) {
                    "REPLAYGAIN_TRACK_GAIN" -> trackGainDb = trackGainDb ?: parseGain(value)
                    "REPLAYGAIN_TRACK_PEAK" -> trackPeak = trackPeak ?: parsePeak(value)
                    "REPLAYGAIN_ALBUM_GAIN" -> albumGainDb = albumGainDb ?: parseGain(value)
                    "REPLAYGAIN_ALBUM_PEAK" -> albumPeak = albumPeak ?: parsePeak(value)
                }
            }
            return ReplayGainTags(trackGainDb, trackPeak, albumGainDb, albumPeak)
        }

        private fun parseGain(value: String): Double? = gainPattern.matchEntire(value.trim())
            ?.groupValues?.get(1)?.toDoubleOrNull()?.takeIf { it.isFinite() }

        private fun parsePeak(value: String): Double? = value.trim().takeIf(peakPattern::matches)
            ?.toDoubleOrNull()?.takeIf { it.isFinite() && it > 0.0 }
    }
}
