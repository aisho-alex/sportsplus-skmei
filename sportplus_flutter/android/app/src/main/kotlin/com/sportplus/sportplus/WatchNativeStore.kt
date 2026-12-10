package com.sportplus.sportplus

import android.content.Context
import android.content.pm.ApplicationInfo
import android.util.Log
import android.util.Base64

data class NativeWatchDevice(
    val id: String,
    val name: String,
) {
    fun toMap(): Map<String, Any?> = mapOf("id" to id, "name" to name)
}

data class NativeWatchSnapshot(
    val desiredEnabled: Boolean,
    val device: NativeWatchDevice?,
    val messagePush: Boolean,
    val echoCompatibility: Boolean,
    val associationId: Int?,
)

data class NativeOneTimeAlarm(
    val slot: Int,
    val triggerAtMillis: Long,
    val disableFrame: ByteArray,
)

class WatchNativeStore(context: Context) {
    private val debuggable = context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0
    private val preferences = context.applicationContext.getSharedPreferences(
        "watch_connection_state",
        Context.MODE_PRIVATE,
    )

    @Synchronized
    fun saveDevice(id: String, name: String) {
        preferences.edit()
            .putBoolean(KEY_DESIRED_ENABLED, true)
            .putString(KEY_DEVICE_ID, id)
            .putString(KEY_DEVICE_NAME, name)
            .apply()
    }

    @Synchronized
    fun disable() {
        if (debuggable) Log.d("WatchBle", "disable auto-connect", Throwable("store trace"))
        preferences.edit().putBoolean(KEY_DESIRED_ENABLED, false).apply()
    }

    @Synchronized
    fun savePushMode(messagePush: Boolean, echoCompatibility: Boolean) {
        preferences.edit()
            .putBoolean(KEY_MESSAGE_PUSH, messagePush)
            .putBoolean(KEY_ECHO_COMPATIBILITY, echoCompatibility)
            .apply()
    }

    @Synchronized
    fun saveNotificationSettings(settings: NativeNotificationSettings) {
        val editor = preferences.edit()
            .putBoolean(KEY_NOTIFICATIONS_ENABLED, settings.enabled)
            .putBoolean(KEY_INCOMING_CALLS, settings.incomingCalls)
            .putBoolean(KEY_SMS, settings.sms)
            .putBoolean(KEY_MESSENGERS, settings.messengers)
            .putBoolean(KEY_OTHER_APPS, settings.otherApps)
        val appIds = settings.enabledAppIds
        if (appIds == null) {
            editor.remove(KEY_ENABLED_APP_IDS)
        } else {
            editor.putStringSet(KEY_ENABLED_APP_IDS, appIds.map(Int::toString).toSet())
        }
        val otherPackages = settings.enabledOtherPackages
        if (otherPackages == null) {
            editor.remove(KEY_ENABLED_OTHER_PACKAGES)
        } else {
            editor.putStringSet(KEY_ENABLED_OTHER_PACKAGES, otherPackages.toSet())
        }
        editor.apply()
    }

    @Synchronized
    fun notificationSettings(): NativeNotificationSettings = NativeNotificationSettings(
        enabled = preferences.getBoolean(KEY_NOTIFICATIONS_ENABLED, true),
        incomingCalls = preferences.getBoolean(KEY_INCOMING_CALLS, false),
        sms = preferences.getBoolean(KEY_SMS, false),
        messengers = preferences.getBoolean(KEY_MESSENGERS, false),
        otherApps = preferences.getBoolean(KEY_OTHER_APPS, false),
        enabledAppIds = if (preferences.contains(KEY_ENABLED_APP_IDS)) {
            preferences.getStringSet(KEY_ENABLED_APP_IDS, emptySet())
                ?.mapNotNull(String::toIntOrNull)
                ?.toSet()
                ?: emptySet()
        } else {
            null
        },
        // getStringSet возвращает внутренний набор SharedPreferences — копируем.
        enabledOtherPackages = if (preferences.contains(KEY_ENABLED_OTHER_PACKAGES)) {
            preferences.getStringSet(KEY_ENABLED_OTHER_PACKAGES, emptySet())
                ?.toSet()
                ?: emptySet()
        } else {
            null
        },
    )

