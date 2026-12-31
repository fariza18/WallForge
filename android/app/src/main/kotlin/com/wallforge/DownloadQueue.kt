package com.wallforge

import kotlinx.coroutines.CompletableDeferred

internal enum class DownloadType(val wireName: String, val dataLabel: String) {
    VIDEO("video", "视频"), SCENE("scene", "场景"), WEB("web", "网页");

    companion object {
        fun parse(value: String?) = entries.firstOrNull { it.wireName == value }
            ?: if (value.isNullOrBlank()) VIDEO else throw UserFailure("作品类型无效")
    }
}

internal enum class TransferSamplerAction { START, KEEP, STOP }

internal fun transferSamplerAction(written: Long, total: Long, active: Boolean) = when {
    written >= total -> TransferSamplerAction.STOP
    !active -> TransferSamplerAction.START
    else -> TransferSamplerAction.KEEP
}

internal class DownloadTask(
    val id: String,
    val title: String,
    val estimate: Long = 0,
    var resolution: String? = null,
    val type: DownloadType = DownloadType.VIDEO,
) {
    var number = 0
    var labels = NodeLabels()
    fun log(entry: Diagnostic) = AppLog.write(entry.copy(task = number))
    var cover: String? = null
    var webReady = false
        private set

    @Synchronized fun attachCover(path: String): Boolean {
        if (published || webReady) return false
        cover = path
        return true
    }

    // Once the local project exists, later covers go straight to the library.
    @Synchronized fun markWebReady(): String? {
        webReady = true
        return cover.also { cover = null }
    }

    var message = "等待下载"
    @Volatile var written = 0L
    var total = 0L
    var speed = 0L
    var route = ""
    var cancelStarted: Long? = null
    var cancellation: CompletableDeferred<Unit>? = null
    val cancelledByUser get() = cancelStarted != null
    var pausedByUser = false
    var pauseToFront = false
    var pauseCompletion: CompletableDeferred<Unit>? = null
    var transferring = false
    var restored = false
    @Volatile var published = false

    fun row(phase: String) = mapOf(
        "id" to id, "title" to title, "type" to type.wireName, "phase" to phase, "message" to message,
        "writtenBytes" to written, "totalBytes" to total, "bytesPerSecond" to speed,
        "estimate" to estimate, "route" to route, "transferring" to transferring,
        "restored" to restored,
        "cancelling" to (cancelledByUser && phase == "running"),
        "pausing" to (pausedByUser && !cancelledByUser && phase == "running"),
    )
}

// Only the main thread edits the queue. The head owns the staging directory until cleanup returns.
internal class DownloadQueue(private val persist: (List<SavedDownload>) -> Unit = {}) {
    private var nextNumber = 1
    private val pending = linkedMapOf<String, DownloadTask>()
    private val failed = linkedMapOf<String, DownloadTask>()
    private val paused = linkedMapOf<String, DownloadTask>()
    val current get() = pending.values.firstOrNull()
    var revision = 0
        private set

    internal fun savedRows(): List<SavedDownload> =
        (pending.values + paused.values + failed.values).map {
            SavedDownload(
                it.id,
                it.title,
                it.estimate,
                it.id in failed,
                it.resolution,
                it.type,
                it.written,
                it.total,
            )
        }

    private fun save() = persist(savedRows())

    fun restore(tasks: List<DownloadTask>?, saved: List<SavedDownload> = emptyList()) {
        val partials = tasks?.mapTo(mutableSetOf()) { it.id }
        for (row in saved) {
            if (row.id in pending || row.id in failed || row.id in paused) continue
            val task = row.task()
            // Preserve the deletion prompt when storage couldn't be scanned at startup.
            task.restored = partials == null || row.id in partials
            task.number = nextNumber++
            if (row.failed) {
                task.message = "下载未完成，可继续下载"
                failed[row.id] = task
            } else {
                task.message = "已暂停"
                paused[row.id] = task
            }
        }
        for (task in tasks.orEmpty()) {
            if (task.id in pending || task.id in failed || task.id in paused) continue
            task.number = nextNumber++
            task.restored = true
            task.message = "下载未完成，可继续下载"
            failed[task.id] = task
        }
    }

    fun resume(id: String): Int {
        val task = paused.remove(id) ?: return 0
        task.pausedByUser = false
        task.pauseToFront = false
        task.pauseCompletion = null
        task.transferring = false
        task.speed = 0
        task.route = ""
        task.message = "等待下载"
        task.log(Diagnostic(Event.RETRY))
        pending[task.id] = task
        save()
        return 1
    }

    fun resumeAll(): Int {
        if (paused.isEmpty()) return 0
        val count = paused.size
        paused.values.first().log(Diagnostic(Event.RETRY))
        for (task in paused.values) {
            task.pausedByUser = false
            task.pauseToFront = false
            task.pauseCompletion = null
            task.transferring = false
            task.speed = 0
            task.route = ""
            task.message = "等待下载"
            pending[task.id] = task
        }
        paused.clear()
        save()
        return count
    }

