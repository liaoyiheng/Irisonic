package cn.toside.music.liquid.player.dsp

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.pow
import kotlin.math.roundToInt

internal class StereoAmbienceReverb(sampleRate: Int, channelCount: Int) {
    private val left = ReverbChannel(sampleRate, offset = 0)
    private val right = if (channelCount == 2) ReverbChannel(sampleRate, offset = 23) else null
    private val highPassAlpha = lowPassAlpha(sampleRate, 180.0)
    private val lowPassAlpha = lowPassAlpha(sampleRate, 5_500.0)
    private var lowBand = 0f
    private var dampedInput = 0f
    var outputLeft = 0f
        private set
    var outputRight = 0f
        private set

    fun process(inputLeft: Float, inputRight: Float) {
        val rightChannel = right
        val input = if (rightChannel == null) inputLeft else (inputLeft + inputRight) * 0.5f
        lowBand = clean(lowBand + highPassAlpha * (input - lowBand))
        dampedInput = clean(dampedInput + lowPassAlpha * (input - lowBand - dampedInput))
        outputLeft = left.process(dampedInput)
        outputRight = rightChannel?.process(dampedInput) ?: 0f
    }

    fun reset() {
        lowBand = 0f
        dampedInput = 0f
        left.reset()
        right?.reset()
    }

    private class ReverbChannel(private val sampleRate: Int, offset: Int) {
        private val combs = Array(COMB_LENGTHS.size) { i ->
            DampedComb(delayLength(COMB_LENGTHS[i] + offset), sampleRate)
        }
        private val diffusers = Array(ALLPASS_LENGTHS.size) { i ->
            Allpass(delayLength(ALLPASS_LENGTHS[i] + offset / (i + 2)))
        }

        fun process(input: Float): Float {
            var reflected = 0f
            for (comb in combs) reflected += comb.process(input)
            reflected *= 0.25f
            for (diffuser in diffusers) reflected = diffuser.process(reflected)
            return reflected
        }

        fun reset() {
            for (comb in combs) comb.reset()
            for (diffuser in diffusers) diffuser.reset()
        }

        // Cap the delay storage to 31 KB stereo. Above 48 kHz the room becomes shorter.
        private fun delayLength(frames: Int): Int =
            (frames * (sampleRate.coerceAtMost(48_000) / 48_000.0)).roundToInt().coerceAtLeast(1)
    }

    private class DampedComb(length: Int, sampleRate: Int) {
        private val delay = FloatArray(length)
        private val feedback = 0.001.pow(length / (sampleRate * 0.62)).toFloat()
        private val damping = lowPassAlpha(sampleRate, 4_500.0)
        private var cursor = 0
        private var history = 0f

        fun process(input: Float): Float {
            val reflected = delay[cursor]
            history = clean(history + damping * (reflected - history))
            delay[cursor] = clean(input + feedback * history)
            if (++cursor == delay.size) cursor = 0
            return reflected
        }

        fun reset() {
            delay.fill(0f)
            cursor = 0
            history = 0f
        }
    }

    private class Allpass(length: Int) {
        private val delay = FloatArray(length)
        private var cursor = 0

        fun process(input: Float): Float {
            val buffered = delay[cursor]
            val output = buffered - 0.5f * input
            delay[cursor] = clean(input + 0.5f * output)
            if (++cursor == delay.size) cursor = 0
            return output
        }

        fun reset() {
            delay.fill(0f)
            cursor = 0
        }
    }

    private companion object {
        val COMB_LENGTHS = intArrayOf(659, 821, 1_013, 1_211)
        val ALLPASS_LENGTHS = intArrayOf(71, 137)

        fun lowPassAlpha(sampleRate: Int, hz: Double): Float =
            (1.0 - exp(-2.0 * PI * hz / sampleRate)).toFloat()

        fun clean(value: Float): Float = if (abs(value) < 1e-18f) 0f else value
    }
}
