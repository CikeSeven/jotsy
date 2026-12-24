package com.jotsy.diary

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream

/**
 * Android 原生日记音频播放通道（`com.jotsy.diary/diary_audio_player`）。
 *
 * 为什么不经 `audioplayers_android` 播放日记录音：
 * `audioplayers_android` 5.3.0 的 `MediaPlayerWrapper.start()` 在 API 23+ 上不调用
 * `MediaPlayer.start()`，而是通过 `setPlaybackParams(speed=1.0f)` 依赖隐式起播副作用。
 * 在华为 / 荣耀 EMUI 8–9（Android 8/9）等厂商实现上，声音虽能播出来，但原生状态机仍停留在
 * `PREPARED`（state 8），导致点击暂停立即报 `error (-38, 0)`（#632，上游 #1714 / #2023）。
 *
 * 本通道直接驱动 Android `MediaPlayer`：
 * - 起播与恢复显式调用 `MediaPlayer.start()`，绝不触碰 `PlaybackParams`；
 * - 经 `FileDescriptor` 打开本地文件，天然支持含 `#`、`%`、空格与中文的路径，且完整保留
 *   Android `MediaPlayer` 对 M4A / MP3 / WAV / AMR / 裸 AAC（含变码率）的精确时长与拖动；
 * - 统一管理音频焦点（请求拒绝不卡死、临时失焦自动恢复、永久失焦同步通知暂停）与错误清理。
 */
internal interface NativeAudioEngine {
  fun setListeners(
    onPrepared: () -> Unit,
    onCompletion: () -> Unit,
    onSeekComplete: () -> Unit,
    onError: (what: Int, extra: Int) -> Boolean,
  )

  fun setDataSource(file: File)
  fun prepareAsync()
  fun start()
  fun pause()
  fun seekTo(positionMs: Int)
  val durationMs: Int
  val currentPositionMs: Int
  fun release()
}

internal interface AudioFocusGate {
  fun requestFocus(onChange: (Int) -> Unit): Boolean
  fun abandonFocus()
}

internal class AndroidMediaPlayerEngine : NativeAudioEngine {
  private val mediaPlayer = MediaPlayer().apply {
    setAudioAttributes(
      AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
        .build(),
    )
  }

  override fun setListeners(
    onPrepared: () -> Unit,
    onCompletion: () -> Unit,
    onSeekComplete: () -> Unit,
    onError: (what: Int, extra: Int) -> Boolean,
  ) {
    mediaPlayer.setOnPreparedListener { onPrepared() }
    mediaPlayer.setOnCompletionListener { onCompletion() }
    mediaPlayer.setOnSeekCompleteListener { onSeekComplete() }
    mediaPlayer.setOnErrorListener { _, what, extra -> onError(what, extra) }
  }

  override fun setDataSource(file: File) {
    FileInputStream(file).use { stream ->
      mediaPlayer.setDataSource(stream.fd)
    }
  }

  override fun prepareAsync() {
    mediaPlayer.prepareAsync()
  }

  override fun start() {
    mediaPlayer.start()
  }

  override fun pause() {
    mediaPlayer.pause()
  }

  override fun seekTo(positionMs: Int) {
    mediaPlayer.seekTo(positionMs)
  }

  override val durationMs: Int
    get() = mediaPlayer.duration

  override val currentPositionMs: Int
    get() = mediaPlayer.currentPosition

  override fun release() {
    mediaPlayer.setOnPreparedListener(null)
    mediaPlayer.setOnCompletionListener(null)
    mediaPlayer.setOnSeekCompleteListener(null)
    mediaPlayer.setOnErrorListener(null)
    try {
      mediaPlayer.reset()
    } catch (_: Exception) {
    }
    try {
      mediaPlayer.release()
    } catch (_: Exception) {
    }
  }
}

