package com.wallforge

import android.app.*
import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.os.SystemClock
import java.io.File
import java.util.Locale
import kotlinx.coroutines.*

class DownloadService : Service() {
    private val runtime = RuntimeState
    private val queue = runtime.queue
    private val manager by lazy { getSystemService(NotificationManager::class.java) }
    private val connectivity by lazy { getSystemService(ConnectivityManager::class.java) }
    private val channel by lazy {
        val old = manager.getNotificationChannel("downloads")
        val progress = "download_progress"
        when {
            manager.getNotificationChannel(progress) != null -> progress
            old != null && (old.importance != NotificationManager.IMPORTANCE_LOW ||
                Build.VERSION.SDK_INT < 29 || old.hasUserSetImportance() || old.shouldVibrate() ||
                Build.VERSION.SDK_INT >= 30 && old.hasUserSetSound()) -> old.id
            else -> {
                manager.createNotificationChannel(NotificationChannel(progress, "下载进度",
                    NotificationManager.IMPORTANCE_DEFAULT).apply {
                    setSound(null, null)
                    enableVibration(false)
                    setShowBadge(false)
                })
                progress
            }
        }
    }
    private val noticeId = 431960
    private var lastNoticeAt = 0L
    private var worker: Job? = null
    override fun onBind(intent: Intent?) = null

