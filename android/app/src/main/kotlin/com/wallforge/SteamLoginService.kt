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
import android.os.IBinder

internal object SteamLoginKeepAlive {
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
    private var owner = -1

    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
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
        return START_NOT_STICKY
    }

    override fun onTimeout(startId: Int) = timeout(startId)

    override fun onTimeout(startId: Int, fgsType: Int) = timeout(startId)

    private fun timeout(startId: Int) {
        RuntimeState.loginKeepAliveExpired(owner)
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf(startId)
    }

    companion object {
        internal const val EXTRA_OWNER = "owner"
        private const val NOTIFICATION_ID = 431961
    }
}
