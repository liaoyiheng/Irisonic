package cn.toside.music.liquid.player.dsp

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.log10
import kotlin.math.pow
import kotlin.math.tan

/**
 * BS.1770 integrated loudness for one continuous mono or stereo PCM stream, with a fixed
 * sample rate of at least 4 kHz. Use one instance per file, from a single thread.
 */
internal class IntegratedLoudnessMeter(sampleRateHz: Int, private val channelCount: Int) {
    data class Result(val integratedLufs: Double, val samplePeak: Double)

    private val sampleRate: Int = sampleRateHz.also { require(it >= 4_000) }
    private val channels: Array<KWeighting>
    private val maxFrames = sampleRate.toLong() * MAX_SECONDS
    private var frames = 0L
    private var peak = 0.0

    // One gating block spans four consecutive 100 ms segments. Store only segment sums and
    // completed block energies, not PCM. The four-hour limit bounds block storage to < 1.2 MiB.
    private val segments = DoubleArray(SEGMENTS_PER_BLOCK)
    private var segmentCount = 0
    private var segmentEnd = boundary(1)
    private var segmentEnergy = 0.0
    private var blockEnergies = DoubleArray(128)
    private var blockCount = 0

    init {
        require(channelCount == 1 || channelCount == 2)
        val shelf = shelfCoefficients(sampleRate)
        val highPass = highPassCoefficients(sampleRate)
        channels = Array(channelCount) { KWeighting(Biquad(shelf), Biquad(highPass)) }
    }

    /**
     * Appends finite, full-scale-referenced interleaved PCM (1.0 = full scale; no clipping).
     * [offset] and [sampleCount] are in samples. Appends exceeding four hours are rejected;
     * discard the meter if any append or upstream decode fails.
     */
    fun append(samples: FloatArray, offset: Int = 0, sampleCount: Int = samples.size - offset) {
        require(offset in 0..samples.size && sampleCount in 0..(samples.size - offset))
        require(sampleCount % channelCount == 0) { "PCM must contain whole frames" }
        require(frames + sampleCount / channelCount <= maxFrames) { "PCM exceeds the four-hour limit" }

        var index = offset
        val end = offset + sampleCount
        while (index < end) {
            for (channel in 0 until channelCount) {
                val sample = samples[index++].toDouble()
                require(sample.isFinite()) { "Non-finite PCM sample" }
                peak = maxOf(peak, abs(sample))
                val weighted = channels[channel].process(sample)
                segmentEnergy += weighted * weighted
            }
            frames++
            if (frames == segmentEnd) finishSegment()
        }
    }

    /**
     * Call only after successful EOF for the entire file. Returns null when no full 400 ms
     * block survives the gates. Partial tail blocks are ignored for loudness, but all frames
     * count toward the linear sample peak (not a true peak).
     */
    fun finish(): Result? {
        val absoluteMean = meanAbove(ABSOLUTE_GATE_ENERGY) ?: return null
        // -10 LU equals one tenth of the energy; both gates still apply on the second pass.
        val gatedMean = meanAbove(maxOf(ABSOLUTE_GATE_ENERGY, absoluteMean * 0.1)) ?: return null
        return Result(LOUDNESS_OFFSET + 10.0 * log10(gatedMean), peak)
    }

    private fun finishSegment() {
        segments[segmentCount % SEGMENTS_PER_BLOCK] = segmentEnergy
        segmentEnergy = 0.0
        segmentCount++
        if (segmentCount >= SEGMENTS_PER_BLOCK) {
            val blockFrames = frames - boundary(segmentCount - SEGMENTS_PER_BLOCK)
            if (blockCount == blockEnergies.size) {
                blockEnergies = blockEnergies.copyOf(minOf(blockEnergies.size * 2, MAX_BLOCKS))
            }
            // Left and right each have weight 1, as does a single mono channel.
            blockEnergies[blockCount++] = segments.sum() / blockFrames
        }
        segmentEnd = boundary(segmentCount + 1)
    }

    // Round cumulative boundaries, not the hop size, to avoid drift at rates such as 11025 Hz.
    private fun boundary(segment: Int): Long = (segment * sampleRate.toLong() + 5) / 10

    private fun meanAbove(threshold: Double): Double? {
        var total = 0.0
        var count = 0
        for (i in 0 until blockCount) {
            val energy = blockEnergies[i]
            if (energy > threshold) {
                total += energy
                count++
            }
        }
        return if (count == 0) null else total / count
    }

    private class KWeighting(private val shelf: Biquad, private val highPass: Biquad) {
        fun process(sample: Double): Double = highPass.process(shelf.process(sample))
    }

    private data class Coefficients(val b0: Double, val b1: Double, val b2: Double, val a1: Double, val a2: Double)

    private class Biquad(private val c: Coefficients) {
        private var z1 = 0.0
        private var z2 = 0.0

        fun process(sample: Double): Double {
            val output = c.b0 * sample + z1
            z1 = c.b1 * sample - c.a1 * output + z2
            z2 = c.b2 * sample - c.a2 * output
            return output
        }
    }

    private companion object {
        const val SEGMENTS_PER_BLOCK = 4
        const val MAX_SECONDS = 4 * 60 * 60
        const val MAX_BLOCKS = MAX_SECONDS * 10 - SEGMENTS_PER_BLOCK + 1
        const val LOUDNESS_OFFSET = -0.691
        val ABSOLUTE_GATE_ENERGY = 10.0.pow((-70.0 - LOUDNESS_OFFSET) / 10.0)

        // Bilinear forms of the two K-weighting stages, matching BS.1770's 48 kHz coefficients.
        fun shelfCoefficients(rate: Int): Coefficients {
            val k = tan(PI * 1681.974450955533 / rate)
            val q = 0.7071752369554196
            val highGain = 10.0.pow(3.999843853973347 / 20.0)
            val midGain = highGain.pow(0.4996667741545416)
            val kSquared = k * k
            val a0 = 1.0 + k / q + kSquared
            return Coefficients(
                (highGain + midGain * k / q + kSquared) / a0,
                2.0 * (kSquared - highGain) / a0,
                (highGain - midGain * k / q + kSquared) / a0,
                2.0 * (kSquared - 1.0) / a0,
                (1.0 - k / q + kSquared) / a0,
            )
        }

        fun highPassCoefficients(rate: Int): Coefficients {
            val k = tan(PI * 38.13547087602444 / rate)
            val q = 0.5003270373238773
            val kSquared = k * k
            val a0 = 1.0 + k / q + kSquared
            return Coefficients(1.0, -2.0, 1.0, 2.0 * (kSquared - 1.0) / a0, (1.0 - k / q + kSquared) / a0)
        }
    }
}
