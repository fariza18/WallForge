package com.wallforge

import android.app.Activity
import android.app.WallpaperManager
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock

internal const val LIVE_WALLPAPER_INSTANT_RETURN_MS = 1_000L

internal class LiveWallpaperPicker(
    private val activity: Activity,
    context: Context,
    private val onFinished: (Boolean) -> Unit = {},
) {
    private val app = context.applicationContext
    private val manager = WallpaperManager.getInstance(app)
    private val handler = Handler(Looper.getMainLooper())
    private var pending: Bundle? = null
    private var requestFinished: ((Boolean) -> Unit)? = null
    private var returnedAt = 0L
    private val settle = Runnable { checkReturned() }
    val isPending: Boolean get() = pending != null

    fun open(component: ComponentName, finished: ((Boolean) -> Unit)? = null): Boolean {
        if (pending != null) return false
        requestFinished = finished
        val state = Bundle().apply {
            putString("component", component.flattenToString())
            putBoolean("active", isLiveWallpaperActive(app, component))
            putInt("home", wallpaperId(WallpaperManager.FLAG_SYSTEM))
            putInt("lock", wallpaperId(WallpaperManager.FLAG_LOCK))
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
                throw error
            }
        }
        requestFinished = null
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
        val active = isLiveWallpaperActive(app, component)
        val changed = wallpaperId(WallpaperManager.FLAG_SYSTEM) != state.getInt("home") ||
            wallpaperId(WallpaperManager.FLAG_LOCK) != state.getInt("lock")
        val result = state.takeIf { it.containsKey("result") }?.getInt("result")
        val accepted = pickerApplied(state.getBoolean("fallback"), result, active,
            state.getBoolean("active"), changed)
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
        if (!accepted && elapsed < 1_200) {
            handler.postDelayed(settle, 100)
            return
        }
        pending = null
        returnedAt = 0
        AppLog.write(Diagnostic(Event.WALLPAPER_PICKER, count = if (accepted) 1 else 0, ms = elapsed))
        finish(accepted)
    }

    private fun finish(accepted: Boolean) {
        val callback = requestFinished ?: onFinished
        requestFinished = null
        callback(accepted)
    }

    fun save(out: Bundle) { out.putBundle("wallpaperPicker", pending) }
    fun restore(saved: Bundle?) { pending = saved?.getBundle("wallpaperPicker") }
    fun cancelPending() {
        if (pending == null) return
        handler.removeCallbacks(settle)
        pending = null
        returnedAt = 0
        finish(false)
    }
    fun destroy() { handler.removeCallbacks(settle) }
    private fun wallpaperId(which: Int) = runCatching { manager.getWallpaperId(which) }.getOrDefault(-1)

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

internal fun isLiveWallpaperActive(context: Context, component: ComponentName): Boolean {
    val manager = WallpaperManager.getInstance(context)
    if (android.os.Build.VERSION.SDK_INT >= 34) {
        return listOf(WallpaperManager.FLAG_SYSTEM, WallpaperManager.FLAG_LOCK).any { which ->
            runCatching {
                manager.getWallpaperInfo(which)?.component == component
            }.getOrDefault(false)
        }
    }
    return runCatching { manager.wallpaperInfo?.component == component }.getOrDefault(false)
}
