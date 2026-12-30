package com.wallforge

import android.app.WallpaperManager
import android.content.ComponentName
import android.content.Context
import java.util.concurrent.CopyOnWriteArraySet

internal object WallpaperMode {
    const val VIDEO = "video"
    const val WEB = "web"
}

internal data class VideoWallpaperConfigUpdate(
    val config: VideoWallpaperConfig,
    val updateRenderer: Boolean,
)

internal fun videoWallpaperConfigUpdate(
    mode: String,
    latest: VideoWallpaperConfig,
) = VideoWallpaperConfigUpdate(latest, mode == WallpaperMode.VIDEO)

internal class WallpaperModeStore(context: Context) {
    private val app = context.applicationContext
    private val preferences = app.getSharedPreferences("wallpaper_mode", Context.MODE_PRIVATE)

    fun current(): String = synchronized(lock) {
        preferences.getString("kind", null)?.takeIf { it in setOf(WallpaperMode.VIDEO, WallpaperMode.WEB) }
            ?: migrate().also { preferences.edit().putString("kind", it).apply() }
    }

    fun activeWallpaper(): Map<String, String>? {
        if (!isLiveWallpaperActive(app, ComponentName(app, UnifiedWallpaperService::class.java))) return null
        val type = current()
        if (type == WallpaperMode.WEB) {
            val id = WebWallpaperStore(app).get().id ?: return null
            return mapOf("type" to type, "id" to id)
        }
        val video = VideoWallpaperStore(app).get().takeIf { it.selected } ?: return null
        return mapOf("type" to type, "id" to video.id.orEmpty(), "path" to video.path.orEmpty())
    }

    fun set(kind: String) {
        if (kind !in setOf(WallpaperMode.VIDEO, WallpaperMode.WEB)) throw UserFailure("壁纸类型无效")
        synchronized(lock) { preferences.edit().putString("kind", kind).apply() }
        observers.forEach { listener -> runCatching { listener(kind) } }
    }

    fun observe(listener: (String) -> Unit): () -> Unit {
        observers.add(listener)
        return { observers.remove(listener) }
    }

    private fun migrate(): String {
        val oldService = runCatching {
            WallpaperManager.getInstance(app).wallpaperInfo?.serviceName.orEmpty()
        }.getOrDefault("")
        return migratedWallpaperMode(
            oldService,
            WebWallpaperStore(app).get().id != null,
            VideoWallpaperStore(app).get().selected,
        )
    }

    private companion object {
        val lock = Any()
        val observers = CopyOnWriteArraySet<(String) -> Unit>()
    }
}

internal fun migratedWallpaperMode(oldService: String, webSelected: Boolean, videoSelected: Boolean) =
    when {
        oldService.endsWith(".WebWallpaperService") -> WallpaperMode.WEB
        oldService.endsWith(".VideoWallpaperService") -> WallpaperMode.VIDEO
        webSelected && !videoSelected -> WallpaperMode.WEB
        else -> WallpaperMode.VIDEO
    }
