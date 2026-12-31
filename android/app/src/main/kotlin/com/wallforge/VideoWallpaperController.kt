package com.wallforge

import android.app.Activity
import android.content.Context
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

internal class VideoWallpaperController(
    context: Context,
    private val activity: Activity,
    private val picker: LiveWallpaperPicker = LiveWallpaperPicker(activity, context),
) {
    private val app = context.applicationContext
    private val store = VideoWallpaperStore(app)
    private val targets = WallpaperTargets(app)

    fun get(call: MethodCall): Map<String, Any> {
        val active = targets.active()
        val path = call.argument<String>("path")
        val match = active.firstOrNull { it.video?.path == path && it.video != null }
            ?: active.firstOrNull { it.video != null } ?: active.firstOrNull()
        val config = match?.video ?: store.get()
        val selected = config.takeIf { it.selected }
        return mapOf(
            "id" to selected?.id.orEmpty(),
            "path" to selected?.path.orEmpty(),
            "scaling" to config.scaling,
            "muted" to config.muted,
            "cropX" to config.cropX.toDouble(),
            "cropY" to config.cropY.toDouble(),
            "rotation" to config.rotation,
            "active" to (match != null),
            "activeType" to match?.kind.orEmpty(),
            "screens" to (match?.screens ?: 0),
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
        val choice = WallpaperChoice(video = VideoWallpaperConfig(id, path, scaling, muted, cropX, cropY, rotation))
        AppLog.write(Diagnostic(Event.WALLPAPER_SET))

        return suspendCancellableCoroutine { continuation ->
            try {
                if (!picker.open(choice) { accepted ->
                        if (continuation.isActive) continuation.resume(accepted)
                    }) {
                    continuation.resume(false)
                }
            } catch (error: Throwable) {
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
        val path = call.argument<String>("path") ?: store.get().path ?: throw UserFailure("请先选择视频壁纸")
        if (store.get().path == path) store.update(scaling, muted, cropX, cropY, rotation)
        targets.update { choice ->
            val old = choice.video?.takeIf { it.path == path } ?: return@update choice
            WallpaperChoice(video = old.copy(scaling = scaling ?: old.scaling, muted = muted ?: old.muted,
                cropX = cropX ?: old.cropX, cropY = cropY ?: old.cropY, rotation = rotation ?: old.rotation))
        }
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

}
