package cn.toside.music.liquid.player.dsp

import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.pow
import kotlin.math.roundToInt

internal enum class CompressionProfile(thresholdDb: Double, ratio: Double) {
    NONE(0.0, 1.0),
    NIGHT(-24.0, 3.0),
    SPEECH(-27.0, 2.5);

    private val threshold = 10.0.pow(thresholdDb / 20.0)
    private val slope = 1.0 - 1.0 / ratio

    fun gain(envelope: Double): Double =
        if (envelope > threshold) (threshold / envelope).pow(slope) else 1.0
}

internal class NightCompressor(sampleRate: Int) {
    private val nightAttack = alpha(sampleRate, 0.020)
    private val nightRelease = alpha(sampleRate, 0.250)
    private val speechAttack = alpha(sampleRate, 0.015)
    private val speechRelease = alpha(sampleRate, 0.180)
    private val fadeFrames = (sampleRate * 0.035).roundToInt().coerceAtLeast(1)
    private var profile = CompressionProfile.NONE
    private var transitionFrame = fadeFrames
    private var nightMix = 0.0
    private var speechMix = 0.0
    private var initialNightMix = 0.0
    private var initialSpeechMix = 0.0
    private var envelope = 0.0

    fun setProfile(profile: CompressionProfile, immediately: Boolean) {
        if (this.profile != profile) {
            this.profile = profile
            initialNightMix = nightMix
            initialSpeechMix = speechMix
            transitionFrame = 0
        }
        if (immediately) reset()
    }

    fun reset() {
        transitionFrame = fadeFrames
        nightMix = targetMix(CompressionProfile.NIGHT)
        speechMix = targetMix(CompressionProfile.SPEECH)
        envelope = 0.0
    }

    fun gainForFrame(left: Float, right: Float): Float {
        if (transitionFrame < fadeFrames) {
            transitionFrame++
            val progress = transitionFrame.toDouble() / fadeFrames
            val mix = progress * progress * (3.0 - 2.0 * progress)
            nightMix = initialNightMix + mix * (targetMix(CompressionProfile.NIGHT) - initialNightMix)
            speechMix = initialSpeechMix + mix * (targetMix(CompressionProfile.SPEECH) - initialSpeechMix)
        }
        if (nightMix == 0.0 && speechMix == 0.0) {
            envelope = 0.0
            return 1f
        }

        val peak = maxOf(abs(left), abs(right)).toDouble()
        val attack = peak > envelope
        val nightAlpha = if (attack) nightAttack else nightRelease
        val speechAlpha = if (attack) speechAttack else speechRelease
        val alpha = nightAlpha + speechMix * (speechAlpha - nightAlpha)
        envelope += alpha * (peak - envelope)
        if (envelope < 1e-24) envelope = 0.0
        return (1.0 + nightMix * (CompressionProfile.NIGHT.gain(envelope) - 1.0) +
            speechMix * (CompressionProfile.SPEECH.gain(envelope) - 1.0)).toFloat()
    }

    private fun targetMix(forProfile: CompressionProfile): Double = if (profile == forProfile) 1.0 else 0.0

    private fun alpha(sampleRate: Int, seconds: Double): Double = 1.0 - exp(-1.0 / (sampleRate * seconds))
}
