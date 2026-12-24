package com.jotsy.diary

import android.content.Context
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.StandardMethodCodec
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import java.io.File
import java.nio.ByteBuffer

private sealed class InvokeOutcome {
  data class Success(val value: Any?) : InvokeOutcome()
  data class Error(val code: String, val message: String?) : InvokeOutcome()
}

private class AudioChannelTestMessenger : BinaryMessenger {
  private val handlers = LinkedHashMap<String, BinaryMessenger.BinaryMessageHandler>()
  val events = mutableListOf<Map<*, *>>()

  override fun send(channel: String, message: ByteBuffer?) {
    if (channel != DiaryAudioPlayerChannel.EVENT_CHANNEL || message == null) return
    message.rewind()
    val decoded = StandardMethodCodec.INSTANCE.decodeEnvelope(message)
    if (decoded is Map<*, *>) {
      events.add(decoded)
    }
  }

  override fun send(
    channel: String,
    message: ByteBuffer?,
    callback: BinaryMessenger.BinaryReply?,
  ) {
    send(channel, message)
  }

  override fun setMessageHandler(
    channel: String,
    handler: BinaryMessenger.BinaryMessageHandler?,
  ) {
    if (handler == null) {
      handlers.remove(channel)
    } else {
      handlers[channel] = handler
    }
  }

  fun startListeningEvents() {
    val encoded = StandardMethodCodec.INSTANCE.encodeMethodCall(MethodCall("listen", null))
    encoded.rewind()
    handlers[DiaryAudioPlayerChannel.EVENT_CHANNEL]?.onMessage(encoded) {}
  }

  fun invokeAsync(
    method: String,
    arguments: Any? = null,
    onResult: (InvokeOutcome) -> Unit,
  ) {
    val encoded = StandardMethodCodec.INSTANCE.encodeMethodCall(MethodCall(method, arguments))
    encoded.rewind()
    handlers[DiaryAudioPlayerChannel.METHOD_CHANNEL]?.onMessage(encoded) { bytes ->
      if (bytes == null) {
        onResult(InvokeOutcome.Success(null))
        return@onMessage
      }
      bytes.rewind()
      try {
        onResult(InvokeOutcome.Success(StandardMethodCodec.INSTANCE.decodeEnvelope(bytes)))
      } catch (error: io.flutter.plugin.common.FlutterException) {
        onResult(InvokeOutcome.Error(error.code, error.message))
      }
    }
  }

  fun invokeSync(method: String, arguments: Any? = null): InvokeOutcome {
    var outcome: InvokeOutcome? = null
    invokeAsync(method, arguments) { outcome = it }
    return requireNotNull(outcome) { "Expected synchronous reply for $method" }
  }
}

private class FakeNativeAudioEngine : NativeAudioEngine {
  var dataSourceFile: File? = null
  var prepareCalls = 0
  var startCalls = 0
  var pauseCalls = 0
  var seekTargets = mutableListOf<Int>()
  var releaseCalls = 0
  var duration: Int = 12_000
  var position: Int = 0
  var failPause: Exception? = null

  private var onPrepared: (() -> Unit)? = null
  private var onCompletion: (() -> Unit)? = null
  private var onSeekComplete: (() -> Unit)? = null
  private var onError: ((Int, Int) -> Boolean)? = null

  override fun setListeners(
    onPrepared: () -> Unit,
    onCompletion: () -> Unit,
    onSeekComplete: () -> Unit,
    onError: (what: Int, extra: Int) -> Boolean,
  ) {
    this.onPrepared = onPrepared
    this.onCompletion = onCompletion
    this.onSeekComplete = onSeekComplete
    this.onError = onError
  }

  override fun setDataSource(file: File) {
    dataSourceFile = file
  }

  override fun prepareAsync() {
    prepareCalls++
  }

  override fun start() {
    startCalls++
  }

  override fun pause() {
    pauseCalls++
    failPause?.let { throw it }
  }

  override fun seekTo(positionMs: Int) {
    seekTargets.add(positionMs)
    position = positionMs
  }

  override val durationMs: Int
    get() = duration

  override val currentPositionMs: Int
    get() = position

  override fun release() {
    releaseCalls++
  }

  fun triggerPrepared() {
    onPrepared?.invoke()
  }

  fun triggerSeekComplete() {
    onSeekComplete?.invoke()
  }

  fun triggerCompletion() {
    onCompletion?.invoke()
  }

  fun triggerError(what: Int, extra: Int): Boolean {
    return onError?.invoke(what, extra) ?: false
  }
}

private class FakeAudioFocusGate : AudioFocusGate {
  var grantNext = true
  var requestCalls = 0
  var abandonCalls = 0
  private var listener: ((Int) -> Unit)? = null

  override fun requestFocus(onChange: (Int) -> Unit): Boolean {
    requestCalls++
    if (!grantNext) return false
    listener = onChange
    return true
  }

  override fun abandonFocus() {
    abandonCalls++
    listener = null
  }

