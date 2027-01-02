package com.wallforge

import android.app.WallpaperManager
import android.content.ComponentName
import android.content.Context
import android.os.Build
import org.json.JSONObject

internal const val HOME_SCREEN = WallpaperManager.FLAG_SYSTEM
internal const val LOCK_SCREEN = WallpaperManager.FLAG_LOCK
internal const val BOTH_SCREENS = HOME_SCREEN or LOCK_SCREEN

// Android returns a positive ID or a negative value for no wallpaper. A failed query is neither.
internal const val UNKNOWN_WALLPAPER_ID = 0
internal data class ScreenState(val home: Int, val lock: Int, val active: Int) {
    val idsKnown get() = home != UNKNOWN_WALLPAPER_ID && lock != UNKNOWN_WALLPAPER_ID
    val sharesActiveWallpaper get() = lock < 0 && (active and LOCK_SCREEN) != 0
}

internal fun migratedSharedWallpaper(sharedHomeId: Int, lockId: Int) =
    sharedHomeId > 0 && sharedHomeId == lockId

internal fun wallpaperDestination(
    before: ScreenState, after: ScreenState, requested: Int, directedConfirmation: Boolean = false,
): Int {
    if (requested in 1..BOTH_SCREENS) return requested
    if (!before.idsKnown || !after.idsKnown) return 0
    val homeChanged = after.home != before.home
    val lockChanged = after.lock != before.lock
    // When splitting a shared wallpaper Android can move the old home ID to lock.
    if (homeChanged && (!lockChanged || after.lock == before.home)) return HOME_SCREEN
    if (homeChanged && lockChanged && after.active == BOTH_SCREENS) return BOTH_SCREENS
    if (after.lock < 0 && lockChanged) return BOTH_SCREENS
    if (lockChanged && !homeChanged) return LOCK_SCREEN
    val added = after.active and before.active.inv()
    if (added != 0) return added
    if (after.active == BOTH_SCREENS && !homeChanged && !lockChanged) {
        // Some pickers reuse the ID for the same component. Only a shared target is unambiguous.
        return if (directedConfirmation && after.home > 0 && after.lock < 0) BOTH_SCREENS else 0
    }
    return after.active
}

internal fun Context.screenState(component: ComponentName = ComponentName(this, UnifiedWallpaperService::class.java)): ScreenState {
    val manager = WallpaperManager.getInstance(this)
    fun id(which: Int) = runCatching { manager.getWallpaperId(which) }.getOrDefault(UNKNOWN_WALLPAPER_ID)
    val home = id(HOME_SCREEN)
    val lock = id(LOCK_SCREEN)
    fun active(which: Int) = runCatching {
        if (Build.VERSION.SDK_INT >= 34) manager.getWallpaperInfo(which)?.component == component
        else which == HOME_SCREEN && manager.wallpaperInfo?.component == component
    }.getOrDefault(false)
    val onHome = active(HOME_SCREEN)
    val onLock = if (lock < 0) onHome else active(LOCK_SCREEN)
    return ScreenState(home, lock, (if (onHome) HOME_SCREEN else 0) or (if (onLock) LOCK_SCREEN else 0))
}

