package com.wallforge

import android.content.Context
import android.content.SharedPreferences
import java.util.concurrent.CopyOnWriteArraySet

private fun normalizeWallpaperRotation(value: Int) = value.takeIf { it in setOf(0, 90, 180, 270) } ?: 0

internal data class VideoWallpaperConfig(
    val id: String? = null,
    val path: String? = null,
    val scaling: String = "crop",
    val muted: Boolean = true,
    val cropX: Float = 0.5f,
    val cropY: Float = 0.5f,
    val rotation: Int = 0,
) {
    val selected get() = !id.isNullOrBlank() && !path.isNullOrBlank()
}

internal interface VideoWallpaperStorage {
    fun load(): VideoWallpaperConfig
    fun save(config: VideoWallpaperConfig)
    fun clear()
}

private class SharedPreferencesVideoWallpaperStorage(context: Context) : VideoWallpaperStorage {
    private val preferences: SharedPreferences =
        context.getSharedPreferences("video_wallpaper", Context.MODE_PRIVATE)

    override fun load() = VideoWallpaperConfig(
        id = preferences.getString("id", null),
        path = preferences.getString("path", null),
        scaling = preferences.getString("scaling", null)?.takeIf { it in scalingModes } ?: "crop",
        muted = preferences.getBoolean("muted", true),
        cropX = preferences.getFloat("cropX", 0.5f).takeIf(Float::isFinite)?.coerceIn(0f, 1f) ?: 0.5f,
        cropY = preferences.getFloat("cropY", 0.5f).takeIf(Float::isFinite)?.coerceIn(0f, 1f) ?: 0.5f,
        rotation = normalizeWallpaperRotation(preferences.getInt("rotation", 0)),
    )

    override fun save(config: VideoWallpaperConfig) {
        preferences.edit()
            .putString("id", config.id)
            .putString("path", config.path)
            .putString("scaling", config.scaling)
            .putBoolean("muted", config.muted)
            .putFloat("cropX", config.cropX)
            .putFloat("cropY", config.cropY)
            .putInt("rotation", normalizeWallpaperRotation(config.rotation))
            .apply()
    }

    override fun clear() {
        preferences.edit().clear().apply()
    }

    private companion object {
        val scalingModes = setOf("crop", "fit")
    }
}

internal class VideoWallpaperStore(private val storage: VideoWallpaperStorage) {
    constructor(context: Context) : this(SharedPreferencesVideoWallpaperStorage(context.applicationContext))

    fun get(): VideoWallpaperConfig = synchronized(lock) { storage.load().normalized() }

    fun set(config: VideoWallpaperConfig) {
        val saved = synchronized(lock) { config.normalized().also(storage::save) }
        publish(saved)
    }

    fun update(
        scaling: String? = null,
        muted: Boolean? = null,
        cropX: Float? = null,
        cropY: Float? = null,
        rotation: Int? = null,
    ): VideoWallpaperConfig? {
        if (cropX != null && (!cropX.isFinite() || cropX !in 0f..1f) ||
            cropY != null && (!cropY.isFinite() || cropY !in 0f..1f)) {
            throw UserFailure("裁剪位置无效")
        }
        val updated = synchronized(lock) {
            val current = storage.load().normalized()
            if (!current.selected) return null
            current.copy(
                scaling = scaling ?: current.scaling,
                muted = muted ?: current.muted,
                cropX = cropX?.coerceIn(0f, 1f) ?: current.cropX,
                cropY = cropY?.coerceIn(0f, 1f) ?: current.cropY,
                rotation = rotation?.let(::normalizeWallpaperRotation) ?: current.rotation,
            ).also(storage::save)
        }
        publish(updated)
        return updated
    }

    fun replacePathIfMatches(id: String, oldPath: String, newPath: String): Boolean {
        val updated = synchronized(lock) {
            val current = storage.load().normalized()
            if (current.id != id || current.path != oldPath) return false
            current.copy(path = newPath).also(storage::save)
        }
        publish(updated)
        return true
    }

    fun clearIfMatches(id: String, path: String): Boolean {
        val cleared = synchronized(lock) {
            val current = storage.load().normalized()
            if (current.id != id || current.path != path) return false
            storage.clear()
            VideoWallpaperConfig()
        }
        publish(cleared)
        return true
    }

    fun observe(listener: (VideoWallpaperConfig) -> Unit): () -> Unit {
        observers.add(listener)
        return { observers.remove(listener) }
    }

    private fun publish(config: VideoWallpaperConfig) {
        observers.forEach { listener -> runCatching { listener(config) } }
    }

    private fun VideoWallpaperConfig.normalized() = copy(
        scaling = scaling.takeIf { it in scalingModes } ?: "crop",
        cropX = cropX.takeIf(Float::isFinite)?.coerceIn(0f, 1f) ?: 0.5f,
        cropY = cropY.takeIf(Float::isFinite)?.coerceIn(0f, 1f) ?: 0.5f,
        rotation = normalizeWallpaperRotation(rotation),
    )

    private companion object {
        val lock = Any()
        val observers = CopyOnWriteArraySet<(VideoWallpaperConfig) -> Unit>()
        val scalingModes = setOf("crop", "fit")
    }
}
