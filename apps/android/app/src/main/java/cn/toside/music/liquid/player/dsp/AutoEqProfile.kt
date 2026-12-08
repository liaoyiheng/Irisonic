package cn.toside.music.liquid.player.dsp

data class AutoEqProfile(
    val preampDb: Double,
    val filters: List<AutoEqFilter>,
)

data class AutoEqFilter(
    val number: Int,
    val enabled: Boolean,
    val type: AutoEqFilterType,
    val frequencyHz: Double,
    val gainDb: Double,
    val q: Double,
)

enum class AutoEqFilterType { PK, LS, HS }

class AutoEqParseException(val lineNumber: Int, detail: String) :
    IllegalArgumentException("Line $lineNumber: $detail")

object AutoEqProfileParser {
    private const val MAX_BYTES = 64 * 1024
    private const val MAX_FILTERS = 20
    private val preampPattern = Regex("""Preamp\s*:\s*(\S+)\s+dB""")
    private val filterPattern = Regex(
        """Filter\s+([0-9]+)\s*:\s*(ON|OFF)\s+(PK|LS|HS)\s+Fc\s+(\S+)\s+Hz\s+Gain\s+(\S+)\s+dB\s+Q\s+(\S+)""",
    )
    private val decimalPattern = Regex("""[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?""")

    /** Parses Equalizer APO text; missing preamp means 0 dB. Filters remain in source order. */
    fun parse(text: String): AutoEqProfile {
        checkSize(text)
        var preampDb: Double? = null
        val filters = mutableListOf<AutoEqFilter>()
        text.removePrefix("\uFEFF").lineSequence().forEachIndexed { index, raw ->
            val line = index + 1
            val directive = raw.substringBefore('#').trim()
            if (directive.isEmpty()) return@forEachIndexed

            val preamp = preampPattern.matchEntire(directive)
            if (preamp != null) {
                if (preampDb != null) fail(line, "Duplicate preamp")
                preampDb = parseValue(preamp.groupValues[1], -12.0..12.0, "Preamp", line)
                return@forEachIndexed
            }

            val filter = filterPattern.matchEntire(directive)
                ?: fail(line, "Invalid or unsupported directive")
            if (filters.size == MAX_FILTERS) fail(line, "At most $MAX_FILTERS filters are allowed")
            filters += parseFilter(filter, line)
        }
        return AutoEqProfile(preampDb ?: 0.0, filters.toList())
    }

    private fun parseFilter(match: MatchResult, line: Int): AutoEqFilter {
        val (number, status, type, frequency, gain, q) = match.destructured
        return AutoEqFilter(
            number = number.toIntOrNull()?.takeIf { it > 0 } ?: fail(line, "Invalid filter number"),
            enabled = status == "ON",
            type = AutoEqFilterType.valueOf(type),
            frequencyHz = parseValue(frequency, 10.0..24000.0, "Frequency", line),
            gainDb = parseValue(gain, -12.0..12.0, "Gain", line),
            q = parseValue(q, 0.1..20.0, "Q", line),
        )
    }

    private fun parseValue(token: String, range: ClosedFloatingPointRange<Double>, field: String, line: Int): Double {
        val value = token.toDoubleOrNull() ?: fail(line, "$field must be a number")
        if (!value.isFinite()) fail(line, "$field must be finite")
        if (!decimalPattern.matches(token)) fail(line, "$field must be a decimal number")
        if (value !in range) fail(line, "$field must be in ${range.start}..${range.endInclusive}")
        return value
    }

    private fun checkSize(text: String) {
        // Each UTF-16 code unit contributes at least one UTF-8 byte; bound the allocation.
        val bytes = text.take(MAX_BYTES + 1).encodeToByteArray()
        if (bytes.size <= MAX_BYTES) return

        // CRLF is one line break, as it is in lineSequence().
        var line = 1
        for (index in 0 until MAX_BYTES) {
            if (bytes[index] == 10.toByte() || (bytes[index] == 13.toByte() && bytes[index + 1] != 10.toByte())) {
                line++
            }
        }
        fail(line, "Input exceeds 64 KiB in UTF-8")
    }

    private fun fail(line: Int, detail: String): Nothing = throw AutoEqParseException(line, detail)
}
