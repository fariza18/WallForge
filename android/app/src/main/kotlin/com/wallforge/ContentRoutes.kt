package com.wallforge

import `in`.dragonbra.javasteam.steam.cdn.Server
import `in`.dragonbra.javasteam.steam.steamclient.SteamClient
import `in`.dragonbra.javasteam.steam.steamclient.configuration.SteamConfiguration
import `in`.dragonbra.javasteam.types.ChunkData
import `in`.dragonbra.javasteam.util.SteamKitWebRequestException
import `in`.dragonbra.javasteam.util.Strings
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import okhttp3.HttpUrl
import okhttp3.Dispatcher
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Connection
import okhttp3.Request
import okhttp3.ResponseBody
import okhttp3.coroutines.executeAsync
import org.json.JSONObject
import java.io.IOException
import java.io.InterruptedIOException
import java.util.concurrent.TimeUnit
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicLong
import java.util.WeakHashMap

internal class ConnectionStats {
    private val connections = WeakHashMap<Connection, Unit>()
    private var h1 = 0
    private var h2 = 0
    private val received = AtomicLong()
    private val reads = ConcurrentHashMap<Any, Long>()
    private var headers = 0L
    private var responses = 0
    private var decode = 0L
    private var decoded = 0
    private var disk = 0L
    private var writes = 0
    val bytes get() = received.get()

    fun begin(call: Any) { reads[call] = System.nanoTime() }
    fun end(call: Any) { reads.remove(call) }
    fun received(call: Any, count: Long) {
        reads[call] = System.nanoTime()
        received.addAndGet(count)
    }
    @Synchronized fun headers(nanos: Long) { headers += nanos; responses++ }
    @Synchronized fun decoded(nanos: Long) { decode += nanos; decoded++ }
    @Synchronized fun written(nanos: Long) { disk += nanos; writes++ }

    @Synchronized fun used(connection: Connection) {
        if (connections.put(connection, Unit) != null) return
        if (connection.protocol() == Protocol.HTTP_2) h2++ else h1++
    }

    @Synchronized fun snapshot(): Diagnostic {
        val cutoff = System.nanoTime() - 5_000_000_000L
        fun mean(nanos: Long, count: Int) = if (count == 0) null else nanos / count / 1_000_000L
        var active = 0
        var stalled = 0
        // Calls may finish between a collection size check and its first iteration.
        for (lastRead in reads.values) {
            active++
            if (lastRead <= cutoff) stalled++
        }
        return Diagnostic(Event.CONNECTIONS, h1 = h1, h2 = h2, active = active,
            stalled = stalled, headersMs = mean(headers, responses),
            decodeMs = mean(decode, decoded), writeMs = mean(disk, writes))
    }
}

private val localHosts = setOf("dl.steam.clngaa.com", "st.dl.eccdnx.com", "xz.pphimalayanrt.com")
internal const val backupHost = "fastly.cdn.steampipe.steamcontent.com"
private const val MAX_RESPONSE_BYTES = 16L * 1024 * 1024
private val chunkPath = Regex("/depot/$APP_ID/chunk/[0-9a-fA-F]{40}")
private val safeRedirectQueryName = Regex("[A-Za-z0-9._-]{1,48}")

internal fun cacheRedirectDetails(source: HttpUrl, location: String?, status: Int): String {
    val target = location?.let(source::resolve)
    val queryNames = target?.queryParameterNames.orEmpty()
        .filter(safeRedirectQueryName::matches).take(12).joinToString(",")
    return "缓存拒绝转发 源=${source.host} 目标=${target?.host ?: "无法解析"} HTTP=$status 查询参数名=[$queryNames]"
}

internal class EdgeRefused : IOException()
internal class VideoBlock(val raw: ByteArray, val offset: Long) {
    @Volatile var received = 0
    @Volatile var lastRead = 0L
    @Volatile var address: java.net.InetAddress? = null
}

// Match JavaSteam's chunk URL and grant encoding, but avoid ResponseBody.bytes() and its full-size copy.
internal suspend fun OkHttpClient.readVideoBlock(server: Server, chunk: ChunkData, grant: NodeGrant?, raw: ByteArray) {
    readVideoBlock(server, chunk, grant, VideoBlock(raw, chunk.offset))
}

private class SignedBlock(val url: HttpUrl, val expiresAt: Long)

