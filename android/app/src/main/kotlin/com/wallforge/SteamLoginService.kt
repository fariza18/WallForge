package com.wallforge

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.PowerManager

internal object SteamLoginKeepAlive {
    const val TIMEOUT_MS = 165_000L
    private var generation: Int? = null

    @Synchronized
    fun start(context: Context, owner: Int) {
        context.startForegroundService(
            Intent(context, SteamLoginService::class.java).putExtra(SteamLoginService.EXTRA_OWNER, owner),
        )
        generation = owner
    }

    @Synchronized
    fun stop(context: Context, owner: Int) {
        if (generation != owner) return
        generation = null
        context.stopService(Intent(context, SteamLoginService::class.java))
    }
}

class SteamLoginService : Service() {
    private val manager by lazy { getSystemService(NotificationManager::class.java) }
    private val wakeLock by lazy {
        getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "$packageName:SteamLogin")
            .apply { setReferenceCounted(false) }
    }
    private var owner = -1
    private var latestStartId = 0

    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        latestStartId = startId
        owner = intent?.getIntExtra(EXTRA_OWNER, -1) ?: -1
        val channelId = "steam_login"
        if (Build.VERSION.SDK_INT >= 26 && manager.getNotificationChannel(channelId) == null) {
            manager.createNotificationChannel(
                NotificationChannel(channelId, "Steam 登录", NotificationManager.IMPORTANCE_LOW).apply {
                    setShowBadge(false)
                },
            )
        }
        val open = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val notification = Notification.Builder(this, channelId)
            .setSmallIcon(android.R.drawable.stat_notify_sync)
            .setCategory(Notification.CATEGORY_SERVICE)
            .setContentTitle("轻幕正在登录 Steam")
            .setContentText("身份验证进行中，完成后返回轻幕")
            .setContentIntent(open)
            .setShowWhen(false)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .apply {
                if (Build.VERSION.SDK_INT >= 31) setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
            }
            .build()
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SHORT_SERVICE,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
        // A foreground service raises process priority but does not keep the CPU awake.
        wakeLock.acquire(SteamLoginKeepAlive.TIMEOUT_MS)
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        if (wakeLock.isHeld) wakeLock.release()
        super.onDestroy()
    }

    override fun onTimeout(startId: Int) = timeout(startId)

    override fun onTimeout(startId: Int, fgsType: Int) = timeout(startId)

    private fun timeout(startId: Int) {
        if (startId != latestStartId) return
        RuntimeState.loginKeepAliveExpired(owner)
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf(startId)
    }

    companion object {
        internal const val EXTRA_OWNER = "owner"
        private const val NOTIFICATION_ID = 431961
    }
}
