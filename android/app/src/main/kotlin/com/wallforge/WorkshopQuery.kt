package com.wallforge

import `in`.dragonbra.javasteam.enums.EPublishedFileQueryType
import `in`.dragonbra.javasteam.protobufs.steamclient.SteammessagesPublishedfileSteamclient.CPublishedFile_GetDetails_Request
import `in`.dragonbra.javasteam.protobufs.steamclient.SteammessagesPublishedfileSteamclient.CPublishedFile_GetUserFiles_Request
import `in`.dragonbra.javasteam.protobufs.steamclient.SteammessagesPublishedfileSteamclient.CPublishedFile_QueryFiles_Request
import `in`.dragonbra.javasteam.protobufs.steamclient.SteammessagesPublishedfileSteamclient.PublishedFileDetails

internal data class AuthorFilesArguments(val steamId: Long, val page: Int, val perPage: Int)
private const val MIN_INDIVIDUAL_STEAM_ID64 = 76561197960265728L

internal fun authorFilesArguments(arguments: Map<*, *>): AuthorFilesArguments {
    val steamId = (arguments["steamId"] as? String)
        ?.takeIf { id -> id.length == 17 && id.all { it in '0'..'9' } }
        ?.toLongOrNull()?.takeIf { it >= MIN_INDIVIDUAL_STEAM_ID64 } ?: throw UserFailure("作者 Steam ID 无效")
    val page = (arguments["page"] as? Int)?.takeIf { it >= 1 } ?: throw UserFailure("页码无效")
    val perPage = ((arguments["perPage"] ?: 30) as? Int)?.takeIf { it in 1..100 }
        ?: throw UserFailure("每页条数无效")
    return AuthorFilesArguments(steamId, page, perPage)
}

internal fun authorFilesQuery(steamId: Long, page: Int, perPage: Int = 30): CPublishedFile_GetUserFiles_Request =
    userFilesQuery(steamId, page, perPage.coerceIn(1, 100))
        .setType("myfiles").setSortmethod("creationorder").setReturnPreviews(true).build()

internal fun subscriptionQuery(steamId: Long, page: Int, byUpdate: Boolean): CPublishedFile_GetUserFiles_Request =
    userFilesQuery(steamId, page, 50)
        .setType("mysubscriptions").setSortmethod(if (byUpdate) "lastupdated" else "subscriptiondate").build()

private fun userFilesQuery(steamId: Long, page: Int, perPage: Int) =
    CPublishedFile_GetUserFiles_Request.newBuilder()
        .setSteamid(steamId).setAppid(APP_ID).setFiletype(0)
        .setPage(page).setNumperpage(perPage).setLanguage(6)
        .setReturnTags(true).setReturnShortDescription(true)
        .setReturnVoteData(false).setReturnKvTags(false)

internal fun workshopPage(files: List<PublishedFileDetails>, total: Int, perPage: Int): Map<String, Any> {
    val rows = files.filter { it.consumerAppid == APP_ID && !it.banned && (!it.hasResult() || it.result == 1) }
        .map { row ->
            mapOf(
                "consumer_appid" to row.consumerAppid, "publishedfileid" to row.publishedfileid.toString(),
                "creator" to row.creator.toString(), "preview_url" to row.previewUrl, "title" to row.title,
                "short_description" to row.shortDescription, "time_updated" to row.timeUpdated,
                "file_size" to row.fileSize, "tags" to row.tagsList.map { mapOf("tag" to it.tag) },
            )
        }
    return mapOf("results" to rows, "total_pages" to (total + perPage - 1) / perPage)
}

internal fun workshopQuery(
    text: String, page: Int, sort: String, days: Int?, required: List<String>,
    excluded: List<String>, mobileOnly: Boolean, perPage: Int = 50,
): CPublishedFile_QueryFiles_Request {
    val order = when (sort) {
        "toprated" -> EPublishedFileQueryType.RankedByVote
        "trend" -> EPublishedFileQueryType.RankedByTrend
        "mostrecent" -> EPublishedFileQueryType.RankedByPublicationDate
        "mostupvotes" -> EPublishedFileQueryType.RankedByVotesUp
        "totaluniquesubscribers" -> EPublishedFileQueryType.RankedByTotalUniqueSubscriptions
        else -> throw UserFailure("不支持该工坊排序")
    }
    val request = CPublishedFile_QueryFiles_Request.newBuilder()
        .setAppid(APP_ID).setCreatorAppid(APP_ID).setQueryType(order.code()).setPage(page)
        .setNumperpage(perPage.coerceIn(1, 100))
        .setFiletype(0).setLanguage(6).setMatchAllTags(true).addAllRequiredtags(required)
        .addAllExcludedtags(excluded).setReturnDetails(true).setReturnTags(true)
        .setReturnShortDescription(true)
    if (text.isNotBlank()) request.searchText = text
    if (days != null) request.days = days
    if (mobileOnly) {
        // Desktop's mobile filter uses a workshop key/value condition, independent of resolution.
        request.addRequiredKvTagsBuilder().setKey("app_workshop_eula_version").setValue("3")
    }
    return request.build()
}

internal fun workshopDetailsQuery(id: Long): CPublishedFile_GetDetails_Request =
    CPublishedFile_GetDetails_Request.newBuilder()
        .setAppid(APP_ID)
        .addPublishedfileids(id)
        .setLanguage(6)
        .setShortDescription(false)
        .setStripDescriptionBbcode(true)
        .build()

internal data class WorkshopRatingData(
    val score: Float,
    val votesUp: Int,
    val votesDown: Int,
    val subscriptions: Int,
    val favorited: Int,
    val views: Int,
) {
    fun toMap(): Map<String, Any> = mapOf(
        "score" to score,
        "votesUp" to votesUp,
        "votesDown" to votesDown,
        "subscriptions" to subscriptions,
        "favorited" to favorited,
        "views" to views,
    )
}

internal fun workshopRatingQuery(id: Long): CPublishedFile_GetDetails_Request =
    CPublishedFile_GetDetails_Request.newBuilder()
        .setAppid(APP_ID)
        .addPublishedfileids(id)
        .setLanguage(6)
        .setIncludevotes(true)
        .build()

internal fun workshopRatingFromDetails(id: Long, files: List<PublishedFileDetails>): WorkshopRatingData? {
    val item = files.singleOrNull { it.publishedfileid == id } ?: return null
    if (item.consumerAppid != APP_ID || item.banned || (item.hasResult() && item.result != 1)) return null
    val votes = item.voteData
    return WorkshopRatingData(
        if (item.hasVoteData()) votes.score else 0f,
        if (item.hasVoteData()) votes.votesUp else 0,
        if (item.hasVoteData()) votes.votesDown else 0,
        item.subscriptions,
        item.favorited,
        item.views,
    )
}

internal fun workshopDescriptionFromDetails(id: Long, files: List<PublishedFileDetails>): String? {
    val item = files.singleOrNull { it.publishedfileid == id } ?: return null
    if (item.consumerAppid != APP_ID || item.banned || (item.hasResult() && item.result != 1)) return null
    return item.fileDescription.ifBlank { item.shortDescription }.trim()
}