internal suspend fun OkHttpClient.readVideoBlock(server: Server, chunk: ChunkData, grant: NodeGrant?, block: VideoBlock) {
    val raw = block.raw
    val secure = server.protocol == Server.ConnectionProtocol.HTTPS
    if (grant != null && grant.host != server.host || !secure && (!server.localCache() || grant == null)) {
        throw InvalidNodeGrant()
    }
    if (raw.size != chunk.compressedLength || raw.size !in 1..MAX_RESPONSE_BYTES || chunk.chunkID?.size != 20) {
        throw InvalidContentBlock()
    }
    val url = HttpUrl.Builder().scheme(if (secure) "https" else "http")
        .host(requireNotNull(server.vHost)).port(server.port)
        .addPathSegments("depot/$APP_ID/chunk/${Strings.toHex(chunk.chunkID)}")
    for (field in grant?.token.orEmpty().split('&')) {
        if (field.isNotEmpty()) url.addQueryParameter(field.substringBefore('='), field.substringAfter('=', ""))
    }
    val target = url.build()
    val request = Request.Builder().url(target).tag(VideoBlock::class.java, block)
    if (!secure && grant != null) {
        // Only the SDK response for this host may supply the query. Its fields are CDN-specific.
        if (target.querySize == 0) throw InvalidNodeGrant()
        request.tag(SignedBlock::class.java, SignedBlock(target, grant.expiresAtMillis))
    }
    newCall(request.build()).executeAsync().use { response ->
        if (!response.isSuccessful) throw SteamKitWebRequestException("视频块请求失败", response)
    }
}

private fun ResponseBody.readBlock(block: VideoBlock, stats: ConnectionStats?, call: Any, trackProgress: Boolean) {
    val raw = block.raw
    if (contentLength() >= 0 && contentLength() != raw.size.toLong()) throw InvalidContentBlock()
    val source = source()
    var offset = 0
    while (offset < raw.size) {
        val count = source.read(raw, offset, raw.size - offset)
        if (count < 0) throw InvalidContentBlock()
        offset += count
        if (trackProgress) {
            block.received = offset
            block.lastRead = System.nanoTime()
        }
        stats?.received(call, count.toLong())
    }
    if (!source.exhausted()) throw InvalidContentBlock()
}

private fun allowedChunkUrl(request: Request): Boolean {
    val url = request.url
    if (url.scheme != "http" || url.port != 80 || url.host !in localHosts || url.username.isNotEmpty() ||
        url.password.isNotEmpty() || url.fragment != null || !chunkPath.matches(url.encodedPath)) return false
    val signed = request.tag(SignedBlock::class.java) ?: return false
    if (signed.expiresAt <= System.currentTimeMillis()) throw InvalidNodeGrant()
    return signed.url == url
}

internal fun cdnSteamClient(http: OkHttpClient) = SteamClient(SteamConfiguration.create { it.withHttpClient(http) })

