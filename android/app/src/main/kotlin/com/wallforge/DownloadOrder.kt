package com.wallforge

import java.io.File

internal object DownloadOrder {
    fun mark(folder: File, at: Long = System.currentTimeMillis()) {
        if (!folder.setLastModified(at)) AppLog.record(Event.FOLDER)
    }

    fun time(folder: File): Long = folder.lastModified()

    fun timestamp(recorded: Long, lastModified: Long?): Long =
        recorded.takeIf { it > 0L } ?: lastModified ?: 0L
}

internal data class DownloadedLibraryEntry(val row: Map<String, Any>, val addedAt: Long)

internal fun mergeLibraryEntries(vararg libraries: List<DownloadedLibraryEntry>): List<Map<String, Any>> =
    libraries.asSequence().flatten()
        .sortedWith(compareByDescending<DownloadedLibraryEntry> { it.addedAt }
            .thenBy { it.row.getValue("id") as String })
        .map { it.row }
        .toList()
