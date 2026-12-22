package com.wallforge

import android.content.Context
import java.io.File
import java.nio.file.Files

internal object DownloadLayout {
    val folders = listOf("视频", "场景", "网页")

    fun ensure(context: Context) {
        val root = context.getExternalFilesDir(null) ?: return
        ensure(root)
    }

    fun ensure(root: File?) {
        if (root == null) return
        folders.forEach { name ->
            val folder = root.resolve(name)
            if (Files.isSymbolicLink(folder.toPath()) || folder.exists() && !folder.isDirectory ||
                !folder.isDirectory && !folder.mkdirs()) {
                throw UserFailure("无法创建 $name 下载目录")
            }
        }
    }
}
