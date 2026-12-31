package com.wallforge

import android.app.Activity
import android.content.pm.ActivityInfo
import android.content.res.Configuration
import android.media.AudioManager
import android.provider.Settings
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
import kotlinx.coroutines.withTimeoutOrNull

internal fun movieBrightness(value: Int, maximum: Int): Double {
    val scale = maximum.takeIf { it > 0 } ?: 255
    // Without a matching scale, a vendor value above 255 is not evidence of full brightness.
    return if (value in 0..scale) value.toDouble() / scale else 0.5
}

internal class MovieWindow(private val activity: Activity) {
    private val window get() = activity.window
    private var active = false
    private var brightness = -1f
    private var preference = ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
    private var entryOrientation = Configuration.ORIENTATION_PORTRAIT
    private val brightnessMaximum by lazy {
        val resources = activity.resources
        runCatching {
            val id = resources.getIdentifier("config_screenBrightnessSettingMaximum", "integer", "android")
            if (id == 0) 255 else resources.getInteger(id)
        }.getOrDefault(255)
    }

    suspend fun fullscreen(enabled: Boolean) {
        if (enabled) {
            if (active) return
            active = true
            brightness = window.attributes.screenBrightness
            entryOrientation = activity.resources.configuration.orientation
            preference = activity.requestedOrientation
        } else {
            if (!active) return
            active = false
            setBrightness(brightness)
            restoreDirection()
        }
        updateBars()
    }

    fun focus() { if (active) updateBars() }

    private fun updateBars() {
        val bars = WindowInsetsCompat.Type.systemBars()
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        if (active) {
            controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            controller.hide(bars)
        } else {
            controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_DEFAULT
            controller.show(bars)
        }
    }

    private suspend fun restoreDirection() {
        val target = if (entryOrientation == Configuration.ORIENTATION_PORTRAIT) {
            ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        } else {
            ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
        }
        if (activity.resources.configuration.orientation != entryOrientation) {
            activity.requestedOrientation = target
            withTimeoutOrNull(3000) {
                while (activity.resources.configuration.orientation != entryOrientation) delay(16)
            }
        }
        activity.requestedOrientation = preference
    }

    private fun setBrightness(value: Float) {
        window.attributes = window.attributes.apply { screenBrightness = value }
    }

    fun level(light: Boolean, value: Double?): Double? {
        if (!active) return null
        if (light) {
            if (value != null) setBrightness(value.coerceIn(.01, 1.0).toFloat())
            val current = window.attributes.screenBrightness
            if (current >= 0) return current.toDouble()
            val system = Settings.System.getInt(activity.contentResolver, Settings.System.SCREEN_BRIGHTNESS, -1)
            return movieBrightness(system, brightnessMaximum)
        }
        val audio = activity.getSystemService(AudioManager::class.java)
        val stream = AudioManager.STREAM_MUSIC
        val max = audio.getStreamMaxVolume(stream).coerceAtLeast(1)
        if (value != null) {
            val target = (value.coerceIn(0.0, 1.0) * max).roundToInt()
            if (target != audio.getStreamVolume(stream)) audio.setStreamVolume(stream, target, 0)
        }
        return audio.getStreamVolume(stream).toDouble() / max
    }
}
