package com.sportplus.sportplus

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class NativeNotificationSettingsTest {
    @Test
    fun `master switch blocks every category`() {
        val settings = NativeNotificationSettings(
            enabled = false,
            incomingCalls = true,
            sms = true,
            messengers = true,
            otherApps = true,
        )
        (0..16).forEach { assertFalse(settings.allows(it)) }
    }

    @Test
    fun `categories are independent`() {
        val settings = NativeNotificationSettings(
            incomingCalls = true,
            sms = false,
            messengers = true,
            otherApps = false,
        )
        assertTrue(settings.allows(0))
        assertFalse(settings.allows(1))
        (2..15).forEach { assertTrue(settings.allows(it)) }
        assertFalse(settings.allows(16))
    }

    @Test
    fun `per-app selection allows Telegram without other messengers`() {
        val settings = NativeNotificationSettings(
            messengers = true,
            otherApps = true,
            enabledAppIds = setOf(NotificationAppIds.TELEGRAM),
        )
        assertTrue(settings.allows(NotificationAppIds.TELEGRAM))
        assertFalse(settings.allows(NotificationAppIds.WHATSAPP))
        assertFalse(settings.allows(NotificationAppIds.OTHER))
    }

    @Test
    fun `empty per-app selection overrides enabled legacy categories`() {
        val settings = NativeNotificationSettings(
            messengers = true,
            otherApps = true,
            enabledAppIds = emptySet(),
        )
        (2..16).forEach { assertFalse(settings.allows(it)) }
    }

    @Test
    fun `safe defaults disable calls sms and apps`() {
        val settings = NativeNotificationSettings()
        (0..16).forEach { assertFalse(settings.allows(it)) }
    }
}
