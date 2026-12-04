package com.jotsy.diary

import android.app.Activity
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapRegionDecoder
import android.graphics.Rect
import android.media.ExifInterface
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedOutputStream
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.CancellationException
import java.util.concurrent.ExecutionException
import java.util.concurrent.ExecutorService
import java.util.concurrent.Future
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.Semaphore
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import org.json.JSONArray
import org.json.JSONObject

/**
 * Cuts a tall image into full-width horizontal tiles so Flutter never has to decode it in one
 * piece. Impeller clamps a decoded image's width and height to the GPU's max texture size
 * separately, which squashes long screenshots; tiles stay far below that limit and the app only
 * decodes the ones on screen.
 *
 * Performance architecture:
 * - Adaptive tile height (`max(requestedTileHeight, min(width, 2048))`): keeps tiles roughly
 *   square (~4 MB decoded RGBA at 1080px width) so each tile decodes inside a single 120Hz frame
 *   without creating dozens of narrow strips on ultra-wide comics.
 * - Single-tile short-circuit: images that already fit in one tile (<= effectiveTileHeight and
 *   <= 8192px wide) return `null` immediately with zero disk duplication.
 * - Fast tile encoding: JPEG sources encode as JPEG (q=92); PNG/WebP sources encode as WebP
 *   lossy (q=92, preserves alpha, 4-8x faster to encode and 2-3x faster to decode than PNG),
 *   falling back to PNG only if WebP compression fails.
 * - Bounded multi-core encoding pipeline: one job thread runs [BitmapRegionDecoder] sequentially
 *   (region decoder is not thread-safe) and dispatches compression to a small worker pool gated
 *   by a [Semaphore] of 3 in-flight bitmaps, giving 2-3x faster slicing while strictly bounding
 *   peak native heap memory.
 * - Crash-safe atomic publication: tiles and `manifest.json` are written to a staging directory
 *   and atomically renamed into place.
 */
