package com.sportplus.sportplus

import android.content.Context
import android.util.Log

object WatchNotificationDispatcher {
    fun dispatch(context: Context, event: Map<String, Any?>) {
        if (event["dropped"] == true) {
            NotificationEventHub.post(event)
            return
        }
        val appId = event["appId"] as? Int ?: return
        val runtime = WatchConnectionRuntime.get(context)
        if (!runtime.store.notificationSettings().allows(appId)) {
            Log.i("WatchBle", "notification filtered appId=$appId")
            postDiagnostic(event, "filtered")
            return
        }
        runtime.sendNotification(
            appId,
            event["title"] as? String ?: "",
            event["text"] as? String ?: "",
        ) { success, error ->
            when {
                success -> {
                    Log.i("WatchBle", "notification sent appId=$appId")
                    postDiagnostic(event, "sent")
                }
                error != "no_connection" -> {
                    Log.w("WatchBle", "notification error appId=$appId error=$error")
                    postDiagnostic(event, "error", error)
                }
            }
        }
    }

    private fun postDiagnostic(
        source: Map<String, Any?>,
        status: String,
        error: String? = null,
    ) {
        val event = HashMap(source)
        event["title"] = ""
        event["text"] = ""
        event["dispatchStatus"] = status
        error?.let { event["error"] = it }
        NotificationEventHub.post(event)
    }
}
