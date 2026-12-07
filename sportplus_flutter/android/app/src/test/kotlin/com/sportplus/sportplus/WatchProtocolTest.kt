package com.sportplus.sportplus

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WatchProtocolTest {
    @Test
    fun `config request matches golden frame`() {
        val frame = WatchProtocol.requestConfig()
        assertEquals(16, frame.size)
        assertEquals(0x62, frame[0].toInt() and 0xff)
        assertEquals(0x62, frame[15].toInt() and 0xff)
        assertTrue(WatchProtocol.isValid(frame))
        assertTrue(WatchProtocol.isZeroPayload(frame))
    }

    @Test
    fun `time frame has valid checksum and nonzero payload`() {
        val frame = WatchProtocol.setTime()
        assertTrue(WatchProtocol.isValid(frame))
        assertFalse(WatchProtocol.isZeroPayload(frame))
    }

    @Test
    fun `checksum rejects corrupted frame`() {
        val frame = WatchProtocol.requestConfig()
        frame[2] = 1
        assertFalse(WatchProtocol.isValid(frame))
    }
}
