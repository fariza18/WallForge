package com.wallforge

import java.io.File

internal interface SceneDownloads {
    val custom: Boolean
    fun sceneEntry(id: String): DownloadedLibraryEntry?
    fun sceneEntries(): List<DownloadedLibraryEntry>
    suspend fun saveScene(id: String, title: String, source: File)
    fun deleteScene(id: String, path: String)
}
