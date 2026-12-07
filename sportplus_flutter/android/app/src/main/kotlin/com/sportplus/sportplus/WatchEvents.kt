package com.sportplus.sportplus

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel

object WatchEvents {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null

    fun attach(newSink: EventChannel.EventSink, connectionState: Map<String, Any?>) {
        mainHandler.post {
            sink = newSink
            newSink.success(connectionState)
        }
    }

    fun detach(oldSink: EventChannel.EventSink?) {
        mainHandler.post {
            if (sink === oldSink) sink = null
        }
    }

    fun updateConnection(event: Map<String, Any?>) {
        post(event)
    }

    fun post(event: Map<String, Any?>) {
        mainHandler.post { sink?.success(event) }
    }

    fun runOnMain(action: () -> Unit) {
        mainHandler.post(action)
    }
}
