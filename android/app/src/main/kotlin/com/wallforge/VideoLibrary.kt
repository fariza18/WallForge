package com.wallforge

import android.content.Context
import android.net.Uri
import androidx.core.content.FileProvider
import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.security.MessageDigest
import org.json.JSONObject

class VideoLibrary private constructor(
    private val externalFiles: File?,
    internalFiles: File,
    private val downloadFolder: DownloadFolder?,
    cacheDir: File,
    private val wallpaperStore: VideoWallpaperStore?,
    private val modernLayout: Boolean,
    private val targets: WallpaperTargets? = null,
) {
    constructor(externalFiles: File?, internalFiles: File) :
        this(externalFiles, internalFiles, null, internalFiles.resolve("cache"), null, false)
    internal constructor(externalFiles: File?, internalFiles: File, modernLayout: Boolean) :
        this(externalFiles, internalFiles, null, internalFiles.resolve("cache"), null, modernLayout)
    internal constructor(externalFiles: File?, internalFiles: File, wallpaperStore: VideoWallpaperStore) :
        this(externalFiles, internalFiles, null, internalFiles.resolve("cache"), wallpaperStore, false)
    constructor(context: Context) :
        this(context.getExternalFilesDir(null), context.filesDir, DownloadFolder(context), context.cacheDir,
            VideoWallpaperStore(context), true, WallpaperTargets(context))

    companion object {
        private val coversLock = Any()
        internal val extensions = setOf("mp4", "webm", "m4v", "mkv", "mov")
        fun validId(id: String) = id.matches(Regex("[1-9][0-9]{0,18}")) && id.toLongOrNull() != null
        fun videoName(json: String): String {
            val project = JSONObject(json.removePrefix("\uFEFF"))
            if(!project.optString("type").equals("video",true)) throw UserFailure("作品不属于视频类型")
            val path = project.optString("file").replace('\\','/').removePrefix("./")
            if(path.contains(':') || path.contains('\u0000') || path.split('/').any { it.isBlank() || it==".." || it=="." })
                throw UserFailure("作品中的视频路径无效")
            if(path.substringAfterLast('.').lowercase() !in extensions)
                throw UserFailure("暂不支持此视频格式")
            return path
        }
    }
    private val roots = (if (modernLayout) {
        listOfNotNull(externalFiles?.resolve("视频"), externalFiles?.resolve("videos"), internalFiles.resolve("videos"))
    } else {
        listOfNotNull(externalFiles, internalFiles).map { it.resolve("videos") }
    }).filterNot { Files.isSymbolicLink(it.toPath()) }
    private val covers = externalFiles?.resolve("video-covers")
    private val previews = cacheDir.resolve("workshop_covers_direct")
    private fun stage(id: String) = externalFiles?.resolve("video-$id.partial")

    internal fun discard(id: String) {
        require(validId(id))
        discardStagingFiles(stage(id) ?: throw UserFailure("外部存储不可用，请检查手机存储"))
    }

    private fun discardStagingFiles(folder: File) {
        if (!folder.isDirectory || Files.isSymbolicLink(folder.toPath())) return
        for (name in extensions.map { "video.$it" } + listOf("project.json", "title.txt")) {
            val file = folder.resolve(name)
            if (file.isFile && !file.delete()) throw UserFailure("无法清理未完成的下载")
        }
        folder.delete()
    }

    internal fun unfinished(): List<DownloadTask> {
        downloadFolder?.recoverPendingCopies()
        val folders = externalFiles?.listFiles() ?: throw UserFailure("外部存储不可用，请检查手机存储")
        return folders.mapNotNull(::recoverTask)
    }

    private fun recoverTask(folder: File): DownloadTask? {
        if (!folder.isDirectory || Files.isSymbolicLink(folder.toPath())) return null
        // Before 4013 the shared staging directory carried no workshop ID.
        if (folder.name == "video.partial") {
            runCatching { discardStagingFiles(folder) }.onFailure { AppLog.record(Event.REMOVE, it) }
            return null
        }
        val id = folder.name.removePrefix("video-").removeSuffix(".partial")
        if (!validId(id) || folder != stage(id)) return null
        val entries = folder.listFiles() ?: throw UserFailure("外部存储不可用，请检查手机存储")
        val hasData = entries.any { it.nameWithoutExtension == "video" && it.extension in extensions &&
            it.isFile && !Files.isSymbolicLink(it.toPath()) && it.length() > 0 }
        if (!hasData || contains(id)) {
            runCatching { discard(id) }.onFailure { AppLog.record(Event.REMOVE, it) }
            return null
        }
        val title = runCatching {
            folder.resolve("title.txt").takeIf { it.isFile && !Files.isSymbolicLink(it.toPath()) }?.readText()
        }.getOrNull().orEmpty().ifBlank { "工坊 $id" }
        return DownloadTask(id, title)
    }

    internal fun contains(id: String) = downloadFolder?.contains(id) == true || roots.any { movie(it.resolve(id)) != null }

    // The cache may evict a queued preview. Never let that invalidate a finished movie.
    fun saveCover(id: String, path: String): String? {
        if (!validId(id)) return null
        val covers = covers ?: return null
        if (Files.isSymbolicLink(covers.toPath())) return null
        return try {
            val source = File(path)
            if (source.canonicalFile.parentFile != previews.canonicalFile || !source.isFile ||
                Files.isSymbolicLink(source.toPath()) || source.length() !in 1L..(16L shl 20)) return null
            covers.mkdirs()
            val target = covers.resolve("$id.preview")
            val temp = File.createTempFile("cover", ".tmp", covers)
            try {
                source.copyTo(temp, overwrite = true)
                synchronized(coversLock) {
                    if (!contains(id) && !SceneLibrary(externalFiles, true, downloadFolder).contains(id) &&
                        !WebLibrary(externalFiles, true).contains(id)) return null
                    try {
                        Files.move(
                            temp.toPath(),
                            target.toPath(),
                            StandardCopyOption.ATOMIC_MOVE,
                            StandardCopyOption.REPLACE_EXISTING,
                        )
                    } catch (_: java.nio.file.AtomicMoveNotSupportedException) {
                        Files.move(temp.toPath(), target.toPath(), StandardCopyOption.REPLACE_EXISTING)
                    }
                }
                target.absolutePath
            } finally {
                temp.delete()
            }
        } catch (e: Exception) {
            AppLog.record(Event.SAVE_COVER, e)
            null
        }
    }

    private fun movie(folder: File): File? {
        if (!validId(folder.name) || !folder.isDirectory || Files.isSymbolicLink(folder.toPath())) return null
        return folder.listFiles()?.singleOrNull {
            it.nameWithoutExtension == "video" && it.extension in extensions &&
                it.isFile && !Files.isSymbolicLink(it.toPath()) && it.length() > 0
        }
    }

    internal fun orderedEntries(): List<DownloadedLibraryEntry> {
        val selected = videoSelections()
        val entries = downloadFolder?.listEntries().orEmpty()
            .associateByTo(mutableMapOf()) { it.row.getValue("id") as String }
        for (root in roots) {
            for (folder in root.listFiles().orEmpty()) {
                val id = folder.name
                val video = movie(folder) ?: continue
                if (id in entries && selected.none { it.id == id && it.path == video.absolutePath }) continue
                entries[id] = DownloadedLibraryEntry(
                    mapOf(
                        "id" to id,
                        "title" to folder.resolve("title.txt")
                            .takeIf { it.isFile && !Files.isSymbolicLink(it.toPath()) }?.readText()
                            .orEmpty().ifBlank { "工坊 $id" },
                        "type" to DownloadType.VIDEO.wireName,
                        "path" to video.absolutePath,
                        "size" to video.length(),
                    ),
                    DownloadOrder.time(folder),
                )
            }
        }
        return entries.values
            .sortedWith(compareByDescending<DownloadedLibraryEntry> { it.addedAt }
                .thenBy { it.row.getValue("id") as String })
            .map { entry ->
                val id = entry.row.getValue("id") as String
                val cover = covers?.takeUnless { Files.isSymbolicLink(it.toPath()) }?.resolve("$id.preview")
                    ?.takeIf { it.isFile && !Files.isSymbolicLink(it.toPath()) && it.length() > 0 }
                DownloadedLibraryEntry(
                    entry.row + mapOf(
                        "cover" to cover?.absolutePath.orEmpty(),
                        "resolution" to downloadFolder?.resolution(id).orEmpty(),
                    ),
                    entry.addedAt,
                )
            }
    }

    fun list() = orderedEntries().map { it.row }

    fun share(context: Context, path: String): Pair<Uri, String> {
        if (path.startsWith("content://")) {
            return downloadFolder?.requireVideo(path) ?: throw UserFailure("找不到本地视频文件")
        }
        val file = requireVideo(path)
        return FileProvider.getUriForFile(context, "${context.packageName}.files", file) to videoMime(file.extension)
    }

    fun requireVideo(path: String): File {
        val id = File(path).parentFile?.name.orEmpty()
        if (!validId(id)) throw UserFailure("工坊 ID 无效")
        return roots.firstNotNullOfOrNull { movie(it.resolve(id))?.takeIf { file -> file.absolutePath == path } }
            ?: throw UserFailure("找不到本地视频文件")
    }

    internal fun wallpaperUri(id: String, path: String): Uri {
        if (!validId(id)) throw UserFailure("工坊 ID 无效")
        if (path.startsWith("content://")) {
            val found = downloadFolder?.list()?.any { it["id"] == id && it["path"] == path } == true
            if (!found) throw UserFailure("找不到本地视频文件")
            downloadFolder.requireVideo(path)
            return Uri.parse(path)
        }
        val filePath = if (path.startsWith("file://")) Uri.parse(path).path.orEmpty() else path
        val file = requireVideo(filePath)
        if (file.parentFile?.name != id) throw UserFailure("本地视频已变化，请刷新后重试")
        return Uri.fromFile(file)
    }

    fun delete(id: String, path: String) {
        if (!validId(id)) throw UserFailure("工坊 ID 无效")
        if (path.startsWith("content://")) {
            val folder = downloadFolder ?: throw UserFailure("找不到本地视频文件")
            folder.delete(id, path)
        } else {
            deleteFile(id, path)
        }
        synchronized(coversLock) {
            if (!contains(id) && !SceneLibrary(externalFiles, true, downloadFolder).contains(id) &&
                !WebLibrary(externalFiles, true).contains(id)) {
                covers?.takeUnless { Files.isSymbolicLink(it.toPath()) }?.resolve("$id.preview")?.delete()
                downloadFolder?.saveResolution(id, null)
            }
        }
        rebindWallpaperAfterDelete(id, path)
    }

    private fun videoSelections() = listOfNotNull(
        wallpaperStore?.get(), targets?.selected(HOME_SCREEN)?.video, targets?.selected(LOCK_SCREEN)?.video,
    )

    private fun rebindWallpaperAfterDelete(id: String, deletedPath: String) {
        val store = wallpaperStore ?: return
        if (videoSelections().none { it.id == id && it.path == deletedPath }) return
        val replacement = runCatching {
            list().firstOrNull { it["id"] == id }?.get("path") as? String
        }.getOrNull()
        if (replacement != null) store.replacePathIfMatches(id, deletedPath, replacement)
        else if (runCatching { !contains(id) }.getOrDefault(false)) store.clearIfMatches(id, deletedPath)
        else return
        targets?.update { choice ->
            val current = choice.video?.takeIf { it.id == id && it.path == deletedPath } ?: return@update choice
            WallpaperChoice(video = if (replacement == null) VideoWallpaperConfig() else current.copy(path = replacement))
        }
    }

    private fun deleteFile(id: String, path: String) {
        val video = requireVideo(path)
        val folder = video.parentFile!!
        if (folder.name != id) throw UserFailure("本地视频已变化，请刷新后重试")
        if (!video.delete()) throw UserFailure("删除视频失败，请稍后重试")
        // Only remove files written by this app, even if the user added other files.
        for (name in listOf("project.json", "title.txt")) {
            folder.resolve(name).takeIf { it.isFile }?.delete()
        }
        folder.delete()
    }

    suspend fun install(id: String, title: String, saving: suspend () -> Unit = {}, resolution: String? = null,
        write: suspend (File) -> Unit) {
        require(validId(id))
        if (contains(id)) return
        val files = externalFiles ?: throw UserFailure("外部存储不可用，请检查手机存储")
        val library = files.resolve(if (modernLayout) "视频" else "videos")
        val custom = downloadFolder?.takeIf { it.custom }
        if (custom == null && (library !in roots || !library.isDirectory && !library.mkdirs())) {
            throw UserFailure("无法创建视频目录")
        }
        val destination = library.resolve(id)
        if (custom == null && (Files.isSymbolicLink(destination.toPath()) || destination.exists() &&
            (!destination.isDirectory || extensions.any { destination.resolve("video.$it").exists() }))) {
            throw UserFailure("作品目录已存在，请检查视频文件")
        }
        val stage = requireNotNull(stage(id))
        if (Files.isSymbolicLink(stage.toPath()) || !stage.isDirectory && !stage.mkdir()) {
            throw UserFailure("无法创建下载目录")
        }
        if (stage.listFiles().orEmpty().any { Files.isSymbolicLink(it.toPath()) || !it.isFile ||
            it.name !in setOf("project.json", "title.txt") && !(it.nameWithoutExtension == "video" && it.extension in extensions) }) {
            throw UserFailure("下载目录有未知文件")
        }
        stage.resolve("title.txt").writeText(title)
        write(stage)
        if (custom != null) {
            val source = stage.listFiles()?.singleOrNull {
                it.nameWithoutExtension == "video" && it.extension in extensions && it.isFile && it.length() > 0
            } ?: throw UserFailure("找不到已校验的视频文件")
            saving()
            custom.save(id, title, source)
            runCatching { discard(id) }.onFailure { AppLog.record(Event.REMOVE, it) }
        } else if (destination.isDirectory) {
            // A previous deletion may have left unrelated files. Publish the video last.
            val staged = stage.listFiles()!!.sortedBy { it.nameWithoutExtension == "video" }.filter { file ->
                val existing = destination.resolve(file.name)
                if (!existing.exists() && !Files.isSymbolicLink(existing.toPath())) return@filter true
                // A force-stop may have committed metadata before the final video move.
                if (file.nameWithoutExtension == "video" || !existing.isFile || Files.isSymbolicLink(existing.toPath()) ||
                    existing.length() != file.length() || !existing.readBytes().contentEquals(file.readBytes())) {
                    throw UserFailure("作品目录有同名文件")
                }
                false
            }
            val moved = mutableListOf<File>()
            try {
                for (file in staged) {
                    Files.move(file.toPath(), destination.resolve(file.name).toPath())
                    moved.add(file)
                }
            } catch (e: Exception) {
                for (file in moved) destination.resolve(file.name).renameTo(file)
                throw e
            }
            runCatching { discard(id) }.onFailure { AppLog.record(Event.REMOVE, it) }
        } else if (!stage.renameTo(destination)) {
            throw UserFailure("无法保存作品，请检查剩余空间")
        }
        if (custom == null) DownloadOrder.mark(destination)
        downloadFolder?.saveResolution(id, resolution)
    }
}

class FileIntegrity(private val size:Long, private val hash:ByteArray) {
    private val digest = MessageDigest.getInstance("SHA-1")
    var written = 0L
        private set
    fun accept(offset:Long, bytes:ByteArray, count: Int = bytes.size) {
        if(offset != written || count > size - offset) throw UserFailure("作品数据块不连续")
        digest.update(bytes, 0, count)
        written += count
    }
    fun finish() {
        if(written != size || !MessageDigest.isEqual(digest.digest(),hash)) throw UserFailure("文件校验不通过，请重新下载")
    }
}
