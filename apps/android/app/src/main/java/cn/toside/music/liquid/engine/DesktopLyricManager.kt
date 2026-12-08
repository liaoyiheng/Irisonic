package cn.toside.music.liquid.engine

import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView
import cn.toside.music.liquid.data.model.DesktopLyricConfig
import cn.toside.music.liquid.data.model.LyricLine
import kotlin.math.roundToInt

/** 控制桌面悬浮歌词窗口的显示、样式和拖动定位。 */
class DesktopLyricManager(
    private val context: Context,
    private val onPositionChanged: (Float) -> Unit,
) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val windowManager = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private val suppressors = mutableSetOf<String>()

    private var rootView: LinearLayout? = null
    private var primaryText: OutlinedLyricTextView? = null
    private var secondaryText: OutlinedLyricTextView? = null
    private var layoutParams: WindowManager.LayoutParams? = null
    private var currentConfig = DesktopLyricConfig()
    private var currentLine: LyricLine? = null

    fun hasOverlayPermission(): Boolean = Settings.canDrawOverlays(context)

    fun requestOverlayPermissionIntent(): Intent = Intent(
        Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
        Uri.parse("package:${context.packageName}"),
    ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

    fun applyConfig(config: DesktopLyricConfig) {
        mainHandler.post {
            currentConfig = config
            if (!config.enabled || !hasOverlayPermission()) {
                if (config.enabled) AppLogger.warn("DesktopLyric", "缺少悬浮窗权限，无法显示桌面歌词")
                detachWindow()
                return@post
            }
            if (rootView == null) attachWindow()
            updateAppearance()
            renderLine()
        }
    }

    fun updateLyricLine(line: LyricLine?) {
        mainHandler.post {
            currentLine = line
            renderLine()
        }
    }

    fun setSuppressed(owner: String, suppressed: Boolean) {
        mainHandler.post {
            if (suppressed) suppressors.add(owner) else suppressors.remove(owner)
            updateVisibility()
        }
    }

    private fun attachWindow() {
        val dm = context.resources.displayMetrics
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            type,
            buildFlags(currentConfig.locked),
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
            y = (dm.heightPixels * currentConfig.posYFraction).roundToInt()
        }
        val maxTextWidth = (dm.widthPixels - context.dp(32)).coerceAtLeast(context.dp(200))
        val main = OutlinedLyricTextView(context).apply {
            maxWidth = maxTextWidth
            typeface = Typeface.DEFAULT_BOLD
        }
        val sub = OutlinedLyricTextView(context).apply { maxWidth = maxTextWidth }
        val container = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            clipChildren = false
            clipToPadding = false
            visibility = View.GONE
            addView(main, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT))
            addView(sub, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        }
        enableDragging(container, dm.heightPixels)
        runCatching {
            windowManager.addView(container, params)
            rootView = container
            primaryText = main
            secondaryText = sub
            layoutParams = params
        }.onFailure { AppLogger.error("DesktopLyric", "挂载桌面悬浮歌词窗口失败", it) }
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun enableDragging(container: LinearLayout, screenHeight: Int) {
        var startY = 0
        var touchY = 0f
        container.setOnTouchListener { _, event ->
            if (currentConfig.locked) return@setOnTouchListener false
            val lp = layoutParams ?: return@setOnTouchListener false
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    startY = lp.y
                    touchY = event.rawY
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dy = (event.rawY - touchY).roundToInt()
                    lp.y = (startY + dy).coerceIn(0, (screenHeight - context.dp(60)).coerceAtLeast(0))
                    updateWindowLayout(container, lp)
                    true
                }
                MotionEvent.ACTION_UP -> {
                    val fraction = lp.y.toFloat() / screenHeight.coerceAtLeast(1)
                    onPositionChanged(fraction.coerceIn(0.02f, 0.88f))
                    true
                }
                else -> false
            }
        }
    }

    private fun updateAppearance() {
        val container = rootView ?: return
        val lp = layoutParams ?: return
        val pill = currentConfig.showBackground
        val horizontal = context.dp(if (pill) 18 else 12)
        val vertical = context.dp(if (pill) 7 else 4)
        container.background = if (pill) GradientDrawable().apply {
            cornerRadius = context.dp(999).toFloat()
            setColor(Color.argb(180, 20, 20, 26))
            setStroke(context.dp(1), Color.argb(46, 255, 255, 255))
        } else null
        container.setPadding(horizontal, vertical, horizontal, vertical)
        container.alpha = currentConfig.opacity.coerceIn(0.3f, 1f)
        val fontSize = currentConfig.fontSizeSp.coerceIn(13f, 26f)
        primaryText?.applyAppearance(fontSize, parseColor(currentConfig.activeColorHex, Color.WHITE), outlined = !pill)
        secondaryText?.applyAppearance(
            fontSize * 0.78f, parseColor(currentConfig.inactiveColorHex, 0xD9FFFFFF.toInt()), outlined = !pill,
        )
        val flags = buildFlags(currentConfig.locked)
        if (lp.flags != flags) {
            lp.flags = flags
            updateWindowLayout(container, lp)
        }
    }

    private fun renderLine() {
        updateVisibility()
        val main = primaryText ?: return
        val sub = secondaryText ?: return
        val line = currentLine?.takeUnless { it.text.isBlank() } ?: return
        if (main.text != line.text) main.text = line.text
        val extra = buildList {
            if (currentConfig.showTranslation && !line.translation.isNullOrBlank()) add(line.translation)
            if (currentConfig.showRoma && !line.romaji.isNullOrBlank()) add(line.romaji)
        }.joinToString("\n")
        if (sub.text != extra) sub.text = extra
        sub.visibility = if (extra.isBlank()) View.GONE else View.VISIBLE
    }

    private fun updateVisibility() {
        rootView?.visibility = if (suppressors.isEmpty() && !currentLine?.text.isNullOrBlank()) View.VISIBLE else View.GONE
    }

    private fun detachWindow() {
        val view = rootView ?: return
        runCatching { windowManager.removeView(view) }
            .onFailure { AppLogger.error("DesktopLyric", "移除桌面悬浮歌词窗口失败", it) }
        rootView = null
        primaryText = null
        secondaryText = null
        layoutParams = null
    }

    private fun updateWindowLayout(view: View, params: WindowManager.LayoutParams) {
        runCatching { windowManager.updateViewLayout(view, params) }
            .onFailure { AppLogger.error("DesktopLyric", "更新桌面悬浮歌词窗口失败", it) }
    }

    private fun buildFlags(locked: Boolean): Int {
        val flags = WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN
        return if (locked) flags or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE else flags
    }
}

