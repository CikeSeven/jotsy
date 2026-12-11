package com.jotsy.diary.widgets.kinds

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.util.LruCache
import java.time.LocalDate
import java.time.YearMonth
import kotlin.math.roundToInt

/**
 * 心情年历（[YearPixelsWidget]）的分层白色位图生成器：
 * 把 365 天像素阵或 4×3 十二个小月历按颜色槽拆成多层白色位图（未来、未记、5 档心情、
 * 12 个月份标题），Glance 端直接用 `ColorFilter.tint` 叠放着色，明暗与配色切换不重画且
 * RemoteViews 节点数固定 ≤ 9。
 */
internal object YearPixelsBitmaps {
  private const val MAX_LAYER_WIDTH = 640
  private const val MAX_LAYER_HEIGHT = 640

  private val cache =
    object : LruCache<String, Bitmap>(3 * 1024 * 1024) {
      override fun sizeOf(key: String, value: Bitmap) = value.byteCount
    }

  fun clearCache() {
    cache.evictAll()
  }

  private fun hasAnyDayInLayer(year: Int, dayBands: IntArray, today: LocalDate, layer: Int): Boolean {
    var idx = 0
    for (m in 1..12) {
      val daysInMonth = YearMonth.of(year, m).lengthOfMonth()
      for (day in 1..daysInMonth) {
        val date = LocalDate.of(year, m, day)
        val band =
          when {
            date.isAfter(today) -> -1
            idx < dayBands.size -> dayBands[idx]
            else -> 0
          }
        idx++
        if (band == layer) return true
      }
    }
    return false
  }

  /**
   * 4×2 一月一行像素阵（12 行 × 31 列）。
   * [layer]: `-1` = 未来日子、`0` = 已过但未记、`1..5` = 五档心情。
   * 当该层没有任何一天时返回 null，跳过空白位图分配与 RemoteViews 传输。
   */
  fun rowsLayer(
    context: Context,
    year: Int,
    dayBands: IntArray,
    today: LocalDate,
    widthDp: Float,
    heightDp: Float,
    layer: Int,
  ): Bitmap? {
    if (!hasAnyDayInLayer(year, dayBands, today, layer)) return null
    val metrics = context.resources.displayMetrics
    val d = metrics.density
    val wPx = (widthDp * d).roundToInt().coerceIn(32, MAX_LAYER_WIDTH)
    val hPx = (heightDp * d).roundToInt().coerceIn(24, 384)
    val key = "yp_rows|$year|${dayBands.contentHashCode()}|$today|$wPx|$hPx|$layer"
    cache.get(key)?.let { return it }

    val bmp = Bitmap.createBitmap(metrics, wPx, hPx, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bmp)
    val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }

    val scale = wPx.toFloat() / (widthDp * d).coerceAtLeast(1f)
    val effD = d * scale
    val gap = 2f * effD
    val cellW = (wPx - 30f * gap) / 31f
    val cellH = (hPx - 11f * gap) / 12f
    val cell = minOf(cellW, cellH).coerceAtLeast(1.5f)
    val radius = (cell * 0.28f).coerceAtMost(2.5f * effD)
    val totalW = 31f * cell + 30f * gap
    val totalH = 12f * cell + 11f * gap
    val ox = (wPx - totalW) / 2f
    val oy = (hPx - totalH) / 2f

    var idx = 0
    for (m in 1..12) {
      val daysInMonth = YearMonth.of(year, m).lengthOfMonth()
      for (day in 1..daysInMonth) {
        val date = LocalDate.of(year, m, day)
        val band =
          when {
            date.isAfter(today) -> -1
            idx < dayBands.size -> dayBands[idx]
            else -> 0
          }
        idx++
        if (band != layer) continue
        val left = ox + (day - 1) * (cell + gap)
        val top = oy + (m - 1) * (cell + gap)
        canvas.drawRoundRect(RectF(left, top, left + cell, top + cell), radius, radius, paint)
      }
    }

