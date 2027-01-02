package com.wallforge

import java.io.File
import java.io.IOException
import java.io.Writer
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

// Keep high-volume diagnostics out of the UI, clipboard, logcat and ordinary log rotation.
internal class TransferFiles(root: File, private val limit: Int = 8 * 1024 * 1024) {
    private val current = root.resolve("transfer.current")
    private val previous = root.resolve("transfer.previous")
    private val format = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss.SSS", Locale.ROOT)

    fun append(time: Long, task: Int, detail: String) {
        val stamp = format.format(Instant.ofEpochMilli(time).atZone(ZoneId.systemDefault()))
        val line = "WallForgeLog\t$stamp\t$logVersion\tI\t传输明细\t#$task · $detail\n".toByteArray()
        if (current.length() > 0 && current.length() + line.size > limit) {
            Files.move(current.toPath(), previous.toPath(), StandardCopyOption.REPLACE_EXISTING)
        }
        current.appendBytes(line)
    }

    fun snapshot() = listOf(previous, current).filter { it.exists() }.map { it.readBytes() }

    fun clear() {
        for (file in listOf(previous, current)) if (file.exists() && !file.delete()) throw IOException()
    }
}

internal fun writeTransferSnapshot(writer: Writer, files: List<ByteArray>, incomplete: Boolean) {
    var count = 0
    for (file in files) file.inputStream().bufferedReader().forEachLine { line ->
        writer.write(line)
        writer.write("\n")
        count++
    }
    writer.write("WallForgeLogEnd\t$count\t$incomplete\n")
}
