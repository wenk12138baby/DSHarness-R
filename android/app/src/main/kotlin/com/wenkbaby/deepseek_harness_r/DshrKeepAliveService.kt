package com.wenkbaby.deepseek_harness_r

import android.app.ActivityManager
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

/**
 * 0.2.0 后台保持连接：前台服务框架。
 *
 * 这一版只做「框架」：启动后常驻一条静默通知（IMPORTANCE_LOW，不响、不震、
 * 不弹横幅），让系统把 App 视为前台进程、降低被杀概率。真正的事件监听 /
 * 系统通知弹出留到 0.2.1（需长连接 + 事件桥）。
 *
 * targetSdk 36 必须在 Manifest 声明 foregroundServiceType="dataSync"，
 * 且 startForeground 传 ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC，否则启动即崩。
 * 用纯 framework Notification.Builder（minSdk 26 起可用），不引入 androidx 依赖。
 */
class DshrKeepAliveService : Service() {
    companion object {
        const val CHANNEL_ID = "dshr_keepalive"
        const val NOTIFICATION_ID = 4301
        private const val ACTION_START = "dshr.keepalive.start"
        private const val ACTION_STOP = "dshr.keepalive.stop"

        fun start(context: Context) {
            val intent = Intent(context, DshrKeepAliveService::class.java).setAction(ACTION_START)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, DshrKeepAliveService::class.java).setAction(ACTION_STOP))
        }

        fun isRunning(context: Context): Boolean {
            val manager = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
                ?: return false
            @Suppress("DEPRECATION")
            return manager.getRunningServices(Int.MAX_VALUE)
                .any { it.service.className == DshrKeepAliveService::class.java.name }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopSelf()
            return START_NOT_STICKY
        }
        createChannel()
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
        // START_STICKY：被系统杀掉后自动重建（防后台被杀框架的一部分）。
        return START_STICKY
    }

    /**
     * Android 15+：dataSync 类型前台服务在 24h 窗口内累计运行满 6 小时会触发
     * onTimeout；不在数秒内 stopSelf() 系统会抛 RemoteServiceException 崩溃。
     * 本版只是保活框架、不接监听，超时即自行退出（用户可再点开关重启）。
     */
    override fun onTimeout(startId: Int, fgsType: Int) {
        stopSelf(startId)
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (nm.getNotificationChannel(CHANNEL_ID) != null) return
        nm.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID,
                "后台保持连接",
                NotificationManager.IMPORTANCE_LOW, // 静默：不响、不震、不弹横幅
            ).apply {
                description = "DS Harness R 后台保持连接中（此通知可折叠）"
                setShowBadge(false)
            },
        )
    }

    private fun buildNotification(): Notification {
        val pendingIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            },
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        return Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_keepalive)
            .setContentTitle("DS Harness R")
            .setContentText("后台保持连接中")
            .setOngoing(true)
            .setCategory(Notification.CATEGORY_SERVICE)
            .setContentIntent(pendingIntent)
            .build()
    }
}
