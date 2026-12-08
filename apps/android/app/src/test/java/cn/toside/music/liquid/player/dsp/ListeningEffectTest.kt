package cn.toside.music.liquid.player.dsp

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor.AudioFormat
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.log10
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

class ListeningEffectTest {
    private val irisonic = AudioEffectSettings().withMode(AudioEffectMode.IRISONIC)
    private val flat = List(10) { 0f }

    @Test
    fun freshAndExplicitManualSwitchRoundTripIndependentlyFromLegacyAlias() {
        val legacy = Json.decodeFromString<AudioEffectSettings>(
            """{"enabled":true,"bandGainsDb":[-4,1,0,0,0,0,0,0,0,0]}""",
        )
        assertTrue(legacy.manualEqEnabled)
        assertEquals(-4f, legacy.bandGainsDb.first(), 0f)
        assertFalse(irisonic.manualEqEnabled)
        assertEquals(irisonic, Json.decodeFromString<AudioEffectSettings>(Json.encodeToString(irisonic)))
        assertTrue(legacy.withMode(AudioEffectMode.SYSTEM).withMode(AudioEffectMode.IRISONIC).manualEqEnabled)
    }

    @Test
    fun manualPresetDoesNotChangeModeSelectionToolsOrManualSwitch() {
        val start = irisonic.withMode(AudioEffectMode.SYSTEM).copy(
            listeningEffectId = "space", spatialWidth = 0.5f, loudnessMode = LoudnessMode.TRACK,
            headphoneCompensation = HeadphoneCompensation(enabled = true), nightCompressionEnabled = true,
        )
        val preset = AudioEffectPreset("eq", "EQ", PresetCategory.CUSTOM, List(10) { -2f }, spatialWidth = 1f)
        assertEquals(start.copy(activePresetId = "eq", bandGainsDb = preset.bandGainsDb), start.withPreset(preset))
    }

    @Test
    fun dryUntilAnActualLayerRunsAndOffSystemIgnoreAllLayers() {
        val unresolved = irisonic.copy(listeningEffectId = "unloaded", loudnessMode = LoudnessMode.TRACK)
        assertTrue(chain(unresolved).canBypass)
        val resolved = scene(flat, widthRatio = 1.16f)
        assertTrue(chain(resolved, channels = 1).canBypass)
        assertFalse(chain(resolved).canBypass)
        for (mode in listOf(AudioEffectMode.OFF, AudioEffectMode.SYSTEM)) {
            assertTrue(chain(resolved.withMode(mode).copy(nightCompressionEnabled = true)).canBypass)
        }
        assertFalse(chain(irisonic.copy(nightCompressionEnabled = true)).canBypass)
        assertFalse(chain(irisonic.copy(headphoneCompensation = HeadphoneCompensation(true, preampDb = -4f))).canBypass)
        assertFalse(chain(unresolved.copy(replayGain = ReplayGainSelection(ReplayGainMode.Track, -4.0, null))).canBypass)
    }

    @Test
    fun stereoWidthMultipliesSideAtLowAndHighFrequenciesWithoutChangingTheMidRelativeToHeadroom() {
        // The old ID must not affect the new scene's response.
        val chain = chain(scene(flat, widthRatio = 1.16f).copy(activePresetId = "cinema"))
        for (frequency in listOf(80, 8_000)) {
            var sumInputSquares = 0.0
            var sumMidSquares = 0.0
            var sumSideSquares = 0.0
            repeat(4_800) { frame ->
                val tone = (0.1 * sin(2 * PI * frequency * frame / 48_000)).toFloat()
                chain.processFrame(2f * tone, 0f)
                if (frame >= 2_400) {
                    val sum = chain.outputLeft + chain.outputRight
                    val difference = chain.outputLeft - chain.outputRight
                    sumInputSquares += (2f * tone) * (2f * tone)
                    sumMidSquares += sum * sum
                    sumSideSquares += difference * difference
                }
            }
            assertEquals(1.16, sqrt(sumSideSquares / sumMidSquares), 0.0001)
            assertEquals(1 / 1.16, sqrt(sumMidSquares / sumInputSquares), 0.0001)
        }
    }

