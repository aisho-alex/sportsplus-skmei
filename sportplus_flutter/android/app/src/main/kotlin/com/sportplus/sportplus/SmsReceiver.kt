package com.sportplus.sportplus

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import android.telephony.SmsMessage

/**
 * Входящие SMS → [NotificationEventHub] (appId 1).
 *
 * Воспроизводит `SmsReceiver.java:25-53` оригинала
 * (`reverse/protocol/notifications.md` §1.3): PDU декодируются по формату из
 * extras (default `3gpp`), из массива берутся адрес и тело **последнего**
 * PDU (перезапись в цикле), пустой адрес/тело отбрасываются, имя контакта —
 * из PhoneLookup, если имени нет — сам номер.
 *
 * Receiver объявлен в манифесте (SMS_RECEIVED, priority 999, exported,
 * permission BROADCAST_SMS), поэтому срабатывает и при убитом процессе —
 * но доставка на часы возможна, только если жив Flutter-движок: событие
 * при неподнятом Dart останется в буфере [NotificationEventHub].
 */
class SmsReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        val pdus = intent.extras?.get("pdus") as? Array<*> ?: return
        val format = intent.getStringExtra("format") ?: DEFAULT_FORMAT

        var address: String? = null
        var body: String? = null
        for (raw in pdus) {
            val pdu = raw as? ByteArray ?: continue
            val message = createFromPdu(pdu, format) ?: continue
            message.displayOriginatingAddress?.let { address = it }
            message.displayMessageBody?.let { body = it }
        }
        if (address.isNullOrBlank() || body.isNullOrBlank()) return

        val name = ContactLookup.displayName(context, address!!)
        NotificationEventHub.post(
            mapOf(
                "appId" to NotificationAppIds.SMS,
                "title" to (name ?: address!!),
                "text" to body!!,
                "packageName" to PACKAGE_TELEPHONY_SMS,
                "postedAtMillis" to System.currentTimeMillis(),
            ),
        )
    }

    private fun createFromPdu(pdu: ByteArray, format: String): SmsMessage? =
        try {
            SmsMessage.createFromPdu(pdu, format)
        } catch (e: RuntimeException) {
            // Битый PDU (например, CB-сообщение в общем extras) — пропускаем.
            null
        }

    companion object {
        /** Синтетический источник событий SMS (не package). */
        const val PACKAGE_TELEPHONY_SMS = "sportplus.telephony.sms"

        /** Формат по умолчанию, если система не положила `format` в extras. */
        private const val DEFAULT_FORMAT = "3gpp"
    }
}
