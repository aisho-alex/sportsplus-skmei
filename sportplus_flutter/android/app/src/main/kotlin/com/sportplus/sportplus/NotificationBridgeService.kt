package com.sportplus.sportplus

import android.Manifest
import android.app.Notification
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.telephony.PhoneStateListener
import android.telephony.TelephonyManager
import io.flutter.plugin.common.EventChannel
import java.security.MessageDigest

/**
 * NotificationListenerService → Flutter.
 *
 * Выполняет маппинг package name → appId Sports+ 0..16; текст извлекается
 * каскадом (EXTRA_TEXT → EXTRA_BIG_TEXT →
 * MessagingStyle → EXTRA_TEXT_LINES → EXTRA_SUB_TEXT → title), потому что
 * современные мессенджеры (MAX и др.) не всегда заполняют `android.text`.
 *
 * Дополнительно сервис — хозяин прослушки входящих звонков (appId 0):
 * PhoneStateListener для API ≥ 28 (`y1/d.java` оригинала) и динамический
 * BroadcastReceiver на `PHONE_STATE` ниже (`PhoneStateReceiver.java`).
 * SMS (appId 1) приходят отдельно — из [SmsReceiver] по манифесту.
 *
 * События передаются напрямую в [WatchNotificationDispatcher], который
 * фильтрует категории и ставит кадры в очередь нативного BLE-сервиса.
 * Flutter engine для доставки не требуется. [NotificationEventHub] хранит
 * только ограниченный буфер диагностики для открытого UI.
 */
class NotificationBridgeService : NotificationListenerService() {

