package com.wallforge

import android.media.MediaPlayer
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.service.wallpaper.WallpaperService
import android.view.Surface
import android.view.SurfaceHolder

class UnifiedWallpaperService : WallpaperService() {
    override fun onCreate() {
        super.onCreate()
        AppLog.initialize(applicationContext, recordStart = false)
    }

    override fun onCreateEngine(): Engine = VideoEngine()

    private inner class VideoEngine : Engine() {
        private val main = Handler(Looper.getMainLooper())
        private val store = VideoWallpaperStore(this@UnifiedWallpaperService)
        private val modeStore = WallpaperModeStore(this@UnifiedWallpaperService)
        private var webRenderer: WebWallpaperRenderer? = null
        private var removeObserver: (() -> Unit)? = null
        private var removeModeObserver: (() -> Unit)? = null
        private var surface: Surface? = null
        private var surfaceWidth = 0
        private var surfaceHeight = 0
        private var renderer: VideoWallpaperGlRenderer? = null
        private var config = store.get()
        private var player: MediaPlayer? = null
        private var playerPath: String? = null
        private var prepared = false
        private var visible = false
        private var destroyed = false
        private var failedConfig: VideoWallpaperConfig? = null
        private var rendererFailed = false
        private var mode = modeStore.current()

        override fun onCreate(surfaceHolder: SurfaceHolder) {
            super.onCreate(surfaceHolder)
            removeObserver = store.observe { latest -> main.post { applyConfig(latest) } }
            removeModeObserver = modeStore.observe { latest -> main.post { switchMode(latest) } }
            setTouchEventsEnabled(false)
        }

        override fun onSurfaceChanged(
            surfaceHolder: SurfaceHolder,
            format: Int,
            width: Int,
            height: Int,
        ) {
            super.onSurfaceChanged(surfaceHolder, format, width, height)
            surface = surfaceHolder.surface.takeIf { it.isValid }
            surfaceWidth = width
            surfaceHeight = height
            PrivacyLog.surface(this@UnifiedWallpaperService, mode, "changed", width, height)
            if (mode == WallpaperMode.WEB) {
                releaseVideoSession()
                val output = surface ?: return
                webSession().attach(output, width, height)
                webRenderer?.setVisible(visible)
                return
            }
            releaseWebSession()
            rendererFailed = false
            val output = surface ?: return
            val active = renderer
            if (active == null) {
                createRenderer(output, width, height)
            } else {
                active.resizeOutput(output, width, height)
                startPlayerIfReady()
            }
        }

        override fun onVisibilityChanged(visible: Boolean) {
            this.visible = visible
            PrivacyLog.visible(this@UnifiedWallpaperService, mode, visible)
            if (mode == WallpaperMode.WEB) {
                if (visible && webRenderer == null && surface?.isValid == true) {
                    webSession().attach(requireNotNull(surface), surfaceWidth, surfaceHeight)
                }
                webRenderer?.setVisible(visible)
                return
            }
            updatePlayback()
            if (visible && player == null) startPlayerIfReady()
        }

        override fun onSurfaceDestroyed(surfaceHolder: SurfaceHolder) {
            PrivacyLog.surface(this@UnifiedWallpaperService, mode, "destroyed")
            surface = null
            releaseVideoSession()
            releaseWebSession()
            super.onSurfaceDestroyed(surfaceHolder)
        }

        override fun onDestroy() {
            destroyed = true
            removeObserver?.invoke()
            removeObserver = null
            removeModeObserver?.invoke()
            removeModeObserver = null
            main.removeCallbacksAndMessages(null)
            releaseVideoSession()
            releaseWebSession()
            surface = null
            super.onDestroy()
        }

        private fun applyConfig(latest: VideoWallpaperConfig) {
            if (destroyed) return
            val update = videoWallpaperConfigUpdate(mode, latest)
            val unchanged = latest == config
            val pathChanged = latest.path != config.path
            config = update.config
            failedConfig = null
            rendererFailed = false
            if (!update.updateRenderer) return
            if (unchanged) {
                if (visible && player == null) startPlayerIfReady()
                return
            }
            renderer?.setScaling(latest.scaling)
            renderer?.setCrop(latest.cropX, latest.cropY)
            renderer?.setRotation(latest.rotation)
            if (pathChanged) {
                releasePlayer()
                drawFallback()
            }
            if (player != null) {
                applyPlayerSettings()
                updatePlayback()
            }
            if (visible && player == null) startPlayerIfReady()
        }

        private fun createRenderer(output: Surface, width: Int, height: Int) {
            lateinit var created: VideoWallpaperGlRenderer
            created = VideoWallpaperGlRenderer(
                output = output,
                width = width,
                height = height,
                initialScaling = config.scaling,
                initialRotation = config.rotation,
                main = main,
                onReady = {
                    if (destroyed || renderer !== created) {
                        created.close()
                    } else {
                        startPlayerIfReady()
                    }
                },
                onFailure = { error ->
                    if (renderer === created) {
                        if (surface?.isValid == true) {
                            AppLog.write(Diagnostic(Event.WALLPAPER_FAILED, Fault.of(error)))
                        }
                        rendererFailed = true
                        releasePlayer()
                        created.close()
                        renderer = null
                    }
                },
            )
            renderer = created
            created.setCrop(config.cropX, config.cropY)
        }

        private fun startPlayerIfReady() {
            if (destroyed || surface?.isValid != true) {
                releasePlayer()
                drawFallback()
                return
            }
            if (!config.selected) {
                releasePlayer()
                drawFallback()
                return
            }
            PrivacyLog.video(
                this@UnifiedWallpaperService,
                config.id.orEmpty(),
                config.scaling,
                config.cropX,
                config.cropY,
            )
            if (failedConfig == config) {
                drawFallback()
                return
            }
            if (renderer == null) {
                if (!rendererFailed) {
                    createRenderer(requireNotNull(surface), surfaceWidth, surfaceHeight)
                }
                return
            }
            val output = renderer?.inputSurface ?: return
            if (player != null && playerPath == config.path) {
                applyPlayerSettings()
                updatePlayback()
                return
            }
            releasePlayer()
            val target = config.path ?: return
            try {
                val created = MediaPlayer()
                player = created
                playerPath = target
                created.isLooping = true
                created.setSurface(output)
                created.setVolume(if (config.muted) 0f else 1f, if (config.muted) 0f else 1f)
                created.setOnVideoSizeChangedListener { current, width, height ->
                    if (current === player) renderer?.setVideoSize(width, height)
                }
                created.setOnPreparedListener { ready ->
                    if (ready === player && !destroyed) {
                        prepared = true
                        renderer?.enableVideoFrames()
                        renderer?.setVideoSize(ready.videoWidth, ready.videoHeight)
                        applyPlayerSettings()
                        updatePlayback()
                    }
                }
                created.setOnErrorListener { failed, _, _ ->
                    if (failed === player) {
                        failedConfig = config
                        AppLog.write(Diagnostic(Event.WALLPAPER_FAILED, Fault.UNSUPPORTED))
                        releasePlayer()
                        drawFallback()
                    }
                    true
                }
                created.setDataSource(this@UnifiedWallpaperService, sourceUri(target))
                created.prepareAsync()
            } catch (error: Exception) {
                failedConfig = config
                AppLog.write(Diagnostic(Event.WALLPAPER_FAILED, Fault.of(error)))
                releasePlayer()
                drawFallback()
            }
        }

        private fun applyPlayerSettings() {
            val active = player ?: return
            if (!prepared) return
            runCatching {
                active.setVolume(if (config.muted) 0f else 1f, if (config.muted) 0f else 1f)
            }.onFailure {
                AppLog.write(Diagnostic(Event.WALLPAPER_FAILED, Fault.of(it)))
                failedConfig = config
                releasePlayer()
                drawFallback()
            }
        }

        private fun updatePlayback() {
            val active = player ?: return
            if (!prepared) return
            runCatching {
                val canDisplay = surface?.isValid == true && renderer?.inputSurface?.isValid == true
                if (visible && canDisplay && !active.isPlaying) active.start()
                else if ((!visible || !canDisplay) && active.isPlaying) active.pause()
            }.onFailure {
                AppLog.write(Diagnostic(Event.WALLPAPER_FAILED, Fault.of(it)))
                failedConfig = config
                releasePlayer()
                drawFallback()
            }
        }

        private fun releasePlayer() {
            val old = player
            player = null
            playerPath = null
            prepared = false
            if (old != null) {
                runCatching { old.setOnPreparedListener(null) }
                runCatching { old.setOnErrorListener(null) }
                runCatching { old.setOnVideoSizeChangedListener(null) }
                runCatching { old.reset() }
                runCatching { old.release() }
            }
        }

        private fun drawFallback() {
            renderer?.drawFallback()
        }

        private fun switchMode(latest: String) {
            if (destroyed || latest == mode) return
            PrivacyLog.mode(this@UnifiedWallpaperService, mode, latest)
            mode = latest
            if (mode == WallpaperMode.VIDEO) {
                config = store.get()
                failedConfig = null
                rendererFailed = false
            }
            releaseVideoSession()
            releaseWebSession()
            if (surface?.isValid != true || !visible) return
            if (mode == WallpaperMode.WEB) {
                webSession().attach(requireNotNull(surface), surfaceWidth, surfaceHeight)
                webRenderer?.setVisible(true)
            } else {
                startPlayerIfReady()
            }
        }

        private fun webSession(): WebWallpaperRenderer =
            webRenderer ?: WebWallpaperRenderer(this@UnifiedWallpaperService).also {
                webRenderer = it
            }

        private fun releaseWebSession() {
            webRenderer?.destroy()
            webRenderer = null
        }

        private fun releaseVideoSession() {
            releasePlayer()
            renderer?.close()
            renderer = null
            rendererFailed = false
        }

        private fun sourceUri(path: String) = when {
            path.startsWith("content://") || path.startsWith("file://") -> Uri.parse(path)
            else -> Uri.fromFile(java.io.File(path))
        }

    }
}
