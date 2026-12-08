package cn.toside.music.liquid.engine

import cn.toside.music.liquid.data.model.LyricData
import cn.toside.music.liquid.data.model.LyricWord
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class LyricParserTest {
    @Test
    fun plainLrcSortsLinesAndSupportsMultipleTimestamps() {
        val lines = LyricParser.parse(LyricData(lyric = "[00:03][00:01.2]Repeat\n[00:02.034]Middle"))

        assertEquals(listOf(1200L, 2034L, 3000L), lines.map { it.timeMs })
        assertEquals(listOf("Repeat", "Middle", "Repeat"), lines.map { it.text })
        assertTrue(lines.all { it.words.isEmpty() })
    }

    @Test
    fun lxLyricTakesPrecedenceAndKeepsUnmatchedPlainLines() {
        val data = LyricData(
            lyric = "[00:01.23]Untimed version\n[00:06]Ending",
            lxlyric = "[00:01.23]<30,240>Hello <270,380,0>world\n[3900,500]<0,200>Good <200,300>day",
        )

        val lines = LyricParser.parse(data)
        assertEquals(listOf(1230L, 3900L, 6000L), lines.map { it.timeMs })
        assertEquals(listOf("Hello world", "Good day", "Ending"), lines.map { it.text })
        assertEquals(listOf(LyricWord(1260L, 240L, "Hello "), LyricWord(1500L, 380L, "world")), lines[0].words)
        assertEquals(listOf(LyricWord(3900L, 200L, "Good "), LyricWord(4100L, 300L, "day")), lines[1].words)
        assertTrue(lines[2].words.isEmpty())
    }

    @Test
    fun lxLyricDeduplicatesNearbyPlainLineWithDifferentTimestampPrecision() {
        val data = LyricData(
            lyric = "[00:12.3]Hello world\n[00:16.0]Plain only",
            lxlyric = "[00:12.340]<0,250>Hello <250,350>world",
        )

        val lines = LyricParser.parse(data)
        assertEquals(listOf(12340L, 16000L), lines.map { it.timeMs })
        assertEquals(listOf("Hello world", "Plain only"), lines.map { it.text })
        assertEquals(2, lines[0].words.size)
    }

    @Test
    fun enhancedLrcUsesAbsoluteTimestampsAndHonorsEndMarker() {
        val data = LyricData(lxlyric = "[00:02.00]<00:02.10>Sing <00:02.45>along<00:02.90>")

        val line = LyricParser.parse(data).single()
        assertEquals(2000L, line.timeMs)
        assertEquals("Sing along", line.text)
        assertEquals(listOf(LyricWord(2100L, 350L, "Sing "), LyricWord(2450L, 450L, "along")), line.words)
    }

    @Test
    fun enhancedLrcInPlainFieldUsesNextLineAsEndWithoutExplicitMarker() {
        val data = LyricData(lyric = "[00:02]<00:02.15>Sing <00:02.45>along\n[00:03]Plain next line")

        val lines = LyricParser.parse(data)
        assertEquals(listOf(LyricWord(2150L, 300L, "Sing "), LyricWord(2450L, 550L, "along")), lines[0].words)
        assertTrue(lines[1].words.isEmpty())
    }

    @Test
    fun translationsAndRomajiMatchNearestTimedLineWithoutDuplicatingText() {
        val data = LyricData(
            lyric = "[00:02]Original\n[00:05]Second",
            lxlyric = "[00:02]<0,200>Original\n[5000,300]<0,300>Second",
            tlyric = "[00:01.60]Farther\n[00:02.12]Translation\n[00:05.601]Outside tolerance",
            rlyric = "[00:01.90]Romanized\n[00:05]Second",
        )

        val lines = LyricParser.parse(data)
        assertEquals(listOf("Translation", null), lines.map { it.translation })
        assertEquals(listOf("Romanized", null), lines.map { it.romaji })
    }

    @Test
    fun skipsBlankAndMalformedLinesAndFallsBackToPlainLrc() {
        val invalid = "[ar:Artist]\n[00:01]  \n[1000,no-duration]<0,200>Invalid\n[00:03]<0,200>"
        assertTrue(LyricParser.parse(LyricData(lxlyric = invalid)).isEmpty())

        val line = LyricParser.parse(LyricData(lyric = "[00:04.5]Fallback", lxlyric = invalid)).single()
        assertEquals(4500L, line.timeMs)
        assertEquals("Fallback", line.text)
    }

    @Test
    fun findActiveIndexAppliesExistingLeadAtLineBoundaries() {
        val lines = LyricParser.parse(LyricData(lyric = "[00:01]First\n[00:02]Second\n[00:05]Last"))

        assertEquals(-1, LyricParser.findActiveIndex(emptyList(), 1000L))
        assertEquals(-1, LyricParser.findActiveIndex(lines, 879L))
        assertEquals(0, LyricParser.findActiveIndex(lines, 880L))
        assertEquals(0, LyricParser.findActiveIndex(lines, 1879L))
        assertEquals(1, LyricParser.findActiveIndex(lines, 1880L))
        assertEquals(2, LyricParser.findActiveIndex(lines, 10_000L))
    }
}