  fun dispatchFocusChange(change: Int) {
    listener?.invoke(change)
  }
}

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [29, 33])
class DiaryAudioPlayerChannelTest {
  private lateinit var context: Context
  private lateinit var messenger: AudioChannelTestMessenger
  private lateinit var createdEngines: MutableList<FakeNativeAudioEngine>
  private lateinit var createdFocusGates: MutableList<FakeAudioFocusGate>
  private lateinit var channel: DiaryAudioPlayerChannel
  private lateinit var sampleFile: File

  @Before
  fun setUp() {
    context = RuntimeEnvironment.getApplication()
    messenger = AudioChannelTestMessenger()
    createdEngines = mutableListOf()
    createdFocusGates = mutableListOf()
    channel = DiaryAudioPlayerChannel(
      context = context,
      messenger = messenger,
      engineFactory = { FakeNativeAudioEngine().also { createdEngines.add(it) } },
      mainHandler = Handler(Looper.getMainLooper()),
      focusGateFactory = { FakeAudioFocusGate().also { createdFocusGates.add(it) } },
    )
    messenger.startListeningEvents()
    sampleFile = File.createTempFile("jotsy_audio_#1_100%", ".m4a", context.cacheDir).apply {
      writeBytes(byteArrayOf(0x00, 0x01, 0x02, 0x03))
    }
  }

  @After
  fun tearDown() {
    channel.dispose()
    sampleFile.delete()
  }

  @Test
  fun playStartsExplicitlyThenPausesResumesSeeksAndCompletesCleanly() {
    var playOutcome: InvokeOutcome? = null
    messenger.invokeAsync(
      "play",
      mapOf("playerId" to "p1", "path" to sampleFile.absolutePath),
    ) { playOutcome = it }

    assertEquals(1, createdEngines.size)
    val engine = createdEngines.single()
    val focus = createdFocusGates.single()
    assertEquals(sampleFile.absolutePath, engine.dataSourceFile?.absolutePath)
    assertEquals(1, engine.prepareCalls)
    assertNull(playOutcome)

    engine.triggerPrepared()
    assertTrue(playOutcome is InvokeOutcome.Success)
    assertEquals(1, focus.requestCalls)
    assertEquals(1, engine.startCalls)
    assertTrue(messenger.events.any { it["type"] == "duration" && it["durationMs"] == 12_000 })
    assertTrue(messenger.events.any { it["type"] == "state" && it["state"] == "playing" })

    engine.position = 4_200
    assertTrue(
      messenger.invokeSync("pause", mapOf("playerId" to "p1")) is InvokeOutcome.Success,
    )
    assertEquals(1, engine.pauseCalls)
    assertTrue(focus.abandonCalls >= 1)
    assertTrue(messenger.events.any { it["type"] == "position" && it["positionMs"] == 4_200 })
    assertTrue(messenger.events.any { it["type"] == "state" && it["state"] == "paused" })

    // 重复暂停必须幂等，绝不向非 STARTED 态的 MediaPlayer 再次调用 pause()。
    assertTrue(
      messenger.invokeSync("pause", mapOf("playerId" to "p1")) is InvokeOutcome.Success,
    )
    assertEquals(1, engine.pauseCalls)

    assertTrue(
      messenger.invokeSync("resume", mapOf("playerId" to "p1")) is InvokeOutcome.Success,
    )
    assertEquals(2, engine.startCalls)
    assertEquals(2, focus.requestCalls)

    assertTrue(
      messenger.invokeSync("seek", mapOf("playerId" to "p1", "positionMs" to 8_500))
        is InvokeOutcome.Success,
    )
    assertEquals(listOf(8_500), engine.seekTargets)
    engine.triggerSeekComplete()
    assertTrue(messenger.events.any { it["type"] == "position" && it["positionMs"] == 8_500 })

    engine.triggerCompletion()
    assertEquals(1, engine.releaseCalls)
    assertTrue(messenger.events.any { it["type"] == "state" && it["state"] == "completed" })

    // 播完后再次起播应创建全新引擎。
    var replayOutcome: InvokeOutcome? = null
    messenger.invokeAsync(
      "play",
      mapOf("playerId" to "p1", "path" to sampleFile.absolutePath),
    ) { replayOutcome = it }
    assertEquals(2, createdEngines.size)
    createdEngines.last().triggerPrepared()
    assertTrue(replayOutcome is InvokeOutcome.Success)
    assertEquals(1, createdEngines.last().startCalls)
  }

  @Test
  fun pauseDuringPreparingCancelsPendingPlayAndIgnoresLatePrepared() {
    var playOutcome: InvokeOutcome? = null
    messenger.invokeAsync(
      "play",
      mapOf("playerId" to "p1", "path" to sampleFile.absolutePath),
    ) { playOutcome = it }

    val engine = createdEngines.single()
    assertTrue(
      messenger.invokeSync("pause", mapOf("playerId" to "p1")) is InvokeOutcome.Success,
    )
    assertTrue(playOutcome is InvokeOutcome.Success)
    assertEquals(1, engine.releaseCalls)

    // 即使旧引擎异步补发 onPrepared，也绝不再起播。
    engine.triggerPrepared()
    assertEquals(0, engine.startCalls)
    assertFalse(messenger.events.any { it["type"] == "state" && it["state"] == "playing" })
  }

