package com.wallforge

import android.app.Activity
import android.app.WallpaperManager
import android.content.Intent
import android.content.pm.ActivityInfo
import android.graphics.Color
import android.os.Bundle
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.View
import android.widget.FrameLayout
import android.widget.Toast

class WebWallpaperPreviewActivity : Activity() {
    private var renderer: WebWallpaperRenderer? = null
    private var controls: WebWallpaperPreviewControls? = null
    private var id = ""
    private var applied = false
    private var awaitingPicker = false
    private var applying = false
    private var resumed = false
    private var pendingSnapshot: WebWallpaperSnapshot? = null
    private var pendingMode: String? = null
    private lateinit var config: WebWallpaperConfig
    private val wallpaperPicker by lazy {
        LiveWallpaperPicker(this, applicationContext) { accepted ->
            if (awaitingPicker) {
                awaitingPicker = false
                applying = false
                if (accepted) {
                    applied = true
                    pendingSnapshot = null
                    pendingMode = null
                    finish()
                } else rollbackPending()
            }
        }
    }

    @Suppress("DEPRECATION")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        id = intent.getStringExtra("id").orEmpty()
        if (!WebLibrary(this).contains(id)) { finish(); return }
        config = try {
            val defaults = WebWallpaperStore(this).get(id)
            val source = savedInstanceState?.getBundle("draft") ?: intent.extras ?: Bundle()
            val base = webPreviewConfig(id, source.getInt("fps", defaults.fps),
                source.getDouble("scale", defaults.scale), source.getInt("rotation", defaults.rotation), defaults)
            base.copy(
                frameMode = source.getString("frameMode", defaults.frameMode) ?: defaults.frameMode,
                zoom = source.getDouble("zoom", defaults.zoom),
                panX = source.getDouble("panX", defaults.panX),
                panY = source.getDouble("panY", defaults.panY),
                networkMode = source.getString("networkMode", defaults.networkMode) ?: defaults.networkMode,
            ).also(::validateDraft)
        } catch (_: Exception) { finish(); return }
        awaitingPicker = savedInstanceState?.getBoolean("awaitingPicker") == true
        pendingSnapshot = savedInstanceState?.getSerializable("pendingSnapshot") as? WebWallpaperSnapshot
        pendingMode = savedInstanceState?.getString("pendingMode")
        applied = savedInstanceState?.getBoolean("applied") == true
        applying = awaitingPicker
        wallpaperPicker.restore(savedInstanceState)
        window.decorView.systemUiVisibility = View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY or View.SYSTEM_UI_FLAG_FULLSCREEN or
            View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or
            View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
        requestConfiguredOrientation()
        val layout = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }
        val surface = SurfaceView(this)
        renderer = WebWallpaperRenderer(this, id, config)
        surface.holder.addCallback(object : SurfaceHolder.Callback {
            override fun surfaceCreated(holder: SurfaceHolder) {}
            override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
                renderer?.attach(holder.surface, width, height)
                renderer?.setVisible(resumed)
            }
            override fun surfaceDestroyed(holder: SurfaceHolder) { renderer?.detach() }
        })
        layout.addView(surface, FrameLayout.LayoutParams(-1, -1))
        controls = WebWallpaperPreviewControls(this, layout, { config }, ::changeConfig,
            close = { finish() }, apply = ::applyWallpaper)
        surface.setOnTouchListener(WebWallpaperPreviewGestures(this, { config }, ::changeConfig,
            interacting = { renderer?.setInteraction(it) }, tapped = { controls?.tapCanvas() }))
        setContentView(layout)
    }

    private fun validateDraft(value: WebWallpaperConfig) {
        require(value.frameMode in setOf("adaptive", "wide16x9") && value.networkMode in setOf("off", "trusted", "all"))
        require(value.zoom.isFinite() && value.zoom in 1.0..2.5 &&
            value.panX.isFinite() && value.panX in 0.0..1.0 && value.panY.isFinite() && value.panY in 0.0..1.0)
    }

    private fun changeConfig(next: WebWallpaperConfig) {
        if (applying) return
        val orientationChanged = next.rotation != config.rotation
        config = next
        if (orientationChanged) requestConfiguredOrientation()
        renderer?.updatePreviewConfig(config)
        controls?.refresh()
    }

    override fun onSaveInstanceState(outState: Bundle) {
        if (this::config.isInitialized) outState.putBundle("draft", draftBundle())
        outState.putBoolean("awaitingPicker", awaitingPicker)
        outState.putSerializable("pendingSnapshot", pendingSnapshot)
        outState.putString("pendingMode", pendingMode)
        outState.putBoolean("applied", applied)
        wallpaperPicker.save(outState)
        super.onSaveInstanceState(outState)
    }

    private fun draftBundle() = Bundle().apply {
        putInt("fps", config.fps)
        putDouble("scale", config.scale)
        putInt("rotation", config.rotation)
        putString("frameMode", config.frameMode)
        putDouble("zoom", config.zoom)
        putDouble("panX", config.panX)
        putDouble("panY", config.panY)
        putString("networkMode", config.networkMode)
    }

    private fun applyWallpaper() {
        if (applying) return
        applying = true
        try {
            val store = WebWallpaperStore(this)
            pendingSnapshot = store.snapshot(id)
            pendingMode = WallpaperModeStore(this).current()
            store.saveWork(id, config.frameMode, config.zoom, config.panX, config.panY, config.networkMode,
                config.muted)
            store.update(id, config.fps, config.scale, config.rotation)
            WallpaperModeStore(this).set(WallpaperMode.WEB)
            AppLog.write(Diagnostic(Event.WEB_SET))
            awaitingPicker = true
            val started = WebWallpaperController(applicationContext, this, wallpaperPicker).openPicker()
            if (!started) { rollbackPending(); awaitingPicker = false; applying = false }
        } catch (_: Exception) {
            rollbackPending()
            awaitingPicker = false
            applying = false
            Toast.makeText(this, "应用壁纸失败，请重试", Toast.LENGTH_SHORT).show()
        }
    }

    override fun onResume() {
        super.onResume()
        wallpaperPicker.onHostResumed()
        resumed = true
        renderer?.setVisible(true)
    }

    override fun onPause() {
        resumed = false
        controls?.cancelGesture()
        wallpaperPicker.onHostPaused()
        renderer?.setInteraction(false)
        renderer?.setVisible(false)
        super.onPause()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        wallpaperPicker.onActivityResult(requestCode, resultCode)
    }

    override fun onDestroy() {
        if (awaitingPicker && !applied && isFinishing && !isChangingConfigurations) rollbackPending()
        wallpaperPicker.destroy()
        renderer?.destroy()
        renderer = null
        controls?.destroy()
        controls = null
        super.onDestroy()
    }

    override fun finish() {
        val result = Intent().putExtra("applied", applied)
        if (this::config.isInitialized) result.putExtras(draftBundle())
        setResult(if (applied) RESULT_OK else RESULT_CANCELED, result)
        super.finish()
    }

    private fun rollbackPending() {
        val snapshot = pendingSnapshot ?: return
        runCatching {
            WebWallpaperStore(this).restore(snapshot, id)
            pendingMode?.let { WallpaperModeStore(this).set(it) }
        }
        pendingSnapshot = null
        pendingMode = null
    }

    private fun requestConfiguredOrientation() {
        requestedOrientation = when (config.rotation) {
            90 -> ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
            180 -> ActivityInfo.SCREEN_ORIENTATION_REVERSE_PORTRAIT
            270 -> ActivityInfo.SCREEN_ORIENTATION_REVERSE_LANDSCAPE
            else -> ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        }
    }
}
