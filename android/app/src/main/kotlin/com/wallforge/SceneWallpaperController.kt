package com.wallforge

import android.app.Activity
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.core.content.FileProvider
import java.io.File
import java.io.InputStream
import java.text.Normalizer
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

internal class SceneWallpaperController(
    private val app: Context,
    private val activity: Activity,
) {
    private val library = SceneLibrary(app)
    private var savePicker: CompletableDeferred<Uri?>? = null
    private var exporting = false

    fun info(id: String): Map<String, Any> {
        val row = library.entry(id)
        val manager = app.packageManager
        val canImport = importIntent(packageUri(row)).resolveActivity(manager) != null
        return mapOf(
            "installedWe" to (canImport || manager.getLaunchIntentForPackage(WE_PACKAGE) != null),
            "canImport" to canImport,
            "chooseDestination" to (Build.VERSION.SDK_INT < 29),
            "size" to row.getValue("size"),
            "path" to row.getValue("path"),
        )
    }

    suspend fun export(id: String): Map<String, Any> {
        if (exporting) throw UserFailure("请等待上一次导出完成")
        exporting = true
        try {
            val row = withContext(Dispatchers.IO) { library.entry(id) }
            val name = safeName(row["title"] as? String ?: "场景") + " [$id].mpkg"
            val path = row.getValue("path") as String
            if (Build.VERSION.SDK_INT >= 29) {
                return withContext(Dispatchers.IO) { exportToDownloads(path, uniqueName(name)) }
            }
            val uri = chooseDestination(name) ?: return emptyMap()
            withContext(Dispatchers.IO) { copyPackage(path, uri) }
            AppLog.write(Diagnostic(Event.SCENE_EXPORT))
            return mapOf("displayPath" to "已保存到所选位置")
        } finally {
            exporting = false
        }
    }

    @Suppress("DEPRECATION")
    private suspend fun chooseDestination(name: String): Uri? {
        if (activity.isFinishing || activity.isDestroyed) return null
        val picker = CompletableDeferred<Uri?>()
        savePicker = picker
        try {
            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = MIME_TYPE
                putExtra(Intent.EXTRA_TITLE, name)
            }
            activity.startActivityForResult(intent, SAVE_REQUEST)
            return picker.await()
        } catch (_: android.content.ActivityNotFoundException) {
            throw UserFailure("未找到可保存文件的系统应用")
        } finally {
            savePicker = null
        }
    }

    fun finishPicker(uri: Uri?) {
        savePicker?.complete(uri?.takeIf { it.scheme == "content" })
    }

    private fun copyPackage(path: String, uri: Uri) {
        try {
            if (Build.VERSION.SDK_INT < 29) {
                // The picker can return an existing file, including the source under a different URI.
                val empty = app.contentResolver.openInputStream(uri)?.use { it.read() == -1 }
                if (empty != true) throw UserFailure("请选择新文件，不能覆盖已有文件")
            }
            openPackage(path).buffered().use { input ->
                val written = app.contentResolver.openOutputStream(uri, "wt")?.use { output -> input.copyTo(output) }
                if (written == null || written == 0L) throw UserFailure("无法写入场景文件")
            }
        } catch (error: UserFailure) {
            throw error
        } catch (_: Exception) {
            throw UserFailure("保存场景包失败，请检查存储空间和文件权限")
        }
    }

    private fun exportToDownloads(path: String, displayName: String): Map<String, Any> {
        val relativePath = "${Environment.DIRECTORY_DOWNLOADS}/WallForge/"
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
            put(MediaStore.MediaColumns.MIME_TYPE, MIME_TYPE)
            put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = app.contentResolver.insert(DOWNLOADS_URI, values)
            ?: throw UserFailure("无法创建下载目录中的场景文件")
        try {
            copyPackage(path, uri)
            app.contentResolver.publishDownload(uri)
            AppLog.write(Diagnostic(Event.SCENE_EXPORT))
            return mapOf(
                "displayPath" to "Downloads/WallForge/$displayName",
                "uri" to uri.toString(),
            )
        } catch (error: Exception) {
            app.contentResolver.delete(uri, null, null)
            throw error
        }
    }

    private fun packageUri(row: Map<String, Any>): Uri {
        val path = row.getValue("path") as String
        return if (path.startsWith("content://")) Uri.parse(path)
            else FileProvider.getUriForFile(app, "${app.packageName}.files", File(path))
    }

    private fun importIntent(uri: Uri) = Intent(Intent.ACTION_VIEW).apply {
        setPackage(WE_PACKAGE)
        setDataAndType(uri, MIME_TYPE)
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }

    private fun openPackage(path: String): InputStream =
        if (path.startsWith("content://")) app.contentResolver.openInputStream(Uri.parse(path))
            ?: throw UserFailure("无法读取场景文件")
        else File(path).inputStream()

    suspend fun openWe(id: String?) {
        val launch = withContext(Dispatchers.IO) {
            if (id != null) importIntent(packageUri(library.entry(id)))
            else app.packageManager.getLaunchIntentForPackage(WE_PACKAGE)
                ?: throw UserFailure("请先安装官方 Android 版 Wallpaper Engine")
        }
        try {
            activity.startActivity(launch)
            AppLog.write(Diagnostic(Event.SCENE_OPEN_WE))
        } catch (_: android.content.ActivityNotFoundException) {
            throw UserFailure("无法打开 Wallpaper Engine，请检查是否已安装或更新")
        } catch (_: SecurityException) {
            throw UserFailure("无法直接打开场景包，请导出后在 Wallpaper Engine 中导入")
        }
    }

    private fun uniqueName(base: String): String {
        val resolver = app.contentResolver
        var candidate = base
        var suffix = 2
        while (resolver.query(
                DOWNLOADS_URI,
                arrayOf(MediaStore.MediaColumns._ID),
                "${MediaStore.MediaColumns.DISPLAY_NAME}=? AND ${MediaStore.MediaColumns.RELATIVE_PATH}=?",
                arrayOf(candidate, "${Environment.DIRECTORY_DOWNLOADS}/WallForge/"),
                null,
            )?.use { it.count > 0 } == true
        ) {
            val stem = base.removeSuffix(".mpkg")
            candidate = "$stem ($suffix).mpkg"
            suffix++
        }
        return candidate
    }

    private fun safeName(value: String): String {
        val normalized = Normalizer.normalize(value, Normalizer.Form.NFKC)
            .replace(Regex("[\\\\/:*?\"<>|\\p{Cntrl}]"), "_")
            .trim().trim('.')
            .take(72).let { if (it.lastOrNull()?.isHighSurrogate() == true) it.dropLast(1) else it }
        return normalized.ifBlank { "场景" }
    }

    companion object {
        const val SAVE_REQUEST = 4321
        private const val WE_PACKAGE = "io.wallpaperengine.weclient"
        private const val MIME_TYPE = "application/octet-stream"
        private val DOWNLOADS_URI = Uri.parse("content://media/external/downloads")
    }
}