private class OutlinedLyricTextView(context: Context) : TextView(context) {
    private var outlined = false
    private val outlineWidth = context.dpF(2.4f)
    private val shadowRadius = context.dpF(3f)
    private val shadowOffset = context.dpF(1.25f)
    private val shadowColor = Color.argb(155, 0, 0, 0)

    init {
        gravity = Gravity.CENTER
        maxLines = 2
        ellipsize = TextUtils.TruncateAt.END
    }

    fun applyAppearance(fontSize: Float, color: Int, outlined: Boolean) {
        this.outlined = outlined
        setTextSize(TypedValue.COMPLEX_UNIT_SP, fontSize)
        setTextColor(color)
        setShadowLayer(shadowRadius, 0f, shadowOffset, shadowColor)
        invalidate()
    }

    override fun onDraw(canvas: Canvas) {
        val textLayout = layout
        if (outlined && textLayout != null) {
            val textPaint = textLayout.paint
            val previousPaint = Paint(textPaint)
            val saveCount = canvas.save()
            try {
                canvas.translate(compoundPaddingLeft.toFloat(), totalPaddingTop.toFloat())
                textPaint.style = Paint.Style.STROKE
                textPaint.strokeWidth = outlineWidth
                textPaint.strokeJoin = Paint.Join.ROUND
                textPaint.color = Color.argb(175, 0, 0, 0)
                textPaint.clearShadowLayer()
                textLayout.draw(canvas)
            } finally {
                textPaint.set(previousPaint)
                canvas.restoreToCount(saveCount)
            }
        }
        super.onDraw(canvas)
    }
}

private fun parseColor(hex: String, fallback: Int): Int =
    runCatching { Color.parseColor(hex) }.getOrDefault(fallback)

private fun Context.dp(value: Int): Int = dpF(value.toFloat()).roundToInt()
private fun Context.dpF(value: Float): Float =
    TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, value, resources.displayMetrics)
