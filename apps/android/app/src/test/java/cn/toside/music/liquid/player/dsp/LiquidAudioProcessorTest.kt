package cn.toside.music.liquid.player.dsp

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor.AudioFormat
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.sin
import kotlin.math.sqrt
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder

class LiquidAudioProcessorTest {
    @Test
    fun manualPresetsChangeEqWithoutEnablingItOrChangingTools() {
        val scene = setOf("off", "cinema", "live", "late_night", "clear_vocal", "vinyl_warm")
        val genre = setOf(
            "pop", "rock", "electronic", "hip_hop", "classical", "jazz", "rnb", "acg",
            "bass_boost", "treble_boost", "acoustic",
        )
        val all = BuiltInAudioPresets.all
        assertEquals(17, all.map { it.id }.toSet().size)
        assertEquals(17, all.size)
        assertEquals(scene, all.filter { it.category == PresetCategory.SCENE }.map { it.id }.toSet())
        assertEquals(genre, all.filter { it.category == PresetCategory.GENRE }.map { it.id }.toSet())
        val custom = AudioEffectPreset("custom", "Custom", PresetCategory.CUSTOM, List(10) { 0f }, isBuiltIn = false)
        val settings = AudioEffectSettings(preampDb = -3f, spatialWidth = 0.3f, listeningEffectId = "clear_voice",
            nightCompressionEnabled = true, customPresets = listOf(custom))
        for (preset in all) {
            assertEquals(preset, BuiltInAudioPresets.findById(preset.id))
            assertTrue(preset.isBuiltIn)
            assertEquals(10, preset.bandGainsDb.size)
            assertTrue(preset.bandGainsDb.all { it in -12f..12f })
            assertTrue(listOf(preset.bassBoost, preset.vocalClarity, preset.spatialWidth).all { it in 0f..1f })
            val applied = settings.withPreset(preset)
            assertEquals(settings.mode, applied.mode)
            assertFalse(applied.manualEqEnabled)
            assertEquals(settings.listeningEffectId, applied.listeningEffectId)
            assertTrue(applied.nightCompressionEnabled)
            assertEquals(preset.id, applied.activePresetId)
            assertEquals(preset.bandGainsDb, applied.bandGainsDb)
            assertEquals(preset.bassBoost, applied.bassBoost, 0f)
            assertEquals(preset.vocalClarity, applied.vocalClarity, 0f)
            assertEquals(settings.spatialWidth, applied.spatialWidth, 0f)
            assertEquals(-3f, applied.preampDb, 0f)
            assertEquals(listOf(custom), applied.customPresets)
        }
        assertTrue(AudioEffectSettings(enabled = true).withPreset(all.first { it.id == "off" }).manualEqEnabled)
    }

    @Test
    fun normalizationRepairsMissingAndOutOfRangeControls() {
        val normalized = AudioEffectSettings(
            bandGainsDb = listOf(-30f, 25f, Float.NaN, Float.POSITIVE_INFINITY),
            bassBoost = -1f,
            vocalClarity = Float.NaN,
            spatialWidth = 3f,
            preampDb = 18f,
        ).normalized()
        assertEquals(listOf(-12f, 12f, 0f, 12f, 0f, 0f, 0f, 0f, 0f, 0f), normalized.bandGainsDb)
        assertEquals(0f, normalized.bassBoost, 0f)
        assertEquals(0f, normalized.vocalClarity, 0f)
        assertEquals(1f, normalized.spatialWidth, 0f)
        assertEquals(12f, normalized.preampDb, 0f)
        assertEquals(List(10) { -3f }, AudioEffectSettings(bandGainsDb = List(12) { -3f }).normalized().bandGainsDb)
    }

