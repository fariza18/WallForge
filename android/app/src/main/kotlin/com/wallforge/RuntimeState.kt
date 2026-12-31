package com.wallforge

import android.content.Context
import android.content.Intent
import android.content.ActivityNotFoundException
import android.net.Uri
import android.os.Build
import `in`.dragonbra.javasteam.enums.EResult
import `in`.dragonbra.javasteam.steam.authentication.AuthenticationException
import `in`.dragonbra.javasteam.util.log.LogManager
import java.security.GeneralSecurityException
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

object RuntimeState {
    init {
        LogManager.addListener(SteamDiagnostics)
    }
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    var sink: EventChannel.EventSink? = null
    private var state = mapOf<String, Any>(
        "auth" to "idle",
    )
    var session: SteamSession? = null
        private set
    private val anonymousMutex = Mutex()
    private var anonymousSession: SteamSession? = null
    private var anonymousIdleJob: Job? = null
    private var loginJob: Job? = null
    private var disconnectJob: Job? = null
    private var profileJob: Job? = null
    private var confirmedLogin: Pair<String, String>? = null
    private var retryExpiry: Job? = null
    private var initialized = false
    private var generation = 0
    internal val persistence = QueuePersistence(scope)
    internal val queue = DownloadQueue(persistence::save)
    var downloadJob: Job? = null
    private var restoringDownloads: Job? = null
    private val cleanup = mutableMapOf<String, Job>()
    val busy get() = queue.current != null
    private val wallpaperEngineOwnership: String?
        get() = if (state["auth"] == "ready" && state["profileLoading"] != true)
            (state["profile"] as? Map<*, *>)?.get("ownership") as? String else null

    internal fun verifiedSession(): SteamSession {
        val online = session?.takeIf { it.ready } ?: throw UserFailure("请先连接 Steam 并通过正版验证")
        requireWallpaperEngineOwned(wallpaperEngineOwnership)
        return online
    }
    val sessionRevision get() = generation
    fun emit() = sink?.success(state + queue.snapshot() + ("sessionRevision" to generation))
    suspend fun awaitCleanup(id: String) { cleanup[id]?.join() }
    fun pause(id: String): Job? {
        val head = queue.current
        if (head?.id == id && downloadJob != null) {
            if (head.cancelledByUser) return head.cancellation
            if (head.pausedByUser) return head.pauseCompletion
            val completion = CompletableDeferred<Unit>()
            head.pausedByUser = true
            head.pauseToFront = false
            head.pauseCompletion = completion
            queue.status("正在暂停")
            emit()
            downloadJob?.cancel()
            return completion
        }
        if (head?.id == id && downloadJob == null) {
            queue.finishPaused(head)
            emit()
            return null
        }
        if (queue.pauseWaiting(id)) emit()
        return null
    }

    fun pauseAll(): Job? {
        val pausedWaiting = queue.pauseAllWaiting()
        val head = queue.current
        if (head != null && downloadJob != null) {
            if (pausedWaiting == 0) persistence.save(queue.savedRows())
            if (head.cancelledByUser) {
                if (pausedWaiting > 0) emit()
                return head.cancellation
            }
            head.pauseToFront = true
            if (head.pausedByUser) {
                if (pausedWaiting > 0) emit()
                return head.pauseCompletion
            }
            val completion = CompletableDeferred<Unit>()
            head.pausedByUser = true
            head.pauseCompletion = completion
            queue.status("正在暂停")
            emit()
            downloadJob?.cancel()
            return completion
        }
        if (head != null) {
            queue.finishPaused(head, toFront = true)
            emit()
        } else if (pausedWaiting > 0) {
            emit()
        }
        return null
    }

