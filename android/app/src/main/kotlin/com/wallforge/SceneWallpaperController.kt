package com.wallforge

import android.app.Activity
import android.content.ContentValues
import android.content.ClipData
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
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

internal class SceneWallpaperController(
    private val app: Context,
    private val activity: Activity,
) {
    private val library = SceneLibrary(app)

    fun info(id: String): Map<String, Any> {
        val row = library.entry(id)
        val manager = app.packageManager
        val canImport = importIntent(packageUri(row)).resolveActivity(manager) != null
        return mapOf(
            "installedWe" to (canImport || manager.getLaunchIntentForPackage(WE_PACKAGE) != null),
            "canImport" to canImport,
            "size" to row.getValue("size"),
            "path" to row.getValue("path"),
        )
    }

    fun export(id: String): Map<String, Any> {
        val row = library.entry(id)
        if (Build.VERSION.SDK_INT < 29) {
            return mapOf("shareRequired" to true, "displayPath" to "", "uri" to "")
        }
        val displayName = uniqueName(safeName(row["title"] as? String ?: "场景") + " [$id].mpkg")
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
            app.contentResolver.openOutputStream(uri, "w")?.use { output ->
                openPackage(row.getValue("path") as String).buffered().use { input -> input.copyTo(output) }
            } ?: throw UserFailure("无法写入场景文件")
            app.contentResolver.publishDownload(uri)
            AppLog.write(Diagnostic(Event.SCENE_EXPORT))
            return mapOf(
                "shareRequired" to false,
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

    suspend fun share(id: String) {
        val uri = withContext(Dispatchers.IO) { packageUri(library.entry(id)) }
        val send = Intent(Intent.ACTION_SEND).apply {
            type = MIME_TYPE
            putExtra(Intent.EXTRA_STREAM, uri)
            clipData = ClipData.newUri(app.contentResolver, "场景包", uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        activity.startActivity(Intent.createChooser(send, "分享场景包"))
        AppLog.write(Diagnostic(Event.SCENE_SHARE))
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

    private companion object {
        const val WE_PACKAGE = "io.wallpaperengine.weclient"
        const val MIME_TYPE = "application/octet-stream"
        val DOWNLOADS_URI = Uri.parse("content://media/external/downloads")
    }
}
