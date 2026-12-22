package com.wallforge

import android.app.Activity
import android.app.WallpaperManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ActivityNotFoundException
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject

internal fun readWebWallpaperProjectOrNull(library: WebLibrary, id: String): JSONObject? =
    runCatching { library.project(id) }.getOrNull()

internal fun readWebWallpaperPropertiesOrEmpty(
    library: WebLibrary,
    id: String,
    values: Map<String, Any>,
): List<Map<String, Any>> = runCatching {
    WebProperties.descriptors(library.project(id), values)
}.getOrDefault(emptyList())

internal class WebWallpaperController(
    private val app: Context,
    private val activity: Activity,
    private val picker: LiveWallpaperPicker = LiveWallpaperPicker(activity, app),
) {
    private val store = WebWallpaperStore(app)
    private val modeStore = WallpaperModeStore(app)
    private fun active(): Boolean = WallpaperManager.getInstance(app).wallpaperInfo?.let {
        it.packageName == app.packageName && it.serviceName == UnifiedWallpaperService::class.java.name
    } == true

    suspend fun handle(call: MethodCall): Any? {
        val id = call.argument<String>("id").orEmpty()
        if (id.isNotEmpty() && !VideoLibrary.validId(id)) throw UserFailure("工坊 ID 无效")
        return when (call.method) {
            "webWallpaperGet" -> {
                val config = store.get(id.ifEmpty { null })
                val library = WebLibrary(app)
                val project = if (id.isEmpty()) null else withContext(Dispatchers.IO) {
                    readWebWallpaperProjectOrNull(library, id)
                }
                mapOf("id" to config.id.orEmpty(), "fps" to config.fps, "scale" to config.scale,
                    "rotation" to config.rotation, "active" to active(),
                    "activeType" to if (active()) modeStore.current() else "",
                    "notificationAccessEnabled" to WebMediaBridge.enabled(app),
                    "gyroParallax" to config.gyroParallax, "gyroAvailable" to WebGyroParallax.available(app),
                    "gyroSensitivity" to config.gyroSensitivity,
                    "audioSpectrum" to config.audioSpectrum,
                    "audioSpectrumStatus" to WebAudioSpectrum.status(app, config.audioSpectrum),
                    "supportsParallax" to config.supportsParallax,
                    "supportsAudio" to webAudioSupported(project, config.supportsAudio),
                    "muted" to config.muted,
                    "frameMode" to config.frameMode, "zoom" to config.zoom,
                    "panX" to config.panX, "panY" to config.panY, "networkMode" to config.networkMode)
            }
            "webWallpaperPropsGet" -> withContext(Dispatchers.IO) {
                readWebWallpaperPropertiesOrEmpty(WebLibrary(app), id, store.values(id))
            }
            "webWallpaperPropsSet" -> withContext(Dispatchers.IO) {
                val project = WebLibrary(app).project(id)
                val values = call.argument<Map<String, Any>>("values") ?: throw UserFailure("作品属性无效")
                store.setValues(id, WebProperties.validate(project, values))
                null
            }
            "webWallpaperSet" -> {
                withContext(Dispatchers.IO) { WebLibrary(app).entryFile(id) }
                val config = previewConfig(call, id)
                store.saveWork(id, config.frameMode, config.zoom, config.panX, config.panY, config.networkMode,
                    config.muted)
                store.update(id, call.argument<Number>("fps")?.toInt(), call.argument<Number>("scale")?.toDouble(),
                    call.argument<Number>("rotation")?.toInt())
                modeStore.set(WallpaperMode.WEB)
                AppLog.write(Diagnostic(Event.WEB_SET))
                openPicker()
                true
            }
            "webWallpaperUpdate" -> {
                val target = id.ifEmpty { store.get().id.orEmpty() }
                val workKeys = listOf("frameMode", "zoom", "panX", "panY", "networkMode", "muted")
                val hasWork = workKeys.any { call.hasArgument(it) }
                // Validate the entire request before changing either global or per-work preferences.
                val config = previewConfig(call, target.ifEmpty { "1" })
                if (hasWork && target.isEmpty()) throw UserFailure("请先选择网页壁纸")
                if (listOf("fps", "scale", "rotation", "gyroParallax", "audioSpectrum", "gyroSensitivity")
                        .any { call.hasArgument(it) }) {
                    store.update(
                        fps = call.argument<Number>("fps")?.toInt(),
                        scale = call.argument<Number>("scale")?.toDouble(),
                        rotation = call.argument<Number>("rotation")?.toInt(),
                        gyroParallax = call.argument<Boolean>("gyroParallax"),
                        audioSpectrum = call.argument<Boolean>("audioSpectrum"),
                        gyroSensitivity = call.argument<Number>("gyroSensitivity")?.toDouble(),
                    )
                }
                if (hasWork) {
                    store.saveWork(target, config.frameMode, config.zoom, config.panX, config.panY, config.networkMode,
                        call.argument<Boolean>("muted"))
                }
                null
            }
            "webWallpaperOpenNotificationAccess" -> { open(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)); null }
            else -> throw UserFailure("网页操作不可用")
        }
    }

    fun openPicker() = picker.open(
        ComponentName(app, UnifiedWallpaperService::class.java),
    )

    suspend fun previewIntent(call: MethodCall): Intent {
        val id = call.argument<String>("id").orEmpty()
        withContext(Dispatchers.IO) { WebLibrary(app).entryFile(id) }
        val config = previewConfig(call, id)
        AppLog.write(Diagnostic(Event.WEB_PREVIEW))
        return Intent(activity, WebWallpaperPreviewActivity::class.java).putExtra("id", id)
            .putExtra("fps", config.fps).putExtra("scale", config.scale)
            .putExtra("rotation", config.rotation)
            .putExtra("frameMode", config.frameMode).putExtra("zoom", config.zoom)
            .putExtra("panX", config.panX).putExtra("panY", config.panY).putExtra("networkMode", config.networkMode)
    }

    private fun previewConfig(call: MethodCall, id: String): WebWallpaperConfig {
        val defaults = store.get(id)
        val config = webPreviewConfig(id, call.argument<Number>("fps"), call.argument<Number>("scale"),
            call.argument<Number>("rotation"), defaults).copy(
            frameMode = call.argument<String>("frameMode") ?: defaults.frameMode,
            zoom = call.argument<Number>("zoom")?.toDouble() ?: defaults.zoom,
            panX = call.argument<Number>("panX")?.toDouble() ?: defaults.panX,
            panY = call.argument<Number>("panY")?.toDouble() ?: defaults.panY,
            networkMode = call.argument<String>("networkMode") ?: defaults.networkMode,
            muted = call.argument<Boolean>("muted") ?: defaults.muted,
        )
        validateWebFraming(config.frameMode, config.zoom, config.panX, config.panY, config.networkMode)
        return config
    }

    private fun open(intent: Intent) {
        try { activity.startActivity(intent) }
        catch (_: ActivityNotFoundException) { throw UserFailure("系统不支持此操作") }
    }
}

internal fun webPreviewConfig(
    id: String,
    fps: Number?,
    scale: Number?,
    rotation: Number? = null,
    defaults: WebWallpaperConfig,
): WebWallpaperConfig {
    val config = defaults.copy(id = id, fps = fps?.toInt() ?: defaults.fps,
        scale = scale?.toDouble() ?: defaults.scale, rotation = rotation?.toInt() ?: defaults.rotation)
    if (!VideoLibrary.validId(id) || config.fps !in setOf(30, 60) || config.scale !in setOf(1.0, .75, .5) ||
        config.rotation !in setOf(0, 90, 180, 270)) {
        throw UserFailure("网页性能设置无效")
    }
    return config
}

internal fun webPreviewConfig(
    id: String,
    fps: Number?,
    scale: Number?,
    defaults: WebWallpaperConfig,
): WebWallpaperConfig = webPreviewConfig(id, fps, scale, null, defaults)
