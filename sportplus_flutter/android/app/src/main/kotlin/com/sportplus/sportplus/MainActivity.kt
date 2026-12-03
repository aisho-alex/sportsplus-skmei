package com.sportplus.sportplus

import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var eventSink: EventChannel.EventSink? = null

    /**
     * Движок кэшируется и НЕ уничтожается вместе с Activity: BLE-соединение
     * и Dart-изоляты принадлежат движку, а [WatchConnectionService] лишь
     * удерживает процесс. Без кэша свайп из recents уничтожал бы движок
     * (и транспорт) даже с живым foreground-сервисом.
     */
    override fun provideFlutterEngine(context: Context): FlutterEngine {
        FlutterEngineCache.getInstance().get(FLUTTER_ENGINE_ID)?.let { return it }
        // applicationContext, чтобы кэшированный движок не удерживал
        // уничтоженную Activity; Activity плагины получают через
        // ActivityAware при attach.
        val engine = FlutterEngine(context.applicationContext)
        FlutterEngineCache.getInstance().put(FLUTTER_ENGINE_ID, engine)
        return engine
    }

    override fun shouldDestroyEngineWithHost(): Boolean = false

    // Вызывается при каждом attach Activity к движку. Дублирования каналов
    // нет: setMethodCallHandler/setStreamHandler заменяют обработчики по
    // имени канала в messenger движка, а не добавляют новые.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            NOTIFICATION_ACCESS_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isNotificationAccessEnabled" ->
                    result.success(isNotificationAccessEnabled())
                "openNotificationAccessSettings" -> {
                    openNotificationAccessSettings()
                    result.success(null)
                }
                // Вызывается из Dart после выдачи READ_PHONE_STATE /
                // READ_CALL_LOG: сервис перепроверяет разрешения и включает
                // прослушку входящих звонков без перезапуска.
                "refreshCallStateListener" ->
                    result.success(
                        NotificationBridgeService.refreshCallStateListener(),
                    )
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            WATCH_CONNECTION_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    startWatchConnectionService(call.argument<String>("deviceName"))
                    result.success(true)
                }
                "stop" -> {
                    stopWatchConnectionService()
                    result.success(null)
                }
                "isRunning" -> result.success(WatchConnectionService.isRunning)
                "isIgnoringBatteryOptimizations" ->
                    result.success(isIgnoringBatteryOptimizations())
                "requestIgnoreBatteryOptimizations" -> {
                    requestIgnoreBatteryOptimizations()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            NOTIFICATION_EVENTS_CHANNEL,
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                events ?: return
                eventSink = events
                NotificationEventHub.attach(events)
            }

            override fun onCancel(arguments: Any?) {
                NotificationEventHub.detach(eventSink)
                eventSink = null
            }
        })
    }

    private fun isNotificationAccessEnabled(): Boolean {
        val flat = Settings.Secure.getString(
            contentResolver,
            "enabled_notification_listeners",
        ) ?: return false
        val self = ComponentName(this, NotificationBridgeService::class.java)
        return flat.split(':').any { entry ->
            val component = ComponentName.unflattenFromString(entry)
            component != null &&
                component.packageName == self.packageName &&
                component.className == self.className
        }
    }

    private fun openNotificationAccessSettings() {
        // Строковый action вместо константы — работает и ниже API 22, где
        // Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS ещё нет.
        startActivity(
            Intent("android.settings.ACTION_NOTIFICATION_LISTENER_SETTINGS")
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        )
    }

    private fun isIgnoringBatteryOptimizations(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        val powerManager = getSystemService(PowerManager::class.java) ?: return false
        return powerManager.isIgnoringBatteryOptimizations(packageName)
    }

    private fun requestIgnoreBatteryOptimizations() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        val request = Intent(
            Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
            Uri.parse("package:$packageName"),
        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            startActivity(request)
        } catch (_: ActivityNotFoundException) {
            startActivity(
                Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
        }
    }

    private fun startWatchConnectionService(deviceName: String?) {
        val intent = Intent(this, WatchConnectionService::class.java)
            .setAction(WatchConnectionService.ACTION_START)
            .putExtra(WatchConnectionService.EXTRA_DEVICE_NAME, deviceName)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
    }

    private fun stopWatchConnectionService() {
        val intent = Intent(this, WatchConnectionService::class.java)
        if (WatchConnectionService.isRunning) {
            // Через ACTION_STOP, чтобы сервис снял уведомление и сбросил
            // флаг isRunning до stopSelf().
            startService(intent.setAction(WatchConnectionService.ACTION_STOP))
        } else {
            stopService(intent)
        }
    }

    private companion object {
        const val FLUTTER_ENGINE_ID = "sportplus_main_engine"
        const val NOTIFICATION_ACCESS_CHANNEL =
            "com.sportplus.sportplus/notification_access"
        const val NOTIFICATION_EVENTS_CHANNEL =
            "com.sportplus.sportplus/notification_events"
        const val WATCH_CONNECTION_CHANNEL =
            "com.sportplus.sportplus/watch_connection"
    }
}
