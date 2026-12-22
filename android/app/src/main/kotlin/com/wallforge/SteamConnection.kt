package com.wallforge

import `in`.dragonbra.javasteam.enums.EResult
import `in`.dragonbra.javasteam.networking.steam3.ProtocolTypes
import `in`.dragonbra.javasteam.steam.discovery.ServerRecord
import `in`.dragonbra.javasteam.steam.discovery.SmartCMServerList
import `in`.dragonbra.javasteam.steam.handlers.steamuser.callback.LoggedOffCallback
import `in`.dragonbra.javasteam.steam.handlers.steamuser.callback.LoggedOnCallback
import `in`.dragonbra.javasteam.steam.steamclient.AsyncJobFailedException
import `in`.dragonbra.javasteam.steam.steamclient.callbackmgr.CallbackMsg
import `in`.dragonbra.javasteam.steam.steamclient.callbacks.DisconnectedCallback
import `in`.dragonbra.javasteam.steam.webapi.WebAPI.WebAPIRequestException
import java.io.IOException
import java.io.InterruptedIOException
import java.net.UnknownHostException
import java.security.cert.CertPathValidatorException
import java.security.cert.CertificateException
import javax.net.ssl.SSLException
import javax.net.ssl.SSLPeerUnverifiedException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

internal data class ConnectionFailure(val message: String, val retryable: Boolean = true)

internal class SteamLinkLost(message: String) : UserFailure(message)

// JavaSteam cancels pending jobs on disconnect, but fails jobs submitted after the disconnect.
internal suspend fun <T> steamRequest(isReady: () -> Boolean = { true }, request: suspend () -> T): T = try {
    request()
} catch (_: CancellationException) {
    currentCoroutineContext().ensureActive()
    throw SteamLinkLost("Steam 请求超时或连接中断，请重试")
} catch (e: AsyncJobFailedException) {
    currentCoroutineContext().ensureActive()
    if (isReady()) throw e
    throw SteamLinkLost("Steam 连接已断开，请重试")
}

internal fun EResult.requireSuccess(message: String) {
    when (this) {
        EResult.OK -> return
        EResult.NoConnection, EResult.Timeout, EResult.ServiceUnavailable, EResult.TryAnotherCM ->
            throw SteamLinkLost("Steam 连接暂不可用（$this）")
        else -> throw UserFailure("$message（$this）")
    }
}

internal class SteamLogonState(private val route: String) {
    val logged = CompletableDeferred<Unit>()
    val ended = CompletableDeferred<UserFailure>()
    val online get() = logged.isCompleted && !logged.isCancelled && !ended.isCompleted

    fun receive(msg: CallbackMsg, failure: ConnectionFailure?) {
        val error = when (msg) {
            is LoggedOnCallback -> {
                if (msg.result == EResult.OK) {
                    logged.complete(Unit)
                    return
                }
                logonFailure(msg.result, route)
            }
            is LoggedOffCallback -> when (val reason = logonFailure(msg.result, route)) {
                is SteamLinkLost, is SavedLoginRejected -> reason
                else -> UserFailure("Steam 已结束会话（${msg.result}）")
            }
            is DisconnectedCallback -> failure?.asLoginError(route)
                ?: UserFailure("Steam 客户端中断了连接（$route）")
            else -> return
        }
        ended.complete(error)
        logged.completeExceptionally(error)
    }
}

internal fun ConnectionFailure.asLoginError(route: String): UserFailure {
    val text = "$message（$route）"
    return if (retryable) SteamLinkLost(text) else UserFailure(text)
}

internal fun logonFailure(result: EResult, route: String): UserFailure = when (result) {
    EResult.InvalidPassword, EResult.Revoked, EResult.Expired, EResult.CachedCredentialInvalid ->
        SavedLoginRejected("Steam 登录状态已失效（$result），请重新登录")
    EResult.RateLimitExceeded -> UserFailure("Steam 登录过于频繁，请稍后再试")
    EResult.TryAnotherCM, EResult.ServiceUnavailable, EResult.NoConnection, EResult.Timeout ->
        SteamLinkLost("Steam 登录服务器暂不可用（$route，$result）")
    else -> UserFailure("Steam 拒绝登录（$result）")
}

