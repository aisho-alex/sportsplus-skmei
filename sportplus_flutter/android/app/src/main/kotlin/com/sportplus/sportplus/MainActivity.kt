package com.sportplus.sportplus

import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var notificationEventSink: EventChannel.EventSink? = null
    private var watchEventSink: EventChannel.EventSink? = null
    private lateinit var watchRuntime: WatchConnectionRuntime
    private var companionController: CompanionDeviceController? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        watchRuntime = WatchConnectionRuntime.get(this)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            companionController = CompanionDeviceController(this)
        }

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
                "refreshCallStateListener" ->
                    result.success(NotificationBridgeService.refreshCallStateListener())
                "syncNotificationSettings" -> {
                    watchRuntime.store.saveNotificationSettings(
                        NativeNotificationSettings(
                            enabled = call.argument<Boolean>("enabled") ?: true,
                            incomingCalls = call.argument<Boolean>("incomingCalls") ?: false,
                            sms = call.argument<Boolean>("sms") ?: false,
                            messengers = call.argument<Boolean>("messengers") ?: false,
                            otherApps = call.argument<Boolean>("otherApps") ?: false,
                            enabledAppIds = call.argument<List<Int>>("enabledAppIds")?.toSet(),
                            enabledOtherPackages =
                                call.argument<List<String>>("enabledOtherPackages")?.toSet(),
                        ),
                    )
                    result.success(null)
                }
                "listNotificationApps" -> listNotificationApps(result)
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            WATCH_CONNECTION_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "startScan" -> {
                    watchRuntime.startScan()
                    result.success(null)
                }
                "stopScan" -> {
                    watchRuntime.stopScan()
                    result.success(null)
                }
                "connect" -> {
                    val id = call.argument<String>("deviceId")
                    val name = call.argument<String>("deviceName")
                    if (id.isNullOrBlank() || name.isNullOrBlank()) {
                        result.error("invalid_device", "Не указаны часы", null)
                    } else {
                        try {
                            WatchConnectionService.connect(this, id, name)
                            result.success(null)
                        } catch (error: Exception) {
                            result.error("connect_failed", error.message, null)
                        }
                    }
                }
                "disconnect" -> {
                    WatchConnectionService.disconnect(this)
                    result.success(null)
                }
                "getState" -> result.success(watchRuntime.state())
                "sendNotification" -> {
                    val appId = call.argument<Int>("appId")
                    if (appId == null || appId !in 0..16) {
                        result.error("invalid_notification", "Некорректный appId", null)
                    } else {
                        watchRuntime.sendNotification(
                            appId,
                            call.argument<String>("title") ?: "",
                            call.argument<String>("body") ?: "",
                        ) { success, message ->
                            if (success) {
                                result.success(null)
                            } else {
                                result.error("notification_failed", message, null)
                            }
                        }
                    }
                }
                "writeFrame" -> {
                    val frame = call.argument<ByteArray>("frame")
                    if (frame == null) {
                        result.error("invalid_frame", "Кадр не передан", null)
                    } else {
                        watchRuntime.writeFrame(frame) { success, message ->
                            if (success) {
                                result.success(null)
                            } else {
                                result.error("write_failed", message, null)
                            }
                        }
                    }
                }
                "getOneTimeAlarms" -> result.success(
                    watchRuntime.store.oneTimeAlarms().mapValues { it.value.triggerAtMillis },
                )
                "scheduleOneTimeAlarm" -> {
                    val slot = call.argument<Int>("slot")
                    val triggerAt = call.argument<Number>("triggerAtMillis")?.toLong()
                    val disableFrame = call.argument<ByteArray>("disableFrame")
                    if (slot == null || slot !in 1..3 || triggerAt == null ||
                        disableFrame == null || !WatchProtocol.isValid(disableFrame)
                    ) {
                        result.error("invalid_alarm", "Некорректный однократный будильник", null)
                    } else {
                        OneTimeAlarmScheduler.schedule(
                            this,
                            NativeOneTimeAlarm(slot, triggerAt, disableFrame),
                        )
                        result.success(null)
                    }
                }
                "cancelOneTimeAlarm" -> {
                    val slot = call.argument<Int>("slot")
                    if (slot == null || slot !in 1..3) {
                        result.error("invalid_alarm", "Некорректный слот будильника", null)
                    } else {
                        OneTimeAlarmScheduler.cancel(this, slot)
                        result.success(null)
                    }
                }
                "isIgnoringBatteryOptimizations" ->
                    result.success(isIgnoringBatteryOptimizations())
                "requestIgnoreBatteryOptimizations" -> {
                    requestIgnoreBatteryOptimizations()
                    result.success(null)
                }
                "isCompanionDeviceSupported" ->
                    result.success(companionController?.isSupported == true)
                "isCompanionDeviceAssociated" ->
                    result.success(companionController?.isAssociated() == true)
                "associateCompanionDevice" -> {
                    val id = call.argument<String>("deviceId")
                    val name = call.argument<String>("deviceName")
                    if (id.isNullOrBlank() || name.isNullOrBlank()) {
                        result.error("invalid_device", "Не указаны часы", null)
                    } else {
                        val controller = companionController
                        if (controller == null) {
                            result.success(false)
                        } else {
                            controller.associate(id, name, result)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }

        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            WATCH_CONNECTION_EVENTS_CHANNEL,
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                events ?: return
                watchEventSink = events
                WatchEvents.attach(events, watchRuntime.state())
            }

            override fun onCancel(arguments: Any?) {
                WatchEvents.detach(watchEventSink)
                watchEventSink = null
            }
        })

        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            NOTIFICATION_EVENTS_CHANNEL,
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                events ?: return
                notificationEventSink = events
                NotificationEventHub.attach(events)
            }

            override fun onCancel(arguments: Any?) {
                NotificationEventHub.detach(notificationEventSink)
                notificationEventSink = null
            }
        })
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (companionController?.handleActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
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
        startActivity(
            Intent("android.settings.ACTION_NOTIFICATION_LISTENER_SETTINGS")
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        )
    }

    /**
     * Список приложений с launcher-активностью для выбора в «Прочих».
     * Запрос PackageManager выполняется вне UI-потока: на устройствах с
     * сотнями пакетов он заметно блокирует главный поток.
     */
    private fun listNotificationApps(result: MethodChannel.Result) {
        Thread {
            val apps = try {
                queryLaunchableApps()
            } catch (error: Exception) {
                runOnUiThread { result.error("list_failed", error.message, null) }
                return@Thread
            }
            runOnUiThread { result.success(apps) }
        }.start()
    }

    @Suppress("DEPRECATION")
    private fun queryLaunchableApps(): List<Map<String, Any>> {
        val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val manager = packageManager
        return manager.queryIntentActivities(intent, 0)
            .asSequence()
            .mapNotNull { it.activityInfo?.applicationInfo }
            .filter { it.packageName != packageName }
            .distinctBy { it.packageName }
            .map {
                NotificationAppEntry(
                    packageName = it.packageName,
                    label = manager.getApplicationLabel(it).toString(),
                    appId = NotificationAppIds.forPackage(it.packageName),
                )
            }
            .sortedWith(compareBy(String.CASE_INSENSITIVE_ORDER) { it.label })
            .map {
                mapOf(
                    "packageName" to it.packageName,
                    "label" to it.label,
                    "appId" to it.appId,
                )
            }
            .toList()
    }

    private data class NotificationAppEntry(
        val packageName: String,
        val label: String,
        val appId: Int,
    )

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

    private companion object {
        const val NOTIFICATION_ACCESS_CHANNEL =
            "com.sportplus.sportplus/notification_access"
        const val NOTIFICATION_EVENTS_CHANNEL =
            "com.sportplus.sportplus/notification_events"
        const val WATCH_CONNECTION_CHANNEL =
            "com.sportplus.sportplus/watch_connection"
        const val WATCH_CONNECTION_EVENTS_CHANNEL =
            "com.sportplus.sportplus/watch_connection_events"
    }
}
