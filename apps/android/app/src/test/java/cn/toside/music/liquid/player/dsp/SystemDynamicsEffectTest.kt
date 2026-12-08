package cn.toside.music.liquid.player.dsp

import kotlin.math.sqrt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SystemDynamicsEffectTest {
    @Test
    fun preEqCutoffsPartitionIsoBandsAndCapTheTopBandAtTwentyKhz() {
        val cutoffs = DYNAMICS_BAND_CUTOFF_HZ.toList()
        val centers = listOf(31.25, 62.5, 125.0, 250.0, 500.0, 1_000.0, 2_000.0, 4_000.0, 8_000.0, 16_000.0)
        assertEquals(10, cutoffs.size)
        assertTrue(cutoffs.zipWithNext().all { (a, b) -> a < b })
        centers.zipWithNext().forEachIndexed { index, (center, nextCenter) ->
            assertEquals(sqrt(center * nextCenter), cutoffs[index].toDouble(), 0.5)
        }
        assertEquals(20_000f, cutoffs.last(), 0f)
    }

    @Test
    fun disabledPlanIgnoresEvenNonzeroControls() {
        val plan = computeDynamicsPlan(AudioEffectSettings(bassBoost = 1f, preampDb = 6f, bandGainsDb = List(10) { 12f }))
        assertFalse(plan.enabled)
        assertEquals(0f, plan.inputGainDb, 0f)
        assertEquals(List(10) { 0f }, plan.bandGainsDb)
    }

    @Test
    fun bandsWithOnlyCutsKeepTheRequestedInputGain() {
        val plan = computeDynamicsPlan(AudioEffectSettings(enabled = true, preampDb = -2f, bandGainsDb = List(10) { -5f }))
        assertTrue(plan.enabled)
        assertEquals(-2f, plan.inputGainDb, 0.001f)
    }

    @Test
    fun boostedBandsReduceInputGainToLeaveLimiterHeadroom() {
        val plan = computeDynamicsPlan(AudioEffectSettings(enabled = true, preampDb = 1f, bandGainsDb = listOf(4f)))
        assertEquals(-1.6f, plan.inputGainDb, 0.001f)
        assertEquals(-1f, plan.limiterThresholdDb, 0f)
        assertEquals(1.5f, plan.limiterAttackMs, 0f)
        assertEquals(80f, plan.limiterReleaseMs, 0f)
        assertEquals(10f, plan.limiterRatio, 0f)
    }

    @Test
    fun bassBoostRaisesTheLowEndAndDipsTwoHundredFiftyHz() {
        val bands = computeDynamicsPlan(AudioEffectSettings(enabled = true, bassBoost = 1f)).bandGainsDb
        assertEquals(5.5f, bands[0], 0.001f)
        assertEquals(4.5f, bands[1], 0.001f)
        assertEquals(-0.8f, bands[3], 0.001f)
    }

    @Test
    fun vocalClarityAddsPresenceAndCutsLowMidrange() {
        val bands = computeDynamicsPlan(AudioEffectSettings(enabled = true, vocalClarity = 1f)).bandGainsDb
        assertEquals(-1.8f, bands[3], 0.001f)
        assertEquals(2.5f, bands[6], 0.001f)
        assertEquals(3f, bands[7], 0.001f)
    }

    @Test
    fun spatialControlAddsAirToTheSystemEngine() {
        val bands = computeDynamicsPlan(AudioEffectSettings(enabled = true, spatialWidth = 1f)).bandGainsDb
        assertEquals(-0.6f, bands[3], 0.001f)
        assertEquals(1.6f, bands[8], 0.001f)
        assertEquals(2f, bands[9], 0.001f)
    }

    @Test
    fun extremeAndNonFiniteSettingsStayInsideSystemBounds() {
        val settings = AudioEffectSettings(
            enabled = true,
            bandGainsDb = listOf(Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY, Float.NaN) + List(7) { 50f },
            bassBoost = Float.POSITIVE_INFINITY,
            vocalClarity = 1f,
            spatialWidth = 1f,
            preampDb = -50f,
        )
        val plan = computeDynamicsPlan(settings)
        assertEquals(-15f, plan.inputGainDb, 0.001f)
        assertTrue(plan.bandGainsDb.all { it in -12f..12f })
        assertEquals(12f, plan.bandGainsDb.first(), 0.001f)
        assertEquals(3f, computeDynamicsPlan(AudioEffectSettings(enabled = true, preampDb = 6f)).inputGainDb, 0.001f)
    }

    @Test
    fun builtInCurvesKeepBoostsModestAndClearLowMidrange() {
        for (preset in BuiltInAudioPresets.all.filter { it.id != "off" }) {
            assertTrue(preset.id, preset.bandGainsDb.all { it <= 4.5f })
            assertTrue(preset.id, preset.bandGainsDb[3] < 0f)
            assertTrue(preset.id, preset.bandGainsDb.zipWithNext().all { (a, b) -> kotlin.math.abs(a - b) <= 3f })
        }
    }

    @Test
    fun everyBuiltInPresetProducesAFinitePlanWithSafeInputGain() {
        assertEquals(17, BuiltInAudioPresets.all.size)
        for (preset in BuiltInAudioPresets.all) {
            val plan = computeDynamicsPlan(AudioEffectSettings(enabled = preset.id != "off").withPreset(preset))
            assertEquals(preset.id, preset.id != "off", plan.enabled)
            assertEquals(preset.id, 10, plan.bandGainsDb.size)
            assertTrue(preset.id, plan.bandGainsDb.all { it in -12f..4.5f })
            assertTrue(preset.id, plan.inputGainDb in -3f..0f)
            if (plan.bandGainsDb.any { it > 0f }) assertTrue(preset.id, plan.inputGainDb < 0f)
        }
    }
}
