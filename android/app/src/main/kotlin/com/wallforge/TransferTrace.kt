package com.wallforge

import java.io.IOException
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Proxy
import java.util.WeakHashMap
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger
import okhttp3.Call
import okhttp3.Connection
import okhttp3.Dispatcher
import okhttp3.EventListener
import okhttp3.Handshake
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response

// A call can span multiple addresses and HTTP exchanges. IDs are local to one download attempt.
internal class TransferTrace(private val output: (String) -> Unit) {
    fun log(detail: String) = output(detail)
    private val connections = WeakHashMap<Connection, Int>()
    private var nextConnection = 0
    private val nextCall = AtomicInteger()
    private val active = ConcurrentHashMap<Int, Exchange>()
    private var lastNetwork: Long? = null

    fun listener(call: Call): EventListener = Exchange(nextCall.incrementAndGet(), call.request())

    fun sample(speed: Long, received: Long, written: Long, network: Network, state: String, handle: Long? = null) {
        if (handle != lastNetwork) {
            log("默认网络 ${lastNetwork ?: "未知"} → ${handle ?: "未知"} ${network.label}")
            lastNetwork = handle
        }
        val inflight = active.values.mapNotNull { it.progress() }.joinToString(" | ")
        log("采样 ${network.label} $state 近3秒=${speed}B/s 累计收=${received}B 已写=${written}B · $inflight")
    }

    @Synchronized private fun connectionId(connection: Connection): String {
        val known = connections[connection]
        if (known != null) return "C$known 复用"
        connections[connection] = ++nextConnection
        return "C$nextConnection 新建"
    }

