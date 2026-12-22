package com.wallforge

import android.webkit.WebView

internal class WebDiagnostics(
    @Suppress("UNUSED_PARAMETER") view: WebView,
    @Suppress("UNUSED_PARAMETER") fps: () -> Int,
) {
    fun onPageFinished() = Unit
    fun setVisible(@Suppress("UNUSED_PARAMETER") visible: Boolean) = Unit
    fun destroy() = Unit
}