internal data class WallpaperChoice(
    val video: VideoWallpaperConfig? = null,
    val web: WebWallpaperConfig? = null,
    val screens: Int = 0,
) {
    val kind get() = if (web == null) WallpaperMode.VIDEO else WallpaperMode.WEB
    val id get() = web?.id ?: video?.id
    fun encode(preview: Boolean = false): String = JSONObject().apply {
        put("kind", kind)
        put("id", id)
        video?.let {
            put("path", it.path).put("scaling", it.scaling).put("muted", it.muted)
            put("cropX", it.cropX.toDouble()).put("cropY", it.cropY.toDouble()).put("rotation", it.rotation)
        }
        web?.let {
            if (preview) put("networkMode", it.networkMode).put("muted", it.muted)
            put("fps", it.fps).put("scale", it.scale).put("rotation", it.rotation)
            put("frameMode", it.frameMode).put("zoom", it.zoom).put("panX", it.panX).put("panY", it.panY)
        }
    }.toString()

    companion object {
        fun decode(text: String, webConfig: (String) -> WebWallpaperConfig): WallpaperChoice {
            val data = JSONObject(text)
            val id = data.optString("id").takeIf(VideoLibrary::validId)
            if (data.optString("kind") == WallpaperMode.WEB && id != null) {
                val current = webConfig(id)
                return WallpaperChoice(web = current.copy(
                    networkMode = data.optString("networkMode", current.networkMode),
                    muted = data.optBoolean("muted", current.muted),
                    id = id, fps = data.getInt("fps"), scale = data.getDouble("scale"),
                    rotation = data.getInt("rotation"), frameMode = data.getString("frameMode"),
                    zoom = data.getDouble("zoom"), panX = data.getDouble("panX"), panY = data.getDouble("panY"),
                ))
            }
            if (id == null) return WallpaperChoice(video = VideoWallpaperConfig())
            return WallpaperChoice(video = VideoWallpaperConfig(
                id, data.getString("path"), data.getString("scaling"), data.getBoolean("muted"),
                data.getDouble("cropX").toFloat(), data.getDouble("cropY").toFloat(), data.getInt("rotation"),
            ))
        }
    }
}

internal class WallpaperTargets(context: Context) {
    private val app = context.applicationContext
    private val prefs = app.getSharedPreferences("wallpaper_targets", Context.MODE_PRIVATE)
    private val web = WebWallpaperStore(app)
    private val video = VideoWallpaperStore(app)
    private val mode = WallpaperModeStore(app)

    private fun legacy() = if (mode.current() == WallpaperMode.WEB) WallpaperChoice(web = web.get())
        else WallpaperChoice(video = video.get())

    private fun read(key: String) = prefs.getString(key, null)?.let { WallpaperChoice.decode(it, web::get) }
    fun selected(which: Int, preview: Boolean = false, lockId: Int? = null): WallpaperChoice {
        if (preview) return read("preview") ?: legacy()
        if (which != LOCK_SCREEN) return read("home") ?: legacy()
        // A later home-only change outside this app can move a shared wallpaper to lock.
        val sharedId = prefs.getInt("sharedHomeId", -1)
        if (sharedId > 0) {
            val current = lockId ?: runCatching {
                WallpaperManager.getInstance(app).getWallpaperId(LOCK_SCREEN)
            }.getOrDefault(-1)
            if (migratedSharedWallpaper(sharedId, current)) return read("home") ?: legacy()
        }
        return read("lock") ?: legacy()
    }

    fun active(): List<WallpaperChoice> {
        val state = app.screenState()
        val flags = state.active
        val home = if (flags and HOME_SCREEN != 0) selected(HOME_SCREEN) else null
        val other = if (flags and LOCK_SCREEN == 0) null else
            if (state.lock < 0) home else selected(LOCK_SCREEN, lockId = state.lock)
        if (home != null && other != null && home.id != null && home.id == other.id && home.kind == other.kind &&
            home.video?.path == other.video?.path) return listOf(home.copy(screens = BOTH_SCREENS))
        return listOfNotNull(home?.copy(screens = HOME_SCREEN), other?.copy(screens = LOCK_SCREEN))
            .filter { it.id != null }
    }

    fun pending() = prefs.getString("pending", null)?.let { runCatching { WallpaperPending.decode(it) }.getOrNull() }
    fun completed(id: String) = prefs.getString("completed", null) == id

    fun begin(choice: WallpaperChoice, before: ScreenState): WallpaperPending = synchronized(lock) {
        val pending = WallpaperPending(java.util.UUID.randomUUID().toString(), before, System.currentTimeMillis())
        check(prefs.edit().putString("preview", choice.encode(preview = true)).putString("requestId", pending.id)
            .putString("pending", pending.encode()).remove("completed").remove("requested").commit())
        pending
    }

