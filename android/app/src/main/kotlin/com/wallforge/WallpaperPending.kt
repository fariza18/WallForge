package com.wallforge

import android.app.Activity
import org.json.JSONObject

internal data class WallpaperPending(
    val id: String,
    val before: ScreenState,
    val openedAt: Long,
    val fallback: Boolean = false,
    val result: Int? = null,
    val requested: Int = 0,
) {
    fun fresh(now: Long) = now - openedAt in 0..(15 * 60 * 1000L)

    fun encode(): String = JSONObject().apply {
        put("id", id)
        put("home", before.home)
        put("lock", before.lock)
        put("active", before.active)
        put("openedAt", openedAt)
        put("fallback", fallback)
        if (result != null) put("result", result)
        put("requested", requested)
    }.toString()

    companion object {
        fun decode(text: String): WallpaperPending = JSONObject(text).run {
            WallpaperPending(
                getString("id"), ScreenState(getInt("home"), getInt("lock"), getInt("active")),
                getLong("openedAt"), getBoolean("fallback"), optInt("result").takeIf { has("result") },
                optInt("requested"),
            )
        }
    }
}

internal fun wallpaperAppliedDestination(
    pending: WallpaperPending, after: ScreenState, api: Int,
): Int {
    val before = pending.before
    val changed = before.idsKnown && after.idsKnown && (before.home != after.home || before.lock != after.lock)
    val confirmed = !pending.fallback && pending.result == Activity.RESULT_OK
    val requested = pending.requested and BOTH_SCREENS
    if (requested != 0) {
        val homeChanged = (requested and HOME_SCREEN) != 0 && before.idsKnown && after.idsKnown &&
            before.home != after.home
        val lockChanged = (requested and LOCK_SCREEN) != 0 && before.idsKnown && after.idsKnown &&
            before.lock != after.lock
        val becameActive = (after.active and requested and before.active.inv()) != 0
        return requested.takeIf {
            (after.active and it) == it && (confirmed || homeChanged || lockChanged || becameActive)
        } ?: 0
    }
    val accepted = pickerApplied(pending.fallback, pending.result, after.active != 0,
        before.active != 0, changed || (after.active and before.active.inv()) != 0)
    if (!accepted) return 0
    val destination = if (api < 34) BOTH_SCREENS else wallpaperDestination(before, after, requested, confirmed)
    if (destination == 0 || (!confirmed && (after.active and destination) != destination)) return 0
    return destination
}

internal data class WallpaperRecovery(val choice: WallpaperChoice, val screens: Int)

internal fun wallpaperRecoveryChoices(
    state: ScreenState,
    home: WallpaperChoice?,
    lock: WallpaperChoice?,
    api: Int,
    exists: (WallpaperChoice) -> Boolean,
): List<WallpaperRecovery> {
    val active = state.active
    // The current system wallpaper can be shared even if we saved two separate selections.
    val shared = api < 34 || (state.lock < 0 && lock?.id == null)
    if (shared) {
        if ((active and BOTH_SCREENS) == BOTH_SCREENS || home == null || !exists(home)) return emptyList()
        return listOf(WallpaperRecovery(home, BOTH_SCREENS))
    }
    val missing = buildList {
        if ((active and HOME_SCREEN) == 0) home?.takeIf(exists)?.let { add(WallpaperRecovery(it, HOME_SCREEN)) }
        if ((active and LOCK_SCREEN) == 0) lock?.takeIf(exists)?.let { add(WallpaperRecovery(it, LOCK_SCREEN)) }
    }
    if (missing.size < 2) return missing
    val first = missing[0]
    val second = missing[1]
    return if (first.choice.copy(screens = 0) == second.choice.copy(screens = 0)) {
        listOf(first.copy(screens = first.screens or second.screens))
    } else missing
}
