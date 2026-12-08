package cn.toside.music.liquid.player.dsp

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.pow
import kotlin.math.roundToInt

internal class StereoSceneSpace(sampleRate: Int) {
    private val room = Reflections(sampleRate, ROOM_TAPS)
    private val hall = Reflections(sampleRate, HALL_TAPS)
    private val leftDelay = FloatArray(hall.maxDelay + 1)
    private val rightDelay = FloatArray(leftDelay.size)
    private val lowPassAlpha = 1.0 - exp(-2.0 * PI * 700.0 / sampleRate)
    // Four milliseconds takes the one-pole response more than 150 dB below its initial value.
    private val crossfeedTail = (sampleRate * 0.004).roundToInt().coerceAtLeast(1)
    private val fadeStep = 1.0 / (sampleRate * 0.035).roundToInt().coerceAtLeast(1)
    private var target = ListeningSpace.NONE
    private var crossfeedMix = 0.0
    private var roomMix = 0.0
    private var hallMix = 0.0
    private var lowLeft = 0.0
    private var lowRight = 0.0
    private var cursor = 0
    private var historyFrames = 0
    private var framesSinceSignal = leftDelay.size
    var outputLeft = 0f
        private set
    var outputRight = 0f
        private set

    val pendingFrames: Int get() = (activeDelay - framesSinceSignal).coerceAtLeast(0)

    private val activeDelay: Int get() = when {
        hallMix > 0.0 || target == ListeningSpace.HALL -> hall.maxDelay
        roomMix > 0.0 || target == ListeningSpace.ROOM -> room.maxDelay
        crossfeedMix > 0.0 || target == ListeningSpace.CROSSFEED -> crossfeedTail
        else -> 0
    }

    fun setMode(mode: ListeningSpace, immediately: Boolean) {
        target = mode
        if (immediately) reset()
    }

    fun reset() {
        crossfeedMix = targetMix(ListeningSpace.CROSSFEED)
        roomMix = targetMix(ListeningSpace.ROOM)
        hallMix = targetMix(ListeningSpace.HALL)
        lowLeft = 0.0
        lowRight = 0.0
        cursor = 0
        historyFrames = 0
        framesSinceSignal = leftDelay.size
        leftDelay.fill(0f)
        rightDelay.fill(0f)
    }

    fun process(left: Float, right: Float) {
        crossfeedMix = track(crossfeedMix, targetMix(ListeningSpace.CROSSFEED))
        roomMix = trackReflections(roomMix, ListeningSpace.ROOM, room.maxDelay)
        hallMix = trackReflections(hallMix, ListeningSpace.HALL, hall.maxDelay)
        outputLeft = left
        outputRight = right
        applyCrossfeed(left, right)
        if (roomMix > 0.0 || hallMix > 0.0) {
            applyReflections(room, roomMix)
            applyReflections(hall, hallMix)
        }
        // Keep recent input while stereo DSP is running, so switching into a space can fade in real history.
        leftDelay[cursor] = left
        rightDelay[cursor] = right
        if (++cursor == leftDelay.size) cursor = 0
        historyFrames = minOf(historyFrames + 1, hall.maxDelay)
        framesSinceSignal = if (left != 0f || right != 0f) 0 else minOf(framesSinceSignal + 1, leftDelay.size)
    }

    private fun applyCrossfeed(left: Float, right: Float) {
        if (crossfeedMix == 0.0) {
            lowLeft = 0.0
            lowRight = 0.0
            return
        }
        lowLeft = lowPass(lowLeft, left)
        lowRight = lowPass(lowRight, right)
        val weight = crossfeedMix * CROSSFEED_GAIN / (1.0 + CROSSFEED_GAIN)
        outputLeft += (weight * (lowRight - left)).toFloat()
        outputRight += (weight * (lowLeft - right)).toFloat()
    }

    private fun lowPass(value: Double, input: Float): Double {
        val next = value + lowPassAlpha * (input - value)
        return if (abs(next) < 1e-24) 0.0 else next
    }

    private fun applyReflections(reflections: Reflections, mix: Double) {
        if (mix == 0.0) return
        for (i in reflections.delays.indices) {
            val offset = cursor - reflections.delays[i]
            val index = if (offset < 0) offset + leftDelay.size else offset
            val crossChannel = i % 2 == 0
            val gain = (reflections.gains[i] * mix).toFloat()
            outputLeft += gain * if (crossChannel) rightDelay[index] else leftDelay[index]
            outputRight += gain * if (crossChannel) leftDelay[index] else rightDelay[index]
        }
    }

    private fun targetMix(mode: ListeningSpace): Double = if (target == mode) 1.0 else 0.0

    // Live activation after dry bypass must wait for valid history at every tap.
    // A preset already snapped on at stream start still renders its full impulse response.
    private fun trackReflections(mix: Double, mode: ListeningSpace, maxDelay: Int): Double {
        if (target == mode && historyFrames < maxDelay) return mix
        return track(mix, targetMix(mode))
    }

    private fun track(mix: Double, target: Double): Double =
        if (mix < target) minOf(target, mix + fadeStep) else maxOf(target, mix - fadeStep)

    private class Reflections(sampleRate: Int, taps: List<Pair<Int, Double>>) {
        val delays = IntArray(taps.size) { (sampleRate * taps[it].first / 1_000.0).roundToInt().coerceAtLeast(1) }
        val gains = DoubleArray(taps.size) { taps[it].second }
        val maxDelay = delays.last()
    }

    companion object {
        private val CROSSFEED_GAIN = 10.0.pow(-12.0 / 20.0)
        private val ROOM_TAPS = listOf(13 to 0.10, 29 to 0.05)
        private val HALL_TAPS = listOf(23 to 0.10, 47 to 0.07, 79 to 0.04)

        fun maximumGain(mode: ListeningSpace): Double = 1.0 + when (mode) {
            ListeningSpace.ROOM -> ROOM_TAPS.sumOf { it.second }
            ListeningSpace.HALL -> HALL_TAPS.sumOf { it.second }
            else -> 0.0
        }
    }
}
