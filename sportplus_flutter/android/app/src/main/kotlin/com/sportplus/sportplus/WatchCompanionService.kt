package com.sportplus.sportplus

import android.companion.AssociationInfo
import android.companion.CompanionDeviceService
import android.companion.DevicePresenceEvent
import android.os.Build
import androidx.annotation.RequiresApi

@RequiresApi(Build.VERSION_CODES.S)
class WatchCompanionService : CompanionDeviceService() {
    @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
    override fun onDeviceAppeared(associationInfo: AssociationInfo) {
        restoreWatch()
    }

    @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
    override fun onDeviceAppeared(address: String) {
        restoreWatch()
    }

    override fun onDevicePresenceEvent(event: DevicePresenceEvent) {
        if (event.event == DevicePresenceEvent.EVENT_BLE_APPEARED ||
            event.event == DevicePresenceEvent.EVENT_BT_CONNECTED ||
            event.event == DevicePresenceEvent.EVENT_SELF_MANAGED_APPEARED
        ) {
            restoreWatch()
        }
    }

    private fun restoreWatch() {
        val snapshot = WatchConnectionRuntime.get(this).store.snapshot()
        if (!snapshot.desiredEnabled || snapshot.device == null) return
        try {
            WatchConnectionService.restore(this)
        } catch (_: Exception) {
        }
    }
}
