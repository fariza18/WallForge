package com.wallforge

import android.content.Context
import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import org.json.JSONObject

internal object WebPaths {
    const val TITLE_FILE = ".wallforge-title"

    fun isTitle(path: String) = path.equals(TITLE_FILE, ignoreCase = true)

    fun resolve(root: File, path: String): File {
        PkgArchive.validatePath(path)
        require(!Files.isSymbolicLink(root.toPath()))
        val target = root.resolve(path)
        require(target.canonicalFile.toPath().startsWith(root.canonicalFile.toPath()))
        var current: File? = target
        while (current != null) {
            require(!Files.isSymbolicLink(current.toPath()))
            if (current == root) break
            current = current.parentFile
        }
        return target
    }

    fun files(root: File): List<File> {
        require(!Files.isSymbolicLink(root.toPath()))
        return root.walkTopDown().onEnter {
            require(!Files.isSymbolicLink(it.toPath()))
            true
        }.filter {
            require(!Files.isSymbolicLink(it.toPath()))
            it.isFile
        }.toList()
    }

    fun mirrorFiles(root: File) = files(root).asSequence().filterNot {
        it.parentFile == root && isTitle(it.name)
    }
}

internal interface WebDownloads {
    val custom: Boolean
    fun hasWebMirror(id: String): Boolean
    suspend fun mirrorWeb(id: String, title: String, source: File)
    fun deleteWeb(id: String, title: String)
}

