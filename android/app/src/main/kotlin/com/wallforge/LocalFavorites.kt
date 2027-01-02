package com.wallforge

import android.content.Context
import org.json.JSONException
import org.json.JSONObject

internal class LocalFavorites(
    private val read: () -> Map<String, *>,
    private val write: (Map<String, String?>) -> Unit,
) {
    fun ids() = savedIds(read())

    fun setSaved(id: String, saved: Boolean): List<String> {
        if (!VideoLibrary.validId(id)) throw UserFailure("工坊 ID 无效")
        val updated = ids() - id
        val ordered = if (saved) listOf(id) + updated else updated
        val changes = mutableMapOf<String, String?>("ids" to ordered.joinToString(","))
        if (!saved) changes[itemKey(id)] = null
        write(changes)
        return ordered
    }

    fun cached(): Map<String, String> {
        val stored = read()
        return savedIds(stored).mapNotNull { id ->
            (stored[itemKey(id)] as? String)?.let { id to it }
        }.toMap()
    }

    fun merge(items: Map<*, *>) {
        val stored = read()
        val ids = savedIds(stored).toSet()
        val changes = mutableMapOf<String, String?>()
        for (key in stored.keys) {
            if (key.startsWith(ITEM_PREFIX) && key.removePrefix(ITEM_PREFIX) !in ids) changes[key] = null
        }
        for (id in ids) {
            if (!items.containsKey(id)) continue
            val json = items[id] as? String
            if (json.isNullOrEmpty()) {
                if (stored.containsKey(itemKey(id))) changes[itemKey(id)] = null
                continue
            }
            if (json.length > MAX_ITEM_BYTES || json.toByteArray().size > MAX_ITEM_BYTES) {
                continue
            }
            try {
                JSONObject(json)
                changes[itemKey(id)] = json
            } catch (_: JSONException) {
                continue
            }
        }
        if (changes.isNotEmpty()) write(changes)
    }

    private fun savedIds(stored: Map<String, *>) =
        (stored["ids"] as? String).orEmpty().split(',').filter(VideoLibrary::validId)

    private fun itemKey(id: String) = "$ITEM_PREFIX$id"

    companion object {
        private const val ITEM_PREFIX = "item:"
        private const val MAX_ITEM_BYTES = 16 * 1024

        fun open(context: Context): LocalFavorites {
            val prefs = context.getSharedPreferences("local_favorites", Context.MODE_PRIVATE)
            return LocalFavorites({ prefs.all }) { changes ->
                val editor = prefs.edit()
                changes.forEach { (key, value) ->
                    if (value == null) editor.remove(key) else editor.putString(key, value)
                }
                editor.apply()
            }
        }
    }
}
