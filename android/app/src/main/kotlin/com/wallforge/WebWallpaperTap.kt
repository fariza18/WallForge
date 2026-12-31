package com.wallforge

import android.view.MotionEvent
import kotlin.math.hypot

internal class WebWallpaperTap(private val slop: Int, private val longPressMs: Int) {
    private var down = false
    private var startX = 0f
    private var startY = 0f
    private var lastCommand: Boolean? = null
    private var lastAt = 0L
    private var lastX = 0f
    private var lastY = 0f

    fun reset() {
        down = false
        lastCommand = null
    }

    fun touch(event: MotionEvent): Boolean = touch(
        event.actionMasked, event.x, event.y, event.eventTime, event.eventTime - event.downTime,
    )

    fun touch(action: Int, x: Float, y: Float, time: Long, duration: Long): Boolean {
        if (action == MotionEvent.ACTION_DOWN) {
            down = true
            startX = x
            startY = y
            return false
        }
        if (!down) return false
        if (hypot(x - startX, y - startY) > slop || duration >= longPressMs) down = false
        if (action == MotionEvent.ACTION_MOVE) return false
        val tapped = down && action == MotionEvent.ACTION_UP
        down = false
        return tapped && accept(false, x, y, time)
    }

    fun command(x: Float, y: Float, time: Long) = accept(true, x, y, time)

    // Some launchers deliver both the command and a touch stream for the same tap.
    private fun accept(command: Boolean, x: Float, y: Float, time: Long): Boolean {
        if (lastCommand == !command && kotlin.math.abs(time - lastAt) < 180 &&
            hypot(x - lastX, y - lastY) <= slop) {
            lastCommand = null
            return false
        }
        lastCommand = command
        lastAt = time
        lastX = x
        lastY = y
        return true
    }
}