    @Test
    fun stackedPositiveFiltersReserveBothLayersHeadroom() {
        val gain = List(10) { if (it == 5) 6f else 0f }
        val sceneOnly = scene(gain).copy(bandGainsDb = gain)
        val stacked = sceneOnly.copy(manualEqEnabled = true)
        assertEquals(1.0, toneGain(sceneOnly, 1_000), 0.0001)
        assertEquals(1.0, toneGain(stacked, 1_000), 0.0001)
        assertEquals(0.5012, toneGain(sceneOnly, 20), 0.001)
        assertEquals(0.2512, toneGain(stacked, 20), 0.001)
    }

    @Test
    fun legacyEffectsShapeTheirTargetBandsWithConservativeHeadroom() {
        val effects = factoryEffects()
        val comparisons = mapOf(
            "smooth_voice" to (500 to 8_000),
            "clear_voice" to (2_000 to 250),
            "soft_sibilance" to (1_000 to 8_000),
            "deep_bass" to (62 to 250),
            "vinyl_warmth" to (125 to 8_000),
            "bass_control" to (1_000 to 62),
            "airy_detail" to (8_000 to 250),
            "small_speaker" to (2_000 to 62),
            "stage_presence" to (4_000 to 250),
            "open_instrumental" to (1_000 to 250),
        )
        val flatMonoIds = setOf("original", "wide_stereo", "focused_stereo")
        val legacy = effects.filterValues { it.category == "legacy" || it.category == "original" }
        assertEquals(comparisons.keys + flatMonoIds, legacy.keys)
        for ((id, effect) in legacy) {
            val settings = scene(effect)
            if (id in flatMonoIds) {
                assertTrue("$id must leave mono dry", chain(settings, channels = 1).canBypass)
                continue
            }
            val (favored, reduced) = comparisons.getValue(id)
            val relativeDb = 20 * log10(toneGain(settings, favored) / toneGain(settings, reduced))
            assertTrue("$id: $relativeDb dB at $favored vs $reduced Hz", relativeDb > 1.0)
            for (frequency in EQ_BAND_FREQUENCIES_HZ) {
                assertTrue("$id at $frequency Hz", toneGain(settings, frequency) <= 1.001)
            }
        }
    }

    @Test
    fun legacyEffectsKeepReferenceSignalsWithinLoudnessBudget() {
        val profiles = mapOf(
            "broadband" to referencePcm(listOf(63, 125, 250, 500, 1000, 2000, 4000, 8000, 12000),
                List(9) { 1.0 }, 0.30),
            "voice-weighted" to referencePcm(listOf(125, 250, 500, 1000, 2000, 4000, 8000),
                listOf(0.28, 0.8, 1.0, 0.72, 0.52, 0.22, 0.07), 0.10),
            "bass-weighted" to referencePcm(listOf(31, 62, 125, 250, 500, 1000, 2000, 4000, 8000),
                listOf(1.0, 1.0, 0.82, 0.46, 0.3, 0.23, 0.18, 0.1, 0.04), 0.30),
        )
        val effects = factoryEffects().filterValues { it.category == "legacy" || it.category == "original" }
        for ((name, input) in profiles) {
            val reference = integratedLoudness(input)
            for ((id, effect) in effects) {
                val dsp = chain(scene(effect))
                val output = FloatArray(input.size)
                for (i in input.indices step 2) {
                    dsp.processFrame(input[i], input[i + 1])
                    output[i] = dsp.outputLeft
                    output[i + 1] = dsp.outputRight
                }
                val delta = integratedLoudness(output) - reference
                println("$name $id: ${"%.2f".format(java.util.Locale.ROOT, delta)} LU")
                assertTrue("$name $id: $delta LU", delta in -2.2..0.05)
            }
        }
    }

