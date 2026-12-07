package com.sportplus.sportplus

import java.util.Calendar

object WatchProtocol {
    const val FRAME_LENGTH = 16
    const val SERVICE_UUID = "0000fff0-0000-1000-8000-00805f9b34fb"
    const val WRITE_UUID = "0000fff6-0000-1000-8000-00805f9b34fb"
    const val NOTIFY_UUID = "0000fff7-0000-1000-8000-00805f9b34fb"
    const val CCCD_UUID = "00002902-0000-1000-8000-00805f9b34fb"

    fun frame(opcode: Int, payload: ByteArray = byteArrayOf()): ByteArray {
        require(payload.size <= FRAME_LENGTH - 2)
        val result = ByteArray(FRAME_LENGTH)
        result[0] = opcode.toByte()
        payload.copyInto(result, destinationOffset = 1)
        var checksum = 0
        for (index in 0 until FRAME_LENGTH - 1) {
            checksum = (checksum + (result[index].toInt() and 0xff)) and 0xff
        }
        result[FRAME_LENGTH - 1] = checksum.toByte()
        return result
    }

    fun setTime(): ByteArray {
        val now = Calendar.getInstance()
        return frame(
            0x01,
            byteArrayOf(
                bcd(now.get(Calendar.YEAR) - 2000),
                bcd(now.get(Calendar.MONTH) + 1),
                bcd(now.get(Calendar.DAY_OF_MONTH)),
                bcd(now.get(Calendar.HOUR_OF_DAY)),
                bcd(now.get(Calendar.MINUTE)),
                bcd(now.get(Calendar.SECOND)),
            ),
        )
    }

    fun requestConfig(): ByteArray = frame(0x62)

    fun isValid(frame: ByteArray): Boolean {
        if (frame.size != FRAME_LENGTH) return false
        var checksum = 0
        for (index in 0 until FRAME_LENGTH - 1) {
            checksum = (checksum + (frame[index].toInt() and 0xff)) and 0xff
        }
        return checksum == (frame[FRAME_LENGTH - 1].toInt() and 0xff)
    }

    fun isZeroPayload(frame: ByteArray): Boolean =
        frame.size == FRAME_LENGTH && (1 until FRAME_LENGTH - 1).all {
            frame[it].toInt() == 0
        }

    private fun bcd(value: Int): Byte = (((value / 10) shl 4) or (value % 10)).toByte()
}
