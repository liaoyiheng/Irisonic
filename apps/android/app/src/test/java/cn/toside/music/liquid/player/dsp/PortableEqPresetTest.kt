package cn.toside.music.liquid.player.dsp

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

class PortableEqPresetTest {
    @Test
    fun roundTripsUnicodeAndAllFilterTypes() {
        val preset = PortableEqPreset(
            name = "低音 🎵\n\"Mix\"\\",
            preampDb = -12f,
            graphicGainsDb = listOf(-12f, -2f, -1.25f, -0f, 1f, 2f, 3f, 4f, 5f, 12f),
            parametricBands = listOf(
                ParametricEqBand(ParametricEqType.PEAK, 10f, -12f, 0.1f),
                ParametricEqBand(ParametricEqType.LOW_SHELF, 150f, 0.25f, 0.75f, enabled = false),
                ParametricEqBand(ParametricEqType.HIGH_SHELF, 24_000f, 12f, 20f),
            ),
        )
        assertEquals(preset, PortableEqPreset.decode(checkNotNull(PortableEqPreset.encode(preset))))
    }

    @Test
    fun readsWireFixtureWithoutImportingPlaybackSettings() {
        val input = document(
            bands = "[$band]",
            extras = ""","mode":"off","loudness_mode":"track","headphone_compensation":{}""",
        )
        assertEquals(
            PortableEqPreset(
                "Reference", -2.5f, List(10) { 0f },
                listOf(ParametricEqBand(ParametricEqType.HIGH_SHELF, 24000f, 3f, 0.1f, enabled = false)),
            ),
            decode(input),
        )
    }

    @Test
    fun rejectsMissingWrongTypedAndOutOfRangeFields() {
        val valid = document(bands = "[$band]")
        val invalid = listOf(
            "[]", "$valid false", valid.replace("\"schema_version\":1,", ""),
            valid.replace("\"schema_version\":1", "\"schema_version\":2"),
            valid.replace("\"schema_version\":1", "\"schema_version\":\"1\""),
            valid.replace("\"schema_version\":1", "\"schema_version\":1.0000000000000000001"),
            valid.replace("\"Reference\"", "null"),
            valid.replace("\"Reference\"", "\"bad\nname\""),
            valid.replace("\"Reference\"", "\"\\uD800\""),
            valid.replace("\"name\":\"Reference\",", ""),
            valid.replace("\"preamp_db\":-2.5,", ""),
            valid.replace("-2.5", "12.0000001"),
            valid.replace("-2.5", "-12.1"),
            valid.replace("-2.5", "NaN"),
            valid.replace("-2.5", "1e999"),
            valid.replace("-2.5", "01"),
            valid.replace("\"graphic_gains_db\":$graphic,", ""),
            valid.substringBeforeLast(",\"parametric_bands\"") + "}",
            document(graphic = "[0]"),
            document(graphic = graphic.replaceFirst("0", "13")),
            document(graphic = graphic.replaceFirst("0", "\"0\"")),
            document(bands = "{}"),
            document(bands = "[$band,${band.replace("high_shelf", "notch")}]"),
            document(bands = "[${band.replace("\"enabled\":false,", "")}]"),
            document(bands = "[${band.replace("false", "\"false\"")}]"),
            document(bands = "[${band.replace("24000", "24000.01")}]"),
            document(bands = "[${band.replace("24000", "9")}]"),
            document(bands = "[${band.replace("\"gain_db\":3", "\"gain_db\":-13")}]"),
            document(bands = "[${band.replace("0.1", "0.099999999999999999")}]"),
            document(bands = "[${band.replace("0.1", "21")}]"),
        )
        for (input in invalid) assertNull(input, decode(input))
    }

    @Test
    fun enforcesBandCountAndUtf8ByteLimit() {
        assertNotNull(decode(document(bands = List(20) { band }.joinToString(",", "[", "]"))))
        assertNull(decode(document(bands = List(21) { band }.joinToString(",", "[", "]"))))
        val malformed = document().encodeToByteArray()
        val nameOffset = document().indexOf("Reference")
        malformed[nameOffset] = 0xC0.toByte()
        malformed[nameOffset + 1] = 0xAF.toByte()
        assertNull(PortableEqPreset.decode(malformed))
        val padded = document().padEnd(PortableEqPreset.MAX_BYTES)
        assertNotNull(decode(padded))
        assertNull(decode("$padded "))
    }

    @Test
    fun refusesToEncodeInvalidPresets() {
        val preset = checkNotNull(decode(document(bands = "[$band]")))
        val invalid = listOf(
            preset.copy(name = "高".repeat(22_000)),
            preset.copy(name = "\uD800"),
            preset.copy(preampDb = Float.NaN),
            preset.copy(graphicGainsDb = List(10) { Float.POSITIVE_INFINITY }),
            preset.copy(graphicGainsDb = List(9) { 0f }),
            preset.copy(parametricBands = List(21) { preset.parametricBands.single() }),
            preset.copy(parametricBands = listOf(preset.parametricBands.single().copy(q = 0f))),
        )
        for (value in invalid) assertNull(PortableEqPreset.encode(value))
    }

    private fun decode(input: String) = PortableEqPreset.decode(input.encodeToByteArray())

    private fun document(graphic: String = this.graphic, bands: String = "[]", extras: String = "") =
        """{"schema_version":1,"name":"Reference","preamp_db":-2.5,"graphic_gains_db":$graphic,"parametric_bands":$bands$extras}"""

    private val graphic = "[0,0,0,0,0,0,0,0,0,0]"
    private val band = """{"type":"high_shelf","enabled":false,"frequency_hz":24000,"gain_db":3,"q":0.1}"""
}
