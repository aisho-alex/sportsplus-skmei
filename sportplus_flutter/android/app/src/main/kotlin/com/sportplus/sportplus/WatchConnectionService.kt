package com.sportplus.sportplus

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
import android.util.Log

class WatchConnectionService : Service() {
    private lateinit var runtime: WatchConnectionRuntime

    override fun onCreate() {
        super.onCreate()
        runtime = WatchConnectionRuntime.get(this)
        runtime.attachService(this)
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        Log.i("WatchBle", "service start action=${intent?.action} flags=$flags startId=$startId")
        if (intent?.action == ACTION_DISCONNECT) {
            runtime.disconnect()
            stopFromRuntime()
            return START_NOT_STICKY
        }

        val id = intent?.getStringExtra(EXTRA_DEVICE_ID)
        val name = intent?.getStringExtra(EXTRA_DEVICE_NAME)
        val snapshot = runtime.store.snapshot()
        val device = if (!id.isNullOrBlank() && !name.isNullOrBlank()) {
            NativeWatchDevice(id, name)
        } else {
            snapshot.device
        }
        if (device == null || (id == null && !snapshot.desiredEnabled)) {
            stopFromRuntime()
            return START_NOT_STICKY
        }

        startForegroundWithNotification(device.name)
        isRunning = true
        runtime.connect(device, direct = intent?.action == ACTION_CONNECT)
        return START_STICKY
    }

    override fun onDestroy() {
        isRunning = false
        runtime.shutdown()
        runtime.detachService(this)
        super.onDestroy()
    }

    fun stopFromRuntime() {
        isRunning = false
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun startForegroundWithNotification(deviceName: String) {
        ensureChannel()
        val contentIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notification = builder
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle("Sports+")
            .setContentText("Связь с часами: $deviceName")
            .setContentIntent(contentIntent)
            .setOngoing(true)
            .setCategory(Notification.CATEGORY_SERVICE)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Связь с часами",
            NotificationManager.IMPORTANCE_LOW,
        )
        channel.setShowBadge(false)
        manager.createNotificationChannel(channel)
    }

    companion object {
        const val ACTION_CONNECT = "com.sportplus.sportplus.action.WATCH_CONNECT"
        const val ACTION_DISCONNECT = "com.sportplus.sportplus.action.WATCH_DISCONNECT"
        const val ACTION_RESTORE = "com.sportplus.sportplus.action.WATCH_RESTORE"
        const val EXTRA_DEVICE_ID = "deviceId"
        const val EXTRA_DEVICE_NAME = "deviceName"

        private const val CHANNEL_ID = "watch_connection"
        private const val NOTIFICATION_ID = 1301

        @Volatile
        var isRunning = false
            private set

        fun connect(context: Context, id: String, name: String) {
            val intent = Intent(context, WatchConnectionService::class.java)
                .setAction(ACTION_CONNECT)
                .putExtra(EXTRA_DEVICE_ID, id)
                .putExtra(EXTRA_DEVICE_NAME, name)
            start(context, intent)
        }

        fun restore(context: Context) {
            val intent = Intent(context, WatchConnectionService::class.java)
                .setAction(ACTION_RESTORE)
            start(context, intent)
        }

        fun disconnect(context: Context) {
            val intent = Intent(context, WatchConnectionService::class.java)
                .setAction(ACTION_DISCONNECT)
            try {
                context.startService(intent)
            } catch (_: Exception) {
                context.stopService(Intent(context, WatchConnectionService::class.java))
            }
        }

        private fun start(context: Context, intent: Intent) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }
    }
}
