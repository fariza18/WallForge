package com.wallforge

import android.content.Context
import android.view.MotionEvent
import android.view.ScaleGestureDetector
import android.view.View
import android.view.ViewConfiguration
import kotlin.math.hypot

internal class WebWallpaperPreviewGestures(
    context: Context,
    private val current: () -> WebWallpaperConfig,
    private val changed: (WebWallpaperConfig) -> Unit,
    private val interacting: (Boolean) -> Unit,
    private val webTap: (Float, Float) -> Unit,
    private val tapped: () -> Unit,
) : View.OnTouchListener {
    private val slop = ViewConfiguration.get(context).scaledTouchSlop
    private val taps = WebWallpaperTap(slop, ViewConfiguration.getLongPressTimeout())
    private var startedTapEnabled = false
    private var lastX = 0.0
    private var lastY = 0.0
    private var startX = 0.0
    private var startY = 0.0
    private var moved = false
    private var multiTouch = false
    private var surface: View? = null
    private val scale = ScaleGestureDetector(context, object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
        override fun onScaleBegin(detector: ScaleGestureDetector): Boolean {
            moved = true
            return true
        }
        override fun onScale(detector: ScaleGestureDetector): Boolean {
            val view = surface ?: return false
            changed(zoomWebWallpaper(current(), view.width, view.height, detector.scaleFactor.toDouble(),
                detector.focusX.toDouble(), detector.focusY.toDouble()))
            return true
        }
    })

    override fun onTouch(view: View, event: MotionEvent): Boolean {
        surface = view
        scale.onTouchEvent(event)
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                startedTapEnabled = current().tapEnabled
                if (startedTapEnabled) taps.touch(event)
                startX = event.x.toDouble()
                startY = event.y.toDouble()
                lastX = startX
                lastY = startY
                moved = false
                multiTouch = false
                interacting(true)
            }
            MotionEvent.ACTION_POINTER_DOWN, MotionEvent.ACTION_POINTER_UP -> {
                if (startedTapEnabled) taps.touch(event)
                moved = true
                multiTouch = true
                val index = if (event.actionMasked == MotionEvent.ACTION_POINTER_UP && event.actionIndex == 0) 1 else 0
                lastX = event.getX(index).toDouble()
                lastY = event.getY(index).toDouble()
            }
            MotionEvent.ACTION_MOVE -> {
                if (startedTapEnabled) taps.touch(event)
                val x = event.x.toDouble()
                val y = event.y.toDouble()
                if (!moved && hypot(x - startX, y - startY) > slop) moved = true
                if (moved && !multiTouch && !scale.isInProgress && event.pointerCount == 1) {
                    val config = current()
                    changed(dragWebWallpaper(config,
                        webWallpaperGeometry(view.width, view.height, config, preview = true),
                        x - lastX, y - lastY))
                }
                lastX = x
                lastY = y
            }
            MotionEvent.ACTION_UP -> {
                val isTap = if (startedTapEnabled) taps.touch(event) else !moved && !multiTouch
                interacting(false)
                when (webWallpaperPreviewTapAction(startedTapEnabled && current().tapEnabled, isTap)) {
                    WebWallpaperPreviewTapAction.WEB -> webTap(event.x, event.y)
                    WebWallpaperPreviewTapAction.CONTROLS -> { view.performClick(); tapped() }
                    WebWallpaperPreviewTapAction.NONE -> Unit
                }
                multiTouch = false
                startedTapEnabled = false
            }
            MotionEvent.ACTION_CANCEL -> {
                if (startedTapEnabled) taps.touch(event)
                interacting(false)
                multiTouch = false
                startedTapEnabled = false
            }
        }
        return true
    }
}

internal enum class WebWallpaperPreviewTapAction { NONE, WEB, CONTROLS }

internal fun webWallpaperPreviewTapAction(tapEnabled: Boolean, tapped: Boolean) = when {
    !tapped -> WebWallpaperPreviewTapAction.NONE
    tapEnabled -> WebWallpaperPreviewTapAction.WEB
    else -> WebWallpaperPreviewTapAction.CONTROLS
}
