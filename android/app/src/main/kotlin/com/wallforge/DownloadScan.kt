package com.wallforge

import android.content.Context
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import java.io.File
import java.io.IOException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.ensureActive
import kotlin.coroutines.coroutineContext

private val savedName = Regex("""(.+) \[([1-9][0-9]{0,18})]\.([a-zA-Z0-9]+)""")
private val savedWebDirectoryName = Regex("""(.+) \[([1-9][0-9]{0,18})]""")

internal fun scannedId(type: String, name: String, size: Long): String? {
    if (size <= 0) return null
    val (title, id, extension) = savedName.matchEntire(name)?.destructured ?: return null
    if (!validScannedTitle(title) || !VideoLibrary.validId(id)) return null
    val supported = when (type) {
        "video" -> extension.lowercase() in VideoLibrary.extensions
        "scene" -> extension.equals("mpkg", true)
        else -> false
    }
    return id.takeIf { supported }
}

internal data class ScannedWebDirectory(val id: String, val title: String)

internal fun scannedWebDirectory(name: String): ScannedWebDirectory? {
    if (name.startsWith('.')) return null
    val (title, id) = savedWebDirectoryName.matchEntire(name)?.destructured ?: return null
    if (!validScannedTitle(title) || !VideoLibrary.validId(id)) return null
    return ScannedWebDirectory(id, title)
}

private fun validScannedTitle(title: String) =
    title.length <= downloadTitleLimit && title.trim() == title && !title.startsWith('.') &&
        !invalidDownloadChars.containsMatchIn(title)

internal fun webMirrorRelativePath(parent: String, name: String): String? {
    if (parent.isEmpty() && WebPaths.isTitle(name)) return null
    require(name.isNotBlank() && name != "." && name != ".." && '/' !in name && '\\' !in name &&
        '\u0000' !in name) { "Invalid web mirror path" }
    val path = if (parent.isEmpty()) name else "$parent/$name"
    return PkgArchive.validatePath(path)
}

internal data class DocumentKey(val authority: String?, val documentId: String)

private fun Uri.documentKey() = DocumentKey(authority, DocumentsContract.getDocumentId(this))

internal data class ScannedFile(
    val type: String,
    val id: String,
    val uri: String,
    val modified: Long,
    val document: DocumentKey,
    val title: String? = null,
    val displayName: String? = null,
)

internal fun uniqueDownloads(
    files: List<ScannedFile>, registered: Set<DocumentKey>, existing: (String) -> Boolean,
): List<ScannedFile> {
    val counts = files.groupingBy { it.document }.eachCount()
    return files.groupBy { it.id }.values.mapNotNull { group ->
        group.singleOrNull()?.takeIf { counts[it.document] == 1 && it.document !in registered && !existing(it.id) }
    }
}

internal data class WebRestoreResult(val restored: Int, val failed: Int)

internal fun completedScanCount(localCount: Int, web: WebRestoreResult): Int {
    if (localCount == 0 && web.restored == 0 && web.failed > 0) {
        throw UserFailure("网页镜像恢复失败，请检查文件夹权限或可用空间")
    }
    return localCount + web.restored
}

internal suspend fun restoreWebMirrorsBestEffort(
    files: List<ScannedFile>,
    ensureLocation: () -> Unit,
    restore: suspend (ScannedFile) -> Unit,
    register: (ScannedFile) -> Unit,
    onFailure: (ScannedFile, Exception) -> Unit,
): WebRestoreResult {
    var restored = 0
    var failed = 0
    for (file in files) {
        coroutineContext.ensureActive()
        try {
            restore(file)
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            failed++
            onFailure(file, error)
            continue
        }
        ensureLocation()
        register(file)
        restored++
    }
    return WebRestoreResult(restored, failed)
}

private data class ChildDocument(
    val uri: Uri,
    val name: String,
    val mime: String,
    val size: Long,
    val modified: Long,
)

private fun children(context: Context, parent: Uri): List<ChildDocument> {
    val list = DocumentsContract.buildChildDocumentsUriUsingTree(parent, DocumentsContract.getDocumentId(parent))
    val columns = arrayOf(
        Document.COLUMN_DOCUMENT_ID,
        Document.COLUMN_DISPLAY_NAME,
        Document.COLUMN_MIME_TYPE,
        Document.COLUMN_SIZE,
        Document.COLUMN_LAST_MODIFIED,
    )
    val cursor = context.contentResolver.query(list, columns, null, null, null)
        ?: throw UserFailure("无法读取网页镜像目录")
    return cursor.use {
        if (it.extras.getBoolean(DocumentsContract.EXTRA_LOADING) ||
            it.extras.containsKey(DocumentsContract.EXTRA_ERROR)) {
            throw UserFailure("未能完整读取网页镜像，请稍后重试")
        }
        buildList {
            while (it.moveToNext()) {
                if (it.isNull(0) || it.isNull(2)) continue
                val document = DocumentsContract.buildDocumentUriUsingTree(parent, it.getString(0))
                add(
                    ChildDocument(
                        document,
                        it.getString(1).orEmpty(),
                        it.getString(2),
                        if (it.isNull(3)) -1 else it.getLong(3),
                        if (it.isNull(4)) 0 else it.getLong(4),
                    ),
                )
            }
        }
    }
}

