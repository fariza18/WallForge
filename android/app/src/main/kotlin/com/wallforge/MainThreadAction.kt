package com.wallforge

internal class MainThreadAction(
    private val isMainThread: () -> Boolean,
    private val postToMain: (() -> Unit) -> Boolean,
) {
    fun run(action: () -> Unit): Boolean {
        val safeAction: () -> Unit = {
            try {
                action()
            } catch (_: Exception) {
            }
        }
        return runCatching {
            if (isMainThread()) {
                safeAction()
                true
            } else postToMain(safeAction)
        }.getOrDefault(false)
    }
}
