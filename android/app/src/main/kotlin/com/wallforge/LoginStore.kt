package com.wallforge

import android.content.Context
import javax.crypto.AEADBadTagException
import org.json.JSONArray
import org.json.JSONException

internal fun readSavedLogin(read: () -> ByteArray?): Pair<String, String>? {
    try {
        val bytes = read() ?: return null
        val data = JSONArray(String(bytes))
        val user = data.get(0) as? String
        val token = data.get(1) as? String
        if (!user.isNullOrBlank() && !token.isNullOrBlank()) return user to token
    } catch (error: Exception) {
        if (error !is AEADBadTagException && error !is TruncatedEncryptedFile && error !is JSONException) {
            throw error
        }
    }
    throw SavedLoginRejected("本地登录状态已失效，请重新登录")
}

class LoginStore(context: Context) {
    private val file = EncryptedFileStore(context, "login.bin", "wallforge.steam")

    @Synchronized fun save(user: String, token: String) {
        file.write(JSONArray().put(user).put(token).toString().toByteArray())
    }

    @Synchronized fun load(): Pair<String, String>? = readSavedLogin(file::read)

    @Synchronized fun clear() = file.clear()
}