    fun cancel(app: Context, id: String): Job? {
        if (queue.current?.id == id && downloadJob != null) {
            val item = queue.current ?: return null
            if (item.cancelledByUser) return item.cancellation
            val completion = CompletableDeferred<Unit>()
            item.pausedByUser = false
            item.pauseToFront = false
            item.cancellation = completion
            item.cancelStarted = System.nanoTime()
            item.log(Diagnostic(Event.CANCEL_REQUEST, written = item.written, total = item.total))
            queue.status("正在删除进度")
            emit()
            downloadJob?.cancel()
            return completion
        } else {
            val removed = queue.remove(id) ?: return null
            val previous = cleanup[id]
            val job = scope.launch(start = CoroutineStart.LAZY) {
                previous?.join()
                try {
                    withContext(Dispatchers.IO) {
                        when (removed.type) {
                            DownloadType.VIDEO -> VideoLibrary(app).discard(id)
                            DownloadType.SCENE -> SceneLibrary(app).discard(id)
                            DownloadType.WEB -> WebLibrary(app).discard(id)
                        }
                    }
                } catch (e: Exception) {
                    AppLog.record(Event.REMOVE, e)
                    if (cleanup[id] === coroutineContext.job) {
                        queue.removalFailed(removed)
                    }
                } finally {
                    cleanup.remove(id, coroutineContext.job)
                    persistence.saved()
                    emit()
                }
            }
            cleanup[id] = job
            job.start()
            return job
        }
    }
    suspend fun deleteItem(context: Context, type: String, id: String, path: String) {
        awaitRestoration()
        if (queue.current?.id == id) throw UserFailure("请先取消该作品的下载")
        withContext(Dispatchers.IO) {
            when (DownloadType.parse(type)) {
                DownloadType.VIDEO -> VideoLibrary(context).delete(id, path)
                DownloadType.SCENE -> SceneLibrary(context).delete(id, path)
                DownloadType.WEB -> WebLibrary(context).delete(id, path)
            }
        }
    }
    private fun auth(status: String, hint: String = "", qr: String = "", remembered: Boolean = false) {
        when (status) {
            "qr" -> AppLog.record(Event.QR)
            "code" -> AppLog.record(Event.GUARD)
            "confirm" -> AppLog.record(Event.CONFIRM)
        }
        val codeKind = if (status == "confirm" || status == "code") session?.guardKind else null
        state = state + mapOf("auth" to status, "hint" to hint, "qr" to qr, "remembered" to remembered,
            "guardKind" to codeKind.orEmpty())
        emit()
    }
    private fun clearProfile(context: Context) {
        SteamProfileCache(context).clear()
        state = state - "profile" - "profileLoading"
    }
    private fun closeAnonymousSession(target: SteamSession? = null) {
        if (target != null && anonymousSession !== target) return
        anonymousIdleJob?.cancel()
        anonymousIdleJob = null
        val old = anonymousSession ?: return
        anonymousSession = null
        scope.launch(Dispatchers.IO) { old.close() }
    }

    private fun scheduleAnonymousIdleClose(target: SteamSession) {
        anonymousIdleJob?.cancel()
        anonymousIdleJob = scope.launch {
            delay(120_000)
            anonymousMutex.withLock {
                if (anonymousSession === target) {
                    anonymousSession = null
                    withContext(Dispatchers.IO) { target.close() }
                }
            }
        }
    }

    private suspend fun ensureAnonymousSession(context: Context): Pair<SteamSession, Boolean> {
        val app = context.applicationContext
        val endpoints = app.getSharedPreferences("steam_endpoints", Context.MODE_PRIVATE)
        return anonymousMutex.withLock {
            val existing = anonymousSession?.takeIf { it.ready }
            if (existing != null) {
                scheduleAnonymousIdleClose(existing)
                return@withLock existing to true
            }
            closeAnonymousSession()
            val created = SteamSession(endpoints.getString("direct", null))
            try {
                withContext(Dispatchers.IO) {
                    steamRequest {
                        withTimeout(38000) { created.connectAnonymous() }
                    }
                }
                created.endpoint?.let { ep -> endpoints.edit().putString("direct", ep).apply() }
                anonymousSession = created
                scheduleAnonymousIdleClose(created)
                created to false
            } catch (e: Exception) {
                withContext(NonCancellable + Dispatchers.IO) { created.close() }
                throw e
            }
        }
    }

    internal suspend fun queryAnonymousWorkshop(
        context: Context,
        request: `in`.dragonbra.javasteam.protobufs.steamclient.SteammessagesPublishedfileSteamclient.CPublishedFile_QueryFiles_Request,
    ): Map<String, Any> {
        val (first, reused) = ensureAnonymousSession(context)
        try {
            return withContext(Dispatchers.IO) {
                steamRequest(first::ready) {
                    withTimeout(30000) { first.queryWorkshop(request, anonymous = false) }
                }
            }
        } catch (e: SteamLinkLost) {
            anonymousMutex.withLock { closeAnonymousSession(first) }
            if (!reused || session?.ready == true) throw e
            val (fresh, _) = ensureAnonymousSession(context)
            return withContext(Dispatchers.IO) {
                steamRequest(fresh::ready) {
                    withTimeout(30000) { fresh.queryWorkshop(request, anonymous = false) }
                }
            }
        }
    }

