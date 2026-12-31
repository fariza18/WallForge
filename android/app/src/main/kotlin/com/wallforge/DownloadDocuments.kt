package com.wallforge

import java.io.IOException

internal fun requireMirrorName(expected: String, actual: String?) {
    if (actual != expected) throw UserFailure("下载文件夹不支持保留网页原名，请换一个文件夹")
}

internal fun <T : Any> createMirrorFile(
    name: String,
    create: (String, String) -> T?,
    displayName: (T) -> String?,
    rename: (T, String) -> T?,
): T {
    val mime = WebWallpaperAssets.mime(name.substringAfterLast('.', ""))
    val document = create(mime, name) ?: throw IOException()
    val actual = displayName(document)?.takeIf { it.isNotEmpty() } ?: throw IOException()
    if (actual == name) return document
    // Some providers append an extension and return a new URI on rename.
    val renamed = rename(document, name) ?: throw IOException()
    requireMirrorName(name, displayName(renamed))
    return renamed
}

// A provider can keep the document ID after rename. A changed name ends our right to delete it.
internal fun pendingCopyCanBeDeleted(key: String, name: String, directory: Boolean, mirrorName: String? = null): Boolean {
    return when {
        key.startsWith("pending:") -> !directory && name == key.removePrefix("pending:")
        key.startsWith("pendingDir:") -> directory && name == key.removePrefix("pendingDir:").substringAfter(':', "")
        key.startsWith("pendingWeb:") -> directory && name == mirrorName
        else -> false
    }
}
