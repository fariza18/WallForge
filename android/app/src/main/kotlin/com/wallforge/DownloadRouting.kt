package com.wallforge

import `in`.dragonbra.javasteam.steam.cdn.Server
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import okhttp3.OkHttpClient

// All encrypted content shares route discovery; metadata keeps its separate HTTPS-only nodes.
internal class DownloadRouting(
    scope: CoroutineScope,
    private val servers: List<Server>,
    private val http: OkHttpClient,
    private val network: () -> Long?,
    private val history: RouteHistory,
    private val monitor: SpeedMonitor,
    private val labels: NodeLabels,
    private val trace: (Diagnostic) -> Unit,
    private val details: TransferTrace?,
    private val preAuthorize: suspend (ContentNodes) -> Int = { 0 },
    private val prepareLocal: suspend (forceReconnect: Boolean) -> Boolean = { true },
    private val refreshDebounceMs: Long = 500L,
) {
    private val initialHandle = network()
    private val nearby = if (needsLocalDirectory(servers)) scope.async { nearbyCaches(http, trace) } else null
    private val stateLock = Any()
    private var activeNodes: ContentNodes? = null
    private var activeScope: CoroutineScope? = null
    private var generation = 0L
    private var currentHandle: Long? = null
    private var networkChanged = false
    private var refreshJob: Job? = null

    private data class NetworkSwitch(
        val nodes: ContentNodes,
        val scope: CoroutineScope,
        val previous: Long?,
        val generation: Long,
    )

    private fun matches(nodes: ContentNodes, handle: Long?, revision: Long) = synchronized(stateLock) {
        activeNodes === nodes && generation == revision && currentHandle == handle && network() == handle
    }

    private suspend fun supplement(
        nodes: ContentNodes, handle: Long?, revision: Long, found: List<Server>,
    ) {
        val updated = contentRoutes(servers, found, onNewNetwork = revision > 0)
        fun add(candidates: List<Server>) = synchronized(stateLock) {
            matches(nodes, handle, revision) && nodes.addPrimary(candidates)
        }
        if (!matches(nodes, handle, revision)) return
        // HTTPS 可以立即测速，不必等 Steam 会话续连。
        val addedSecure = add(updated.secure)
        var addedLocal = false
        val newCaches = updated.local.filter { candidate -> nodes.localServers().none { it.host == candidate.host } }
        if (newCaches.isNotEmpty() && safePrepareLocal(false) && matches(nodes, handle, revision)) {
            val probe = ContentNodes(newCaches)
            var authorized = preAuthorize(probe)
            if (authorized == 0 && matches(nodes, handle, revision) && safePrepareLocal(true) &&
                matches(nodes, handle, revision)) {
                authorized = preAuthorize(probe)
            }
            if (authorized > 0) addedLocal = add(newCaches)
        }
        if ((addedSecure || addedLocal) && matches(nodes, handle, revision)) {
            logRoutes(updated.copy(local = nodes.localServers()))
        }
    }

    private suspend fun safePrepareLocal(forceReconnect: Boolean): Boolean = try {
        prepareLocal(forceReconnect)
    } catch (e: CancellationException) {
        throw e
    } catch (_: Exception) {
        false
    }

    private fun launchDirectoryRefresh(
        transferScope: CoroutineScope,
        nodes: ContentNodes,
        handle: Long,
        revision: Long,
        debounce: Boolean,
        reason: String,
    ) {
        val job = transferScope.launch {
            details?.log(reason)
            http.connectionPool.evictAll()
            if (debounce && refreshDebounceMs > 0) delay(refreshDebounceMs)
            if (!matches(nodes, handle, revision)) return@launch
            var found = nearbyCaches(http, trace)
            for (retryDelay in listOf(1500L, 3000L)) {
                if (found != null || !matches(nodes, handle, revision)) break
                if (refreshDebounceMs > 0) delay(retryDelay)
                if (!matches(nodes, handle, revision)) return@launch
                found = nearbyCaches(http, trace)
            }
            if (found != null) supplement(nodes, handle, revision, found)
        }
        synchronized(stateLock) {
            if (generation == revision && activeNodes === nodes) refreshJob = job else job.cancel()
        }
    }

    fun onNetworkSample(activeNetwork: Network) {
        if (activeNetwork == Network.OFFLINE) return
        val handle = network() ?: return
        val change = synchronized(stateLock) {
            val nodes = activeNodes ?: return
            val transferScope = activeScope ?: return
            val previous = currentHandle
            if (handle == previous) return
            currentHandle = handle
            networkChanged = true
            nodes.onNetworkChanged()
            monitor.reset()
            refreshJob?.cancel()
            NetworkSwitch(nodes, transferScope, previous, ++generation)
        }
        launchDirectoryRefresh(
            change.scope,
            change.nodes,
            handle,
            change.generation,
            debounce = true,
            reason = "网络切换 ${change.previous} → $handle ${activeNetwork.label}，重置节点测速并重查目录",
        )
    }

    suspend fun <T> transfer(preferred: Server?, block: suspend (ContentNodes) -> T): T = coroutineScope {
        val route = network()
        val switchedBeforeTransfer = route != null && route != initialHandle
        if (switchedBeforeTransfer) nearby?.cancel()
        val lateDirectory = if (switchedBeforeTransfer) null else nearby?.takeUnless { it.isCompleted }
        val initialNearby = if (switchedBeforeTransfer || lateDirectory != null) emptyList() else nearby?.await()
        val routes = contentRoutes(servers, initialNearby)
        logRoutes(routes)
        val recent = if (switchedBeforeTransfer) null
            else route?.let { history.recall(it, routes.local + routes.secure + routes.backup) }
        val nodes = routes.videoNodes(preferred, recent?.first)
        details?.log("清单成功节点=${preferred?.let { labels.forServer(it) }} " +
            "近期优选=${recent?.let { labels.forServer(it.first) }} 参考速度=${recent?.second ?: 0}B/s")
        if (recent != null) trace(Diagnostic(Event.PREFERRED, node = labels.forServer(recent.first)))
        monitor.reset(recent?.second ?: 0L)
        synchronized(stateLock) {
            activeNodes = nodes
            activeScope = this
            generation = if (switchedBeforeTransfer) 1L else 0L
            currentHandle = route
            networkChanged = switchedBeforeTransfer
        }
        val preauthorization = launch { preAuthorize(nodes) }
        val supplement = lateDirectory?.let { lookup -> launch {
            val found = lookup.await() ?: return@launch
            supplement(nodes, route, 0L, found)
        } }
        if (switchedBeforeTransfer) {
            launchDirectoryRefresh(
                this,
                nodes,
                route,
                1L,
                debounce = false,
                reason = "传输前网络已切换 $initialHandle → $route，按新网络重查目录",
            )
        }
        try {
            block(nodes)
        } finally {
            val changed = synchronized(stateLock) {
                refreshJob?.cancel()
                refreshJob = null
                activeNodes = null
                activeScope = null
                networkChanged
            }
            preauthorization.cancel()
            supplement?.cancel()
            nearby?.cancel()
            if (!changed && route != null && network() == route) {
                nodes.winner()?.let { history.remember(route, it, monitor.baseline) }
            }
        }
    }

    private fun logRoutes(routes: ContentRoutes) {
        trace(Diagnostic(Event.CDN_CANDIDATES, http = routes.local.size,
            https = routes.secure.size + routes.backup.size, backup = routes.backup.size))
        details?.log("候选 " + (routes.local + routes.secure + routes.backup).joinToString { server ->
            "${server.protocol} ${EndpointNames.host(server.vHost.orEmpty())}:${server.port} 备用=${server in routes.backup}"
        })
    }

    fun close() {
        synchronized(stateLock) {
            refreshJob?.cancel()
            refreshJob = null
        }
        nearby?.cancel()
    }
}
