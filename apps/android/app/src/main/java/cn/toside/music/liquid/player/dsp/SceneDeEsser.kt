package cn.toside.music.liquid.player.dsp

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.roundToInt
import kotlin.math.tan

internal class SceneDeEsser(sampleRate: Int, stereo: Boolean) {
    private val g = tan(PI * 6_000 / sampleRate)
    private val k = 1.25
    private val a1 = 1.0 / (1.0 + g * (g + k))
    private val a2 = g * a1
    private val a3 = g * a2
    private val leftBand = BandPass()
    private val rightBand = if (stereo) BandPass() else null
    private val attack = 1.0 - exp(-1.0 / (sampleRate * 0.004))
    private val release = 1.0 - exp(-1.0 / (sampleRate * 0.065))
    private val fadeStep = 1.0 / (sampleRate * 0.035).roundToInt().coerceAtLeast(1)
    private var enabled = false
    private var mix = 0.0
    private var bandEnvelope = 0.0
    private var fullEnvelope = 0.0
    var outputLeft = 0f
        private set
    var outputRight = 0f
        private set

    fun setEnabled(enabled: Boolean, immediately: Boolean) {
        this.enabled = enabled
        if (immediately) reset()
    }

    fun reset() {
        mix = if (enabled) 1.0 else 0.0
        clearHistory()
    }

    fun process(left: Float, right: Float) {
        val previousMix = mix
        mix = if (enabled) minOf(1.0, mix + fadeStep) else maxOf(0.0, mix - fadeStep)
        outputLeft = left
        outputRight = right
        if (mix == 0.0) {
            if (previousMix > 0.0) clearHistory()
            return
        }
        val bandLeft = leftBand.process(left)
        val bandRight = rightBand?.process(right) ?: 0.0
        bandEnvelope = follow(bandEnvelope, maxOf(abs(bandLeft), abs(bandRight)))
        fullEnvelope = follow(fullEnvelope, maxOf(abs(left), abs(right)).toDouble())
        // Both an absolute floor and a relative high-band trigger are required.
        val threshold = maxOf(0.035, 0.55 * fullEnvelope)
        if (bandEnvelope <= threshold) return
        val reduction = mix * minOf(0.55, 1.0 - threshold / bandEnvelope)
        outputLeft -= (reduction * bandLeft).toFloat()
        outputRight -= (reduction * bandRight).toFloat()
    }

    private fun follow(envelope: Double, peak: Double): Double {
        val alpha = if (peak > envelope) attack else release
        val next = envelope + alpha * (peak - envelope)
        return if (next < 1e-24) 0.0 else next
    }

    private fun clearHistory() {
        leftBand.reset()
        rightBand?.reset()
        bandEnvelope = 0.0
        fullEnvelope = 0.0
    }

    private inner class BandPass {
        private var integral1 = 0.0
        private var integral2 = 0.0

        fun process(input: Float): Double {
            val v3 = input - integral2
            val v1 = a1 * integral1 + a2 * v3
            val v2 = integral2 + a2 * integral1 + a3 * v3
            integral1 = 2 * v1 - integral1
            integral2 = 2 * v2 - integral2
            if (abs(integral1) < 1e-24) integral1 = 0.0
            if (abs(integral2) < 1e-24) integral2 = 0.0
            return k * v1
        }

        fun reset() {
            integral1 = 0.0
            integral2 = 0.0
        }
    }
}