private suspend fun copyDocumentTree(context: Context, source: Uri, target: File) {
    val visited = mutableSetOf<DocumentKey>()
    suspend fun copyChildren(sourceDirectory: Uri, destination: File, relativeParent: String) {
        val parentKey = sourceDirectory.documentKey()
        if (!visited.add(parentKey)) throw UserFailure("网页镜像目录结构无效")
        for (child in children(context, sourceDirectory)) {
            coroutineContext.ensureActive()
            val relative = webMirrorRelativePath(relativeParent, child.name) ?: continue
            val destinationFile = WebPaths.resolve(target, relative)
            if (destinationFile.exists()) throw UserFailure("网页镜像包含重复路径")
            if (child.mime == Document.MIME_TYPE_DIR) {
                if (!destinationFile.mkdirs()) throw IOException("Unable to create mirror directory")
                copyChildren(child.uri, destinationFile, relative)
            } else {
                if (!destinationFile.parentFile!!.isDirectory && !destinationFile.parentFile!!.mkdirs()) {
                    throw IOException("Unable to create mirror directory")
                }
                WebPaths.resolve(target, relative)
                context.contentResolver.openInputStream(child.uri)?.use { input ->
                    destinationFile.outputStream().buffered().use { output ->
                        val buffer = ByteArray(128 * 1024)
                        while (true) {
                            coroutineContext.ensureActive()
                            val read = input.read(buffer)
                            if (read < 0) break
                            output.write(buffer, 0, read)
                        }
                    }
                } ?: throw IOException("Unable to read mirror file")
            }
        }
    }

    if (!target.isDirectory) throw UserFailure("网页镜像目录无效")
    copyChildren(source, target, "")
}

internal suspend fun scanDownloads(context: Context, queued: Set<String>): Int {
    val folder = DownloadFolder(context)
    if (!folder.custom) throw UserFailure("请先选择原下载位置")
    val directories = mutableMapOf(
        "video" to (folder.categoryDirectory("video") ?: throw UserFailure("下载目录不可用，请重新选择")),
        "scene" to (folder.categoryDirectory("scene") ?: throw UserFailure("下载目录不可用，请重新选择")),
    )
    folder.categoryDirectory("web")?.let { directories["web"] = it }
    val prefs = context.getSharedPreferences("download_folder", Context.MODE_PRIVATE)
    val files = mutableListOf<ScannedFile>()
    try {
        for ((type, parent) in directories) {
            for (child in children(context, parent)) {
                if (type == "web") {
                    if (child.mime != Document.MIME_TYPE_DIR) continue
                    val mirror = scannedWebDirectory(child.name) ?: continue
                    files.add(
                        ScannedFile(
                            type, mirror.id, child.uri.toString(),
                            DownloadOrder.timestamp(0, child.modified), child.uri.documentKey(), mirror.title,
                            child.name,
                        ),
                    )
                } else {
                    if (child.mime == Document.MIME_TYPE_DIR) continue
                    val id = scannedId(type, child.name, child.size) ?: continue
                    files.add(
                        ScannedFile(
                            type, id, child.uri.toString(), DownloadOrder.timestamp(0, child.modified),
                            child.uri.documentKey(),
                        ),
                    )
                }
            }
        }
    } catch (error: CancellationException) {
        throw error
    } catch (error: UserFailure) {
        throw error
    } catch (_: Exception) {
        throw UserFailure("无法扫描下载目录，请检查授权或重新选择文件夹")
    }
    val videos = VideoLibrary(context)
    val scenes = SceneLibrary(context)
    val web = WebLibrary(context)
    val registered = prefs.all.mapNotNullTo(mutableSetOf()) { (key, value) ->
        if (value is String && key.substringBefore(':') in setOf("video", "scene", "web")) {
            Uri.parse(value).documentKey()
        } else null
    }
    val fresh = uniqueDownloads(files, registered) { id ->
        id in queued || prefs.contains("video:$id") || prefs.contains("scene:$id") || prefs.contains("web:$id") ||
            videos.contains(id) || scenes.contains(id) || web.contains(id)
    }
    fun ensureDownloadLocation() {
        if (directories.any { (type, uri) -> folder.categoryDirectory(type) != uri }) {
            throw UserFailure("下载位置已变化，请重新扫描")
        }
    }
    ensureDownloadLocation()
    if (fresh.isEmpty()) return 0

    val localFiles = fresh.filter { it.type != "web" }
    if (localFiles.isNotEmpty()) {
        ensureDownloadLocation()
        val editor = prefs.edit()
        for (file in localFiles) {
            val key = "${file.type}:${file.id}"
            editor.putString(key, file.uri).putLong("addedAt:$key", file.modified)
        }
        if (!editor.commit()) throw UserFailure("无法保存扫描结果，请检查可用空间")
    }

    val webFiles = fresh.filter { it.type == "web" }
    val webResult = restoreWebMirrorsBestEffort(
        files = webFiles,
        ensureLocation = ::ensureDownloadLocation,
        restore = { file ->
            web.restoreMirror(file.id, file.title ?: throw UserFailure("网页镜像标题无效")) { target ->
                copyDocumentTree(context, Uri.parse(file.uri), target)
            }
            if (!web.contains(file.id)) throw UserFailure("网页镜像缺少有效入口")
        },
        register = { file ->
            val key = "web:${file.id}"
            if (!prefs.edit().putString(key, file.uri)
                    .putString("name:$key", file.displayName ?: "${file.title} [${file.id}]")
                    .putLong("addedAt:$key", file.modified).commit()) {
                throw UserFailure("无法保存扫描结果，请检查可用空间")
            }
        },
        onFailure = { _, error -> AppLog.record(Event.DOWNLOAD_SCAN, error) },
    )
    return completedScanCount(localFiles.size, webResult)
}
