package cn.toside.music.liquid.ui

import cn.toside.music.liquid.ui.components.LaunchSplashReadiness
import cn.toside.music.liquid.ui.components.LaunchSplashSession
import cn.toside.music.liquid.ui.components.MAX_SPLASH_MS
import cn.toside.music.liquid.ui.components.MIN_SPLASH_MS
import cn.toside.music.liquid.ui.components.shouldDismissLaunchSplash
import org.junit.After
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

class LaunchSplashPolicyTest {

    @Before
    fun setUp() {
        LaunchSplashSession.resetForTest()
    }

    @After
    fun tearDown() {
        LaunchSplashSession.resetForTest()
    }

    @Test
    fun holdsSplashBeforeMinDurationEvenWhenReady() {
        val ready = LaunchSplashReadiness(
            hasContent = true,
            settledWithError = false,
            coversWarmed = true,
        )
        assertFalse(shouldDismissLaunchSplash(0L, ready))
        assertFalse(shouldDismissLaunchSplash(500L, ready))
        assertFalse(shouldDismissLaunchSplash(MIN_SPLASH_MS - 1L, ready))
    }

    @Test
    fun dismissesAtMinDurationWhenContentAndCoversWarmed() {
        val ready = LaunchSplashReadiness(
            hasContent = true,
            settledWithError = false,
            coversWarmed = true,
        )
        assertTrue(shouldDismissLaunchSplash(MIN_SPLASH_MS, ready))
    }

    @Test
    fun waitsAfterMinDurationUntilCoversWarmed() {
        val waitingCovers = LaunchSplashReadiness(
            hasContent = true,
            settledWithError = false,
            coversWarmed = false,
        )
        assertFalse(shouldDismissLaunchSplash(MIN_SPLASH_MS, waitingCovers))
        assertFalse(shouldDismissLaunchSplash(1_500L, waitingCovers))
    }

    @Test
    fun dismissesImmediatelyAtMinDurationWhenSettledWithError() {
        val errored = LaunchSplashReadiness(
            hasContent = false,
            settledWithError = true,
            coversWarmed = false,
        )
        assertFalse(shouldDismissLaunchSplash(MIN_SPLASH_MS - 1L, errored))
        assertTrue(shouldDismissLaunchSplash(MIN_SPLASH_MS, errored))
    }

    @Test
    fun forcesDismissAtOrAfterMaxDurationRegardlessOfState() {
        val stillLoading = LaunchSplashReadiness(
            hasContent = false,
            settledWithError = false,
            coversWarmed = false,
        )
        assertFalse(shouldDismissLaunchSplash(MAX_SPLASH_MS - 1L, stillLoading))
        assertTrue(shouldDismissLaunchSplash(MAX_SPLASH_MS, stillLoading))
        assertTrue(shouldDismissLaunchSplash(MAX_SPLASH_MS + 750L, stillLoading))
    }

    @Test
    fun sessionLatchPreventsReplayAfterCompletion() {
        assertTrue(LaunchSplashSession.shouldShowOnLaunch())
        LaunchSplashSession.markCompleted()
        assertFalse(LaunchSplashSession.shouldShowOnLaunch())
    }

    @Test
    fun contentSettledReflectsEitherContentOrError() {
        assertFalse(LaunchSplashReadiness(hasContent = false, settledWithError = false).contentSettled)
        assertTrue(LaunchSplashReadiness(hasContent = true, settledWithError = false).contentSettled)
        assertTrue(LaunchSplashReadiness(hasContent = false, settledWithError = true).contentSettled)
    }
}