    private var telephonyManager: TelephonyManager? = null
    private var callStateListener: PhoneStateListener? = null
    private var phoneStateReceiver: BroadcastReceiver? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
        updateCallStateRegistration()
    }

    override fun onDestroy() {
        unregisterCallState()
        if (instance === this) instance = null
        super.onDestroy()
    }

    /**
     * (Пере)регистрирует прослушку входящих звонков по текущим разрешениям.
     * Вызывается из `onCreate` и повторно из Dart через MainActivity после
     * выдачи READ_PHONE_STATE/READ_CALL_LOG (баг: UI оставался disabled,
     * потому что регистрация происходила только при создании сервиса).
     *
     * @return `true`, если прослушка активна.
     */
    fun updateCallStateRegistration(): Boolean {
        if (!hasCallPermissions()) {
            unregisterCallState()
            return false
        }
        if (callStateListener != null || phoneStateReceiver != null) return true
        val manager = getSystemService(TelephonyManager::class.java) ?: return false
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            registerCallStateListener(manager)
        } else {
            registerPhoneStateReceiver()
        }
    }

    /** API ≥ 28: `PhoneStateListener` (`y1/d.java:20-61`, `g1/f.java:361-369`). */
    private fun registerCallStateListener(manager: TelephonyManager): Boolean {
        val listener = object : PhoneStateListener() {
            @Deprecated("deprecated in API 31, но остаётся рабочим колбэком")
            override fun onCallStateChanged(state: Int, phoneNumber: String?) {
                if (state == TelephonyManager.CALL_STATE_RINGING) {
                    onIncomingCall(phoneNumber)
                }
            }
        }
        // Двухаргументный listen deprecated с API 31, но остаётся рабочим
        // на всех версиях (executor-перегрузка в SDK-стабах недоступна).
        @Suppress("DEPRECATION")
        manager.listen(listener, PhoneStateListener.LISTEN_CALL_STATE)
        telephonyManager = manager
        callStateListener = listener
        return true
    }

    /**
     * API < 28 fallback: динамический receiver на `PHONE_STATE`
     * (`PhoneStateReceiver.java:20-52`, `g1/f.java:348-359`), приоритет
     * MAX_VALUE, как в оригинале.
     */
    private fun registerPhoneStateReceiver(): Boolean {
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                if (intent.action != TelephonyManager.ACTION_PHONE_STATE_CHANGED) return
                val state = intent.getStringExtra(TelephonyManager.EXTRA_STATE)
                if (state == TelephonyManager.EXTRA_STATE_RINGING) {
                    onIncomingCall(
                        intent.getStringExtra(TelephonyManager.EXTRA_INCOMING_NUMBER),
                    )
                }
            }
        }
        val filter = IntentFilter(TelephonyManager.ACTION_PHONE_STATE_CHANGED)
        filter.priority = Int.MAX_VALUE
        registerReceiver(receiver, filter)
        phoneStateReceiver = receiver
        return true
    }

    private fun unregisterCallState() {
        callStateListener?.let { listener ->
            telephonyManager?.let { manager ->
                @Suppress("DEPRECATION")
                manager.listen(listener, PhoneStateListener.LISTEN_NONE)
            }
        }
        callStateListener = null
        telephonyManager = null
        phoneStateReceiver?.let { unregisterReceiver(it) }
        phoneStateReceiver = null
    }

    private fun hasCallPermissions(): Boolean =
        hasPermission(Manifest.permission.READ_PHONE_STATE) &&
            hasPermission(Manifest.permission.READ_CALL_LOG)

    /**
     * Логика оригинала (`y1/d.java:42-58`): только RINGING с непустым
     * номером; имя контакта из PhoneLookup, если имени нет — сам номер;
     * content = номер. Состояния OFFHOOK/IDLE игнорируются, команды
     * «звонок завершён» в протоколе нет.
     */
    private fun onIncomingCall(number: String?) {
        if (number.isNullOrBlank()) return
        val name = ContactLookup.displayName(this, number)
        WatchNotificationDispatcher.dispatch(this,
            mapOf(
                "appId" to NotificationAppIds.INCOMING_CALL,
                "title" to (name ?: number),
                "text" to number,
                "packageName" to PACKAGE_TELEPHONY_CALL,
                "postedAtMillis" to System.currentTimeMillis(),
            ),
        )
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        if (sbn.packageName == packageName) return
        val notification = sbn.notification ?: return
        val appId = NotificationAppIds.forPackage(sbn.packageName)
        val flags = notification.flags
        // Оригинал этих фильтров не делает, но без них на часы уходят
        // «вечные» уведомления (foreground-сервисы, медиаплееры) и
        // дубликаты от group summary.
        if (flags and Notification.FLAG_ONGOING_EVENT != 0) {
            postDropped(sbn, appId, "ongoing")
            return
        }
        if (flags and Notification.FLAG_GROUP_SUMMARY != 0) {
            postDropped(sbn, appId, "group_summary")
            return
        }
        val extras = notification.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString().orEmpty()
        val text = extractText(extras, title)
        // Пустой content в оригинале отбрасывает сообщение (y1/b.java:209).
        if (text.isBlank()) {
            postDropped(sbn, appId, "blank_text")
            return
        }

        // Фильтры содержимого оригинала (NotificationService.java:33–66).
        if (appId == NotificationAppIds.QQ && title == "“QQ”正在运行") return
        if (appId == NotificationAppIds.WHATSAPP && title.isBlank()) return

        WatchNotificationDispatcher.dispatch(this,
            mapOf(
                "appId" to appId,
                "title" to title,
                "text" to text,
                "packageName" to sbn.packageName,
                "postedAtMillis" to sbn.postTime,
                "notificationKey" to sbn.key,
                "contentHash" to contentHash(title, text),
            ),
        )
    }

    /**
     * Каскад извлечения текста. MAX (`ru.oneme.app`) и другие современные
     * мессенджеры публикуют MessagingStyle-уведомления, где `android.text`
     * не заполнен, — по одному EXTRA_TEXT такие сообщения терялись.
     */
    private fun extractText(extras: Bundle, title: String): String {
        extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()
            ?.takeIf { it.isNotBlank() }?.let { return it }
        extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()
            ?.takeIf { it.isNotBlank() }?.let { return it }
        messagingStyleText(extras)?.let { return it }
        extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)
            ?.joinToString("\n") { it.toString() }
            ?.trim()
            ?.takeIf { it.isNotEmpty() }
            ?.let { return it }
        extras.getCharSequence(Notification.EXTRA_SUB_TEXT)?.toString()
            ?.takeIf { it.isNotBlank() }?.let { return it }
        return title
    }

    /** Последнее непустое сообщение MessagingStyle (`android.messages`). */
    @Suppress("DEPRECATION")
    private fun messagingStyleText(extras: Bundle): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return null
        val messages = Notification.MessagingStyle.Message.getMessagesFromBundleArray(
            extras.getParcelableArray(Notification.EXTRA_MESSAGES),
        )
        for (i in messages.indices.reversed()) {
            val text = messages[i].text?.toString()?.takeIf { it.isNotBlank() }
            if (text != null) return text
        }
        return null
    }

    private fun contentHash(title: String, text: String): String {
        val digest = MessageDigest.getInstance("SHA-256")
            .digest("$title\n$text".toByteArray(Charsets.UTF_8))
        return digest.take(4).joinToString("") { byte -> "%02x".format(byte) }
    }

    /**
     * Диагностика отброшенных уведомлений — только для отслеживаемых
     * пакетов (маппированные мессенджеры и MAX), чтобы журнал не тонул в
     * системном шуме. Событие помечено `dropped`: Dart его журналирует,
     * но на часы не отправляет.
     */
    private fun postDropped(sbn: StatusBarNotification, appId: Int, reason: String) {
        if (!NotificationAppIds.isDiagnosticPackage(sbn.packageName)) return
        WatchNotificationDispatcher.dispatch(this,
            mapOf(
                "appId" to appId,
                "title" to "",
                "text" to "",
                "packageName" to sbn.packageName,
                "postedAtMillis" to sbn.postTime,
                "dropped" to true,
                "dropReason" to reason,
                "notificationKey" to sbn.key,
            ),
        )
    }

    companion object {
        /** Синтетический источник событий входящего звонка (не package). */
        const val PACKAGE_TELEPHONY_CALL = "sportplus.telephony.call"

        @Volatile
        private var instance: NotificationBridgeService? = null

        /**
         * Перепроверяет READ_PHONE_STATE/READ_CALL_LOG и включает прослушку
         * звонков, если разрешения только что выданы. Вызывается из
         * MainActivity по запросу Dart; `false` — сервис не поднят системой
         * (нет notification access) или разрешений всё ещё нет.
         */
        fun refreshCallStateListener(): Boolean =
            instance?.updateCallStateRegistration() ?: false
    }
}

