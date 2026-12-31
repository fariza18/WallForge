package com.wallforge

import android.app.Activity
import android.app.WallpaperManager
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.widget.Toast

internal const val LIVE_WALLPAPER_INSTANT_RETURN_MS = 1_000L

internal class LiveWallpaperPicker(
    private val activity: Activity,
    context: Context,
    private val onFinished: (Boolean) -> Unit = {},
) {
    private val app = context.applicationContext
    private val targets = WallpaperTargets(app)
    private val handler = Handler(Looper.getMainLooper())
    private var pending: Bundle? = null
    private var requestId: String? = null
    private var requestFinished: ((Boolean) -> Unit)? = null
    private var returnedAt = 0L
    private val settle = Runnable { checkReturned() }
    val isPending: Boolean get() = pending != null

    fun open(choice: WallpaperChoice, finished: ((Boolean) -> Unit)? = null): Boolean {
        if (pending != null) return false
        requestId = targets.begin(choice)
        val component = ComponentName(app, UnifiedWallpaperService::class.java)
        val before = app.screenState(component)
        requestFinished = finished
        val state = Bundle().apply {
            putString("requestId", requestId)
            putString("component", component.flattenToString())
            putInt("active", before.active)
            putInt("home", before.home)
            putInt("lock", before.lock)
        }
        val directed = Intent(WallpaperManager.ACTION_CHANGE_LIVE_WALLPAPER)
            .putExtra(WallpaperManager.EXTRA_LIVE_WALLPAPER_COMPONENT, component)
        val choices = listOf(directed, Intent(WallpaperManager.ACTION_LIVE_WALLPAPER_CHOOSER),
            Intent(Intent.ACTION_SET_WALLPAPER))
        for ((index, intent) in choices.withIndex()) {
            try {
                state.putBoolean("fallback", index > 0)
                state.putLong("openedAt", SystemClock.elapsedRealtime())
                pending = state
                activity.startActivityForResult(intent, REQUEST)
                AppLog.write(Diagnostic(if (index == 0) Event.WALLPAPER_PICKER else Event.WALLPAPER_FALLBACK))
                return true
            } catch (_: ActivityNotFoundException) {
                pending = null
            } catch (error: Exception) {
                pending = null
                requestFinished = null
                targets.finish(requestId, 0)
                throw error
            }
        }
        requestFinished = null
        targets.finish(requestId, 0)
        throw UserFailure("无法打开系统壁纸选择页")
    }

    fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (requestCode != REQUEST) return false
        pending?.putInt("result", resultCode)
        beginSettling()
        return true
    }

    fun onHostPaused() {
        pending?.putBoolean("leftHost", true)
        handler.removeCallbacks(settle)
        returnedAt = 0
    }

    fun onHostResumed() {
        if (pending?.getBoolean("leftHost") == true) beginSettling()
    }

    private fun beginSettling() {
        if (pending == null) return
        if (returnedAt == 0L) returnedAt = SystemClock.elapsedRealtime()
        handler.removeCallbacks(settle)
        handler.post(settle)
    }

    private fun checkReturned() {
        val state = pending ?: return
        val component = state.getString("component")?.let(ComponentName::unflattenFromString)
        if (component == null) {
            pending = null
            returnedAt = 0
            finish(false)
            return
        }
        val before = ScreenState(state.getInt("home"), state.getInt("lock"), state.getInt("active"))
        val after = app.screenState(component)
        val changed = before.idsKnown && after.idsKnown && (after.home != before.home || after.lock != before.lock)
        val result = state.takeIf { it.containsKey("result") }?.getInt("result")
        val confirmed = !state.getBoolean("fallback") && result == Activity.RESULT_OK
        val destination = if (Build.VERSION.SDK_INT < 34) BOTH_SCREENS else
            wallpaperDestination(before, after, targets.requested(), confirmed)
        val accepted = pickerApplied(state.getBoolean("fallback"), result, after.active != 0,
            before.active != 0, changed) && destination != 0 &&
            (after.active and destination != 0 || confirmed)
        val elapsed = SystemClock.elapsedRealtime() - returnedAt
        val openedAt = state.getLong("openedAt", 0)
        val pickerElapsed = if (openedAt > 0) {
            SystemClock.elapsedRealtime() - openedAt
        } else {
            -1
        }
        if (shouldFallbackToChooser(state.getBoolean("fallback"), result, accepted, changed, pickerElapsed)) {
            state.putBoolean("fallback", true)
            state.remove("result")
            state.remove("leftHost")
            pending = state
            returnedAt = 0
            try {
                state.putLong("openedAt", SystemClock.elapsedRealtime())
                activity.startActivityForResult(Intent(WallpaperManager.ACTION_LIVE_WALLPAPER_CHOOSER), REQUEST)
                AppLog.write(Diagnostic(Event.WALLPAPER_FALLBACK))
            } catch (_: ActivityNotFoundException) {
                try {
                    state.putLong("openedAt", SystemClock.elapsedRealtime())
                    activity.startActivityForResult(Intent(Intent.ACTION_SET_WALLPAPER), REQUEST)
                    AppLog.write(Diagnostic(Event.WALLPAPER_FALLBACK, count = 1))
                } catch (_: Exception) {
                    pending = null
                    returnedAt = 0
                    finish(false)
                }
            } catch (_: Exception) {
                pending = null
                returnedAt = 0
                finish(false)
            }
            return
        }
        if (elapsed < 1_200 && (!accepted || !changed && targets.requested() == 0 || elapsed < 200)) {
            handler.postDelayed(settle, 100)
            return
        }
        pending = null
        returnedAt = 0
        if (confirmed && destination == 0) {
            Toast.makeText(app, "系统未返回应用到哪个屏幕，已保留原壁纸设置", Toast.LENGTH_LONG).show()
        }
        val sharedHomeId = if (destination == HOME_SCREEN && after.lock < 0) after.home else -1
        val applied = finish(accepted, destination, before.lock, sharedHomeId)
        AppLog.write(Diagnostic(Event.WALLPAPER_PICKER, count = if (applied) 1 else 0, ms = elapsed))
    }

    private fun finish(accepted: Boolean, destination: Int = 0, oldLock: Int = -1, sharedHomeId: Int = -1): Boolean {
        val applied = targets.finish(requestId, if (accepted) destination else 0, oldLock, sharedHomeId)
        val callback = requestFinished ?: onFinished
        requestFinished = null
        callback(applied)
        return applied
    }

    fun save(out: Bundle) { out.putBundle("wallpaperPicker", pending) }
    fun restore(saved: Bundle?) {
        pending = saved?.getBundle("wallpaperPicker")
        requestId = pending?.getString("requestId")
    }
    fun cancelPending() {
        if (pending == null) return
        handler.removeCallbacks(settle)
        pending = null
        returnedAt = 0
        finish(false)
    }
    fun destroy() {
        handler.removeCallbacks(settle)
        if (activity.isFinishing) cancelPending()
        requestFinished?.invoke(false)
        requestFinished = null
    }

    private companion object { const val REQUEST = 4701 }
}

internal fun pickerApplied(fallback: Boolean, result: Int?, active: Boolean, wasActive: Boolean, changed: Boolean) =
    (!fallback && result == Activity.RESULT_OK) ||
        active && (result == Activity.RESULT_OK || !wasActive || changed)

internal fun shouldFallbackToChooser(
    fallback: Boolean,
    result: Int?,
    accepted: Boolean,
    changed: Boolean,
    pickerElapsedMs: Long,
) = !fallback && result == Activity.RESULT_CANCELED && !accepted && !changed &&
    pickerElapsedMs in 0 until LIVE_WALLPAPER_INSTANT_RETURN_MS
