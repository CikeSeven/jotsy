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
  fun tickCompositionStepsEscalateScaleAndTightenGaps() {
    val steps = HoldHapticChannel.buildTickCompositionSteps(
      durationMs = 700L,
      startProgress = 0.0,
      tickDurationMs = 12L,
    )
    assertNotNull(steps)
    steps!!

    // 首颗带 45ms 起手缓冲，整体在 660ms 前收口，为 700ms 确认落点留出空隙。
    assertEquals(45, steps.first().delayMs)
    assertTrue("Expected at least 8 crisp ticks, got ${steps.size}", steps.size >= 8)
    val totalMs = steps.sumOf { it.delayMs.toLong() + 12L }
    assertTrue("Total $totalMs should leave end breath <= 660ms", totalMs <= 660L)

    // 力度逐颗递增，颗粒间隔由疏到密。
    for (i in 1 until steps.size) {
      assertTrue(
        "Scale should rise: ${steps[i - 1].scale} -> ${steps[i].scale}",
        steps[i].scale >= steps[i - 1].scale,
      )
    }
    assertTrue(steps.last().scale > steps.first().scale + 0.4f)
    val interTickGaps = steps.drop(1).map { it.delayMs }
    assertTrue(interTickGaps.first() > interTickGaps.last())
    assertTrue(interTickGaps.last() >= 30)
  }

  @Test
  fun tickCompositionStepsResumeWithoutLeadIn() {
    val steps = HoldHapticChannel.buildTickCompositionSteps(
      durationMs = 455L,
      startProgress = 0.35,
      tickDurationMs = 12L,
    )
    assertNotNull(steps)
    steps!!

    assertEquals(0, steps.first().delayMs)
    assertTrue(steps.first().scale > 0.35f)
  }

  @Test
  fun amplitudePulseWaveformUsesShortCrispPulsesWithSilentGaps() {
    val waveform = HoldHapticChannel.buildAmplitudePulseWaveform(
      durationMs = 700L,
      startProgress = 0.0,
    )
    assertNotNull(waveform)
    waveform!!

    // 起点 45ms 零振幅缓冲，总时长留出 >= 40ms 收口空隙。
    assertEquals(45L, waveform.timings.first())
    assertEquals(0, waveform.amplitudes.first())
    assertTrue(waveform.timings.sum() <= 660L)
    assertEquals(waveform.timings.size, waveform.amplitudes.size)

    val pulseAmps = mutableListOf<Int>()
    val pulseDurations = mutableListOf<Long>()
    val gapDurations = mutableListOf<Long>()
    for (i in 1 until waveform.timings.size) {
      val amp = waveform.amplitudes[i]
      val ms = waveform.timings[i]
      if (i % 2 == 1) {
        assertTrue("Pulse segment must be active", amp > 0)
        assertTrue("Pulse duration $ms must stay short (<= 16ms)", ms in 8L..16L)
        pulseAmps.add(amp)
        pulseDurations.add(ms)
      } else {
        assertEquals("Gap segment must be silent (0 amplitude)", 0, amp)
        assertTrue("Gap $ms must stay distinct (>= 30ms)", ms >= 30L)
        gapDurations.add(ms)
      }
    }

    assertTrue(pulseAmps.size >= 8)
    assertTrue(pulseAmps.last() > pulseAmps.first())
    assertTrue(gapDurations.first() > gapDurations.last())
    for (i in 1 until pulseAmps.size) {
      assertTrue(pulseAmps[i] >= pulseAmps[i - 1])
    }
  }

  @Test
  fun amplitudePulseWaveformReturnsNullWhenRemainingDurationTooShort() {
    assertNull(
      HoldHapticChannel.buildAmplitudePulseWaveform(durationMs = 45L, startProgress = 0.94),
    )
    assertNull(
      HoldHapticChannel.buildTickCompositionSteps(durationMs = 45L, startProgress = 0.94),
    )
  }

  @Test
  fun pulsePatternKeepsShortOnDurationsAndShrinksGaps() {
    val pattern = HoldHapticChannel.buildPulsePattern(durationMs = 700L, startProgress = 0.0)
    assertNotNull(pattern)
    pattern!!

    // 偶数位为 OFF，奇数位为 ON。
    assertEquals(45L, pattern[0])
    assertTrue(pattern.sum() <= 660L)
    val onDurations = pattern.filterIndexed { index, _ -> index % 2 == 1 }
    val offGaps = pattern.filterIndexed { index, _ -> index >= 2 && index % 2 == 0 }
    assertTrue(onDurations.size >= 7)
    assertTrue(onDurations.all { it in 8L..18L })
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
