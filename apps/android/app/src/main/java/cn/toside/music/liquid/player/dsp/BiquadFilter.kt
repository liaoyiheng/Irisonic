package cn.toside.music.liquid.player.dsp

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sqrt
import kotlin.math.tan

// Cytomic trapezoidal SVF. The integrator states remain continuous across retargets.
internal class TptSvfFilter(sampleRate: Int) {
    private val alpha = 1.0 - exp(-1.0 / (sampleRate * 0.018))
    private var a1 = 1.0
    private var a2 = 0.0
    private var a3 = 0.0
    private var m0 = 1.0
    private var m1 = 0.0
    private var m2 = 0.0
    private var ic1eq = 0.0
    private var ic2eq = 0.0
    private var target = Coefficients(1.0, 0.0, 0.0, 1.0, 0.0, 0.0)
    private var smoothing = false

    fun configure(sampleRate: Int, band: ParametricEqBand?) {
        if (band == null) return bypass()
        val g = tan(PI * band.frequencyHz / sampleRate)
        when (band.type) {
            ParametricEqType.PEAK -> configurePeaking(g, band.q, band.gainDb)
            ParametricEqType.LOW_SHELF -> configureLowShelf(g, band.q, band.gainDb)
            ParametricEqType.HIGH_SHELF -> configureHighShelf(g, band.q, band.gainDb)
        }
    }

    private fun configurePeaking(g: Double, q: Float, gainDb: Float) {
        val a = 10.0.pow(gainDb / 40.0)
        val k = 1.0 / (q * a)
        setTarget(g, k, 1.0, k * (a * a - 1.0), 0.0)
    }

    // The trapezoidal shelves have the RBJ response with alpha = sin(w0) / (2Q).
    private fun configureLowShelf(g: Double, q: Float, gainDb: Float) {
        val a = 10.0.pow(gainDb / 40.0)
        val k = 1.0 / q
        setTarget(g / sqrt(a), k, 1.0, k * (a - 1.0), a * a - 1.0)
    }

    private fun configureHighShelf(g: Double, q: Float, gainDb: Float) {
        val a = 10.0.pow(gainDb / 40.0)
        val k = 1.0 / q
        setTarget(g * sqrt(a), k, a * a, k * (1.0 - a) * a, 1.0 - a * a)
    }

    private val isDry: Boolean get() = m0 == 1.0 && m1 == 0.0 && m2 == 0.0

    private fun bypass() {
        // Keep the last topology while fading out its contribution.
        if (target.m0 == 1.0 && target.m1 == 0.0 && target.m2 == 0.0) return
        target = target.copy(m0 = 1.0, m1 = 0.0, m2 = 0.0)
        smoothing = true
    }

    private fun setTarget(g: Double, k: Double, m0: Double, m1: Double, m2: Double) {
        val a1 = 1.0 / (1.0 + g * (g + k))
        val a2 = g * a1
        val next = Coefficients(a1, a2, g * a2, m0, m1, m2)
        if (!smoothing && isDry) {
            // No audible topology to transition from; fade only the output coefficients.
            this.a1 = next.a1
            this.a2 = next.a2
            this.a3 = next.a3
        }
        if (next != target) smoothing = true
        target = next
    }

    fun snapToTarget() {
        a1 = target.a1
        a2 = target.a2
        a3 = target.a3
        m0 = target.m0
        m1 = target.m1
        m2 = target.m2
        smoothing = false
        if (isDry) resetState()
    }

    fun resetState() {
        ic1eq = 0.0
        ic2eq = 0.0
    }

    private fun smooth() {
        val next = target
        a1 += alpha * (next.a1 - a1)
        a2 += alpha * (next.a2 - a2)
        a3 += alpha * (next.a3 - a3)
        m0 += alpha * (next.m0 - m0)
        m1 += alpha * (next.m1 - m1)
        m2 += alpha * (next.m2 - m2)
        if (abs(a1 - next.a1) + abs(a2 - next.a2) + abs(a3 - next.a3) +
            abs(m0 - next.m0) + abs(m1 - next.m1) + abs(m2 - next.m2) < 1e-8
        ) snapToTarget()
    }

    fun process(x: Float): Float {
        if (smoothing) smooth()
        if (!smoothing && isDry) return x
        val v3 = x - ic2eq
        val v1 = a1 * ic1eq + a2 * v3
        val v2 = ic2eq + a2 * ic1eq + a3 * v3
        ic1eq = suppressDenormal(2 * v1 - ic1eq)
        ic2eq = suppressDenormal(2 * v2 - ic2eq)
        return (m0 * x + m1 * v1 + m2 * v2).toFloat()
    }

    private fun suppressDenormal(value: Double): Double = if (abs(value) < 1e-24) 0.0 else value