    cache.put(key, bmp)
    return bmp
  }

  /**
   * 4×4 十二个小月历（4 列 × 3 行）的一层像素。
   * [layer]: `-1` = 未来、`0` = 未记、`1..5` = 五档心情。
   * 当该层没有任何一天时返回 null，跳过空白位图分配与 RemoteViews 传输。
   */
  fun miniGridLayer(
    context: Context,
    year: Int,
    firstWeekday: Int,
    dayBands: IntArray,
    today: LocalDate,
    widthDp: Float,
    heightDp: Float,
    layer: Int,
  ): Bitmap? {
    if (!hasAnyDayInLayer(year, dayBands, today, layer)) return null
    val metrics = context.resources.displayMetrics
    val d = metrics.density
    val rawW = (widthDp * d).coerceAtLeast(64f)
    val rawH = (heightDp * d).coerceAtLeast(64f)
    val scale = minOf(1f, MAX_LAYER_WIDTH / rawW, MAX_LAYER_HEIGHT / rawH)
    val wPx = (rawW * scale).roundToInt().coerceIn(64, MAX_LAYER_WIDTH)
    val hPx = (rawH * scale).roundToInt().coerceIn(64, MAX_LAYER_HEIGHT)
    val effD = d * scale
    val key = "yp_grid|$year|$firstWeekday|${dayBands.contentHashCode()}|$today|$wPx|$hPx|$layer"
    cache.get(key)?.let { return it }

    val bmp = Bitmap.createBitmap(metrics, wPx, hPx, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bmp)
    val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }

    val layout = MiniGridMetrics(wPx.toFloat(), hPx.toFloat(), effD)
    var idx = 0
    for (m in 1..12) {
      val colM = (m - 1) % 4
      val rowM = (m - 1) / 4
      val blockX = layout.ox + colM * (layout.blockW + layout.colGap)
      val blockY = layout.oy + rowM * (layout.blockH + layout.rowGap) + layout.headerH
      val ym = YearMonth.of(year, m)
      val lead = (ym.atDay(1).dayOfWeek.value - firstWeekday + 7) % 7
      val daysInMonth = ym.lengthOfMonth()
      for (day in 1..daysInMonth) {
        val date = ym.atDay(day)
        val band =
          when {
            date.isAfter(today) -> -1
            idx < dayBands.size -> dayBands[idx]
            else -> 0
          }
        idx++
        if (band != layer) continue
        val slot = lead + day - 1
        val cx = slot % 7
        val cy = slot / 7
        val left = blockX + cx * (layout.cell + layout.cellGap)
        val top = blockY + cy * (layout.cell + layout.cellGap)
        canvas.drawRoundRect(
          RectF(left, top, left + layout.cell, top + layout.cell),
          layout.radius,
          layout.radius,
          paint,
        )
      }
    }

    cache.put(key, bmp)
    return bmp
  }

  /** 4×4 十二个小月历的月份标题层（[currentOnly] 为 true 只画当月着强调色，false 画其余 11 个月）。 */
  fun miniGridLabels(
    context: Context,
    monthLabels: List<String>,
    currentMonth: Int,
    widthDp: Float,
    heightDp: Float,
    currentOnly: Boolean,
  ): Bitmap? {
    if (currentOnly && currentMonth !in 1..12) return null
    val metrics = context.resources.displayMetrics
    val d = metrics.density
    val rawW = (widthDp * d).coerceAtLeast(64f)
    val rawH = (heightDp * d).coerceAtLeast(64f)
    val scale = minOf(1f, MAX_LAYER_WIDTH / rawW, MAX_LAYER_HEIGHT / rawH)
    val wPx = (rawW * scale).roundToInt().coerceIn(64, MAX_LAYER_WIDTH)
    val hPx = (rawH * scale).roundToInt().coerceIn(64, MAX_LAYER_HEIGHT)
    val effD = d * scale
    val key = "yp_lbl|${monthLabels.hashCode()}|$currentMonth|$wPx|$hPx|$currentOnly"
    cache.get(key)?.let { return it }

    val bmp = Bitmap.createBitmap(metrics, wPx, hPx, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bmp)
    val layout = MiniGridMetrics(wPx.toFloat(), hPx.toFloat(), effD)
    val paint =
      Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
        color = Color.WHITE
        textSize = 9.5f * effD
        typeface = if (currentOnly) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
      }
    val baseline = -paint.ascent()

    for (m in 1..12) {
      val isCur = m == currentMonth
      if (isCur != currentOnly) continue
      val colM = (m - 1) % 4
      val rowM = (m - 1) / 4
      val x = layout.ox + colM * (layout.blockW + layout.colGap)
      val y = layout.oy + rowM * (layout.blockH + layout.rowGap) + baseline
      val label = monthLabels.getOrElse(m - 1) { "${m}月" }
      canvas.drawText(label, x, y, paint)
    }

    cache.put(key, bmp)
    return bmp
  }

  /**
   * 2×2 近 13 周像素阵（13 列 × 7 行，每列一周、自上而下按 firstWeekday 起排 7 天）。
   * [recentBands] 长度 1..91，索引 `w * 7 + d`，超出长度的本周未来槽不绘制。
   * [layer]: `0` = 未记、`1..5` = 五档心情。
   */
  fun recent13WeeksLayer(
    context: Context,
    recentBands: IntArray,
    widthDp: Float,
    heightDp: Float,
    layer: Int,
  ): Bitmap? {
    if (recentBands.none { it == layer }) return null
    val metrics = context.resources.displayMetrics
    val d = metrics.density
    val wPx = (widthDp * d).roundToInt().coerceIn(32, MAX_LAYER_WIDTH)
    val hPx = (heightDp * d).roundToInt().coerceIn(24, 384)
    val key = "yp_recent13|${recentBands.contentHashCode()}|${recentBands.size}|$wPx|$hPx|$layer"
    cache.get(key)?.let { return it }

    val bmp = Bitmap.createBitmap(metrics, wPx, hPx, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bmp)
    val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }

    val scale = wPx.toFloat() / (widthDp * d).coerceAtLeast(1f)
    val effD = d * scale
    val cols = 13
    val rows = 7
    val gap = 2.5f * effD
    val cellW = (wPx - (cols - 1) * gap) / cols
    val cellH = (hPx - (rows - 1) * gap) / rows
    val cell = minOf(cellW, cellH).coerceAtLeast(2f)
    val radius = (cell * 0.28f).coerceAtMost(2.5f * effD)
    val totalW = cols * cell + (cols - 1) * gap
    val totalH = rows * cell + (rows - 1) * gap
    val ox = (wPx - totalW) / 2f
    val oy = (hPx - totalH) / 2f

    val count = minOf(recentBands.size, cols * rows)
    for (slot in 0 until count) {
      if (recentBands[slot] != layer) continue
      val col = slot / rows
      val row = slot % rows
      val left = ox + col * (cell + gap)
      val top = oy + row * (cell + gap)
      canvas.drawRoundRect(RectF(left, top, left + cell, top + cell), radius, radius, paint)
    }

    cache.put(key, bmp)
    return bmp
  }

  private class MiniGridMetrics(w: Float, h: Float, d: Float) {
    val colGap = 10f * d
    val rowGap = 8f * d
    val headerH = 14f * d
    val cellGap = 1.6f * d
    val blockW = (w - 3f * colGap) / 4f
    val blockH = (h - 2f * rowGap) / 3f
    val cell = minOf((blockW - 6f * cellGap) / 7f, (blockH - headerH - 5f * cellGap) / 6f).coerceAtLeast(2f)
    val radius = (cell * 0.28f).coerceAtMost(2f * d)
    val gridW = 7f * cell + 6f * cellGap
    val totalW = 4f * gridW + 3f * colGap
    val totalH = 3f * (headerH + 6f * cell + 5f * cellGap) + 2f * rowGap
    val ox = ((w - totalW) / 2f).coerceAtLeast(0f)
    val oy = ((h - totalH) / 2f).coerceAtLeast(0f)
  }
}