    @Test
    fun legacyStereoEffectsChangeTheSideRelativeToTheMid() {
        val targets = mapOf(
            "wide_stereo" to 1.14..1.18,
            "stage_presence" to 1.04..1.10,
            "focused_stereo" to 0.80..0.88,
            "open_instrumental" to 1.06..1.12,
        )
        val effects = factoryEffects()
        for ((id, target) in targets) {
            val effect = effects.getValue(id)
            val stereo = chain(scene(effect))
            var midEnergy = 0.0
            var sideEnergy = 0.0
            repeat(9_600) { frame ->
                val tone = (0.2 * sin(2 * PI * 1_000 * frame / 48_000)).toFloat()
                stereo.processFrame(tone, 0f)
                if (frame >= 4_800) {
                    val mid = stereo.outputLeft + stereo.outputRight
                    val side = stereo.outputLeft - stereo.outputRight
                    midEnergy += mid * mid
                    sideEnergy += side * side
                }
            }
            val ratio = sqrt(sideEnergy / midEnergy)
            assertTrue("$id side/mid ratio: $ratio", ratio in target)
        }
    }

    @Test
    fun factoryEffectsRespectSamplePeakLimitOnHotStereoTransients() {
        for ((id, effect) in factoryEffects()) {
            val stereo = chain(scene(effect))
            var peak = 0f
            repeat(4_800) { frame ->
                val sample = if (frame % 601 == 0) 1f else 0f
                stereo.processFrame(sample, if (frame % 2 == 0) -sample else sample)
                peak = maxOf(peak, abs(stereo.outputLeft), abs(stereo.outputRight))
            }
            if (id == "original") assertEquals(1f, peak, 0f)
            else assertTrue("$id sample peak: $peak", peak > 0f && peak <= 0.941f)
        }
    }

    @Test
    fun newToneModesDistinguishPunchFromSubBassAndKeepSpeakerBassBelowPresence() {
        val effects = factoryEffects()
        val punch = scene(effects.getValue("punch"))
        val subBass = scene(effects.getValue("sub_bass"))
        val speaker = scene(effects.getValue("speaker_clarity"))
        assertTrue(toneGain(punch, 125) > toneGain(punch, 62))
        assertTrue(toneGain(subBass, 62) > toneGain(subBass, 125))
        assertTrue(toneGain(speaker, 2_000) > toneGain(speaker, 31))
    }

    @Test
    fun voiceReducesLoudSibilanceAndLeavesQuietHighsAndLoudLowsAlone() {
        val voice = scene(factoryEffects().getValue("vocal_focus").copy(graphicGainsDb = flat))
        for (rate in listOf(44_100, 48_000, 96_000)) {
            assertEquals(1.0, toneGain(voice, 6_000, level = 0.02, rate = rate), 0.0001)
            assertEquals(1.0, toneGain(voice, 500, level = 0.30, rate = rate), 0.0001)
            assertTrue(toneGain(voice, 6_000, level = 0.30, rate = rate) in 0.52..0.65)
        }
        assertTrue(chain(voice, channels = 1, rate = 8_000).canBypass)
    }

    @Test
    fun speechAndNightUseOneLinkedCompressorEvenWithIndependentNightSwitchEnabled() {
        val effects = factoryEffects()
        for ((id, target) in mapOf("speech" to (-27.0 to 2.5), "night_listen" to (-24.0 to 3.0))) {
            val settings = scene(effects.getValue(id).copy(graphicGainsDb = flat))
            for (nightSwitch in listOf(false, true)) {
                val dsp = chain(settings.copy(nightCompressionEnabled = nightSwitch))
                repeat(48_000) { dsp.processFrame(0.5f, -0.02f) }
                val expected = (10.0.pow(target.first / 20.0) / 0.5).pow(1.0 - 1.0 / target.second)
                assertEquals(expected, dsp.outputLeft / 0.5, 0.0001)
                assertEquals(expected, dsp.outputRight / -0.02, 0.0001)
            }
        }
    }

