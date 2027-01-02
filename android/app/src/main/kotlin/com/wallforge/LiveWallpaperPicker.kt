package com.wallforge

import android.app.Activity
import android.app.AlertDialog
import android.app.WallpaperManager
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ResolveInfo
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.widget.Toast
import java.util.Locale

internal const val LIVE_WALLPAPER_INSTANT_RETURN_MS = 1_000L

internal class LiveWallpaperPicker(
    private val activity: Activity,
    context: Context,
    private val onFinished: (Boolean) -> Unit = {},
) {
    private val app = context.applicationContext
    private val targets = WallpaperTargets(app)
    private val pickerPrefs by lazy {
        app.getSharedPreferences("wallpaper_picker", Context.MODE_PRIVATE)
    }
    private val handler = Handler(Looper.getMainLooper())
    private var pending: Bundle? = null
    private var requestId: String? = null
    private var requestFinished: ((Boolean) -> Unit)? = null
    private var pickerDialog: AlertDialog? = null
    private var destroyed = false
    private var returnedAt = 0L
    private val settle = Runnable { checkReturned() }
    val isPending: Boolean get() =
        pickerDialog != null || targets.pending()?.fresh(System.currentTimeMillis()) == true

    fun open(
        choice: WallpaperChoice,
        finished: ((Boolean) -> Unit)? = null,
    ): Boolean {
        if (destroyed || isPending) return false
        requestFinished = finished
        return try {
            openPicker(choice).also { if (!it) requestFinished = null }
        } catch (error: Exception) {
            requestFinished = null
            throw error
        }
    }

    private fun openPicker(choice: WallpaperChoice): Boolean {
        val candidates = pickerCandidates()
        val preferred = pickerPrefs.getString("component", null)
            ?.let { ComponentName.unflattenFromString(it) }
        if (preferred != null) {
            if (candidates.any { it.componentName == preferred } && launchDirected(choice, preferred)) return true
            clearDefaultPicker()
        }
        return selectPicker(choice, candidates.filterNot { it.componentName == preferred })
    }

    fun clearDefaultPicker(): Boolean = pickerPrefs.edit().remove("component").commit()

    private fun selectPicker(choice: WallpaperChoice, available: List<ResolveInfo>): Boolean {
        if (available.size == 1) {
            val component = available.single().componentName
            pickerPrefs.edit().putString("component", component.flattenToString()).apply()
            if (launchDirected(choice, component)) return true
            clearDefaultPicker()
            return launchGeneric(choice)
        }
        if (available.size > 1) {
            val manager = app.packageManager
            val labels = available.map { it.loadLabel(manager).toString() }.toTypedArray()
            val dialog = AlertDialog.Builder(activity)
                .setTitle("选择壁纸设置程序")
                .setItems(labels) { clicked, which ->
                    if (pickerDialog !== clicked) return@setItems
                    // The old dialog dismisses after the click and must not finish the new picker.
                    pickerDialog = null
                    val opened = try {
                        val component = available[which].componentName
                        pickerPrefs.edit().putString("component", component.flattenToString()).apply()
                        if (launchDirected(choice, component)) true else {
                            clearDefaultPicker()
                            selectPicker(choice, available.filterIndexed { index, _ -> index != which })
                        }
                    } catch (_: Exception) {
                        Toast.makeText(app, "无法打开系统壁纸选择页", Toast.LENGTH_SHORT).show()
                        false
                    }
                    if (!opened) notifyFinished(false)
                }
                .setNegativeButton("取消", null)
                .create()
            dialog.setOnDismissListener {
                if (pickerDialog === dialog) {
                    pickerDialog = null
                    notifyFinished(false)
                }
            }
            dialog.show()
            pickerDialog = dialog
            return true
        }
        return launchGeneric(choice)
    }

    private fun pickerCandidates(): List<ResolveInfo> {
        val intent = Intent(WallpaperManager.ACTION_CHANGE_LIVE_WALLPAPER)
        return app.packageManager.queryIntentActivities(intent, PackageManager.MATCH_DEFAULT_ONLY)
            .distinctBy { it.componentName }
            .sortedBy { it.loadLabel(app.packageManager).toString().lowercase(Locale.ROOT) }
    }

    private val ResolveInfo.componentName: ComponentName
        get() = ComponentName(activityInfo.packageName, activityInfo.name)

    private fun launchDirected(choice: WallpaperChoice, picker: ComponentName): Boolean {
        val service = ComponentName(app, UnifiedWallpaperService::class.java)
        val intent = Intent(WallpaperManager.ACTION_CHANGE_LIVE_WALLPAPER)
            .setComponent(picker)
            .putExtra(WallpaperManager.EXTRA_LIVE_WALLPAPER_COMPONENT, service)
        val stored = targets.begin(choice, app.screenState(service))
        requestId = stored.id
        pending = bundle(stored, service)
        return try {
            activity.startActivityForResult(intent, REQUEST)
            AppLog.write(Diagnostic(Event.WALLPAPER_PICKER))
            true
        } catch (_: Exception) {
            discardLaunch(stored.id)
            false
        }
    }

    private fun launchGeneric(choice: WallpaperChoice): Boolean {
        val component = ComponentName(app, UnifiedWallpaperService::class.java)
        val before = app.screenState(component)
        val stored = targets.begin(choice, before)
        requestId = stored.id
        val directed = Intent(WallpaperManager.ACTION_CHANGE_LIVE_WALLPAPER)
            .putExtra(WallpaperManager.EXTRA_LIVE_WALLPAPER_COMPONENT, component)
        val choices = listOf(directed, Intent(WallpaperManager.ACTION_LIVE_WALLPAPER_CHOOSER),
            Intent(Intent.ACTION_SET_WALLPAPER))
        for ((index, intent) in choices.withIndex()) {
            try {
                val attempt = targets.updatePending(stored.id) {
                    it.copy(fallback = index > 0, result = null, requested = 0,
                        openedAt = System.currentTimeMillis())
                } ?: return false
                pending = bundle(attempt, component)
                activity.startActivityForResult(intent, REQUEST)
                AppLog.write(Diagnostic(if (index == 0) Event.WALLPAPER_PICKER else Event.WALLPAPER_FALLBACK))
                return true
            } catch (_: ActivityNotFoundException) {
                pending = null
            } catch (error: Exception) {
                discardLaunch(stored.id)
                throw error
            }
        }
        discardLaunch(stored.id)
        throw UserFailure("无法打开系统壁纸选择页")
    }

    private fun discardLaunch(id: String) {
        pending = null
        requestId = null
        targets.finish(id, 0)
    }

    fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (requestCode != REQUEST) return false
        val id = requestId ?: return true
        val updated = targets.updatePending(id) { it.copy(result = resultCode) }
        if (updated != null) pending = bundle(updated, ComponentName(app, UnifiedWallpaperService::class.java))
        beginSettling()
        return true
    }

    fun onHostPaused() {
        handler.removeCallbacks(settle)
        returnedAt = 0
    }

    fun onHostResumed() {
        val stored = targets.pending()
        if (stored == null) {
            val completed = requestId?.let(targets::completed) == true
            pending = null
            if (completed) notifyFinished(true)
            return
        }
        if (!stored.fresh(System.currentTimeMillis())) {
            targets.finish(stored.id, 0)
            pending = null
            notifyFinished(false)
            return
        }
        requestId = stored.id
        pending = bundle(stored, ComponentName(app, UnifiedWallpaperService::class.java))
        beginSettling()
    }

    private fun beginSettling() {
        if (targets.pending() == null) return
        if (returnedAt == 0L) returnedAt = android.os.SystemClock.elapsedRealtime()
        handler.removeCallbacks(settle)
        handler.post(settle)
    }

    private fun checkReturned() {
        val stored = targets.pending() ?: run {
            pending = null
            returnedAt = 0
            val completed = requestId?.let(targets::completed) == true
            if (completed) notifyFinished(true)
            return
        }
        val state = bundle(stored, ComponentName(app, UnifiedWallpaperService::class.java))
        pending = state
        val component = ComponentName(app, UnifiedWallpaperService::class.java)
        val after = app.screenState(component)
        val result = stored.result
        val destination = wallpaperAppliedDestination(stored, after, Build.VERSION.SDK_INT)
        val accepted = destination != 0
        val changed = stored.before.idsKnown && after.idsKnown &&
            (stored.before.home != after.home || stored.before.lock != after.lock)
        val elapsed = android.os.SystemClock.elapsedRealtime() - returnedAt
        val pickerElapsed = System.currentTimeMillis() - stored.openedAt
        if (shouldFallbackToChooser(stored.fallback, result, accepted, changed, pickerElapsed)) {
            launchChooserFallback(stored.id)
            return
        }
        if (elapsed < 1_200 && !accepted) {
            handler.postDelayed(settle, 100)
            return
        }
        pending = null
        returnedAt = 0
        if (!stored.fallback && result == Activity.RESULT_OK && destination == 0) {
            Toast.makeText(app, "系统未返回应用到哪个屏幕，已保留原壁纸设置", Toast.LENGTH_LONG).show()
        }
        val applied = finish(accepted, destination,
            if (destination == HOME_SCREEN && after.lock < 0) after.home else -1)
        AppLog.write(Diagnostic(Event.WALLPAPER_PICKER, count = if (applied) 1 else 0, ms = elapsed))
    }

    private fun launchChooserFallback(id: String) {
        val intents = listOf(
            Intent(WallpaperManager.ACTION_LIVE_WALLPAPER_CHOOSER),
            Intent(Intent.ACTION_SET_WALLPAPER),
        )
        for ((index, intent) in intents.withIndex()) {
            val attempt = targets.updatePending(id) {
                it.copy(fallback = true, result = null, requested = 0, openedAt = System.currentTimeMillis())
            } ?: return
            pending = bundle(attempt, ComponentName(app, UnifiedWallpaperService::class.java))
            returnedAt = 0
            try {
                activity.startActivityForResult(intent, REQUEST)
                AppLog.write(Diagnostic(Event.WALLPAPER_FALLBACK, count = index))
                return
            } catch (_: ActivityNotFoundException) {
                pending = null
            } catch (_: Exception) {
                discardLaunch(id)
                notifyFinished(false)
                return
            }
        }
        discardLaunch(id)
        notifyFinished(false)
    }

    private fun finish(accepted: Boolean, destination: Int = 0, sharedHomeId: Int = -1): Boolean {
        val applied = targets.finish(requestId, if (accepted) destination else 0, sharedHomeId)
        notifyFinished(applied)
        return applied
    }

    private fun notifyFinished(applied: Boolean) {
        val callback = requestFinished ?: onFinished
        requestFinished = null
        requestId = null
        returnedAt = 0
        callback(applied)
    }

    private fun bundle(stored: WallpaperPending, component: ComponentName) = Bundle().apply {
        putString("requestId", stored.id)
        putString("component", component.flattenToString())
        putInt("active", stored.before.active)
        putInt("home", stored.before.home)
        putInt("lock", stored.before.lock)
        putBoolean("fallback", stored.fallback)
        putLong("openedAt", stored.openedAt)
        stored.result?.let { putInt("result", it) }
    }

    fun save(out: Bundle) { out.putBundle("wallpaperPicker", pending) }
    fun restore(saved: Bundle?) {
        val stored = targets.pending()
        requestId = stored?.id
        pending = stored?.let { bundle(it, ComponentName(app, UnifiedWallpaperService::class.java)) }
    }
    fun cancelPending() {
        if (pending == null) return
        handler.removeCallbacks(settle)
        pending = null
        returnedAt = 0
        finish(false)
    }
    fun destroy() {
        destroyed = true
        handler.removeCallbacks(settle)
        val dialog = pickerDialog
        pickerDialog = null
        dialog?.dismiss()
        if (activity.isFinishing) cancelPending()
        if (dialog != null || requestFinished != null) notifyFinished(false)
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
