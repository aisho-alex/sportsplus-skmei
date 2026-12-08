package com.sportplus.sportplus

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class WatchPushMessagesTest {
    @Test
    fun `other apps use WeChat event in sound only mode`() {
        val plan = WatchPushMessages.plan(16, "Title", "Body", textEnabled = false)
        assertEquals(1, plan.size)
        assertEquals(
            "4D 03 00 00 00 00 00 00 00 00 00 00 00 00 00 50",
            hex(plan[0]),
        )
    }

    @Test
    fun `Telegram is delivered through WeChat appId`() {
        val plan = WatchPushMessages.plan(13, "Telegram", "Test", textEnabled = true)
        assertEquals(
            "4D 03 00 00 00 00 00 00 00 00 00 00 00 00 00 50",
            hex(plan[0]),
        )
        assertTrue(plan.drop(1).all { (it[0].toInt() and 0xff) == 0x73 })
        assertTrue(plan.none { (it[0].toInt() and 0xff) == 0x7d })
    }

    @Test
    fun `other apps are delivered through WeChat appId`() {
        val plan = WatchPushMessages.plan(16, "MAX", "Test", textEnabled = true)
        assertEquals(
            "4D 03 00 00 00 00 00 00 00 00 00 00 00 00 00 50",
            hex(plan[0]),
        )
        assertTrue(plan.drop(1).isNotEmpty())
        assertTrue(plan.drop(1).all { (it[0].toInt() and 0xff) == 0x73 })
        assertTrue(plan.none { (it[0].toInt() and 0xff) == 0x80 })
    }

    @Test
    fun `single frame uses terminator`() {
        val frames = WatchPushMessages.textFrames(3, "", "Hi")
        assertEquals(2, frames.size)
        assertEquals("73 00 48 69 00 00 00 00 00 00 00 00 00 00 00 24", hex(frames[0]))
        assertEquals("73 13 00 00 00 00 00 00 00 00 00 00 00 00 00 86", hex(frames[1]))
    }

    @Test
    fun `fragmentation uses last marker without extra terminator`() {
        val frames = WatchPushMessages.textFrames(1, "", "ABCDEFGHIJKLMNOPQRST")
        assertEquals(2, frames.size)
        assertEquals("71 00 41 42 43 44 45 46 47 48 49 4A 4B 4C 4D 0C", hex(frames[0]))
        assertEquals("71 13 4E 4F 50 51 52 53 54 00 00 00 00 00 00 BB", hex(frames[1]))
    }

    @Test
    fun `cyrillic frame split matches Dart bytes`() {
        val frames = WatchPushMessages.textFrames(13, "", "приветмир")
        assertEquals("7D 00 D0 BF D1 80 D0 B8 D0 B2 D0 B5 D1 82 D0 0F", hex(frames[0]))
        assertEquals("7D 13 BC D0 B8 D1 80 00 00 00 00 00 00 00 00 25", hex(frames[1]))
        assertTrue(frames.all(WatchProtocol::isValid))
    }

    @Test
    fun `emoji matches Dart bytes`() {
        val frames = WatchPushMessages.textFrames(6, "", "a😀b")
        assertEquals("76 00 61 F0 9F 98 80 62 00 00 00 00 00 00 00 E0", hex(frames[0]))
        assertEquals("76 13 00 00 00 00 00 00 00 00 00 00 00 00 00 89", hex(frames[1]))
    }

    @Test
    fun `lone surrogate is replaced without breaking checksum`() {
        val frames = WatchPushMessages.textFrames(2, "", "a\ud800b")
        assertEquals("72 00 61 3F 62 00 00 00 00 00 00 00 00 00 00 74", hex(frames[0]))
        assertTrue(frames.all(WatchProtocol::isValid))
    }

    @Test
    fun `long message keeps twenty frame limit`() {
        val frames = WatchPushMessages.textFrames(16, "A".repeat(48), "B".repeat(300))
        assertEquals(20, frames.size)
        assertEquals(0, frames[0][1].toInt())
        assertEquals(0x13, frames[19][1].toInt())
        assertTrue(frames.all { it.size == 16 && WatchProtocol.isValid(it) })
    }

    private fun hex(frame: ByteArray): String = frame.joinToString(" ") {
        "%02X".format(it.toInt() and 0xff)
    }
}
