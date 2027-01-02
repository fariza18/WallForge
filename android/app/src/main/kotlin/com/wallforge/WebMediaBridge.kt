package com.wallforge

import android.content.ComponentName
import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.service.notification.NotificationListenerService
import java.io.ByteArrayOutputStream
import java.util.concurrent.CopyOnWriteArraySet
import java.util.concurrent.Executors
import org.json.JSONObject

class WebWallpaperMediaService : NotificationListenerService() {
    override fun onListenerConnected() { super.onListenerConnected(); WebMediaBridge.refresh(this) }
    override fun onListenerDisconnected() { WebMediaBridge.disconnect(); super.onListenerDisconnected() }
}

internal object WebMediaBridge {
    private data class ArtworkKey(
        val mediaId: String,
        val title: String,
        val artist: String,
        val album: String,
        val artUri: String,
        val width: Int,
        val height: Int,
        val sampleHash: Int,
    )

    private val handler = Handler(Looper.getMainLooper())
    private val artworkExecutor = Executors.newSingleThreadExecutor { task ->
        Thread(task, "wallforge-media-art").apply { isDaemon = true }
    }
    private val observers = CopyOnWriteArraySet<(JSONObject) -> Unit>()
    private var context: Context? = null
    private var manager: MediaSessionManager? = null
    private var controller: MediaController? = null
    private var currentMetadata: MediaMetadata? = null
    private var registered = false
    private var cached = JSONObject().put("Status", JSONObject().put("enabled", false))
    private var cachedArtworkKey: ArtworkKey? = null
    private var cachedThumbnail: JSONObject = emptyThumbnail()
    @Volatile private var thumbnailVersion = 0L
    private val sessions = MediaSessionManager.OnActiveSessionsChangedListener { select(it.orEmpty()) }
    private val callback = object : MediaController.Callback() {
        override fun onMetadataChanged(metadata: MediaMetadata?) {
            currentMetadata = metadata
            schedule()
        }
        override fun onPlaybackStateChanged(state: PlaybackState?) {
            syncTicker()
            schedule()
        }
        override fun onSessionDestroyed() {
            controller?.unregisterCallback(this)
            controller = null
            currentMetadata = null
            syncTicker()
            refreshSessions()
        }
    }
    private val publish = Runnable { emit() }
    private val ticker = object : Runnable {
        override fun run() {
            if (!shouldTick()) return
            emit(timelineOnly = true)
            if (shouldTick()) handler.postDelayed(this, 1000)
        }
    }

    private fun shouldTick(): Boolean =
        registered &&
            observers.isNotEmpty() &&
            controller?.playbackState?.state == PlaybackState.STATE_PLAYING

    private fun syncTicker() {
        handler.removeCallbacks(ticker)
        if (shouldTick()) handler.postDelayed(ticker, 1000)
    }

    fun enabled(context: Context): Boolean {
        val target = ComponentName(context, WebWallpaperMediaService::class.java)
        return Settings.Secure.getString(context.contentResolver, "enabled_notification_listeners")
            .orEmpty().split(':').any { ComponentName.unflattenFromString(it) == target }
    }

    fun observe(app: Context, listener: (JSONObject) -> Unit): () -> Unit {
        observers.add(listener)
        refresh(app)
        listener(cached)
        syncTicker()
        return {
            observers.remove(listener)
            if (observers.isEmpty()) {
                handler.removeCallbacks(ticker)
                handler.removeCallbacks(publish)
                disconnect()
            }
        }
    }

    fun refresh(app: Context) {
        context = app.applicationContext
        if (observers.isEmpty()) return
        if (!enabled(app)) { disconnect(); return }
        if (!registered) {
            try {
                manager = app.getSystemService(MediaSessionManager::class.java)
                manager?.addOnActiveSessionsChangedListener(sessions,
                    ComponentName(app, WebWallpaperMediaService::class.java), handler)
                registered = manager != null
            } catch (_: SecurityException) { disconnect(); return }
        }
        refreshSessions()
    }

