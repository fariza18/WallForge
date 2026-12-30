package com.wallforge

import android.content.ContentResolver
import android.content.ContentValues
import android.net.Uri
import android.provider.MediaStore
import androidx.annotation.RequiresApi

@RequiresApi(29)
internal fun ContentResolver.publishDownload(uri: Uri) {
    val ready = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
    if (update(uri, ready, null, null) != 1) {
        throw UserFailure("文件未能保存到下载目录，请重试")
    }
}