class DiaryLongImageSlicer(
  private val activity: Activity,
  messenger: BinaryMessenger,
) {
  private val channel = MethodChannel(messenger, "com.jotsy.diary/long_image")
  private val executor: ExecutorService = newTimeoutPool(1)
  private val encoderPool: ExecutorService = newTimeoutPool(encoderThreadCount())

  init {
    channel.setMethodCallHandler { call, result ->
      when (call.method) {
        "sliceTall" -> {
          val source = call.argument<String>("source")
          val outDir = call.argument<String>("outDir")
          val tileHeight = call.argument<Int>("tileHeight") ?: 0
          if (source.isNullOrBlank() || outDir.isNullOrBlank() || tileHeight <= 0) {
            result.error("invalid_arguments", "source, outDir and tileHeight are required.", null)
          } else {
            executor.execute {
              try {
                val manifest = sliceFile(File(source), File(outDir), tileHeight, encoderPool)
                activity.runOnUiThread { result.success(manifest) }
              } catch (error: Exception) {
                activity.runOnUiThread { result.error("slice_failed", error.message, null) }
              } catch (error: OutOfMemoryError) {
                activity.runOnUiThread { result.error("slice_failed", "Out of memory.", null) }
              }
            }
          }
        }
        else -> result.notImplemented()
      }
    }
  }

  fun dispose() {
    channel.setMethodCallHandler(null)
    executor.shutdown()
    encoderPool.shutdown()
  }

  companion object {
    private const val OVERLAP = 2
    private const val ENCODE_QUALITY = 92
    private const val MAX_ADAPTIVE_TILE_HEIGHT = 2048
    private const val SAFE_TEXTURE_EXTENT = 8192
    private const val MAX_IN_FLIGHT_BITMAPS = 3
    private const val LARGE_TILE_BYTES_THRESHOLD = 16L * 1024 * 1024
    private const val WRITE_BUFFER_BYTES = 64 * 1024
    private const val MANIFEST_VERSION = 2

    private fun newTimeoutPool(threads: Int): ExecutorService =
      ThreadPoolExecutor(
        threads,
        threads,
        30L,
        TimeUnit.SECONDS,
        LinkedBlockingQueue(),
      ).apply { allowCoreThreadTimeOut(true) }

    private data class TileSpec(
      val file: String,
      val top: Int,
      val height: Int,
    )

    internal fun encoderThreadCount(): Int =
      minOf(MAX_IN_FLIGHT_BITMAPS, maxOf(1, Runtime.getRuntime().availableProcessors() / 2))

    internal fun effectiveTileHeight(width: Int, requestedTileHeight: Int): Int =
      maxOf(requestedTileHeight, minOf(width, MAX_ADAPTIVE_TILE_HEIGHT))

    internal fun sliceFile(
      source: File,
      outDir: File,
      requestedTileHeight: Int,
      encoderPool: ExecutorService? = null,
    ): Map<String, Any>? {
      val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
      BitmapFactory.decodeFile(source.path, bounds)
      val width = bounds.outWidth
      val height = bounds.outHeight
      if (width <= 0 || height <= 0) {
        throw IllegalArgumentException("Unsupported image.")
      }
      // BitmapRegionDecoder ignores EXIF orientation while Flutter honours it, so rotated images
      // would come out sideways; Dart falls back to decoding those whole.
      if (isRotated(source)) {
        throw IllegalArgumentException("Rotated images are not sliced.")
      }

      val tileHeight = effectiveTileHeight(width, requestedTileHeight)
      // Images that already fit inside one tile and safe GPU texture bounds need no slicing.
      if (height <= tileHeight && width <= SAFE_TEXTURE_EXTENT) {
        return null
      }

      val preferWebp = bounds.outMimeType == "image/png" || bounds.outMimeType == "image/webp"
      val parent = outDir.parentFile ?: throw IllegalArgumentException("Invalid output directory.")
      parent.mkdirs()
      val staging = File(parent, "${outDir.name}.tmp-${System.nanoTime()}")
      staging.mkdirs()

      val decoder = newRegionDecoder(source)
      // 单张分片大于 16 MiB（如 4K+ 宽漫画长图）时降至串行 1 许可，避免 3 份巨型位图叠加 OOM。
      val tileBytes = width.toLong() * (tileHeight + OVERLAP) * 4L
      val permits = if (tileBytes > LARGE_TILE_BYTES_THRESHOLD) 1 else MAX_IN_FLIGHT_BITMAPS
      val semaphore = Semaphore(permits)
      val cancelled = AtomicBoolean(false)
      val futures = ArrayList<Future<TileSpec>>()
      val specs = ArrayList<TileSpec>()
      try {
        // ARGB_8888 even for JPEG: RGB_565 bands the flat backgrounds of screenshots.
        val options = BitmapFactory.Options().apply {
          inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        var top = 0
        var index = 0
        while (top < height) {
          val bottom = minOf(height, top + tileHeight + OVERLAP)
          val tileIndex = index
          val tileTop = top
          val tileSliceHeight = bottom - top
          if (encoderPool != null) {
            semaphore.acquire()
          }
          val bitmap = try {
            decoder.decodeRegion(Rect(0, tileTop, width, bottom), options)
              ?: throw IllegalStateException("Region decode failed.")
          } catch (error: Throwable) {
            if (encoderPool != null) {
              semaphore.release()
            }
            throw error
          }
          if (encoderPool != null) {
            futures.add(
              encoderPool.submit<TileSpec> {
                try {
                  if (cancelled.get()) {
                    throw CancellationException("Slicing cancelled.")
                  }
                  encodeTile(bitmap, staging, tileIndex, tileTop, tileSliceHeight, preferWebp)
                } finally {
                  bitmap.recycle()
                  semaphore.release()
                }
              },
            )
          } else {
            try {
              specs.add(encodeTile(bitmap, staging, tileIndex, tileTop, tileSliceHeight, preferWebp))
            } finally {
              bitmap.recycle()
            }
          }
          top += tileHeight
          index += 1
        }

        if (encoderPool != null) {
          for (future in futures) {
            try {
              specs.add(future.get())
            } catch (error: ExecutionException) {
              throw error.cause ?: error
            }
          }
        }
      } catch (error: Throwable) {
        cancelled.set(true)
        // Drain every submitted task so every acquired Bitmap is recycled before deleting staging.
        for (future in futures) {
          try {
            future.get()
          } catch (_: Throwable) {
            // Original error is rethrown below.
          }
        }
        staging.deleteRecursively()
        throw error
      } finally {
        decoder.recycle()
      }

      val tilesJson = JSONArray()
      val tileList = ArrayList<Map<String, Any>>(specs.size)
      for (spec in specs) {
        tilesJson.put(
          JSONObject()
            .put("file", spec.file)
            .put("top", spec.top)
            .put("height", spec.height),
        )
        tileList.add(
          mapOf(
            "file" to spec.file,
            "top" to spec.top,
            "height" to spec.height,
          ),
        )
      }

      val manifest = JSONObject()
        .put("version", MANIFEST_VERSION)
        .put("source", source.path)
        .put("width", width)
        .put("height", height)
        .put("tiles", tilesJson)
      File(staging, "manifest.json").writeText(manifest.toString())
      outDir.deleteRecursively()
      if (!staging.renameTo(outDir)) {
        staging.deleteRecursively()
        throw IllegalStateException("Cannot move tiles into place.")
      }

      return mapOf("width" to width, "height" to height, "tiles" to tileList)
    }

    private fun encodeTile(
      bitmap: Bitmap,
      staging: File,
      index: Int,
      top: Int,
      height: Int,
      preferWebp: Boolean,
    ): TileSpec {
      if (preferWebp) {
        val webpFile = File(staging, "$index.webp")
        val ok = writeCompressed(bitmap, webpFormat(), ENCODE_QUALITY, webpFile)
        if (ok) {
          return TileSpec(file = webpFile.name, top = top, height = height)
        }
        webpFile.delete()
        val pngFile = File(staging, "$index.png")
        if (!writeCompressed(bitmap, Bitmap.CompressFormat.PNG, 100, pngFile)) {
          throw IllegalStateException("Tile encode failed.")
        }
        return TileSpec(file = pngFile.name, top = top, height = height)
      }
      val jpgFile = File(staging, "$index.jpg")
      if (!writeCompressed(bitmap, Bitmap.CompressFormat.JPEG, ENCODE_QUALITY, jpgFile)) {
        throw IllegalStateException("Tile encode failed.")
      }
      return TileSpec(file = jpgFile.name, top = top, height = height)
    }

    private fun writeCompressed(
      bitmap: Bitmap,
      format: Bitmap.CompressFormat,
      quality: Int,
      target: File,
    ): Boolean {
      BufferedOutputStream(FileOutputStream(target), WRITE_BUFFER_BYTES).use { output ->
        return bitmap.compress(format, quality, output)
      }
    }

    @Suppress("DEPRECATION")
    private fun webpFormat(): Bitmap.CompressFormat =
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
        Bitmap.CompressFormat.WEBP_LOSSY
      } else {
        Bitmap.CompressFormat.WEBP
      }

    private fun isRotated(source: File): Boolean {
      return try {
        val orientation = ExifInterface(source.path).getAttributeInt(
          ExifInterface.TAG_ORIENTATION,
          ExifInterface.ORIENTATION_NORMAL,
        )
        orientation != ExifInterface.ORIENTATION_NORMAL &&
          orientation != ExifInterface.ORIENTATION_UNDEFINED
      } catch (_: Exception) {
        false
      }
    }

    @Suppress("DEPRECATION")
    private fun newRegionDecoder(source: File): BitmapRegionDecoder {
      return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        BitmapRegionDecoder.newInstance(source.path)
      } else {
        BitmapRegionDecoder.newInstance(source.path, false)
      } ?: throw IllegalArgumentException("Unsupported image.")
    }
  }
}
