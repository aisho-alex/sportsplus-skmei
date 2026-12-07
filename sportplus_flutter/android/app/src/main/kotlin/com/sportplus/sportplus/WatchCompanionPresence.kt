package com.sportplus.sportplus

import android.companion.CompanionDeviceManager
import android.companion.ObservingDevicePresenceRequest
import android.content.Context
import android.os.Build

object WatchCompanionPresence {
    fun observe(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        val snapshot = WatchConnectionRuntime.get(context).store.snapshot()
        val device = snapshot.device ?: return
        val manager = context.getSystemService(CompanionDeviceManager::class.java) ?: return
        try {
            if (Build.VERSION.SDK_INT >= 36) {
                val associationId = snapshot.associationId ?: return
                manager.startObservingDevicePresence(
                    ObservingDevicePresenceRequest.Builder()
                        .setAssociationId(associationId)
                        .build(),
                )
            } else {
                @Suppress("DEPRECATION")
                manager.startObservingDevicePresence(device.id)
            }
        } catch (_: Exception) {
        }
    }
}