    @Test
    fun disabledProcessorPreservesPcm16AndFloatBitsAndStaysActive() {
        for (encoding in listOf(C.ENCODING_PCM_16BIT, C.ENCODING_PCM_FLOAT)) {
            for (channels in 1..2) {
                val processor = processor(AudioEffectSettings(), channels, encoding)
                assertTrue(processor.isActive)
                val input = if (encoding == C.ENCODING_PCM_16BIT) {
                    directBuffer(8).putShort(Short.MIN_VALUE).putShort((-17).toShort())
                        .putShort(0.toShort()).putShort(Short.MAX_VALUE)
                } else {
                    directBuffer(16).putInt(0x7fc01234).putFloat(-0f).putFloat(0.125f).putFloat(-1f)
                }
                input.flip()
                val expected = ByteArray(input.remaining()).also { input.duplicate().get(it) }
                processor.queueInput(input)
                assertFalse(input.hasRemaining())
                val output = processor.getOutput()
                assertArrayEquals(expected, ByteArray(output.remaining()).also { output.get(it) })
            }
        }
    }

    @Test
    fun pcm24BitAnd32BitAreProcessedAndPreserveBitsWhenDisabled() {
        for (bytes in 3..4) {
            val encoding = if (bytes == 3) C.ENCODING_PCM_24BIT else C.ENCODING_PCM_32BIT
            val shift = Int.SIZE_BITS - bytes * Byte.SIZE_BITS
            val scale = 1L shl (Int.SIZE_BITS - shift - 1)
            val samples = listOf(-scale, scale - 1, -scale / 8, scale / 8, -1L, 0L, 1L)
            val raw = ByteArray(SAMPLE_RATE / 10 * bytes) { index ->
                (samples[index / bytes % samples.size] shr (8 * (index % bytes))).toByte()
            }
            val bypass = processor(AudioEffectSettings(), encoding = encoding)
            assertArrayEquals(raw, renderPcm(bypass, raw))

            val enabled = processor(AudioEffectSettings(enabled = true, preampDb = -6f), encoding = encoding)
            for (fraction in listOf(-0.125, 0.125)) {
                val packed = ByteArray(raw.size) { index ->
                    ((scale * fraction).toLong() shr (8 * (index % bytes))).toByte()
                }
                val result = ByteBuffer.wrap(renderPcm(enabled, packed))
                result.position(result.limit() - bytes)
                var aligned = 0
                for (byte in 0 until bytes) aligned = aligned or ((result.get().toInt() and 255) shl (shift + byte * 8))
                assertEquals(fraction * 0.501187, (aligned shr shift).toDouble() / scale, 0.002)
            }
        }
    }

    @Test
    fun loudMasteredSignalWithMaxBassBoostDoesNotHardClipOrProduceClicks() {
        val settings = AudioEffectSettings(
            enabled = true,
            bassBoost = 1f,
            bandGainsDb = List(10) { if (it < 3) 12f else 0f },
        )
        val input = FloatArray(SAMPLE_RATE) { frame ->
            val phase = frame % (SAMPLE_RATE / 4)
            val drum = 0.16 * sin(2 * PI * 105 * phase / SAMPLE_RATE) * kotlin.math.exp(-phase / 720.0)
            (0.95 * sin(2 * PI * 57 * frame / SAMPLE_RATE) + drum).coerceIn(-1.0, 1.0).toFloat()
        }
        val out = render(processor(settings, channels = 2), FloatArray(input.size * 2) { index ->
            input[index / 2] * if (index % 2 == 0) 1f else 0.25f
        })
        val peak = out.maxOf { abs(it) }
        assertTrue("Peak after headroom and limiting: $peak", peak > 0f && peak <= 0.941f)
        val left = FloatArray(input.size) { out[it * 2] }
        assertTrue("Largest sample step: ${maxStep(left)}", maxStep(left) < 0.05f)
        val linkError = left.indices.maxOf { abs(out[it * 2 + 1] - left[it] * 0.25f) }
        assertTrue("Stereo gain must be linked: $linkError", linkError < 0.00001f)
        assertTrue("Limiter output repeatedly stuck on a flat peak", left.asSequence().zipWithNext()
            .count { (previous, next) -> abs(previous) > 0.9f && previous == next } < 5)
    }

