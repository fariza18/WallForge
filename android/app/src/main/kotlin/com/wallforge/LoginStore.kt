package com.wallforge

import android.content.Context
import org.json.JSONArray

class LoginStore(context: Context) {
    private val file = EncryptedFileStore(context, "login.bin", "wallforge.steam")

    @Synchronized fun save(user: String, token: String) {
        file.write(JSONArray().put(user).put(token).toString().toByteArray())
    }

    @Synchronized fun load(): Pair<String, String>? {
        val bytes = file.read() ?: return null
        val data = JSONArray(String(bytes))
        return data.getString(0) to data.getString(1)
    }

    @Synchronized fun clear() = file.clear()
}