    private fun notice(task: DownloadTask): Notification {
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        val intent = Intent(this, DownloadService::class.java).setAction("cancel")
            .setData(Uri.fromParts("wallforge", task.id, null))
        val cancel = PendingIntent.getService(this, 0, intent, PendingIntent.FLAG_IMMUTABLE)
        val known = task.transferring && task.total > 0
        val progress = if (known) (task.written * 1000 / task.total).toInt() else 0
        return Notification.Builder(this, channel).setSmallIcon(android.R.drawable.stat_sys_download)
            .setCategory(Notification.CATEGORY_PROGRESS)
            .setContentTitle(task.title).setContentText(task.noticeText(progress / 10)).setShowWhen(false)
            .setProgress(1000, progress, !known)
            .setContentIntent(open).setOnlyAlertOnce(true).setOngoing(true)
            .apply { if (Build.VERSION.SDK_INT >= 31) setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE) }
            .addAction(Notification.Action.Builder(null, "取消并删除进度", cancel).build()).build()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == "cancel") {
            val id = intent.data?.schemeSpecificPart
            if (queue.current?.id == id && id != null) runtime.cancel(applicationContext, id)
            if (worker == null) stopSelf(startId)
            return START_NOT_STICKY
        }
        if (worker?.isActive == true) return START_NOT_STICKY
        val first = queue.current
        if (first == null) {
            // An immediate pause or cancellation can empty the queue before the service starts.
            startForeground(noticeId, Notification.Builder(this, channel)
                .setSmallIcon(android.R.drawable.stat_sys_download)
                .setContentTitle("下载已停止").setShowWhen(false).setOnlyAlertOnce(true).build())
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf(startId)
            return START_NOT_STICKY
        }
        startForeground(noticeId, notice(first))
        first.log(Diagnostic(Event.NOTICE, importance = manager.getNotificationChannel(channel)?.importance,
            fault = Fault.ACCESS.takeUnless { manager.areNotificationsEnabled() }))
        worker = runtime.scope.launch {
            try {
                while (isActive) {
                    if (queue.current == null) runtime.persistence.saved()
                    val task = queue.current ?: break
                    queue.status("正在准备下载")
                    publish(task)
                    var failure: String? = null
                    var fault: Fault? = null
                    val started = System.nanoTime()
                    task.log(Diagnostic(Event.BEGIN, network = network()))
                    val job = launch(start = CoroutineStart.LAZY) {
                        try {
                            download(task)
                        } catch (e: TimeoutCancellationException) {
                            fault = Fault.TIMEOUT
                            if (BuildConfig.PRIVATE_DIAGNOSTICS) {
                                PrivacyLog.debug(
                                    "下载任务超时",
                                    "#${task.number} id=${task.id} type=${task.type.wireName} " +
                                        "err=${e.javaClass.simpleName}: ${e.message.orEmpty()}",
                                    failed = true,
                                )
                            }
                            failure = "Steam 响应超时，请重试"
                        } catch (e: CancellationException) {
                            throw e
                        } catch (e: OutOfMemoryError) {
                            fault = Fault.OTHER
                            if (BuildConfig.PRIVATE_DIAGNOSTICS) {
                                PrivacyLog.debug(
                                    "下载任务内存不足",
                                    "#${task.number} id=${task.id} type=${task.type.wireName} " +
                                        "err=${e.javaClass.simpleName}: ${e.message.orEmpty()}",
                                    failed = true,
                                )
                            }
                            failure = "设备内存不足，无法完成此任务"
                        } catch (e: Exception) {
                            fault = Fault.of(e)
                            if (BuildConfig.PRIVATE_DIAGNOSTICS) {
                                PrivacyLog.debug(
                                    "下载任务失败",
                                    "#${task.number} id=${task.id} type=${task.type.wireName} " +
                                        "err=${e.javaClass.simpleName}: ${e.message.orEmpty()}",
                                    failed = true,
                                )
                            }
                            failure = when (e) {
                                is UserFailure, is ContentNodeUnavailable -> e.message ?: "下载失败"
                                else -> "下载失败，请检查网络和存储空间"
                            }
                        }
                    }
                    runtime.downloadJob = job
                    // The writer must leave the staging directory before stop() makes it resumable.
                    withContext(NonCancellable) { job.join() }
                    if (!isActive && !task.published && !task.cancelledByUser && !task.pausedByUser) break
                    if (task.pausedByUser && !task.cancelledByUser && !task.published) {
                        val toFront = task.pauseToFront
                        val pauseDone = task.pauseCompletion
                        task.pauseCompletion = null
                        runtime.downloadJob = null
                        task.log(Diagnostic(Event.STOP, ms = elapsedMs(started), network = network(),
                            written = task.written, total = task.total))
                        queue.finishPaused(task, toFront = toFront)
                        withContext(NonCancellable) {
                            runtime.persistence.saved()
                            pauseDone?.complete(Unit)
                        }
                        runtime.emit()
                        continue
                    }
                    if (task.cancelledByUser && !task.published) {
                        task.log(Diagnostic(Event.READ_STOPPED, ms = elapsedMs(task.cancelStarted!!)))
                        val cleanupStart = System.nanoTime()
                        try {
                            withContext(NonCancellable) {
                                runtime.awaitCleanup(task.id)
                                withContext(Dispatchers.IO) {
                                    when (task.type) {
                                        DownloadType.VIDEO -> VideoLibrary(applicationContext).discard(task.id)
                                        DownloadType.SCENE -> SceneLibrary(applicationContext).discard(task.id)
                                        DownloadType.WEB -> WebLibrary(applicationContext).discard(task.id)
                                    }
                                }
                            }
                            failure = null
                            fault = null
                        } catch (e: Exception) {
                            failure = "无法清理未完成的下载"
                            fault = Fault.of(e)
                        } finally {
                            task.log(Diagnostic(Event.CLEANUP, fault, ms = elapsedMs(cleanupStart)))
                        }
                    }
                    runtime.downloadJob = null
                    val event = when {
                        task.published -> Event.DONE
                        failure != null -> Event.FAILED
                        task.cancelledByUser -> Event.CANCELLED
                        else -> Event.SKIP
                    }
                    task.log(Diagnostic(event, fault, ms = elapsedMs(started), network = network(),
                        written = task.written, total = task.total))
                    queue.finish(task, failure, task.cancelledByUser)
                    withContext(NonCancellable) {
                        runtime.persistence.saved()
                        task.cancellation?.complete(Unit)
                    }
                    runtime.emit()
                }
            } finally {
                runtime.downloadJob = null
                if (queue.current != null) {
                    queue.current?.log(Diagnostic(Event.STOP, Fault.DISCONNECTED))
                    queue.stop()
                    runtime.emit()
                }
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
            }
        }
        return START_NOT_STICKY
    }

    private fun publish(task: DownloadTask, speedUpdate: Boolean = false) {
        runtime.emit()
        val now = SystemClock.elapsedRealtime()
        if (speedUpdate && now - lastNoticeAt < 2000) return
        lastNoticeAt = now
        manager.notify(noticeId, notice(task))
    }

    private fun network(): Network {
        val network = try {
            connectivity.getNetworkCapabilities(connectivity.activeNetwork)
        } catch (_: RuntimeException) {
            return Network.DEFAULT
        }
        return when {
            network == null -> Network.OFFLINE
            network.hasTransport(NetworkCapabilities.TRANSPORT_VPN) -> Network.VPN
            network.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> Network.WIFI
            network.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> Network.MOBILE
            else -> Network.DEFAULT
        }
    }

    private fun route() = network().label

    private suspend fun sample(task: DownloadTask, download: VideoDownload, initial: Long) {
        var last = 0L
        var lastWritten = initial
        var time = SystemClock.elapsedRealtime()
        val rate = TransferRate(time, initial)
        while (true) {
            delay(1000)
            val written = task.written
            if (written >= task.total) return
            val now = SystemClock.elapsedRealtime()
            val received = download.received
            val sampleBytes = received
            val speed = rate.sample(now, sampleBytes, written)
            val activeNetwork = network()
            task.route = route()
            val previous = task.message
            queue.status(when {
                !rate.stalled -> "正在下载"
                activeNetwork == Network.OFFLINE -> "等待网络恢复"
                else -> "等待${task.type.dataLabel}数据"
            })
            task.speed = speed
            download.sampleDetails(speed, received, written, activeNetwork)
            publish(task, speedUpdate = previous == task.message)
            if (now - time < 5000) continue
            val measured = received
            val previousMeasured = last
            val average = (measured - previousMeasured) * 1000 / (now - time)
            task.log(Diagnostic(if (rate.stalled) Event.STALL else Event.PROGRESS, node = download.source,
                network = activeNetwork, written = written, total = task.total, speed = average,
                writeSpeed = (written - lastWritten) * 1000 / (now - time)))
            download.sampleSpeed(average, activeNetwork)
            last = received
            lastWritten = written
            time = now
        }
    }

    private suspend fun withDownloadWakeLock(block: suspend () -> Unit) = coroutineScope {
        val lock = getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "$packageName:Download")
            .apply { setReferenceCounted(false) }
        // Renew the bounded lease while transferring with the screen off.
        val renewal = launch(start = CoroutineStart.UNDISPATCHED) {
            while (isActive) {
                lock.acquire(120_000L)
                delay(60_000L)
            }
        }
        try {
            block()
        } finally {
            renewal.cancel()
            if (lock.isHeld) lock.release()
        }
    }

    private suspend fun download(task: DownloadTask) {
        val app = applicationContext
        runtime.awaitCleanup(task.id)
        val (library, scenes, web) = withContext(Dispatchers.IO) {
            DownloadFolder(app).requireWritable(task.type)
            Triple(VideoLibrary(app), SceneLibrary(app), WebLibrary(app))
        }
        task.downloadOrReuse(library, scenes, web) { transfer(task, library, scenes, web) }
    }

    private suspend fun transfer(task: DownloadTask, library: VideoLibrary, scenes: SceneLibrary, web: WebLibrary) {
        val app = applicationContext
        task.log(Diagnostic(Event.SESSION, network = network()))
        task.route = route()
        queue.status("正在连接 Steam")
        publish(task)
        var steam = runtime.sessionForDownload(app)
        suspend fun install() = coroutineScope {
            val transferScope = this
            task.log(Diagnostic(Event.AUTHORIZE, network = network()))
            task.route = route()
            queue.status("正在获取下载授权")
            publish(task)
            val saving: suspend () -> Unit = {
                withContext(Dispatchers.Main) {
                    task.log(Diagnostic(Event.SAVE))
                    queue.status("正在保存")
                    publish(task)
                }
            }
            withContext(Dispatchers.IO) {
                suspend fun transferFiles(stage: File) {
                    val download = VideoDownload(
                        steam,
                        task,
                        networkHandle = {
                            try { connectivity.activeNetwork?.networkHandle } catch (_: RuntimeException) { null }
                        },
                        reconnectSession = { stale ->
                            withContext(Dispatchers.Main) {
                                if (!runtime.canAutoReconnectForDownload) null
                                else runtime.sessionForDownload(app, stale).also { steam = it }
                            }
                        },
                    )
                    var sampler: Job? = null
                    val status: suspend (String) -> Unit = { message ->
                        withContext(Dispatchers.Main) {
                            task.route = route()
                            queue.status(message)
                            publish(task)
                        }
                    }
                    val initial = java.util.concurrent.atomic.AtomicBoolean(true)
                    val progress: suspend (Long, Long) -> Unit = { written, total ->
                        task.written = written
                        if (initial.getAndSet(false) || written == total || written == 0L) withContext(Dispatchers.Main) {
                            task.transferring = true
                            task.restored = false
                            queue.status(if (written == total) "正在校验" else "正在下载")
                            task.route = route()
                            task.total = total
                            when (transferSamplerAction(written, total, sampler?.isActive == true)) {
                                TransferSamplerAction.START ->
                                    sampler = transferScope.launch { sample(task, download, written) }
                                TransferSamplerAction.STOP -> sampler?.cancel()
                                TransferSamplerAction.KEEP -> Unit
                            }
                            publish(task)
                        }
                    }
                    try {
                        when (task.type) {
                            DownloadType.VIDEO -> download.run(task.id, stage, status, progress)
                            DownloadType.SCENE -> download.runScene(task.id, stage, status, progress)
                            DownloadType.WEB -> download.runWeb(task.id, stage, status, progress)
                        }
                    } finally {
                        sampler?.cancel()
                    }
                }
                when (task.type) {
                    DownloadType.VIDEO -> library.install(task.id, task.title, saving, task.resolution, ::transferFiles)
                    DownloadType.SCENE -> scenes.install(task.id, task.title, saving, ::transferFiles)
                    DownloadType.WEB -> web.install(
                        task.id, task.title, saving, localReady = { task.saveWebCover(library) }, write = ::transferFiles,
                    )
                }
                // Cancellation on the return to Main cannot undo a file already in the library.
                task.published = true
            }
        }
        downloadWithRetry(task, reconnect = {
            queue.status("正在重新连接 Steam")
            task.route = route()
            publish(task)
            steam = runtime.sessionForDownload(app, steam)
        }) { withDownloadWakeLock { install() } }
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        queue.current?.log(Diagnostic(Event.STOP, Fault.DISCONNECTED))
        // Keep the worker alive until the writer has stopped and its final snapshot is durable.
        if (worker?.isActive == true) runtime.pauseAll() else stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        queue.current?.log(Diagnostic(Event.STOP, Fault.TIMEOUT))
        worker?.cancel()
        stopSelf()
    }
    override fun onDestroy() {
        worker?.cancel()
        super.onDestroy()
    }
}

internal fun DownloadTask.saveWebCover(library: VideoLibrary) {
    markWebReady()?.let { library.saveCover(id, it) }
}

internal suspend fun DownloadTask.downloadOrReuse(
    library: VideoLibrary,
    scenes: SceneLibrary,
    web: WebLibrary,
    transfer: suspend () -> Unit,
) {
    val local = withContext(Dispatchers.IO) {
        when (type) {
            DownloadType.VIDEO -> library.contains(id)
            DownloadType.SCENE -> scenes.contains(id).also { if (it) scenes.ensureCustomLocation(id) }
            DownloadType.WEB -> web.contains(id).also { exists ->
                if (exists) {
                    saveWebCover(library)
                    published = web.ensureCustomMirror(id)
                }
            }
        }
    }
    if (local) return
    transfer()
    cover?.let { path -> withContext(Dispatchers.IO) { library.saveCover(id, path) } }
}

internal fun DownloadTask.noticeText(percent: Int): String {
    if (!transferring || total <= 0 || written == total || cancelledByUser || pausedByUser) return message
    val status = if (message == "正在下载") String.format(Locale.ROOT, "%.2f MB/s", speed / 1e6) else message
    return "$percent% · $status"
}
