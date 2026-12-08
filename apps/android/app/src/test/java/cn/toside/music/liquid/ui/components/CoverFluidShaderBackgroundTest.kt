package cn.toside.music.liquid.ui.components

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

class CoverFluidShaderBackgroundTest {

    @Test
    fun shaderSupportRequiresApi33AndNonRobolectric() {
        assertTrue(isCoverFluidShaderSupported(sdkInt = 33, fingerprint = "Xiaomi/cupid/cupid:14/UKQ1"))
        assertTrue(isCoverFluidShaderSupported(sdkInt = 35, fingerprint = "google/husky/husky:15/AP3A"))
        assertFalse(isCoverFluidShaderSupported(sdkInt = 32, fingerprint = "Xiaomi/cupid/cupid:12/SKQ1"))
        assertFalse(isCoverFluidShaderSupported(sdkInt = 34, fingerprint = "robolectric"))
        assertFalse(isCoverFluidShaderSupported(sdkInt = 34, fingerprint = "ROBOLECTRIC"))
    }

    @Test
    fun mirrorIndexReflectsBoundariesAndHandlesSingleton() {
        assertEquals(0, mirrorIndex(0, 1))
        assertEquals(0, mirrorIndex(-5, 1))
        assertEquals(0, mirrorIndex(7, 1))
        assertEquals(1, mirrorIndex(-1, 4))
        assertEquals(2, mirrorIndex(-2, 4))
        assertEquals(2, mirrorIndex(4, 4))
        assertEquals(1, mirrorIndex(5, 4))
        assertEquals(0, mirrorIndex(6, 4))
    }

    @Test
    fun blurPreservesUniformColorAndOpaqueAlpha() {
        val color = 0xFF3A7BD5.toInt()
        val pixels = IntArray(16 * 16) { color }
        blurArgbBuffer(pixels, width = 16, height = 16, radius = 3, passes = 3)
        for (px in pixels) {
            assertEquals(color, px)
        }
    }

    @Test
    fun blurSoftensSharpEdgeAcrossPasses() {
        val width = 32
        val height = 32
        val pixels = IntArray(width * height) { i ->
            val x = i % width
            if (x < width / 2) 0xFFFF2020.toInt() else 0xFF1020FF.toInt()
        }
        blurArgbBuffer(pixels, width = width, height = height, radius = 4, passes = 3)

        val midRow = (height / 2) * width
        val leftEdge = pixels[midRow + width / 2 - 1]
        val rightEdge = pixels[midRow + width / 2]
        val redJump = abs(((leftEdge shr 16) and 0xFF) - ((rightEdge shr 16) and 0xFF))
        val blueJump = abs((leftEdge and 0xFF) - (rightEdge and 0xFF))

        assertTrue("Expected smooth red transition across center, got jump=$redJump", redJump < 35)
        assertTrue("Expected smooth blue transition across center, got jump=$blueJump", blueJump < 35)
        assertEquals(0xFF, (leftEdge ushr 24) and 0xFF)
        assertEquals(0xFF, (rightEdge ushr 24) and 0xFF)
    }

    @Test
    fun blurIgnoresDegenerateArgumentsSafely() {
        val single = intArrayOf(0xFF112233.toInt())
        blurArgbBuffer(single, width = 1, height = 1, radius = 3, passes = 3)
        assertEquals(0xFF112233.toInt(), single[0])

        val sample = intArrayOf(0xFF112233.toInt(), 0xFF445566.toInt(), 0xFF778899.toInt(), 0xFFAABBCC.toInt())
        val expected = sample.copyOf()
        blurArgbBuffer(sample, width = 2, height = 2, radius = 0, passes = 3)
        assertTrue(sample.contentEquals(expected))
    }
}
