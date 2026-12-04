package com.jotsy.diary

import android.app.Activity
import android.app.usage.StorageStatsManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Rect
import android.media.MediaMetadataRetriever
import android.media.ThumbnailUtils
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.os.StatFs
import android.os.storage.StorageManager
import android.util.Size
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.effect.Presentation
import androidx.media3.transformer.AudioEncoderSettings
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.util.concurrent.ExecutorService
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Video helpers for the storage manager (`lib/core/services/storage/media_compressor.dart`).
 *
 * - `probe`: size (rotation applied), duration and bitrate through [MediaMetadataRetriever];
 * - `thumbnail`: one frame scaled to a small JPEG, cached by Dart in the app's cache directory;
 * - `transcode` / `cancel`: re-encodes a stored video as H.264 + AAC in an MP4 with Media3
 *   [Transformer], scaling the short side down (never up) and capping the bitrates. HDR input is
 *   tone-mapped to SDR so the result plays everywhere, including the desktop builds. Output goes
 *   to a temporary sibling that is renamed into place only on success; the source is never
 *   touched — Dart rewrites the diary references and deletes the original itself;
 * - `deviceSpace`: total and available bytes of the internal storage, plus this app's own code,
 *   data and cache bytes. On Android 8+ these come from [StorageStatsManager], the numbers the
 *   system Settings shows (total rounded to the marketed size, app stats as in App info →
 *   Storage); an app may always query its own package without extra permissions. Older systems
 *   fall back to [StatFs] of the data partition and report no app stats.
 *
 * Probing and thumbnails run on one background thread. Transformer must be driven from a thread
 * with a Looper, so transcodes start on the main thread; progress is polled and sent back as
 * `progress` calls.
 */
