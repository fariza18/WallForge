package com.wallforge

import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

internal data class SavedDownload(
    val id: String,
    val title: String,
    val estimate: Long,
    val failed: Boolean,
    val resolution: String? = null,
    val type: DownloadType = DownloadType.VIDEO,
    val written: Long = 0,
    val total: Long = 0,
) {
    fun task() = DownloadTask(id, title, estimate, resolution, type).also {
        it.written = written.coerceAtLeast(0)
        it.total = total.coerceAtLeast(0)
    }
}

internal class QueueStore(root: File) {
    private val file = root.resolve("downloads.json")
    private val temp = root.resolve("downloads.tmp")

    fun save(rows: List<SavedDownload>) {
        val data = JSONArray()
        for (row in rows) data.put(
            JSONObject().put("id", row.id).put("title", row.title)
                .put("estimate", row.estimate).put("failed", row.failed).put("resolution", row.resolution)
                .put("type", row.type.wireName)
                .put("written", row.written)
                .put("total", row.total),
        )
        temp.writeText(data.toString())
        try {
            Files.move(temp.toPath(), file.toPath(), StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
        } catch (_: java.nio.file.AtomicMoveNotSupportedException) {
            Files.move(temp.toPath(), file.toPath(), StandardCopyOption.REPLACE_EXISTING)
        }
    }

    fun load(completed: (String) -> Boolean): List<SavedDownload> =
        load(completed, { false }, { false })

    fun load(completed: (String) -> Boolean, completedScene: (String) -> Boolean,
        completedWeb: (String) -> Boolean = { false }): List<SavedDownload> {
        if (!file.isFile) return emptyList()
        val rows = JSONArray(file.readText())
        val remaining = (0 until rows.length()).mapNotNull { index ->
            val row = rows.optJSONObject(index) ?: return@mapNotNull null
            val id = row.optString("id")
            if (!VideoLibrary.validId(id)) return@mapNotNull null
            val type = try {
                DownloadType.parse(row.optString("type", "video"))
            } catch (_: UserFailure) {
                return@mapNotNull null
            }
            val finished = try {
                when (type) {
                    DownloadType.VIDEO -> completed(id)
                    DownloadType.SCENE -> completedScene(id)
                    DownloadType.WEB -> completedWeb(id)
                }
            } catch (error: Exception) {
                AppLog.record(Event.QUEUE_RESTORE, error)
                false
            }
            if (finished) return@mapNotNull null
            SavedDownload(
                id,
                row.optString("title").take(250).ifBlank { "工坊 $id" },
                row.optLong("estimate"),
                row.optBoolean("failed"),
                row.optString("resolution").takeIf { it.isNotBlank() },
                type,
                row.optLong("written", 0L).coerceAtLeast(0L),
                row.optLong("total", 0L).coerceAtLeast(0L),
            )
        }.distinctBy { it.id }
        if (remaining.size != rows.length()) {
            runCatching { save(remaining) }.onFailure { AppLog.record(Event.QUEUE_SAVE, it) }
        }
        return remaining
    }
}

internal class QueuePersistence(private val scope: CoroutineScope) {
    private val io = Dispatchers.IO.limitedParallelism(1)
    private lateinit var store: QueueStore
    private var lastSave: Deferred<Boolean>? = null

    suspend fun restore(root: File, library: VideoLibrary, scenes: SceneLibrary, web: WebLibrary, queue: DownloadQueue) {
        store = QueueStore(root)
        val (partials, saved) = withContext(io) {
            val partials = runCatching { library.unfinished() + scenes.unfinished() + web.unfinished() }
                .onFailure { AppLog.record(Event.RESUME, it) }
            val saved = runCatching { store.load(library::contains, scenes::contains, web::downloadComplete) }
                .onFailure { AppLog.record(Event.QUEUE_RESTORE, it) }
            partials.getOrNull() to saved.getOrNull().orEmpty()
        }
        queue.restore(partials, saved)
        if (saved.isNotEmpty()) AppLog.write(Diagnostic(Event.QUEUE_RESTORE, count = saved.size))
    }

    fun save(rows: List<SavedDownload>) {
        lastSave = scope.async(io) {
            runCatching { store.save(rows) }.onFailure { AppLog.record(Event.QUEUE_SAVE, it) }.isSuccess
        }
    }

    suspend fun saved(): Boolean {
        while (true) {
            val pending = lastSave ?: return true
            val success = pending.await()
            if (pending === lastSave) return success
        }
    }
}