    fun publishCurrent(app: Context) {
        refresh(app)
        emit()
    }

    private fun refreshSessions() {
        val app = context ?: return
        try {
            select(manager?.getActiveSessions(ComponentName(app, WebWallpaperMediaService::class.java)).orEmpty())
        } catch (_: SecurityException) { disconnect() }
    }

    private fun select(list: List<MediaController>) {
        val next = list.firstOrNull { it.playbackState?.state == PlaybackState.STATE_PLAYING } ?: list.firstOrNull()
        if (controller?.sessionToken != next?.sessionToken) {
            controller?.unregisterCallback(callback)
            controller = next
            currentMetadata = next?.metadata
            controller?.registerCallback(callback, handler)
        }
        syncTicker()
        schedule()
    }

    private fun schedule() {
        handler.removeCallbacks(publish)
        handler.postDelayed(publish, 150)
    }

    fun disconnect() {
        handler.removeCallbacks(ticker)
        if (registered) runCatching { manager?.removeOnActiveSessionsChangedListener(sessions) }
        registered = false
        controller?.unregisterCallback(callback)
        controller = null
        currentMetadata = null
        thumbnailVersion++
        cachedArtworkKey = null
        cachedThumbnail = emptyThumbnail()
        cached = JSONObject().put("Status", JSONObject().put("enabled", false))
            .put("Properties", JSONObject()).put("Thumbnail", cachedThumbnail)
            .put("Playback", JSONObject().put("state", 0))
            .put("Timeline", JSONObject().put("position", 0).put("duration", 0))
        observers.forEach { it(cached) }
    }

