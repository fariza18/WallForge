package com.wallforge

import com.google.protobuf.ByteString
import `in`.dragonbra.javasteam.enums.EResult
import `in`.dragonbra.javasteam.protobufs.steamclient.SteammessagesAuthSteamclient.CAuthentication_BeginAuthSessionViaQR_Response
import `in`.dragonbra.javasteam.networking.steam3.ProtocolTypes
import `in`.dragonbra.javasteam.networking.steam3.IConnectionFactory
import `in`.dragonbra.javasteam.protobufs.steamclient.SteammessagesAuthSteamclient.EAuthSessionGuardType.k_EAuthSessionGuardType_DeviceConfirmation
import `in`.dragonbra.javasteam.protobufs.steamclient.SteammessagesPublishedfileSteamclient.CPublishedFile_QueryFiles_Request
import `in`.dragonbra.javasteam.rpc.service.PublishedFile
import `in`.dragonbra.javasteam.steam.authentication.*
import `in`.dragonbra.javasteam.steam.discovery.ServerRecord
import `in`.dragonbra.javasteam.steam.webapi.SteamDirectory
import `in`.dragonbra.javasteam.steam.handlers.steamunifiedmessages.SteamUnifiedMessages
import `in`.dragonbra.javasteam.steam.handlers.steamfriends.SteamFriends
import `in`.dragonbra.javasteam.steam.handlers.steamuser.LogOnDetails
import `in`.dragonbra.javasteam.steam.handlers.steamuser.SteamUser
import `in`.dragonbra.javasteam.steam.steamclient.SteamClient
import `in`.dragonbra.javasteam.steam.steamclient.AsyncJobFailedException
import `in`.dragonbra.javasteam.steam.steamclient.callbacks.ConnectedCallback
import `in`.dragonbra.javasteam.steam.steamclient.callbacks.DisconnectedCallback
import `in`.dragonbra.javasteam.steam.steamclient.configuration.SteamConfiguration
import java.util.concurrent.CompletableFuture
import java.util.concurrent.TimeUnit
import java.io.IOException
import kotlinx.coroutines.*
import kotlinx.coroutines.future.await
import okhttp3.OkHttpClient

