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
    var message = "等待下载"
    @Volatile var written = 0L
    var total = 0L
    var speed = 0L
    var route = ""
    var cancelStarted: Long? = null
    var cancellation: CompletableDeferred<Unit>? = null
    val cancelledByUser get() = cancelStarted != null
    var transferring = false
    var restored = false
    @Volatile var published = false

    fun row(phase: String) = mapOf(
        "id" to id, "title" to title, "type" to type.wireName, "phase" to phase, "message" to message,
        "writtenBytes" to written, "totalBytes" to total, "bytesPerSecond" to speed,
        "estimate" to estimate, "route" to route, "transferring" to transferring,
        "restored" to restored, "cancelling" to (cancelledByUser && phase == "running"),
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

    private fun save() = persist((pending.values + paused.values + failed.values).map {
        SavedDownload(it.id, it.title, it.estimate, it.id in failed, it.resolution, it.type)
    })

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
            } else paused[row.id] = task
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
        if (paused.keys.firstOrNull() != id) return 0
        val count = paused.size
        paused.values.first().log(Diagnostic(Event.RETRY))
        pending.putAll(paused)
        paused.clear()
        save()
        return count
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
        val item = pending[id] ?: return false
        if (item.published) return false
        item.cover = cover
        return true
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
        if (item.published) {
            revision++
        } else if (error != null) {
            item.message = error
            item.speed = 0
            failed[item.id] = item
        } else if (!cancelled) revision++
        save()
    }

    fun stop() {
        val head = current ?: return
        head.cancelStarted = null
        head.cancellation?.complete(Unit)
        head.cancellation = null
        head.transferring = false
        head.speed = 0
        head.route = ""
        pending.putAll(paused)
        paused.clear()
        paused.putAll(pending)
        pending.clear()
        save()
    }

    fun snapshot(): Map<String, Any> {
        val head = current
        return mapOf(
            "id" to head?.id.orEmpty(), "phase" to if (head == null) "idle" else "running", "libraryRevision" to revision,
            "downloads" to pending.values.map { it.row(if (it === head) "running" else "waiting") } +
                paused.values.mapIndexed { index, item -> item.row(if (index == 0) "paused" else "waiting") } +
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