    private data class Coefficients(
        val a1: Double, val a2: Double, val a3: Double,
        val m0: Double, val m1: Double, val m2: Double,
    )
}

internal class StereoLookaheadLimiter(sampleRate: Int, private val stereo: Boolean) {
    val delayFrames = (sampleRate * 0.003).roundToInt().coerceAtLeast(1)
    private val releaseAlpha = 1.0 - exp(-1.0 / (sampleRate * 0.095))
    private val leftDelay = FloatArray(delayFrames)
    private val rightDelay = if (stereo) FloatArray(delayFrames) else leftDelay
    private val attackWindow = FloatArray(delayFrames) { 1f }
    private val peakWindow = PeakWindow(delayFrames + 1)
    private var attackSum = delayFrames.toDouble()
    private var cursor = 0
    private var gain = 1.0
    var outputLeft = 0f
        private set
    var outputRight = 0f
        private set

    fun process(left: Float, right: Float) {
        val peak = peakWindow.add(maxOf(abs(left), abs(right)))
        val safeGain = if (peak > CEILING) CEILING / peak else 1f
        // Every value in this moving average saw the peak of the frame leaving the delay.
        // This gives a gradual attack without ever missing the ceiling at that frame.
        attackSum += safeGain.toDouble() - attackWindow[cursor]
        attackWindow[cursor] = safeGain
        val attackGain = (attackSum / delayFrames).coerceIn(0.0, 1.0)
        gain = minOf(attackGain, gain + (1.0 - gain) * releaseAlpha)
        if (safeGain == 1f && attackGain == 1.0 && gain > 0.999999) gain = 1.0
        outputLeft = protect(leftDelay[cursor] * gain.toFloat())
        outputRight = if (stereo) protect(rightDelay[cursor] * gain.toFloat()) else 0f
        leftDelay[cursor] = left
        if (stereo) rightDelay[cursor] = right
        if (++cursor == delayFrames) cursor = 0
    }

    fun reset() {
        leftDelay.fill(0f)
        if (stereo) rightDelay.fill(0f)
        attackWindow.fill(1f)
        peakWindow.reset()
        attackSum = delayFrames.toDouble()
        cursor = 0
        gain = 1.0
    }

    private fun protect(sample: Float): Float = sample.coerceIn(-0.999f, 0.999f)

    // Monotonic queue: each peak is inserted and removed at most once.
    private class PeakWindow(private val frames: Int) {
        private val values = FloatArray(frames + 1)
        private val indices = LongArray(frames + 1)
        private var frame = 0L
        private var head = 0
        private var tail = 0

        fun add(peak: Float): Float {
            if (head != tail && indices[head] <= frame - frames) head = next(head)
            while (head != tail) {
                val last = if (tail == 0) values.lastIndex else tail - 1
                if (values[last] > peak) break
                tail = last
            }
            values[tail] = peak
            indices[tail] = frame++
            tail = next(tail)
            return values[head]
        }

        private fun next(index: Int): Int = if (index == values.lastIndex) 0 else index + 1

        fun reset() {
            frame = 0L
            head = 0
            tail = 0
        }
    }

    private companion object {
        const val CEILING = 0.94f
    }
}

internal class StereoDspChain(private val sampleRate: Int, val channelCount: Int) {
    private val left = DspChannel(sampleRate)
    private val right = if (channelCount == 2) DspChannel(sampleRate) else null
    private val nightCompressor = NightCompressor(sampleRate)
    private val deEsser = if (sampleRate >= 16_000) SceneDeEsser(sampleRate, right != null) else null
    private val sceneSpace = if (right != null) StereoSceneSpace(sampleRate) else null
    private val limiter = StereoLookaheadLimiter(sampleRate, stereo = right != null)
    private val sideAlpha = (1.0 - exp(-2.0 * PI * 160.0 / sampleRate)).toFloat()
    private val parameterAlpha = (1.0 - exp(-1.0 / (sampleRate * 0.018))).toFloat()
    private val wetStep = 1f / (sampleRate * 0.035f).roundToInt().coerceAtLeast(1)
    private var preamp = 1f
    private var width = 0f
    private var listeningWidthRatio = 1f
    private var lowSide = 0f
    private var wet = 0f
    private var targetPreamp = 1f
    private var targetWidth = 0f
    private var targetListeningWidthRatio = 1f
    private var targetWet = 0f
    private var warmupFrames = 0
    private var hasProcessedAudio = false
    var outputLeft = 0f
        private set
    var outputRight = 0f
        private set

    val canBypass: Boolean get() = wet == 0f && targetWet == 0f
    val pendingFrames: Int get() = if (hasProcessedAudio && !canBypass) {
        limiter.delayFrames + (sceneSpace?.pendingFrames ?: 0)
    } else 0

