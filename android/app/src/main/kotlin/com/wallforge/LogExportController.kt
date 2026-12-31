package com.wallforge

import android.app.Activity
import android.content.ClipData
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.time.Instant
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.Dispatchers

internal fun formatRedactedLogExport(
    rows: List<List<String>>,
    version: String,
    exportedAtUtc: Instant,
): String {
    if (rows.isEmpty()) throw UserFailure("暂无可导出的日志")
    return buildString {
        appendLine("轻幕脱敏日志")
        appendLine("应用版本\t$version")
        appendLine("导出时间（UTC）\t${DateTimeFormatter.ISO_INSTANT.format(exportedAtUtc)}")
        appendLine("记录时间采用设备本地时间；文件不含设备标识。")
        rows.forEach { row -> appendLine(row.joinToString("\t")) }
    }
}

internal class LogExportController(
    private val context: Context,
    private val activity: Activity,
) {
    fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method !in setOf("export", "share")) return result.notImplemented()
        RuntimeState.scope.launch {
            try {
                val text = exportText()
                val value = if (call.method == "export") {
                    withContext(Dispatchers.IO) { save(text) }
                } else {
                    val uri = withContext(Dispatchers.IO) { shareFile(text) }
                    launchShare(uri)
                    mapOf("shareRequired" to false, "displayPath" to "")
                }
                result.success(value)
            } catch (error: UserFailure) {
                result.error("LOG_EXPORT", error.message, null)
            } catch (_: Exception) {
                result.error("LOG_EXPORT", "无法导出日志", null)
            }
        }
    }

    private suspend fun exportText(): String {
        val rows = AppLog.snapshot(context.noBackupFilesDir).first
        val version = "${BuildConfig.VERSION_NAME}+${BuildConfig.VERSION_CODE}"
        return formatRedactedLogExport(rows, version, Instant.now())
    }

    private fun save(text: String): Map<String, Any> {
        if (Build.VERSION.SDK_INT < 29) return mapOf("shareRequired" to true, "displayPath" to "")
        val stamp = DateTimeFormatter.ofPattern("yyyyMMdd-HHmmss")
            .withZone(ZoneOffset.UTC).format(Instant.now())
        val name = "wallforge-log-$stamp.txt"
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, "text/plain")
            put(MediaStore.MediaColumns.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/WallForge/")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = context.contentResolver.insert(
            MediaStore.Downloads.EXTERNAL_CONTENT_URI, values,
        ) ?: throw UserFailure("无法创建下载目录中的日志文件")
        try {
            context.contentResolver.openOutputStream(uri, "w")?.bufferedWriter()?.use { it.write(text) }
                ?: throw UserFailure("无法写入日志文件")
            context.contentResolver.publishDownload(uri)
            return mapOf("shareRequired" to false, "displayPath" to "Downloads/WallForge/$name")
        } catch (error: Exception) {
            context.contentResolver.delete(uri, null, null)
            throw error
        }
    }

    private fun shareFile(text: String): Uri {
        val folder = context.cacheDir.resolve("log-export").apply { mkdirs() }
        folder.listFiles().orEmpty().filter { it.isFile && it.name.startsWith("wallforge-log-") }
            .forEach { it.delete() }
        val file = File.createTempFile("wallforge-log-", ".txt", folder)
        file.writeText(text)
        return FileProvider.getUriForFile(context, "${context.packageName}.files", file)
    }

    private fun launchShare(uri: Uri) {
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_STREAM, uri)
            clipData = ClipData.newUri(context.contentResolver, "轻幕脱敏日志", uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        activity.startActivity(Intent.createChooser(send, "分享轻幕日志"))
    }
}
