package cn.toside.music.liquid.engine

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.annotation.MainThread
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import cn.toside.music.liquid.MainActivity
import cn.toside.music.liquid.R
import cn.toside.music.liquid.data.model.LyricLine
import java.lang.reflect.Method

private val lyricWhitespace = Regex("[\\p{javaWhitespace}\\p{Zs}]+")

internal fun formatStatusBarLyricText(
    line: LyricLine?,
    showTranslation: Boolean,
    maxChars: Int = 48,
): String? {
    if (line == null || maxChars <= 0) return null
    val main = line.text.trim().replace(lyricWhitespace, " ")
    if (main.isEmpty()) return null
    val translation = if (showTranslation) line.translation?.trim()?.replace(lyricWhitespace, " ") else null
    val text = if (translation.isNullOrEmpty() || translation == main) main else "$main · $translation"
    return text.ellipsize(maxChars)
}

private fun String.ellipsize(maxChars: Int): String {
    if (length <= maxChars) return this
    val end = maxChars - 1
    val safeEnd = if (end > 0 && this[end - 1].isHighSurrogate() && this[end].isLowSurrogate()) end - 1 else end
    return substring(0, safeEnd).trimEnd() + "…"
}

internal class StatusBarLyricCoordinator {
    var enabled = false
    var isPlaying = false
    var lastPostedText: String? = null
        private set
    private var currentText: String? = null

    fun shouldPost(text: String?): Boolean {
        currentText = text
        return !shouldClear() && text != lastPostedText
    }

    fun shouldClear(): Boolean = !enabled || !isPlaying || currentText == null

    fun onPosted(text: String) {
        lastPostedText = text
    }

    fun onCleared() {
        lastPostedText = null
    }
}

@MainThread
class StatusBarLyricManager(private val context: Context) {
    private val manager = context.getSystemService(NotificationManager::class.java)
    private val coordinator = StatusBarLyricCoordinator()
    private var needsInitialClear = true
    private val channelCreated by lazy { createChannel() }
    private val openPlayerPendingIntent by lazy {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(MainActivity.EXTRA_OPEN_PLAYER, true)
        }
        PendingIntent.getActivity(context, NOTIFICATION_ID, intent, PendingIntent.FLAG_IMMUTABLE)
    }

    fun applyEnabled(enabled: Boolean) {
        coordinator.enabled = enabled
        if (!enabled) clear()
    }

    fun updatePlayback(isPlaying: Boolean, trackTitle: String?, line: LyricLine?, showTranslation: Boolean = false) {
        coordinator.isPlaying = isPlaying
        val text = if (coordinator.enabled && isPlaying) formatStatusBarLyricText(line, showTranslation) else null
        if (coordinator.shouldPost(text) && text != null) {
            post(trackTitle?.takeIf { it.isNotBlank() } ?: "实时歌词", text)
        } else if (coordinator.shouldClear()) {
            clear()
        }
    }

    fun clear() {
        if (!needsInitialClear && coordinator.lastPostedText == null) return
        runCatching { manager.cancel(NOTIFICATION_ID) }
            .onSuccess {
                needsInitialClear = false
                coordinator.onCleared()
            }
            .onFailure { AppLogger.warn(TAG, "清除状态栏歌词通知失败: ${it.message}") }
    }

    @SuppressLint("MissingPermission") // Permission is checked immediately before posting.
    private fun post(title: String, text: String) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return

        runCatching {
            channelCreated
            manager.notify(NOTIFICATION_ID, buildNotification(title, text))
        }.onSuccess {
            needsInitialClear = false
            coordinator.onPosted(text)
        }.onFailure { AppLogger.warn(TAG, "发送状态栏歌词通知失败: ${it.message}") }
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(CHANNEL_ID, "状态栏与流体云实时歌词", NotificationManager.IMPORTANCE_LOW).apply {
            enableVibration(false)
            setSound(null, null)
            setShowBadge(false)
            enableLights(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun buildNotification(title: String, text: String): Notification {
        val ticker = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setShowWhen(false)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setContentTitle(title)
            .setContentText(text)
            .setTicker(text)
            .setContentIntent(openPlayerPendingIntent)
            .build()

        val notification = if (Build.VERSION.SDK_INT >= LIVE_UPDATES_API) {
            runCatching { buildLiveUpdate(ticker, text.ellipsize(CHIP_MAX_CHARS)) }
                .onFailure { AppLogger.warn(TAG, "设置 Android 实时更新失败: ${it.message}") }
                .getOrDefault(ticker)
        } else ticker

        notification.flags = notification.flags or FLAG_ALWAYS_SHOW_TICKER or FLAG_ONLY_UPDATE_TICKER
        notification.extras.putInt("ticker_icon", R.drawable.ic_notification)
        notification.extras.putBoolean("ticker_icon_switch", true)
        return notification
    }

    private fun buildLiveUpdate(ticker: Notification, shortText: String): Notification {
        val builder = Notification.Builder.recoverBuilder(context, ticker)
        val requestPromotion = setRequestPromotedOngoingMethod
        if (requestPromotion != null) {
            requestPromotion.invoke(builder, true)
        } else {
            builder.extras.putBoolean(EXTRA_REQUEST_PROMOTED_ONGOING, true)
            // Android 16 before the explicit opt-in API required colorization for promotion.
            builder.setColorized(true)
        }
        setShortCriticalTextMethod?.invoke(builder, shortText)
        return builder.build()
    }

    companion object {
        const val CHANNEL_ID = "irisonic_status_bar_lyric"
        private const val TAG = "StatusBarLyric"
        private const val NOTIFICATION_ID = 0x49534C
        private const val FLAG_ALWAYS_SHOW_TICKER = 0x01000000
        private const val FLAG_ONLY_UPDATE_TICKER = 0x02000000
        private const val LIVE_UPDATES_API = 36
        private const val CHIP_MAX_CHARS = 24
        private const val EXTRA_REQUEST_PROMOTED_ONGOING = "android.requestPromotedOngoing"

        private val setRequestPromotedOngoingMethod: Method? by lazy {
            findBuilderMethod("setRequestPromotedOngoing", java.lang.Boolean.TYPE)
        }
        private val setShortCriticalTextMethod: Method? by lazy {
            findBuilderMethod("setShortCriticalText", String::class.java)
        }

        private fun findBuilderMethod(name: String, parameter: Class<*>): Method? =
            runCatching { Notification.Builder::class.java.getMethod(name, parameter) }
                .onFailure { AppLogger.warn(TAG, "当前 Android 系统不提供 $name: ${it.message}") }
                .getOrNull()
    }
}