private class SystemAudioFocusGate(
  context: Context,
  private val mainHandler: Handler,
) : AudioFocusGate {
  private val audioManager =
    context.applicationContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager
  private var focusRequest: AudioFocusRequest? = null
  private var legacyListener: AudioManager.OnAudioFocusChangeListener? = null

  override fun requestFocus(onChange: (Int) -> Unit): Boolean {
    abandonFocus()
    val listener = AudioManager.OnAudioFocusChangeListener { change ->
      if (Looper.myLooper() == mainHandler.looper) {
        onChange(change)
      } else {
        mainHandler.post { onChange(change) }
      }
    }
    return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      val attributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
        .build()
      val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
        .setAudioAttributes(attributes)
        .setOnAudioFocusChangeListener(listener, mainHandler)
        .build()
      focusRequest = request
      val granted = audioManager.requestAudioFocus(request) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
      if (!granted) {
        focusRequest = null
      }
      granted
    } else {
      legacyListener = listener
      @Suppress("DEPRECATION")
      val granted = audioManager.requestAudioFocus(
        listener,
        AudioManager.STREAM_MUSIC,
        AudioManager.AUDIOFOCUS_GAIN,
      ) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
      if (!granted) {
        legacyListener = null
      }
      granted
    }
  }

  override fun abandonFocus() {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      focusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
      focusRequest = null
    } else {
      legacyListener?.let {
        @Suppress("DEPRECATION")
        audioManager.abandonAudioFocus(it)
      }
      legacyListener = null
    }
  }
}

