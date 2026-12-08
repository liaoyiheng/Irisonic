package cn.toside.music.liquid.ui.lockscreen

import android.app.KeyguardManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Color as AndroidColor
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.core.view.WindowCompat
import cn.toside.music.liquid.LxLiquidApp
import cn.toside.music.liquid.MainActivity
import cn.toside.music.liquid.data.model.ThemeMode
import cn.toside.music.liquid.engine.AppLogger
import cn.toside.music.liquid.ui.theme.LxLiquidTheme
import dev.chrisbanes.haze.HazeState

/**
 * 沉浸式 iOS 26 Apple Music 液态玻璃锁屏播放页：
 * - 实时 GPU 流体渐变封面背景 + 顶部通透锁屏时钟与日期
 * - 居中悬浮大圆角封面（播放/暂停呼吸弹性缩放）支持单击丝滑切换「封面 / 实时同步歌词」双视图
 * - 底部液态玻璃毛玻璃播控底座（实时模糊后方流体背景）+ 弹性进度条 + 收藏/模式/切歌
 * - 全屏上滑弹性解锁手势，支持系统指纹/面容解锁后自动无痕退出，并支持设置页一键预览
 */
class LockScreenActivity : ComponentActivity() {

    private var isPreviewMode: Boolean = false
    private var unlockReceiverRegistered: Boolean = false

    private val userPresentReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == Intent.ACTION_USER_PRESENT && !isPreviewMode) {
                finishWithoutTransition()
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        isPreviewMode = intent?.getBooleanExtra(EXTRA_PREVIEW_MODE, false) == true

        configureLockScreenWindow()
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(AndroidColor.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.dark(AndroidColor.TRANSPARENT),
        )

        if (!isPreviewMode) {
            registerUnlockReceiver()
        }

        val app = LxLiquidApp.instance

        setContent {
            val settings by app.settingsStore.settings.collectAsState()
            val playerState by app.playerController.state.collectAsState()
            val hazeState = remember { HazeState() }

            SideEffect {
                WindowCompat.getInsetsController(window, window.decorView).apply {
                    isAppearanceLightStatusBars = false
                    isAppearanceLightNavigationBars = false
                }
            }

            // If playback was cleared completely while in real lockscreen mode, close cleanly.
            LaunchedEffect(playerState.currentTrack, isPreviewMode) {
                if (!isPreviewMode && playerState.currentTrack == null) {
                    finishWithoutTransition()
                }
            }

            BackHandler {
                dismissLockScreen(openMainPlayer = false)
            }

            LxLiquidTheme(
                themeMode = ThemeMode.DARK,
                materialStyle = settings.materialStyle,
                hazeState = hazeState,
            ) {
                LockScreenRoot(
                    player = app.playerController,
                    playerState = playerState,
                    hazeState = hazeState,
                    isPreviewMode = isPreviewMode,
                    onUnlock = { dismissLockScreen(openMainPlayer = false) },
                    onOpenFullPlayer = { dismissLockScreen(openMainPlayer = true) },
                )
            }
        }
    }

    private fun configureLockScreenWindow() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(false)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED)
        }
    }

    private fun registerUnlockReceiver() {
        if (unlockReceiverRegistered) return
        val filter = IntentFilter(Intent.ACTION_USER_PRESENT)
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(userPresentReceiver, filter, RECEIVER_NOT_EXPORTED)
            } else {
                registerReceiver(userPresentReceiver, filter)
            }
            unlockReceiverRegistered = true
        }
    }

    private fun dismissLockScreen(openMainPlayer: Boolean) {
        if (isPreviewMode) {
            if (openMainPlayer) launchMainPlayer()
            finish()
            return
        }

        val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && km != null && km.isKeyguardLocked) {
            km.requestDismissKeyguard(
                this,
                object : KeyguardManager.KeyguardDismissCallback() {
                    override fun onDismissSucceeded() {
                        if (openMainPlayer) launchMainPlayer()
                        finishWithoutTransition()
                    }

                    override fun onDismissCancelled() {
                        // User cancelled PIN/biometric prompt; stay on lockscreen player.
                    }

                    override fun onDismissError() {
                        finishWithoutTransition()
                    }
                },
            )
        } else {
            if (openMainPlayer) launchMainPlayer()
            finishWithoutTransition()
        }
    }

    private fun launchMainPlayer() {
        val intent = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            putExtra(MainActivity.EXTRA_OPEN_PLAYER, true)
        }
        runCatching { startActivity(intent) }
    }

    private fun finishWithoutTransition() {
        finish()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            @Suppress("DEPRECATION")
            overridePendingTransition(0, android.R.anim.fade_out)
        }
    }

    override fun onStart() {
        super.onStart()
        suppressDesktopLyric(true)
    }

    override fun onStop() {
        suppressDesktopLyric(false)
        super.onStop()
    }

    override fun onDestroy() {
        suppressDesktopLyric(false)
        if (unlockReceiverRegistered) {
            runCatching { unregisterReceiver(userPresentReceiver) }
            unlockReceiverRegistered = false
        }
        super.onDestroy()
    }

    private fun suppressDesktopLyric(suppressed: Boolean) {
        runCatching { LxLiquidApp.instance.desktopLyricManager.setSuppressed("lockscreen", suppressed) }
            .onFailure { AppLogger.error("LockScreen", "更新悬浮歌词显示状态失败", it) }
    }

    companion object {
        const val EXTRA_PREVIEW_MODE = "cn.toside.music.liquid.LOCKSCREEN_PREVIEW"

        fun createPreviewIntent(context: Context): Intent {
            return Intent(context, LockScreenActivity::class.java).apply {
                putExtra(EXTRA_PREVIEW_MODE, true)
            }
        }
    }
}
