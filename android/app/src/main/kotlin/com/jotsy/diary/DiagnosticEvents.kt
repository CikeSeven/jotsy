package com.jotsy.diary

import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel

/** Only publish app callbacks while recording. Never pass intents, URIs or permission names. */
internal class DiagnosticEvents(messenger: BinaryMessenger) : EventChannel.StreamHandler {
  private val channel = EventChannel(messenger, "com.jotsy.diary/diagnostic_events")
  private var sink: EventChannel.EventSink? = null

  init {
    channel.setStreamHandler(this)
  }

  override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
    sink = events
    emit("sdk", Build.VERSION.SDK_INT)
    emit("heapLimitMiB", (Runtime.getRuntime().maxMemory() / (1024 * 1024)).toInt())
  }

  override fun onCancel(arguments: Any?) {
    sink = null
  }

  fun emit(event: String, value: Int? = null) {
    sink?.success(mapOf("event" to event, "value" to value))
  }

  fun dispose() {
    sink = null
    channel.setStreamHandler(null)
  }
}
