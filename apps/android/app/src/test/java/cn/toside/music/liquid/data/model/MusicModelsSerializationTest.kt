package cn.toside.music.liquid.data.model

import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Test

class MusicModelsSerializationTest {
    private val json = Json {
        ignoreUnknownKeys = true
        isLenient = true
        coerceInputValues = true
        encodeDefaults = true
    }

    @Test
    fun `NetEase track accepts null quality sizes`() {
        val track = json.decodeFromString<MusicInfo>(
            """{"id":"wy_123","name":"Track","meta":{"_qualitys":{"128k":{"size":null}},"qualitys":[{"type":"128k","size":null}]}}""",
        )

        assertEquals(mapOf("size" to null), track.meta.qualityMap.getValue("128k"))
        assertEquals(listOf(QualityItem(type = "128k", size = "")), track.meta.qualitys)
    }

    @Test
    fun `quality fallback only tries the requested quality and lower qualities`() {
        assertEquals(listOf("128k"), AudioQuality.fallbackOrder(AudioQuality.MP3_128K))
        assertEquals(listOf("320k", "128k"), AudioQuality.fallbackOrder(AudioQuality.MP3_320K))
        assertEquals(listOf("flac", "320k", "128k"), AudioQuality.fallbackOrder(AudioQuality.FLAC))
        assertEquals(listOf("flac24bit", "flac", "320k", "128k"), AudioQuality.fallbackOrder(AudioQuality.FLAC_24BIT))
    }

    @Test
    fun `Kugou track keeps the per-quality hash when reserialized`() {
        val track = json.decodeFromString<MusicInfo>(
            """{"id":"kg_track","source":"kg","name":"Track","meta":{"qualitys":[{"type":"320k","hash":"HQ_HASH"}]}}""",
        )
        val encoded = json.parseToJsonElement(json.encodeToString(track)).jsonObject
        val quality = encoded.getValue("meta").jsonObject.getValue("qualitys").jsonArray.single().jsonObject
        assertEquals("HQ_HASH", quality["hash"]?.jsonPrimitive?.content)
    }

    @Test
    fun `encoded track preserves default source and quality type for JavaScript`() {
        val track = MusicInfo(id = "wy_123", name = "Track", meta = MusicMeta(qualitys = listOf(QualityItem())))
        val payload = json.parseToJsonElement(json.encodeToString(track)).jsonObject
        val quality = payload.getValue("meta").jsonObject.getValue("qualitys").jsonArray.single().jsonObject

        assertEquals("wy", payload.getValue("source").jsonPrimitive.content)
        assertEquals("128k", quality.getValue("type").jsonPrimitive.content)
    }
}
