package com.wallforge

import android.content.Context

internal enum class WebConsoleCategory {
    SYNTAX, REFERENCE, TYPE, RANGE, URI, EVAL, CSP, SECURITY, STORAGE, DOM, WEBGL, AUDIO, NETWORK, ERROR, UNKNOWN,
}

internal enum class WebConsoleSource { ENTRY, LOCAL, OTHER }

internal data class SafeWebConsoleError(
    val category: WebConsoleCategory,
    val source: WebConsoleSource,
    val line: Int,
    val messageLength: Int,
)

internal enum class WebVisibility { VISIBLE, HIDDEN, OTHER }

internal data class WebFrameMetrics(
    val rafCalls: Int,
    val audioCalls: Int,
    val pendingRaf: Int,
    val hasAudio: Int,
    val visibility: WebVisibility,
    val fps: Int,
    val callbackErrors: Int = 0,
)

internal data class WebSnapshotMetrics(
    val viewportWidth: Int,
    val viewportHeight: Int,
    val scrollWidth: Int,
    val scrollHeight: Int,
    val visualWidth: Int,
    val visualHeight: Int,
    val visualScale: Double,
    val density: Double,
    val visibility: WebVisibility,
    val canvasCount: Int,
    val canvasBufferWidth: Int,
    val canvasBufferHeight: Int,
    val canvasCssWidth: Int,
    val canvasCssHeight: Int,
    val videoCount: Int,
    val videoPlaying: Int,
    val videoPaused: Int,
    val videoEnded: Int,
    val animationCount: Int,
    val animationRunning: Int,
    val animationFinished: Int,
)

internal object PrivacyLog {
    fun init(context: Context) = Unit
    @Suppress("UNUSED_PARAMETER")
    fun scrubSecretText(input: String): String = ""
    fun debug(event: String, detail: String, failed: Boolean = false) = Unit
    fun surface(context: Context, kind: String, event: String, width: Int = 0, height: Int = 0) = Unit
    fun visible(context: Context, kind: String, value: Boolean) = Unit
    fun mode(context: Context, old: String, next: String) = Unit
    fun video(context: Context, id: String, scaling: String, cropX: Float, cropY: Float) = Unit
    fun webSession(context: Context, id: String, title: String) = Unit
    fun webDisplay(
        context: Context,
        preview: Boolean,
        surfaceWidth: Int,
        surfaceHeight: Int,
        virtualWidth: Int,
        virtualHeight: Int,
        densityDpi: Int,
        scale: Double,
    ) = Unit
    @Suppress("UNUSED_PARAMETER")
    fun summarizeWebConsole(
        message: String,
        source: String,
        id: String,
        entryUrl: String,
        line: Int,
    ) = SafeWebConsoleError(WebConsoleCategory.UNKNOWN, WebConsoleSource.OTHER, 0, 0)
    fun webConsole(
        context: Context,
        id: String,
        title: String,
        error: SafeWebConsoleError,
        rawMessage: String = "",
        rawSource: String = "",
    ) = Unit
    fun webNavigation(context: Context, id: String, title: String, url: String = "") = Unit
    fun webResource(
        context: Context,
        id: String,
        title: String,
        kind: WebResourceKind,
        method: String,
        reason: String,
        url: String = "",
    ) = Unit
    fun webPageFinished(context: Context, id: String, title: String) = Unit
    fun webRenderGone(context: Context, id: String, title: String, crashed: Boolean) = Unit
    fun webFrames(context: Context, metrics: WebFrameMetrics) = Unit
    fun webSnapshot(context: Context, metrics: WebSnapshotMetrics) = Unit
    fun webDestroyed(context: Context, id: String, title: String) = Unit
    fun rows(context: Context): List<List<String>> = emptyList()
    fun status(context: Context): Map<String, Boolean> = mapOf("available" to false, "enabled" to false)
    fun setEnabled(context: Context, enabled: Boolean): Map<String, Boolean> = status(context)
    fun clear(context: Context) = Unit
}