internal fun contentHttp(video: Boolean, candidates: Int = 1,
    stats: ConnectionStats? = null,
    details: TransferTrace? = null,
    trace: (Diagnostic) -> Unit = {}): OkHttpClient {
    val callLimit = if (video) 60_000L else minOf(10_000L, MANIFEST_BUDGET_MS / candidates.coerceAtLeast(1))
    val logged = ConcurrentHashMap.newKeySet<Triple<String, Event, Int>>()
    val loggedRejects = ConcurrentHashMap.newKeySet<String>()
    return OkHttpClient.Builder().proxy(java.net.Proxy.NO_PROXY)
        .apply {
            if (details != null) eventListenerFactory { details.listener(it) }
            if (video) {
                // One extra request may race a slow block even when all workers are occupied.
                dispatcher(Dispatcher().apply { maxRequestsPerHost = MAX_VIDEO_READS + 1 })
                readTimeout(15, TimeUnit.SECONDS)
                addNetworkInterceptor { chain ->
                    val connection = chain.connection()
                    chain.request().tag(VideoBlock::class.java)?.address = connection?.socket()?.inetAddress
                    if (connection != null && chunkPath.matches(chain.request().url.encodedPath)) stats?.used(connection)
                    chain.proceed(chain.request())
                }
            }
            if (stats != null) {
                addInterceptor { chain ->
                    if (!chunkPath.matches(chain.request().url.encodedPath)) return@addInterceptor chain.proceed(chain.request())
                    stats.begin(chain.call())
                    try { chain.proceed(chain.request()) } finally { stats.end(chain.call()) }
                }
            }
        }
        .followRedirects(false)
        .connectTimeout(5, TimeUnit.SECONDS)
        .callTimeout(callLimit, TimeUnit.MILLISECONDS)
        .addInterceptor { chain ->
            val request = chain.request()
            if (!request.isHttps && (!video || !allowedChunkUrl(request) || request.method != "GET" ||
                    request.headers.size != 0)) {
                throw IOException("不允许的内容请求")
            }
            // JavaSteam uses uppercase hex. The desktop cache uses lowercase chunk paths.
            val outgoing = if (request.isHttps) request else request.newBuilder().url(
                request.url.newBuilder().encodedPath(request.url.encodedPath.lowercase()).build()
            ).build()
            val started = System.nanoTime()
            val response = chain.proceed(outgoing)
            fun logCache(event: Event, code: Int, fault: Fault? = null) {
                if (logged.add(Triple(request.url.host, event, code))) {
                    trace(Diagnostic(event, fault, cache = localHosts.indexOf(request.url.host) + 1,
                        status = code, ms = elapsedMs(started)))
                }
            }
            if (!request.isHttps && response.code in listOf(301, 302, 307, 308)) {
                // 缓存的授权只属于原主机，由调度器换节点重试同一块。
                logCache(Event.REDIRECT_HOST, response.code, Fault.INVALID)
                if (loggedRejects.add("redirect|${outgoing.url.host}|${response.code}")) {
                    details?.log("缓存拒绝转发 HTTP=${response.code}，改用其他节点")
                    if (BuildConfig.PRIVATE_DIAGNOSTICS) {
                        PrivacyLog.debug(
                            "下载缓存拒绝转发",
                            cacheRedirectDetails(outgoing.url, response.header("Location"), response.code),
                            failed = true,
                        )
                    }
                }
            } else if (!request.isHttps) {
                logCache(Event.CACHE_REPLY, response.code, Fault.HTTP.takeUnless { response.isSuccessful })
                if (!response.isSuccessful && (details != null || BuildConfig.PRIVATE_DIAGNOSTICS) &&
                    loggedRejects.add("reply|${outgoing.url.host}|${response.code}")) {
                    val safeHeader = Regex("[a-zA-Z0-9._/-]{1,48}")
                    val serverHeader = response.header("Server")?.trim()?.takeIf { safeHeader.matches(it) } ?: "无"
                    val blockReason = response.header("X-Block-Reason")?.trim()?.takeIf { safeHeader.matches(it) } ?: "无"
                    details?.log(
                        "缓存异常响应 源=${EndpointNames.host(outgoing.url.host)} HTTP=${response.code} " +
                            "Server=$serverHeader 拒绝原因=$blockReason",
                    )
                    if (BuildConfig.PRIVATE_DIAGNOSTICS) {
                        PrivacyLog.debug(
                            "下载缓存异常",
                            "缓存异常响应 源=${outgoing.url.host} HTTP=${response.code} " +
                                "Server=$serverHeader 拒绝原因=$blockReason",
                            failed = true,
                        )
                    }
                }
            }
            if (!response.isSuccessful) response.close() else {
                // Keep executeAsync cancellable until the body is consumed, including a stalled last byte.
                try {
                    val length = response.body.contentLength()
                    val block = request.tag(VideoBlock::class.java)
                    // A chunked response has no advertised length. readBlock enforces the manifest length itself.
                    if (length > MAX_RESPONSE_BYTES || (!request.isHttps && block == null && length <= 0)) {
                        throw InvalidContentBlock()
                    }
                    if (block != null) {
                        stats?.headers(System.nanoTime() - started)
                        response.body.readBlock(block, stats, chain.call(), trackProgress = details != null)
                    } else if (response.body.source().request(MAX_RESPONSE_BYTES + 1)) throw InvalidContentBlock()
                } catch (e: Exception) {
                    response.close()
                    throw e
                }
            }
            response
        }
        .build()
}

internal data class ContentRoutes(val secure: List<Server>, val local: List<Server>, val backup: List<Server>) {
    fun metadataNodes() = ContentNodes(secure, backup)

    fun videoNodes(preferred: Server?, recent: Server? = null): ContentNodes {
        fun Server.routeKey() = protocol to vHost
        val backupKeys = backup.map { it.routeKey() }.toSet()
        val primary = buildList {
            recent?.let(::add)
            addAll(local)
            preferred?.let(::add)
            addAll(secure)
        }.filterNot { it.routeKey() in backupKeys }.distinctBy { it.routeKey() }
        val fallback = backup.distinctBy { it.routeKey() }.filterNot { it.routeKey() in primary.map { it.routeKey() } }
        return ContentNodes(primary, emptyList(), fallback)
    }
}

private fun Server.eligible() = !useAsProxy && !steamChinaOnly && !host.isNullOrBlank() && !vHost.isNullOrBlank() &&
    (type == null || type == "CDN" || type == "SteamCache") && (allowedAppIds.isEmpty() || APP_ID in allowedAppIds)

