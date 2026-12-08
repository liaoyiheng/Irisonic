package cn.toside.music.liquid.ui.components

const val MIN_SPLASH_MS: Long = 1_000L
const val MAX_SPLASH_MS: Long = 3_000L
const val COVER_PREFETCH_BUDGET_MS: Long = 400L

data class LaunchSplashReadiness(
    val hasContent: Boolean,
    val settledWithError: Boolean,
    val coversWarmed: Boolean = false,
) {
    val contentSettled: Boolean
        get() = hasContent || settledWithError
}

fun shouldDismissLaunchSplash(
    elapsedMs: Long,
    readiness: LaunchSplashReadiness,
): Boolean {
    if (elapsedMs >= MAX_SPLASH_MS) return true
    if (elapsedMs < MIN_SPLASH_MS) return false
    if (readiness.settledWithError) return true
    return readiness.hasContent && readiness.coversWarmed
}

object LaunchSplashSession {
    @Volatile
    private var completed: Boolean = false

    fun shouldShowOnLaunch(): Boolean = !completed

    fun markCompleted() {
        completed = true
    }

    internal fun resetForTest() {
        completed = false
    }
}
