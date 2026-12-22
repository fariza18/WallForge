package com.wallforge

import android.app.Activity
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import kotlin.math.abs
import kotlin.math.roundToInt

internal class WebWallpaperPreviewControls(
    private val activity: Activity,
    private val root: FrameLayout,
    private val current: () -> WebWallpaperConfig,
    private val changed: (WebWallpaperConfig) -> Unit,
    close: () -> Unit,
    apply: () -> Unit,
) {
    private val handler = Handler(Looper.getMainLooper())
    private val group = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER }
    private val zoomLabel = TextView(activity).apply {
        styleText(this)
        textSize = 13f
        gravity = Gravity.CENTER
        setPadding(dp(14), dp(7), dp(14), dp(7))
        background = capsule(18, 0x9914161b.toInt())
    }
    private val guide = FrameLayout(activity).apply { visibility = View.GONE }
    private val directions = mutableMapOf<Int, TextView>()
    private var rotationButton: Button? = null
    private var rotationGesture = false
    private var targetRotation: Int? = null
    private var downX = 0f
    private var downY = 0f
    private val beginRotation = Runnable {
        rotationGesture = true
        rotationButton?.isPressed = false
        activity.window.decorView.performHapticFeedback(android.view.HapticFeedbackConstants.LONG_PRESS)
        showGuide()
    }

    init {
        val bar = row().apply {
            setPadding(dp(4), dp(3), dp(4), dp(3))
            background = capsule(30, 0x7814161b)
        }
        bar.addView(button("‹ 返回", close), LinearLayout.LayoutParams(dp(78), dp(48)))
        bar.addView(button("旋转") {
            changed(current().copy(rotation = (current().rotation + 90) % 360))
        }.also(::watchRotation), LinearLayout.LayoutParams(dp(72), dp(48)))
        val applyButton = button("应用壁纸", apply).apply {
            setTextColor(0xff102b25.toInt())
            setShadowLayer(0f, 0f, 0f, Color.TRANSPARENT)
            setTypeface(typeface, Typeface.BOLD)
            background = capsule(24, 0xffb3dfcd.toInt())
        }
        bar.addView(applyButton, LinearLayout.LayoutParams(dp(112), dp(48)))
        group.addView(bar)
        root.addView(group, FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL).apply {
            setMargins(dp(8), 0, dp(8), dp(8))
        })
        root.addView(zoomLabel, FrameLayout.LayoutParams(-2, -2, Gravity.TOP or Gravity.CENTER_HORIZONTAL))
        root.addView(guide, FrameLayout.LayoutParams(-1, -1))
        buildGuide()
        root.setOnApplyWindowInsetsListener { _, insets ->
            val sides = if (Build.VERSION.SDK_INT >= 30) {
                insets.getInsetsIgnoringVisibility(android.view.WindowInsets.Type.systemBars() or
                    android.view.WindowInsets.Type.displayCutout()).let { intArrayOf(it.left, it.right, it.top, it.bottom) }
            } else {
                @Suppress("DEPRECATION")
                intArrayOf(insets.stableInsetLeft, insets.stableInsetRight, insets.stableInsetTop, insets.stableInsetBottom)
            }
            val position = group.layoutParams as FrameLayout.LayoutParams
            position.leftMargin = dp(8) + sides[0]
            position.rightMargin = dp(8) + sides[1]
            position.bottomMargin = dp(8) + sides[3]
            group.layoutParams = position
            (zoomLabel.layoutParams as FrameLayout.LayoutParams).also {
                it.topMargin = dp(12) + sides[2]
                zoomLabel.layoutParams = it
            }
            insets
        }
        root.requestApplyInsets()
        refresh()
    }

    fun refresh() {
        val config = current()
        zoomLabel.text = String.format(java.util.Locale.ROOT, "%.2f×", config.zoom)
    }

    fun tapCanvas() {
        group.visibility = if (group.visibility == View.VISIBLE) View.GONE else View.VISIBLE
        zoomLabel.visibility = group.visibility
    }

    fun cancelGesture() {
        handler.removeCallbacks(beginRotation)
        rotationButton?.isPressed = false
        rotationGesture = false
        targetRotation = null
        guide.visibility = View.GONE
    }

    fun destroy() {
        cancelGesture()
        rotationButton?.setOnTouchListener(null)
        rotationButton = null
    }

    private fun watchRotation(button: Button) {
        rotationButton = button
        button.setOnTouchListener { _, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    downX = event.rawX
                    downY = event.rawY
                    rotationGesture = false
                    targetRotation = null
                    handler.postDelayed(beginRotation, 430)
                    false
                }
                MotionEvent.ACTION_MOVE -> {
                    if (rotationGesture) {
                        updateTarget(event.rawX, event.rawY)
                        true
                    } else {
                        val moved = abs(event.rawX - downX) > dp(9) || abs(event.rawY - downY) > dp(9)
                        if (moved) handler.removeCallbacks(beginRotation)
                        false
                    }
                }
                MotionEvent.ACTION_UP -> {
                    handler.removeCallbacks(beginRotation)
                    if (!rotationGesture) return@setOnTouchListener false
                    updateTarget(event.rawX, event.rawY)
                    val next = targetRotation
                    cancelGesture()
                    next?.let { changed(current().copy(rotation = it)) }
                    true
                }
                MotionEvent.ACTION_CANCEL -> {
                    cancelGesture()
                    false
                }
                else -> rotationGesture
            }
        }
    }

    private fun showGuide() {
        val location = IntArray(2)
        root.getLocationOnScreen(location)
        val size = dp(156)
        val maxLeft = (root.width - size).coerceAtLeast(0)
        val maxTop = (root.height - size).coerceAtLeast(0)
        val left = (downX.toInt() - location[0] - size / 2).coerceIn(0, maxLeft)
        val top = (downY.toInt() - location[1] - size / 2).coerceIn(0, maxTop)
        (guide.layoutParams as FrameLayout.LayoutParams).also {
            it.width = size
            it.height = size
            it.leftMargin = left
            it.topMargin = top
            it.gravity = Gravity.TOP or Gravity.LEFT
            guide.layoutParams = it
        }
        guide.visibility = View.VISIBLE
        updateGuide()
    }

    private fun updateTarget(rawX: Float, rawY: Float) {
        val dx = rawX - downX
        val dy = rawY - downY
        targetRotation = webWallpaperPreviewRotationTarget(dx, dy, dp(22).toFloat())
        updateGuide()
    }

    private fun updateGuide() {
        directions.forEach { (rotation, label) ->
            val selected = targetRotation == rotation
            label.background = if (selected) capsule(14, 0x55ffffff) else null
            label.setTypeface(null, if (selected) Typeface.BOLD else Typeface.NORMAL)
        }
    }

    private fun buildGuide() {
        val content = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            background = capsule(24, 0xcc14161b.toInt())
            setPadding(dp(6), dp(4), dp(6), dp(4))
        }
        content.addView(direction(180, "↑\n上"), LinearLayout.LayoutParams(dp(50), dp(48)))
        val middle = row()
        middle.addView(direction(90, "←\n左"), LinearLayout.LayoutParams(dp(50), dp(48)))
        middle.addView(TextView(activity).apply {
            styleText(this)
            text = "方向"
            textSize = 10f
            gravity = Gravity.CENTER
        }, LinearLayout.LayoutParams(dp(50), dp(48)))
        middle.addView(direction(270, "→\n右"), LinearLayout.LayoutParams(dp(50), dp(48)))
        content.addView(middle)
        content.addView(direction(0, "↓\n下"), LinearLayout.LayoutParams(dp(50), dp(48)))
        guide.addView(content, FrameLayout.LayoutParams(-2, -2, Gravity.CENTER))
    }

    private fun direction(rotation: Int, text: String) = TextView(activity).apply {
        styleText(this)
        textSize = 14f
        gravity = Gravity.CENTER
        setLines(2)
        this.text = text
        directions[rotation] = this
    }

    private fun button(label: String, click: () -> Unit) = Button(activity).apply {
        text = label
        textSize = 13f
        isAllCaps = false
        minimumWidth = 0
        minWidth = 0
        minimumHeight = 0
        minHeight = 0
        setPadding(dp(8), 0, dp(8), 0)
        background = null
        styleText(this)
        setOnClickListener { click() }
    }

    private fun styleText(view: TextView) {
        view.setTextColor(Color.WHITE)
        view.setShadowLayer(dp(2).toFloat(), 0f, dp(1).toFloat(), 0xaa000000.toInt())
    }
    private fun row() = LinearLayout(activity).apply { gravity = Gravity.CENTER_VERTICAL }
    private fun capsule(radius: Int, color: Int) = GradientDrawable().apply {
        setColor(color)
        cornerRadius = dp(radius).toFloat()
        setStroke(dp(1), 0x38ffffff)
    }
    private fun dp(value: Int) = (value * activity.resources.displayMetrics.density).roundToInt()
}

internal fun webWallpaperPreviewRotationTarget(dx: Float, dy: Float, threshold: Float): Int? = when {
    maxOf(abs(dx), abs(dy)) < threshold -> null
    abs(dx) > abs(dy) -> if (dx < 0) 90 else 270
    dy < 0 -> 180
    else -> 0
}