class DiaryVideoTools(
  private val activity: Activity,
  messenger: BinaryMessenger,
) {
  private val channel = MethodChannel(messenger, "com.jotsy.diary/video_tools")
  // Keep 2 workers aligned with Dart's VideoPosterCache concurrency cap so a slow
  // high-resolution frame decode does not starve metadata probes or visible videos.
  private val executor: ExecutorService = ThreadPoolExecutor(
    2,
    2,
    30L,
    TimeUnit.SECONDS,
    LinkedBlockingQueue(),
  ).apply { allowCoreThreadTimeOut(true) }
  // Serialize last-resort unscaled frame decodes so two workers never hold
  // full-resolution bitmaps in memory at the same time.
  private val unscaledFallbackLock = Any()
  private val mainHandler = Handler(Looper.getMainLooper())
  private val jobs = HashMap<Int, TranscodeJob>()

  init {
    channel.setMethodCallHandler { call, result ->
      when (call.method) {
        "deviceSpace" -> background(result) { deviceSpace() }
        "probe" -> {
          val paths = call.argument<List<String>>("paths") ?: emptyList()
          background(result) { paths.mapNotNull { path -> probe(path)?.let { path to it.toMap() } }.toMap() }
        }
        "thumbnail" -> {
          val source = call.argument<String>("source")
          val target = call.argument<String>("target")
          val maxSide = call.argument<Int>("maxSide") ?: 320
          if (source.isNullOrBlank() || target.isNullOrBlank()) {
            result.error("invalid_arguments", "source and target are required.", null)
          } else {
            background(result) { thumbnail(File(normalizePath(source)), File(normalizePath(target)), maxSide) }
          }
        }
        "transcode" -> transcode(call, result)
        "cancel" -> {
          call.argument<Int>("id")?.let { jobs[it]?.cancel() }
          result.success(null)
        }
        else -> result.notImplemented()
      }
    }
  }

  fun dispose() {
    channel.setMethodCallHandler(null)
    for (job in jobs.values.toList()) job.cancel()
    jobs.clear()
    executor.shutdown()
  }

  private fun background(result: MethodChannel.Result, work: () -> Any?) {
    executor.execute {
      try {
        val value = work()
        activity.runOnUiThread { result.success(value) }
      } catch (error: Exception) {
        activity.runOnUiThread { result.error("video_tools_failed", error.message, null) }
      } catch (error: OutOfMemoryError) {
        activity.runOnUiThread { result.error("video_tools_failed", "Out of memory.", null) }
      }
    }
  }

  private fun deviceSpace(): Map<String, Long>? {
    val space = HashMap<String, Long>()
    try {
      val stat = StatFs(activity.filesDir.path)
      space["total"] = stat.totalBytes
      space["free"] = stat.availableBytes
    } catch (error: IllegalArgumentException) {
      // Fall through to the system stats below, or report nothing.
    }
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      try {
        val stats = activity.getSystemService(StorageStatsManager::class.java)
        val volume = StorageManager.UUID_DEFAULT
        space["total"] = stats.getTotalBytes(volume)
        space["free"] = stats.getFreeBytes(volume)
        val app = stats.queryStatsForPackage(volume, activity.packageName, Process.myUserHandle())
        space["appBytes"] = app.appBytes
        space["dataBytes"] = app.dataBytes
        space["cacheBytes"] = app.cacheBytes
      } catch (error: Exception) {
        // Keep the StatFs numbers; the app stats are optional.
      }
    }
    return if (space.containsKey("total")) space else null
  }

  private data class VideoInfo(val width: Int, val height: Int, val durationMs: Long, val bitrate: Int) {
    val shortSide get() = min(width, height)

    fun toMap() = mapOf(
      "width" to width,
      "height" to height,
      "durationMs" to durationMs,
      "bitrate" to bitrate,
    )
  }

  private fun probe(path: String): VideoInfo? {
    val normalized = normalizePath(path)
    val retriever = MediaMetadataRetriever()
    return try {
      if (!openDataSource(retriever, File(normalized))) return null
      fun read(key: Int) = retriever.extractMetadata(key)?.toLongOrNull() ?: 0L
      val width = read(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH).toInt()
      val height = read(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT).toInt()
      val rotation = read(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION).toInt()
      val rotated = rotation == 90 || rotation == 270
      VideoInfo(
        width = if (rotated) height else width,
        height = if (rotated) width else height,
        durationMs = read(MediaMetadataRetriever.METADATA_KEY_DURATION),
        bitrate = read(MediaMetadataRetriever.METADATA_KEY_BITRATE).toInt(),
      )
    } catch (error: Exception) {
      null
    } finally {
      try {
        retriever.release()
      } catch (error: Exception) {
        // Nothing to release.
      }
    }
  }

  private fun openDataSource(retriever: MediaMetadataRetriever, file: File): Boolean {
    if (!file.isFile || file.length() <= 0L) return false
    try {
      retriever.setDataSource(file.path)
      return true
    } catch (error: Exception) {
      // Stagefright can choke on special characters (e.g. '#', '%') in string paths;
      // fall back to an open FileDescriptor before giving up.
    }
    return try {
      FileInputStream(file).use { retriever.setDataSource(it.fd) }
      true
    } catch (error: Exception) {
      false
    }
  }

  private fun thumbnail(source: File, target: File, maxSide: Int): Boolean {
    if (!source.isFile || source.length() <= 0L) return false
    val safeMaxSide = max(1, maxSide)
    val frame = extractThumbnailBitmap(source, safeMaxSide) ?: return false
    return writeJpegThumbnail(frame, target, safeMaxSide)
  }

  private fun extractThumbnailBitmap(source: File, maxSide: Int): Bitmap? {
    var opened = false
    var durationMs = 0L
    var videoWidth = 0
    var videoHeight = 0
    val retriever = MediaMetadataRetriever()
    try {
      opened = openDataSource(retriever, source)
      if (opened) {
        durationMs = retriever
          .extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
          ?.toLongOrNull()
          ?: 0L
        videoWidth = retriever
          .extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)
          ?.toIntOrNull()
          ?: 0
        videoHeight = retriever
          .extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)
          ?.toIntOrNull()
          ?: 0
        // Prefer 1s to skip black fade-ins on longer clips, but stay inside short clips
        // where seeking past the end can return null on OEM decoders.
        val (primaryUs, secondaryUs) = thumbnailTimestamps(durationMs)
        val sync = MediaMetadataRetriever.OPTION_CLOSEST_SYNC

        // Stage 1: hardware-scaled decode on API 27+ (fast, bounded memory).
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
          tryFrame { retriever.getScaledFrameAtTime(primaryUs, sync, maxSide, maxSide) }?.let { return it }
          tryFrame { retriever.getScaledFrameAtTime(secondaryUs, sync, maxSide, maxSide) }?.let { return it }
          tryFrame { retriever.getScaledFrameAtTime(-1L, sync, maxSide, maxSide) }?.let { return it }
        }

        // Stage 2: bounded embedded cover art if the video container ships one.
        tryFrame { decodeEmbeddedPicture(retriever.embeddedPicture, maxSide) }?.let { return it }
      }
    } finally {
      try {
        retriever.release()
      } catch (error: Exception) {
        // Nothing to release.
      }
    }

    // Stage 3: bounded platform ThumbnailUtils fallback on Android 10+.
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
      tryFrame {
        ThumbnailUtils.createVideoThumbnail(source, Size(maxSide, maxSide), null)
      }?.let { return it }
    }

    // Stage 4: last-resort unscaled decode (for OEM ROMs where getScaledFrameAtTime
    // fails on rotated/HDR streams), bounded by a pixel budget and serialized behind
    // a single lock so two workers never allocate full-res frames simultaneously.
    if (!opened || !allowsUnscaledFallback(videoWidth, videoHeight)) {
      return null
    }
    return synchronized(unscaledFallbackLock) {
      val fallbackRetriever = MediaMetadataRetriever()
      try {
        if (!openDataSource(fallbackRetriever, source)) return@synchronized null
        val (primaryUs, secondaryUs) = thumbnailTimestamps(durationMs)
        val sync = MediaMetadataRetriever.OPTION_CLOSEST_SYNC
        val closest = MediaMetadataRetriever.OPTION_CLOSEST
        val raw = tryFrame { fallbackRetriever.getFrameAtTime(primaryUs, sync) }
          ?: tryFrame { fallbackRetriever.getFrameAtTime(secondaryUs, sync) }
          ?: tryFrame { fallbackRetriever.getFrameAtTime(-1L, sync) }
          ?: tryFrame { fallbackRetriever.getFrameAtTime(0L, closest) }
          ?: return@synchronized null
        // Downscale and recycle the full-resolution frame before releasing the lock.
        scaleToSoftwareBitmap(raw, maxSide)
      } finally {
        try {
          fallbackRetriever.release()
        } catch (error: Exception) {
          // Nothing to release.
        }
      }
    }
  }

  companion object {
    // Cap unscaled fallback at 2560×1440 (~3.7M px) so a worst-case RGBA_F16 frame stays
    // bounded (~28 MiB) and 4K/8K clips rely solely on bounded decode paths (Stages 1–3).
    internal const val MAX_UNSCALED_FALLBACK_PIXELS = 2_560L * 1_440L

    internal fun thumbnailTimestamps(durationMs: Long): Pair<Long, Long> =
      if (durationMs in 1L..1200L) {
        0L to (durationMs * 500L)
      } else {
        1_000_000L to 0L
      }

    internal fun allowsUnscaledFallback(
      width: Int,
      height: Int,
      allowUnknown: Boolean = Build.VERSION.SDK_INT < Build.VERSION_CODES.O_MR1,
    ): Boolean {
      if (width <= 0 || height <= 0) return allowUnknown
      return width.toLong() * height.toLong() <= MAX_UNSCALED_FALLBACK_PIXELS
    }

    internal fun normalizePath(raw: String): String {
      if (raw.startsWith("file://")) {
        val parsed = Uri.parse(raw).path
        if (!parsed.isNullOrBlank()) return parsed
      }
      return raw
    }

    internal fun tryFrame(extract: () -> Bitmap?): Bitmap? {
      val bitmap = try {
        extract()
      } catch (error: Exception) {
        null
      } catch (error: OutOfMemoryError) {
        null
      } ?: return null
      if (bitmap.isRecycled || bitmap.width <= 0 || bitmap.height <= 0) {
        if (!bitmap.isRecycled) bitmap.recycle()
        return null
      }
      return bitmap
    }

    /**
     * Scales [bitmap] down to fit [maxSide] and guarantees a software ARGB_8888 / RGB_565
     * bitmap so [Bitmap.compress] never fails or emits an empty file.
     *
     * For non-HARDWARE configs (including HDR RGBA_F16), draws directly into the downscaled
     * ARGB_8888 target via [Canvas] so we never allocate a full-resolution intermediate copy.
     * Ownership of [bitmap] transfers to this helper; the returned bitmap must be recycled.
     */
    internal fun scaleToSoftwareBitmap(bitmap: Bitmap, maxSide: Int): Bitmap? {
      val safeMaxSide = max(1, maxSide)
      if (bitmap.isRecycled || bitmap.width <= 0 || bitmap.height <= 0) {
        if (!bitmap.isRecycled) bitmap.recycle()
        return null
      }
      val config = bitmap.config
      val isHardware = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
        config == Bitmap.Config.HARDWARE
      val source = if (isHardware) {
        try {
          val copy = bitmap.copy(Bitmap.Config.ARGB_8888, false)
          bitmap.recycle()
          copy ?: return null
        } catch (error: Exception) {
          if (!bitmap.isRecycled) bitmap.recycle()
          return null
        } catch (error: OutOfMemoryError) {
          if (!bitmap.isRecycled) bitmap.recycle()
          return null
        }
      } else {
        bitmap
      }

      val longest = max(source.width, source.height)
      val needsResize = longest > safeMaxSide
      val compatibleConfig = source.config == Bitmap.Config.ARGB_8888 ||
        source.config == Bitmap.Config.RGB_565
      if (!needsResize && compatibleConfig) {
        return source
      }

      val targetW = if (needsResize) {
        max(1, (source.width.toDouble() * safeMaxSide / longest).roundToInt())
      } else {
        source.width
      }
      val targetH = if (needsResize) {
        max(1, (source.height.toDouble() * safeMaxSide / longest).roundToInt())
      } else {
        source.height
      }
      var out: Bitmap? = null
      return try {
        out = Bitmap.createBitmap(targetW, targetH, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val paint = Paint(Paint.FILTER_BITMAP_FLAG or Paint.DITHER_FLAG)
        canvas.drawBitmap(source, null, Rect(0, 0, targetW, targetH), paint)
        out
      } catch (error: Exception) {
        out?.let { if (!it.isRecycled) it.recycle() }
        null
      } catch (error: OutOfMemoryError) {
        out?.let { if (!it.isRecycled) it.recycle() }
        null
      } finally {
        if (!source.isRecycled) source.recycle()
      }
    }

    /**
     * Downscales [frame] to fit [maxSide], encodes it as JPEG into a temporary sibling,
     * verifies the output is non-empty, and atomically moves it to [target].
     * Always recycles [frame] (and any intermediate bitmaps) before returning.
     */
    internal fun writeJpegThumbnail(frame: Bitmap, target: File, maxSide: Int): Boolean {
      val safeMaxSide = max(1, maxSide)
      val scaled = scaleToSoftwareBitmap(frame, safeMaxSide) ?: return false

      target.parentFile?.mkdirs()
      val staging = File(target.parentFile, "${target.name}.tmp-${System.nanoTime()}")
      return try {
        val compressed = FileOutputStream(staging).use { out ->
          scaled.compress(Bitmap.CompressFormat.JPEG, 80, out)
        }
        if (!compressed || !staging.isFile || staging.length() <= 0L) {
          false
        } else {
          if (target.exists()) target.delete()
          staging.renameTo(target)
        }
      } catch (error: Exception) {
        false
      } finally {
        if (!scaled.isRecycled) scaled.recycle()
        if (staging.exists()) staging.delete()
      }
    }

    internal fun decodeEmbeddedPicture(bytes: ByteArray?, maxSide: Int): Bitmap? {
      if (bytes == null || bytes.isEmpty()) return null
      val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
      BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
      if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
      var sample = 1
      val longest = max(bounds.outWidth, bounds.outHeight)
      while (longest / (sample * 2) >= maxSide) {
        sample *= 2
      }
      val opts = BitmapFactory.Options().apply {
        inSampleSize = sample
        inPreferredConfig = Bitmap.Config.ARGB_8888
      }
      return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
    }
  }

  private fun transcode(call: MethodCall, result: MethodChannel.Result) {
    val id = call.argument<Int>("id")
    val source = call.argument<String>("source")
    val target = call.argument<String>("target")
    if (id == null || source.isNullOrBlank() || target.isNullOrBlank()) {
      result.error("invalid_arguments", "id, source and target are required.", null)
      return
    }
    val shortSide = call.argument<Int>("shortSide") ?: 720
    val videoBitrate = call.argument<Int>("videoBitrate") ?: 2_500_000
    val audioBitrate = call.argument<Int>("audioBitrate") ?: 128_000
    val job = TranscodeJob(id, File(source), File(target), result)
    jobs[id] = job
    // Reading the source size touches the file: do it off the main thread, then start there.
    executor.execute {
      val info = probe(source)
      mainHandler.post { job.start(info, shortSide, videoBitrate, audioBitrate) }
    }
  }

  private inner class TranscodeJob(
    private val id: Int,
    private val source: File,
    private val target: File,
    private val result: MethodChannel.Result,
  ) {
    private val staging = File(target.parentFile, "${target.name}.tmp-${System.nanoTime()}.mp4")
    private var transformer: Transformer? = null
    private var finished = false
    private var cancelled = false
    private val progressHolder = ProgressHolder()
    private val poll = object : Runnable {
      override fun run() {
        val current = transformer ?: return
        if (current.getProgress(progressHolder) == Transformer.PROGRESS_STATE_AVAILABLE) {
          channel.invokeMethod("progress", mapOf("id" to id, "value" to progressHolder.progress / 100.0))
        }
        mainHandler.postDelayed(this, 300)
      }
    }

    fun start(info: VideoInfo?, shortSide: Int, videoBitrate: Int, audioBitrate: Int) {
      if (cancelled || finished) return
      if (!source.isFile || info == null) {
        finish { result.error("transcode_failed", "Source is missing or unreadable.", null) }
        return
      }
      try {
        val effects = if (info.shortSide > shortSide) {
          listOf(Presentation.createForShortSide(shortSide))
        } else {
          emptyList()
        }
        val item = EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(source)))
          .setEffects(Effects(emptyList(), effects))
          .build()
        val composition = Composition.Builder(EditedMediaItemSequence.Builder(item).build())
          .setHdrMode(Composition.HDR_MODE_TONE_MAP_HDR_TO_SDR_USING_OPEN_GL)
          .build()
        // Never ask for more than the source had: re-encoding cannot add detail.
        val bitrate = if (info.bitrate > 0) min(videoBitrate, info.bitrate) else videoBitrate
        val encoders = DefaultEncoderFactory.Builder(activity.applicationContext)
          .setRequestedVideoEncoderSettings(VideoEncoderSettings.Builder().setBitrate(bitrate).build())
          .setRequestedAudioEncoderSettings(AudioEncoderSettings.Builder().setBitrate(audioBitrate).build())
          .setEnableFallback(true)
          .build()
        val created = Transformer.Builder(activity.applicationContext)
          .setVideoMimeType(MimeTypes.VIDEO_H264)
          .setAudioMimeType(MimeTypes.AUDIO_AAC)
          .setEncoderFactory(encoders)
          .addListener(object : Transformer.Listener {
            override fun onCompleted(composition: Composition, exportResult: ExportResult) {
              finish {
                if (target.exists()) target.delete()
                if (staging.renameTo(target)) {
                  result.success(true)
                } else {
                  result.error("transcode_failed", "Cannot move the video into place.", null)
                }
              }
            }

            override fun onError(
              composition: Composition,
              exportResult: ExportResult,
              exportException: ExportException,
            ) {
              finish { result.error("transcode_failed", exportException.message, null) }
            }
          })
          .build()
        transformer = created
        created.start(composition, staging.path)
        mainHandler.post(poll)
      } catch (error: Exception) {
        finish { result.error("transcode_failed", error.message, null) }
      } catch (error: LinkageError) {
        // A class the shrunk Media3 code resolves on this path can be missing on older systems
        // (R8 once turned a null LogSessionId field read into a cast, see proguard-rules.pro).
        // This runs on the main thread, so letting it escape kills the app; fail this video
        // instead and let the storage manager carry on with the rest.
        try {
          transformer?.cancel()
        } catch (ignored: Exception) {
          // Never started.
        } catch (ignored: LinkageError) {
          // Never started.
        }
        finish { result.error("transcode_failed", error.toString(), null) }
      }
    }

    fun cancel() {
      if (finished) return
      cancelled = true
      try {
        transformer?.cancel()
      } catch (error: Exception) {
        // Already stopped.
      }
      finish { result.success(false) }
    }

    /** Stops polling, removes the job and answers Dart exactly once. */
    private fun finish(answer: () -> Unit) {
      if (finished) return
      finished = true
      mainHandler.removeCallbacks(poll)
      transformer = null
      jobs.remove(id)
      try {
        answer()
      } finally {
        staging.delete()
      }
    }
  }
}
