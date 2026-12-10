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

    @Test
    fun `other package allowlist admits only listed packages`() {
        val settings = NativeNotificationSettings(
            otherApps = true,
            enabledOtherPackages = setOf("org.example.one"),
        )
        assertTrue(settings.allows(NotificationAppIds.OTHER, "org.example.one"))
        assertFalse(settings.allows(NotificationAppIds.OTHER, "org.example.two"))
        assertFalse(settings.allows(NotificationAppIds.OTHER))
    }

    @Test
    fun `null other package selection admits every other app`() {
        val settings = NativeNotificationSettings(otherApps = true)
        assertTrue(settings.allows(NotificationAppIds.OTHER, "org.example.one"))
        assertTrue(settings.allows(NotificationAppIds.OTHER, "com.example.another"))
        assertTrue(settings.allows(NotificationAppIds.OTHER))
    }

    @Test
    fun `empty other package selection admits no other app`() {
        val settings = NativeNotificationSettings(
            otherApps = true,
            enabledOtherPackages = emptySet(),
        )
        assertFalse(settings.allows(NotificationAppIds.OTHER, "org.example.one"))
        assertFalse(settings.allows(NotificationAppIds.OTHER))
    }

    @Test
    fun `disabled other category overrides package allowlist`() {
        val settings = NativeNotificationSettings(
            otherApps = false,
            enabledOtherPackages = setOf("org.example.one"),
        )
        assertFalse(settings.allows(NotificationAppIds.OTHER, "org.example.one"))
    }

    @Test
    fun `package selection leaves categorized appIds unchanged`() {
        val settings = NativeNotificationSettings(
            incomingCalls = true,
            sms = true,
            messengers = true,
            otherApps = false,
            enabledOtherPackages = emptySet(),
        )
        assertTrue(settings.allows(NotificationAppIds.INCOMING_CALL, "sportplus.telephony.call"))
        assertTrue(settings.allows(NotificationAppIds.SMS, "com.example.sms"))
        (2..15).forEach { assertTrue(settings.allows(it, "org.example.$it")) }
        assertFalse(settings.allows(NotificationAppIds.OTHER, "org.example.other"))
    }

    @Test
    fun `explicit appId selection still gates other apps`() {
        val settings = NativeNotificationSettings(
            messengers = false,
            otherApps = true,
            enabledAppIds = setOf(NotificationAppIds.TELEGRAM),
            enabledOtherPackages = setOf("org.example.one"),
        )
        assertTrue(settings.allows(NotificationAppIds.TELEGRAM, "org.telegram.messenger"))
        assertFalse(settings.allows(NotificationAppIds.OTHER, "org.example.one"))
    }
}