// Only the online logon can be retried. The interactive challenge runs outside this block.
internal suspend fun finishSteamLogin(reconnect: suspend () -> Unit, logon: suspend () -> Unit) {
    try {
        logon()
    } catch (e: SteamLinkLost) {
        currentCoroutineContext().ensureActive()
        reconnect()
        currentCoroutineContext().ensureActive()
        logon()
    }
}

internal fun connectionFailure(
    error: Throwable,
    status: Int? = (error as? WebAPIRequestException)?.statusCode,
    directory: Boolean = false,
): ConnectionFailure {
    val target = if (directory) "Steam 服务器列表" else "Steam 登录服务器"
    val certificateError = generateSequence(error) { it.cause }.any {
        it is SSLPeerUnverifiedException || it is CertificateException || it is CertPathValidatorException
    }
    return when {
        certificateError -> ConnectionFailure("$target 证书校验失败", false)
        status != null -> ConnectionFailure("$target 返回 HTTP $status", status in 500..599 || status == 408)
        error is UnknownHostException -> ConnectionFailure("无法解析 $target 地址")
        error is InterruptedIOException -> ConnectionFailure("连接 $target 超时")
        error is SSLException -> ConnectionFailure("$target 安全连接失败")
        else -> ConnectionFailure(if (directory) "无法获取 Steam 登录服务器列表" else "无法连接 Steam 登录服务器")
    }
}

// The SDK's automatic discovery loses the reason for an I/O error and skips its fallback.
internal suspend fun connectSteam(
    route: String,
    report: (String) -> Unit,
    load: () -> List<ServerRecord>,
    previousHost: String? = null,
    preferred: ServerRecord? = null,
    open: suspend (ServerRecord) -> ConnectionFailure?,
) {
    val tried = mutableSetOf<String>()
    var failure: ConnectionFailure? = null
    suspend fun attempt(server: ServerRecord, hint: String, event: Event = Event.CONNECT): Boolean {
        currentCoroutineContext().ensureActive()
        if (!tried.add(server.host)) return false
        if (hint.isNotEmpty()) report(hint)
        val started = System.nanoTime()
        val error = open(server)
        AppLog.write(Diagnostic(event, Fault.UNAVAILABLE.takeIf { error != null }, ms = elapsedMs(started)))
        if (error == null) return true
        if (!error.retryable) throw error.asLoginError(route)
        failure = error
        return false
    }
    if (preferred != null && preferred.host != previousHost && attempt(preferred, "正在连接 Steam")) return
    val fallback by lazy { ServerRecord.createWebSocketServer(SmartCMServerList.defaultServerWebSocket) }
    var directoryFailure: ConnectionFailure? = null
    for (round in 1..2) {
        currentCoroutineContext().ensureActive()
        if (round > 1) report("正在重新获取 Steam 服务器列表")
        val servers = try {
            load().filter { ProtocolTypes.WEB_SOCKET in it.protocolTypes && it.host !in tried }
                .distinctBy { it.host }.sortedBy { it.host == previousHost }.take(3)
        } catch (e: IOException) {
            AppLog.write(Diagnostic(Event.DIRECTORY, Fault.of(e), status = (e as? WebAPIRequestException)?.statusCode))
            val error = connectionFailure(e, directory = true)
            if (!error.retryable) throw error.asLoginError(route)
            directoryFailure = error
            emptyList()
        }
        for (server in servers) {
            if (attempt(server, if (tried.isEmpty()) "" else "正在切换 Steam 登录服务器")) return
        }
        currentCoroutineContext().ensureActive()
        if (attempt(fallback, "正在尝试 Steam 备用服务器", Event.BACKUP)) return
        if (servers.isNotEmpty()) break
    }
    val hint = listOfNotNull(directoryFailure?.message, failure?.message).joinToString("，")
    throw SteamLinkLost("$hint（$route）")
}