    private fun stopSession() {
        profileJob?.cancel()
        profileJob = null
        state = state - "profileLoading"
        loginJob?.cancel()
        loginJob = null
        disconnectJob?.cancel()
        disconnectJob = null
        session?.let { scope.launch(Dispatchers.IO) { it.close() } }
        session = null
    }
    fun refreshProfile(context: Context) {
        val steam = session?.takeIf { it.ready } ?: return
        if (state["auth"] != "ready" || profileJob?.isActive == true) return
        val current = generation
        state = state + ("profileLoading" to true)
        emit()
        profileJob = scope.launch {
            val profile = withContext(Dispatchers.IO) { steam.readProfile() }
            if (generation != current) return@launch
            val partial = profile["nickname"].isNullOrEmpty() || profile["ownership"] in listOf(null, "unknown")
            AppLog.write(Diagnostic(Event.PROFILE, Fault.INCOMPLETE.takeIf { partial }))
            val display = SteamProfileCache(context).save(profile)
            state = state + mapOf(
                "profile" to (display + profile.filterKeys { it == "ownership" }),
                "profileLoading" to false,
            )
            if (busy && wallpaperEngineOwnership != "owned") pauseAll()
            emit()
        }
    }
    private fun startGeneration(): Int {
        generation++
        (state["profile"] as? Map<*, *>)?.let { profile ->
            state = state + ("profile" to profile.filterKeys { it != "ownership" })
        }
        retryExpiry?.cancel()
        retryExpiry = null
        confirmedLogin = null
        stopSession()
        return generation
    }
    private fun failLogin(hint: String, canRestore: Boolean, confirmed: Pair<String, String>?) {
        // Invalidate queued callbacks before closing the failed connection.
        val current = startGeneration()
        if (confirmed != null) {
            confirmedLogin = confirmed
            retryExpiry = scope.launch {
                delay(120000)
                if (generation == current) {
                    confirmedLogin = null
                    AppLog.write(Diagnostic(Event.LOGIN_FAILED, Fault.TIMEOUT))
                    auth("error", "重连已超时，请重新登录")
                }
            }
            auth("retry", "身份已确认，$hint")
        } else {
            auth(if (canRestore) "retry" else "error", hint, remembered = canRestore)
        }
    }
    fun restore(context: Context) {
        if(initialized) return
        initialized = true
        val savedLoginExists = context.noBackupFilesDir.resolve("login.bin").exists()
        val cachedProfile = SteamProfileCache(context).restoreForSavedLogin(savedLoginExists)
        if (cachedProfile.isNotEmpty()) state = state + ("profile" to cachedProfile)
        restoringDownloads = scope.launch {
            persistence.restore(context.noBackupFilesDir, VideoLibrary(context), SceneLibrary(context), WebLibrary(context), queue)
            emit()
        }
        if (savedLoginExists) login(context, null, null, true)
    }
    suspend fun awaitRestoration() { restoringDownloads?.join() }
    private fun closeAnonymousSessionAsync() {
        scope.launch {
            anonymousMutex.withLock { closeAnonymousSession() }
        }
    }

