package com.wallforge

import com.google.protobuf.ByteString
import `in`.dragonbra.javasteam.enums.EResult
import `in`.dragonbra.javasteam.protobufs.steamclient.SteammessagesAuthSteamclient.CAuthentication_BeginAuthSessionViaQR_Response
import `in`.dragonbra.javasteam.networking.steam3.ProtocolTypes
import `in`.dragonbra.javasteam.networking.steam3.IConnectionFactory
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
import `in`.dragonbra.javasteam.steam.steamclient.callbacks.ConnectedCallback
import `in`.dragonbra.javasteam.steam.steamclient.callbacks.DisconnectedCallback
import `in`.dragonbra.javasteam.steam.steamclient.configuration.SteamConfiguration
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.*
import kotlinx.coroutines.future.await
import okhttp3.OkHttpClient

const val APP_ID = 431960
open class UserFailure(message: String, val steamResult: EResult? = null) : Exception(message)
class SteamSession(
    private val preferredEndpoint: String? = null,
    private val update: (String,String,String)->Unit = {_,_,_->},
) {
    private val scope = CoroutineScope(SupervisorJob()+Dispatchers.IO)
    private val route = "默认网络"
    private val http = OkHttpClient.Builder().proxy(java.net.Proxy.NO_PROXY)
        .callTimeout(4, TimeUnit.SECONDS).readTimeout(4, TimeUnit.SECONDS).build()
    @Volatile private var link = Link()
    val client get() = link.client
    val published get() = link.published
    @Volatile private var challenge: SteamGuard? = null
    val guardKind get() = challenge?.codeKind
    fun guard(code: String) = challenge?.submit(code) == true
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

        suspend fun openServer(server: ServerRecord): ConnectionFailure? {
            failure = null
            this.server = server
            client.connect(server)
            var connected = false
            var connectError: ConnectionFailure? = null
            val finished = withTimeoutOrNull(4500) {
                while (true) {
                    when (client.waitForCallbackAsync()) {
                        is ConnectedCallback -> {
                            connected = true
                            return@withTimeoutOrNull true
                        }
                        is DisconnectedCallback -> {
                            connectError = failure ?: ConnectionFailure("Steam 登录握手失败")
                            return@withTimeoutOrNull true
                        }
                    }
                }
            }
            if (finished == null) {
                client.disconnect()
                return failure ?: ConnectionFailure("连接 Steam 登录服务器超时")
            }
            return if (connected) null else connectError
        }

        fun startReader() {
            if (reader != null) return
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
            disconnectReason()?.let { throw it }
        }

        suspend fun disconnectReason(): UserFailure? {
            if (ended.isCompleted) return ended.await()
            if (client.isConnected) return null
            // The SDK marks the client disconnected just before queuing the reason.
            return withTimeoutOrNull(1500) { ended.await() }
                ?: failure?.asLoginError(route) ?: SteamLinkLost("Steam 连接已断开（$route）")
        }

        fun close() {
            reader?.cancel()
            client.disconnect()
        }
    }

    private suspend fun authenticate(name: String?, password: String?) = steamAuthRequest({ link.disconnectReason() }) {
        val details = AuthSessionDetails().apply {
            username = name
            this.password = password
            deviceFriendlyName = "WallForge Android"
            persistentSession = true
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
            val methods = auth.allowedConfirmations.map { it.confirmationType }
            val guard = SteamGuard(methods, update)
            if (guard.supported) {
                challenge = guard
                try {
                    guard.start()
                    waitForConfirmation(auth, guard)
                } finally {
                    guard.clear()
                    challenge = null
                }
            } else {
                auth.pollingWaitForResult(this).await()
            }
        }
        result.accountName to result.refreshToken
    }

    private suspend fun connectFast(previousHost: String? = null, auth: AuthSession? = null) {
        link.close()
        fun report(message: String) = loginConnectionStatus(
            (auth as? QrAuthSession)?.challengeUrl, message, confirming = challenge?.mobile == true, update = update,
        )
        suspend fun open(): Link {
            return connectSteamParallel(
                route = route,
                report = ::report,
                load = { SteamDirectory.load(link.client.configuration, 6) },
                previousHost = previousHost,
                preferred = preferredEndpoint?.let(ServerRecord::createWebSocketServer),
                concurrency = 2,
                openCandidate = { candidateServer ->
                    val candidate = Link()
                    try {
                        val err = candidate.openServer(candidateServer)
                        if (err == null) candidate to null
                        else {
                            candidate.close()
                            null to err
                        }
                    } catch (e: CancellationException) {
                        candidate.close()
                        throw e
                    } catch (e: Exception) {
                        candidate.close()
                        null to connectionFailure(e)
                    }
                },
                discard = { it.close() },
            )
        }
        val chosen = withTimeoutOrNull(35000) {
            if (previousHost == null) open() else {
                report("正在重新连接 Steam")
                reconnectSteam(connect = ::open)
            }
        } ?: throw SteamLinkLost("连接 Steam 登录服务器超时（$route）")
        link = chosen
        link.startReader()
    }

    suspend fun prepareLogin(name: String?, password: String?, saved: Pair<String, String>?): Pair<String, String> {
        connectFast()
        return saved ?: authenticate(name, password)
    }

    suspend fun completeLogin(credentials: Pair<String, String>) {
        finishSteamLogin(reconnect = { reconnect() }) {
            AppLog.record(Event.LOGON)
            update("connecting", "正在完成登录", "")
            link.disconnectReason()?.let { throw it }
            client.getHandler<SteamUser>()!!.logOn(LogOnDetails(
                username = credentials.first, accessToken = credentials.second, shouldRememberPassword = true,
            ))
            link.checkLogin()
            AppLog.record(Event.ONLINE)
        }
    }

    suspend fun awaitDisconnect(): UserFailure = link.ended.await()
    private suspend fun CoroutineScope.waitForConfirmation(auth: AuthSession, guard: SteamGuard? = null): AuthPollResult {
        var activeAuth = auth
        val interval = (auth.pollingInterval * 1000).toLong().coerceAtLeast(1000)
        return pollAuthWithReconnect(
            poll = {
                if (guard == null) delay(interval) else {
                    val shouldPoll = guard.beforePoll(interval) { value, type ->
                        try {
                            link.disconnectReason()?.let { throw it }
                            steamAuthRequest({ link.disconnectReason() }) {
                                (auth as CredentialsAuthSession).sendSteamGuardCode(value, type, this).await()
                            }
                        } catch (e: SteamLinkLost) {
                            if (!guard.mobile) throw UserFailure("验证码提交时连接中断，请重新登录")
                            throw e
                        }
                    }
                    if (!shouldPoll) return@pollAuthWithReconnect null
                }
                link.disconnectReason()?.let { throw it }
                steamAuthRequest({ link.disconnectReason() }) {
                    activeAuth.pollAuthSessionStatus(this).await()
                }
            },
            reconnect = {
                // A rebound SDK session can resume polling, but cannot submit a code on the old link.
                guard?.clear()
                reconnect(activeAuth)
                activeAuth = rebindAuthSession(activeAuth, this)
            }
        )
    }

    private suspend fun reconnect(auth: AuthSession? = null) {
        AppLog.record(Event.RECONNECT)
        connectFast(link.server?.host, auth)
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
        if (challenge?.mobile == true) update("confirm", "请切换到 Steam 手机应用确认登录", "")
        else update("connecting", "正在完成登录", "")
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
        challenge?.clear()
        scope.cancel()
        link.close()
        http.dispatcher.cancelAll()
        http.connectionPool.evictAll()
        http.dispatcher.executorService.shutdown()
    }

    suspend fun connectAnonymous() {
        if (ready) return
        connectFast()
        client.getHandler<SteamUser>()!!.logOnAnonymous()
        link.checkLogin()
    }

    suspend fun queryWorkshop(request: CPublishedFile_QueryFiles_Request, anonymous: Boolean): Map<String,Any> {
        if (anonymous && !ready) {
            connectAnonymous()
        }
        if (!ready) throw SteamLinkLost("Steam 工坊连接已断开")
        val result = published.queryFiles(request).await()
        result.result.requireSuccess("Steam 暂时无法提供工坊列表")
        val data = result.body
        return workshopPage(data.publishedfiledetailsList, data.total, request.numperpage)
    }

    suspend fun subscriptions(page: Int, byUpdate: Boolean): Map<String, Any> {
        val id = client.steamID?.convertToUInt64() ?: throw UserFailure("请先登录 Steam")
        val request = subscriptionQuery(id, page, byUpdate)
        val result = published.getUserFiles(request).await()
        result.result.requireSuccess("Steam 暂时无法提供订阅列表")
        val data = result.body
        return workshopPage(data.publishedfiledetailsList, data.total, request.numperpage)
    }

    suspend fun favorites(page: Int): Map<String, Any> {
        val id = client.steamID?.convertToUInt64() ?: throw UserFailure("请先登录 Steam")
        val request = favoritesQuery(id, page)
        val result = published.getUserFiles(request).await()
        result.result.requireSuccess("Steam 暂时无法提供收藏列表")
        val data = result.body
        return workshopPage(data.publishedfiledetailsList, data.total, request.numperpage)
    }

    suspend fun authorWorks(authorId: Long, page: Int): Map<String, Any> {
        val request = authorFilesQuery(authorId, page)
        val result = published.getUserFiles(request).await()
        result.result.requireSuccess("Steam 暂时无法提供作者作品列表")
        val data = result.body
        return workshopPage(data.publishedfiledetailsList, data.total, request.numperpage)
    }

    suspend fun itemRating(id: Long): Map<String, Any> {
        val result = published.getDetails(itemDetailsRequest(id)).await()
        result.result.requireSuccess("Steam 暂时无法提供作品评分")
        val item = result.body.publishedfiledetailsList.singleOrNull()
        if (item == null || item.result != 1) throw UserFailure("作品不可用，请检查可见性")
        val votes = item.voteData
        return mapOf(
            "score" to votes.score,
            "votesUp" to votes.votesUp,
            "votesDown" to votes.votesDown,
            "subscriptions" to item.subscriptions,
            "favorited" to item.favorited,
            "views" to item.views,
        )
    }
}

internal suspend fun <T> pollAuthWithReconnect(
    poll: suspend () -> T?,
    reconnect: suspend () -> Unit,
): T {
    var reconnects = 0
    while (true) {
        try {
            poll()?.let { return it }
        } catch (error: SteamLinkLost) {
            currentCoroutineContext().ensureActive()
            if (reconnects >= 2) throw error
            reconnects++
            reconnect()
        }
    }
}

internal fun loginConnectionStatus(
    challengeUrl: String?,
    message: String,
    confirming: Boolean = false,
    update: (String, String, String) -> Unit,
) {
    when {
        challengeUrl != null -> update("qr", "连接恢复中，仍可继续扫码确认", challengeUrl)
        confirming -> update("confirm", "连接恢复中，仍可在 Steam 手机应用确认登录", "")
        else -> update("connecting", message, "")
    }
}

class SavedLoginRejected(message: String) : UserFailure(message)
