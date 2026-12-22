package com.wallforge

import android.app.Activity
import android.app.WallpaperManager
import android.content.ComponentName
import android.content.Context
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

internal class VideoWallpaperController(
    context: Context,
    private val activity: Activity,
    private val picker: LiveWallpaperPicker = LiveWallpaperPicker(activity, context),
) {
    private val app = context.applicationContext
    private val manager = WallpaperManager.getInstance(app)
    private val store = VideoWallpaperStore(app)
    private val modeStore = WallpaperModeStore(app)

    fun get(): Map<String, Any> {
        val config = store.get()
        val selected = config.takeIf { it.selected }
        return mapOf(
            "id" to selected?.id.orEmpty(),
            "path" to selected?.path.orEmpty(),
            "scaling" to config.scaling,
            "muted" to config.muted,
            "cropX" to config.cropX.toDouble(),
            "cropY" to config.cropY.toDouble(),
            "rotation" to config.rotation,
            "active" to isActive(),
            "activeType" to if (isActive()) modeStore.current() else "",
        )
    }

    suspend fun set(call: MethodCall): Boolean {
        val id = call.argument<String>("id").orEmpty()
        val path = call.argument<String>("path").orEmpty()
        if (!VideoLibrary.validId(id)) throw UserFailure("工坊 ID 无效")
        if (path.isBlank()) throw UserFailure("找不到本地视频文件")
        val validatedUri = withContext(Dispatchers.IO) { VideoLibrary(app).wallpaperUri(id, path) }
        val current = store.get()
        val sameVideo = current.id == id && current.path == path
        val scaling = call.argument<String>("scaling")?.also(::requireScaling)
            ?: if (sameVideo) current.scaling else "crop"
        val muted = call.argument<Boolean>("muted") ?: if (sameVideo) current.muted else true
        check(validatedUri.toString().isNotBlank())
        val cropX = call.argument<Number>("cropX")?.toFloat()?.also(::requireCrop)
            ?: if (sameVideo) current.cropX else 0.5f
        val cropY = call.argument<Number>("cropY")?.toFloat()?.also(::requireCrop)
            ?: if (sameVideo) current.cropY else 0.5f
        val rotation = call.argument<Number>("rotation")?.toInt()?.also(::requireRotation)
            ?: if (sameVideo) current.rotation else 0
        val previous = current
        val previousMode = modeStore.current()
        store.set(VideoWallpaperConfig(id, path, scaling, muted, cropX, cropY, rotation))
        modeStore.set(WallpaperMode.VIDEO)
        AppLog.write(Diagnostic(Event.WALLPAPER_SET))

        return suspendCancellableCoroutine { continuation ->
            val settled = AtomicBoolean(false)
            val rollback = {
                if (settled.compareAndSet(false, true)) {
                    store.set(previous)
                    modeStore.set(previousMode)
                }
            }
            continuation.invokeOnCancellation { rollback() }
            try {
                if (!picker.open(ComponentName(app, UnifiedWallpaperService::class.java)) { accepted ->
                        if (!accepted) rollback()
                        else settled.set(true)
                        if (continuation.isActive) continuation.resume(accepted)
                    }) {
                    rollback()
                    continuation.resume(false)
                }
            } catch (error: Throwable) {
                rollback()
                continuation.resumeWithException(error)
            }
        }
    }

    fun update(call: MethodCall) {
        val scaling = call.argument<String>("scaling")?.also(::requireScaling)
        val muted = call.argument<Boolean>("muted")
        val cropX = call.argument<Number>("cropX")?.toFloat()?.also(::requireCrop)
        val cropY = call.argument<Number>("cropY")?.toFloat()?.also(::requireCrop)
        val rotation = call.argument<Number>("rotation")?.toInt()?.also(::requireRotation)
        if (scaling == null && muted == null && cropX == null && cropY == null && rotation == null) {
            throw UserFailure("壁纸设置无效")
        }
        if (store.update(scaling, muted, cropX, cropY, rotation) == null) throw UserFailure("请先选择视频壁纸")
    }

    private fun requireScaling(value: String) {
        if (value !in setOf("crop", "fit")) throw UserFailure("壁纸缩放方式无效")
    }

    private fun requireCrop(value: Float) {
        if (!value.isFinite() || value !in 0f..1f) throw UserFailure("裁剪位置无效")
    }

    private fun requireRotation(value: Int) {
        if (value !in setOf(0, 90, 180, 270)) throw UserFailure("壁纸方向无效")
    }

    private fun isActive(): Boolean {
        val info = manager.wallpaperInfo ?: return false
        return info.packageName == app.packageName &&
            info.serviceName == UnifiedWallpaperService::class.java.name
    }

}