    fun logout(context: Context) {
        if(busy) throw UserFailure("请先取消正在进行的下载")
        startGeneration()
        closeAnonymousSessionAsync()
        LoginStore(context).clear()
        clearProfile(context)
        auth("idle")
    }
    fun cancelLogin() {
        if (busy) throw UserFailure("请先取消正在进行的下载")
        val remembered = state["remembered"] == true
        startGeneration()
        if (remembered) auth("retry", "已取消连接", remembered = true) else auth("idle")
    }
    fun loginKeepAliveExpired(owner: Int) {
        if (owner != generation || loginJob?.isActive != true) return
        startGeneration()
        AppLog.write(Diagnostic(Event.LOGIN_FAILED, Fault.TIMEOUT))
        auth("error", "Steam 身份验证超时，请重试")
    }
    suspend fun sessionForDownload(context: Context, stale: SteamSession? = null): SteamSession {
        fun online() = session?.takeIf { it.ready }
        if (online() == null || online() === stale) {
            if (state["remembered"] != true) throw UserFailure("请先登录 Steam")
            if (state["auth"] != "connecting") login(context, null, null, true)
            loginJob?.join()
        }
        if (online() == null) throw UserFailure((state["hint"] as? String)?.ifBlank { null } ?: "Steam 暂未连接，请重试")
        profileJob?.join()
        return verifiedSession()
    }
    fun login(context: Context, name: String?, password: String?, restore: Boolean = false) {
        if(name != null && (name.isBlank() || password.isNullOrEmpty())) throw UserFailure("请填写账号和密码")
        val retry = if (restore) confirmedLogin else null
        val current = startGeneration()
        val remembering = restore && retry == null && context.noBackupFilesDir.resolve("login.bin").exists()
        AppLog.record(when {
            restore -> Event.RESTORE
            name == null -> Event.LOGIN_QR
            else -> Event.LOGIN_PASSWORD
        })
        auth("connecting", if(restore) "正在恢复登录" else "正在连接 Steam", remembered = remembering)
        val keepAlive = !restore
        if (keepAlive) {
            try {
                SteamLoginKeepAlive.start(context, current)
            } catch (e: Exception) {
                AppLog.record(Event.LOGIN_FAILED, e)
                auth("error", "无法启动后台登录，请保持轻幕在前台重试")
                return
            }
        }
        loginJob = scope.launch {
            val store = LoginStore(context)
            var confirmed: Pair<String, String>? = null
            var canRestore = remembering
            try {
                val endpoints = context.getSharedPreferences("steam_endpoints", Context.MODE_PRIVATE)
                val steam = SteamSession(endpoints.getString("direct", null)) { status, hint, qr ->
                    scope.launch {
                        if (current == generation && state["auth"] != "ready") auth(status, hint, qr, remembering)
                    }
                }
                session = steam
                val pair = if (keepAlive) {
                    withTimeout(SteamLoginKeepAlive.TIMEOUT_MS) {
                        val credentials = withContext(Dispatchers.IO) {
                            steam.prepareLogin(name, password, null)
                        }
                        confirmed = credentials
                        withContext(Dispatchers.IO) { steam.completeLogin(credentials) }
                        credentials
                    }
                } else {
                    val credentials = withContext(Dispatchers.IO) {
                        withTimeout(180000) {
                            val saved = retry ?: store.load() ?: throw SavedLoginRejected("请重新登录")
                            steam.prepareLogin(name, password, saved)
                        }
                    }
                    withContext(Dispatchers.IO) {
                        withTimeout(100000) { steam.completeLogin(credentials) }
                    }
                    credentials
                }
                if (current != generation) return@launch
                if (!steam.ready) throw steam.awaitDisconnect()
                endpoints.edit().putString("direct", steam.endpoint).apply()
                canRestore = canRestore || runCatching { store.save(pair.first,pair.second) }
                    .onFailure { AppLog.record(Event.SAVE_LOGIN, it) }.isSuccess
                confirmed = null
                auth("ready", if(canRestore) "" else "本次登录有效，未能保存登录状态", remembered = canRestore)
                closeAnonymousSessionAsync()
                refreshProfile(context)
                disconnectJob = scope.launch {
                    val reason = steam.awaitDisconnect()
                    if (current == generation) {
                        AppLog.record(Event.DISCONNECT, reason)
                        if (reason is SavedLoginRejected) {
                            store.clear()
                            clearProfile(context)
                        }
                        failLogin(reason.message!!, canRestore && reason is SteamLinkLost, null)
                    }
                }
            } catch (e: Exception) {
                if(current != generation) return@launch
                AppLog.record(Event.LOGIN_FAILED, e)
                val interrupted = e is SteamLinkLost || e is TimeoutCancellationException
                if (restore && retry == null && e is SavedLoginRejected) {
                    withContext(Dispatchers.IO) { store.clear() }
                    clearProfile(context)
                }
                val hint = if (e is TimeoutCancellationException && (confirmed != null || restore)) {
                    "连接 Steam 超时"
                } else loginFailureMessage(e)
                failLogin(hint, canRestore && interrupted, confirmed.takeIf { interrupted })
            } finally {
                if (keepAlive) SteamLoginKeepAlive.stop(context, current)
            }
        }
    }

    private fun loginFailureMessage(error: Exception): String = when (error) {
        is UserFailure -> error.message!!
        is AuthenticationException -> when (val result = error.result) {
            EResult.InvalidPassword -> "Steam 账号或密码有误"
            EResult.RateLimitExceeded -> "Steam 登录过于频繁，请稍后再试"
            EResult.TwoFactorCodeMismatch, EResult.InvalidLoginAuthCode -> "Steam 验证码有误"
            EResult.Expired, EResult.FileNotFound -> "本次 Steam 登录已过期，请重新登录"
            null -> "Steam 未完成身份验证，请重试"
            else -> "Steam 身份验证失败（$result）"
        }
        is TimeoutCancellationException -> "等待 Steam 身份验证超时，请重试"
        is ReflectiveOperationException, is UninitializedPropertyAccessException ->
            "Steam 登录组件加载失败，请检查安装包"
        is GeneralSecurityException -> "Steam 登录加密组件不可用"
        else -> "Steam 登录未完成，请重试"
    }
}