    @Test
    fun vinylWarmSteadyStateAcrossManyBuffersHasNoClickSpikes() {
        val settings = AudioEffectSettings(enabled = true).withPreset(BuiltInAudioPresets.findById("vinyl_warm")!!)
        val samples = FloatArray(SAMPLE_RATE * 2 * 2) { index ->
            val phase = 2 * PI * 173 * (index / 2) / SAMPLE_RATE
            val amplitude = if (index % 2 == 0) 0.3 else 0.2
            (amplitude * sin(phase)).toFloat()
        }
        val contiguous = render(processor(settings, channels = 2), samples)
        val peak = contiguous.maxOf { abs(it) }
        assertTrue("Vinyl preset keeps the steady tone audible: $peak", peak in 0.20f..0.50f)
        val chunkedProcessor = processor(settings, channels = 2)
        val chunkSamples = 128 * 2
        var boundaryPeak = 0f
        var sampleStepPeak = 0f
        val previous = FloatArray(2)
        for (start in samples.indices step chunkSamples) {
            val end = minOf(start + chunkSamples, samples.size)
            val output = render(chunkedProcessor, samples.copyOfRange(start, end))
            assertArrayEquals(contiguous.copyOfRange(start, end), output, 0.000001f)
            for (index in output.indices) {
                val channel = index % 2
                val delta = abs(output[index] - previous[channel])
                if (start > 0 && index < 2) boundaryPeak = maxOf(boundaryPeak, delta)
                if (start + index >= 2) sampleStepPeak = maxOf(sampleStepPeak, delta)
                previous[channel] = output[index]
            }
        }
        assertTrue("Largest stereo buffer-boundary step: $boundaryPeak", boundaryPeak < 0.02f)
        assertTrue("Largest stereo adjacent sample step: $sampleStepPeak", sampleStepPeak < 0.02f)
    }

    @Test
    fun rapidParameterSweepsProduceNoClickSpikes() {
        val base = AudioEffectSettings(enabled = true, bandGainsDb = List(10) { -12f })
        val processor = processor(base)
        val frames = SAMPLE_RATE / 100
        val signal = tone(43, frames * 81, 0.27f)
        var previous = render(processor, signal.copyOfRange(0, frames)).last()
        var largestStep = 0f
        repeat(80) { index ->
            val preset = BuiltInAudioPresets.findById(if (index % 2 == 0) "cinema" else "live")!!
            val sign = if (index % 2 == 0) 1 else -1
            val settings = base.withPreset(preset).copy(bandGainsDb = List(10) { sign * 12f })
            processor.updateSettings(settings)
            val firstFrame = (index + 1) * frames
            val output = render(processor, signal.copyOfRange(firstFrame, firstFrame + frames))
            largestStep = maxOf(largestStep, abs(output.first() - previous), maxStep(output))
            previous = output.last()
        }
        assertTrue("Largest sample step during retargets: $largestStep", largestStep < 0.018f)
    }

    @Test
    fun lookaheadUsesFuturePeaksAndDrainsDelayedFramesAtEndOfStream() {
        // A positive preamp alone is fully offset by automatic headroom and now bypasses DSP.
        val processor = processor(AudioEffectSettings(enabled = true, preampDb = -0.1f))
        val input = FloatArray(1_000) { if (it == 999) 1f else 0.1f }
        val out = render(processor, input)
        assertEquals(0.09886f, out[500], 0.0001f)
        assertTrue("Gain before the upcoming peak: ${out.last()}", out.last() < out[500])
        processor.queueEndOfStream()
        val tail = processor.getOutput()
        assertTrue("The stream must include its last transient", tail.remaining() >= Float.SIZE_BYTES)
        val samples = FloatArray(tail.remaining() / Float.SIZE_BYTES) { tail.float }
        assertEquals(0.94f, samples.max(), 0.001f)
        val peakIndex = samples.indices.maxBy { samples[it] }
        assertTrue("The drained tail must include a sample before the peak", peakIndex > 0)
        val beforePeak = samples[peakIndex - 1]
        assertTrue("Gain immediately before the peak: $beforePeak", beforePeak < 0.15f)
        for (index in 1 until peakIndex) {
            val previous = samples[index - 1]
            val current = samples[index]
            assertTrue("Gain increased before the peak at sample $index: $previous to $current", current <= previous + 1e-6f)
        }
        assertTrue(processor.isEnded)
    }

