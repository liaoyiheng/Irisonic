package cn.toside.music.liquid.player.dsp

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor.AudioFormat
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.pow
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class NightCompressorTest {
    private val enabled = AudioEffectSettings(mode = AudioEffectMode.IRISONIC, nightCompressionEnabled = true)

    @Test
    fun optionDefaultsOffAndPersistsIndependentlyOfPresets() {
        assertFalse(Json.decodeFromString<AudioEffectSettings>("""{"enabled":true}""").nightCompressionEnabled)
        for (setting in listOf(false, true)) {
            val settings = enabled.copy(nightCompressionEnabled = setting)
            val roundTrip = Json.decodeFromString<AudioEffectSettings>(Json.encodeToString(settings))
            assertEquals(setting, roundTrip.nightCompressionEnabled)
            for (preset in BuiltInAudioPresets.all) {
                assertEquals(setting, roundTrip.withPreset(preset).nightCompressionEnabled)
            }
        }
    }

    @Test
    fun silenceAndLevelsBelowThresholdHaveNoMakeupGain() {
        val processor = processor(enabled)
        assertArrayEquals(FloatArray(1_000), render(processor, 1_000, 0f), 0f)
        assertEquals(0.03125f, render(processor, 1_000, 0.03125f).last(), 0f)
    }

    @Test
    fun monoPeakUsesSpecifiedThresholdRatioAttackAndRelease() {
        val processor = processor(enabled)
        val amplitude = 0.5f
        val threshold = 10.0.pow(-24.0 / 20.0)
        fun expected(sample: Float, envelope: Double) = (sample * (threshold / envelope).pow(2.0 / 3.0)).toFloat()

        // Account for the existing limiter's 3 ms output delay when measuring the envelope.
        val atAttack = render(processor, SAMPLE_RATE * 23 / 1_000, amplitude).last()
        assertEquals(expected(amplitude, amplitude * (1.0 - exp(-1.0))), atAttack, 0.0001f)
        assertEquals(expected(amplitude, amplitude.toDouble()), render(processor, SAMPLE_RATE / 2, amplitude).last(), 0.0001f)

        val quiet = 0.03125f
        val atRelease = render(processor, SAMPLE_RATE * 253 / 1_000, quiet).last()
        assertEquals(expected(quiet, quiet + (amplitude - quiet) * exp(-1.0)), atRelease, 0.0001f)
        assertEquals(quiet, render(processor, SAMPLE_RATE, quiet).last(), 0f)
    }

    @Test
    fun louderChannelSetsGainForBothChannels() {
        for ((left, right) in listOf(0.5f to -0.03125f, 0.03125f to -0.5f)) {
            val output = render(processor(enabled, channels = 2), SAMPLE_RATE / 4, left, right)
            val leftGain = output[output.size - 2] / left
            val rightGain = output.last() / right
            assertTrue(leftGain in 0.24f..0.26f)
            assertEquals(leftGain, rightGain, 0.00001f)
        }
    }

    @Test
    fun switchingCompressionRampsBothWaysAndReturnsToDryGain() {
        val disabled = enabled.copy(nightCompressionEnabled = false)
        val processor = processor(disabled)
        val level = 0.5f
        assertEquals(level, render(processor, SAMPLE_RATE / 10, level).last(), 0f)

        processor.updateSettings(enabled)
        val engaged = render(processor, SAMPLE_RATE / 4, level)
        assertEquals(level, engaged.first(), 0f)
        assertTrue(engaged.last() in 0.12f..0.13f)
        assertTrue(maxStep(engaged) < 0.002f)

        processor.updateSettings(disabled)
        val disengaged = render(processor, SAMPLE_RATE / 10, level)
        assertEquals(engaged.last(), disengaged.first(), 0.0001f)
        assertTrue(maxStep(disengaged) < 0.002f)
        assertEquals(level, disengaged.last(), 0f)
    }

    @Test
    fun systemAndOffModesStayBitExactEvenWhenTheOptionIsEnabled() {
        for (mode in listOf(AudioEffectMode.OFF, AudioEffectMode.SYSTEM)) {
            val processor = processor(enabled.withMode(mode))
            val bits = intArrayOf(0x7fc01234, (-0f).toRawBits(), 0.75f.toRawBits())
            val input = buffer(bits.size * Int.SIZE_BYTES)
            bits.forEach { input.putInt(it) }
            input.flip()
            processor.queueInput(input)
            val output = processor.getOutput().order(ByteOrder.LITTLE_ENDIAN)
            assertArrayEquals(bits, IntArray(output.remaining() / Int.SIZE_BYTES) { output.int })
        }
    }

    @Test
    fun flushAndResetDiscardCompressionHistoryWithoutDroppingTheOption() {
        val processor = processor(enabled)
        val first = render(processor, SAMPLE_RATE / 4, 0.5f)
        assertTrue(first.last() in 0.12f..0.13f)
        processor.flush()
        assertArrayEquals(first, render(processor, SAMPLE_RATE / 4, 0.5f), 0f)

        processor.reset()
        processor.configure(AudioFormat(SAMPLE_RATE, 1, C.ENCODING_PCM_FLOAT))
        processor.flush()
        assertArrayEquals(first, render(processor, SAMPLE_RATE / 4, 0.5f), 0f)
    }

    private fun processor(settings: AudioEffectSettings, channels: Int = 1) = LiquidAudioProcessor().apply {
        updateSettings(settings)
        configure(AudioFormat(SAMPLE_RATE, channels, C.ENCODING_PCM_FLOAT))
        flush()
    }

    private fun render(processor: LiquidAudioProcessor, frames: Int, left: Float, right: Float? = null): FloatArray {
        val input = buffer(frames * (if (right == null) 1 else 2) * Float.SIZE_BYTES)
        repeat(frames) {
            input.putFloat(left)
            if (right != null) input.putFloat(right)
        }
        input.flip()
        processor.queueInput(input)
        val output = processor.getOutput().order(ByteOrder.LITTLE_ENDIAN)
        return FloatArray(output.remaining() / Float.SIZE_BYTES) { output.float }
    }

    private fun maxStep(samples: FloatArray) = (1 until samples.size).maxOf { abs(samples[it] - samples[it - 1]) }

    private fun buffer(bytes: Int) = ByteBuffer.allocateDirect(bytes).order(ByteOrder.LITTLE_ENDIAN)

    private companion object {
        const val SAMPLE_RATE = 48_000
    }
}
