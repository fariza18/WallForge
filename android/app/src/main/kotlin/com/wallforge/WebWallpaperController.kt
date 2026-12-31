package com.wallforge

import android.app.Activity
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
    private val targets = WallpaperTargets(app)

    suspend fun handle(call: MethodCall): Any? {
        val id = call.argument<String>("id").orEmpty()
        if (id.isNotEmpty() && !VideoLibrary.validId(id)) throw UserFailure("工坊 ID 无效")
        return when (call.method) {
            "webWallpaperGet" -> {
                val active = targets.active()
                val match = active.firstOrNull { it.web?.id == id }
                    ?: active.firstOrNull { it.web != null } ?: active.firstOrNull()
                val config = match?.web?.takeIf { id.isEmpty() || it.id == id }
                    ?: store.get(id.ifEmpty { null }).copy(id = match?.web?.id)
                val library = WebLibrary(app)
                val project = if (id.isEmpty()) null else withContext(Dispatchers.IO) {
                    readWebWallpaperProjectOrNull(library, id)
                }
                mapOf("id" to config.id.orEmpty(), "fps" to config.fps, "scale" to config.scale,
                    "rotation" to config.rotation, "active" to (match != null),
                    "activeType" to match?.kind.orEmpty(),
                    "screens" to (match?.screens ?: 0),
                    "notificationAccessEnabled" to WebMediaBridge.enabled(app),
                    "gyroParallax" to config.gyroParallax, "gyroAvailable" to WebGyroParallax.available(app),
                    "gyroSensitivity" to config.gyroSensitivity,
                    "audioSpectrum" to config.audioSpectrum,
                    "audioSpectrumStatus" to WebAudioSpectrum.status(app, config.audioSpectrum),
                    "supportsParallax" to config.supportsParallax,
                    "supportsAudio" to webAudioSupported(project, config.supportsAudio),
                    "muted" to config.muted,
                    "tapEnabled" to config.tapEnabled,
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
                AppLog.write(Diagnostic(Event.WEB_SET))
                picker.open(WallpaperChoice(web = config))
            }
            "webWallpaperUpdate" -> {
                val target = id.ifEmpty { store.get().id.orEmpty() }
                val workKeys = listOf("frameMode", "zoom", "panX", "panY", "networkMode", "muted", "tapEnabled")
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
                        call.argument<Boolean>("muted"), call.argument<Boolean>("tapEnabled"))
                }
                targets.update { choice ->
                    val old = choice.web?.takeIf { it.id == target } ?: return@update choice
                    WallpaperChoice(web = old.copy(
                        fps = call.argument<Number>("fps")?.toInt() ?: old.fps,
                        scale = call.argument<Number>("scale")?.toDouble() ?: old.scale,
                        rotation = call.argument<Number>("rotation")?.toInt() ?: old.rotation,
                        frameMode = call.argument<String>("frameMode") ?: old.frameMode,
                        zoom = call.argument<Number>("zoom")?.toDouble() ?: old.zoom,
                        panX = call.argument<Number>("panX")?.toDouble() ?: old.panX,
                        panY = call.argument<Number>("panY")?.toDouble() ?: old.panY,
                    ))
                }
                null
            }
            "webWallpaperOpenNotificationAccess" -> { open(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)); null }
            else -> throw UserFailure("网页操作不可用")
        }
    }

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
