package cn.toside.music.liquid.player.dsp

import androidx.annotation.OptIn
import androidx.media3.common.Metadata
import androidx.media3.common.util.UnstableApi
import androidx.media3.extractor.metadata.id3.TextInformationFrame
import androidx.media3.extractor.metadata.vorbis.VorbisComment
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

@OptIn(UnstableApi::class)
class Media3ReplayGainReaderTest {
    @Test
    fun readsFirstValidGainFromTxxxValues() {
        val metadata = Metadata(
            TextInformationFrame("TXXX", "replaygain_track_gain", listOf("invalid", "-7.5 dB", "-2 dB")),
            TextInformationFrame("TXXX", "REPLAYGAIN_TRACK_PEAK", listOf("0.92")),
        )

        assertEquals(ReplayGainTags(-7.5, 0.92, null, null), Media3ReplayGainReader.read(metadata))
    }

    @Test
    fun readsVorbisCommentGainAndPeak() {
        val metadata = Metadata(
            VorbisComment("replaygain_album_gain", "-6.25 dB"),
            VorbisComment("REPLAYGAIN_ALBUM_PEAK", "1.03"),
        )

        assertEquals(ReplayGainTags(null, null, -6.25, 1.03), Media3ReplayGainReader.read(metadata))
    }

    @Test
    fun returnsNoGainForMissingMetadataOrUnrelatedEntries() {
        assertNull(Media3ReplayGainReader.read(null))
        assertNull(Media3ReplayGainReader.read(Metadata()))
        val metadata = Metadata(
            TextInformationFrame("TIT2", "REPLAYGAIN_TRACK_GAIN", listOf("-8 dB")),
            VorbisComment("TITLE", "REPLAYGAIN_ALBUM_GAIN=-10 dB"),
        )
        assertNull(Media3ReplayGainReader.read(metadata))
    }

    @Test
    fun returnsNoGainForPeakOnlyOrInvalidGain() {
        val metadata = Metadata(
            VorbisComment("REPLAYGAIN_TRACK_PEAK", "0.95"),
            VorbisComment("REPLAYGAIN_ALBUM_GAIN", "unknown"),
        )

        assertNull(Media3ReplayGainReader.read(metadata))
    }
}