    private fun emit(timelineOnly: Boolean = false) {
        val app = context ?: return
        if (!enabled(app)) {
            if (registered || cached.optJSONObject("Status")?.optBoolean("enabled") == true) disconnect()
            return
        }
        val metadata = currentMetadata ?: controller?.metadata?.also { currentMetadata = it }
        val playback = controller?.playbackState
        val duration = metadata?.getLong(MediaMetadata.METADATA_KEY_DURATION) ?: 0
        val elapsed = playback?.takeIf { it.state == PlaybackState.STATE_PLAYING }?.let {
            ((android.os.SystemClock.elapsedRealtime() - it.lastPositionUpdateTime) * it.playbackSpeed).toLong()
        } ?: 0L
        val position = ((playback?.position ?: 0) + elapsed).coerceIn(0, duration.coerceAtLeast(0))
        val events = JSONObject().put("Timeline", JSONObject().put("position", position / 1000.0).put("duration", duration / 1000.0))
        if (!timelineOnly) {
            val title = metadata?.getString(MediaMetadata.METADATA_KEY_TITLE).orEmpty().take(1000)
            val artist = metadata?.getString(MediaMetadata.METADATA_KEY_ARTIST).orEmpty().take(1000)
            val album = metadata?.getString(MediaMetadata.METADATA_KEY_ALBUM).orEmpty().take(1000)
            val properties = JSONObject()
                .put("title", title)
                .put("subTitle", metadata?.getString(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE).orEmpty().take(1000))
                .put("subtitle", metadata?.getString(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE).orEmpty().take(1000))
                .put("artist", artist)
                .put("albumTitle", album)
                .put("albumArtist", metadata?.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST).orEmpty().take(1000))
                .put("genres", metadata?.getString(MediaMetadata.METADATA_KEY_GENRE).orEmpty().take(1000))
                .put("contentType", if (title.isBlank()) "" else "music")
            events.put("Status", JSONObject().put("enabled", true)).put("Properties", properties)
                .put("Playback", JSONObject().put("state", when (playback?.state) {
                    PlaybackState.STATE_PLAYING -> 1
                    PlaybackState.STATE_PAUSED, PlaybackState.STATE_BUFFERING,
                    PlaybackState.STATE_CONNECTING, PlaybackState.STATE_FAST_FORWARDING,
                    PlaybackState.STATE_REWINDING, PlaybackState.STATE_SKIPPING_TO_NEXT,
                    PlaybackState.STATE_SKIPPING_TO_PREVIOUS -> 2
                    else -> 0
                }))
                .put("Thumbnail", resolveThumbnail(metadata, title, artist, album))
            cached = events
        }
        observers.forEach { runCatching { it(events) } }
    }

    private fun resolveThumbnail(
        metadata: MediaMetadata?,
        title: String,
        artist: String,
        album: String,
    ): JSONObject {
        val art = metadata?.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART)
            ?: metadata?.getBitmap(MediaMetadata.METADATA_KEY_ART)
        if (art == null || art.isRecycled) {
            thumbnailVersion++
            cachedArtworkKey = null
            cachedThumbnail = emptyThumbnail()
            return cachedThumbnail
        }
        val key = ArtworkKey(
            mediaId = metadata?.getString(MediaMetadata.METADATA_KEY_MEDIA_ID).orEmpty(),
            title = title,
            artist = artist,
            album = album,
            artUri = metadata?.getString(MediaMetadata.METADATA_KEY_ALBUM_ART_URI)
                ?: metadata?.getString(MediaMetadata.METADATA_KEY_ART_URI).orEmpty(),
            width = art.width,
            height = art.height,
            sampleHash = sampleArtworkHash(art),
        )
        if (key == cachedArtworkKey) return cachedThumbnail
        val version = ++thumbnailVersion
        cachedArtworkKey = key
        // Encode album art and extract palette off the main thread without flashing an empty thumbnail.
        artworkExecutor.execute {
            if (version != thumbnailVersion) return@execute
            val encoded = encodeThumbnail(art)
            if (version != thumbnailVersion) return@execute
            handler.post {
                if (!registered || version != thumbnailVersion || observers.isEmpty()) return@post
                cachedThumbnail = encoded
                cached.put("Thumbnail", encoded)
                val update = JSONObject().put("Thumbnail", encoded)
                observers.forEach { runCatching { it(update) } }
            }
        }
        return cachedThumbnail
    }

    private fun sampleArtworkHash(art: Bitmap): Int {
        if (art.width <= 0 || art.height <= 0) return 0
        var hash = 17
        for (ry in 0..2) {
            val y = (art.height - 1) * ry / 2
            for (rx in 0..2) {
                val x = (art.width - 1) * rx / 2
                hash = 31 * hash + runCatching { art.getPixel(x, y) }.getOrDefault(0)
            }
        }
        return hash
    }

    private fun emptyThumbnail(): JSONObject {
        val result = JSONObject().put("thumbnail", "data:image/png;base64,")
        WebMediaColor.palette(intArrayOf()).forEach { (key, value) -> result.put(key, value) }
        return result
    }

    private fun encodeThumbnail(art: Bitmap): JSONObject {
        val result = emptyThumbnail()
        if (art.isRecycled) return result
        var bitmap: Bitmap? = null
        try {
            val scale = minOf(1.0, 160.0 / maxOf(art.width, art.height))
            bitmap = Bitmap.createScaledBitmap(art, (art.width * scale).toInt().coerceAtLeast(1),
                (art.height * scale).toInt().coerceAtLeast(1), true)
            val pixels = IntArray(bitmap.width * bitmap.height)
            bitmap.getPixels(pixels, 0, bitmap.width, 0, 0, bitmap.width, bitmap.height)
            val bytes = ByteArrayOutputStream().also { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }.toByteArray()
            result.put("thumbnail", "data:image/png;base64," +
                android.util.Base64.encodeToString(bytes, android.util.Base64.NO_WRAP))
            WebMediaColor.palette(pixels).forEach { (key, value) -> result.put(key, value) }
        } catch (_: Exception) { /* Artwork is optional. */ }
        catch (_: OutOfMemoryError) { /* Keep metadata available on constrained devices. */ }
        finally { if (bitmap !== art) bitmap?.recycle() }
        return result
    }
}