    fun pauseWaiting(id: String): Boolean {
        if (current?.id == id) return false
        val task = pending.remove(id) ?: return false
        task.pausedByUser = false
        task.pauseToFront = false
        task.transferring = false
        task.speed = 0
        task.route = ""
        task.message = "已暂停"
        paused[task.id] = task
        save()
        return true
    }

    fun pauseAllWaiting(): Int {
        val head = current
        val waiting = pending.values.filter { it !== head }
        if (waiting.isEmpty()) return 0
        val existingPaused = paused.values.toList()
        paused.clear()
        for (task in waiting) {
            pending.remove(task.id)
            task.pausedByUser = false
            task.pauseToFront = false
            task.transferring = false
            task.speed = 0
            task.route = ""
            task.message = "已暂停"
            paused[task.id] = task
        }
        for (task in existingPaused) paused[task.id] = task
        save()
        return waiting.size
    }

    fun finishPaused(item: DownloadTask, toFront: Boolean = false) {
        check(item === current)
        if (item.webReady) revision++
        pending.remove(item.id)
        item.pausedByUser = false
        item.pauseToFront = false
        item.cancelStarted = null
        item.cancellation = null
        item.transferring = false
        item.speed = 0
        item.route = ""
        item.message = "已暂停"
        if (item.written > 0) item.restored = true
        if (toFront && paused.isNotEmpty()) {
            val existing = paused.values.toList()
            paused.clear()
            paused[item.id] = item
            for (other in existing) paused[other.id] = other
        } else {
            paused[item.id] = item
        }
        save()
    }

    fun enqueue(tasks: List<DownloadTask>): Int {
        val before = pending.size
        for (task in tasks) {
            if (task.id in pending || task.id in paused) continue
            val previous = failed.remove(task.id)
            task.number = previous?.number ?: nextNumber++
            if (previous != null) {
                if (task.resolution == null) task.resolution = previous.resolution
                task.labels = previous.labels
                task.restored = previous.restored
                task.written = previous.written
                task.total = previous.total
            }
            task.log(Diagnostic(if (previous == null) Event.QUEUED else Event.RETRY))
            pending[task.id] = task
        }
        save()
        return pending.size - before
    }

    fun attachCover(id: String, cover: String): Boolean {
        val item = pending[id] ?: paused[id] ?: return false
        return item.attachCover(cover)
    }

    fun remove(id: String): DownloadTask? {
        val item = pending.remove(id) ?: paused.remove(id) ?: failed.remove(id) ?: return null
        item.log(Diagnostic(Event.REMOVE))
        save()
        return item
    }

    fun removalFailed(item: DownloadTask) {
        if (item.id in pending || item.id in failed || item.id in paused) return
        item.cover = null
        item.message = "无法清理未完成的下载"
        failed[item.id] = item
        save()
    }

    fun status(message: String) {
        val item = current ?: return
        item.message = message
        item.speed = 0
    }

    fun finish(item: DownloadTask, error: String? = null, cancelled: Boolean = false) {
        check(item === current)
        pending.remove(item.id)
        item.cover = null
        item.pausedByUser = false
        item.pauseToFront = false
        item.pauseCompletion?.complete(Unit)
        item.pauseCompletion = null
        if (item.published || item.webReady || (error == null && !cancelled)) revision++
        if (!item.published && error != null) {
            item.message = error
            item.speed = 0
            failed[item.id] = item
        }
        save()
    }

    fun stop() {
        val head = current ?: return
        if (head.webReady) revision++
        head.cancelStarted = null
        head.cancellation?.complete(Unit)
        head.cancellation = null
        head.pausedByUser = false
        head.pauseToFront = false
        head.pauseCompletion?.complete(Unit)
        head.pauseCompletion = null
        head.transferring = false
        head.speed = 0
        head.route = ""
        if (head.written > 0) head.restored = true
        val existingPaused = paused.values.toList()
        paused.clear()
        for (task in pending.values) {
            task.transferring = false
            task.speed = 0
            task.route = ""
            task.message = "已暂停"
            paused[task.id] = task
        }
        for (task in existingPaused) paused[task.id] = task
        pending.clear()
        save()
    }

    fun snapshot(): Map<String, Any> {
        val head = current
        return mapOf(
            "id" to head?.id.orEmpty(), "phase" to if (head == null) "idle" else "running", "libraryRevision" to revision,
            "downloads" to pending.values.map { it.row(if (it === head) "running" else "waiting") } +
                paused.values.map { it.row("paused") } +
                failed.values.map { it.row("failed") },
        )
    }
}

internal suspend fun downloadWithRetry(
    task: DownloadTask,
    reconnect: suspend () -> Unit,
    install: suspend () -> Unit,
) {
    try {
        install()
    } catch (_: SteamLinkLost) {
        task.transferring = false
        task.log(Diagnostic(Event.RESTART, Fault.DISCONNECTED))
        reconnect()
        install()
    }
}