    @Test
    fun addingNineDbAtOneKhzPreservesRelativeBoostWithAutomaticHeadroom() {
        val settings = AudioEffectSettings(enabled = true, bandGainsDb = List(10) { if (it == 5) 9f else 0f })
        val center = tone(1_000, SAMPLE_RATE, 0.08f)
        val bass = tone(62, SAMPLE_RATE, 0.08f)
        val centerGain = rms(render(processor(settings), center)) / rms(center)
        val bassGain = rms(render(processor(settings), bass)) / rms(bass)
        assertTrue("Relative EQ boost: ${centerGain / bassGain}", centerGain / bassGain in 2.65..3.0)
        assertTrue("1 kHz peak gain after headroom: $centerGain", centerGain in 0.97..1.02)
    }

    @Test
    fun extremeBoostsStayFiniteAndInsideFullScale() {
        val settings = AudioEffectSettings(
            enabled = true,
            bandGainsDb = List(10) { 12f },
            bassBoost = 1f,
            vocalClarity = 1f,
            spatialWidth = 1f,
            preampDb = 6f,
        )
        val input = FloatArray(SAMPLE_RATE * 2) { index ->
            val t = (index / 2).toDouble() / SAMPLE_RATE
            if (index % 2 == 0) sin(2 * PI * 62 * t).toFloat() else sin(2 * PI * 2_600 * t).toFloat()
        }
        input[1000] = Float.NaN
        input[3001] = Float.POSITIVE_INFINITY
        val output = render(processor(settings, channels = 2), input)
        assertEquals(input.size, output.size)
        assertTrue(output.all { it.isFinite() && it in -1f..1f })
        val peak = output.maxOf { abs(it) }
        assertTrue("Extreme overload peak: $peak", peak > 0f && peak <= 0.941f)
    }

    @Test
    fun stereoWidthWidensTrebleAndFeedsBassIntoTheQuietChannel() {
        val settings = AudioEffectSettings(enabled = true, spatialWidth = 1f)
        val processor = processor(settings, channels = 2)
        val treble = render(processor, stereo(tone(2_000, 4_800, 0.2f)))
        val treblePeak = 2 * (SAMPLE_RATE / 2_000 * 50 + SAMPLE_RATE / 2_000 / 4)
        assertTrue("treble side should exceed the mid component", treble[treblePeak] > treble[treblePeak] + treble[treblePeak + 1])
        assertTrue("quiet channel should get out-of-phase treble", treble[treblePeak + 1] < -0.1f * abs(treble[treblePeak]))
        processor.flush()
        val bass = render(processor, stereo(tone(40, 4_800, 0.2f)))
        val bassPeak = 2 * (SAMPLE_RATE / 40 + SAMPLE_RATE / 40 / 4)
        assertTrue("quiet channel should get in-phase bass", bass[bassPeak + 1] > 0.05f * abs(bass[bassPeak]))
    }

    @Test
    fun stereoWidthKeepsIdenticalInputChannelsIdentical() {
        val settings = AudioEffectSettings(enabled = true, spatialWidth = 1f, vocalClarity = 0.8f)
        val input = stereo(tone(1_000, 4_800, 0.2f), duplicate = true)
        val output = render(processor(settings, channels = 2), input)
        for (index in output.indices step 2) assertEquals(output[index], output[index + 1], 0f)
    }

    @Test
    fun flushClearsTheFilterTailWithoutDroppingCurrentSettings() {
        val settings = AudioEffectSettings(enabled = true, bassBoost = 1f, spatialWidth = 1f)
        val processor = processor(settings, channels = 2)
        // Leave 4 ms after the impulse so it exits the 3 ms lookahead before flush.
        val input = stereo(FloatArray(480).also { it[288] = 0.5f })
        val initial = render(processor, input)
        assertTrue(initial.any { abs(it) > 0.01f })
        assertTrue(render(processor, FloatArray(16)).any { it != 0f })
        processor.flush()
        assertArrayEquals(FloatArray(16), render(processor, FloatArray(16)), 0f)
        assertArrayEquals(initial, render(processor, input), 0f)
    }

    @Test
    fun resetClearsTheFilterTailAndPendingOutputBeforeReconfiguration() {
        val settings = AudioEffectSettings(enabled = true, bassBoost = 1f)
        val processor = processor(settings, channels = 2)
        processor.queueInput(directBuffer(8).putFloat(0.7f).putFloat(-0.5f).apply { flip() })
        processor.reset()
        assertFalse(processor.isActive)
        assertFalse(processor.getOutput().hasRemaining())
        processor.configure(AudioFormat(SAMPLE_RATE, 1, C.ENCODING_PCM_FLOAT))
        processor.flush()
        assertArrayEquals(FloatArray(8), render(processor, FloatArray(8)), 0f)
    }

