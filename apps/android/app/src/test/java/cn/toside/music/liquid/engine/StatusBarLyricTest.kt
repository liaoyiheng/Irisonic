package cn.toside.music.liquid.engine

import cn.toside.music.liquid.data.model.LyricLine
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class StatusBarLyricTest {
    @Test
    fun missingOrBlankMainLyricDoesNotPublishTranslationAlone() {
        assertNull(formatStatusBarLyricText(null, showTranslation = false))
        assertNull(formatStatusBarLyricText(LyricLine(0, " \r\n\t", "Translation"), showTranslation = true))
    }

    @Test
    fun normalizesWhitespaceInBothLines() {
        val line = LyricLine(0, "  夜空\r\n\t 星光  ", "  Night  sky  ")
        assertEquals("夜空 星光 · Night sky", formatStatusBarLyricText(line, showTranslation = true))
    }

    @Test
    fun omitsTranslationWhenDisabledOrIdenticalAfterCleaning() {
        assertEquals("Night sky", formatStatusBarLyricText(LyricLine(0, "Night sky", "夜空"), showTranslation = false))
        val same = LyricLine(0, "Night sky", " Night\n sky ")
        assertEquals("Night sky", formatStatusBarLyricText(same, showTranslation = true))
    }

    @Test
    fun fitsTheLimitIncludingTheEllipsisWithoutSplittingSurrogatePairs() {
        val line = LyricLine(0, "ab🎵cd")
        assertEquals("ab…", formatStatusBarLyricText(line, showTranslation = false, maxChars = 4))
        assertEquals("ab🎵…", formatStatusBarLyricText(line, showTranslation = false, maxChars = 5))
        assertEquals("ab🎵cd", formatStatusBarLyricText(line, showTranslation = false, maxChars = 6))
        assertEquals("…", formatStatusBarLyricText(line, showTranslation = false, maxChars = 1))
    }

    @Test
    fun disablingRequestsClearEvenWithTheSameLyric() {
        val coordinator = activeCoordinator()
        coordinator.onPosted("First")
        coordinator.enabled = false
        assertFalse(coordinator.shouldPost("First"))
        assertTrue(coordinator.shouldClear())
    }

    @Test
    fun pausingRequestsClearEvenWithTheSameLyric() {
        val coordinator = activeCoordinator()
        coordinator.onPosted("First")
        coordinator.isPlaying = false
        assertFalse(coordinator.shouldPost("First"))
        assertTrue(coordinator.shouldClear())
    }

    @Test
    fun missingLyricRequestsClearDuringPlayback() {
        val coordinator = activeCoordinator()
        coordinator.onPosted("First")
        assertFalse(coordinator.shouldPost(null))
        assertTrue(coordinator.shouldClear())
    }

    @Test
    fun onlySuccessfullyPostedTextIsDeduplicated() {
        val coordinator = activeCoordinator()
        assertTrue(coordinator.shouldPost("First"))
        assertTrue(coordinator.shouldPost("First"))
        coordinator.onPosted("First")
        assertFalse(coordinator.shouldPost("First"))
        assertFalse(coordinator.shouldClear())
        assertTrue(coordinator.shouldPost("Second"))
    }

    @Test
    fun reenablingCanPostTheSameLyricAfterClear() {
        val coordinator = activeCoordinator()
        coordinator.onPosted("First")
        coordinator.enabled = false
        coordinator.onCleared()
        coordinator.enabled = true
        assertTrue(coordinator.shouldPost("First"))
    }

    private fun activeCoordinator() = StatusBarLyricCoordinator().apply {
        enabled = true
        isPlaying = true
    }
}
