package com.jotsy.diary.widgets

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.util.LruCache
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.glance.ColorFilter
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.ContentScale
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.size
import androidx.glance.unit.ColorProvider
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

/**
 * 小组件上 Glance 画不了的图形（波浪进度条、波浪进度环、写作热力图），在原生按实际像素
 * 画成白色位图，再由 `ColorFilter.tint` 着色（明暗、配色变化不必重画）。日记照片见
 * [WidgetPhotos]，标志形状见 [WidgetShapes]。
 */
object WidgetBitmaps {
  private val cache =
    object : LruCache<String, Bitmap>(2 * 1024 * 1024) {
      override fun sizeOf(key: String, value: Bitmap) = value.byteCount
    }

  fun clearCache() {
    cache.evictAll()
  }

  /**
   * 线形波浪进度条（见设计稿 `Language.dc.html` 的 `wave`）：已走过的一段画正弦波，剩余
   * 轨道画直线，中间留 [gapDp] 空隙。[active] 为 true 画波浪段，false 画剩余轨道。
   */
  fun wavyBar(
    context: Context,
    widthDp: Float,
    heightDp: Float,
    fraction: Float,
    active: Boolean,
    ampDp: Float = 2.4f,
    waveLengthDp: Float = 13f,
    gapDp: Float = 6f,
    strokeDp: Float = 4f,
  ): Bitmap {
    val metrics = context.resources.displayMetrics
    val d = metrics.density
    val wPx = (widthDp * d).roundToInt().coerceIn(8, 1024)
    val hPx = (heightDp * d).roundToInt().coerceIn(4, 128)
    val step = (fraction.coerceIn(0f, 1f) * 100).roundToInt()
    val key = "wbar|$wPx|$hPx|$step|$active|$ampDp|$waveLengthDp|$gapDp|$strokeDp"
    cache.get(key)?.let { return it }

    val bmp = Bitmap.createBitmap(metrics, wPx, hPx, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bmp)
    val stroke = strokeDp * d
    val paint =
      Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.WHITE
        style = Paint.Style.STROKE
        strokeWidth = stroke
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
      }
    val frac = step / 100f
    val yMid = hPx / 2f
    val x0 = maxOf(hPx / 2f, stroke / 2f + 1f)
    val xe = (wPx - x0).coerceAtLeast(x0)
    val x1 = x0 + (xe - x0) * frac

    if (active) {
      if (frac > 0.005f) {
        val amp = minOf(ampDp * d, (hPx - stroke) / 2f - 0.5f).coerceAtLeast(0f)
        val wl = (waveLengthDp * d).coerceAtLeast(4f)
        val path = Path()
        val dx = maxOf(0.75f, d * 0.5f)
        var x = x0
        var first = true
        while (true) {
          val cx = minOf(x, x1)
          val cy = yMid + amp * sin(2.0 * PI * (cx - x0) / wl).toFloat()
          if (first) {
            path.moveTo(cx, cy)
            first = false
          } else {
            path.lineTo(cx, cy)
          }
          if (cx >= x1) break
          x += dx
        }
        canvas.drawPath(path, paint)
      }
    } else {
      val gap = gapDp * d
      if (frac <= 0.005f) {
        canvas.drawLine(x0, yMid, xe, yMid, paint)
      } else {
        val tx0 = x1 + gap
        if (tx0 < xe - 1f) {
          canvas.drawLine(tx0, yMid, xe, yMid, paint)
        }
      }
    }

