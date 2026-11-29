package com.jotsy.diary

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors
import org.json.JSONObject
import org.junit.Assert.assertEquals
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
class DiaryLongImageSlicerTest {
  @get:Rule val temp = TemporaryFolder()

  private fun writeBitmap(
    name: String,
    width: Int,
    height: Int,
    format: Bitmap.CompressFormat,
    color: Int = Color.rgb(50, 120, 200),
  ): File {
    val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
    bitmap.eraseColor(color)
    val file = File(temp.root, name)
    FileOutputStream(file).use { out ->
      assertTrue(bitmap.compress(format, 95, out))
    }
    bitmap.recycle()
    return file
  }

  @Test
  fun effectiveTileHeightAdaptsToImageWidth() {
    assertEquals(1024, DiaryLongImageSlicer.effectiveTileHeight(width = 500, requestedTileHeight = 1024))
    assertEquals(1080, DiaryLongImageSlicer.effectiveTileHeight(width = 1080, requestedTileHeight = 1024))
    assertEquals(2048, DiaryLongImageSlicer.effectiveTileHeight(width = 3000, requestedTileHeight = 1024))
  }

  @Test
  fun slicesTallPngWithParallelPoolIntoWebpTilesWithOverlap() {
    val source = writeBitmap("tall.png", width = 300, height = 2600, format = Bitmap.CompressFormat.PNG)
    val outDir = File(temp.root, "out_png")
    val pool = Executors.newFixedThreadPool(2)
    try {
      val result = DiaryLongImageSlicer.sliceFile(source, outDir, requestedTileHeight = 1024, encoderPool = pool)
      assertNotNull(result)
      assertEquals(300, result!!["width"])
      assertEquals(2600, result["height"])
      @Suppress("UNCHECKED_CAST")
      val tiles = result["tiles"] as List<Map<String, Any>>
      assertEquals(3, tiles.size)
      assertEquals(listOf(0, 1024, 2048), tiles.map { it["top"] })
      assertEquals(listOf(1026, 1026, 552), tiles.map { it["height"] })
      for (tile in tiles) {
        val fileName = tile["file"] as String
        assertTrue(fileName.endsWith(".webp") || fileName.endsWith(".png"))
        val tileFile = File(outDir, fileName)
        assertTrue(tileFile.exists())
        val decoded = BitmapFactory.decodeFile(tileFile.path)
        assertNotNull(decoded)
        assertEquals(300, decoded.width)
        assertEquals(tile["height"], decoded.height)
        decoded.recycle()
      }
      val manifest = JSONObject(File(outDir, "manifest.json").readText())
      assertEquals(2, manifest.getInt("version"))
      assertEquals(source.path, manifest.getString("source"))
    } finally {
      pool.shutdown()
    }
  }

  @Test
  fun slicesTallJpegIntoJpgTilesAndShortCircuitsSingleTileImages() {
    val tallJpg = writeBitmap("tall.jpg", width = 300, height = 2200, format = Bitmap.CompressFormat.JPEG)
    val outDir = File(temp.root, "out_jpg")
    val result = DiaryLongImageSlicer.sliceFile(tallJpg, outDir, requestedTileHeight = 1024)
    assertNotNull(result)
    @Suppress("UNCHECKED_CAST")
    val tiles = result!!["tiles"] as List<Map<String, Any>>
    assertEquals(3, tiles.size)
    assertTrue((tiles.first()["file"] as String).endsWith(".jpg"))

    val shortPng = writeBitmap("short.png", width = 200, height = 800, format = Bitmap.CompressFormat.PNG)
    val shortOut = File(temp.root, "out_short")
    assertNull(DiaryLongImageSlicer.sliceFile(shortPng, shortOut, requestedTileHeight = 1024))
    assertTrue(!shortOut.exists())
  }
}
