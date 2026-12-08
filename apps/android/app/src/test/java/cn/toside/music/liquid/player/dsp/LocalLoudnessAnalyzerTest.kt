package cn.toside.music.liquid.player.dsp

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.sin
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class LocalLoudnessAnalyzerTest {
    @get:Rule val temp = TemporaryFolder()

    @Test
    fun measuresMonoPcm16AndStereoFloatAtTheirOwnSampleRates() = runBlocking {
        val mono = temp.newFile().apply { writeBytes(wave(16_000, 1, 2)) }
        val stereo = temp.newFile().apply { writeBytes(wave(48_000, 2, 4)) }
        val monoResult = requireNotNull(analyzeLocalLoudness(mono))
        val stereoResult = requireNotNull(analyzeLocalLoudness(stereo))
        assertEquals(0.5, monoResult.samplePeak, 0.0)
        assertEquals(0.5, stereoResult.samplePeak, 0.0)
        assertEquals(3.0, stereoResult.integratedLufs - monoResult.integratedLufs, 0.1)
    }

    @Test
    fun rejectsTruncationAndIncompleteStereoFramesAfterMeasurablePcm() = runBlocking {
        val bytes = wave(16_000, 2, 2)
        val truncated = bytes.copyOf(bytes.size - 4)
        val misaligned = bytes.copyOf(bytes.size - 2)
        ByteBuffer.wrap(misaligned).order(ByteOrder.LITTLE_ENDIAN).apply {
            putInt(4, misaligned.size - 8)
            putInt(40, misaligned.size - 44)
        }
        val file = temp.newFile()
        file.writeBytes(truncated)
        assertNull(analyzeLocalLoudness(file))
        file.writeBytes(misaligned)
        assertNull(analyzeLocalLoudness(file))
    }

    private fun wave(rate: Int, channels: Int, sampleBytes: Int): ByteArray {
        val frameBytes = channels * sampleBytes
        val pcmBytes = rate * frameBytes
        return ByteBuffer.allocate(44 + pcmBytes).order(ByteOrder.LITTLE_ENDIAN).apply {
            put("RIFF".toByteArray(Charsets.US_ASCII))
            putInt(36 + pcmBytes)
            put("WAVEfmt ".toByteArray(Charsets.US_ASCII))
            putInt(16)
            putShort(if (sampleBytes == 2) 1 else 3)
            putShort(channels.toShort())
            putInt(rate)
            putInt(rate * frameBytes)
            putShort(frameBytes.toShort())
            putShort((8 * sampleBytes).toShort())
            put("data".toByteArray(Charsets.US_ASCII))
            putInt(pcmBytes)
            repeat(rate) { frame ->
                val sample = 0.5 * sin(2 * PI * 1_000 * frame / rate)
                repeat(channels) {
                    if (sampleBytes == 2) putShort((sample * 32768).toInt().toShort()) else putFloat(sample.toFloat())
                }
            }
        }.array()
    }
}
