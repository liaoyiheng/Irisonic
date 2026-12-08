package cn.toside.music.liquid.player.dsp

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class AutoEqProfileTest {
    @Test
    fun parsesMixedProfileAndPreservesDisabledFiltersInSourceOrder() {
        val input = "\uFEFF# AutoEq profile\r\n\r\n" +
            "Preamp: -4.5 dB\r\n" +
            "Filter 2: ON PK Fc 10 Hz Gain +12 dB Q .1\r\n" +
            "Filter 4: OFF LS Fc 125 Hz Gain -12 dB Q 0.7 # retained\r\n" +
            "Filter 1: ON HS Fc 24000 Hz Gain 1.25 dB Q 20\r\n"

        assertEquals(
            AutoEqProfile(
                -4.5,
                listOf(
                    AutoEqFilter(2, true, AutoEqFilterType.PK, 10.0, 12.0, 0.1),
                    AutoEqFilter(4, false, AutoEqFilterType.LS, 125.0, -12.0, 0.7),
                    AutoEqFilter(1, true, AutoEqFilterType.HS, 24000.0, 1.25, 20.0),
                ),
            ),
            AutoEqProfileParser.parse(input),
        )
    }

    @Test
    fun defaultsMissingPreampToZero() {
        val profile = AutoEqProfileParser.parse("Filter 1: OFF PK Fc 100 Hz Gain 0 dB Q 1")
        assertEquals(0.0, profile.preampDb, 0.0)
        assertEquals(1, profile.filters.size)
    }

    @Test
    fun rejectsOutOfRangeValuesEvenForDisabledFilters() {
        listOf("-12.01", "12.01").forEach { rejectsAt("Preamp: $it dB", 1) }
        val values = listOf(
            "9.99" to "Hz Gain 0 dB Q 1",
            "24001" to "Hz Gain 0 dB Q 1",
            "100" to "Hz Gain -12.01 dB Q 1",
            "100" to "Hz Gain 12.01 dB Q 1",
            "100" to "Hz Gain 0 dB Q 0.09",
            "100" to "Hz Gain 0 dB Q 20.01",
        )
        values.forEach { (frequency, rest) ->
            rejectsAt("# header\nFilter 1: OFF PK Fc $frequency $rest", 2)
        }
    }

    @Test
    fun rejectsNonFiniteValues() {
        listOf("NaN", "Infinity", "-Infinity", "1e999").forEach {
            rejectsAt("\nPreamp: $it dB", 2)
            rejectsAt("Filter 1: ON PK Fc 100 Hz Gain 0 dB Q $it", 1)
        }
    }

    @Test
    fun rejectsUnknownAndMalformedDirectives() {
        rejectsAt("Preamp: -2 dB\n\nInclude: other.txt", 3)
        rejectsAt("Filter 1: ON LP Fc 100 Hz Gain 0 dB Q 1", 1)
        rejectsAt("Filter 0: ON PK Fc 100 Hz Gain 0 dB Q 1", 1)
        rejectsAt("Filter 1: ON PK Fc 100 Hz Gain 0 dB", 1)
    }

    @Test
    fun rejectsDuplicatePreampEvenWhenFirstIsZero() {
        rejectsAt("Preamp: 0 dB\n# comment\nPreamp: -2 dB", 3)
    }

    @Test
    fun limitsFilterCountIncludingDisabledFilters() {
        val input = (1..20).joinToString("\n") { "Filter $it: OFF PK Fc 100 Hz Gain 0 dB Q 1" }
        assertEquals(20, AutoEqProfileParser.parse(input).filters.size)
        rejectsAt("$input\nFilter 21: ON PK Fc 100 Hz Gain 0 dB Q 1", 21)
    }

    @Test
    fun limitsInputByUtf8BytesNotCharacters() {
        val input = "#\r\n#" + "é".repeat(32766)
        assertEquals(emptyList<AutoEqFilter>(), AutoEqProfileParser.parse(input).filters)
        rejectsAt("$input!", 2)
    }

    private fun rejectsAt(input: String, line: Int) {
        val error = assertThrows(AutoEqParseException::class.java) { AutoEqProfileParser.parse(input) }
        assertEquals(line, error.lineNumber)
    }
}
