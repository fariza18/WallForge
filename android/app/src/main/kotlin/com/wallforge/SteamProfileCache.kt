package com.wallforge

import android.content.Context

internal interface SteamProfileStorage {
    fun read(): Map<String, String>
    fun write(values: Map<String, String>)
    fun clear()
}

internal class SteamProfileCache(private val storage: SteamProfileStorage) {
    constructor(context: Context) : this(object : SteamProfileStorage {
        private val preferences = context.applicationContext.getSharedPreferences("steam_profile", Context.MODE_PRIVATE)
        override fun read() = mapOf(
            "nickname" to preferences.getString("nickname", "").orEmpty(),
            "avatar" to preferences.getString("avatar", "").orEmpty(),
            "steamId" to preferences.getString("steamId", "").orEmpty(),
        ).filterValues { it.isNotBlank() }
        override fun write(values: Map<String, String>) {
            preferences.edit()
                .putString("nickname", values["nickname"].orEmpty())
                .putString("avatar", values["avatar"].orEmpty())
                .putString("steamId", values["steamId"].orEmpty())
                .apply()
        }
        override fun clear() { preferences.edit().clear().apply() }
    })

    @Synchronized fun load(): Map<String, String> = storage.read().filterKeys { it in profileFields }

    @Synchronized fun restoreForSavedLogin(savedLoginExists: Boolean): Map<String, String> {
        if (savedLoginExists) return load()
        clear()
        return emptyMap()
    }

    @Synchronized fun save(profile: Map<String, String>): Map<String, String> {
        val merged = load().toMutableMap()
        val steamId = profile["steamId"]?.takeIf(String::isNotBlank)
        if (steamId != null && merged["steamId"] != null && merged["steamId"] != steamId) {
            merged.clear()
        }
        displayFields.forEach { field ->
            profile[field]?.takeIf(String::isNotBlank)?.let { merged[field] = it }
        }
        if (steamId != null) merged["steamId"] = steamId
        storage.write(merged)
        return merged
    }

    @Synchronized fun clear() = storage.clear()

    private companion object {
        val displayFields = setOf("nickname", "avatar")
        val profileFields = displayFields + "steamId"
    }
}
