package com.wallforge

import android.content.ContentProvider
import android.content.ContentValues
import android.net.Uri
import android.os.Binder
import android.os.ParcelFileDescriptor
import android.os.Process
import java.io.FileNotFoundException
import java.io.IOException
import java.io.Writer
import kotlinx.coroutines.runBlocking

class LogProvider : ContentProvider() {
    override fun onCreate() = true

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        if (Binder.getCallingUid() != Process.SHELL_UID) throw SecurityException("仅允许调试 shell")
        val base = "content://${BuildConfig.APPLICATION_ID}.diagnostics"
        val transfer = BuildConfig.TRANSFER_LOGS && uri.toString() == "$base/transfer"
        val privacy = BuildConfig.PRIVATE_DIAGNOSTICS && uri.toString() == "$base/privacy"
        if (mode != "r" || !transfer && !privacy && uri.toString() != "$base/logs") {
            throw FileNotFoundException("仅支持读取软件日志")
        }
        return openPipeHelper(uri, "text/plain", null, Unit) { output, _, _, _, _ ->
            try {
                ParcelFileDescriptor.AutoCloseOutputStream(output).bufferedWriter().use { writer ->
                    val root = requireNotNull(context).noBackupFilesDir
                    // The ADB reader may be slow or disconnect. Never write the pipe on the log worker.
                    if (transfer) {
                        val (files, incomplete) = runBlocking { AppLog.transferSnapshot(root) }
                        writeTransferSnapshot(writer, files, incomplete)
                    } else if (privacy) {
                        writeLogSnapshot(writer, PrivacyLog.rows(requireNotNull(context)), false)
                    } else {
                        val (rows, incomplete) = runBlocking { AppLog.snapshot(root) }
                        writeLogSnapshot(writer, rows, incomplete)
                    }
                }
            } catch (_: IOException) {
                // A missing trailer signals a failed read or a disconnected reader.
            }
        }
    }

    override fun getType(uri: Uri): String? = null
    override fun query(uri: Uri, projection: Array<out String>?, selection: String?,
        selectionArgs: Array<out String>?, sortOrder: String?): android.database.Cursor? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri = throw UnsupportedOperationException()
    override fun update(uri: Uri, values: ContentValues?, selection: String?,
        selectionArgs: Array<out String>?): Int = throw UnsupportedOperationException()
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int =
        throw UnsupportedOperationException()
}

internal fun writeLogSnapshot(writer: Writer, rows: List<List<String>>, incomplete: Boolean) {
    for (row in rows) writer.write("WallForgeLog\t${row.joinToString("\t")}\n")
    writer.write("WallForgeLogEnd\t${rows.size}\t$incomplete\n")
}
