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
            "ownership" to preferences.getString("ownership", "").orEmpty(),
        ).filterValues { it.isNotBlank() }
        override fun write(values: Map<String, String>) {
            preferences.edit()
                .putString("nickname", values["nickname"].orEmpty())
                .putString("avatar", values["avatar"].orEmpty())
                .putString("steamId", values["steamId"].orEmpty())
                .putString("ownership", values["ownership"].orEmpty())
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

    @Synchronized fun bindToAccount(steamId: String): Map<String, String> {
        val cached = load()
        if (cached["steamId"] != null && cached["steamId"] != steamId) {
            clear()
            return emptyMap()
        }
        return cached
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
        if (steamId != null) {
            merged["steamId"] = steamId
            profile["ownership"]?.takeIf { it == "owned" || it == "notOwned" }?.let {
                merged["ownership"] = it
            }
        }
        storage.write(merged)
        return merged
    }

    @Synchronized fun clear() = storage.clear()

    private companion object {
        val displayFields = setOf("nickname", "avatar")
        val profileFields = displayFields + setOf("steamId", "ownership")
    }
}