    cache.put(key, bmp)
    return bmp
  }

  /**
   * 环形波浪进度（见设计稿 `Language.dc.html` 的 `ring` + `track`）：在 100×100 坐标系里
   * 从 12 点顺时针画波浪弧，其余为平滑圆弧轨道，两端各留 [gap] 比例空隙。
   */
  fun wavyRing(
    context: Context,
    sizeDp: Float,
    fraction: Float,
    active: Boolean,
    radiusUnits: Float = 42f,
    ampUnits: Float = 2.4f,
    waves: Int = 12,
    gap: Float = 0.05f,
    strokeUnits: Float = 6.5f,
  ): Bitmap {
    val metrics = context.resources.displayMetrics
    val sizePx = (sizeDp * metrics.density).roundToInt().coerceIn(8, 512)
    val step = (fraction.coerceIn(0f, 1f) * 100).roundToInt()
    val key = "wring|$sizePx|$step|$active|$radiusUnits|$ampUnits|$waves|$gap|$strokeUnits"
    cache.get(key)?.let { return it }

    val bmp = Bitmap.createBitmap(metrics, sizePx, sizePx, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bmp)
    val scale = sizePx / 100f
    val stroke = strokeUnits * scale
    val paint =
      Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.WHITE
        style = Paint.Style.STROKE
        strokeWidth = stroke
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
      }
    val frac = step / 100f
    val cx = sizePx / 2f
    val cy = sizePx / 2f
    val rBase = radiusUnits * scale
    val amp = ampUnits * scale

    if (active) {
      if (frac > 0.005f) {
        val maxAngle = 2.0 * PI * frac
        val samples = maxOf(16, (240 * frac).roundToInt())
        val path = Path()
        for (i in 0..samples) {
          val a = maxAngle * i / samples
          val r = rBase + amp * sin(waves * a).toFloat()
          val x = cx + r * cos(a - PI / 2.0).toFloat()
          val y = cy + r * sin(a - PI / 2.0).toFloat()
          if (i == 0) path.moveTo(x, y) else path.lineTo(x, y)
        }
        canvas.drawPath(path, paint)
      }
    } else {
      val bounds = RectF(cx - rBase, cy - rBase, cx + rBase, cy + rBase)
      if (frac <= 0.005f) {
        paint.strokeCap = Paint.Cap.BUTT
        canvas.drawOval(bounds, paint)
      } else if (frac < 0.995f) {
        val startFrac = frac + gap
        val endFrac = 1f - gap
        if (endFrac > startFrac + 0.01f) {
          canvas.drawArc(
            bounds,
            -90f + 360f * startFrac,
            360f * (endFrac - startFrac),
            false,
            paint,
          )
        }
      }
    }

    cache.put(key, bmp)
    return bmp
  }

  /** 热力图四档的不透明度（与探索页热力图一致）。 */
  private val HEAT_ALPHAS = floatArrayOf(0.3f, 0.5f, 0.72f, 1f)

  /**
   * 写作热力图的一层：[columns] 周 × 7 天的圆角小方格，白色，由调用方着色后叠放。
   * [levels] 为每格的档位（0–4，按列从上到下、从左到右；-1 为不画，即今天之后的日子）。
   */
  fun heatmap(
    context: Context,
    levels: IntArray,
    columns: Int,
    cellDp: Float,
    gapDp: Float,
    track: Boolean,
  ): Bitmap {
    val density = context.resources.displayMetrics.density
    val cell = cellDp * density
    val gap = gapDp * density
    val width = (columns * cell + (columns - 1) * gap).roundToInt().coerceAtLeast(1)
    val height = (7 * cell + 6 * gap).roundToInt().coerceAtLeast(1)
    val key = "heat|${levels.contentHashCode()}|$columns|$cellDp|$gapDp|$track|$density"
    cache.get(key)?.let { return it }
    val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bitmap)
    val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }
    val radius = cell * 0.28f
    for (index in levels.indices) {
      val level = levels[index]
      if (level < 0) continue
      if (track != (level == 0)) continue
      val alpha = if (track) 1f else HEAT_ALPHAS[(level - 1).coerceIn(0, 3)]
      paint.alpha = (alpha * 255).roundToInt()
      val column = index / 7
      val row = index % 7
      val left = column * (cell + gap)
      val top = row * (cell + gap)
      canvas.drawRoundRect(RectF(left, top, left + cell, top + cell), radius, radius, paint)
    }
    cache.put(key, bitmap)
    return bitmap
  }
}

