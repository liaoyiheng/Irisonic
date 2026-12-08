package cn.toside.music.liquid.player.dsp

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.math.BigDecimal
import java.nio.charset.CharacterCodingException

/** Version 1 interchange data for the user EQ layer only. */
data class PortableEqPreset(
    val name: String,
    val preampDb: Float,
    val graphicGainsDb: List<Float>,
    val parametricBands: List<ParametricEqBand>,
) {
    companion object {
        const val MAX_BYTES = 64 * 1024
        private const val SCHEMA_VERSION = 1
        private val jsonNumber = Regex("-?(?:0|[1-9][0-9]*)(?:\\.[0-9]+)?(?:[eE][+-]?[0-9]+)?")
        private val bandTypes = mapOf(
            "peak" to ParametricEqType.PEAK,
            "low_shelf" to ParametricEqType.LOW_SHELF,
            "high_shelf" to ParametricEqType.HIGH_SHELF,
        )

        /** Returns null for invalid input; never returns a partially parsed preset. */
        fun decode(bytes: ByteArray): PortableEqPreset? = validated {
            require(bytes.size <= MAX_BYTES)
            val text = bytes.decodeToString(throwOnInvalidSequence = true)
            requireValidStringControls(text)
            val root = Json.parseToJsonElement(text)
            require(root is JsonObject)
            require(root["schema_version"].numericToken().decimal().compareTo(SCHEMA_VERSION.toBigDecimal()) == 0)
            val graphic = root.array("graphic_gains_db")
            val bands = root.array("parametric_bands")
            require(graphic.size == EQ_BAND_FREQUENCIES_HZ.size)
            require(bands.size <= MAX_PARAMETRIC_EQ_BANDS)
            PortableEqPreset(
                name = root.string("name"),
                preampDb = root.gain("preamp_db"),
                graphicGainsDb = graphic.map { it.number(EQ_MIN_DB.toDouble(), EQ_MAX_DB.toDouble()) },
                parametricBands = bands.map(::decodeBand),
            )
        }

        /** Returns null if the preset cannot be represented as a valid, bounded v1 document. */
        fun encode(preset: PortableEqPreset): ByteArray? = validated {
            require(preset.name.length <= MAX_BYTES)
            require(preset.graphicGainsDb.size == EQ_BAND_FREQUENCIES_HZ.size)
            require(preset.parametricBands.size <= MAX_PARAMETRIC_EQ_BANDS)
            require(preset.preampDb in EQ_MIN_DB..EQ_MAX_DB)
            require(preset.graphicGainsDb.all { it in EQ_MIN_DB..EQ_MAX_DB })
            val document = buildJsonObject {
                put("schema_version", SCHEMA_VERSION)
                put("name", preset.name)
                put("preamp_db", preset.preampDb)
                put("graphic_gains_db", JsonArray(preset.graphicGainsDb.map { JsonPrimitive(it) }))
                put("parametric_bands", JsonArray(preset.parametricBands.map(::encodeBand)))
            }
            document.toString().encodeToByteArray(throwOnInvalidSequence = true).also {
                require(it.size <= MAX_BYTES)
            }
        }

        private fun decodeBand(element: JsonElement): ParametricEqBand {
            require(element is JsonObject)
            val enabled = element["enabled"]
            require(enabled is JsonPrimitive && !enabled.isString)
            require(enabled.content == "true" || enabled.content == "false")
            return ParametricEqBand(
                type = requireNotNull(bandTypes[element.string("type")]),
                enabled = enabled.content == "true",
                frequencyHz = element.number("frequency_hz", 10.0, 24_000.0),
                gainDb = element.gain("gain_db"),
                q = element.number("q", 0.1, 20.0),
            )
        }

        private fun encodeBand(band: ParametricEqBand): JsonObject = buildJsonObject {
            require(band.frequencyHz in 10f..24_000f && band.gainDb in EQ_MIN_DB..EQ_MAX_DB)
            require(band.q in 0.1f..20f)
            put("type", bandTypes.entries.first { it.value == band.type }.key)
            put("enabled", band.enabled)
            put("frequency_hz", band.frequencyHz)
            put("gain_db", band.gainDb)
            put("q", band.q)
        }

        private fun JsonObject.string(key: String): String {
            val value = this[key]
            require(value is JsonPrimitive && value.isString)
            // Escaped lone surrogates are not valid Unicode text, even if the wire bytes were UTF-8.
            value.content.encodeToByteArray(throwOnInvalidSequence = true)
            return value.content
        }

        private fun JsonObject.array(key: String): JsonArray {
            val value = this[key]
            require(value is JsonArray)
            return value
        }

        private fun JsonObject.gain(key: String): Float = number(key, EQ_MIN_DB.toDouble(), EQ_MAX_DB.toDouble())

        private fun JsonObject.number(key: String, min: Double, max: Double): Float = this[key].number(min, max)

        private fun JsonElement?.number(min: Double, max: Double): Float {
            val token = numericToken()
            val value = token.decimal()
            require(value >= min.toBigDecimal() && value <= max.toBigDecimal())
            return token.toFloat()
        }

        private fun JsonElement?.numericToken(): String {
            require(this is JsonPrimitive && !isString && jsonNumber.matches(content))
            return content
        }

        private fun String.decimal(): BigDecimal = requireNotNull(toBigDecimalOrNull())

        // The JSON tree parser accepts raw control characters inside strings.
        private fun requireValidStringControls(text: String) {
            var inString = false
            var escaped = false
            for (character in text) {
                if (inString) require(character >= ' ')
                if (!inString) require(character >= ' ' || character in "\t\r\n")
                if (!escaped && character == '"') inString = !inString
                escaped = inString && !escaped && character == '\\'
            }
        }

        private inline fun <T> validated(operation: () -> T): T? = try {
            operation()
        } catch (_: IllegalArgumentException) {
            null
        } catch (_: CharacterCodingException) {
            null
        }
    }
}