    @Test
    fun crossfeedPreservesSteadyCenterAndFeedsMoreBassThanTrebleIntoTheOppositeChannel() {
        val settings = scene(factoryEffects().getValue("headphone_front"))
        val dsp = chain(settings)
        repeat(2_400) { dsp.processFrame(0.25f, 0.25f) }
        assertEquals(0.25f, dsp.outputLeft, 0.00001f)
        assertEquals(0.25f, dsp.outputRight, 0.00001f)
        repeat(2_400) { dsp.processFrame(0f, 0.25f) }
        assertEquals(10.0.pow(-12.0 / 20.0), (dsp.outputLeft / dsp.outputRight).toDouble(), 0.0001)
        fun crossEnergy(frequency: Int): Double {
            var energy = 0.0
            repeat(4_800) { frame ->
                dsp.processFrame(0f, (0.25 * sin(2 * PI * frequency * frame / 48_000)).toFloat())
                if (frame >= 2_400) energy += dsp.outputLeft * dsp.outputLeft
            }
            return energy
        }
        assertTrue(crossEnergy(100) > 50 * crossEnergy(8_000))
        assertTrue(chain(settings, channels = 1).canBypass)
    }

    @Test
    fun roomAndHallDrainExactReflectionTapsAtEofAndClearThemOnSeek() {
        val effects = factoryEffects()
        val spaces = mapOf(
            "live_room" to listOf(13 to 0.10f, 29 to 0.05f),
            "concert_hall" to listOf(23 to 0.10f, 47 to 0.07f, 79 to 0.04f),
        )
        for (rate in listOf(44_100, 48_000, 96_000)) {
            for ((id, taps) in spaces) verifyReflections(effects.getValue(id), taps, rate)
        }
    }

    private fun verifyReflections(effect: ListeningEffectPreset, taps: List<Pair<Int, Float>>, rate: Int) {
        val settings = scene(effect.copy(graphicGainsDb = flat))
        val processor = LiquidAudioProcessor().apply {
            updateSettings(settings)
            configure(AudioFormat(rate, 2, C.ENCODING_PCM_FLOAT))
            flush()
        }
        val direct = 0.5f / (1f + taps.sumOf { it.second.toDouble() }.toFloat())
        fun frames(ms: Int) = (rate * ms / 1_000.0).roundToInt()
        fun queue(left: Float) {
            val input = ByteBuffer.allocateDirect(8).order(ByteOrder.LITTLE_ENDIAN)
            input.putFloat(left).putFloat(0f).flip()
            processor.queueInput(input)
            assertEquals(0f, processor.getOutput().order(ByteOrder.LITTLE_ENDIAN).getFloat(0), 0f)
        }
        queue(0.5f)
        processor.queueEndOfStream()
        val output = processor.getOutput().order(ByteOrder.LITTLE_ENDIAN)
        assertEquals((frames(3) + frames(taps.last().first)) * 8, output.remaining())
        assertEquals(direct, output.getFloat((frames(3) - 1) * 8), 0.00001f)
        for ((i, tap) in taps.withIndex()) {
            val offset = (frames(3) + frames(tap.first) - 1) * 8
            val channel = if (i % 2 == 0) 4 else 0
            assertEquals(direct * tap.second, output.getFloat(offset + channel), 0.00001f)
            assertEquals(0f, output.getFloat(offset + 4 - channel), 0.00001f)
        }
        assertTrue(processor.isEnded)
        processor.flush()
        queue(0.5f)
        processor.flush()
        queue(0f)
        processor.queueEndOfStream()
        val afterSeek = processor.getOutput().order(ByteOrder.LITTLE_ENDIAN)
        assertEquals(frames(3) * 8, afterSeek.remaining())
        while (afterSeek.hasRemaining()) assertEquals(0f, afterSeek.float, 0f)
        assertTrue(chain(settings, channels = 1, rate = rate).canBypass)
        assertFalse(chain(scene(effect), channels = 1, rate = rate).canBypass)
    }

