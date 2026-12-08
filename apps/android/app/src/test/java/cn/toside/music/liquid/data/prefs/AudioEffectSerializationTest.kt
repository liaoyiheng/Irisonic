package cn.toside.music.liquid.data.prefs

import cn.toside.music.liquid.player.dsp.AudioEffectPreset
import cn.toside.music.liquid.player.dsp.AudioEffectSettings
import cn.toside.music.liquid.player.dsp.PresetCategory
import org.junit.Assert.assertEquals
import org.junit.Test

class AudioEffectSerializationTest {
    @Test
    fun defaultSettingsRoundTrip() {
        val settings = AudioEffectSettings()
        assertEquals(settings, decodeAudioEffectSettings(encodeAudioEffectSettings(settings)))
    }

    @Test
    fun roundTripPreservesAllControlsAndCustomPresets() {
        val gains = listOf(-6f, -5f, -4f, -3f, -2f, 1f, 2f, 3f, 4f, 5f)
        val presets = listOf(
            AudioEffectPreset("custom_1", "暖声", PresetCategory.CUSTOM, gains, 0.5f, 0.25f, 0.75f, false),
            AudioEffectPreset("custom_2", "临场", PresetCategory.CUSTOM, gains.reversed(), isBuiltIn = false),
        )
        val settings = AudioEffectSettings(
            enabled = true,
            activePresetId = "custom_1",
            bandGainsDb = gains,
            bassBoost = 0.5f,
            vocalClarity = 0.25f,
            spatialWidth = 0.75f,
            preampDb = -3f,
            customPresets = presets,
        )
        assertEquals(settings, decodeAudioEffectSettings(encodeAudioEffectSettings(settings)))
    }

    @Test
    fun decodeClampsControlsAndPadsMissingBands() {
        val settings = decodeAudioEffectSettings(
            """{"enabled":true,"bandGainsDb":[42,-24],"bassBoost":8,"vocalClarity":-2,"spatialWidth":1.5,"preampDb":32}""",
        )
        assertEquals(
            AudioEffectSettings(
                enabled = true,
                bandGainsDb = listOf(12f, -12f, 0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f),
                bassBoost = 1f,
                vocalClarity = 0f,
                spatialWidth = 1f,
                preampDb = 12f,
            ),
            settings,
        )
    }

    @Test
    fun missingOrCorruptJsonFallsBackToDefaults() {
        for (raw in listOf(null, "", "  ", "{bad JSON", """{"enabled":true,"bandGainsDb":[{}]}""")) {
            assertEquals(AudioEffectSettings(), decodeAudioEffectSettings(raw))
        }
    }

    @Test
    fun unknownFieldsDoNotDiscardKnownSettings() {
        val raw = """{"enabled":true,"futureControl":{"value":1}}"""
        assertEquals(AudioEffectSettings(enabled = true), decodeAudioEffectSettings(raw))
    }
}