    fun updatePending(id: String, change: (WallpaperPending) -> WallpaperPending): WallpaperPending? = synchronized(lock) {
        val current = pending()?.takeIf { it.id == id } ?: return null
        val next = change(current)
        check(prefs.edit().putString("pending", next.encode()).commit())
        next
    }

    fun request(which: Int): String? {
        val request = pending()?.takeIf { it.fresh(System.currentTimeMillis()) } ?: return null
        return updatePending(request.id) { it.copy(requested = (it.requested or which) and BOTH_SCREENS) }?.id
    }

    fun finish(requestId: String?, which: Int, sharedHomeId: Int = -1): Boolean = synchronized(lock) {
        if (requestId == null || prefs.getString("requestId", null) != requestId) return false
        val choice = read("preview")
        val edit = prefs.edit().remove("preview").remove("requested").remove("requestId").remove("pending")
        if (which == 0 || choice == null) {
            edit.apply()
            return false
        }
        // Freeze the previous shared selection before changing the legacy defaults.
        val before = pending()?.before
        val home = if (which and HOME_SCREEN != 0) choice else selected(HOME_SCREEN)
        val screenLock = when {
            which and LOCK_SCREEN != 0 -> choice
            before?.sharesActiveWallpaper == true -> selected(HOME_SCREEN)
            else -> selected(LOCK_SCREEN, lockId = before?.lock)
        }
        edit.putString("home", home.encode()).putString("lock", screenLock.encode()).putString("completed", requestId)
            .putInt("sharedHomeId", sharedHomeId).apply()
        choice.video?.let(video::set)
        choice.web?.let {
            web.saveWork(requireNotNull(it.id), it.frameMode, it.zoom, it.panX, it.panY, it.networkMode, it.muted)
            web.update(it.id, it.fps, it.scale, it.rotation)
        }
        mode.set(choice.kind)
        true
    }

    fun recoverable(): List<WallpaperRecovery> = recoverable(app.screenState())

    private fun recoverable(state: ScreenState): List<WallpaperRecovery> {
        val home = read("home") ?: legacy().takeIf { !prefs.contains("lock") }
        return wallpaperRecoveryChoices(state, home, read("lock"), Build.VERSION.SDK_INT, ::exists)
    }

    fun recovery(which: Int): WallpaperRecovery? {
        val state = app.screenState()
        val missing = which and state.active.inv()
        if (missing == 0) return null
        return recoverable(state).firstOrNull { (it.screens and missing) == missing }
            ?: throw UserFailure("已保存的壁纸文件不可用")
    }

    private fun exists(choice: WallpaperChoice): Boolean = runCatching {
        val id = choice.id ?: return false
        val path = choice.video?.path
        if (choice.web != null) WebLibrary(app).contains(id)
        else if (path == null) false
        else app.contentResolver.openAssetFileDescriptor(VideoLibrary(app).wallpaperUri(id, path), "r")
            ?.use { true } ?: false
    }.getOrDefault(false)

    fun recoveryTitle(choice: WallpaperChoice): String {
        val id = requireNotNull(choice.id)
        val title = runCatching {
            if (choice.web != null) WebLibrary(app).project(id).optString("title")
            else VideoLibrary(app).orderedEntries().firstOrNull {
                it.row["id"] == id && it.row["path"] == choice.video?.path
            }?.row?.get("title") as? String
        }.getOrNull().orEmpty()
        return title.ifBlank { "工坊 $id" }
    }

    fun update(transform: (WallpaperChoice) -> WallpaperChoice) = synchronized(lock) {
        val edit = prefs.edit()
        var changed = false
        for (key in listOf("home", "lock")) {
            val previous = read(key) ?: continue
            val next = transform(previous)
            if (next != previous) {
                edit.putString(key, next.encode())
                changed = true
            }
        }
        if (changed) {
            edit.apply()
            mode.notifyChanged()
        }
    }

    private companion object {
        val lock = Any()
    }
}
