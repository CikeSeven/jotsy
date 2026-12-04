package com.jotsy.diary.widgets.kinds

import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.glance.ColorFilter
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.ContentScale
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.text.FontWeight
import com.jotsy.diary.widgets.JotsyGlanceWidget
import com.jotsy.diary.widgets.WidgetDates
import com.jotsy.diary.widgets.WidgetFrame
import com.jotsy.diary.widgets.WidgetLaunch
import com.jotsy.diary.widgets.WidgetOverlay
import com.jotsy.diary.widgets.WidgetScope
import com.jotsy.diary.widgets.WidgetText
import com.jotsy.diary.widgets.roundedBackground
import es.antonborri.home_widget.HomeWidgetGlanceWidgetReceiver
import java.time.Year

/**
 * 心情年历（新增，见 `YearPixels.dc.html`）：
 * 采用五档发散色阶（`yearMoodColors`：警示色 → 第三容器 → 中性灰 → 主容器 → 强调色），
 * 没记的日子是轨道色、未来的日子更淡。
 * - 4×2：12 行 × 31 列的年度像素阵；
 * - 4×4：4 列 × 3 行共十二个小月历 + 底部“记了 N 天 · 开心的日子占 M%”统计。
 */
class YearPixelsWidget : JotsyGlanceWidget(KIND, setOf(WIDE, WIDE_TALL, LARGE, LARGE_TALL)) {
  override val featureIconKey: String = "calendar"

  @Composable
  override fun Content(scope: WidgetScope) {
    val section = scope.snapshot.section("yearMoods")
    val year = section?.optInt("year", scope.today.year) ?: scope.today.year
    val rawDays = section?.optString("days").orEmpty()
    val firstWeekday = section?.optInt("firstWeekday", 1)?.coerceIn(1, 7) ?: 1
    val daysInYear = if (Year.isLeap(year.toLong())) 366 else 365
    val bands =
      IntArray(daysInYear) { i ->
        rawDays.getOrNull(i)?.digitToIntOrNull()?.coerceIn(0, 5) ?: 0
      }
    // 套用今天的乐观心情更新，让今日 / 速览点按心情后年历立刻同步。
    if (year == scope.today.year) {
      val idx = scope.today.dayOfYear - 1
      if (idx in bands.indices) {
        val currentStored = (bands[idx] - 1).takeIf { it in 0..4 }
        val overlaid = WidgetOverlay.moodBand(scope.overlay, scope.snapshot, WidgetDates.key(scope.today), currentStored)
        bands[idx] = if (overlaid != null && overlaid in 0..4) overlaid + 1 else 0
      }
    }
    val labelsArray = section?.optJSONArray("monthLabels")
    val monthLabels =
      (0 until 12).map { i -> labelsArray?.optString(i)?.ifEmpty { null } ?: "${i + 1}月" }

    val showLegend = scope.content.optBoolean("legend", true)
    val showSummary = scope.content.optBoolean("summary", true)
    val openCalendar =
      WidgetLaunch.action(scope.context, "calendar", mapOf("day" to WidgetDates.key(scope.today)))
    val large = scope.size.height >= LARGE.height

    WidgetFrame(scope, openCalendar, padding = if (large) 14.dp else 12.dp) {
      Column(modifier = GlanceModifier.fillMaxSize()) {
        Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
          Row(
            modifier = GlanceModifier.defaultWeight(),
            verticalAlignment = Alignment.Bottom,
          ) {
            WidgetText(
              scope,
              year.toString(),
              if (large) 20f else 16f,
              scope.colors.content,
              FontWeight.Bold,
            )
            Spacer(GlanceModifier.width(6.dp))
            WidgetText(
              scope,
              scope.snapshot.string("yearPixelsTitle").replace("%s", "").trim(),
              if (large) 12.5f else 12f,
              scope.colors.contentVariant,
              FontWeight.Medium,
            )
          }
          if (showLegend) {
            Legend(scope, withWords = large)
          }
        }
        Spacer(GlanceModifier.height(8.dp))
        val gridW = (scope.size.width.value - (if (large) 28f else 24f)).coerceAtLeast(160f)
        val gridH =
          (scope.size.height.value - (if (large) (if (showSummary) 72f else 52f) else 48f)).coerceAtLeast(64f)
        Box(modifier = GlanceModifier.fillMaxWidth().defaultWeight()) {
          if (large) {
            MiniCalendarsLayers(scope, year, firstWeekday, bands, monthLabels, gridW, gridH)
          } else {
            RowsLayers(scope, year, bands, gridW, gridH)
          }
        }
        if (large && showSummary) {
          Spacer(GlanceModifier.height(6.dp))
          val logged = section?.optString("loggedLabel").orEmpty()
          val happy = section?.optString("happyShareLabel").orEmpty()
          Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            WidgetText(scope, logged, 11.5f, scope.colors.contentVariant, FontWeight.Medium)
            Spacer(GlanceModifier.defaultWeight())
            if (happy.isNotEmpty()) {
              WidgetText(scope, happy, 11.5f, scope.colors.accent, FontWeight.Medium)
            }
          }
        }
      }
    }
  }

  companion object {
    const val KIND = "year_pixels"
    val WIDE = DpSize(250.dp, 110.dp)
    val WIDE_TALL = DpSize(250.dp, 150.dp)
    val LARGE = DpSize(250.dp, 250.dp)
    val LARGE_TALL = DpSize(250.dp, 320.dp)
  }
}