/** Package name → appId Sports+. */
object NotificationAppIds {
    const val INCOMING_CALL = 0
    const val SMS = 1
    const val QQ = 2
    const val WE_CHAT = 3
    const val TWITTER = 4
    const val FACEBOOK = 5
    const val WHATSAPP = 6
    const val SKYPE = 7
    const val EMAIL = 8
    const val TIK_TOK = 9
    const val INSTAGRAM = 10
    const val LINE = 11
    const val KAKAO_TALK = 12
    const val TELEGRAM = 13
    const val VIBER = 14
    const val LINKED_IN = 15
    const val OTHER = 16

    private val mailPackages = setOf(
        "com.android.email",
        "com.htc.android.mail",
        "com.lge.email",
        "com.samsung.android.email.composer",
        "com.google.android.gm",
        "com.tencent.androidqqmail",
        "com.netease.mail",
        "com.yahoo.mobile.client.android.mail",
        "com.microsoft.office.outlook",
    )

    /** MAX (мессенджер VK). Исходный слот «прочие», доставка через WeChat. */
    private val maxPackages = setOf(
        "ru.oneme.app",
    )

    fun forPackage(packageName: String): Int = when (packageName) {
        "com.tencent.mobileqq" -> QQ
        "com.tencent.mm" -> WE_CHAT
        "com.twitter.android" -> TWITTER
        "com.facebook.katana", "com.facebook.orca" -> FACEBOOK
        "com.whatsapp" -> WHATSAPP
        "com.skype.polaris", "com.skype.rover" -> SKYPE
        "com.ss.android.ugc.aweme" -> TIK_TOK
        "com.instagram.android" -> INSTAGRAM
        "jp.naver.line.android" -> LINE
        "com.kakao.talk" -> KAKAO_TALK
        "org.telegram.messenger", "org.telegram.messenger.web",
        "org.telegram.plus", "org.thunderdog.challegram" -> TELEGRAM
        "com.viber.voip" -> VIBER
        "com.linkedin.android" -> LINKED_IN
        in maxPackages -> OTHER
        else -> when {
            packageName in mailPackages || packageName.contains("mail") -> EMAIL
            else -> OTHER
        }
    }

    /**
     * Пакеты, чьи отброшенные уведомления журналируются: маппированные
     * приложения (appId 0..15) и MAX — формально он OTHER, но отслеживается
     * явно, иначе его отбросы были бы неотличимы от системного шума.
     */
    fun isDiagnosticPackage(packageName: String): Boolean =
        forPackage(packageName) != OTHER || packageName in maxPackages
}

/**
 * Точка соединения сервиса и EventChannel. Колбэки
 * NotificationListenerService приходят на главный поток, но [post] всё равно
 * маршалится через main [Handler] — контракт EventSink требует main thread.
 */
object NotificationEventHub {
    private const val MAX_BUFFERED = 100

    private val mainHandler = Handler(Looper.getMainLooper())
    private val buffer = ArrayDeque<Map<String, Any?>>()
    private var sink: EventChannel.EventSink? = null

    fun post(event: Map<String, Any?>) {
        mainHandler.post {
            val active = sink
            if (active != null) {
                active.success(event)
            } else {
                while (buffer.size >= MAX_BUFFERED) buffer.removeFirst()
                buffer.addLast(event)
            }
        }
    }

    /** Подписка Dart: сбрасывает накопленный буфер и переключает поток. */
    fun attach(newSink: EventChannel.EventSink) {
        mainHandler.post {
            sink = newSink
            while (buffer.isNotEmpty()) {
                newSink.success(buffer.removeFirst())
            }
        }
    }

    fun detach(oldSink: EventChannel.EventSink?) {
        mainHandler.post {
            if (sink === oldSink) sink = null
        }
    }
}
