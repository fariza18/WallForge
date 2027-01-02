package com.wallforge

import `in`.dragonbra.javasteam.enums.EResult
import `in`.dragonbra.javasteam.protobufs.steamclient.SteammessagesPlayerSteamclient.CPlayer_GetOwnedGames_Request
import `in`.dragonbra.javasteam.protobufs.steamclient.SteammessagesPlayerSteamclient.CPlayer_GetOwnedGames_Response
import `in`.dragonbra.javasteam.protobufs.steamclient.SteammessagesPlayerSteamclient.CPlayer_GetPlayerLinkDetails_Request
import `in`.dragonbra.javasteam.protobufs.steamclient.SteammessagesPlayerSteamclient.CPlayer_GetPlayerLinkDetails_Response
import `in`.dragonbra.javasteam.rpc.service.Player
import `in`.dragonbra.javasteam.steam.handlers.steamunifiedmessages.SteamUnifiedMessages
import kotlinx.coroutines.*

internal fun playerDetails(id: Long, response: CPlayer_GetPlayerLinkDetails_Response): Map<String, String>? {
    val user = response.accountsList.singleOrNull { it.publicData.steamid == id }?.publicData ?: return null
    val hash = user.shaDigestAvatar.toByteArray()
    val avatar = if (hash.size == 20 && hash.any { it != 0.toByte() }) {
        "https://avatars.steamstatic.com/${hash.toHexString()}_full.jpg"
    } else ""
    return mapOf("nickname" to user.personaName.trim(), "avatar" to avatar)
}

internal fun wallpaperOwnership(result: EResult, response: CPlayer_GetOwnedGames_Response): String = when {
    result != EResult.OK -> "unknown"
    response.gamesList.any { it.appid == APP_ID } -> "owned"
    response.hasGameCount() && response.gameCount == 0 && response.gamesCount == 0 -> "notOwned"
    else -> "unknown"
}

internal fun requireWallpaperEngineOwned(ownership: String?) {
    when (ownership) {
        "owned" -> return
        "notOwned" -> throw UserFailure("当前账号未拥有 Wallpaper Engine，禁止下载和订阅")
        else -> throw UserFailure("正版验证未通过，禁止下载和订阅，请刷新账号资料")
    }
}

internal fun verifiedWallpaperOwnership(
    profile: Map<*, *>?,
    steamId: String?,
    remembered: Boolean,
    online: Boolean,
    profileLoading: Boolean,
): String? {
    val account = (profile?.get("steamId") as? String)?.takeIf(String::isNotBlank) ?: return null
    val ownership = profile["ownership"] as? String ?: return null
    if (!online) return ownership.takeIf { remembered && it in setOf("owned", "notOwned") }
    if (account != steamId) return null
    if (ownership == "notOwned" || (ownership == "owned" && remembered)) return ownership
    return ownership.takeUnless { profileLoading }
}

private suspend fun <T> profileQuery(timeout: Long = 12000, block: suspend () -> T): T? = try {
    withTimeoutOrNull(timeout) { block() }
} catch (_: Exception) {
    // A JavaSteam job timeout can cancel just its own future. Preserve parent cancellation.
    currentCoroutineContext().ensureActive()
    null
}

internal suspend fun SteamSession.workshopAuthors(ids: Set<Long>): Map<String, String> {
    if (ids.isEmpty()) return emptyMap()
    return profileQuery(1000) {
        val player = client.getHandler<SteamUnifiedMessages>()!!.createService<Player>()
        val request = CPlayer_GetPlayerLinkDetails_Request.newBuilder().addAllSteamids(ids).build()
        val response = player.getPlayerLinkDetails(request).await()
        if (response.result != EResult.OK) return@profileQuery null
        response.body.accountsList.map { it.publicData }
            .filter { it.steamid in ids && it.personaName.isNotBlank() }
            .associate { it.steamid.toString() to it.personaName.trim() }
    }.orEmpty()
}

internal suspend fun SteamSession.readProfile(
    onOwnershipRevoked: suspend (String) -> Unit,
): Map<String, String> = coroutineScope {
    val id = client.steamID?.convertToUInt64() ?: return@coroutineScope emptyMap()
    val player = profileQuery { client.getHandler<SteamUnifiedMessages>()!!.createService<Player>() }
        ?: return@coroutineScope emptyMap()
    val details = async {
        profileQuery {
            val request = CPlayer_GetPlayerLinkDetails_Request.newBuilder().addSteamids(id).build()
            val response = player.getPlayerLinkDetails(request).await()
            if (response.result == EResult.OK) playerDetails(id, response.body.build()) else null
        }
    }
    val ownership = profileQuery {
        val request = CPlayer_GetOwnedGames_Request.newBuilder().setSteamid(id)
            .addAppidsFilter(APP_ID).setSkipUnvettedApps(false).build()
        val response = player.getOwnedGames(request).await()
        wallpaperOwnership(response.result, response.body.build())
    }
    if (ownership == "notOwned") onOwnershipRevoked(id.toString())
    details.await().orEmpty() + mapOf(
        "steamId" to id.toString(),
        "ownership" to (ownership ?: "unknown"),
    )
}
