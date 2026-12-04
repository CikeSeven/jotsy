package com.jotsy.diary

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import java.io.ByteArrayOutputStream
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class DiaryVideoToolsTest {
  @get:Rule val temp = TemporaryFolder()

  @Test
  fun normalizePathStripsFileUriSchemeAndPreservesPlainPaths() {
    assertEquals(
      "/storage/emulated/0/diary/clip.mp4",
      DiaryVideoTools.normalizePath("file:///storage/emulated/0/diary/clip.mp4"),
    )
    assertEquals(
      "/data/diary_videos/trip.mp4",
      DiaryVideoTools.normalizePath("/data/diary_videos/trip.mp4"),
    )
  }

  @Test
  fun writeJpegThumbnailScalesLargeFrameAtomicallyAndReplacesCorruptTarget() {
    val target = File(temp.root, "thumbs/poster.jpg").apply {
      parentFile?.mkdirs()
      writeBytes(ByteArray(0))
    }
    assertEquals(0L, target.length())

    val frame = Bitmap.createBitmap(1080, 1920, Bitmap.Config.ARGB_8888).apply {
      eraseColor(Color.rgb(40, 110, 220))
    }
    assertTrue(DiaryVideoTools.writeJpegThumbnail(frame, target, maxSide = 720))
    assertTrue(frame.isRecycled)
    assertTrue(target.isFile && target.length() > 0L)

    val decoded = BitmapFactory.decodeFile(target.path)
    assertNotNull(decoded)
    assertEquals(405, decoded.width)
    assertEquals(720, decoded.height)
    decoded.recycle()

    // No leftover .tmp-* staging files.
    val siblings = target.parentFile!!.listFiles()!!.map { it.name }
    assertEquals(listOf("poster.jpg"), siblings)
  }

  @Test
  fun writeJpegThumbnailDoesNotUpscaleSmallFrame() {
    val target = File(temp.root, "small.jpg")
    val frame = Bitmap.createBitmap(200, 120, Bitmap.Config.ARGB_8888).apply {
      eraseColor(Color.rgb(180, 90, 40))
    }
    assertTrue(DiaryVideoTools.writeJpegThumbnail(frame, target, maxSide = 720))
    val decoded = BitmapFactory.decodeFile(target.path)
    assertNotNull(decoded)
    assertEquals(200, decoded.width)
    assertEquals(120, decoded.height)
    decoded.recycle()
  }

  @Test
  fun decodeEmbeddedPictureSubsamplesAndRejectsInvalidBytes() {
    assertNull(DiaryVideoTools.decodeEmbeddedPicture(null, maxSide = 320))
    assertNull(DiaryVideoTools.decodeEmbeddedPicture(ByteArray(0), maxSide = 320))
    assertNull(DiaryVideoTools.decodeEmbeddedPicture(byteArrayOf(1, 2, 3), maxSide = 320))

    val raw = Bitmap.createBitmap(1280, 720, Bitmap.Config.ARGB_8888).apply {
      eraseColor(Color.rgb(30, 160, 90))
    }
    val bytes = ByteArrayOutputStream().use { out ->
      assertTrue(raw.compress(Bitmap.CompressFormat.JPEG, 85, out))
      raw.recycle()
      out.toByteArray()
    }
    val decoded = DiaryVideoTools.decodeEmbeddedPicture(bytes, maxSide = 320)
    assertNotNull(decoded)
    assertTrue(decoded!!.width in 1..640)
    assertTrue(decoded.height in 1..360)
    decoded.recycle()
  }

  @Test
  fun tryFrameSwallowsExceptionsAndRejectsRecycledBitmaps() {
    assertNull(DiaryVideoTools.tryFrame { throw IllegalStateException("codec busy") })
    val recycled = Bitmap.createBitmap(16, 16, Bitmap.Config.ARGB_8888).apply { recycle() }
    assertNull(DiaryVideoTools.tryFrame { recycled })
    assertFalse(DiaryVideoTools.tryFrame { Bitmap.createBitmap(16, 16, Bitmap.Config.ARGB_8888) }?.also { it.recycle() } == null)
  }

  @Test
  fun allowsUnscaledFallbackEnforcesPixelBudgetAndUnknownPolicy() {
    assertTrue(DiaryVideoTools.allowsUnscaledFallback(1920, 1080, allowUnknown = false))
    assertTrue(DiaryVideoTools.allowsUnscaledFallback(2560, 1440, allowUnknown = false))
    assertFalse(DiaryVideoTools.allowsUnscaledFallback(3840, 2160, allowUnknown = false))
    assertFalse(DiaryVideoTools.allowsUnscaledFallback(7680, 4320, allowUnknown = false))
    assertFalse(DiaryVideoTools.allowsUnscaledFallback(0, 0, allowUnknown = false))
    assertTrue(DiaryVideoTools.allowsUnscaledFallback(0, 0, allowUnknown = true))
  }

  @Test
  fun scaleToSoftwareBitmapDownscalesHdrRgbaF16DirectlyToArgb8888AndRecyclesSource() {
    val hdr = Bitmap.createBitmap(1440, 2560, Bitmap.Config.RGBA_F16).apply {
      eraseColor(Color.rgb(60, 140, 210))
    }
    val scaled = DiaryVideoTools.scaleToSoftwareBitmap(hdr, maxSide = 720)
    assertTrue(hdr.isRecycled)
    assertNotNull(scaled)
    assertEquals(Bitmap.Config.ARGB_8888, scaled!!.config)
    assertEquals(405, scaled.width)
    assertEquals(720, scaled.height)

    val target = File(temp.root, "hdr_poster.jpg")
    assertTrue(DiaryVideoTools.writeJpegThumbnail(scaled, target, maxSide = 720))
    assertTrue(scaled.isRecycled)
    assertTrue(target.isFile && target.length() > 0L)
  }
}