class DiaryAudioPlayerChannel internal constructor(
  context: Context,
  messenger: BinaryMessenger,
  private val engineFactory: () -> NativeAudioEngine = { AndroidMediaPlayerEngine() },
  private val mainHandler: Handler = Handler(Looper.getMainLooper()),
  private val focusGateFactory: () -> AudioFocusGate = {
    SystemAudioFocusGate(context.applicationContext, mainHandler)
  },
) {
  companion object {
    const val METHOD_CHANNEL = "com.jotsy.diary/diary_audio_player"
    const val EVENT_CHANNEL = "com.jotsy.diary/diary_audio_player/events"
    private const val POSITION_POLL_INTERVAL_MS = 100L
  }

  private val methodChannel = MethodChannel(messenger, METHOD_CHANNEL)
  private val eventChannel = EventChannel(messenger, EVENT_CHANNEL)
  private val sessions = LinkedHashMap<String, PlayerSession>()
  private var eventSink: EventChannel.EventSink? = null
  private var disposed = false

  init {
    methodChannel.setMethodCallHandler(::handleMethodCall)
    eventChannel.setStreamHandler(object : EventChannel.StreamHandler {
      override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
      }

      override fun onCancel(arguments: Any?) {
        eventSink = null
      }
    })
  }

  private fun handleMethodCall(call: MethodCall, result: MethodChannel.Result) {
    if (disposed) {
      result.success(null)
      return
    }
    val playerId = call.argument<String>("playerId")
    if (playerId.isNullOrEmpty()) {
      result.error("INVALID_ARGS", "playerId is required", null)
      return
    }
    when (call.method) {
      "play" -> {
        val path = call.argument<String>("path")
        if (path.isNullOrEmpty()) {
          result.error("INVALID_ARGS", "path is required", null)
          return
        }
        val session = sessions.getOrPut(playerId) { createSession(playerId) }
        session.play(path, result)
      }
      "pause" -> {
        val session = sessions[playerId]
        if (session == null) {
          result.success(null)
        } else {
          session.pause(result)
        }
      }
      "resume" -> {
        val session = sessions[playerId]
        if (session == null) {
          result.error("NOT_READY", "Player $playerId is not initialized", null)
        } else {
          session.resume(result)
        }
      }
      "seek" -> {
        val positionMs = call.argument<Int>("positionMs")
        if (positionMs == null) {
          result.error("INVALID_ARGS", "positionMs is required", null)
          return
        }
        val session = sessions[playerId]
        if (session == null) {
          result.success(null)
        } else {
          session.seek(positionMs, result)
        }
      }
      "dispose" -> {
        sessions.remove(playerId)?.dispose()
        result.success(null)
      }
      else -> result.notImplemented()
    }
  }

  private fun createSession(playerId: String): PlayerSession {
    return PlayerSession(
      playerId = playerId,
      engineFactory = engineFactory,
      focusGate = focusGateFactory(),
      handler = mainHandler,
      emit = ::emitEvent,
    )
  }

  private fun emitEvent(payload: Map<String, Any>) {
    if (disposed) return
    val send = {
      if (!disposed) {
        eventSink?.success(payload)
      }
    }
    if (Looper.myLooper() == mainHandler.looper) {
      send()
    } else {
      mainHandler.post(send)
    }
  }

  fun dispose() {
    if (disposed) return
    disposed = true
    methodChannel.setMethodCallHandler(null)
    eventChannel.setStreamHandler(null)
    eventSink = null
    val activeSessions = sessions.values.toList()
    sessions.clear()
    activeSessions.forEach { it.dispose() }
  }

  private enum class Phase {
    IDLE,
    PREPARING,
    PREPARED,
    STARTED,
    PAUSED,
    COMPLETED,
  }

  private class PlayerSession(
    private val playerId: String,
    private val engineFactory: () -> NativeAudioEngine,
    private val focusGate: AudioFocusGate,
    private val handler: Handler,
    private val emit: (Map<String, Any>) -> Unit,
  ) {
    private var engine: NativeAudioEngine? = null
    private var phase: Phase = Phase.IDLE
    private var wantPlaying = false
    private var pausedByTransientFocusLoss = false
    private var disposed = false
    private var pendingPlayResult: MethodChannel.Result? = null
    private var knownDurationMs = 0

    private val positionTicker = object : Runnable {
      override fun run() {
        val current = engine ?: return
        if (disposed || phase != Phase.STARTED) return
        val pos = runCatching { current.currentPositionMs }.getOrNull()
        if (pos != null && pos >= 0) {
          emitPosition(pos)
        }
        if (!disposed && phase == Phase.STARTED) {
          handler.postDelayed(this, POSITION_POLL_INTERVAL_MS)
        }
      }
    }

    fun play(path: String, result: MethodChannel.Result) {
      val file = File(path)
      if (!file.isFile || !file.canRead() || file.length() <= 0L) {
        result.error("FILE_NOT_FOUND", "Audio file is missing or empty: $path", null)
        return
      }
      // 替换前先收口上一轮尚未完成的 prepareAsync 结果并释放旧实例。
      finishPendingPlayWithSuccess()
      releaseEngine()

      val created = engineFactory()
      engine = created
      phase = Phase.PREPARING
      wantPlaying = true
      pausedByTransientFocusLoss = false
      pendingPlayResult = result
      knownDurationMs = 0

      created.setListeners(
        onPrepared = { onPrepared(created) },
        onCompletion = { onCompletion(created) },
        onSeekComplete = { onSeekComplete(created) },
        onError = { what, extra -> onError(created, what, extra) },
      )

      try {
        created.setDataSource(file)
        created.prepareAsync()
      } catch (error: Exception) {
        wantPlaying = false
        releaseEngine()
        finishPendingPlayWithError(
          "PREPARE_FAILED",
          error.message ?: "Failed to prepare audio file",
        )
      }
    }

    fun pause(result: MethodChannel.Result) {
      wantPlaying = false
      pausedByTransientFocusLoss = false
      stopPositionPolling()
      when (phase) {
        Phase.PREPARING -> {
          // 起播准备尚未完成即收到暂停：直接中止准备并收口起播 Future，避免
          // 后续 onPrepared 在已取消状态下启动或泄漏未回复的 Result。
          releaseEngine()
          finishPendingPlayWithSuccess()
          result.success(null)
        }
        Phase.STARTED -> {
          val current = engine
          if (current == null) {
            phase = Phase.IDLE
            focusGate.abandonFocus()
            result.success(null)
            return
          }
          try {
            current.pause()
            phase = Phase.PAUSED
            focusGate.abandonFocus()
            val pos = runCatching { current.currentPositionMs }.getOrNull()
            if (pos != null && pos >= 0) {
              emitPosition(pos)
            }
            emitState("paused")
            result.success(null)
          } catch (error: Exception) {
            releaseEngine()
            result.error("PAUSE_FAILED", error.message ?: "Failed to pause playback", null)
          }
        }
        Phase.PREPARED, Phase.PAUSED, Phase.COMPLETED, Phase.IDLE -> {
          focusGate.abandonFocus()
          result.success(null)
        }
      }
    }

    fun resume(result: MethodChannel.Result) {
      when (phase) {
        Phase.STARTED -> {
          result.success(null)
        }
        Phase.PREPARED, Phase.PAUSED, Phase.COMPLETED -> {
          val current = engine
          if (current == null) {
            phase = Phase.IDLE
            result.error("NOT_READY", "Player has no active source", null)
            return
          }
          wantPlaying = true
          pausedByTransientFocusLoss = false
          if (!focusGate.requestFocus(::onAudioFocusChange)) {
            wantPlaying = false
            result.error("AUDIO_FOCUS_DENIED", "Audio focus request was denied", null)
            return
          }
          try {
            current.start()
            phase = Phase.STARTED
            emitState("playing")
            startPositionPolling()
            result.success(null)
          } catch (error: Exception) {
            wantPlaying = false
            releaseEngine()
            result.error("RESUME_FAILED", error.message ?: "Failed to resume playback", null)
          }
        }
        Phase.IDLE, Phase.PREPARING -> {
          result.error("NOT_READY", "Player is not ready to resume (phase=$phase)", null)
        }
      }
    }

    fun seek(positionMs: Int, result: MethodChannel.Result) {
      val current = engine
      if (current == null || phase == Phase.IDLE || phase == Phase.PREPARING) {
        result.success(null)
        return
      }
      val clamped = if (knownDurationMs > 0) {
        positionMs.coerceIn(0, knownDurationMs)
      } else {
        positionMs.coerceAtLeast(0)
      }
      try {
        current.seekTo(clamped)
        result.success(null)
      } catch (error: Exception) {
        wantPlaying = false
        releaseEngine()
        result.error("SEEK_FAILED", error.message ?: "Failed to seek playback", null)
      }
    }

    fun dispose() {
      if (disposed) return
      disposed = true
      wantPlaying = false
      pausedByTransientFocusLoss = false
      finishPendingPlayWithSuccess()
      releaseEngine()
    }

    private fun onPrepared(current: NativeAudioEngine) {
      if (disposed || engine !== current || phase != Phase.PREPARING) return
      phase = Phase.PREPARED
      val duration = runCatching { current.durationMs }.getOrDefault(-1)
      if (duration > 0) {
        knownDurationMs = duration
        emitDuration(duration)
      }
      emitPosition(0)
      if (!wantPlaying) {
        finishPendingPlayWithSuccess()
        return
      }
      if (!focusGate.requestFocus(::onAudioFocusChange)) {
        wantPlaying = false
        finishPendingPlayWithError("AUDIO_FOCUS_DENIED", "Audio focus request was denied")
        return
      }
      try {
        current.start()
        phase = Phase.STARTED
        emitState("playing")
        startPositionPolling()
        finishPendingPlayWithSuccess()
      } catch (error: Exception) {
        wantPlaying = false
        releaseEngine()
        finishPendingPlayWithError(
          "START_FAILED",
          error.message ?: "Failed to start playback",
        )
      }
    }

    private fun onSeekComplete(current: NativeAudioEngine) {
      if (disposed || engine !== current) return
      if (phase == Phase.IDLE || phase == Phase.PREPARING) return
      val pos = runCatching { current.currentPositionMs }.getOrNull()
      if (pos != null && pos >= 0) {
        emitPosition(pos)
      }
    }

    private fun onCompletion(current: NativeAudioEngine) {
      if (disposed || engine !== current) return
      wantPlaying = false
      pausedByTransientFocusLoss = false
      // 播完后释放原生句柄，避免长日记中多条已播完录音长期占用 MediaPlayer 资源。
      releaseEngine()
      emitState("completed")
    }

    private fun onError(current: NativeAudioEngine, what: Int, extra: Int): Boolean {
      if (disposed || engine !== current) return true
      val message = "MediaPlayer error (what=$what, extra=$extra)"
      val hadPendingPlay = pendingPlayResult != null
      wantPlaying = false
      pausedByTransientFocusLoss = false
      releaseEngine()
      if (hadPendingPlay) {
        finishPendingPlayWithError("MEDIA_PLAYER_ERROR", message)
      } else {
        emitError("MEDIA_PLAYER_ERROR", message)
      }
      // 返回 true 表明错误已处理，阻止 MediaPlayer 紧接着误发 OnCompletion。
      return true
    }

    private fun onAudioFocusChange(focusChange: Int) {
      if (disposed) return
      val current = engine ?: return
      when (focusChange) {
        AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
          if (phase == Phase.STARTED) {
            stopPositionPolling()
            runCatching { current.pause() }
            phase = Phase.PAUSED
            pausedByTransientFocusLoss = true
            emitState("paused")
          }
        }
        AudioManager.AUDIOFOCUS_GAIN -> {
          if (pausedByTransientFocusLoss && wantPlaying && phase == Phase.PAUSED) {
            pausedByTransientFocusLoss = false
            try {
              current.start()
              phase = Phase.STARTED
              emitState("playing")
              startPositionPolling()
            } catch (error: Exception) {
              wantPlaying = false
              releaseEngine()
              emitError(
                "RESUME_FAILED",
                error.message ?: "Failed to resume after focus gain",
              )
            }
          }
        }
        AudioManager.AUDIOFOCUS_LOSS -> {
          wantPlaying = false
          pausedByTransientFocusLoss = false
          stopPositionPolling()
          if (phase == Phase.STARTED) {
            runCatching { current.pause() }
            phase = Phase.PAUSED
            emitState("paused")
          }
          focusGate.abandonFocus()
        }
      }
    }

    private fun startPositionPolling() {
      stopPositionPolling()
      handler.postDelayed(positionTicker, POSITION_POLL_INTERVAL_MS)
    }

    private fun stopPositionPolling() {
      handler.removeCallbacks(positionTicker)
    }

    private fun releaseEngine() {
      stopPositionPolling()
      focusGate.abandonFocus()
      val current = engine
      engine = null
      phase = Phase.IDLE
      knownDurationMs = 0
      current?.release()
    }

    private fun finishPendingPlayWithSuccess() {
      val pending = pendingPlayResult ?: return
      pendingPlayResult = null
      pending.success(null)
    }

    private fun finishPendingPlayWithError(code: String, message: String) {
      val pending = pendingPlayResult ?: return
      pendingPlayResult = null
      pending.error(code, message, null)
    }

    private fun emitState(state: String) {
      emit(
        mapOf(
          "playerId" to playerId,
          "type" to "state",
          "state" to state,
        ),
      )
    }

    private fun emitPosition(positionMs: Int) {
      emit(
        mapOf(
          "playerId" to playerId,
          "type" to "position",
          "positionMs" to positionMs,
        ),
      )
    }

    private fun emitDuration(durationMs: Int) {
      emit(
        mapOf(
          "playerId" to playerId,
          "type" to "duration",
          "durationMs" to durationMs,
        ),
      )
    }

    private fun emitError(code: String, message: String) {
      emit(
        mapOf(
          "playerId" to playerId,
          "type" to "error",
          "code" to code,
          "message" to message,
        ),
      )
    }
  }
}
