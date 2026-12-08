package cn.toside.music.liquid.player.dsp

import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor.AudioFormat
import androidx.media3.common.util.UnstableApi
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

@OptIn(UnstableApi::class)
class LocalLoudnessCacheTest {
    @get:Rule val folder = TemporaryFolder()

    @Test
    fun fileIdentityTracksPathSizeAndModificationTimeSeparately() {
        val file = folder.newFile("a.wav").apply { writeText("one") }
        val original = checkNotNull(LocalLoudnessFileIdentity.read(file))
        assertEquals(original, LocalLoudnessFileIdentity.read(File(file.parentFile, "./a.wav")))
        assertNotEquals(original, LocalLoudnessFileIdentity.read(folder.newFile("b.wav").apply {
            writeText("one")
            check(setLastModified(original.modifiedAt))
        }))

        file.writeText("two")
        check(file.setLastModified(original.modifiedAt + 10_000L))
        val touched = checkNotNull(LocalLoudnessFileIdentity.read(file))
        assertNotEquals(original, touched)
        assertEquals(original.length, touched.length)

        file.appendText("!")
        check(file.setLastModified(touched.modifiedAt))
        val resized = checkNotNull(LocalLoudnessFileIdentity.read(file))
        assertNotEquals(touched, resized)
        assertEquals(touched.modifiedAt, resized.modifiedAt)
    }

    @Test
    fun measuredTrackGainProtectsPeakYieldsToTagAndDoesNotCarryToNextItem() {
        val processor = LiquidAudioProcessor().apply {
            updateSettings(AudioEffectSettings(mode = AudioEffectMode.IRISONIC, loudnessMode = LoudnessMode.ALBUM))
            configure(AudioFormat(48_000, 1, C.ENCODING_PCM_FLOAT))
            updateReplayGainTags(null, newMediaItem = true)
            updateMeasuredTrackGain(ReplayGainSelection(ReplayGainMode.Track, 12.0, 0.5))
            flush()
        }
        assertEquals(0.4456f, sample(processor), 0.0001f)

        processor.updateReplayGainTags(ReplayGainTags(null, null, -6.0, null))
        processor.flush()
        assertEquals(0.1253f, sample(processor), 0.0001f)

        processor.updateReplayGainTags(null, newMediaItem = true)
        assertEquals(0.25f, sample(processor), 0.0001f)
    }

    private fun sample(processor: LiquidAudioProcessor): Float {
        val frames = 256
        val input = ByteBuffer.allocateDirect(frames * Float.SIZE_BYTES).order(ByteOrder.LITTLE_ENDIAN)
        repeat(frames) { input.putFloat(0.25f) }
        input.flip()
        processor.queueInput(input)
        return processor.getOutput().getFloat((frames - 1) * Float.SIZE_BYTES)
    }
}
