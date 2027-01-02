package com.wallforge

import android.content.Context
import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import org.json.JSONObject

internal class SceneLibrary private constructor(
    private val externalFiles: File?,
    private val converter: SceneMpkgConverter,
    private val videos: VideoLibrary?,
    private val modernLayout: Boolean,
    private val downloadFolder: SceneDownloads?,
) {
    constructor(context: Context) :
        this(context.getExternalFilesDir(null), SceneMpkgConverter(), VideoLibrary(context), true, DownloadFolder(context))
    internal constructor(externalFiles: File?) : this(
        externalFiles,
        SceneMpkgConverter(),
        externalFiles?.let { VideoLibrary(it, it.resolve("internal")) },
        false,
        null,
    )
    internal constructor(externalFiles: File?, modernLayout: Boolean, downloadFolder: SceneDownloads? = null) : this(
        externalFiles,
        SceneMpkgConverter(),
        externalFiles?.let { VideoLibrary(it, it.resolve("internal"), modernLayout) },
        modernLayout,
        downloadFolder,
    )

    private val scenes = externalFiles?.resolve(if (modernLayout) "场景" else "scenes")
    private val legacyScenes = externalFiles?.resolve("scenes")
    private val covers = externalFiles?.resolve("video-covers")

    suspend fun ensureCustomLocation(id: String) {
        if (downloadFolder?.custom != true) return
        if (downloadFolder.sceneEntry(id) != null) {
            localEntries().firstOrNull { it.row["id"] == id }?.let {
                deleteLocal(id, it.row.getValue("path") as String)
            }
            val abandonedStage = externalFiles?.resolve("scene-$id.partial")
            if (abandonedStage?.isDirectory == true && !Files.isSymbolicLink(abandonedStage.toPath())) {
                abandonedStage.deleteRecursively()
            }
            return
        }
        val file = packageFile(id)
        val title = file.parentFile?.resolve("title.txt")?.takeIf { it.isFile }?.readText()
            .orEmpty().ifBlank { "工坊 $id" }
        downloadFolder.saveScene(id, title, file)
        deleteLocal(id, file.absolutePath)
    }

    fun contains(id: String): Boolean {
        if (!VideoLibrary.validId(id)) return false
        if (downloadFolder?.sceneEntry(id) != null) return true
        val folder = roots().firstNotNullOfOrNull { root ->
            root.resolve(id).takeIf { it.isDirectory && !Files.isSymbolicLink(it.toPath()) }
        } ?: return false
        if (!folder.isDirectory || Files.isSymbolicLink(folder.toPath())) return false
        val packageFile = folder.resolve("$id.mpkg")
        return packageFile.isFile && packageFile.length() > 0 &&
            !Files.isSymbolicLink(packageFile.toPath())
    }

    fun packageFile(id: String): File {
        if (!VideoLibrary.validId(id)) throw UserFailure("工坊 ID 无效")
        val folder = roots().firstNotNullOfOrNull { root ->
            root.resolve(id).takeIf { it.isDirectory && !Files.isSymbolicLink(it.toPath()) }
        } ?: throw UserFailure("外部存储不可用，请检查手机存储")
        val file = folder.resolve("$id.mpkg")
        if (!folder.isDirectory || Files.isSymbolicLink(folder.toPath()) ||
            !file.isFile || file.length() <= 0 || Files.isSymbolicLink(file.toPath())) {
            throw UserFailure("找不到本地场景包")
        }
        return file
    }

    private fun localEntries(): List<DownloadedLibraryEntry> =
        roots().flatMap { root -> root.listFiles().orEmpty().mapNotNull { folder ->
            val id = folder.name
            if (!VideoLibrary.validId(id) || !folder.isDirectory || Files.isSymbolicLink(folder.toPath())) return@mapNotNull null
            val packageFile = folder.resolve("$id.mpkg")
            if (!packageFile.isFile || packageFile.length() <= 0 || Files.isSymbolicLink(packageFile.toPath())) {
                return@mapNotNull null
            }
            DownloadedLibraryEntry(
                mapOf(
                    "id" to id,
                    "title" to folder.resolve("title.txt").takeIf { it.isFile && !Files.isSymbolicLink(it.toPath()) }
                        ?.readText().orEmpty().ifBlank { "工坊 $id" },
                    "type" to DownloadType.SCENE.wireName,
                    "path" to packageFile.absolutePath,
                    "size" to packageFile.length(),
                    "cover" to covers?.resolve("$id.preview")
                        ?.takeIf { it.isFile && !Files.isSymbolicLink(it.toPath()) }?.absolutePath.orEmpty(),
                    "resolution" to "",
                ),
                DownloadOrder.time(folder),
            )
        } }

    internal fun orderedEntries(): List<DownloadedLibraryEntry> =
        (downloadFolder?.sceneEntries().orEmpty() + localEntries())
            .distinctBy { it.row["id"] }
            .sortedWith(compareByDescending<DownloadedLibraryEntry> { it.addedAt }
                .thenBy { it.row.getValue("id") as String })
            .map { entry ->
                val id = entry.row.getValue("id") as String
                val cover = covers?.takeUnless { Files.isSymbolicLink(it.toPath()) }?.resolve("$id.preview")
                    ?.takeIf { it.isFile && !Files.isSymbolicLink(it.toPath()) && it.length() > 0 }
                entry.copy(row = entry.row + mapOf("cover" to cover?.absolutePath.orEmpty(), "resolution" to ""))
            }

    fun list(): List<Map<String, Any>> = orderedEntries().map { it.row }

    fun entry(id: String): Map<String, Any> {
        if (!VideoLibrary.validId(id)) throw UserFailure("工坊 ID 无效")
        return downloadFolder?.sceneEntry(id)?.row
            ?: localEntries().firstOrNull { it.row["id"] == id }?.row
            ?: throw UserFailure("找不到本地场景包")
    }

    fun unfinished(): List<DownloadTask> {
        val root = externalFiles?.takeIf { it.isDirectory && !Files.isSymbolicLink(it.toPath()) }
            ?: return emptyList()
        return root.listFiles().orEmpty().mapNotNull { folder ->
            val id = folder.name.removePrefix("scene-").removeSuffix(".partial")
            if (folder.name != "scene-$id.partial" || !VideoLibrary.validId(id) ||
                !folder.isDirectory || Files.isSymbolicLink(folder.toPath())) return@mapNotNull null
            val project = folder.resolve("project.json")
            val validProject = runCatching {
                project.isFile && project.length() > 0L && !Files.isSymbolicLink(project.toPath()) &&
                    JSONObject(project.readText().removePrefix("\uFEFF")).optString("type").equals("scene", true)
            }.getOrDefault(false)
            if (!validProject || contains(id)) {
                removePartialDirectory(folder)
                return@mapNotNull null
            }
            val title = folder.resolve("title.txt").takeIf { it.isFile && !Files.isSymbolicLink(it.toPath()) }
                ?.readText().orEmpty().ifBlank { "工坊 $id" }
            DownloadTask(id, title, type = DownloadType.SCENE)
        }
    }

    fun discard(id: String) {
        require(VideoLibrary.validId(id))
        val folder = externalFiles?.resolve("scene-$id.partial")
            ?: throw UserFailure("外部存储不可用，请检查手机存储")
        if (!folder.exists()) return
        require(!Files.isSymbolicLink(folder.toPath()) && folder.isDirectory) { "场景暂存目录无效" }
        if (!folder.deleteRecursively()) throw UserFailure("无法清理未完成的下载")
    }

    suspend fun install(
        id: String,
        title: String,
        saving: suspend () -> Unit = {},
        write: suspend (File) -> Unit,
    ) {
        require(VideoLibrary.validId(id))
        if (contains(id)) {
            ensureCustomLocation(id)
            return
        }
        val root = scenes ?: throw UserFailure("外部存储不可用，请检查手机存储")
        val custom = downloadFolder?.takeIf { it.custom }
        if (custom == null && (Files.isSymbolicLink(root.toPath()) || !root.isDirectory && !root.mkdirs())) {
            throw UserFailure("无法创建场景目录")
        }
        val stage = externalFiles!!.resolve("scene-$id.partial")
        val destination = root.resolve(id)
        if (Files.isSymbolicLink(stage.toPath()) || !stage.isDirectory && !stage.mkdir()) {
            throw UserFailure("无法创建场景暂存目录")
        }
        if (custom == null && (destination.exists() || Files.isSymbolicLink(destination.toPath()))) {
            throw UserFailure("场景目录已存在，请检查手机存储")
        }
        stage.resolve("title.txt").writeText(title)
        write(stage)
        val project = stage.resolve("project.json")
        val sourcePackage = stage.resolve("scene.pkg")
        if (!project.isFile || Files.isSymbolicLink(project.toPath())) {
            throw UserFailure("场景暂存目录缺少作品描述")
        }
        if (!sourcePackage.isFile || Files.isSymbolicLink(sourcePackage.toPath())) {
            throw UserFailure("暂不支持未打包 scene.pkg 的场景作品")
        }
        val output = stage.resolve("$id.mpkg")
        val preview = stage.listFiles().orEmpty().firstOrNull {
            it.name.startsWith("workshop_preview.") && it.isFile && !Files.isSymbolicLink(it.toPath())
        }
        withContextIo { converter.convert(id, project, sourcePackage, output, preview) }
        sourcePackage.delete()
        stage.listFiles().orEmpty().filter { it != output && it != project && it.name != "title.txt" }
            .forEach { it.deleteRecursively() }
        saving()
        if (custom != null) {
            custom.saveScene(id, title, output)
            runCatching {
                if (!stage.deleteRecursively()) AppLog.write(Diagnostic(Event.REMOVE, Fault.STORAGE))
            }.onFailure { AppLog.record(Event.REMOVE, it) }
            return
        }
        try {
            Files.move(stage.toPath(), destination.toPath(), StandardCopyOption.ATOMIC_MOVE)
        } catch (_: java.nio.file.AtomicMoveNotSupportedException) {
            if (!stage.renameTo(destination)) throw UserFailure("无法保存场景，请检查剩余空间")
        }
        DownloadOrder.mark(destination)
    }

    fun delete(id: String, path: String) {
        if (!VideoLibrary.validId(id)) throw UserFailure("工坊 ID 无效")
        if (path.startsWith("content://")) {
            val custom = downloadFolder ?: throw UserFailure("找不到本地场景")
            custom.deleteScene(id, path)
        } else {
            deleteLocal(id, path)
        }
        if (!contains(id) && videos?.contains(id) != true && !WebLibrary(externalFiles, true).contains(id)) {
            covers?.resolve("$id.preview")?.delete()
        }
    }

    private fun deleteLocal(id: String, path: String) {
        val folder = roots().firstNotNullOfOrNull { root ->
            root.resolve(id).takeIf { it.isDirectory }
        } ?: throw UserFailure("找不到本地场景")
        val packageFile = folder.resolve("$id.mpkg")
        if (!packageFile.isFile || packageFile.canonicalPath != File(path).canonicalPath ||
            Files.isSymbolicLink(folder.toPath()) ||
            Files.isSymbolicLink(packageFile.toPath())) {
            throw UserFailure("本地场景已变化，请刷新后重试")
        }
        for (name in listOf("$id.mpkg", "project.json", "title.txt")) {
            val file = folder.resolve(name)
            if (file.exists() && !file.delete()) throw UserFailure("删除场景失败，请稍后重试")
        }
        folder.delete()
    }

    private suspend fun withContextIo(block: () -> Unit) =
        kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) { block() }

    private fun roots() = listOfNotNull(scenes, legacyScenes).distinct()
        .filterNot { Files.isSymbolicLink(it.toPath()) }
}
