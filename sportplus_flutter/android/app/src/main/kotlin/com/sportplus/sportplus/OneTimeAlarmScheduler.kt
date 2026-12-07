package com.sportplus.sportplus

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri

object OneTimeAlarmScheduler {
    const val ACTION_DISABLE = "com.sportplus.sportplus.action.DISABLE_ONE_TIME_ALARM"
    private const val DISABLE_DELAY_MS = 2 * 60 * 1000L

    fun schedule(context: Context, alarm: NativeOneTimeAlarm) {
        val appContext = context.applicationContext
        WatchConnectionRuntime.get(appContext).store.saveOneTimeAlarm(alarm)
        val manager = appContext.getSystemService(AlarmManager::class.java) ?: return
        val pending = pendingIntent(appContext, alarm.slot) ?: return
        manager.setAndAllowWhileIdle(
            AlarmManager.RTC_WAKEUP,
            alarm.triggerAtMillis + DISABLE_DELAY_MS,
            pending,
        )
    }

    fun cancel(context: Context, slot: Int) {
        val appContext = context.applicationContext
        WatchConnectionRuntime.get(appContext).store.removeOneTimeAlarm(slot)
        val pending = pendingIntent(appContext, slot, create = false) ?: return
        appContext.getSystemService(AlarmManager::class.java)?.cancel(pending)
        pending.cancel()
    }

    fun rescheduleAll(context: Context) {
        val runtime = WatchConnectionRuntime.get(context)
        for (alarm in runtime.store.oneTimeAlarms().values) {
            if (alarm.triggerAtMillis + DISABLE_DELAY_MS <= System.currentTimeMillis()) {
                runtime.disableOneTimeAlarm(alarm.slot)
            } else {
                schedule(context, alarm)
            }
        }
    }

    private fun pendingIntent(
        context: Context,
        slot: Int,
        create: Boolean = true,
    ): PendingIntent? {
        val intent = Intent(context, OneTimeAlarmReceiver::class.java)
            .setAction(ACTION_DISABLE)
            .setData(Uri.parse("sportplus://one-time-alarm/$slot"))
        val flags = PendingIntent.FLAG_IMMUTABLE or
            if (create) PendingIntent.FLAG_UPDATE_CURRENT else PendingIntent.FLAG_NO_CREATE
        return PendingIntent.getBroadcast(context, slot, intent, flags)
    }
}

class OneTimeAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED ||
            intent.action == Intent.ACTION_MY_PACKAGE_REPLACED
        ) {
            OneTimeAlarmScheduler.rescheduleAll(context)
            return
        }
        if (intent.action != OneTimeAlarmScheduler.ACTION_DISABLE) return
        val slot = intent.data?.lastPathSegment?.toIntOrNull() ?: return
        val runtime = WatchConnectionRuntime.get(context)
        runtime.disableOneTimeAlarm(slot)
        val snapshot = runtime.store.snapshot()
        if (snapshot.desiredEnabled && snapshot.device != null) {
            try {
                WatchConnectionService.restore(context)
            } catch (_: Exception) {
            }
        }
    }
}
