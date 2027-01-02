package com.wallforge

import android.app.Activity
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.min
import kotlin.math.roundToInt

internal const val WEB_PREVIEW_CONTROL_BAR_HORIZONTAL_PADDING_DP = 4
internal const val WEB_PREVIEW_BACK_BUTTON_WIDTH_DP = 78
internal const val WEB_PREVIEW_ROTATE_BUTTON_WIDTH_DP = 72
internal const val WEB_PREVIEW_APPLY_BUTTON_WIDTH_DP = 112

internal fun webWallpaperPreviewControlBarWidthDp() =
    WEB_PREVIEW_BACK_BUTTON_WIDTH_DP + WEB_PREVIEW_ROTATE_BUTTON_WIDTH_DP +
        WEB_PREVIEW_APPLY_BUTTON_WIDTH_DP + WEB_PREVIEW_CONTROL_BAR_HORIZONTAL_PADDING_DP * 2

internal class WebWallpaperPreviewControls(
    private val activity: Activity,
    private val root: FrameLayout,
    private val current: () -> WebWallpaperConfig,
    private val changed: (WebWallpaperConfig) -> Unit,
    close: () -> Unit,
    apply: () -> Unit,
) {
    private val group = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER }
    private val bar = row().apply {
        isClickable = true
        minimumWidth = dp(webWallpaperPreviewControlBarWidthDp())
        setPadding(dp(WEB_PREVIEW_CONTROL_BAR_HORIZONTAL_PADDING_DP), dp(3),
            dp(WEB_PREVIEW_CONTROL_BAR_HORIZONTAL_PADDING_DP), dp(3))
        background = capsule(30, 0x7814161b)
    }
    private val zoomLabel = TextView(activity).apply {
        textSize = 11f
        gravity = Gravity.CENTER
        setPadding(dp(9), 0, dp(9), 0)
        setTextColor(Color.WHITE)
        background = capsule(14, 0x7814161b)
    }
    private val joystick = RotationJoystickView(activity).apply { visibility = View.GONE }
    private var controlsVisible = true
    private var adjusting = false
    private var rotationButton: Button? = null
    private var activePointerId = MotionEvent.INVALID_POINTER_ID
    private var rotationGesture = false
    private var gestureConsumed = false
    private var targetRotation: Int? = null
    private var downX = 0f
    private var downY = 0f
    private var insetLeft = 0
    private var insetTop = 0
    private var insetRight = 0
    private var insetBottom = 0

    init {
        bar.addButton(button("‹ 返回", close), WEB_PREVIEW_BACK_BUTTON_WIDTH_DP, 48)
        bar.addButton(button("旋转") {
            changed(current().copy(rotation = (current().rotation + 90) % 360))
        }.also(::watchRotation), WEB_PREVIEW_ROTATE_BUTTON_WIDTH_DP, 48)
        val applyButton = button("应用壁纸", apply).apply {
            setTextColor(0xff18200d.toInt())
            setShadowLayer(0f, 0f, 0f, Color.TRANSPARENT)
            setTypeface(typeface, Typeface.BOLD)
            background = capsule(24, 0xffc6ff66.toInt())
        }
        bar.addButton(applyButton, WEB_PREVIEW_APPLY_BUTTON_WIDTH_DP, 48)
        group.addView(zoomLabel, LinearLayout.LayoutParams(-2, dp(24)).apply {
            gravity = Gravity.CENTER_HORIZONTAL
            bottomMargin = dp(6)
        })
        group.addView(bar, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT,
        ).apply { gravity = Gravity.CENTER_HORIZONTAL })
        root.addView(group, FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL).apply {
            setMargins(dp(8), 0, dp(8), dp(8))
        })
        val joystickSize = dp(144)
        root.addView(joystick, FrameLayout.LayoutParams(joystickSize, joystickSize))
        root.setOnApplyWindowInsetsListener { _, insets ->
            val sides = if (Build.VERSION.SDK_INT >= 30) {
                val cutout = insets.getInsets(android.view.WindowInsets.Type.displayCutout())
                val navigation = insets.getInsetsIgnoringVisibility(android.view.WindowInsets.Type.navigationBars())
                webWallpaperPreviewOverlayInsets(
                    WebWallpaperPreviewInsets(cutout.left, cutout.top, cutout.right, cutout.bottom),
                    WebWallpaperPreviewInsets(navigation.left, 0, navigation.right, navigation.bottom),
                ).let { intArrayOf(it.left, it.right, it.top, it.bottom) }
            } else {
                @Suppress("DEPRECATION")
                intArrayOf(insets.stableInsetLeft, insets.stableInsetRight, 0, insets.stableInsetBottom)
            }
            insetLeft = sides[0]
            insetRight = sides[1]
            insetTop = sides[2]
            insetBottom = sides[3]
            val position = group.layoutParams as FrameLayout.LayoutParams
            position.leftMargin = dp(8) + sides[0]
            position.rightMargin = dp(8) + sides[1]
            position.bottomMargin = dp(8) + sides[3]
            group.layoutParams = position
            insets
        }
        root.requestApplyInsets()
        refresh()
    }

    fun refresh() {
        val config = current()
        zoomLabel.text = String.format(java.util.Locale.ROOT, "%.2f×", config.zoom)
        updateVisibility()
    }

    fun setAdjusting(active: Boolean) {
        adjusting = active
        updateVisibility()
    }

    fun tapCanvas() {
        controlsVisible = !controlsVisible
        if (!controlsVisible) cancelGesture()
        updateVisibility()
    }

    private fun updateVisibility() {
        group.visibility = if (controlsVisible || adjusting) View.VISIBLE else View.GONE
        bar.visibility = if (controlsVisible) View.VISIBLE else View.GONE
        zoomLabel.visibility = if (controlsVisible || adjusting) View.VISIBLE else View.GONE
    }

    fun cancelGesture() {
        rotationButton?.isPressed = false
        activePointerId = MotionEvent.INVALID_POINTER_ID
        rotationGesture = false
        gestureConsumed = false
        targetRotation = null
        joystick.visibility = View.GONE
        joystick.updateState(0f, 0f, null)
    }

    fun destroy() {
        cancelGesture()
        rotationButton?.setOnTouchListener(null)
        rotationButton = null
    }

    private fun watchRotation(button: Button) {
        rotationButton = button
        val dragSlop = dp(10).toFloat()
        button.setOnTouchListener { view, event ->
            val pointerRaw = { pointerIndex: Int ->
                if (Build.VERSION.SDK_INT >= 29) {
                    event.getRawX(pointerIndex) to event.getRawY(pointerIndex)
                } else {
                    (event.rawX - event.x + event.getX(pointerIndex)) to
                        (event.rawY - event.y + event.getY(pointerIndex))
                }
            }
            val insideView = { pointerIndex: Int ->
                val x = event.getX(pointerIndex)
                val y = event.getY(pointerIndex)
                x >= 0f && x <= view.width && y >= 0f && y <= view.height
            }
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    activePointerId = event.getPointerId(0)
                    downX = event.rawX
                    downY = event.rawY
                    rotationGesture = false
                    gestureConsumed = false
                    targetRotation = null
                    view.isPressed = true
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    if (gestureConsumed && !rotationGesture) return@setOnTouchListener true
                    val pointerIndex = event.findPointerIndex(activePointerId)
                    if (pointerIndex < 0) return@setOnTouchListener true
                    val (rx, ry) = pointerRaw(pointerIndex)
                    val dx = rx - downX
                    val dy = ry - downY
                    if (!rotationGesture && hypot(dx.toDouble(), dy.toDouble()) >= dragSlop) {
                        rotationGesture = true
                        gestureConsumed = true
                        view.isPressed = false
                        view.parent?.requestDisallowInterceptTouchEvent(true)
                        activity.window.decorView.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                        showJoystick()
                    }
                    if (rotationGesture) {
                        updateTarget(dx, dy)
                    } else {
                        view.isPressed = insideView(pointerIndex)
                    }
                    true
                }
                MotionEvent.ACTION_POINTER_UP -> {
                    if (event.getPointerId(event.actionIndex) != activePointerId) {
                        return@setOnTouchListener true
                    }
                    view.isPressed = false
                    if (rotationGesture) {
                        val (rx, ry) = pointerRaw(event.actionIndex)
                        updateTarget(rx - downX, ry - downY)
                        val next = targetRotation
                        cancelGesture()
                        gestureConsumed = true
                        next?.let { changed(current().copy(rotation = it)) }
                    } else if (!gestureConsumed) {
                        val shouldClick = insideView(event.actionIndex)
                        cancelGesture()
                        gestureConsumed = true
                        if (shouldClick) view.performClick()
                    } else {
                        activePointerId = MotionEvent.INVALID_POINTER_ID
                    }
                    true
                }
                MotionEvent.ACTION_UP -> {
                    view.isPressed = false
                    if (rotationGesture) {
                        val pointerIndex = event.findPointerIndex(activePointerId)
                        if (pointerIndex >= 0) {
                            val (rx, ry) = pointerRaw(pointerIndex)
                            updateTarget(rx - downX, ry - downY)
                        }
                        val next = targetRotation
                        cancelGesture()
                        next?.let { changed(current().copy(rotation = it)) }
                    } else if (!gestureConsumed && activePointerId != MotionEvent.INVALID_POINTER_ID) {
                        val pointerIndex = event.findPointerIndex(activePointerId)
                        val shouldClick = pointerIndex >= 0 && insideView(pointerIndex)
                        cancelGesture()
                        if (shouldClick) view.performClick()
                    } else {
                        cancelGesture()
                    }
                    true
                }
                MotionEvent.ACTION_CANCEL -> {
                    cancelGesture()
                    true
                }
                else -> true
            }
        }
    }

    private fun showJoystick() {
        val location = IntArray(2)
        root.getLocationOnScreen(location)
        val size = dp(144)
        val minLeft = insetLeft
        val maxLeft = (root.width - insetRight - size).coerceAtLeast(minLeft)
        val minTop = insetTop
        val maxTop = (root.height - insetBottom - size).coerceAtLeast(minTop)
        val left = (downX.toInt() - location[0] - size / 2).coerceIn(minLeft, maxLeft)
        val top = (downY.toInt() - location[1] - size / 2).coerceIn(minTop, maxTop)
        (joystick.layoutParams as FrameLayout.LayoutParams).also {
            it.width = size
            it.height = size
            it.leftMargin = left
            it.topMargin = top
            it.gravity = Gravity.TOP or Gravity.LEFT
            joystick.layoutParams = it
        }
        joystick.visibility = View.VISIBLE
        joystick.updateState(0f, 0f, null)
    }

    private fun updateTarget(dx: Float, dy: Float) {
        val next = webWallpaperPreviewRotationTarget(dx, dy, dp(24).toFloat())
        if (next != targetRotation && next != null) {
            activity.window.decorView.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
        }
        targetRotation = next
        joystick.updateState(dx, dy, next)
    }

    private fun LinearLayout.addButton(button: Button, width: Int, height: Int) {
        button.minWidth = dp(width)
        addView(button, LinearLayout.LayoutParams(dp(width), dp(height)))
    }

    private fun button(label: String, click: () -> Unit) = Button(activity).apply {
        text = label
        textSize = 13f
        maxLines = 1
        setAutoSizeTextTypeUniformWithConfiguration(dp(10), textSize.roundToInt().coerceAtLeast(dp(11)),
            1, android.util.TypedValue.COMPLEX_UNIT_PX)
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

internal data class WebWallpaperPreviewInsets(val left: Int, val top: Int, val right: Int, val bottom: Int)

internal fun webWallpaperPreviewOverlayInsets(
    cutout: WebWallpaperPreviewInsets,
    navigation: WebWallpaperPreviewInsets,
) = WebWallpaperPreviewInsets(
    maxOf(cutout.left, navigation.left),
    cutout.top,
    maxOf(cutout.right, navigation.right),
    maxOf(cutout.bottom, navigation.bottom),
)

private class RotationJoystickView(context: Context) : View(context) {
    private val density = context.resources.displayMetrics.density
    private val accent = 0xffc6ff66.toInt()
    private val onAccent = 0xff18200d.toInt()
    private var dragDx = 0f
    private var dragDy = 0f
    private var activeRotation: Int? = null

    private val basePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xcc14161b.toInt() }
    private val sectorPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0x47c6ff66 }
    private val ringPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = 1.4f * density
    }
    private val innerRingPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = 1f * density
        color = 0x28ffffff
    }
    private val stemPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        strokeWidth = 4f * density
        strokeCap = Paint.Cap.ROUND
    }
    private val shadowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0x55000000 }
    private val knobPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val knobStrokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = 1.2f * density
    }
    private val knobCorePaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val labelPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textAlign = Paint.Align.CENTER
    }
    private val arcRect = RectF()

    fun updateState(dx: Float, dy: Float, active: Int?) {
        dragDx = dx
        dragDy = dy
        activeRotation = active
        invalidate()
    }

    override fun onDraw(canvas: Canvas) {
        val cx = width / 2f
        val cy = height / 2f
        val radius = 52f * density
        val maxTravel = 28f * density

        canvas.drawCircle(cx, cy, radius, basePaint)

        activeRotation?.let { rot ->
            val startAngle = when (rot) {
                180 -> -135f
                270 -> -45f
                0 -> 45f
                90 -> 135f
                else -> 0f
            }
            arcRect.set(cx - radius + 2f * density, cy - radius + 2f * density,
                cx + radius - 2f * density, cy + radius - 2f * density)
            canvas.drawArc(arcRect, startAngle, 90f, true, sectorPaint)
        }

        ringPaint.color = if (activeRotation != null) 0xd9c6ff66.toInt() else 0x55ffffff
        canvas.drawCircle(cx, cy, radius, ringPaint)
        canvas.drawCircle(cx, cy, 22f * density, innerRingPaint)

        val labelRadius = radius - 14f * density
        drawLabel(canvas, "上", 180, cx, cy - labelRadius)
        drawLabel(canvas, "下", 0, cx, cy + labelRadius)
        drawLabel(canvas, "左", 90, cx - labelRadius, cy)
        drawLabel(canvas, "右", 270, cx + labelRadius, cy)

        val dist = hypot(dragDx.toDouble(), dragDy.toDouble()).toFloat()
        val travel = min(dist, maxTravel)
        val kx = if (dist > 0.001f) cx + dragDx / dist * travel else cx
        val ky = if (dist > 0.001f) cy + dragDy / dist * travel else cy

        if (travel > 2f * density) {
            stemPaint.color = if (activeRotation != null) 0x73c6ff66 else 0x73ffffff
            canvas.drawLine(cx, cy, kx, ky, stemPaint)
        }

        val knobRadius = 15f * density
        canvas.drawCircle(kx, ky + 2f * density, knobRadius, shadowPaint)
        knobPaint.color = if (activeRotation != null) accent else 0xe8f2f4f8.toInt()
        canvas.drawCircle(kx, ky, knobRadius, knobPaint)
        knobStrokePaint.color = if (activeRotation != null) (onAccent and 0x00ffffff) or 0x59000000 else Color.WHITE
        canvas.drawCircle(kx, ky, knobRadius, knobStrokePaint)
        knobCorePaint.color = if (activeRotation != null) (onAccent and 0x00ffffff) or 0x52000000 else 0x3314161b
        canvas.drawCircle(kx, ky, 5.5f * density, knobCorePaint)
    }

    private fun drawLabel(canvas: Canvas, text: String, rotation: Int, x: Float, y: Float) {
        val selected = activeRotation == rotation
        labelPaint.textSize = (if (selected) 13f else 11.5f) * density
        labelPaint.typeface = if (selected) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
        labelPaint.color = if (selected) accent else 0xb8ffffff.toInt()
        val fm = labelPaint.fontMetrics
        canvas.drawText(text, x, y - (fm.ascent + fm.descent) / 2f, labelPaint)
    }
}

internal fun webWallpaperPreviewRotationTarget(dx: Float, dy: Float, threshold: Float): Int? = when {
    hypot(dx.toDouble(), dy.toDouble()) < threshold -> null
    abs(dx) >= abs(dy) -> if (dx > 0) 270 else 90
    dy < 0 -> 180
    else -> 0
}
