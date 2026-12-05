package com.jotsy.diary

import android.content.Context
import android.os.Vibrator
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
import org.robolectric.Shadows
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowVibrator
import java.nio.ByteBuffer

private class HoldHapticTestMessenger : BinaryMessenger {
  private var handler: BinaryMessenger.BinaryMessageHandler? = null

  override fun send(channel: String, message: ByteBuffer?) {}
  override fun send(
    channel: String,
    message: ByteBuffer?,
    callback: BinaryMessenger.BinaryReply?,
  ) {}

  override fun setMessageHandler(
    channel: String,
    handler: BinaryMessenger.BinaryMessageHandler?,
  ) {
    this.handler = handler
  }

  fun invoke(method: String, arguments: Any? = null): Any? {
    var decoded: Any? = null
    val encoded = StandardMethodCodec.INSTANCE.encodeMethodCall(MethodCall(method, arguments))
    encoded.rewind()
    handler?.onMessage(encoded) { bytes ->
      if (bytes != null) {
        bytes.rewind()
        decoded = StandardMethodCodec.INSTANCE.decodeEnvelope(bytes)
      }
    }
    return decoded
  }
}

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [29, 33])
class HoldHapticChannelTest {
  private lateinit var context: Context
  private lateinit var vibrator: Vibrator
  private lateinit var shadowVibrator: ShadowVibrator
  private lateinit var messenger: HoldHapticTestMessenger
  private var hapticEnabled = true
  private lateinit var channel: HoldHapticChannel

  @Before
  fun setUp() {
    context = RuntimeEnvironment.getApplication()
    @Suppress("DEPRECATION")
    vibrator = context.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
    shadowVibrator = Shadows.shadowOf(vibrator)
    shadowVibrator.setHasVibrator(true)
    shadowVibrator.setHasAmplitudeControl(true)
    hapticEnabled = true
    messenger = HoldHapticTestMessenger()
    channel = HoldHapticChannel(
      context = context,
      messenger = messenger,
      vibratorProvider = { vibrator },
      hapticEnabledProvider = { hapticEnabled },
    )
  }

  @After
  fun tearDown() {
    channel.dispose()
  }

  @Test
  fun amplitudeWaveformRampsMonotonicallyWithLeadInAndEndBreath() {
    val waveform = HoldHapticChannel.buildAmplitudeWaveform(durationMs = 700L, startProgress = 0.0)
    assertNotNull(waveform)
    waveform!!

    // 起点 45ms 静默缓冲，总时长精确落到 680ms（为 700ms 确认落点留 20ms 空隙）。
    assertEquals(45L, waveform.timings.first())
    assertEquals(0, waveform.amplitudes.first())
    assertEquals(680L, waveform.timings.sum())
    assertEquals(waveform.timings.size, waveform.amplitudes.size)

    val activeAmps = waveform.amplitudes.drop(1)
    assertTrue(activeAmps.size >= 15)
    assertEquals(28, activeAmps.first())
    assertEquals(210, activeAmps.last())
    for (i in 1 until activeAmps.size) {
      assertTrue(
        "Amplitude must not decrease: ${activeAmps[i - 1]} -> ${activeAmps[i]}",
        activeAmps[i] >= activeAmps[i - 1],
      )
    }
  }

  @Test
  fun amplitudeWaveformResumesWithoutLeadInWhenStartProgressPositive() {
    val waveform = HoldHapticChannel.buildAmplitudeWaveform(durationMs = 455L, startProgress = 0.35)
    assertNotNull(waveform)
    waveform!!

    assertEquals(435L, waveform.timings.sum())
    assertTrue(waveform.amplitudes.first() > 40)
    assertEquals(210, waveform.amplitudes.last())
  }

  @Test
  fun amplitudeWaveformReturnsNullWhenRemainingDurationTooShort() {
    assertNull(HoldHapticChannel.buildAmplitudeWaveform(durationMs = 30L, startProgress = 0.96))
  }

  @Test
  fun pulsePatternEscalatesOnDurationsAndShrinksGaps() {
    val pattern = HoldHapticChannel.buildPulsePattern(durationMs = 700L, startProgress = 0.0)
    assertNotNull(pattern)
    pattern!!

    // 偶数位为 OFF，奇数位为 ON。
    assertEquals(45L, pattern[0])
    assertTrue(pattern.sum() <= 680L)
    val onDurations = pattern.filterIndexed { index, _ -> index % 2 == 1 }
    val offGaps = pattern.filterIndexed { index, _ -> index >= 2 && index % 2 == 0 }
    assertTrue(onDurations.size >= 6)
    assertTrue(onDurations.last() > onDurations.first())
    assertTrue(offGaps.last() < offGaps.first())
  }

  @Test
  fun startCancelAndCompleteDriveVibrator() {
    val started = messenger.invoke(
      "startHold",
      mapOf("durationMs" to 700, "startProgress" to 0.0),
    )
    assertEquals(true, started)
    assertTrue(shadowVibrator.isVibrating)

    messenger.invoke("cancelHold")
    assertFalse(shadowVibrator.isVibrating)
    assertTrue(shadowVibrator.isCancelled)

    val completed = messenger.invoke("completeHold")
    assertEquals(true, completed)
    assertTrue(shadowVibrator.isVibrating)
  }

  @Test
  fun startHoldFallsBackToPulsePatternWithoutAmplitudeControl() {
    shadowVibrator.setHasAmplitudeControl(false)

    val started = messenger.invoke(
      "startHold",
      mapOf("durationMs" to 700, "startProgress" to 0.0),
    )
    assertEquals(true, started)
    assertTrue(shadowVibrator.isVibrating)
  }

  @Test
  fun respectsDisabledSystemHapticsAndMissingVibrator() {
    hapticEnabled = false
    assertEquals(
      true,
      messenger.invoke("startHold", mapOf("durationMs" to 700, "startProgress" to 0.0)),
    )
    assertFalse(shadowVibrator.isVibrating)
    assertEquals(true, messenger.invoke("completeHold"))
    assertFalse(shadowVibrator.isVibrating)

    hapticEnabled = true
    shadowVibrator.setHasVibrator(false)
    assertEquals(
      true,
      messenger.invoke("startHold", mapOf("durationMs" to 700, "startProgress" to 0.0)),
    )
    assertFalse(shadowVibrator.isVibrating)
  }
}
