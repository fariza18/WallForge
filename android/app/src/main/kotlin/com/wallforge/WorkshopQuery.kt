package com.wallforge

import `in`.dragonbra.javasteam.enums.EPublishedFileQueryType
import `in`.dragonbra.javasteam.protobufs.steamclient.SteammessagesPublishedfileSteamclient.CPublishedFile_GetDetails_Request
import `in`.dragonbra.javasteam.protobufs.steamclient.SteammessagesPublishedfileSteamclient.CPublishedFile_GetUserFiles_Request
import `in`.dragonbra.javasteam.protobufs.steamclient.SteammessagesPublishedfileSteamclient.CPublishedFile_QueryFiles_Request
import `in`.dragonbra.javasteam.protobufs.steamclient.SteammessagesPublishedfileSteamclient.PublishedFileDetails

internal fun subscriptionQuery(steamId: Long, page: Int, byUpdate: Boolean): CPublishedFile_GetUserFiles_Request =
    userFilesQuery(steamId, page, "mysubscriptions", if (byUpdate) "lastupdated" else "subscriptiondate")

internal fun favoritesQuery(steamId: Long, page: Int): CPublishedFile_GetUserFiles_Request =
    userFilesQuery(steamId, page, "myfavorites", "lastupdated")

internal fun authorFilesQuery(steamId: Long, page: Int): CPublishedFile_GetUserFiles_Request =
    userFilesQuery(steamId, page, "myfiles", "lastupdated")

// 评分与统计走 Steam 服务端接口，不依赖 steamcommunity.com 网页。
internal fun itemDetailsRequest(id: Long): CPublishedFile_GetDetails_Request =
    CPublishedFile_GetDetails_Request.newBuilder()
        .setAppid(APP_ID).addPublishedfileids(id).setIncludevotes(true).build()

internal fun userFilesQuery(
    steamId: Long, page: Int, type: String, sort: String,
): CPublishedFile_GetUserFiles_Request =
    CPublishedFile_GetUserFiles_Request.newBuilder()
        .setSteamid(steamId).setAppid(APP_ID).setFiletype(0).setType(type)
        .setSortmethod(sort)
        .setPage(page).setNumperpage(50).setLanguage(6)
        .setReturnTags(true).setReturnShortDescription(true)
        .setReturnVoteData(false).setReturnKvTags(false).build()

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