    fun setSettings(settings: AudioEffectSettings, immediately: Boolean) {
        val wasBypassed = canBypass
        val plan = if (settings.mode == AudioEffectMode.IRISONIC) {
            IrisonicEqPlan(settings, sampleRate, stereo = right != null)
        } else null
        val snap = immediately || wasBypassed
        nightCompressor.setProfile(plan?.compression ?: CompressionProfile.NONE, snap)
        deEsser?.setEnabled(plan?.deEssing == true, snap)
        sceneSpace?.setMode(plan?.space ?: ListeningSpace.NONE, immediately)
        if (plan == null || !plan.isActive) {
            targetWet = 0f
            if (immediately || wet == 0f) {
                wet = 0f
                clearHistory()
            }
            return
        }
        left.configure(plan)
        right?.configure(plan)
        targetPreamp = plan.preamp
        targetWidth = plan.width
        targetListeningWidthRatio = plan.listeningWidthRatio
        targetWet = 1f
        if (snap) {
            preamp = targetPreamp
            width = targetWidth
            listeningWidthRatio = targetListeningWidthRatio
            left.snapToTarget()
            right?.snapToTarget()
            warmupFrames = if (!immediately && !canBypass) limiter.delayFrames else 0
        }
        if (immediately) wet = targetWet
    }

    fun processFrame(leftSample: Float, rightSample: Float = 0f) {
        val dryLeft = finitePcm(leftSample)
        val dryRight = finitePcm(rightSample)
        if (canBypass) {
            outputLeft = dryLeft
            outputRight = dryRight
            return
        }
        preamp = track(preamp, targetPreamp)
        width = track(width, targetWidth)
        listeningWidthRatio = track(listeningWidthRatio, targetListeningWidthRatio)
        var processedLeft = left.process(dryLeft * preamp)
        var processedRight = right?.process(dryRight * preamp) ?: 0f
        if (deEsser != null) {
            deEsser.process(processedLeft, processedRight)
            processedLeft = deEsser.outputLeft
            processedRight = deEsser.outputRight
        }
        val linkedGain = nightCompressor.gainForFrame(processedLeft, processedRight)
        processedLeft *= linkedGain
        processedRight *= linkedGain
        if (right != null && width > 0f) {
            val side = (processedLeft - processedRight) * 0.5f
            lowSide += sideAlpha * (side - lowSide)
            val adjustment = width * (0.42f * (side - lowSide) - 0.45f * lowSide)
            processedLeft += adjustment
            processedRight -= adjustment
        } else {
            lowSide = 0f
        }
        if (right != null && listeningWidthRatio != 1f) {
            // Same mid; multiply the entire side, independently of the legacy width contour.
            val adjustment = (processedLeft - processedRight) * 0.5f * (listeningWidthRatio - 1f)
            processedLeft += adjustment
            processedRight -= adjustment
        }
        if (sceneSpace != null) {
            sceneSpace.process(processedLeft, processedRight)
            processedLeft = sceneSpace.outputLeft
            processedRight = sceneSpace.outputRight
        }
        limiter.process(processedLeft, processedRight)
        mixWithDry(dryLeft, dryRight)
    }

    private fun mixWithDry(left: Float, right: Float) {
        hasProcessedAudio = true
        if (warmupFrames > 0 && targetWet > 0f) {
            warmupFrames--
        } else {
            wet = when {
                wet < targetWet -> (wet + wetStep).coerceAtMost(targetWet)
                wet > targetWet -> (wet - wetStep).coerceAtLeast(targetWet)
                else -> wet
            }
        }
        val mix = wet * wet * (3f - 2f * wet)
        outputLeft = left + mix * (limiter.outputLeft - left)
        outputRight = right + mix * (limiter.outputRight - right)
        if (canBypass) clearHistory()
    }

    private fun track(value: Float, target: Float): Float =
        if (abs(value - target) < 0.00001f) target else value + parameterAlpha * (target - value)

    private fun clearHistory() {
        left.resetState()
        right?.resetState()
        nightCompressor.reset()
        deEsser?.reset()
        sceneSpace?.reset()
        limiter.reset()
        lowSide = 0f
        warmupFrames = 0
        hasProcessedAudio = false
    }

    private fun finitePcm(x: Float): Float = if (x.isFinite()) x.coerceIn(-1f, 1f) else 0f

    private class DspChannel(private val sampleRate: Int) {
        private val filters = Array(IrisonicEqPlan.FILTER_COUNT) { TptSvfFilter(sampleRate) }

        fun configure(plan: IrisonicEqPlan) {
            for (i in filters.indices) filters[i].configure(sampleRate, plan.bands[i])
        }

        fun snapToTarget() { for (filter in filters) filter.snapToTarget() }
        fun resetState() { for (filter in filters) filter.resetState() }

        fun process(x: Float): Float {
            var output = x
            for (filter in filters) output = filter.process(output)
            return output
        }
    }
}
