package cn.toside.music.liquid.player.dsp

import kotlin.math.PI
import kotlin.math.log10
import kotlin.math.sin
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class IntegratedLoudnessMeterTest {
    @Test
    fun fullScaleOneKhzReferenceCountsMonoOnceAndSumsStereo() {
        val mono = measure(sine(RATE))
        val stereo = measure(sine(RATE, channels = 2), channels = 2)

        assertEquals(-3.0, mono.integratedLufs, 0.02)
        assertEquals(0.0, stereo.integratedLufs, 0.02)
        assertEquals(1.0, mono.samplePeak, 0.0)
        assertEquals(1.0, stereo.samplePeak, 0.0)
    }

    @Test
    fun silenceAndSubBlockInputsHaveNoResult() {
        assertNull(IntegratedLoudnessMeter(RATE, 1).finish())
        assertNull(IntegratedLoudnessMeter(RATE, 1).apply { append(FloatArray(RATE)) }.finish())
        assertNull(IntegratedLoudnessMeter(RATE, 1).apply { append(sine(19_199)) }.finish())
    }

    @Test
    fun gainChangeShiftsLoudnessAndLinearPeak() {
        val full = measure(sine(RATE))
        val half = measure(sine(RATE, amplitude = { 0.5 }))

        assertEquals(20.0 * log10(0.5), half.integratedLufs - full.integratedLufs, 1e-6)
        assertEquals(0.5, half.samplePeak, 0.0)
    }

    @Test
    fun arbitraryFrameAlignedChunksMatchSingleAppendAtActualSampleRate() {
        val rate = 11_025
        val input = sine(rate * 2 + 711, rate = rate, channels = 2) { frame ->
            if (frame < rate) 0.4 else 0.02
        }
        val expected = measure(input, rate, channels = 2)
        val meter = IntegratedLoudnessMeter(rate, 2)
        var offset = 0
        while (offset < input.size) {
            val size = minOf(274, input.size - offset)
            meter.append(input, offset, size)
            offset += size
        }

        assertEquals(expected, meter.finish())
        val monoReference = measure(sine(rate, rate = rate), rate)
        assertEquals(-3.0, monoReference.integratedLufs, 0.08)
    }

    @Test
    fun absoluteGateRejectsBelowMinusSeventyButKeepsJustAbove() {
        val below = sine(RATE, amplitude = { 0.0004 })
        assertNull(IntegratedLoudnessMeter(RATE, 1).apply { append(below) }.finish())

        val above = measure(sine(RATE, amplitude = { 0.0005 }))
        assertEquals(-3.0 + 20.0 * log10(0.0005), above.integratedLufs, 0.02)
    }

    @Test
    fun relativeGateRejectsQuietBlocksAboveAbsoluteGateButKeepsOverlapBlocks() {
        val loud = measure(sine(RATE))
        val quiet = measure(sine(RATE, amplitude = { 0.1 }))
        assertEquals(-23.0, quiet.integratedLufs, 0.02)
        val mixed = measure(sine(3 * RATE, amplitude = { if (it < RATE) 1.0 else 0.1 }))

        // 7 loud windows and 3 transition windows survive; 17 quiet windows do not.
        val retainedMean = (7 + 1.5 + 1.5 * 0.01) / 10
        assertEquals(loud.integratedLufs + 10.0 * log10(retainedMean), mixed.integratedLufs, 0.02)
    }

    @Test
    fun partialTailContributesOnlyToSamplePeak() {
        val fullBlock = sine(19_200, amplitude = { 0.25 })
        val reference = measure(fullBlock)
        val withTail = measure(fullBlock + floatArrayOf(-1.1f))

        assertEquals(reference.integratedLufs, withTail.integratedLufs, 0.0)
        assertEquals(1.1f.toDouble(), withTail.samplePeak, 0.0)
    }

    private fun measure(samples: FloatArray, rate: Int = RATE, channels: Int = 1): IntegratedLoudnessMeter.Result =
        checkNotNull(IntegratedLoudnessMeter(rate, channels).apply { append(samples) }.finish())

    private fun sine(
        frames: Int,
        rate: Int = RATE,
        channels: Int = 1,
        amplitude: (Int) -> Double = { 1.0 },
    ): FloatArray = FloatArray(frames * channels) { sample ->
        val frame = sample / channels
        (amplitude(frame) * sin(2.0 * PI * 1_000 * frame / rate)).toFloat()
    }

    private companion object {
        const val RATE = 48_000
    }
}
