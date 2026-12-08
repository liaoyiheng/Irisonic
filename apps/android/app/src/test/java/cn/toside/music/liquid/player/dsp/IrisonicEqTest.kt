package cn.toside.music.liquid.player.dsp

import kotlin.math.PI
import kotlin.math.sin
import kotlin.math.sqrt
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class IrisonicEqTest {
    @Test
    fun lowFrequencyPeakShapesResponseAndReservesGain() {
        val settings = AudioEffectSettings(
            mode = AudioEffectMode.IRISONIC,
            manualEqEnabled = true,
            preampDb = 6f,
            parametricBands = listOf(ParametricEqBand(ParametricEqType.PEAK, 31f, 6f, GRAPHIC_EQ_Q)),
        )
        assertEquals(1.0, toneGain(settings, 31), 0.002)
        assertEquals(0.501, toneGain(settings, 1_000), 0.002)
    }

    @Test
    fun invalidDisabledAndNyquistBandsDoNotConsumeHeadroom() {
        val settings = AudioEffectSettings(
            mode = AudioEffectMode.IRISONIC,
            manualEqEnabled = true,
            bandGainsDb = List(10) { if (it >= 7) 12f else 0f },
            parametricBands = listOf(
                ParametricEqBand(ParametricEqType.PEAK, 4_000f, 12f, 1f),
                ParametricEqBand(ParametricEqType.PEAK, 5_000f, 12f, 1f),
                ParametricEqBand(ParametricEqType.PEAK, 1_000f, 12f, Float.NaN),
                ParametricEqBand(ParametricEqType.PEAK, 1_000f, 12f, 1f, enabled = false),
            ),
        )
        assertEquals(1.0, toneGain(settings, 1_000, sampleRate = 8_000), 0.001)
        val valid = settings.copy(parametricBands = listOf(ParametricEqBand(ParametricEqType.PEAK, 3_900f, 6f, 1f)))
        assertEquals(1.0, toneGain(valid, 3_900, sampleRate = 8_000), 0.002)
        assertEquals(0.501, toneGain(valid, 1_000, sampleRate = 8_000), 0.002)
    }

    @Test
    fun importedHeadphoneCompensationIsIndependentAndOptIn() {
        val settings = AudioEffectSettings(
            mode = AudioEffectMode.IRISONIC,
            manualEqEnabled = true,
            parametricBands = listOf(ParametricEqBand(ParametricEqType.PEAK, 1_000f, -6f, 1f)),
            headphoneCompensation = AutoEqProfileParser.parse(
                "Preamp: -3 dB\nFilter 1: ON LS Fc 100 Hz Gain -6 dB Q 0.707",
            ).toHeadphoneCompensation("Headphones"),
        )
        assertEquals(0.501, toneGain(settings, 1_000), 0.002)
        val enabled = settings.copy(headphoneCompensation = settings.headphoneCompensation.copy(enabled = true))
        assertEquals(0.355, toneGain(enabled, 1_000), 0.002)
        assertEquals(0.355, toneGain(enabled.copy(manualEqEnabled = false), 20), 0.003)
        for (mode in listOf(AudioEffectMode.OFF, AudioEffectMode.SYSTEM)) {
            val chain = StereoDspChain(48_000, 1)
            chain.setSettings(enabled.copy(enabled = true, mode = mode), immediately = true)
            assertTrue(chain.canBypass)
        }
    }

    @Test
    fun persistenceKeepsTheTwoLayersAndExplicitModeIndependent() {
        val band = ParametricEqBand(ParametricEqType.HIGH_SHELF, 8_000f, -1f, 0.707f)
        val settings = AudioEffectSettings(
            mode = AudioEffectMode.SYSTEM,
            parametricBands = listOf(band),
            headphoneCompensation = HeadphoneCompensation(true, "Profile", -6f, listOf(band.copy(enabled = false))),
        )
        assertEquals(settings, Json.decodeFromString<AudioEffectSettings>(Json.encodeToString(settings)))
        assertEquals(AudioEffectMode.IRISONIC, Json.decodeFromString<AudioEffectSettings>("""{"enabled":true}""").mode)
    }

    private fun toneGain(settings: AudioEffectSettings, frequency: Int, sampleRate: Int = 48_000): Double {
        val dsp = StereoDspChain(sampleRate, 1)
        dsp.setSettings(settings.normalized(), immediately = true)
        var inputEnergy = 0.0
        var outputEnergy = 0.0
        repeat(sampleRate) { frame ->
            val input = (0.1 * sin(2 * PI * frequency * frame / sampleRate)).toFloat()
            dsp.processFrame(input)
            if (frame >= sampleRate / 2) {
                inputEnergy += input * input
                outputEnergy += dsp.outputLeft * dsp.outputLeft
            }
        }
        return sqrt(outputEnergy / inputEnergy)
    }
}
