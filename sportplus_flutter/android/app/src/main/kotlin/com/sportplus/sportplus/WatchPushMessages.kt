package com.sportplus.sportplus

object WatchPushMessages {
    private const val EVENT_OPCODE = 0x4d
    private const val TEXT_OPCODE_BASE = 0x70
    private const val FRAGMENT_PAYLOAD_SIZE = 13
    private const val MAX_FRAMES = 20
    private const val LAST_FRAGMENT_MARKER = 0x13
    private const val TITLE_MAX_BYTES = 48
    private const val MESSAGE_MAX_BYTES = 258

    fun plan(
        appId: Int,
        title: String,
        body: String,
        textEnabled: Boolean,
    ): List<ByteArray> {
        require(appId in 0..16)
        val deliveryAppId = when (appId) {
            NotificationAppIds.TELEGRAM, NotificationAppIds.OTHER -> NotificationAppIds.WE_CHAT
            else -> appId
        }
        val event = WatchProtocol.frame(EVENT_OPCODE, byteArrayOf(deliveryAppId.toByte()))
        if (!textEnabled) return listOf(event)
        return listOf(event) + textFrames(deliveryAppId, title, body)
    }

    fun textFrames(appId: Int, title: String, body: String): List<ByteArray> {
        require(appId in 0..16)
        if (body.isEmpty()) return emptyList()
        val opcode = TEXT_OPCODE_BASE + appId
        val truncatedTitle = if (title.isEmpty()) "" else truncateUtf8(title, TITLE_MAX_BYTES)
        val bodyBudget = MESSAGE_MAX_BYTES - javaUtf8Length(truncatedTitle)
        val truncatedBody = truncateUtf8(body, bodyBudget)
        val text = if (truncatedTitle.isEmpty()) {
            truncatedBody
        } else {
            "$truncatedTitle:$truncatedBody"
        }
        if (text == "-:-") return listOf(terminator(opcode))

        val bytes = replaceLoneSurrogates(text).toByteArray(Charsets.UTF_8)
        var chunkCount = (bytes.size + FRAGMENT_PAYLOAD_SIZE - 1) / FRAGMENT_PAYLOAD_SIZE
        if (chunkCount > MAX_FRAMES) chunkCount = MAX_FRAMES
        val result = mutableListOf<ByteArray>()
        for (index in 0 until chunkCount) {
            val start = index * FRAGMENT_PAYLOAD_SIZE
            val end = minOf(start + FRAGMENT_PAYLOAD_SIZE, bytes.size)
            val marker = if (chunkCount > 1 && index == chunkCount - 1) {
                LAST_FRAGMENT_MARKER
            } else {
                index
            }
            result += WatchProtocol.frame(
                opcode,
                byteArrayOf(marker.toByte()) + bytes.copyOfRange(start, end),
            )
        }
        if (chunkCount == 1) result += terminator(opcode)
        return result
    }

    private fun terminator(opcode: Int): ByteArray =
        WatchProtocol.frame(opcode, byteArrayOf(LAST_FRAGMENT_MARKER.toByte()))

    private fun javaUtf8Length(value: String): Int {
        var length = 0
        for (index in value.indices) length += javaCodeUnitUtf8Length(value[index].code)
        return length
    }

    private fun truncateUtf8(value: String, maxBytes: Int): String {
        var length = 0
        var kept = 0
        for (index in value.indices) {
            length += javaCodeUnitUtf8Length(value[index].code)
            if (length > maxBytes) break
            kept = index + 1
        }
        return value.substring(0, kept)
    }

    private fun javaCodeUnitUtf8Length(codeUnit: Int): Int = when {
        codeUnit in 0xd800..0xdfff -> 1
        codeUnit < 0x80 -> 1
        codeUnit < 0x800 -> 2
        else -> 3
    }

    private fun replaceLoneSurrogates(value: String): String {
        val result = StringBuilder(value.length)
        var index = 0
        while (index < value.length) {
            val char = value[index]
            val high = char in '\ud800'..'\udbff'
            val low = char in '\udc00'..'\udfff'
            if (high && index + 1 < value.length && value[index + 1] in '\udc00'..'\udfff') {
                result.append(char)
                result.append(value[index + 1])
                index++
            } else if (high || low) {
                result.append('?')
            } else {
                result.append(char)
            }
            index++
        }
        return result.toString()
    }
}
