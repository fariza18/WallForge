package com.wallforge

import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.nio.file.Files
import java.util.UUID
import kotlinx.coroutines.ensureActive
import kotlin.coroutines.coroutineContext

internal const val videoFolder = "WallForgeFile"

internal fun displayFolderPath(storageId: String?, displayName: String): String {
    val base = if (storageId != null && ':' in storageId) {
        val volume = storageId.substringBefore(':')
        val path = storageId.substringAfter(':').trim('/')
        listOfNotNull(volume.takeUnless { it == "primary" }, path).joinToString("/").trim('/')
    } else displayName.trim('/')
    return "/" + listOf(base, videoFolder.takeUnless { displayName == videoFolder }.orEmpty())
        .filter { it.isNotEmpty() }.joinToString("/")
}

internal fun downloadFileName(title: String, id: String, extension: String): String {
    val clean = title.replace(Regex("[\\p{Cc}\\p{Cf}<>:\"/\\\\|?*]"), "_")
        .trim().trim('.').trim().take(55).removeSuffixHighSurrogate().trimEnd()
    val fallback = if (extension.equals("mpkg", true)) "工坊场景" else "工坊视频"
    return "${clean.ifEmpty { fallback }} [$id].$extension"
}

private fun String.removeSuffixHighSurrogate() = if (lastOrNull()?.isHighSurrogate() == true) dropLast(1) else this

internal fun videoMime(extension: String) = when (extension.lowercase()) {
    "mp4", "m4v" -> "video/mp4"
    "webm" -> "video/webm"
    "mkv" -> "video/x-matroska"
    "mov" -> "video/quicktime"
    else -> "video/*"
}

internal class DownloadFolder(context: Context) : SceneDownloads, WebDownloads {
    init {
        runCatching { DownloadLayout.ensure(context) }.onFailure { AppLog.record(Event.FOLDER, it) }
    }
    private val preferences = context.getSharedPreferences("download_folder", Context.MODE_PRIVATE)
    private val resolver = context.contentResolver
    private val appContext = context.applicationContext
    private val externalFiles = appContext.getExternalFilesDir(null)
    private val selected get() = preferences.getString("selected", null)?.let(Uri::parse)
    override val custom get() = selected != null

    private data class DocumentInfo(
        val name: String,
        val mime: String,
        val flags: Long,
        val size: Long,
        val lastModified: Long?,
    )

