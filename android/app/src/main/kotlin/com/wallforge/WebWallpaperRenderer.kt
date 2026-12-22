package com.wallforge

import android.app.Presentation
import android.content.Context
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.Surface
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import kotlin.math.roundToInt

internal class WebWallpaperRenderer(
    private val context: Context,
    private val previewId: String? = null,
    private var previewConfig: WebWallpaperConfig? = null,
) {
    private val handler = Handler(Looper.getMainLooper())
    private val store = WebWallpaperStore(context)
    private var display: VirtualDisplay? = null
    private var presentation: Presentation? = null
    private var runtime: WebWallpaperRuntime? = null
    private var contentLayout: WallpaperContentLayout? = null
    private var surface: Surface? = null
    private var width = 0
    private var height = 0
    private var visible = false
    private var destroyed = false
    private var renderFailures = 0
    private var previous: Triple<String, Double, String>? = null
    private var checkedId: String? = null
    private var checkedAvailable = false
    private var interacting = false
    private val removeStore = store.observe { changedId ->
        handler.post {
            if (destroyed) return@post
            val currentId = previewId ?: store.get().id
            if (changedId == null || changedId == currentId || changedId == previous?.first) {
                checkedId = null
                render()
            }
        }
    }

    fun attach(surface: Surface, width: Int, height: Int) {
        check(Looper.myLooper() == Looper.getMainLooper())
        releaseDisplay()
        this.surface = surface
        this.width = width
        this.height = height
        checkedId = null
        render()
    }

    fun setVisible(value: Boolean) {
        visible = value
        if (value && runtime == null && surface?.isValid == true) render()
        else runtime?.setVisible(value)
    }

    fun updatePreviewConfig(config: WebWallpaperConfig) {
        if (previewId == null) return
        previewConfig = config
        handler.post {
            if (!destroyed) {
                render()
            }
        }
    }

    fun setInteraction(active: Boolean) {
        interacting = active
        runtime?.setInteraction(active)
    }

    private fun render() {
        val surface = surface?.takeIf { it.isValid } ?: return
        if (width <= 0 || height <= 0) return
        val config = previewConfig ?: store.get()
        val id = previewId ?: config.id
        if (id == null) {
            releaseDisplay()
            return
        }
        if (checkedId != id || !checkedAvailable) {
            checkedId = id
            checkedAvailable = WebLibrary(context).contains(id)
        }
        if (!checkedAvailable) {
            releaseDisplay()
            return
        }
        if (Build.VERSION.SDK_INT >= 30) {
            runCatching { surface.setFrameRate(config.fps.toFloat(), Surface.FRAME_RATE_COMPATIBILITY_DEFAULT) }
        }
        val geometry = webWallpaperGeometry(width, height, config, previewId != null)
        if (previous == Triple(id, config.scale, config.networkMode) && runtime != null) {
            contentLayout?.update(geometry)
            runtime?.updatePreviewConfig(config)
            runtime?.setDisplayRotation(if (previewId == null) config.rotation else 0)
            return
        }
        releaseDisplay()
        try {
            val density = context.resources.displayMetrics.densityDpi
            val spec = geometry.layout
            val virtualWidth = spec.virtualWidth
            val virtualHeight = spec.virtualHeight
            val densityDpi = (density * config.scale).roundToInt().coerceAtLeast(1)
            PrivacyLog.webDisplay(
                context,
                previewId != null,
                width,
                height,
                virtualWidth,
                virtualHeight,
                densityDpi,
                config.scale,
            )
            display = context.getSystemService(DisplayManager::class.java).createVirtualDisplay(
                "WallForge Web", virtualWidth, virtualHeight, densityDpi, surface,
                DisplayManager.VIRTUAL_DISPLAY_FLAG_OWN_CONTENT_ONLY or DisplayManager.VIRTUAL_DISPLAY_FLAG_PRESENTATION,
            ) ?: throw UserFailure("设备无法创建网页壁纸画面")
            presentation = Presentation(context, display!!.display).also { window ->
                window.window?.addFlags(WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED or
                    WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE)
                lateinit var created: WebWallpaperRuntime
                created = WebWallpaperRuntime(
                    window.context,
                    id,
                    previewConfig = previewConfig,
                    onPageLoaded = { renderFailures = 0 },
                    onRenderProcessGone = {
                        handler.post {
                            if (!destroyed && runtime === created) {
                                releaseDisplay()
                                if (renderFailures++ == 0) {
                                    handler.postDelayed({ if (!destroyed && runtime == null) render() }, 500)
                                }
                            }
                        }
                    },
                )
                runtime = created
                created.setDisplayRotation(if (previewId == null) config.rotation else 0)
                created.setInteraction(interacting)
                val container = WallpaperContentLayout(window.context, created.view, geometry)
                contentLayout = container
                container.setBackgroundColor(android.graphics.Color.BLACK)
                window.setContentView(container)
                window.show()
            }
            previous = Triple(id, config.scale, config.networkMode)
            runtime?.setVisible(visible)
        } catch (_: Exception) {
            AppLog.write(Diagnostic(Event.WEB_FAILED, Fault.PLATFORM))
            releaseDisplay()
        }
    }

    private fun releaseDisplay() {
        presentation?.dismiss()
        presentation = null
        runtime?.destroy()
        runtime = null
        contentLayout = null
        display?.release()
        display = null
        previous = null
        clearOutput()
    }

    fun detach() { releaseDisplay(); surface = null }
    fun destroy() {
        destroyed = true
        removeStore()
        detach()
    }

    private fun clearOutput() {
        val output = surface?.takeIf { it.isValid } ?: return
        val canvas = runCatching { output.lockCanvas(null) }.getOrNull() ?: return
        try {
            canvas.drawColor(android.graphics.Color.rgb(16, 18, 22))
        } finally {
            runCatching { output.unlockCanvasAndPost(canvas) }
        }
    }
}