  @Test
  fun audioFocusDeniedFailsPlayWithoutWedgingSubsequentRetry() {
    var firstOutcome: InvokeOutcome? = null
    messenger.invokeAsync(
      "play",
      mapOf("playerId" to "p1", "path" to sampleFile.absolutePath),
    ) { firstOutcome = it }
    val focus = createdFocusGates.single()
    focus.grantNext = false

    createdEngines.single().triggerPrepared()
    val error = firstOutcome as? InvokeOutcome.Error
    assertNotNull(error)
    assertEquals("AUDIO_FOCUS_DENIED", error?.code)
    assertEquals(0, createdEngines.single().startCalls)

    // 焦点恢复后可直接重试起播。
    focus.grantNext = true
    var retryOutcome: InvokeOutcome? = null
    messenger.invokeAsync(
      "play",
      mapOf("playerId" to "p1", "path" to sampleFile.absolutePath),
    ) { retryOutcome = it }
    createdEngines.last().triggerPrepared()
    assertTrue(retryOutcome is InvokeOutcome.Success)
    assertEquals(1, createdEngines.last().startCalls)
  }

  @Test
  fun transientAndPermanentFocusLossSynchronizeStateProperly() {
    messenger.invokeAsync(
      "play",
      mapOf("playerId" to "p1", "path" to sampleFile.absolutePath),
    ) {}
    val engine = createdEngines.single()
    val focus = createdFocusGates.single()
    engine.triggerPrepared()
    assertEquals(1, engine.startCalls)

    focus.dispatchFocusChange(AudioManager.AUDIOFOCUS_LOSS_TRANSIENT)
    assertEquals(1, engine.pauseCalls)
    assertEquals("paused", messenger.events.last()["state"])

    focus.dispatchFocusChange(AudioManager.AUDIOFOCUS_GAIN)
    assertEquals(2, engine.startCalls)
    assertEquals("playing", messenger.events.last()["state"])

    focus.dispatchFocusChange(AudioManager.AUDIOFOCUS_LOSS)
    assertEquals(2, engine.pauseCalls)
    assertEquals("paused", messenger.events.last()["state"])
    assertTrue(focus.abandonCalls >= 1)

    // 永久失焦后即使再次收到 GAIN 也不得自动恢复播放。
    focus.dispatchFocusChange(AudioManager.AUDIOFOCUS_GAIN)
    assertEquals(2, engine.startCalls)
  }

  @Test
  fun runtimeMediaPlayerErrorConsumesCallbackReleasesEngineAndEmitsErrorEvent() {
    messenger.invokeAsync(
      "play",
      mapOf("playerId" to "p1", "path" to sampleFile.absolutePath),
    ) {}
    val engine = createdEngines.single()
    engine.triggerPrepared()

    val consumed = engine.triggerError(-38, 0)
    assertTrue(consumed)
    assertEquals(1, engine.releaseCalls)
    val errorEvent = messenger.events.lastOrNull { it["type"] == "error" }
    assertNotNull(errorEvent)
    assertEquals("MEDIA_PLAYER_ERROR", errorEvent?.get("code"))
  }

  @Test
  fun prepareErrorReportsViaPendingPlayResultWithoutDuplicateEvent() {
    var playOutcome: InvokeOutcome? = null
    messenger.invokeAsync(
      "play",
      mapOf("playerId" to "p1", "path" to sampleFile.absolutePath),
    ) { playOutcome = it }

    val consumed = createdEngines.single().triggerError(1, -1004)
    assertTrue(consumed)
    val error = playOutcome as? InvokeOutcome.Error
    assertNotNull(error)
    assertEquals("MEDIA_PLAYER_ERROR", error?.code)
    assertFalse(messenger.events.any { it["type"] == "error" })
  }

  @Test
  fun missingOrEmptyFileFailsBeforeCreatingMediaPlayer() {
    val missingPath = File(context.cacheDir, "does_not_exist.m4a").absolutePath
    val missingOutcome = messenger.invokeSync(
      "play",
      mapOf("playerId" to "p1", "path" to missingPath),
    )
    assertEquals("FILE_NOT_FOUND", (missingOutcome as? InvokeOutcome.Error)?.code)
    assertTrue(createdEngines.isEmpty())

    val emptyFile = File.createTempFile("jotsy_empty", ".m4a", context.cacheDir)
    try {
      val emptyOutcome = messenger.invokeSync(
        "play",
        mapOf("playerId" to "p1", "path" to emptyFile.absolutePath),
      )
      assertEquals("FILE_NOT_FOUND", (emptyOutcome as? InvokeOutcome.Error)?.code)
      assertTrue(createdEngines.isEmpty())
    } finally {
      emptyFile.delete()
    }
  }
}