    private inner class Exchange(val id: Int, request: Request) : EventListener() {
        private val block = request.tag(VideoBlock::class.java)
        private val stage = when {
            block != null -> "块@${block.offset}"
            "/manifest/" in request.url.encodedPath -> "清单"
            "/chunk/" in request.url.encodedPath -> "描述"
            else -> "目录"
        }
        private val start = System.nanoTime()
        private var dns = start
        private var tls = start
        private val connects = ConcurrentHashMap<InetSocketAddress, Long>()
        private var sent = start
        private var headers = start
        private var body = start
        private var queue = start
        @Volatile private var connection = "待连接"

        private fun event(text: String) = log("R$id $stage +${elapsedMs(start)}ms · $text")

        fun progress(): String? {
            val data = block ?: return null
            val last = data.lastRead.takeIf { it != 0L } ?: start
            return "R$id $connection ${data.received}/${data.raw.size}B 距收=${elapsedMs(last)}ms 已用=${elapsedMs(start)}ms"
        }

        override fun callStart(call: Call) {
            active[id] = this
            val url = call.request().url
            event("开始 ${url.scheme} ${EndpointNames.host(url.host)}:${url.port}")
        }

        override fun dispatcherQueueStart(call: Call, dispatcher: Dispatcher) { queue = System.nanoTime() }
        override fun dispatcherQueueEnd(call: Call, dispatcher: Dispatcher) { event("调度等待=${elapsedMs(queue)}ms") }
        override fun dnsStart(call: Call, domainName: String) { dns = System.nanoTime() }
        override fun dnsEnd(call: Call, domainName: String, inetAddressList: List<InetAddress>) {
            val addresses = inetAddressList.joinToString(",") { EndpointNames.address(it) }
            event("DNS ${EndpointNames.host(domainName)} ${elapsedMs(dns)}ms [$addresses]")
        }

        override fun connectStart(call: Call, inetSocketAddress: InetSocketAddress, proxy: Proxy) {
            connects[inetSocketAddress] = System.nanoTime()
            event("开始建连 ${EndpointNames.address(inetSocketAddress.address)}:${inetSocketAddress.port}")
        }
        override fun secureConnectStart(call: Call) { tls = System.nanoTime() }
        override fun secureConnectEnd(call: Call, handshake: Handshake?) {
            event("TLS ${handshake?.tlsVersion?.javaName} ${elapsedMs(tls)}ms")
        }
        override fun connectEnd(call: Call, inetSocketAddress: InetSocketAddress, proxy: Proxy, protocol: Protocol?) {
            val duration = elapsedMs(connects.remove(inetSocketAddress) ?: start)
            event("建连完成 ${EndpointNames.address(inetSocketAddress.address)} $protocol ${duration}ms")
        }
        override fun connectFailed(call: Call, inetSocketAddress: InetSocketAddress, proxy: Proxy, protocol: Protocol?, ioe: IOException) {
            val duration = elapsedMs(connects.remove(inetSocketAddress) ?: start)
            event("建连失败 ${EndpointNames.address(inetSocketAddress.address)} ${duration}ms ${failure(ioe)}")
        }
        override fun connectionAcquired(call: Call, connection: Connection) {
            val info = connectionId(connection)
            this.connection = info.substringBefore(' ')
            event("$info ${connection.protocol()} ${EndpointNames.address(connection.socket().inetAddress)}")
        }
        override fun requestHeadersEnd(call: Call, request: Request) {
            sent = System.nanoTime()
            event("$connection 请求 ${request.url.scheme} ${EndpointNames.host(request.url.host)}")
        }
        override fun responseHeadersEnd(call: Call, response: Response) {
            headers = System.nanoTime()
            val age = response.header("Age")?.toLongOrNull()
            val hit = response.header("X-Cache")?.split(',')?.take(4)?.map { it.trim().substringBefore('-') }
                ?.filter { it in setOf("HIT", "MISS", "PASS", "STALE") }.orEmpty()
            val edge = response.header("X-Served-By")?.split(',')?.take(4)?.map { it.trim() }
                ?.filter { edgeName.matches(it) }?.joinToString { EndpointNames.host(it) }.orEmpty()
            val extra = buildString {
                safeHeader(response.header("Server"))?.let { append(" Server=$it") }
                safeHeader(response.header("X-Redirect-Route"))?.let { append(" 路由=$it") }
                safeHeader(response.header("X-Block-Reason"))?.let { append(" 拒绝原因=$it") }
                safeHeader(response.header("Via"))?.let { append(" Via=$it") }
                response.header("Location")?.let { rawLocation ->
                    val resolved = call.request().url.resolve(rawLocation)
                    if (resolved == null) {
                        append(" Location=无效")
                    } else {
                        val keys = resolved.queryParameterNames
                            .filter { queryKeyToken.matches(it) }
                            .sorted()
                            .joinToString(",")
                            .ifEmpty { "无" }
                        append(" Location=${resolved.scheme}://${EndpointNames.host(resolved.host)}:${resolved.port}")
                        append(" 参数键=[$keys]")
                    }
                }
            }
            event("$connection HTTP ${response.code} 等头=${elapsedMs(sent)}ms 长度=${response.header("Content-Length")?.toLongOrNull() ?: -1} " +
                "缓存=${hit.joinToString(",").ifEmpty { "未知" }} Age=${age ?: -1} 边缘=${edge.ifEmpty { "未知" }}$extra")
        }
        override fun responseBodyStart(call: Call) {
            body = System.nanoTime()
            event("$connection 正文首读 等待=${elapsedMs(headers)}ms")
        }
        override fun responseBodyEnd(call: Call, byteCount: Long) {
            event("$connection 正文结束 ${byteCount}B 耗时=${elapsedMs(body)}ms")
        }
        override fun responseFailed(call: Call, ioe: IOException) { event("$connection 响应失败 ${failure(ioe)}") }
        override fun requestFailed(call: Call, ioe: IOException) { event("$connection 请求失败 ${failure(ioe)}") }
        override fun retryDecision(call: Call, exception: IOException, retry: Boolean) {
            event("底层重试=$retry ${failure(exception)}")
        }
        override fun canceled(call: Call) {
            active.remove(id)
            event("取消请求 ${progress().orEmpty()}")
        }
        override fun callFailed(call: Call, ioe: IOException) {
            active.remove(id)
            event("请求结束 ${failure(ioe)} 取消=${call.isCanceled()} ${progress().orEmpty()}")
        }
        override fun callEnd(call: Call) {
            active.remove(id)
            event("请求结束 $connection")
        }
    }

    companion object {
        private val edgeName = Regex("cache-[a-zA-Z0-9-]{1,64}")
        private val headerToken = Regex("[a-zA-Z0-9._/: ,-]{1,64}")
        private val queryKeyToken = Regex("[a-zA-Z0-9_-]{1,24}")
        private fun safeHeader(value: String?) = value?.trim()?.take(64)?.takeIf { it.isNotEmpty() && headerToken.matches(it) }
        fun failure(error: Throwable): String {
            val base = "${Fault.of(error).label} ${error.javaClass.simpleName}"
            if (!BuildConfig.PRIVATE_DIAGNOSTICS) return base
            val msg = error.message?.takeIf(String::isNotBlank)?.let {
                PrivacyLog.scrubSecretText(it).replace('\t', ' ').replace('\n', ' ').replace('\r', ' ').take(160)
            }
            return if (msg.isNullOrBlank()) base else "$base ($msg)"
        }
    }
}