/**
 * 线形波浪进度条（双层白图叠放着色）。
 *
 * [widthDp] 只用于按预期宽度绘制位图以保持波浪比例清晰，容器宽度完全由 [modifier] 决定
 * （默认 `fillMaxWidth()`；在 `Row` 里传 `defaultWeight()` 或固定 `width(...)`）。禁止在
 * `modifier` 后追加 `.width(...)`——Glance 修饰符后者覆盖前者，会抹掉弹性宽度导致右侧留白。
 */
@Composable
fun WidgetWavyBar(
  scope: WidgetScope,
  fraction: Float,
  widthDp: Float,
  heightDp: Float = 10f,
  activeColor: ColorProvider = scope.colors.accent,
  trackColor: ColorProvider = scope.colors.track,
  ampDp: Float = if (heightDp >= 12f) 2.6f else 2.2f,
  waveLengthDp: Float = if (heightDp >= 12f) 14f else 12f,
  gapDp: Float = 6f,
  strokeDp: Float = 4f,
  modifier: GlanceModifier = GlanceModifier.fillMaxWidth(),
) {
  val safeW = widthDp.coerceAtLeast(24f)
  val trackBmp =
    WidgetBitmaps.wavyBar(scope.context, safeW, heightDp, fraction, false, ampDp, waveLengthDp, gapDp, strokeDp)
  val activeBmp =
    WidgetBitmaps.wavyBar(scope.context, safeW, heightDp, fraction, true, ampDp, waveLengthDp, gapDp, strokeDp)
  Box(modifier = modifier.height(heightDp.dp)) {
    Image(
      provider = ImageProvider(trackBmp),
      contentDescription = null,
      modifier = GlanceModifier.fillMaxSize(),
      contentScale = ContentScale.FillBounds,
      colorFilter = ColorFilter.tint(trackColor),
    )
    Image(
      provider = ImageProvider(activeBmp),
      contentDescription = null,
      modifier = GlanceModifier.fillMaxSize(),
      contentScale = ContentScale.FillBounds,
      colorFilter = ColorFilter.tint(activeColor),
    )
  }
}

/** 环形波浪进度（双层白图叠放着色，中间居中承载 [content]）。 */
@Composable
fun WidgetWavyRing(
  scope: WidgetScope,
  fraction: Float,
  size: Dp,
  activeColor: ColorProvider = scope.colors.accent,
  trackColor: ColorProvider = scope.colors.track,
  radiusUnits: Float = 42f,
  ampUnits: Float = 2.4f,
  waves: Int = 12,
  gap: Float = 0.05f,
  strokeUnits: Float = 6.5f,
  modifier: GlanceModifier = GlanceModifier,
  content: @Composable () -> Unit = {},
) {
  val trackBmp =
    WidgetBitmaps.wavyRing(scope.context, size.value, fraction, false, radiusUnits, ampUnits, waves, gap, strokeUnits)
  val activeBmp =
    WidgetBitmaps.wavyRing(scope.context, size.value, fraction, true, radiusUnits, ampUnits, waves, gap, strokeUnits)
  Box(modifier = modifier.size(size), contentAlignment = Alignment.Center) {
    Image(
      provider = ImageProvider(trackBmp),
      contentDescription = null,
      modifier = GlanceModifier.fillMaxSize(),
      contentScale = ContentScale.FillBounds,
      colorFilter = ColorFilter.tint(trackColor),
    )
    Image(
      provider = ImageProvider(activeBmp),
      contentDescription = null,
      modifier = GlanceModifier.fillMaxSize(),
      contentScale = ContentScale.FillBounds,
      colorFilter = ColorFilter.tint(activeColor),
    )
    content()
  }
}
