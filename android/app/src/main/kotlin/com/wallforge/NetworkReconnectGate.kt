package com.wallforge

internal class NetworkReconnectGate {
    private var networkHandle: Long? = null
    private var attempts = 0
    var cancelledByUser = false
        private set

    fun updateNetwork(handle: Long?): Boolean {
        if (handle == networkHandle) return false
        networkHandle = handle
        resetAttempts()
        return true
    }

    fun nextDelayMs(isForeground: Boolean = true, downloadActive: Boolean = false): Long? =
        if (shouldPauseReconnect(isForeground, downloadActive) || cancelledByUser || networkHandle == null) {
            null
        } else delays.getOrNull(attempts)

    fun beginAttempt(isForeground: Boolean = true, downloadActive: Boolean = false): Boolean {
        if (nextDelayMs(isForeground, downloadActive) == null) return false
        attempts++
        return true
    }

    fun resetAttempts() { attempts = 0 }

    fun resumeOnForeground(remembered: Boolean, pending: Boolean): Boolean {
        if (!shouldReconnectOnForeground(remembered, cancelledByUser, pending)) return false
        resetAttempts()
        return true
    }

    fun cancelByUser() { cancelledByUser = true }

    fun resumeByUser() {
        cancelledByUser = false
        resetAttempts()
    }

    private companion object {
        val delays = listOf(2500L, 8000L, 20000L)
    }
}

internal fun shouldPauseReconnect(isForeground: Boolean, downloadActive: Boolean) =
    !isForeground && !downloadActive

internal fun shouldReconnectOnForeground(remembered: Boolean, cancelledByUser: Boolean, pending: Boolean) =
    remembered && !cancelledByUser && pending

internal fun networkReconnectPending(auth: String?, sessionReady: Boolean) =
    auth == "retry" || (auth == "ready" && !sessionReady)