internal fun wallpaperContentPixelSize(layout: WebWallpaperLayoutSpec): Pair<Int, Int> =
    layout.contentWidth.coerceAtLeast(1) to layout.contentHeight.coerceAtLeast(1)

private class WallpaperContentLayout(
    context: android.content.Context,
    content: View,
    private var geometry: WebWallpaperGeometry,
) : ViewGroup(context) {
    init {
        val (width, height) = wallpaperContentPixelSize(geometry.layout)
        // Explicit pixel LayoutParams prevent WebView WRAP_CONTENT from collapsing CSS viewport height to 0.
        addView(content, LayoutParams(width, height))
        applyTransform()
    }

    fun update(next: WebWallpaperGeometry) {
        val changedLayout = geometry.layout != next.layout
        geometry = next
        if (changedLayout) {
            val (width, height) = wallpaperContentPixelSize(next.layout)
            getChildAt(0).layoutParams = LayoutParams(width, height)
        }
        applyTransform()
        if (changedLayout) requestLayout()
    }

    private fun applyTransform() {
        getChildAt(0).apply {
            pivotX = geometry.layout.contentWidth / 2f
            pivotY = geometry.layout.contentHeight / 2f
            rotation = geometry.layout.viewRotation
            scaleX = geometry.contentScale.toFloat()
            scaleY = geometry.contentScale.toFloat()
            translationX = geometry.translationX.toFloat()
            translationY = geometry.translationY.toFloat()
        }
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val width = MeasureSpec.getSize(widthMeasureSpec)
        val height = MeasureSpec.getSize(heightMeasureSpec)
        getChildAt(0).measure(
            MeasureSpec.makeMeasureSpec(geometry.layout.contentWidth, MeasureSpec.EXACTLY),
            MeasureSpec.makeMeasureSpec(geometry.layout.contentHeight, MeasureSpec.EXACTLY),
        )
        setMeasuredDimension(width, height)
    }

    override fun onLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) {
        val child = getChildAt(0)
        val childLeft = (right - left - child.measuredWidth) / 2
        val childTop = (bottom - top - child.measuredHeight) / 2
        child.layout(childLeft, childTop, childLeft + child.measuredWidth, childTop + child.measuredHeight)
    }
}
