package com.wallforge

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Color
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.webkit.PermissionRequest
import android.webkit.ServiceWorkerClient
import android.webkit.ServiceWorkerController
import android.webkit.WebChromeClient
import android.webkit.JsPromptResult
import android.webkit.JsResult
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.CopyOnWriteArraySet
import org.json.JSONObject

@SuppressLint("SetJavaScriptEnabled")
internal class WebWallpaperRuntime(
    context: Context,
    private val id: String,
    private var previewConfig: WebWallpaperConfig? = null,
    private val onPageLoaded: () -> Unit = {},
    private val onRenderProcessGone: () -> Unit = {},
) {
    val view = WebView(context)
    private val store = WebWallpaperStore(context)
    private val library = WebLibrary(context)
    private val project = runCatching { library.project(id) }.getOrElse { JSONObject() }
    private val entry = library.entryFile(id)
    private val folder = library.workFolder(id)
    private val assets = WebWallpaperAssets(folder, id, entry.relativeTo(folder).invariantSeparatorsPath)
    private val networkPolicy = WebNetworkPolicy((previewConfig ?: store.get(id)).networkMode)
    private val network = WebNetworkClient(networkPolicy, allowFakeIp = {
        val connectivity = context.getSystemService(ConnectivityManager::class.java)
        runCatching {
            connectivity.getNetworkCapabilities(connectivity.activeNetwork)
                ?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true
        }.getOrDefault(false)
    })
    private var paused = true
    private var pageLoaded = false
    private var destroyed = false
    private var removeMedia: (() -> Unit)? = null
    private val removeStore: () -> Unit
    private val consoleErrors = AtomicInteger()
    private var interacting = false
    private val pendingInputs = mutableMapOf<String, String>()
    private var inputsInFlight = false
    private var inputGeneration = 0
    private val gyro = WebGyroParallax(context) { x, y -> queueInput("parallax", "$x,$y") }
    private val spectrum = WebAudioSpectrum(context) { bins -> queueInput("audio", bins.joinToString(",", "[", "]")) }
    private val title = runCatching {
        WebPaths.resolve(folder, ".wallforge-title").takeIf { it.isFile }?.readText().orEmpty()
    }.getOrDefault("")
    private val diagnostics = WebDiagnostics(view) { currentConfig().fps }
    init {
        PrivacyLog.webSession(view.context, id, title, assets.entryPath)
        view.setBackgroundColor(Color.BLACK)
        view.isFocusable = false
        view.isClickable = false
        view.setOnTouchListener { _, _ -> true }
        android.webkit.CookieManager.getInstance().apply {
            // Cookies use the whole virtual host, so disabling them prevents cross-work state.
            setAcceptCookie(false)
            setAcceptThirdPartyCookies(view, false)
        }
        view.settings.apply {
            javaScriptEnabled = true
            allowFileAccess = false
            allowContentAccess = false
            @Suppress("DEPRECATION")
            allowFileAccessFromFileURLs = false
            @Suppress("DEPRECATION")
            allowUniversalAccessFromFileURLs = false
            domStorageEnabled = false
            @Suppress("DEPRECATION")
            databaseEnabled = false
            setSupportMultipleWindows(false)
            javaScriptCanOpenWindowsAutomatically = false
            mediaPlaybackRequiresUserGesture = false
            mixedContentMode = android.webkit.WebSettings.MIXED_CONTENT_NEVER_ALLOW
            cacheMode = android.webkit.WebSettings.LOAD_NO_CACHE
            setGeolocationEnabled(false)
        }
        ServiceWorkerController.getInstance().apply {
            serviceWorkerWebSettings.allowFileAccess = false
            serviceWorkerWebSettings.allowContentAccess = false
            serviceWorkerWebSettings.blockNetworkLoads = true
            setServiceWorkerClient(object : ServiceWorkerClient() {
                override fun shouldInterceptRequest(request: WebResourceRequest) = response(WebWallpaperAssets.denied())
            })
        }
        view.webChromeClient = object : WebChromeClient() {
            override fun onConsoleMessage(message: android.webkit.ConsoleMessage): Boolean {
                if (message.messageLevel() == android.webkit.ConsoleMessage.MessageLevel.ERROR) {
                    consoleErrors.incrementAndGet()
                    AppLog.write(Diagnostic(Event.WEB_FAILED, Fault.FORMAT, count = 1))
                    if (BuildConfig.PRIVATE_DIAGNOSTICS) {
                        val safeError = PrivacyLog.summarizeWebConsole(
                            message.message(), message.sourceId(), id, assets.entryUrl, message.lineNumber(),
                        )
                        PrivacyLog.webConsole(view.context, id, title, safeError)
                    }
                }
                return true
            }
            override fun onPermissionRequest(request: PermissionRequest) { request.deny() }
            override fun onJsAlert(view: WebView, url: String, message: String, result: JsResult): Boolean {
                result.cancel()
                return true
            }
            override fun onJsConfirm(view: WebView, url: String, message: String, result: JsResult): Boolean {
                result.cancel()
                return true
            }
            override fun onJsPrompt(
                view: WebView, url: String, message: String, defaultValue: String, result: JsPromptResult,
            ): Boolean {
                result.cancel()
                return true
            }
            @Suppress("DEPRECATION")
            override fun onJsBeforeUnload(view: WebView, url: String, message: String, result: JsResult): Boolean {
                result.cancel()
                return true
            }
            override fun onGeolocationPermissionsShowPrompt(origin: String, callback: android.webkit.GeolocationPermissions.Callback) {
                callback.invoke(origin, false, false)
            }
        }
        view.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                val denied = !assets.accepts(request.url.toString())
                if (denied) PrivacyLog.webNavigation(view.context, id, title)
                return denied
            }
            @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
            override fun shouldOverrideUrlLoading(view: WebView, url: String): Boolean {
                val denied = !assets.accepts(url)
                if (denied) PrivacyLog.webNavigation(view.context, id, title)
                return denied
            }
            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse {
                val url = request.url.toString()
                if (!assets.accepts(url) && request.isForMainFrame) {
                    return response(WebWallpaperAssets.denied("external-navigation"))
                }
                if (!assets.accepts(url)) {
                    val resource = network.open(url, request.method, request.requestHeaders)
                    if (resource.failureReason.isNotEmpty()) {
                        PrivacyLog.webResource(view.context, id, title, assets.resourceKind(url), request.method,
                            resource.failureReason)
                    }
                    return WebResourceResponse(resource.mime, resource.encoding, resource.status,
                        resource.reason, resource.headers, resource.stream)
                }
                val range = request.requestHeaders.entries.firstOrNull { it.key.equals("Range", true) }?.value
                val asset = when (request.method.uppercase()) {
                    "GET", "HEAD" -> assets.open(url, range, head = request.method.equals("HEAD", true),
                        document = request.isForMainFrame)
                    else -> WebWallpaperAssets.denied("method-not-GET", 405)
                }
                if (asset.status !in setOf(200, 206)) {
                    PrivacyLog.webResource(
                        view.context, id, title, assets.resourceKind(request.url.toString()), request.method,
                        asset.failureReason,
                    )
                }
                return response(asset)
            }
            override fun onPageFinished(view: WebView, url: String) {
                if (!destroyed) {
                    pageLoaded = true
                    onPageLoaded()
                    PrivacyLog.webPageFinished(view.context, id, title, assets.entryPath)
                    diagnostics.onPageFinished()
                    apply()
                    syncMedia()
                    if (!paused) WebMediaBridge.publishCurrent(view.context)
                }
            }
            override fun onRenderProcessGone(view: WebView, detail: android.webkit.RenderProcessGoneDetail): Boolean {
                AppLog.write(Diagnostic(Event.WEB_FAILED, Fault.PLATFORM))
                PrivacyLog.webRenderGone(view.context, id, title, detail.didCrash())
                destroy()
                onRenderProcessGone()
                return true
            }
        }
        instances.add(this)
        removeStore = store.observe { changedId ->
            if (changedId == null || changedId == id) view.post { if (!destroyed) apply() }
        }
        view.loadUrl(assets.entryUrl)
    }

    private fun response(asset: WebAsset) = WebResourceResponse(
        asset.mime, if (asset.mime.startsWith("text/") || asset.mime in setOf("application/javascript", "application/json"))
            asset.encoding else null,
        asset.status, asset.reasonPhrase, WebWallpaperAssets.headers +
            ("Content-Security-Policy" to networkPolicy.contentSecurityPolicy()) + asset.headers, asset.stream,
    )

    private fun evaluate(script: String) {
        if (!destroyed) view.evaluateJavascript(script, null)
    }

    private fun apply() {
        if (!pageLoaded) return
        val config = currentConfig()
        val properties = runCatching { WebProperties.applied(project, store.values(id)) }.getOrElse { JSONObject() }
        val state = JSONObject().put("fps", config.fps).put("muted", config.muted).put("language", "zh-chs")
            .put("paused", paused).put("properties", properties)
        evaluate("window.__wallforge?.apply($state);")
        syncInputs()
    }

    private fun currentConfig(): WebWallpaperConfig {
        val current = store.get(id)
        return previewConfig?.copy(
            gyroParallax = current.gyroParallax,
            audioSpectrum = current.audioSpectrum,
            gyroSensitivity = current.gyroSensitivity,
            muted = current.muted,
        ) ?: current
    }

    private fun syncInputs() {
        val config = currentConfig()
        val capabilities = webWallpaperRuntimeCapabilities(config, project)
        val active = pageLoaded && !paused && !destroyed
        gyro.setSensitivity(config.gyroSensitivity)
        gyro.setEnabled(active && config.gyroParallax && capabilities.parallax != false && !interacting)
        spectrum.setEnabled(active && config.audioSpectrum && capabilities.audio != false)
        if (!active || !config.audioSpectrum || capabilities.audio == false) {
            evaluate("window.__wallforge?.audio([]);")
        }
    }

    private fun queueInput(kind: String, arguments: String) {
        if (destroyed || paused || !pageLoaded) return
        pendingInputs[kind] = "window.__wallforge?.$kind($arguments);"
        sendInputs()
    }

    private fun sendInputs() {
        if (destroyed || paused || inputsInFlight || pendingInputs.isEmpty()) return
        val script = pendingInputs.values.joinToString("")
        pendingInputs.clear()
        inputsInFlight = true
        val generation = inputGeneration
        view.evaluateJavascript(script) {
            if (generation != inputGeneration || destroyed) return@evaluateJavascript
            inputsInFlight = false
            sendInputs()
        }
    }

    fun setInteraction(active: Boolean) {
        interacting = active
        if (!active) gyro.reset()
        syncInputs()
    }

    fun setDisplayRotation(rotation: Int) { gyro.setRotation(rotation) }

    fun updatePreviewConfig(config: WebWallpaperConfig) {
        if (destroyed) return
        val previous = previewConfig ?: return
        previewConfig = config
        if (previous.fps != config.fps) apply()
    }

    fun setVisible(visible: Boolean) {
        if (destroyed) return
        paused = !visible
        PrivacyLog.visible(view.context, "web", visible)
        diagnostics.setVisible(visible)
        if (visible) {
            view.resumeTimers()
            view.onResume()
            apply()
            syncMedia()
        } else {
            inputGeneration++
            inputsInFlight = false
            pendingInputs.clear()
            apply()
            removeMedia?.invoke()
            removeMedia = null
            view.onPause()
            if (instances.none { !it.paused && !it.destroyed }) view.pauseTimers()
        }
    }

    private fun syncMedia() {
        if (paused || removeMedia != null) return
        removeMedia = WebMediaBridge.observe(view.context) { events ->
            view.post { evaluate("window.__wallforge?.media($events);") }
        }
    }

    fun destroy() {
        if (destroyed) return
        PrivacyLog.webDestroyed(view.context, id, title)
        setVisible(false)
        gyro.destroy()
        spectrum.destroy()
        network.close()
        pendingInputs.clear()
        diagnostics.destroy()
        removeStore()
        instances.remove(this)
        destroyed = true
        runCatching { view.stopLoading() }
        runCatching { (view.parent as? android.view.ViewGroup)?.removeView(view) }
        runCatching { view.removeAllViews() }
        runCatching { view.destroy() }
    }

    private companion object {
        val instances = CopyOnWriteArraySet<WebWallpaperRuntime>()
    }

}
