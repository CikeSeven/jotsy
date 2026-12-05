package com.jotsy.diary

import android.content.Context
import android.media.AudioAttributes
import android.os.Build
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import kotlin.math.max
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.roundToLong

/**
 * 长按确认按钮时的“连续递进小震动”触觉通道（`com.jotsy.diary/hold_haptics`，Dart 侧为
 * `HoldHapticService`）。
 *
 * 体验设计（避免长按期间整段发闷的长震，改为干脆的颗粒感微震序列）：
 * - 从 0% 起按时预留 45ms 静默缓冲，轻碰误触不打扰；
 * - Android 11+ 支持 `PRIMITIVE_TICK` 的线性马达优先用 `VibrationEffect.Composition`
 *   编排一串由轻到清晰（scale `0.24 → 0.84`）、间隔由疏到密（`62ms → 30ms`）的原生
 *   微震颗粒，每颗之间都有干净的停顿，呈精密棘轮蓄力手感；
 * - API 26–29 或未声明 `PRIMITIVE_TICK` 但支持振幅控制的马达，退回 `10–14ms` 短脉宽 +
 *   零振幅停顿间隙的分段波形（振幅 `55 → 185`），保持同样的颗粒感节奏；
 * - 无振幅控制的老旧 / 转子马达使用短促脉宽（`10–16ms`）+ 渐密间隙的脉冲序列；
 * - 结尾预留约 40ms 收口空隙，满额一刻由 `completeHold` 触发干脆的确认落点震动
 *   （API 29+ `EFFECT_HEAVY_CLICK`），形成清晰的“连续微震蓄力 → 干脆落定”边界；
 * - 提前松手、取消或 Activity 进入后台时立即 `vibrator.cancel()` 瞬停，绝不拖尾；
 * - 尊重系统触摸反馈开关（`HAPTIC_FEEDBACK_ENABLED`）与 Android 13+ `USAGE_TOUCH` 属性。
 */