    private fun document(tree: Uri) = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))

    private fun info(uri: Uri): DocumentInfo? = try {
        resolver.query(uri, arrayOf(
            Document.COLUMN_DISPLAY_NAME,
            Document.COLUMN_MIME_TYPE,
            Document.COLUMN_FLAGS,
            Document.COLUMN_SIZE,
            Document.COLUMN_LAST_MODIFIED,
        ), null, null, null)?.use { cursor ->
            if (!cursor.moveToFirst()) null else DocumentInfo(
                cursor.getString(0).orEmpty(), cursor.getString(1).orEmpty(), cursor.getLong(2),
                if (cursor.isNull(3)) -1 else cursor.getLong(3),
                cursor.getColumnIndex(Document.COLUMN_LAST_MODIFIED).takeIf { it >= 0 && !cursor.isNull(it) }
                    ?.let(cursor::getLong),
            )
        }
    } catch (_: SecurityException) { null } catch (_: IllegalArgumentException) { null } catch (_: FileNotFoundException) { null }

    fun name(): String? = preferences.getString("path", null)

    fun restore() {
        val tree = selected ?: return
        val root = selectedRoot() ?: directory ?: return
        if (!preferences.contains("createdRoot") && preferences.contains("created")) {
            preferences.edit()
                .putBoolean("createdRoot", preferences.getBoolean("created", false))
                .remove("created")
                .apply()
        }
        val created = mutableSetOf<String>()
        val categories = DownloadLayout.folders.associate { category ->
            val existing = childrenByName(root, category)
            category to (existing ?: DocumentsContract.createDocument(
                resolver, root, Document.MIME_TYPE_DIR, category,
            )?.also { created.add(category) } ?: throw IOException())
        }
        val editor = preferences.edit()
            .putString("root", root.toString())
            .putString("directory", categories.getValue("视频").toString())
            .putString("directory:video", categories.getValue("视频").toString())
            .putString("directory:scene", categories.getValue("场景").toString())
            .putString("directory:web", categories.getValue("网页").toString())
            .putString("selected", tree.toString())
        created.forEach { editor.putString("created:$it", categories.getValue(it).toString()) }
        editor.apply()
        runCatching { rescan() }.onFailure { AppLog.record(Event.FOLDER, it) }
    }

    fun resolution(id: String) = preferences.getString("resolution:$id", null)

    fun saveResolution(id: String, label: String?) {
        preferences.edit().putString("resolution:$id", label).apply()
    }

    private fun addedAt(type: String, id: String, lastModified: Long?): Long =
        DownloadOrder.timestamp(preferences.getLong("addedAt:$type:$id", 0L), lastModified)

    private fun markAdded(type: String, id: String) {
        preferences.edit().putLong("addedAt:$type:$id", System.currentTimeMillis()).apply()
    }

    private val directory get() = categoryDirectory("video")

    private fun categoryDirectory(type: String) =
        preferences.getString("directory:$type", null)?.let(Uri::parse)
            ?: if (type == "video") preferences.getString("directory", null)?.let(Uri::parse) else null

    private fun selectedRoot() = preferences.getString("root", null)?.let(Uri::parse)

    private fun children(parent: Uri, findFolder: Boolean): Uri? {
        val list = DocumentsContract.buildChildDocumentsUriUsingTree(parent, DocumentsContract.getDocumentId(parent))
        val columns = arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME)
        val cursor = resolver.query(list, columns, null, null, null) ?: throw IOException()
        cursor.use {
            if (it.extras.getBoolean(DocumentsContract.EXTRA_LOADING) ||
                it.extras.containsKey(DocumentsContract.EXTRA_ERROR)) throw IOException()
            while (it.moveToNext()) {
                if (!findFolder || it.getString(1) == videoFolder) {
                    return DocumentsContract.buildDocumentUriUsingTree(parent, it.getString(0))
                }
            }
        }
        return null
    }

    private fun canCreate(directory: Uri): Boolean = info(directory)?.let {
        it.mime == Document.MIME_TYPE_DIR && it.flags and Document.FLAG_DIR_SUPPORTS_CREATE.toLong() != 0L
            && it.name in setOf(videoFolder, "视频", "场景", "网页")
    } == true

    fun select(tree: Uri) {
        if (tree.scheme != ContentResolver.SCHEME_CONTENT || !DocumentsContract.isTreeUri(tree)) {
            throw UserFailure("所选文件夹不可写，请换一个文件夹")
        }
        val parent = document(tree)
        val name = info(parent)?.takeIf { it.mime == Document.MIME_TYPE_DIR }?.name
            ?: throw UserFailure("无法读取所选文件夹")
        try {
            resolver.takePersistableUriPermission(tree, grantFlags)
        } catch (_: SecurityException) {
            throw UserFailure("无法保留文件夹权限，请重新选择")
        }
        try {
            val existingRoot = if (name == videoFolder) parent else children(parent, findFolder = true)
            val root = existingRoot
                    ?: DocumentsContract.createDocument(resolver, parent, Document.MIME_TYPE_DIR, videoFolder)
                ?: throw UserFailure("无法创建 $videoFolder 文件夹")
            val createdCategories = mutableSetOf<String>()
            val categories = DownloadLayout.folders.associate { category ->
                val existing = childrenByName(root, category)
                (category to (existing ?: DocumentsContract.createDocument(
                    resolver, root, Document.MIME_TYPE_DIR, category,
                )?.also { createdCategories.add(category) } ?: throw UserFailure("无法创建 $category 文件夹")))
            }
            val target = categories.getValue("视频")
            if (categories.any { (category, uri) ->
                    info(uri)?.name != category || !canCreate(uri)
                }) throw UserFailure("下载位置的分类目录不可写，请换一个文件夹")
            val storageId = DocumentsContract.getTreeDocumentId(tree).takeIf {
                tree.authority == "com.android.externalstorage.documents"
            }
            change(tree, root, categories, displayFolderPath(storageId, name),
                createdRoot = existingRoot == null, createdCategories = createdCategories)
            runCatching { rescan() }.onFailure { AppLog.record(Event.FOLDER, it) }
        } catch (error: Exception) {
            releaseIfUnused(tree)
            throw error as? UserFailure ?: UserFailure("无法设置下载文件夹，请检查目录权限")
        }
    }

    private fun childrenByName(parent: Uri, name: String): Uri? {
        val list = DocumentsContract.buildChildDocumentsUriUsingTree(parent, DocumentsContract.getDocumentId(parent))
        resolver.query(list, arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME), null, null, null)
            ?.use { cursor ->
                while (cursor.moveToNext()) {
                    if (cursor.getString(1) == name) {
                        return DocumentsContract.buildDocumentUriUsingTree(parent, cursor.getString(0))
                    }
                }
            }
        return null
    }

    fun reset() = change(null, null, emptyMap(), null, createdRoot = false)

    private fun change(
        tree: Uri?,
        root: Uri?,
        categories: Map<String, Uri>,
        path: String?,
        createdRoot: Boolean,
        createdCategories: Set<String> = emptySet(),
    ) {
        val previous = selected
        val oldRoot = selectedRoot()
        val oldDirectories = DownloadLayout.folders.mapNotNull { name ->
            preferences.getString("created:$name", null)?.let { name to Uri.parse(it) }
        }.toMap()
        val oldCreatedRoot = preferences.getBoolean("createdRoot", false)
        val sameRoot = oldRoot != null && root != null && sameDocument(oldRoot, root)
        val editor = preferences.edit().putString("selected", tree?.toString())
            .putString("root", root?.toString())
            .putString("directory", categories["视频"]?.toString())
            .putString("directory:video", categories["视频"]?.toString())
            .putString("directory:scene", categories["场景"]?.toString())
            .putString("directory:web", categories["网页"]?.toString())
            .putString("path", path)
            .putBoolean("createdRoot", createdRoot || sameRoot && oldCreatedRoot)
        for (name in DownloadLayout.folders) {
            val uri = categories[name]
            val stillOwned = sameRoot && uri != null && oldDirectories[name]?.let { sameDocument(it, uri) } == true
            if (stillOwned || name in createdCategories) editor.putString("created:$name", uri.toString())
            else editor.remove("created:$name")
        }
        editor.apply()
        if (!sameRoot && previous != null) {
            oldDirectories.forEach { (name, uri) -> deleteIfEmptyDirectory(uri, name) }
            if (oldCreatedRoot) oldRoot?.let { deleteIfEmptyDirectory(it, videoFolder) }
        }
        previous?.let(::releaseIfUnused)
    }

    private fun sameDocument(a: Uri, b: Uri) =
        a.authority == b.authority && DocumentsContract.getDocumentId(a) == DocumentsContract.getDocumentId(b)

    private fun deleteIfEmptyDirectory(uri: Uri, expectedName: String) {
        runCatching {
            val entry = info(uri) ?: return
            if (entry.name == expectedName && entry.mime == Document.MIME_TYPE_DIR &&
                entry.flags and Document.FLAG_SUPPORTS_DELETE.toLong() != 0L &&
                children(uri, findFolder = false) == null) deleteDocument(uri)
        }.onFailure { AppLog.record(Event.FOLDER, it) }
    }

    private fun releaseIfUnused(tree: Uri) {
        if (selected == tree || preferences.all.any { (key, value) ->
            (key.startsWith("video:") || key.startsWith("scene:") || key.startsWith("web:") ||
                key.startsWith("pending:") || key.startsWith("pendingDir:") || key.startsWith("pendingWeb:")) &&
                value is String && sameTree(tree, Uri.parse(value))
        }) return
        try {
            resolver.releasePersistableUriPermission(tree, grantFlags)
        } catch (_: SecurityException) {
            // Android may already have revoked access to a removed folder.
        }
    }

    private fun sameTree(a: Uri, b: Uri) = a.authority == b.authority &&
        DocumentsContract.getTreeDocumentId(a) == DocumentsContract.getTreeDocumentId(b)

    private fun forgetDocument(key: String, uri: Uri) {
        val editor = preferences.edit().remove(key).remove("name:$key")
        val (type, id) = key.split(':', limit = 2).let { parts ->
            (parts.firstOrNull().orEmpty()) to parts.getOrNull(1).orEmpty()
        }
        if (type in setOf("video", "scene", "web") && id.isNotEmpty()) {
            editor.remove("addedAt:$type:$id")
        }
        editor.apply()
        resolver.persistedUriPermissions.firstOrNull { DocumentsContract.isTreeUri(it.uri) && sameTree(it.uri, uri) }
            ?.uri?.let(::releaseIfUnused)
    }

    private fun entries() = preferences.all.mapNotNull { (key, value) ->
        if (key.startsWith("video:") && value is String) key.removePrefix("video:") to Uri.parse(value) else null
    }

    private fun listDocuments(parent: Uri): List<Pair<Uri, DocumentInfo>>? {
        val list = DocumentsContract.buildChildDocumentsUriUsingTree(parent, DocumentsContract.getDocumentId(parent))
        val columns = arrayOf(
            Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE,
            Document.COLUMN_SIZE, Document.COLUMN_LAST_MODIFIED,
        )
        return try {
            resolver.query(list, columns, null, null, null)?.use { cursor ->
                if (cursor.extras.getBoolean(DocumentsContract.EXTRA_LOADING) ||
                    cursor.extras.containsKey(DocumentsContract.EXTRA_ERROR)) return null
                val result = ArrayList<Pair<Uri, DocumentInfo>>()
                val modifiedColumn = cursor.getColumnIndex(Document.COLUMN_LAST_MODIFIED)
                while (cursor.moveToNext()) {
                    val documentId = cursor.getString(0) ?: continue
                    val name = cursor.getString(1) ?: continue
                    val modified = modifiedColumn.takeIf { it >= 0 && !cursor.isNull(it) }?.let(cursor::getLong)
                    val uri = DocumentsContract.buildDocumentUriUsingTree(parent, documentId)
                    result += uri to DocumentInfo(
                        name, cursor.getString(2).orEmpty(), 0L,
                        if (cursor.isNull(3)) -1L else cursor.getLong(3), modified,
                    )
                }
                result
            }
        } catch (_: SecurityException) { null } catch (_: IllegalArgumentException) { null } catch (_: FileNotFoundException) { null }
    }

    // 下载文件名由 downloadFileName() 生成：「标题 [作品ID].扩展名」。
    private fun workshopIdFromName(name: String, extensions: Set<String>?): String? {
        val dot = name.lastIndexOf('.')
        val hasExtension = dot > 0
        if (extensions != null) {
            if (!hasExtension || name.substring(dot + 1).lowercase() !in extensions) return null
        } else if (hasExtension) return null
        return workshopIdFromStem(if (hasExtension) name.substring(0, dot) else name)
    }

    // 网页壁纸的镜像目录名为「标题 [作品ID]」（标题里可能带点，不按扩展名处理）。
    private fun workshopIdFromStem(stem: String): String? {
        if (!stem.endsWith("]")) return null
        val open = stem.lastIndexOf(" [")
        if (open <= 0) return null
        return stem.substring(open + 2, stem.length - 1).takeIf { VideoLibrary.validId(it) }
    }

    /**
     * 扫描自定义下载目录，把目录里已存在但索引里没有的作品（例如卸载重装后遗留的文件）按文件名
     * 重新登记到本地库：视频与场景重建索引；网页壁纸把镜像目录复制回应用私有目录后再登记。
     * 只补充缺失或已失效的条目，不改动有效条目，也不修改或删除用户目录里的文件。
     * @return 新登记的作品数量
     */
    fun rescan(): Int {
        if (!custom) return 0
        var adopted = 0
        for ((type, extensions) in listOf("video" to VideoLibrary.extensions, "scene" to setOf("mpkg"))) {
            val directory = categoryDirectory(type) ?: continue
            val documents = listDocuments(directory) ?: continue
            val candidates = mutableMapOf<String, Pair<Uri, DocumentInfo>>()
            for ((uri, entry) in documents) {
                if (entry.name.startsWith(".") || entry.mime == Document.MIME_TYPE_DIR || entry.size <= 0) continue
                val id = workshopIdFromName(entry.name, extensions) ?: continue
                val current = candidates[id]
                if (current == null || (entry.lastModified ?: 0L) > (current.second.lastModified ?: 0L)) {
                    candidates[id] = uri to entry
                }
            }
            for ((id, candidate) in candidates) {
                val (uri, entry) = candidate
                val existing = preferences.getString("$type:$id", null)?.let(Uri::parse)
                if (existing != null && (sameDocument(existing, uri) || info(existing) != null)) continue
                val editor = preferences.edit().putString("$type:$id", uri.toString())
                if (preferences.getLong("addedAt:$type:$id", 0L) <= 0L) {
                    editor.putLong("addedAt:$type:$id", DownloadOrder.timestamp(0L, entry.lastModified))
                }
                if (editor.commit()) adopted++
            }
        }
        adopted += rescanWeb()
        return adopted
    }

    // 网页壁纸的本地库只读取应用私有目录，镜像目录只作备份；这里把遗留镜像复制回去并登记索引。
    private fun rescanWeb(): Int {
        val directory = categoryDirectory("web") ?: return 0
        val documents = listDocuments(directory) ?: return 0
        val candidates = mutableMapOf<String, Pair<Uri, DocumentInfo>>()
        for ((uri, entry) in documents) {
            if (entry.name.startsWith(".") || entry.mime != Document.MIME_TYPE_DIR) continue
            val id = workshopIdFromStem(entry.name) ?: continue
            val current = candidates[id]
            if (current == null || (entry.lastModified ?: 0L) > (current.second.lastModified ?: 0L)) {
                candidates[id] = uri to entry
            }
        }
        var adopted = 0
        val web = WebLibrary(appContext)
        for ((id, candidate) in candidates) {
            val (uri, entry) = candidate
            val indexed = preferences.getString("web:$id", null)?.let(Uri::parse)?.let { sameDocument(it, uri) } == true
            if (indexed && web.contains(id)) continue
            try {
                if (!web.contains(id) && !restoreWebMirror(id, entry.name, uri)) continue
                val editor = preferences.edit()
                    .putString("web:$id", uri.toString())
                    .putString("name:web:$id", entry.name)
                if (preferences.getLong("addedAt:web:$id", 0L) <= 0L) {
                    editor.putLong("addedAt:web:$id", DownloadOrder.timestamp(0L, entry.lastModified))
                }
                if (editor.commit()) adopted++
            } catch (error: Exception) {
                AppLog.record(Event.FOLDER, error)
            }
        }
        return adopted
    }

    private fun restoreWebMirror(id: String, name: String, source: Uri): Boolean {
        val base = externalFiles?.resolve("网页") ?: return false
        if (Files.isSymbolicLink(base.toPath())) return false
        if (!base.isDirectory && !base.mkdirs()) return false
        val target = base.resolve(id)
        if (Files.isSymbolicLink(target.toPath())) return false
        if (target.exists() && !target.deleteRecursively()) return false
        if (!target.mkdirs()) return false
        try {
            copyMirror(source, target, "")
            val title = name.substringBeforeLast(" [").trim()
            if (title.isNotEmpty()) File(target, WebPaths.TITLE_FILE).writeText(title)
            if (!WebLibrary(appContext).contains(id)) {
                target.deleteRecursively()
                return false
            }
            return true
        } catch (error: Exception) {
            target.deleteRecursively()
            throw error
        }
    }

    private fun copyMirror(source: Uri, targetRoot: File, relative: String) {
        val children = listDocuments(source) ?: throw IOException("无法读取网页镜像")
        for ((uri, entry) in children) {
            if (relative.isEmpty() && entry.name == WebPaths.TITLE_FILE) continue
            val child = if (relative.isEmpty()) entry.name else "$relative/${entry.name}"
            val resolved = try {
                WebPaths.resolve(targetRoot, child)
            } catch (_: IllegalArgumentException) {
                throw IOException("网页镜像路径无效")
            }
            if (entry.mime == Document.MIME_TYPE_DIR) {
                if (!resolved.isDirectory && !resolved.mkdirs()) throw IOException()
                copyMirror(uri, targetRoot, child)
            } else {
                resolved.parentFile?.mkdirs()
                resolver.openInputStream(uri)?.use { input ->
                    resolved.outputStream().use { output -> input.copyTo(output) }
                } ?: throw IOException()
            }
        }
    }

    private fun forgetIfMissing(key: String, uri: Uri): Boolean {
        val missing = runCatching {
            resolver.query(uri, arrayOf(Document.COLUMN_DOCUMENT_ID), null, null, null)?.use {
                !it.extras.getBoolean(DocumentsContract.EXTRA_LOADING) &&
                    !it.extras.containsKey(DocumentsContract.EXTRA_ERROR) && !it.moveToFirst()
            } == true
        }.getOrElse { if (it is FileNotFoundException) false else return false } ||
            runCatching { confirmedExternalStorageMissing(uri) }.getOrDefault(false)
        if (missing) forgetDocument(key, uri)
        return missing
    }

    private fun confirmedExternalStorageMissing(uri: Uri): Boolean {
        if (uri.authority != "com.android.externalstorage.documents") return false
        val documentId = runCatching { DocumentsContract.getDocumentId(uri) }.getOrNull() ?: return false
        val treeId = runCatching { DocumentsContract.getTreeDocumentId(uri) }.getOrNull() ?: return false
        val parentId = documentId.substringBeforeLast('/', missingDelimiterValue = "")
        if (parentId.isBlank() || !(parentId == treeId || parentId.startsWith("$treeId/"))) return false
        val parent = DocumentsContract.buildDocumentUriUsingTree(uri, parentId)
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(parent, parentId)
        return resolver.query(children, arrayOf(Document.COLUMN_DOCUMENT_ID), null, null, null)?.use { cursor ->
            if (cursor.extras.getBoolean(DocumentsContract.EXTRA_LOADING) ||
                cursor.extras.containsKey(DocumentsContract.EXTRA_ERROR)) return@use false
            val target = documentId
            var found = false
            while (cursor.moveToNext()) if (cursor.getString(0) == target) found = true
            !found
        } ?: false
    }

    private fun videoInfo(uri: Uri) = info(uri)?.takeIf { it.size != 0L && it.mime != Document.MIME_TYPE_DIR }

    fun contains(id: String): Boolean {
        val raw = preferences.getString("video:$id", null) ?: return false
        val uri = Uri.parse(raw)
        if (videoInfo(uri) != null) return true
        forgetIfMissing("video:$id", uri)
        return false
    }

    internal fun listEntries(): List<DownloadedLibraryEntry> = entries().mapNotNull { (id, uri) ->
        val entry = videoInfo(uri) ?: run {
            forgetIfMissing("video:$id", uri)
            return@mapNotNull null
        }
        val title = entry.name.substringBeforeLast('.').removeSuffix(" [$id]")
        DownloadedLibraryEntry(
            mapOf("id" to id, "title" to title.ifBlank { "工坊 $id" },
                "type" to DownloadType.VIDEO.wireName,
                "path" to uri.toString(), "size" to entry.size),
            addedAt("video", id, entry.lastModified),
        )
    }.sortedWith(compareByDescending<DownloadedLibraryEntry> { it.addedAt }
        .thenBy { it.row.getValue("id") as String })

    fun list(): List<Map<String, Any>> = listEntries().map { it.row }

    fun requireVideo(path: String): Pair<Uri, String> {
        val uri = entries().firstOrNull { (_, uri) -> uri.toString() == path }?.second
            ?: throw UserFailure("找不到本地视频文件")
        val entry = videoInfo(uri) ?: throw UserFailure("找不到本地视频文件")
        return uri to videoMime(entry.name.substringAfterLast('.'))
    }

    fun delete(id: String, path: String) {
        if (preferences.getString("video:$id", null) != path) throw UserFailure("本地视频已变化，请刷新后重试")
        val (uri, _) = requireVideo(path)
        if (!deleteDocument(uri)) throw UserFailure("删除视频失败，请检查文件夹权限")
        forgetDocument("video:$id", uri)
    }

    override fun sceneEntry(id: String): DownloadedLibraryEntry? {
        if (!VideoLibrary.validId(id)) return null
        val path = preferences.getString("scene:$id", null) ?: return null
        val uri = Uri.parse(path)
        val entry = info(uri)?.takeIf {
            it.size != 0L && it.mime != Document.MIME_TYPE_DIR && it.name.endsWith(".mpkg", true)
        } ?: run {
            forgetIfMissing("scene:$id", uri)
            return null
        }
        val title = entry.name.substringBeforeLast('.').removeSuffix(" [$id]").ifBlank { "工坊 $id" }
        return DownloadedLibraryEntry(
            mapOf("id" to id, "title" to title, "type" to DownloadType.SCENE.wireName,
                "path" to path, "size" to entry.size),
            addedAt("scene", id, entry.lastModified),
        )
    }

    override fun sceneEntries(): List<DownloadedLibraryEntry> = preferences.all.keys
        .filter { it.startsWith("scene:") }.mapNotNull { sceneEntry(it.removePrefix("scene:")) }

    override fun deleteScene(id: String, path: String) {
        if (preferences.getString("scene:$id", null) != path) throw UserFailure("本地场景已变化，请刷新后重试")
        val uri = Uri.parse(path)
        if (!deleteDocument(uri)) throw UserFailure("删除场景失败，请检查文件夹权限")
        forgetDocument("scene:$id", uri)
    }

    override fun deleteWeb(id: String, title: String) {
        deletePendingWeb(id)
        val raw = preferences.getString("web:$id", null) ?: return
        val original = preferences.getString("name:web:$id", null) ?: "${safeName(title)} [$id]"
        // A failed recursive delete must never remain indexed as a complete mirror.
        if (!preferences.edit().remove("web:$id").remove("name:web:$id")
                .putString("pendingWeb:$id", raw).putString("name:pendingWeb:$id", original).commit()) {
            throw UserFailure("无法登记待删除网页，请重试")
        }
        deletePendingWeb(id)
    }

    override fun hasWebMirror(id: String): Boolean {
        val raw = preferences.getString("web:$id", null) ?: return false
        val directory = Uri.parse(raw)
        val valid = runCatching {
            val entry = info(directory)
            entry?.mime == Document.MIME_TYPE_DIR && entry.name == preferences.getString("name:web:$id", entry.name) &&
                children(directory, findFolder = false) != null
        }.getOrDefault(false)
        if (!valid) forgetIfMissing("web:$id", directory)
        return valid
    }

    private fun deletePendingWeb(id: String) {
        val key = "pendingWeb:$id"
        val raw = preferences.getString(key, null) ?: return
        try {
            cleanPending(key, raw)
        } catch (e: UserFailure) {
            throw e
        } catch (_: Exception) { throw UserFailure("删除文件失败，请检查文件夹权限") }
    }

    private fun deleteTree(directory: Uri) {
        val list = DocumentsContract.buildChildDocumentsUriUsingTree(
            directory, DocumentsContract.getDocumentId(directory),
        )
        val cursor = resolver.query(list, arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_MIME_TYPE), null, null, null)
            ?: throw IOException()
        cursor.use {
                if (it.extras.getBoolean(DocumentsContract.EXTRA_LOADING) ||
                    it.extras.containsKey(DocumentsContract.EXTRA_ERROR)) throw IOException()
                while (cursor.moveToNext()) {
                    val child = DocumentsContract.buildDocumentUriUsingTree(directory, cursor.getString(0))
                    if (cursor.getString(1) == Document.MIME_TYPE_DIR) deleteTree(child)
                    else if (!deleteDocument(child)) throw IOException()
                }
            }
        if (!deleteDocument(directory)) throw IOException()
    }

    override fun mirrorWeb(id: String, title: String, source: File) {
        val parent = categoryDirectory("web") ?: throw UserFailure("下载文件夹不可用，请重新选择")
        deletePendingWeb(id)
        // Keep a stable document URI: some providers change it during rename, breaking crash recovery.
        val temporary = DocumentsContract.createDocument(
            resolver, parent, Document.MIME_TYPE_DIR, "${safeName(title)} [$id]",
        )
            ?: throw UserFailure("无法创建网页镜像目录")
        val temporaryName = info(temporary)?.name?.takeIf { it.isNotEmpty() } ?: run {
            runCatching { deleteTree(temporary) }
            throw UserFailure("无法读取网页镜像目录")
        }
        val pendingKey = "pendingDir:${UUID.randomUUID()}:$temporaryName"
        if (!preferences.edit().putString(pendingKey, temporary.toString()).commit()) {
            deleteTree(temporary)
            throw UserFailure("无法登记网页镜像目录")
        }
        try {
            for (file in WebPaths.mirrorFiles(source)) {
                val relative = file.relativeTo(source).invariantSeparatorsPath
                val targetParent = ensureRelativeDirectory(temporary, relative.substringBeforeLast('/', ""))
                copyFile(targetParent, file.name, file)
            }
            val old = preferences.getString("web:$id", null)?.let(Uri::parse)
            val oldName = preferences.getString("name:web:$id", null) ?: "${safeName(title)} [$id]"
            if (!preferences.edit().putString("web:$id", temporary.toString())
                    .putString("name:web:$id", temporaryName).remove(pendingKey).commit()) throw IOException()
            markAdded("web", id)
            old?.takeIf { !sameDocument(it, temporary) }?.let {
                deleteIfEmptyDirectory(it, oldName)
            }
        } catch (error: Exception) {
            runCatching { deleteTree(temporary) }.onSuccess { forgetDocument(pendingKey, temporary) }
            throw error as? UserFailure ?: UserFailure("无法保存网页镜像，请检查文件夹权限")
        }
    }

    private fun ensureRelativeDirectory(root: Uri, path: String): Uri {
        if (path.isBlank()) return root
        var current = root
        for (part in path.split('/')) {
            current = childrenByName(current, part)
                ?: DocumentsContract.createDocument(resolver, current, Document.MIME_TYPE_DIR, part)
                    ?.also { requireMirrorName(part, info(it)?.name) }
                ?: throw IOException()
        }
        return current
    }

    private fun copyFile(parent: Uri, name: String, source: File) {
        val target = createMirrorFile(
            name,
            create = { mime, label -> DocumentsContract.createDocument(resolver, parent, mime, label) },
            displayName = { info(it)?.name },
            rename = { uri, label ->
                if (childrenByName(parent, label) != null) throw IOException()
                DocumentsContract.renameDocument(resolver, uri, label)
            },
        )
        resolver.openOutputStream(target, "w")?.use { output ->
            source.inputStream().buffered().use { it.copyTo(output) }
        } ?: throw IOException()
    }

    private fun safeName(value: String) = value.replace(Regex("[\\p{Cc}\\p{Cf}<>:\"/\\\\|?*]"), "_")
        .trim().trim('.').take(55).removeSuffixHighSurrogate().trimEnd().ifBlank { "工坊" }

    private fun deleteDocument(uri: Uri) = try {
        DocumentsContract.deleteDocument(resolver, uri)
    } catch (_: Exception) { false }

    // The process can be stopped while copying a large video. Never scan the user's folder.
    fun recoverPendingCopies() {
        for ((key, value) in preferences.all) {
            if (!(key.startsWith("pending:") || key.startsWith("pendingDir:") ||
                    key.startsWith("pendingWeb:")) || value !is String) continue
            runCatching { cleanPending(key, value) }.onFailure { AppLog.write(Diagnostic(Event.REMOVE, Fault.STORAGE)) }
        }
    }

    private fun cleanPending(key: String, raw: String) {
        val uri = Uri.parse(raw)
        if (preferences.all.any { (k, v) ->
            v == raw && (k.startsWith("video:") || k.startsWith("scene:") || k.startsWith("web:"))
        }) return forgetDocument(key, uri)
        val entry = info(uri)
        if (entry == null && forgetIfMissing(key, uri)) return
        if (entry == null || entry.name.isEmpty() || entry.mime.isEmpty()) {
            throw UserFailure("暂时无法访问下载文件夹，请稍后重试")
        }
        val folder = entry.mime == Document.MIME_TYPE_DIR
        if (pendingCopyCanBeDeleted(key, entry.name, folder, preferences.getString("name:$key", null))) {
            if (folder) deleteTree(uri) else if (!deleteDocument(uri)) throw IOException()
        }
        forgetDocument(key, uri)
    }

    suspend fun save(id: String, title: String, source: File) =
        saveFile("video", id, title, source, source.extension)

    override suspend fun saveScene(id: String, title: String, source: File) =
        saveFile("scene", id, title, source, "mpkg")

    fun requireWritable(type: DownloadType) {
        if (!custom) return
        if (categoryDirectory(type.wireName)?.let(::canCreate) != true) {
            throw UserFailure("下载文件夹不可写，请重新选择")
        }
    }

    private suspend fun saveFile(type: String, id: String, title: String, source: File, extension: String) {
        val target = categoryDirectory(type)?.takeIf(::canCreate) ?: throw UserFailure("下载文件夹不可用，请重新选择")
        val label = if (type == "scene") "场景" else "视频"
        val old = preferences.getString("$type:$id", null)?.let(Uri::parse)
        var pending: Uri? = null
        val nonce = UUID.randomUUID()
        val tempName = ".wallforge-$nonce.partial"
        var pendingKey = "pending:$tempName"
        try {
            val writing = DocumentsContract.createDocument(resolver, target, "application/octet-stream", tempName)
                ?: throw IOException()
            pending = writing
            info(writing)?.name?.takeIf { nonce.toString() in it }?.let { pendingKey = "pending:$it" }
            if (!preferences.edit().putString(pendingKey, writing.toString()).commit()) throw IOException()
            val output = resolver.openOutputStream(writing, "w") ?: throw IOException()
            output.use { out ->
                source.inputStream().use { input ->
                    val buffer = ByteArray(128 * 1024)
                    while (true) {
                        coroutineContext.ensureActive()
                        val size = input.read(buffer)
                        if (size < 0) break
                        out.write(buffer, 0, size)
                    }
                }
            }
            coroutineContext.ensureActive()
            val ready = DocumentsContract.renameDocument(resolver, writing, downloadFileName(title, id, extension))
                ?: throw IOException()
            pending = ready
            if (!preferences.edit().remove(pendingKey).putString("$type:$id", ready.toString())
                    .putLong("addedAt:$type:$id", System.currentTimeMillis()).commit()) throw IOException()
            pending = null
            old?.takeIf { !sameDocument(it, ready) }?.let { deleteDocument(it) }
        } catch (_: SecurityException) {
            throw UserFailure("下载文件夹不可写，请重新选择")
        } catch (_: IOException) {
            throw UserFailure("无法保存$label，请检查文件夹或剩余空间")
        } catch (_: UnsupportedOperationException) {
            throw UserFailure("所选文件夹不支持保存$label，请换一个文件夹")
        } finally {
            pending?.let { if (deleteDocument(it)) preferences.edit().remove(pendingKey).apply() }
        }
    }

    companion object {
        const val grantFlags = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
    }
}