    @Test
    fun pcm16SettingsChangesTakeEffectWithoutReconfigurationOrASampleJump() {
        val processor = processor(AudioEffectSettings(), encoding = C.ENCODING_PCM_16BIT)
        val sample = 4096.toShort()
        fun renderConstant(count: Int): ShortArray {
            val input = directBuffer(count * 2)
            repeat(count) { input.putShort(sample) }
            input.flip()
            processor.queueInput(input)
            val output = processor.getOutput()
            return ShortArray(count) { output.short }
        }
        assertEquals(sample, renderConstant(1).single())
        processor.updateSettings(AudioEffectSettings(enabled = true, preampDb = -6f))
        val enabled = renderConstant(SAMPLE_RATE / 5)
        assertTrue(abs(enabled.first() - sample) < 64)
        assertTrue(enabled.last() in 2_045..2_061)
        processor.updateSettings(AudioEffectSettings())
        val disabled = renderConstant(SAMPLE_RATE / 5)
        assertTrue(abs(disabled.first() - enabled.last()) < 64)
        assertEquals(sample, disabled.last())
    }

    @Test
    fun disablingFadesTheCurrentEffectBeforeResumingBitExactDryAudio() {
        val settings = AudioEffectSettings(enabled = true, preampDb = -6f)
        val handoff = processor(settings, channels = 2)
        val warmup = FloatArray(SAMPLE_RATE / 5 * 2) { 0.2f }
        render(handoff, warmup)
        handoff.updateSettings(settings.copy(manualEqEnabled = false))

        val steady = FloatArray(SAMPLE_RATE / 25 * 2) { 0.2f }
        val fading = render(handoff, steady)
        assertEquals(0.1002f, fading.first(), 0.002f)
        assertEquals(0.2f, fading.last(), 0f)
        val dry = ByteBuffer.allocate(8).order(ByteOrder.LITTLE_ENDIAN).putInt(0x7fc01234).putFloat(-0f).array()
        assertArrayEquals(dry, renderPcm(handoff, dry))

        handoff.updateSettings(settings)
        val silence = FloatArray(SAMPLE_RATE / 25 * 2)
        assertArrayEquals(silence, render(handoff, silence), 0f)
    }

    @Test
    fun lowFrequencyEqSweepCrossfadesWithoutTransientSpike() {
        val cutLow = AudioEffectSettings(enabled = true, bandGainsDb = listOf(-12f) + List(9) { 0f })
        val boostLow = AudioEffectSettings(enabled = true, bandGainsDb = listOf(12f) + List(9) { 0f })
        val processor = processor(cutLow, sampleRate = SAMPLE_RATE)
        val totalFrames = SAMPLE_RATE / 2
        val tone = tone(62, totalFrames, 0.3f, SAMPLE_RATE)
        render(processor, tone.copyOfRange(0, SAMPLE_RATE / 4))
        processor.updateSettings(boostLow)
        val transition = render(processor, tone.copyOfRange(SAMPLE_RATE / 4, totalFrames))
        val peak = transition.maxOf { abs(it) }
        assertTrue("Expected smooth crossfade peak < 0.45f, got $peak", peak < 0.45f)
    }