class HoldHapticChannel(
  private val context: Context,
  messenger: BinaryMessenger,
  private val vibratorProvider: () -> Vibrator? = { resolveVibrator(context) },
  private val hapticEnabledProvider: () -> Boolean = { isSystemHapticEnabled(context) },
) {
  data class TickStep(
    val delayMs: Int,
    val scale: Float,
  )

  data class AmplitudeWaveform(
    val timings: LongArray,
    val amplitudes: IntArray,
  ) {
    override fun equals(other: Any?): Boolean {
      if (this === other) return true
      if (other !is AmplitudeWaveform) return false
      return timings.contentEquals(other.timings) && amplitudes.contentEquals(other.amplitudes)
    }

    override fun hashCode(): Int = 31 * timings.contentHashCode() + amplitudes.contentHashCode()
  }

  private val channel = MethodChannel(messenger, CHANNEL_NAME)

  init {
    channel.setMethodCallHandler { call, result ->
      when (call.method) {
        "startHold" -> {
          val durationMs = (call.argument<Number>("durationMs")?.toLong() ?: 0L)
            .coerceIn(0L, MAX_DURATION_MS)
          val startProgress = (call.argument<Number>("startProgress")?.toDouble() ?: 0.0)
            .coerceIn(0.0, 1.0)
          result.success(startHold(durationMs = durationMs, startProgress = startProgress))
        }
        "cancelHold" -> {
          cancel()
          result.success(null)
        }
        "completeHold" -> {
          result.success(completeHold())
        }
        else -> result.notImplemented()
      }
    }
  }

  fun startHold(durationMs: Long, startProgress: Double): Boolean {
    val vibrator = vibratorProvider() ?: return true
    if (!vibrator.hasVibrator() || !hapticEnabledProvider()) {
      return true
    }
    if (durationMs <= MIN_SEQUENCE_DURATION_MS) {
      return true
    }
    try {
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
        vibrator.areAllPrimitivesSupported(VibrationEffect.Composition.PRIMITIVE_TICK)
      ) {
        val tickDurationMs = resolveTickDurationMs(vibrator)
        val steps = buildTickCompositionSteps(durationMs, startProgress, tickDurationMs)
          ?: return true
        val composition = VibrationEffect.startComposition()
        for (step in steps) {
          composition.addPrimitive(
            VibrationEffect.Composition.PRIMITIVE_TICK,
            step.scale,
            step.delayMs,
          )
        }
        vibrateEffect(vibrator, composition.compose())
        return true
      }
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
        if (vibrator.hasAmplitudeControl()) {
          val waveform = buildAmplitudePulseWaveform(durationMs, startProgress) ?: return true
          vibrateEffect(
            vibrator,
            VibrationEffect.createWaveform(waveform.timings, waveform.amplitudes, -1),
          )
        } else {
          val pattern = buildPulsePattern(durationMs, startProgress) ?: return true
          vibrateEffect(vibrator, VibrationEffect.createWaveform(pattern, -1))
        }
      } else {
        val pattern = buildPulsePattern(durationMs, startProgress) ?: return true
        @Suppress("DEPRECATION")
        vibrator.vibrate(pattern, -1, legacyAudioAttributes())
      }
      return true
    } catch (_: SecurityException) {
      return false
    } catch (_: IllegalArgumentException) {
      return false
    }
  }

  fun completeHold(): Boolean {
    val vibrator = vibratorProvider() ?: return true
    if (!vibrator.hasVibrator() || !hapticEnabledProvider()) {
      return true
    }
    try {
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
        vibrateEffect(
          vibrator,
          VibrationEffect.createPredefined(VibrationEffect.EFFECT_HEAVY_CLICK),
        )
      } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
        val effect = if (vibrator.hasAmplitudeControl()) {
          VibrationEffect.createOneShot(COMPLETE_ONESHOT_MS, 255)
        } else {
          VibrationEffect.createOneShot(COMPLETE_ERM_MS, VibrationEffect.DEFAULT_AMPLITUDE)
        }
        vibrateEffect(vibrator, effect)
      } else {
        @Suppress("DEPRECATION")
        vibrator.vibrate(COMPLETE_ERM_MS, legacyAudioAttributes())
      }
      return true
    } catch (_: SecurityException) {
      return false
    } catch (_: IllegalArgumentException) {
      return false
    }
  }

  fun cancel() {
    try {
      vibratorProvider()?.cancel()
    } catch (_: SecurityException) {
      // 缺少权限或系统受限时静默忽略。
    }
  }

  fun dispose() {
    cancel()
    channel.setMethodCallHandler(null)
  }

  private fun resolveTickDurationMs(vibrator: Vibrator): Long {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
      val durations = vibrator.getPrimitiveDurations(VibrationEffect.Composition.PRIMITIVE_TICK)
      val reported = durations.firstOrNull() ?: 0
      if (reported > 0) {
        return reported.toLong().coerceIn(8L, 25L)
      }
    }
    return DEFAULT_TICK_DURATION_MS
  }

  private fun vibrateEffect(vibrator: Vibrator, effect: VibrationEffect) {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
      val attrs = VibrationAttributes.createForUsage(VibrationAttributes.USAGE_TOUCH)
      vibrator.vibrate(effect, attrs)
    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      @Suppress("DEPRECATION")
      vibrator.vibrate(effect, legacyAudioAttributes())
    }
  }

  private fun legacyAudioAttributes(): AudioAttributes =
    AudioAttributes.Builder()
      .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
      .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
      .build()

  companion object {
    const val CHANNEL_NAME = "com.jotsy.diary/hold_haptics"

    private const val MAX_DURATION_MS = 10_000L
    private const val LEAD_IN_MS = 45L
    private const val LEAD_IN_MIN_DURATION_MS = 120L
    private const val END_BREATH_MS = 40L
    private const val MIN_SEQUENCE_DURATION_MS = 55L
    private const val DEFAULT_TICK_DURATION_MS = 12L

    private const val MIN_TICK_SCALE = 0.24
    private const val MAX_TICK_SCALE = 0.84
    private const val TICK_SCALE_EXPONENT = 1.35

    private const val MIN_PULSE_AMPLITUDE = 55
    private const val MAX_PULSE_AMPLITUDE = 185
    private const val PULSE_AMPLITUDE_EXPONENT = 1.35

    private const val START_GAP_MS = 62.0
    private const val END_GAP_MS = 30.0
    private const val GAP_EXPONENT = 1.1

    private const val COMPLETE_ONESHOT_MS = 26L
    private const val COMPLETE_ERM_MS = 34L

    /**
     * 为支持 `PRIMITIVE_TICK` 的线性马达生成一串“间隔渐密、力度渐强”的微震颗粒步骤。
     *
     * 返回 `null` 表示剩余时间过短，直接等待满额落定震动即可。
     */
    fun buildTickCompositionSteps(
      durationMs: Long,
      startProgress: Double,
      tickDurationMs: Long = DEFAULT_TICK_DURATION_MS,
    ): List<TickStep>? {
      val clampedProgress = startProgress.coerceIn(0.0, 1.0)
      val leadIn = resolveLeadIn(durationMs, clampedProgress)
      val activeBudget = durationMs - leadIn - END_BREATH_MS
      val safeTickMs = tickDurationMs.coerceIn(8L, 25L)
      if (activeBudget < safeTickMs) {
        return null
      }

      val steps = ArrayList<TickStep>(16)
      var elapsed = 0L
      var nextDelayMs = leadIn
      while (elapsed + safeTickMs <= activeBudget) {
        val frac = (elapsed.toDouble() / activeBudget.toDouble()).coerceIn(0.0, 1.0)
        val p = clampedProgress + (1.0 - clampedProgress) * frac
        val scale = (MIN_TICK_SCALE + (MAX_TICK_SCALE - MIN_TICK_SCALE) * p.pow(TICK_SCALE_EXPONENT))
          .toFloat()
          .coerceIn(0.05f, 1.0f)
        steps.add(TickStep(delayMs = nextDelayMs.toInt(), scale = scale))
        elapsed += safeTickMs

        val gapMs = gapForProgress(p)
        if (elapsed + gapMs + safeTickMs <= activeBudget) {
          nextDelayMs = gapMs
          elapsed += gapMs
        } else {
          break
        }
      }
      return steps.takeIf { it.isNotEmpty() }
    }

    /**
     * 为支持振幅控制但未使用 `PRIMITIVE_TICK` 的马达生成离散微震脉冲波形：
     * 每次 `10–14ms` 短促微震（振幅 `55 → 185`）+ `62 → 30ms` 零振幅停顿，绝不粘连成长震。
     */
    fun buildAmplitudePulseWaveform(durationMs: Long, startProgress: Double): AmplitudeWaveform? {
      val clampedProgress = startProgress.coerceIn(0.0, 1.0)
      val leadIn = resolveLeadIn(durationMs, clampedProgress)
      val activeBudget = durationMs - leadIn - END_BREATH_MS
      if (activeBudget < 10L) {
        return null
      }

      val timings = ArrayList<Long>(28)
      val amplitudes = ArrayList<Int>(28)
      if (leadIn > 0L) {
        timings.add(leadIn)
        amplitudes.add(0)
      }

      var elapsed = 0L
      while (elapsed < activeBudget) {
        val frac = (elapsed.toDouble() / activeBudget.toDouble()).coerceIn(0.0, 1.0)
        val p = clampedProgress + (1.0 - clampedProgress) * frac
        val onMs = minOf((10.0 + 4.0 * p).roundToLong(), activeBudget - elapsed)
        if (onMs < 8L) {
          break
        }
        val amp = (
          MIN_PULSE_AMPLITUDE +
            (MAX_PULSE_AMPLITUDE - MIN_PULSE_AMPLITUDE) * p.pow(PULSE_AMPLITUDE_EXPONENT)
          )
          .roundToInt()
          .coerceIn(1, 255)
        timings.add(onMs)
        amplitudes.add(amp)
        elapsed += onMs

        val gapMs = gapForProgress(p)
        if (elapsed + gapMs + 10L <= activeBudget) {
          timings.add(gapMs)
          amplitudes.add(0)
          elapsed += gapMs
        } else {
          break
        }
      }

      if (amplitudes.none { it > 0 }) {
        return null
      }
      return AmplitudeWaveform(
        timings = timings.toLongArray(),
        amplitudes = amplitudes.toIntArray(),
      )
    }

    /**
     * 为不支持振幅控制的马达（或 API < 26）生成“短促脉宽 + 渐密间隔”的小震动脉冲序列。
     *
     * 格式遵循 Android `vibrate(pattern, -1)` 约定：`[off, on, off, on, ...]`。
     */
    fun buildPulsePattern(durationMs: Long, startProgress: Double): LongArray? {
      val clampedProgress = startProgress.coerceIn(0.0, 1.0)
      val leadIn = resolveLeadIn(durationMs, clampedProgress)
      val activeBudget = durationMs - leadIn - END_BREATH_MS
      if (activeBudget < 10L) {
        return null
      }
      val entries = ArrayList<Long>(28)
      entries.add(leadIn)
      var elapsed = 0L
      while (elapsed < activeBudget) {
        val frac = (elapsed.toDouble() / activeBudget.toDouble()).coerceIn(0.0, 1.0)
        val p = clampedProgress + (1.0 - clampedProgress) * frac
        val onMs = minOf((10.0 + 6.0 * p).roundToLong(), activeBudget - elapsed)
        if (onMs < 8L) {
          break
        }
        entries.add(onMs)
        elapsed += onMs

        val gapMs = max(34L, (66.0 - 32.0 * p.pow(GAP_EXPONENT)).roundToLong())
        if (elapsed + gapMs + 10L <= activeBudget) {
          entries.add(gapMs)
          elapsed += gapMs
        } else {
          break
        }
      }
      if (entries.size < 2) {
        return null
      }
      return entries.toLongArray()
    }

    private fun resolveLeadIn(durationMs: Long, clampedProgress: Double): Long =
      if (clampedProgress <= 0.01 && durationMs > LEAD_IN_MIN_DURATION_MS) LEAD_IN_MS else 0L

    private fun gapForProgress(progress: Double): Long =
      max(
        END_GAP_MS.toLong(),
        (START_GAP_MS - (START_GAP_MS - END_GAP_MS) * progress.pow(GAP_EXPONENT)).roundToLong(),
      )

    private fun resolveVibrator(context: Context): Vibrator? {
      return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        context.getSystemService(VibratorManager::class.java)?.defaultVibrator
      } else {
        @Suppress("DEPRECATION")
        context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
      }
    }

    @Suppress("DEPRECATION")
    private fun isSystemHapticEnabled(context: Context): Boolean {
      return try {
        Settings.System.getInt(
          context.contentResolver,
          Settings.System.HAPTIC_FEEDBACK_ENABLED,
          1,
        ) != 0
      } catch (_: Exception) {
        true
      }
    }
  }
}