class YearPixelsWidgetReceiver : HomeWidgetGlanceWidgetReceiver<YearPixelsWidget>() {
  override val glanceAppWidget = YearPixelsWidget()
}

@Composable
private fun Legend(scope: WidgetScope, withWords: Boolean) {
  val colors = scope.colors
  // 用嵌套 Row 包住五个色块（外层最多 3 项、内层 5 项），避免触发 Glance 单容器 10 项上限。
  Row(verticalAlignment = Alignment.CenterVertically) {
    if (withWords) {
      WidgetText(
        scope,
        scope.snapshot.string("yearPixelsSad"),
        10f,
        colors.contentVariant,
        modifier = GlanceModifier.padding(end = 4.dp),
      )
    }
    Row(verticalAlignment = Alignment.CenterVertically) {
      val swatchSize = if (withWords) 9.dp else 8.dp
      colors.yearMoodColors.forEachIndexed { idx, color ->
        Box(modifier = GlanceModifier.padding(start = if (idx > 0) 3.dp else 0.dp)) {
          Box(modifier = GlanceModifier.size(swatchSize).roundedBackground(color, 2.5.dp)) {}
        }
      }
    }
    if (withWords) {
      WidgetText(
        scope,
        scope.snapshot.string("yearPixelsHappy"),
        10f,
        colors.contentVariant,
        modifier = GlanceModifier.padding(start = 4.dp),
      )
    }
  }
}

@Composable
private fun RowsLayers(scope: WidgetScope, year: Int, bands: IntArray, w: Float, h: Float) {
  val colors = scope.colors
  val layers =
    listOf(
      -1 to colors.futureTrack,
      0 to colors.track,
      1 to colors.yearMoodColors[0],
      2 to colors.yearMoodColors[1],
      3 to colors.yearMoodColors[2],
      4 to colors.yearMoodColors[3],
      5 to colors.yearMoodColors[4],
    )
  Box(modifier = GlanceModifier.fillMaxSize()) {
    layers.forEach { (layer, tint) ->
      val bmp = YearPixelsBitmaps.rowsLayer(scope.context, year, bands, scope.today, w, h, layer) ?: return@forEach
      Image(
        provider = ImageProvider(bmp),
        contentDescription = null,
        modifier = GlanceModifier.fillMaxSize(),
        contentScale = ContentScale.Fit,
        colorFilter = ColorFilter.tint(tint),
      )
    }
  }
}

@Composable
private fun MiniCalendarsLayers(
  scope: WidgetScope,
  year: Int,
  firstWeekday: Int,
  bands: IntArray,
  monthLabels: List<String>,
  w: Float,
  h: Float,
) {
  val colors = scope.colors
  val curMonth = if (year == scope.today.year) scope.today.monthValue else -1
  val pixelLayers =
    listOf(
      -1 to colors.futureTrack,
      0 to colors.track,
      1 to colors.yearMoodColors[0],
      2 to colors.yearMoodColors[1],
      3 to colors.yearMoodColors[2],
      4 to colors.yearMoodColors[3],
      5 to colors.yearMoodColors[4],
    )
  Box(modifier = GlanceModifier.fillMaxSize()) {
    pixelLayers.forEach { (layer, tint) ->
      val bmp =
        YearPixelsBitmaps.miniGridLayer(scope.context, year, firstWeekday, bands, scope.today, w, h, layer)
          ?: return@forEach
      Image(
        provider = ImageProvider(bmp),
        contentDescription = null,
        modifier = GlanceModifier.fillMaxSize(),
        contentScale = ContentScale.Fit,
        colorFilter = ColorFilter.tint(tint),
      )
    }
    YearPixelsBitmaps.miniGridLabels(scope.context, monthLabels, curMonth, w, h, false)?.let { bmp ->
      Image(
        provider = ImageProvider(bmp),
        contentDescription = null,
        modifier = GlanceModifier.fillMaxSize(),
        contentScale = ContentScale.Fit,
        colorFilter = ColorFilter.tint(colors.contentVariant),
      )
    }
    YearPixelsBitmaps.miniGridLabels(scope.context, monthLabels, curMonth, w, h, true)?.let { bmp ->
      Image(
        provider = ImageProvider(bmp),
        contentDescription = null,
        modifier = GlanceModifier.fillMaxSize(),
        contentScale = ContentScale.Fit,
        colorFilter = ColorFilter.tint(colors.accent),
      )
    }
  }
}
