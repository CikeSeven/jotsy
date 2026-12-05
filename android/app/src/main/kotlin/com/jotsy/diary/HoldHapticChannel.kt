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
 * 长按确认按钮时的持续渐强触觉反馈通道（`com.jotsy.diary/hold_haptics`，Dart 侧为
 * `HoldHapticService`）。
 *
 * 体验设计：
 * - 起点从 0% 开始时留出 45ms 静默缓冲，避免手指偶发轻碰或误触立刻响起突兀震动；
 * - 支持振幅控制的马达（现代线性马达，API 26+）使用连续分段波形，在剩余长按时间内沿
 *   缓入曲线（`p^1.55`）从轻柔底震（28/255）平滑攀升至紧绷高位（210/255），既与外圈
 *   进度环同步传递蓄力感，又在临近结束前给予明确提醒；
 * - 无振幅控制的老旧 / 转子马达退化为频率渐密、脉宽渐增的短促脉冲序列，避免 700ms 持续
 *   满载蜂鸣带来的廉价报警感；
 * - 结尾预留约 20ms 极短收口空隙，满额一刻由 `completeHold` 触发干脆的确认落点震动
 *   （API 29+ `EFFECT_HEAVY_CLICK`），形成清晰的“蓄力 → 释放落定”边界；
 * - 提前松手、取消或 Activity 进入后台时立即 `vibrator.cancel()` 瞬停，绝不拖尾；
 * - 尊重系统触摸反馈开关（`HAPTIC_FEEDBACK_ENABLED`）与 Android 13+ `USAGE_TOUCH` 属性。
 */
class HoldHapticChannel(
  private val context: Context,
  messenger: BinaryMessenger,
  private val vibratorProvider: () -> Vibrator? = { resolveVibrator(context) },
  private val hapticEnabledProvider: () -> Boolean = { isSystemHapticEnabled(context) },
) {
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
    if (durationMs <= MIN_RAMP_DURATION_MS) {
      return true
    }
    try {
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
        if (vibrator.hasAmplitudeControl()) {
          val waveform = buildAmplitudeWaveform(durationMs, startProgress) ?: return true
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
    private const val END_BREATH_MS = 20L
    private const val MIN_RAMP_DURATION_MS = 35L
    private const val STEP_TARGET_MS = 28L
    private const val MAX_STEPS = 36
    private const val MIN_AMPLITUDE = 28
    private const val MAX_AMPLITUDE = 210
    private const val AMPLITUDE_EXPONENT = 1.55
    private const val COMPLETE_ONESHOT_MS = 26L
    private const val COMPLETE_ERM_MS = 36L

    /**
     * 为支持振幅控制的线性马达生成连续渐强波形。
     *
     * 返回 `null` 表示剩余时间过短，直接等待满额确认震动即可。
     */
    fun buildAmplitudeWaveform(durationMs: Long, startProgress: Double): AmplitudeWaveform? {
      val clampedProgress = startProgress.coerceIn(0.0, 1.0)
      val leadIn = if (clampedProgress <= 0.01 && durationMs > LEAD_IN_MIN_DURATION_MS) {
        LEAD_IN_MS
      } else {
        0L
      }
      val activeMs = durationMs - leadIn - END_BREATH_MS
      if (activeMs < 16L) {
        return null
      }
      val stepCount = (activeMs / STEP_TARGET_MS).toInt().coerceIn(1, MAX_STEPS)
      val baseStepMs = activeMs / stepCount
      val remainderMs = activeMs % stepCount

      val size = stepCount + if (leadIn > 0L) 1 else 0
      val timings = LongArray(size)
      val amplitudes = IntArray(size)
      var offset = 0
      if (leadIn > 0L) {
        timings[0] = leadIn
        amplitudes[0] = 0
        offset = 1
      }
      for (i in 0 until stepCount) {
        timings[offset + i] = baseStepMs + if (i < remainderMs) 1L else 0L
        val frac = if (stepCount == 1) 1.0 else i.toDouble() / (stepCount - 1)
        val p = clampedProgress + (1.0 - clampedProgress) * frac
        val amp = (MIN_AMPLITUDE + (MAX_AMPLITUDE - MIN_AMPLITUDE) * p.pow(AMPLITUDE_EXPONENT))
          .roundToInt()
          .coerceIn(1, 255)
        amplitudes[offset + i] = amp
      }
      return AmplitudeWaveform(timings = timings, amplitudes = amplitudes)
    }

    /**
     * 为不支持振幅控制的马达（或 API < 26）生成“间隔渐密、脉宽渐增”的节奏脉冲序列。
     *
     * 格式遵循 Android `vibrate(pattern, -1)` 约定：`[off, on, off, on, ...]`。
     */
    fun buildPulsePattern(durationMs: Long, startProgress: Double): LongArray? {
      val clampedProgress = startProgress.coerceIn(0.0, 1.0)
      val leadIn = if (clampedProgress <= 0.01 && durationMs > LEAD_IN_MIN_DURATION_MS) {
        LEAD_IN_MS
      } else {
        0L
      }
      val activeBudget = durationMs - leadIn - END_BREATH_MS
      if (activeBudget < 16L) {
        return null
      }
      val entries = ArrayList<Long>(24)
      entries.add(leadIn)
      var elapsed = 0L
      while (elapsed < activeBudget) {
        val frac = (elapsed.toDouble() / activeBudget.toDouble()).coerceIn(0.0, 1.0)
        val p = clampedProgress + (1.0 - clampedProgress) * frac
        val rawOn = (10.0 + 22.0 * p.pow(1.3)).roundToLong()
        val remaining = activeBudget - elapsed
        val onMs = minOf(rawOn, remaining)
        if (onMs < 8L) {
          break
        }
        entries.add(onMs)
        elapsed += onMs

        val offMs = max(18L, (74.0 - 56.0 * p.pow(0.9)).roundToLong())
        if (elapsed + offMs + 10L <= activeBudget) {
          entries.add(offMs)
          elapsed += offMs
        } else {
          break
        }
      }
      if (entries.size < 2) {
        return null
      }
      return entries.toLongArray()
    }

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
