package cn.toside.music.liquid.player.dsp

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ReplayGainTagsTest {
    @Test
    fun parsesCaseInsensitiveTagsAndPreservesRawGainAndLinearPeak() {
        val tags = ReplayGainTags.parse(listOf(
            "  replaygain_track_gain " to " +6.25 DB ",
            "REPLAYGAIN_TRACK_PEAK" to " 1.24 ",
            "ReplayGain_Album_Gain" to "-.75",
            "replaygain_album_peak" to "8e-1",
            "OTHER_GAIN" to "+2 dB",
        ))

        assertEquals(ReplayGainTags(6.25, 1.24, -0.75, 0.8), tags)
        assertEquals(ReplayGainSelection(ReplayGainMode.Track, 6.25, 1.24), tags.select(ReplayGainMode.Track))
        assertEquals(ReplayGainSelection(ReplayGainMode.Album, -0.75, 0.8), tags.select(ReplayGainMode.Album))
    }

    @Test
    fun albumWithValidGainDoesNotRequireOrBorrowTrackPeak() {
        val tags = ReplayGainTags.parse(listOf(
            "REPLAYGAIN_ALBUM_GAIN" to "0 dB",
            "REPLAYGAIN_TRACK_GAIN" to "-5 dB",
            "REPLAYGAIN_TRACK_PEAK" to "0.95",
        ))

        assertEquals(ReplayGainSelection(ReplayGainMode.Album, 0.0, null), tags.select(ReplayGainMode.Album))
    }

    @Test
    fun albumWithMissingOrInvalidGainFallsBackWithoutBorrowingAlbumPeak() {
        val trackAndAlbumPeak = listOf(
            "REPLAYGAIN_TRACK_GAIN" to "-5 dB",
            "REPLAYGAIN_ALBUM_PEAK" to "1.1",
        )
        val expected = ReplayGainSelection(ReplayGainMode.Track, -5.0, null)

        assertEquals(expected, ReplayGainTags.parse(trackAndAlbumPeak).select(ReplayGainMode.Album))
        val invalidAlbum = ReplayGainTags.parse(trackAndAlbumPeak + ("REPLAYGAIN_ALBUM_GAIN" to "NaN dB"))
        assertEquals(expected, invalidAlbum.select(ReplayGainMode.Album))
    }

    @Test
    fun trackModeDoesNotFallBackToAlbumAndPeaksAloneDoNotSelectGain() {
        val albumOnly = ReplayGainTags.parse(listOf("REPLAYGAIN_ALBUM_GAIN" to "-9 dB"))
        assertNull(albumOnly.select(ReplayGainMode.Track))

        val peaksOnly = ReplayGainTags.parse(listOf(
            "REPLAYGAIN_TRACK_PEAK" to "0.92",
            "REPLAYGAIN_ALBUM_PEAK" to "1.15",
        ))
        assertNull(peaksOnly.select(ReplayGainMode.Track))
        assertNull(peaksOnly.select(ReplayGainMode.Album))
        assertNull(ReplayGainTags.parse(emptyList()).select(ReplayGainMode.Album))
    }

    @Test
    fun rejectsMalformedOrNonFiniteValuesAndNonPositivePeaks() {
        for (gain in listOf("", "NaN dB", "Infinity", "1e999 dB", "0x1p0", "1.0f", "-3 dB junk", "-3,5 dB")) {
            val tags = ReplayGainTags.parse(listOf("REPLAYGAIN_TRACK_GAIN" to gain))
            assertNull(gain, tags.trackGainDb)
            assertNull(gain, tags.select(ReplayGainMode.Track))
        }
        for (peak in listOf("", "NaN", "Infinity", "1e999", "0", "-0.01", "0.9 dB", "0.9%")) {
            val tags = ReplayGainTags.parse(listOf("REPLAYGAIN_ALBUM_PEAK" to peak))
            assertNull(peak, tags.albumPeak)
        }
    }

    @Test
    fun keepsFirstValidValueForDuplicateTags() {
        val tags = ReplayGainTags.parse(listOf(
            "REPLAYGAIN_TRACK_GAIN" to "invalid",
            "replaygain_track_gain" to "-2 dB",
            "REPLAYGAIN_TRACK_GAIN" to "-3 dB",
        ))

        assertEquals(ReplayGainSelection(ReplayGainMode.Track, -2.0, null), tags.select(ReplayGainMode.Track))
    }
}
