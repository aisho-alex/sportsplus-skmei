package com.sportplus.sportplus

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/**
 * Foreground-сервис, удерживающий процесс (и вместе с ним BLE-соединение
 * flutter_blue_plus и буфер уведомлений) при сворачивании/свайпе приложения
 * из recents. Исправляет разрыв BLE при сворачивании: без FGS система
 * прибивает кэшированный процесс и соединение с часами рвётся.
 *
 * - `foregroundServiceType="connectedDevice"` (манифест) + тип
 *   [ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE] при вызове
 *   `startForeground` на API 29+;
 * - `stopWithTask="false"` (манифест) + `START_STICKY` — свайп из recents
 *   не останавливает сервис, система пересоздаёт его после нехватки памяти;
 * - постоянное низкоприоритетное уведомление, тап открывает MainActivity.
 *
 * Сервис ничего не знает о BLE — соединение по-прежнему принадлежит
 * Flutter-движку; сервис лишь не даёт процессу умереть. Запуск/останов —
 * из Dart через MethodChannel в MainActivity.
 */
class WatchConnectionService : Service() {

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            isRunning = false
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }
        startForegroundWithNotification(intent?.getStringExtra(EXTRA_DEVICE_NAME))
        isRunning = true
        return START_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // Свайп из recents не должен рвать связь с часами: сервис и процесс
        // продолжают жить, BLE-соединение остаётся.
        super.onTaskRemoved(rootIntent)
    }

    private fun startForegroundWithNotification(deviceName: String?) {
        ensureChannel()
        val contentIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val text = if (deviceName.isNullOrBlank()) {
            "Поддерживается связь с часами"
        } else {
            "Поддерживается связь с часами: $deviceName"
        }
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notification = builder
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle("Sports+")
            .setContentText(text)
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
        const val ACTION_START = "com.sportplus.sportplus.action.WATCH_CONNECTION_START"
        const val ACTION_STOP = "com.sportplus.sportplus.action.WATCH_CONNECTION_STOP"
        const val EXTRA_DEVICE_NAME = "deviceName"

        private const val CHANNEL_ID = "watch_connection"
        private const val NOTIFICATION_ID = 1301

        /** Активен ли сервис; читается из MainActivity для Dart `isRunning`. */
        @Volatile
        var isRunning = false
            private set
    }
}