    @Synchronized
    fun saveOneTimeAlarm(alarm: NativeOneTimeAlarm) {
        preferences.edit()
            .putLong("$KEY_ONE_TIME_TRIGGER${alarm.slot}", alarm.triggerAtMillis)
            .putString(
                "$KEY_ONE_TIME_FRAME${alarm.slot}",
                Base64.encodeToString(alarm.disableFrame, Base64.NO_WRAP),
            )
            .apply()
    }

    @Synchronized
    fun removeOneTimeAlarm(slot: Int) {
        preferences.edit()
            .remove("$KEY_ONE_TIME_TRIGGER$slot")
            .remove("$KEY_ONE_TIME_FRAME$slot")
            .apply()
    }

    @Synchronized
    fun oneTimeAlarms(): Map<Int, NativeOneTimeAlarm> = buildMap {
        for (slot in 1..3) {
            val triggerAt = preferences.getLong("$KEY_ONE_TIME_TRIGGER$slot", 0L)
            val encoded = preferences.getString("$KEY_ONE_TIME_FRAME$slot", null)
            if (triggerAt <= 0L || encoded.isNullOrBlank()) continue
            val frame = try {
                Base64.decode(encoded, Base64.NO_WRAP)
            } catch (_: IllegalArgumentException) {
                continue
            }
            if (WatchProtocol.isValid(frame)) {
                put(slot, NativeOneTimeAlarm(slot, triggerAt, frame))
            }
        }
    }

    @Synchronized
    fun saveAssociationId(id: Int) {
        preferences.edit().putInt(KEY_ASSOCIATION_ID, id).apply()
    }

    @Synchronized
    fun snapshot(): NativeWatchSnapshot {
        val id = preferences.getString(KEY_DEVICE_ID, null)
        val name = preferences.getString(KEY_DEVICE_NAME, null)
        return NativeWatchSnapshot(
            desiredEnabled = preferences.getBoolean(KEY_DESIRED_ENABLED, false),
            device = if (id.isNullOrBlank() || name.isNullOrBlank()) {
                null
            } else {
                NativeWatchDevice(id, name)
            },
            messagePush = preferences.getBoolean(KEY_MESSAGE_PUSH, false),
            echoCompatibility = preferences.getBoolean(KEY_ECHO_COMPATIBILITY, false),
            associationId = if (preferences.contains(KEY_ASSOCIATION_ID)) {
                preferences.getInt(KEY_ASSOCIATION_ID, 0)
            } else {
                null
            },
        )
    }

    private companion object {
        const val KEY_DESIRED_ENABLED = "desired_enabled"
        const val KEY_DEVICE_ID = "device_id"
        const val KEY_DEVICE_NAME = "device_name"
        const val KEY_MESSAGE_PUSH = "message_push"
        const val KEY_ECHO_COMPATIBILITY = "echo_compatibility"
        const val KEY_NOTIFICATIONS_ENABLED = "notifications_enabled"
        const val KEY_INCOMING_CALLS = "incoming_calls"
        const val KEY_SMS = "sms"
        const val KEY_MESSENGERS = "messengers"
        const val KEY_OTHER_APPS = "other_apps"
        const val KEY_ENABLED_APP_IDS = "enabled_app_ids"
        const val KEY_ENABLED_OTHER_PACKAGES = "enabled_other_packages"
        const val KEY_ASSOCIATION_ID = "association_id"
        const val KEY_ONE_TIME_TRIGGER = "one_time_trigger_"
        const val KEY_ONE_TIME_FRAME = "one_time_frame_"
    }
}
