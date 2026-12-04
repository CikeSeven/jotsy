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
import androidx.glance.ColorFilter
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.ContentScale
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.size
import androidx.glance.unit.ColorProvider
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

/** Material 3 Expressive 标志形状（见设计稿 `Language.dc.html`）。 */
enum class WidgetShape {
  COOKIE4,
  COOKIE9,
  COOKIE12,
  CLOVER4,
  SUNNY,
  BURST,
  FLOWER,
  HEART,
}

/**
 * 程序化生成 8 种 Expressive 标志形状与拱形裁切路径，按像素大小画成白色位图并缓存，
 * 由 Glance 的 `ColorFilter.tint` 着色（明暗与配色切换不必重画）。
 */
object WidgetShapes {
  private const val STEPS = 180

  private val cache =
    object : LruCache<String, Bitmap>(2 * 1024 * 1024) {
      override fun sizeOf(key: String, value: Bitmap) = value.byteCount
    }

  fun clearCache() {
    cache.evictAll()
  }

  /** 预计算归一化到 `[0, 1] × [0, 1]` 的顶点表（x, y 交替存放）。 */
  private val normalized: Map<WidgetShape, FloatArray> =
    mapOf(
      WidgetShape.COOKIE4 to lobes(4, 0.16, 0.06, -45.0, 1.0, round = false),
      WidgetShape.COOKIE9 to lobes(9, 0.085, 0.05, -90.0, 1.0, round = false),
      WidgetShape.COOKIE12 to lobes(12, 0.065, 0.05, -90.0, 1.0, round = false),
      WidgetShape.CLOVER4 to lobes(4, 0.36, 0.035, -45.0, 0.8, round = false),
      WidgetShape.SUNNY to lobes(8, 0.13, 0.0, -90.0, 1.0, round = true),
      WidgetShape.BURST to lobes(10, 0.17, 0.0, -90.0, 1.0, round = true),
      WidgetShape.FLOWER to lobes(8, 0.24, 0.08, -90.0, 1.0, round = false),
      WidgetShape.HEART to heart(),
    )

  /** 构造缩放到 `[insetPx, widthPx - insetPx] × [insetPx, heightPx - insetPx]` 的闭合路径。 */
  fun path(shape: WidgetShape, widthPx: Float, heightPx: Float, insetPx: Float = 0f): Path {
    val pts = normalized.getValue(shape)
    val w = (widthPx - insetPx * 2f).coerceAtLeast(1f)
    val h = (heightPx - insetPx * 2f).coerceAtLeast(1f)
    return Path().apply {
      moveTo(insetPx + pts[0] * w, insetPx + pts[1] * h)
      var i = 2
      while (i < pts.size) {
        lineTo(insetPx + pts[i] * w, insetPx + pts[i + 1] * h)
        i += 2
      }
      close()
    }
  }

  /** 上方半圆拱、下方小圆角的裁切路径（那年今日 2×2 拱形照片）。 */
  fun archPath(widthPx: Float, heightPx: Float, bottomRadiusPx: Float): Path {
    val topR = minOf(widthPx / 2f, (heightPx - bottomRadiusPx).coerceAtLeast(0f))
    val botR = bottomRadiusPx.coerceIn(0f, minOf(widthPx / 2f, heightPx / 2f))
    val radii = floatArrayOf(topR, topR, topR, topR, botR, botR, botR, botR)
    return Path().apply {
      addRoundRect(RectF(0f, 0f, widthPx, heightPx), radii, Path.Direction.CW)
    }
  }

  /** 白色标志形状位图（方框边长 [sizeDp]），供 `ColorFilter.tint` 着色。 */
  fun bitmap(context: Context, shape: WidgetShape, sizeDp: Float): Bitmap {
    val metrics = context.resources.displayMetrics
    val sizePx = (sizeDp * metrics.density).roundToInt().coerceIn(2, 512)
    val key = "${shape.name}|$sizePx"
    cache.get(key)?.let { return it }
    val bmp = Bitmap.createBitmap(metrics, sizePx, sizePx, Bitmap.Config.ARGB_8888)
    val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }
    Canvas(bmp).drawPath(path(shape, sizePx.toFloat(), sizePx.toFloat(), insetPx = 1f), paint)
    cache.put(key, bmp)
    return bmp
  }

  private fun lobes(
    n: Int,
    amp: Double,
    eps: Double,
    rotDeg: Double,
    sharp: Double,
    round: Boolean,
  ): FloatArray {
    val rot = rotDeg * PI / 180.0
    val raw = DoubleArray(STEPS * 2)
    val sEps = sqrt(eps)
    val denom = sqrt(1.0 + eps) - sEps
    for (i in 0 until STEPS) {
      val t = 2.0 * PI * i / STEPS
      val ph = n * (t - rot) / 2.0
      val f =
        if (round) {
          (1.0 + cos(2.0 * ph)) / 2.0
        } else {
          val q = cos(ph)
          ((sqrt(q * q + eps) - sEps) / denom).coerceIn(0.0, 1.0).pow(sharp)
        }
      val r = 1.0 - amp * (1.0 - f)
      raw[i * 2] = r * cos(t)
      raw[i * 2 + 1] = r * sin(t)
    }
    return fit(raw)
  }

  private fun heart(): FloatArray {
    val raw = DoubleArray(STEPS * 2)
    for (i in 0 until STEPS) {
      val t = 2.0 * PI * i / STEPS
      val s = sin(t)
      raw[i * 2] = 16.0 * s * s * s
      raw[i * 2 + 1] = -(13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t))
    }
    return fit(raw)
  }

  /** 等比缩放并居中放进 `[0, 1] × [0, 1]`（与设计稿 `fit(pts)` 完全一致）。 */
  private fun fit(raw: DoubleArray): FloatArray {
    var x0 = Double.POSITIVE_INFINITY
    var x1 = Double.NEGATIVE_INFINITY
    var y0 = Double.POSITIVE_INFINITY
    var y1 = Double.NEGATIVE_INFINITY
    var i = 0
    while (i < raw.size) {
      val x = raw[i]
      val y = raw[i + 1]
      if (x < x0) x0 = x
      if (x > x1) x1 = x
      if (y < y0) y0 = y
      if (y > y1) y1 = y
      i += 2
    }
    val span = maxOf(x1 - x0, y1 - y0).coerceAtLeast(1e-6)
    val dx = (span - (x1 - x0)) / 2.0
    val dy = (span - (y1 - y0)) / 2.0
    val out = FloatArray(raw.size)
    i = 0
    while (i < raw.size) {
      out[i] = ((raw[i] - x0 + dx) / span).toFloat()
      out[i + 1] = ((raw[i + 1] - y0 + dy) / span).toFloat()
      i += 2
    }
    return out
  }
}

/** 以标志形状位图为底、居中承载 [content] 的容器（支持点击修饰符与任意配色）。 */
@Composable
fun WidgetShapeBox(
  scope: WidgetScope,
  shape: WidgetShape,
  size: Dp,
  color: ColorProvider,
  modifier: GlanceModifier = GlanceModifier,
  contentAlignment: Alignment = Alignment.Center,
  content: @Composable () -> Unit = {},
) {
  val bmp = WidgetShapes.bitmap(scope.context, shape, size.value)
  Box(modifier = modifier.size(size), contentAlignment = contentAlignment) {
    Image(
      provider = ImageProvider(bmp),
      contentDescription = null,
      modifier = GlanceModifier.fillMaxSize(),
      contentScale = ContentScale.FillBounds,
      colorFilter = ColorFilter.tint(color),
    )
    content()
  }
}
