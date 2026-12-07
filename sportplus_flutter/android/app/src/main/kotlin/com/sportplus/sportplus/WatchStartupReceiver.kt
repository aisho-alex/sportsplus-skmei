package com.sportplus.sportplus

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class WatchStartupReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED &&
            intent.action != Intent.ACTION_MY_PACKAGE_REPLACED
        ) {
            return
        }
        val snapshot = WatchConnectionRuntime.get(context).store.snapshot()
        if (!snapshot.desiredEnabled || snapshot.device == null) return
        WatchCompanionPresence.observe(context)
        try {
            WatchConnectionService.restore(context)
        } catch (_: Exception) {
        }
    }
}
