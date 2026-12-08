package cn.toside.music.liquid.player.dsp

import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.Metadata
import androidx.media3.common.audio.AudioProcessor.AudioFormat
import androidx.media3.common.util.UnstableApi
import androidx.media3.extractor.metadata.vorbis.VorbisComment
import kotlinx.serialization.json.Json
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder

@OptIn(UnstableApi::class)
class ReplayGainPlaybackTest {
    @Test
    fun switchingItemsReplacesTaggedGainAndClearsItForAnUntaggedItem() {
        val processor = processor(AudioEffectMode.IRISONIC)
        processor.updateReplayGainTags(tags("REPLAYGAIN_TRACK_GAIN" to "-6 dB"), newMediaItem = true)
        assertEquals(0.1253f, steadySample(processor), 0.0001f)

        processor.updateReplayGainTags(tags("REPLAYGAIN_TRACK_GAIN" to "+6 dB", "REPLAYGAIN_TRACK_PEAK" to "0.25"), newMediaItem = true)
        assertEquals(0.4988f, steadySample(processor), 0.0001f)

        processor.updateReplayGainTags(tags("REPLAYGAIN_TRACK_PEAK" to "0.25"), newMediaItem = true)
        assertEquals(INPUT_LEVEL, steadySample(processor), 0.0001f)
    }

    @Test
    fun sameScopePeakCapsPositiveGainWithoutAddingAttenuationToNegativeGain() {
        val processor = processor(AudioEffectMode.IRISONIC, LoudnessMode.ALBUM)
        processor.updateReplayGainTags(tags(
            "REPLAYGAIN_ALBUM_GAIN" to "+12 dB", "REPLAYGAIN_ALBUM_PEAK" to "0.5",
            "REPLAYGAIN_TRACK_PEAK" to "0.99",
        ), newMediaItem = true)
        assertEquals(0.4456f, steadySample(processor), 0.0001f)

        processor.updateReplayGainTags(tags("REPLAYGAIN_ALBUM_GAIN" to "-3 dB", "REPLAYGAIN_ALBUM_PEAK" to "1.0"), newMediaItem = true)
        assertEquals(0.1770f, steadySample(processor), 0.0001f)
    }

    @Test
    fun offAndSystemPreserveRawFloatBitsEvenWithReplayGainTags() {
        val words = intArrayOf(0x7fc01234, Int.MIN_VALUE, 0x3f800000)
        for (mode in listOf(AudioEffectMode.OFF, AudioEffectMode.SYSTEM)) {
            val processor = processor(mode)
            processor.updateReplayGainTags(tags("REPLAYGAIN_TRACK_GAIN" to "-12 dB"), newMediaItem = true)
            val input = buffer(words.size)
            words.forEach { input.putInt(it) }
            input.flip()
            processor.queueInput(input)
            val output = processor.getOutput()
            assertArrayEquals(words, IntArray(output.remaining() / Float.SIZE_BYTES) { output.getInt() })
        }
    }

    @Test
    fun onlyModeIsPersistedAndLegacySettingsDefaultToOff() {
        val serializer = AudioEffectSettings.serializer()
        val settings = AudioEffectSettings(
            loudnessMode = LoudnessMode.ALBUM,
            replayGain = ReplayGainSelection(ReplayGainMode.Album, -6.0, 0.5),
        )
        assertEquals(LoudnessMode.OFF, Json.decodeFromString(serializer, "{}").loudnessMode)
        assertEquals(settings.copy(replayGain = null), Json.decodeFromString(serializer, Json.encodeToString(serializer, settings)))
    }

    private fun processor(mode: AudioEffectMode, loudnessMode: LoudnessMode = LoudnessMode.TRACK) =
        LiquidAudioProcessor().apply {
            updateSettings(AudioEffectSettings(mode = mode, loudnessMode = loudnessMode))
            configure(AudioFormat(48_000, 1, C.ENCODING_PCM_FLOAT))
            flush()
        }

    private fun tags(vararg pairs: Pair<String, String>): ReplayGainTags? =
        Media3ReplayGainReader.read(Metadata(pairs.map { (key, value) -> VorbisComment(key, value) }))

    private fun steadySample(processor: LiquidAudioProcessor): Float {
        val frames = 256 // Exceeds lookahead, but is too short for a gain fade to hide stale state.
        val input = buffer(frames)
        repeat(frames) { input.putFloat(INPUT_LEVEL) }
        input.flip()
        processor.queueInput(input)
        return processor.getOutput().getFloat((frames - 1) * Float.SIZE_BYTES)
    }

    private fun buffer(frames: Int) = ByteBuffer.allocateDirect(frames * Float.SIZE_BYTES).order(ByteOrder.LITTLE_ENDIAN)

    private companion object {
        const val INPUT_LEVEL = 0.25f
    }
}