internal class WebLibrary private constructor(
    private val external: File?,
    private val clearSelection: (String) -> Unit,
    private val hasOtherWork: (String) -> Boolean,
    private val modernLayout: Boolean,
    private val downloadFolder: WebDownloads?,
    private val clearWebCache: () -> Unit,
) {
    constructor(context: Context) : this(
        context.getExternalFilesDir(null),
        { id ->
            WebWallpaperStore(context).clear(id)
            WallpaperTargets(context).update {
                if (it.web?.id == id) WallpaperChoice(video = VideoWallpaperConfig()) else it
            }
        },
        { VideoLibrary(context).contains(it) || SceneLibrary(context).contains(it) },
        true,
        DownloadFolder(context),
        { WebWallpaperRuntime.clearDiskCache(context) },
    )
    internal constructor(
        external: File?,
        modernLayout: Boolean = false,
        downloadFolder: WebDownloads? = null,
        clearWebCache: () -> Unit = {},
    ) :
        this(external, {}, { id ->
            external != null && (VideoLibrary(external, external.resolve("internal"), modernLayout).contains(id) ||
                SceneLibrary(external, true).contains(id))
        }, modernLayout, downloadFolder, clearWebCache)
    private val root get() = external?.resolve(if (modernLayout) "网页" else "web")
    private val legacyRoot get() = external?.resolve("web")

    private fun mirrorTitle(id: String): String {
        val titleFile = WebPaths.resolve(folder(id), WebPaths.TITLE_FILE)
        return titleFile.takeIf { it.isFile }?.readText().orEmpty().ifBlank { "工坊 $id" }
    }

    private fun missingMirror(id: String) = downloadFolder?.takeIf { it.custom && !it.hasWebMirror(id) }

    fun downloadComplete(id: String) = contains(id) && missingMirror(id) == null

    suspend fun ensureCustomMirror(id: String): Boolean {
        val target = missingMirror(id) ?: return false
        target.mirrorWeb(id, mirrorTitle(id), folder(id))
        return true
    }

    private fun folder(id: String): File {
        if (!VideoLibrary.validId(id)) throw UserFailure("工坊 ID 无效")
        val external = external ?: throw UserFailure("外部存储不可用，请检查手机存储")
        val root = listOfNotNull(root, legacyRoot).distinct().firstOrNull { it.resolve(id).isDirectory }
            ?: root ?: throw UserFailure("外部存储不可用，请检查手机存储")
        return WebPaths.resolve(root, id)
    }

    internal fun workFolder(id: String): File = folder(id)

    fun project(id: String): JSONObject {
        val file = WebPaths.resolve(folder(id), "project.json")
        if (!file.isFile || file.length() !in 1..(4L shl 20)) throw UserFailure("网页作品描述无效")
        return try {
            JSONObject(file.readText().removePrefix("\uFEFF")).also {
                if (!it.optString("type").equals("web", true)) throw UserFailure("作品不属于网页类型")
            }
        } catch (_: org.json.JSONException) {
            throw UserFailure("网页作品描述无效")
        }
    }

    fun entryFile(id: String): File {
        val project = project(id)
        return validateEntry(folder(id), project)
    }

    fun contains(id: String) = runCatching { entryFile(id).isFile }.getOrDefault(false)

    internal fun orderedEntries(): List<DownloadedLibraryEntry> = listOfNotNull(root, legacyRoot).distinct().flatMap { base ->
        base.listFiles().orEmpty().mapNotNull { dir ->
            runCatching {
                val id = dir.name
                val entry = entryFile(id)
                DownloadedLibraryEntry(
                    mapOf(
                        "id" to id, "type" to "web", "path" to entry.absolutePath,
                        "title" to WebPaths.resolve(dir, WebPaths.TITLE_FILE).takeIf { it.isFile }
                            ?.readText().orEmpty().ifBlank { "工坊 $id" },
                        "size" to WebPaths.files(dir).sumOf { it.length() },
                        "cover" to cover(id)?.absolutePath.orEmpty(),
                        "resolution" to "",
                    ),
                    DownloadOrder.time(dir),
                )
            }.getOrNull()
        }
    }.distinctBy { it.row["id"] }.sortedWith(compareByDescending<DownloadedLibraryEntry> {
        it.addedAt
    }.thenBy { it.row.getValue("id") as String })

    fun list(): List<Map<String, Any>> = orderedEntries().map { it.row }

    fun unfinished(): List<DownloadTask> = external?.takeIf {
        it.isDirectory && !Files.isSymbolicLink(it.toPath())
    }?.listFiles().orEmpty().mapNotNull { dir ->
        val id = dir.name.removePrefix("web-").removeSuffix(".partial")
        if (dir.name != "web-$id.partial" || !VideoLibrary.validId(id) ||
            !dir.isDirectory || Files.isSymbolicLink(dir.toPath())) return@mapNotNull null
        val validStage = runCatching {
            val projectFile = WebPaths.resolve(dir, "project.json")
            require(projectFile.isFile && projectFile.length() > 0L)
            val project = JSONObject(projectFile.readText().removePrefix("\uFEFF"))
            require(project.optString("type").equals("web", true))
            validateEntry(dir, project)
            WebPaths.files(dir)
            true
        }.getOrDefault(false)
        if (!validStage || contains(id)) {
            removePartialDirectory(dir)
            return@mapNotNull null
        }
        val title = runCatching { WebPaths.resolve(dir, WebPaths.TITLE_FILE) }
            .getOrNull()?.takeIf { it.isFile }?.readText().orEmpty().ifBlank { "工坊 $id" }
        DownloadTask(id, title, type = DownloadType.WEB)
    }

    fun discard(id: String) {
        require(VideoLibrary.validId(id))
        val base = external ?: throw UserFailure("外部存储不可用，请检查手机存储")
        val stage = WebPaths.resolve(base, "web-$id.partial")
        if (stage.exists()) {
            WebPaths.files(stage)
            if (!stage.deleteRecursively()) throw UserFailure("无法清理未完成的下载")
        }
    }

    suspend fun install(
        id: String,
        title: String,
        saving: suspend () -> Unit = {},
        localReady: () -> Unit = {},
        write: suspend (File) -> Unit,
    ) {
        if (!contains(id)) installLocal(id, title, saving, write)
        localReady()
        ensureCustomMirror(id)
    }

    internal suspend fun restoreMirror(id: String, title: String, write: suspend (File) -> Unit) {
        if (!VideoLibrary.validId(id)) throw UserFailure("工坊 ID 无效")
        if (contains(id)) return
        val base = external ?: throw UserFailure("外部存储不可用，请检查手机存储")
        val stage = WebPaths.resolve(base, "web-$id.partial")
        if (stage.exists() || Files.isSymbolicLink(stage.toPath())) {
            throw UserFailure("网页暂存目录已存在，请先清理未完成的下载")
        }
        var installed = false
        try {
            installLocal(id, title, {}, write)
            installed = true
            if (!contains(id)) throw UserFailure("网页镜像缺少有效入口")
        } catch (error: Exception) {
            val partial = (if (installed) root?.resolve(id) else stage)
            partial?.takeIf { it.isDirectory && !Files.isSymbolicLink(it.toPath()) }?.let {
                runCatching {
                    WebPaths.files(it)
                    it.deleteRecursively()
                }
            }
            throw error
        }
    }

    private suspend fun installLocal(id: String, title: String, saving: suspend () -> Unit, write: suspend (File) -> Unit) {
        val destination = (root ?: throw UserFailure("外部存储不可用，请检查手机存储")).resolve(id)
        if (!destination.parentFile!!.isDirectory && !destination.parentFile!!.mkdirs()) {
            throw UserFailure("无法创建网页目录")
        }
        val base = external!!
        val stage = WebPaths.resolve(base, "web-$id.partial")
        if (!stage.isDirectory && !stage.mkdir()) throw UserFailure("无法创建网页目录")
        if (destination.exists()) throw UserFailure("网页目录已存在，请检查手机存储")
        WebPaths.resolve(stage, WebPaths.TITLE_FILE).writeText(title)
        write(stage)
        val description = WebPaths.resolve(stage, "project.json")
        val project = try { JSONObject(description.readText().removePrefix("\uFEFF")) }
            catch (_: Exception) { throw UserFailure("网页作品描述无效") }
        if (!project.optString("type").equals("web", true)) throw UserFailure("作品不属于网页类型")
        validateEntry(stage, project)
        WebPaths.files(stage)
        saving()
        try {
            Files.move(stage.toPath(), destination.toPath(), StandardCopyOption.ATOMIC_MOVE)
        } catch (_: java.nio.file.AtomicMoveNotSupportedException) {
            if (!stage.renameTo(destination)) throw UserFailure("无法保存作品，请检查剩余空间")
        }
        DownloadOrder.mark(destination)
    }

    fun delete(id: String, path: String) {
        val entry = entryFile(id)
        if (entry.absolutePath != path) throw UserFailure("本地网页已变化，请刷新后重试")
        val dir = folder(id)
        WebPaths.files(dir)
        downloadFolder?.deleteWeb(id, mirrorTitle(id))
        if (!dir.deleteRecursively()) throw UserFailure("删除网页失败，请稍后重试")
        clearSelection(id)
        runCatching(clearWebCache)
        if (!hasOtherWork(id)) cover(id)?.delete()
    }

    private fun cover(id: String): File? = runCatching {
        val base = external ?: return null
        WebPaths.resolve(base, "video-covers/$id.preview")
            .takeIf { it.isFile && it.length() > 0 }
    }.getOrNull()

    companion object {
        fun entryName(project: JSONObject): String = try {
            PkgArchive.validatePath(project.optString("file").replace('\\', '/').removePrefix("./"))
        } catch (_: IllegalArgumentException) {
            throw UserFailure("网页入口路径无效")
        }

        fun validateEntry(folder: File, project: JSONObject): File {
            val file = try { WebPaths.resolve(folder, entryName(project)) }
                catch (_: IllegalArgumentException) { throw UserFailure("网页入口路径无效") }
            if (file.extension.lowercase() !in setOf("html", "htm") || !file.isFile || file.length() == 0L) {
                throw UserFailure("找不到有效的网页入口")
            }
            return file
        }
    }
}