    @Test
    fun rapidMidFadeEqRetargetDoesNotProduceSampleJump() {
        val plus12 = AudioEffectSettings(enabled = true, bandGainsDb = listOf(12f) + List(9) { 0f })
        val minus12 = AudioEffectSettings(enabled = true, bandGainsDb = listOf(-12f) + List(9) { 0f })
        val plus6 = AudioEffectSettings(enabled = true, bandGainsDb = listOf(6f) + List(9) { 0f })
        val processor = processor(plus12, sampleRate = SAMPLE_RATE)
        val warmFrames = SAMPLE_RATE / 2
        val midFadeFrames = 376 // ~7.83 ms at 48 kHz
        val tailFrames = SAMPLE_RATE / 2
        val signal = tone(31, warmFrames + midFadeFrames + tailFrames, 0.25f, SAMPLE_RATE)
        render(processor, signal.copyOfRange(0, warmFrames))
        processor.updateSettings(minus12)
        val firstPart = render(processor, signal.copyOfRange(warmFrames, warmFrames + midFadeFrames))
        processor.updateSettings(plus6)
        val secondPart = render(processor, signal.copyOfRange(warmFrames + midFadeFrames, signal.size))
        val boundaryJump = abs(secondPart.first() - firstPart.last())
        assertTrue("Expected smooth boundary delta < 0.05f, got $boundaryJump", boundaryJump < 0.05f)
        val steadyOut = secondPart.copyOfRange(secondPart.size / 2, secondPart.size)
        val steadyIn = signal.copyOfRange(signal.size - steadyOut.size, signal.size)
        val finalGainRatio = rms(steadyOut) / rms(steadyIn)
        assertTrue("Expected unity at the boosted center after headroom, got $finalGainRatio", finalGainRatio in 0.97..1.03)
    }

    @Test
    fun leavesUnsupportedFormatsForTheSinkToPassThrough() {
        val processor = LiquidAudioProcessor()
        for ((channels, encoding) in listOf(6 to C.ENCODING_PCM_16BIT, 2 to C.ENCODING_PCM_8BIT)) {
            assertEquals(AudioFormat.NOT_SET, processor.configure(AudioFormat(SAMPLE_RATE, channels, encoding)))
            processor.flush()
            assertFalse(processor.isActive)
        }
    }

    @Test
    fun bandsNearNyquistDoNotDestabilizeLowSampleRatePlayback() {
        val sampleRate = 8_000
        val settings = AudioEffectSettings(enabled = true, bandGainsDb = List(10) { if (it >= 7) 12f else 0f })
        val input = tone(1_000, sampleRate, 0.1f, sampleRate)
        val output = render(processor(settings, sampleRate = sampleRate), input)
        assertTrue(output.all { it.isFinite() })
        assertTrue(rms(output) / rms(input) in 0.97..1.04)
    }

    private fun processor(
        settings: AudioEffectSettings,
        channels: Int = 1,
        encoding: Int = C.ENCODING_PCM_FLOAT,
        sampleRate: Int = SAMPLE_RATE,
    ) = LiquidAudioProcessor().apply {
        updateSettings(settings)
        val format = AudioFormat(sampleRate, channels, encoding)
        assertEquals(format, configure(format))
        flush()
    }

    private fun render(processor: LiquidAudioProcessor, samples: FloatArray): FloatArray {
        val input = directBuffer(samples.size * Float.SIZE_BYTES)
        samples.forEach { input.putFloat(it) }
        input.flip()
        processor.queueInput(input)
        val output = processor.getOutput()
        return FloatArray(output.remaining() / Float.SIZE_BYTES) { output.float }
    }

    private fun tone(frequency: Int, count: Int, amplitude: Float, sampleRate: Int = SAMPLE_RATE) =
        FloatArray(count) { amplitude * sin(2 * PI * frequency * it / sampleRate).toFloat() }

    private fun stereo(left: FloatArray, duplicate: Boolean = false) = FloatArray(left.size * 2) { index ->
        if (duplicate || index % 2 == 0) left[index / 2] else 0f
    }

    private fun renderPcm(processor: LiquidAudioProcessor, samples: ByteArray): ByteArray {
        val input = directBuffer(samples.size).put(samples).apply { flip() }
        processor.queueInput(input)
        assertFalse(input.hasRemaining())
        val output = processor.getOutput()
        return ByteArray(output.remaining()).also { output.get(it) }
    }

    private fun maxStep(samples: FloatArray): Float =
        (1 until samples.size).maxOf { abs(samples[it] - samples[it - 1]) }

    private fun rms(samples: FloatArray): Double {
        val first = samples.size / 10
        return sqrt((first until samples.size).sumOf { (samples[it] * samples[it]).toDouble() } / (samples.size - first))
    }

    private fun directBuffer(size: Int): ByteBuffer = ByteBuffer.allocateDirect(size).order(ByteOrder.nativeOrder())

    private companion object {
        const val SAMPLE_RATE = 48_000
    }
}
