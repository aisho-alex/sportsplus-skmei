package com.sportplus.sportplus

data class NativeNotificationSettings(
    val enabled: Boolean = true,
    val incomingCalls: Boolean = false,
    val sms: Boolean = false,
    val messengers: Boolean = false,
    val otherApps: Boolean = false,
    val enabledAppIds: Set<Int>? = null,
) {
    fun allows(appId: Int): Boolean = enabled && when (appId) {
        NotificationAppIds.INCOMING_CALL -> incomingCalls
        NotificationAppIds.SMS -> sms
        else -> enabledAppIds?.contains(appId)
            ?: if (appId == NotificationAppIds.OTHER) otherApps else messengers
    }
}