const val APP_ID = 431960
open class UserFailure(message: String) : Exception(message)
class SteamSession(
    private val preferredEndpoint: String? = null,
    private val update: (String,String,String)->Unit = {_,_,_->},
) : IAuthenticator {
    private val scope = CoroutineScope(SupervisorJob()+Dispatchers.IO)
    private val route = "默认网络"
    private val http = OkHttpClient.Builder().proxy(java.net.Proxy.NO_PROXY)
        .callTimeout(5, TimeUnit.SECONDS).readTimeout(5, TimeUnit.SECONDS).build()
    @Volatile private var link = Link()
    val client get() = link.client
    val published get() = link.published
    @Volatile private var pending: CompletableFuture<String>? = null
    val ready get() = link.state.online && client.isConnected && scope.isActive
    val endpoint get() = link.server?.let { "${it.host}:${it.port}" }

    // Each connection owns its callback queue. A late close must never end the next logon.
    private inner class Link {
        @Volatile private var failure: ConnectionFailure? = null
        val state = SteamLogonState(route)
        val ended get() = state.ended
        var server: ServerRecord? = null
        private var reader: Job? = null
        val client = SteamClient(SteamConfiguration.create {
            it.withProtocolTypes(ProtocolTypes.WEB_SOCKET)
            it.withHttpClient(http)
            it.withConnectionFactory(IConnectionFactory { config, protocols ->
                if (ProtocolTypes.WEB_SOCKET !in protocols) null
                else SteamWebSocket(config.httpClient) { failure = it }
            })
        }, scope).apply {
            // Workshop requests never need the automatic friend-list sync at sign-in.
            removeHandler<SteamFriends>()
        }
        val published by lazy { client.getHandler<SteamUnifiedMessages>()!!.createService<PublishedFile>() }

        private suspend fun openServer(server: ServerRecord): ConnectionFailure? {
            failure = null
            this.server = server
            client.connect(server)
            while (true) {
                when (client.waitForCallbackAsync()) {
                    is ConnectedCallback -> return null
                    is DisconnectedCallback -> return failure ?: ConnectionFailure("Steam 登录握手失败")
                }
            }
        }

        suspend fun connect(previousHost: String? = null, challengeUrl: String? = null) {
            withTimeoutOrNull(35000) {
                connectSteam(
                    route,
                    report = { loginConnectionStatus(challengeUrl, it, update) },
                    load = { SteamDirectory.load(client.configuration, 6) },
                    previousHost = previousHost,
                    preferred = preferredEndpoint?.let(ServerRecord::createWebSocketServer),
                    open = ::openServer,
                )
            } ?: throw SteamLinkLost("连接 Steam 登录服务器超时（$route）")
            reader = scope.launch {
                while (isActive && !ended.isCompleted) {
                    val msg = client.waitForCallbackAsync()
                    state.receive(msg, failure)
                }
            }
        }

        suspend fun checkLogin() {
            withTimeoutOrNull(30000) { state.logged.await() }
                ?: throw SteamLinkLost("等待 Steam 登录结果超时（$route）")
            if (ended.isCompleted || !client.isConnected) throw ended.await()
        }

        fun close() {
            reader?.cancel()
            client.disconnect()
        }
    }

    private suspend fun authenticate(name: String?, password: String?) = coroutineScope {
        val details = AuthSessionDetails().apply {
            username = name
            this.password = password
            deviceFriendlyName = "WallForge Android"
            persistentSession = true
            if (name != null) authenticator = this@SteamSession
        }
        val result = if (name == null) {
            val qr = client.authentication.beginAuthSessionViaQR(details, this).await()
            fun show(url: String) = update("qr", "用 Steam 手机应用扫描二维码并确认", url)
            qr.challengeUrlChanged = IChallengeUrlChanged { it?.let { session -> show(session.challengeUrl) } }
            show(qr.challengeUrl)
            waitForConfirmation(qr)
        } else {
            val auth = try {
                client.authentication.beginAuthSessionViaCredentials(details, this).await()
            } finally {
                details.password = null
            }
            if (auth.allowedConfirmations.firstOrNull()?.confirmationType == k_EAuthSessionGuardType_DeviceConfirmation) {
                acceptDeviceConfirmation()
                waitForConfirmation(auth)
            } else {
                auth.pollingWaitForResult(this).await()
            }
        }
        result.accountName to result.refreshToken
    }

    suspend fun prepareLogin(name: String?, password: String?, saved: Pair<String, String>?): Pair<String, String> {
        link.connect()
        return saved ?: authenticate(name, password)
    }

    suspend fun completeLogin(credentials: Pair<String, String>) {
        finishSteamLogin(reconnect = { reconnect() }) {
            AppLog.record(Event.LOGON)
            update("connecting", "正在完成登录", "")
            if (!client.isConnected || link.ended.isCompleted) throw link.ended.await()
            client.getHandler<SteamUser>()!!.logOn(LogOnDetails(
                username = credentials.first, accessToken = credentials.second, shouldRememberPassword = true,
            ))
            link.checkLogin()
            AppLog.record(Event.ONLINE)
        }
    }

    suspend fun awaitDisconnect(): UserFailure = link.ended.await()
    private suspend fun CoroutineScope.waitForConfirmation(auth: AuthSession): AuthPollResult {
        var activeAuth = auth
        return pollAuthWithReconnect(
            poll = {
                delay((activeAuth.pollingInterval * 1000).toLong().coerceAtLeast(1000))
                activeAuth.pollAuthSessionStatus(this).await()
            },
            recoverable = ::isRecoverableAuthDisconnect,
            reconnect = {
                reconnect(activeAuth)
                activeAuth = rebindAuthSession(activeAuth, this)
            }
        )
    }

    private suspend fun isRecoverableAuthDisconnect(error: Throwable): Boolean {
        val causes = generateSequence(error) { it.cause }
        val authError = causes.filterIsInstance<AuthenticationException>().firstOrNull()
        val temporaryResults = setOf(
            EResult.NoConnection,
            EResult.Timeout,
            EResult.ServiceUnavailable,
            EResult.TryAnotherCM,
        )
        if (authError?.result != null && authError.result !in temporaryResults) return false

        val current = link
        val ended = when {
            current.ended.isCompleted -> current.ended.await()
            !current.client.isConnected ->
                withTimeoutOrNull(1500) { current.ended.await() }
            else -> null
        }
        if (ended != null && ended !is SteamLinkLost) throw ended
        if (ended is SteamLinkLost) return true
        if (authError?.result in temporaryResults) return true
        return !current.client.isConnected && causes.any {
            it is AsyncJobFailedException || it is IOException || it is java.util.concurrent.CancellationException
        }
    }

    private suspend fun reconnect(auth: AuthSession? = null) {
        AppLog.record(Event.RECONNECT)
        val previous = link
        previous.close()
        val challengeUrl = (auth as? QrAuthSession)?.challengeUrl
        loginConnectionStatus(challengeUrl, "正在重新连接 Steam", update)
        delay(700)
        link = Link()
        link.connect(previous.server?.host, challengeUrl)
    }

    private fun rebindAuthSession(auth: AuthSession, parentScope: CoroutineScope): AuthSession {
        if (auth is QrAuthSession) {
            val response = CAuthentication_BeginAuthSessionViaQR_Response.newBuilder().apply {
                clientId = auth.clientID
                requestId = ByteString.copyFrom(auth.requestID)
                addAllAllowedConfirmations(auth.allowedConfirmations)
                interval = auth.pollingInterval
                challengeUrl = auth.challengeUrl
            }
            return QrAuthSession(link.client.authentication, auth.authenticator, response, parentScope).also { qr ->
                qr.challengeUrlChanged = IChallengeUrlChanged {
                    it?.let { updated -> update("qr", "用 Steam 手机应用扫描二维码并确认", updated.challengeUrl) }
                }
                update("qr", "用 Steam 手机应用扫描二维码并确认", qr.challengeUrl)
            }
        }
        return AuthSession(
            authentication = link.client.authentication,
            authenticator = auth.authenticator,
            clientID = auth.clientID,
            requestID = auth.requestID,
            allowedConfirmations = auth.allowedConfirmations,
            pollingInterval = auth.pollingInterval,
            defaultScope = parentScope,
        )
    }
    fun close() {
        pending?.cancel(true)
        scope.cancel()
        link.close()
        http.dispatcher.cancelAll()
        http.connectionPool.evictAll()
        http.dispatcher.executorService.shutdown()
    }
    private fun prompt(text:String, wrong:Boolean) = CompletableFuture<String>().also {
        pending=it
        update("code", if(wrong) "验证码有误，请重新输入" else text, "")
    }
    override fun getDeviceCode(previousCodeWasIncorrect:Boolean) = prompt("请输入 Steam 令牌验证码",previousCodeWasIncorrect)
    override fun getEmailCode(email:String?,previousCodeWasIncorrect:Boolean) = prompt("请输入 Steam 发到邮箱的验证码",previousCodeWasIncorrect)
    override fun acceptDeviceConfirmation():CompletableFuture<Boolean> {
        update("confirm","请切换到 Steam 手机应用确认登录", "")
        return CompletableFuture.completedFuture(true)
    }
    fun guard(code:String) = pending?.complete(code)==true

    suspend fun queryWorkshop(request: CPublishedFile_QueryFiles_Request, anonymous: Boolean): Map<String,Any> {
        if (anonymous) {
            link.connect()
            client.getHandler<SteamUser>()!!.logOnAnonymous()
            link.checkLogin()
        }
        if (!ready) throw SteamLinkLost("Steam 工坊连接已断开")
        val result = published.queryFiles(request).await()
        result.result.requireSuccess("Steam 暂时无法提供工坊列表")
        val data = result.body
        val files = data.publishedfiledetailsList.filter { it.consumerAppid == APP_ID && !it.banned }
        val rows = files.map { row ->
            mapOf(
                "consumer_appid" to row.consumerAppid, "publishedfileid" to row.publishedfileid.toString(),
                "creator" to row.creator.toString(), "preview_url" to row.previewUrl, "title" to row.title,
                "short_description" to row.shortDescription, "time_updated" to row.timeUpdated,
                "file_size" to row.fileSize, "tags" to row.tagsList.map { mapOf("tag" to it.tag) },
            )
        }
        return mapOf("results" to rows, "total_pages" to (data.total + request.numperpage - 1) / request.numperpage)
    }
}

internal suspend fun <T> pollAuthWithReconnect(
    poll: suspend () -> T?,
    recoverable: suspend (Throwable) -> Boolean,
    reconnect: suspend () -> Unit,
): T {
    var reconnects = 0
    while (true) {
        try {
            poll()?.let { return it }
        } catch (error: Exception) {
            currentCoroutineContext().ensureActive()
            if (reconnects >= 2 || !recoverable(error)) throw error
            reconnects++
            reconnect()
        }
    }
}

internal fun loginConnectionStatus(
    challengeUrl: String?,
    message: String,
    update: (String, String, String) -> Unit,
) {
    if (challengeUrl == null) update("connecting", message, "")
    else update("qr", "连接恢复中，仍可继续扫码确认", challengeUrl)
}

class SavedLoginRejected(message: String) : UserFailure(message)