    @Test
    fun spatialSwitchesFadeAndReturnToDryOriginal() {
        val effects = factoryEffects()
        val dsp = chain(scene(effects.getValue("headphone_front")))
        repeat(4_800) { dsp.processFrame(0.2f, 0f) }
        for (id in listOf("concert_hall", "original", "live_room", "original", "concert_hall", "original")) {
            dsp.setSettings(scene(effects.getValue(id)), immediately = false)
            repeat(9_600) { frame ->
                val left = dsp.outputLeft
                val right = dsp.outputRight
                dsp.processFrame(0.2f, 0f)
                assertTrue("$id left progression at frame $frame", abs(dsp.outputLeft - left) < 0.003f)
                assertTrue("$id right progression at frame $frame", abs(dsp.outputRight - right) < 0.003f)
            }
            if (id == "original") {
                assertTrue(dsp.canBypass)
                assertEquals(0, dsp.pendingFrames)
                assertEquals(0.2f, dsp.outputLeft, 0f)
                assertEquals(0f, dsp.outputRight, 0f)
            } else {
                assertTrue("$id must reach audible cross-channel output", dsp.outputRight > 0.01f)
            }
        }
    }

    private fun factoryEffects() = parseListeningEffects(File("../../../shared/audio/listening-effects.json").readText())
        .associateBy { it.id }

    private fun referencePcm(frequencies: List<Int>, energy: List<Double>, sideFraction: Double): FloatArray {
        val pcm = FloatArray(2 * 48_000 * 2)
        val midScale = 0.02 * sqrt(1.0 - sideFraction)
        val sideScale = 0.02 * sqrt(sideFraction)
        for (i in frequencies.indices) {
            val radiansPerFrame = 2 * PI * frequencies[i] / 48_000
            val amplitude = sqrt(energy[i])
            for (frame in 0 until pcm.size / 2) {
                val angle = radiansPerFrame * frame + i * i
                val mid = amplitude * sin(angle) * midScale
                val side = amplitude * cos(angle) * sideScale
                pcm[frame * 2] += (mid + side).toFloat()
                pcm[frame * 2 + 1] += (mid - side).toFloat()
            }
        }
        return pcm
    }

    private fun integratedLoudness(pcm: FloatArray): Double = IntegratedLoudnessMeter(48_000, 2).let { meter ->
        // Exclude the first 250 ms, including the filter settling and limiter lookahead.
        meter.append(pcm, offset = 2 * 12_000)
        checkNotNull(meter.finish()).integratedLufs
    }

    private fun toneGain(settings: AudioEffectSettings, frequency: Int, level: Double = 0.1, rate: Int = 48_000): Double {
        val chain = chain(settings, channels = 1, rate = rate)
        var inputSquares = 0.0
        var outputSquares = 0.0
        repeat(rate / 5) { frame ->
            val sample = (level * sin(2 * PI * frequency * frame / rate)).toFloat()
            chain.processFrame(sample)
            if (frame >= rate / 10) {
                inputSquares += sample * sample
                outputSquares += chain.outputLeft * chain.outputLeft
            }
        }
        return sqrt(outputSquares / inputSquares)
    }

    private fun scene(gains: List<Float>, widthRatio: Float = 1f) =
        scene(ListeningEffectPreset("space", "spatial", "Space", "Test", gains, widthRatio))

    private fun scene(effect: ListeningEffectPreset) = irisonic.copy(
        listeningEffectId = effect.id,
        resolvedListeningEffect = effect,
    )

    private fun chain(settings: AudioEffectSettings, channels: Int = 2, rate: Int = 48_000) = StereoDspChain(rate, channels).apply {
        setSettings(settings, immediately = true)
    }
}
