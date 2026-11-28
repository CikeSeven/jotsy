package com.jotsy.diary.widgets

import android.content.Context
import android.os.Build
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.glance.ColorFilter
import androidx.glance.GlanceModifier
import androidx.glance.ImageProvider
import androidx.glance.appwidget.cornerRadius
import androidx.glance.background
import androidx.glance.layout.ContentScale
import androidx.glance.unit.ColorProvider
import com.jotsy.diary.R

/**
 * 桌面小组件的版式度量（DESIGN.md「桌面小组件」）：外圆角、一行胶囊规则、内边距、
 * 间距与文字缩放，都由外观（[WidgetStyle]）算出，所有种类共用。
 *
 * - 一行即胶囊：高度一格（< 110dp）的版式外圆角跟随系统时取高度一半（全圆角胶囊）；
 * - 块状分区：便当格圆角默认 18dp、间距 8dp，自定义外圆角时同心缩放。
 */
class WidgetMetrics(context: Context, private val style: WidgetStyle) {
  /** 外圆角（dp）：跟随系统时取 Android 12+ 的系统小组件圆角，更早的系统 24。 */
  val radius: Dp =
    if (style.radius >= 0f) {
      style.radius.dp
    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
      val px = context.resources.getDimension(android.R.dimen.system_app_widget_background_radius)
      (px / context.resources.displayMetrics.density).dp
    } else {
      24.dp
    }

  /** 某尺寸下的外框圆角：一行（height < 110dp）跟随系统时取高度一半（胶囊）。 */
  fun frameRadius(size: DpSize): Dp {
    if (size.height < 110.dp) {
      val half = size.height / 2
      return if (style.radius < 0f) half else minOf(radius, half)
    }
    return radius
  }

  /** 内边距：紧凑 / 标准 / 宽松。 */
  val padding: Dp =
    when (style.density) {
      "compact" -> 10.dp
      "roomy" -> 18.dp
      else -> 14.dp
    }

  /** 块与块之间的间距。 */
  val gap: Dp =
    when (style.density) {
      "compact" -> 6.dp
      "roomy" -> 10.dp
      else -> 8.dp
    }

  /** 内层块（便当格、按钮、封面块）的圆角：默认 18dp，自定义圆角时同心收缩。 */
  val innerRadius: Dp =
    if (style.radius < 0f) 18.dp else maxOf(radius - padding, 8.dp).coerceAtMost(22.dp)

  private val textScale = style.textScale

  /** 按外观的文字缩放换算字号（sp 值，系统字体缩放另由 TextView 自己叠加）。 */
  fun sp(base: Float): Float = base * textScale
}

/**
 * 圆角底色。Android 12+ 用 Glance 的 [cornerRadius]（真正的裁切）；更早的系统没有这个
 * 能力，改用白色圆角矩形 drawable 按颜色着色当底（就近取 0–32 中 4 的倍数一档）。
 */
fun GlanceModifier.roundedBackground(color: ColorProvider, radius: Dp): GlanceModifier =
  if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
    this.background(color).cornerRadius(radius)
  } else {
    this.background(
      ImageProvider(roundedDrawable(radius)),
      ContentScale.FillBounds,
      ColorFilter.tint(color),
    )
  }

private fun roundedDrawable(radius: Dp): Int =
  when ((radius.value / 4f).let { Math.round(it) }.coerceIn(0, 8)) {
    0 -> R.drawable.widget_round_0
    1 -> R.drawable.widget_round_4
    2 -> R.drawable.widget_round_8
    3 -> R.drawable.widget_round_12
    4 -> R.drawable.widget_round_16
    5 -> R.drawable.widget_round_20
    6 -> R.drawable.widget_round_24
    7 -> R.drawable.widget_round_28
    else -> R.drawable.widget_round_32
  }
