package com.sportplus.sportplus

data class NativeNotificationSettings(
    val enabled: Boolean = true,
    val incomingCalls: Boolean = false,
    val sms: Boolean = false,
    val messengers: Boolean = false,
    val otherApps: Boolean = false,
    val enabledAppIds: Set<Int>? = null,
    /**
     * Разрешённые пакеты для appId 16: `null` — все прочие приложения,
     * пустой набор — ни одного, непустой — allowlist.
     */
    val enabledOtherPackages: Set<String>? = null,
) {
    fun isAppEnabled(appId: Int): Boolean = enabled && when (appId) {
        NotificationAppIds.INCOMING_CALL -> incomingCalls
        NotificationAppIds.SMS -> sms
        else -> enabledAppIds?.contains(appId)
            ?: if (appId == NotificationAppIds.OTHER) otherApps else messengers
    }

    /**
     * Для appId 16 категория должна быть включена, а пакет — разрешён
     * набором: `null` разрешает любой пакет, пустой набор — ни одного.
     * Остальные appId от набора пакетов не зависят.
     */
    fun allows(appId: Int, packageName: String? = null): Boolean {
        if (!isAppEnabled(appId)) return false
        if (appId != NotificationAppIds.OTHER) return true
        val packages = enabledOtherPackages ?: return true
        return packageName != null && packages.contains(packageName)
    }
}