internal fun Server.localCache() = protocol == Server.ConnectionProtocol.HTTP && host in localHosts &&
    host == vHost && port == 80 && eligible()

private fun Server.isBackup() = host == backupHost || vHost == backupHost

internal fun contentRoutes(
    servers: List<Server>, nearby: List<Server>? = emptyList(), onNewNetwork: Boolean = false,
): ContentRoutes {
    val (listedBackup, primary) = servers.filter {
        it.eligible() && it.protocol == Server.ConnectionProtocol.HTTPS
    }.partition { it.isBackup() }
    val extra = nearby.orEmpty().mapNotNull { candidate ->
        if (!candidate.eligible() || candidate.protocol != Server.ConnectionProtocol.HTTPS ||
            candidate.isBackup()) return@mapNotNull null
        val original = servers.firstOrNull { it.host == candidate.host || it.vHost == candidate.host }
        when {
            original == null -> candidate
            onNewNetwork && original in primary && original.vHost == candidate.vHost -> original
            else -> null
        }
    }
    val initial = primary.distinctBy { it.vHost }.take(6)
    // 原网络已占满六个名额时仍让新网络的就近节点参与竞速。
    val limit = if (onNewNetwork) maxOf(6, initial.size + 2) else 6
    val secure = (initial + extra).distinctBy { it.vHost }.take(limit)
    val local = (servers.filter { it.localCache() } + nearby.orEmpty().filter { cache ->
        cache.localCache() && servers.none { it.host == cache.host || it.vHost == cache.host }
    }).distinctBy { it.host }
    val backup = if (servers.any { it.isBackup() }) listedBackup.take(1)
        else listOf(Server.fromHostAndPort(backupHost, 443))
    return ContentRoutes(secure, local, backup)
}

internal fun needsLocalDirectory(servers: List<Server>) =
    servers.none { it.localCache() } || contentRoutes(servers).secure.size < 2

internal suspend fun nearbyCaches(http: OkHttpClient, trace: (Diagnostic) -> Unit): List<Server>? {
    val request = Request.Builder()
        .url("https://api.steampowered.com/IContentServerDirectoryService/GetServersForSteamPipe/v1/?cell_id=0&max_servers=60")
        .build()
    return try {
        val client = http.newBuilder().callTimeout(4, TimeUnit.SECONDS).build()
        client.newCall(request).executeAsync().use { response ->
            if (!response.isSuccessful) {
                trace(Diagnostic(Event.CDN_DIRECTORY, Fault.HTTP, status = response.code))
                return if (retryableCdnStatus(response.code)) null else emptyList()
            }
            val servers = JSONObject(response.body.string()).getJSONObject("response").getJSONArray("servers")
            (0 until servers.length()).mapNotNull { i ->
                val entry = servers.getJSONObject(i)
                val host = entry.optString("host")
                val apps = entry.optJSONArray("allowed_app_ids")
                if (host != entry.optString("vhost") || entry.optBoolean("use_as_proxy") ||
                    entry.optBoolean("steam_china_only") || (apps != null && apps.length() > 0 &&
                        (0 until apps.length()).none { apps.optInt(it) == APP_ID })) return@mapNotNull null
                val type = entry.optString("type")
                when (entry.optString("https_support")) {
                    "unavailable" if host in localHosts && type == "CDN" -> Server.fromHostAndPort(host, 80)
                    "mandatory" if (type == "SteamCache" || type == "CDN") &&
                        host.matches(Regex("[a-z0-9.-]+\\.steamcontent\\.com")) -> Server.fromHostAndPort(host, 443)
                    else -> null
                }
            }.also { list ->
                trace(Diagnostic(Event.CDN_DIRECTORY, http = list.count { it.port == 80 },
                    https = list.count { it.port == 443 }))
                if (BuildConfig.PRIVATE_DIAGNOSTICS) {
                    val sample = list.take(8).joinToString(",") { "${it.host.orEmpty()}:${it.port}" }
                    PrivacyLog.debug("补查节点目录", "http=${list.count { it.port == 80 }} https=${list.count { it.port == 443 }} sample=[$sample]")
                }
            }
        }
    } catch (_: InterruptedIOException) {
        currentCoroutineContext().ensureActive()
        trace(Diagnostic(Event.CDN_DIRECTORY, Fault.TIMEOUT))
        null
    } catch (e: IOException) {
        currentCoroutineContext().ensureActive()
        trace(Diagnostic(Event.CDN_DIRECTORY, Fault.of(e)))
        null
    } catch (e: Exception) {
        currentCoroutineContext().ensureActive()
        trace(Diagnostic(Event.CDN_DIRECTORY, Fault.of(e)))
        emptyList()
    }
}
