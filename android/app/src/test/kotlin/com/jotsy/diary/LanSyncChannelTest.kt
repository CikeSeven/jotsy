package com.jotsy.diary

import android.app.Activity
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.os.Build
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.StandardMethodCodec
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.nio.ByteBuffer

private class LanSyncTestActivity : Activity()

private class LanSyncTestMessenger : BinaryMessenger {
  private var handler: BinaryMessenger.BinaryMessageHandler? = null
  val outgoingMethods = mutableListOf<String>()

  override fun send(channel: String, message: ByteBuffer?) {
    recordOutgoing(message)
  }

  override fun send(
    channel: String,
    message: ByteBuffer?,
    callback: BinaryMessenger.BinaryReply?,
  ) {
    recordOutgoing(message)
    callback?.reply(null)
  }

  private fun recordOutgoing(message: ByteBuffer?) {
    if (message == null) return
    val copy = message.duplicate()
    copy.rewind()
    val call = StandardMethodCodec.INSTANCE.decodeMethodCall(copy)
    outgoingMethods.add(call.method)
  }

  override fun setMessageHandler(
    channel: String,
    handler: BinaryMessenger.BinaryMessageHandler?,
  ) {
    this.handler = handler
  }

  data class Reply(var completed: Boolean = false, var value: Any? = null)

  fun invoke(method: String, arguments: Any? = null): Reply {
    val reply = Reply()
    val encoded = StandardMethodCodec.INSTANCE.encodeMethodCall(MethodCall(method, arguments))
    encoded.rewind()
    handler?.onMessage(encoded) { bytes ->
      reply.completed = true
      if (bytes != null) {
        bytes.rewind()
        reply.value = StandardMethodCodec.INSTANCE.decodeEnvelope(bytes)
      }
    }
    return reply
  }
}

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [29, 33])
class LanSyncChannelTest {
  private lateinit var activity: LanSyncTestActivity
  private lateinit var messenger: LanSyncTestMessenger
  private lateinit var channel: LanSyncChannel

  @Before
  fun setUp() {
    LanSyncForegroundService.isRunning = false
    activity = Robolectric.buildActivity(LanSyncTestActivity::class.java).setup().get()
    messenger = LanSyncTestMessenger()
    channel = LanSyncChannel(activity, messenger)
  }

  @After
  fun tearDown() {
    channel.dispose()
    LanSyncForegroundService.isRunning = false
  }

  @Test
  fun backgroundKeepAliveStartsAndStopsForegroundService() {
    val startReply = messenger.invoke(
      "setBackgroundKeepAlive",
      mapOf(
        "enabled" to true,
        "channelName" to "局域网同步",
        "title" to "后台同步运行中",
        "text" to "保持设备在线",
      ),
    )
    assertTrue(startReply.completed)
    assertEquals(true, startReply.value)

    val startedIntent = shadowOf(activity).nextStartedService
    assertNotNull(startedIntent)
    assertEquals(LanSyncForegroundService::class.java.name, startedIntent.component?.className)
    assertEquals("后台同步运行中", startedIntent.getStringExtra("title"))

    // Simulate service having entered foreground: repeated keep-alive updates notice without restarting.
    LanSyncForegroundService.isRunning = true
    assertEquals(
      true,
      messenger.invoke(
        "setBackgroundKeepAlive",
        mapOf("enabled" to true, "channelName" to "局域网同步", "title" to "同步中", "text" to "…"),
      ).value,
    )
    assertEquals(null, shadowOf(activity).nextStartedService)

    // If the service subsequently stopped/crashed, keep-alive must restart it on next attempt.
    LanSyncForegroundService.isRunning = false
    assertEquals(
      true,
      messenger.invoke(
        "setBackgroundKeepAlive",
        mapOf("enabled" to true, "channelName" to "局域网同步", "title" to "恢复", "text" to "…"),
      ).value,
    )
    assertNotNull(shadowOf(activity).nextStartedService)

    val stopReply = messenger.invoke("setBackgroundKeepAlive", mapOf("enabled" to false))
    assertTrue(stopReply.completed)
    assertEquals(true, stopReply.value)

    val stoppedIntent = shadowOf(activity.application).nextStoppedService
    assertNotNull(stoppedIntent)
    assertEquals(LanSyncForegroundService::class.java.name, stoppedIntent.component?.className)
  }

  @Test
  fun transferLockAndSystemQueriesSucceedCleanly() {
    assertTrue(messenger.invoke("setTransferActive", mapOf("active" to true)).completed)
    assertTrue(messenger.invoke("setTransferActive", mapOf("active" to false)).completed)

    val battery = messenger.invoke("isIgnoringBatteryOptimizations")
    assertTrue(battery.completed)
    assertTrue(battery.value is Boolean)

    val noBackup = messenger.invoke("noBackupDirectory")
    assertTrue(noBackup.completed)
    assertEquals(activity.applicationContext.noBackupFilesDir.absolutePath, noBackup.value)

    val name = messenger.invoke("deviceName")
    assertTrue(name.completed)
    assertFalse((name.value as? String).isNullOrBlank())
  }

  @Test
  fun screenOnBroadcastPushesSystemWakeToDart() {
    activity.applicationContext.sendBroadcast(Intent(Intent.ACTION_SCREEN_ON))
    shadowOf(Looper.getMainLooper()).idle()
    assertTrue(messenger.outgoingMethods.contains("onSystemWake"))
  }

  @Test
  fun foregroundServiceHandlesNullIntentAndBuildsLowPriorityChannel() {
    val controller = Robolectric.buildService(LanSyncForegroundService::class.java).create()
    val service = controller.get()

    val nullResult = service.onStartCommand(null, 0, 1)
    assertEquals(Service.START_NOT_STICKY, nullResult)
    assertFalse(LanSyncForegroundService.isRunning)
    assertTrue(shadowOf(service).isStoppedBySelf)

    val freshController = Robolectric.buildService(LanSyncForegroundService::class.java).create()
    val fresh = freshController.get()
    val intent = LanSyncServiceNoticeData(
      channelName = "LAN sync",
      title = "LAN sync active",
      text = "Keeping devices connected",
    ).putInto(Intent(fresh, LanSyncForegroundService::class.java))

    val startResult = fresh.onStartCommand(intent, 0, 2)
    assertEquals(Service.START_NOT_STICKY, startResult)
    assertTrue(LanSyncForegroundService.isRunning)
    assertEquals(
      LanSyncForegroundService.NOTIFICATION_ID,
      shadowOf(fresh).lastForegroundNotificationId,
    )
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      val manager = fresh.getSystemService(NotificationManager::class.java)
      val created = manager?.getNotificationChannel(LanSyncForegroundService.CHANNEL_ID)
      assertNotNull(created)
      assertEquals(NotificationManager.IMPORTANCE_LOW, created?.importance)
    }

    fresh.onTaskRemoved(Intent())
    assertFalse(LanSyncForegroundService.isRunning)
    assertTrue(shadowOf(fresh).isStoppedBySelf)
    freshController.destroy()
    assertFalse(LanSyncForegroundService.isRunning)
  }
}
