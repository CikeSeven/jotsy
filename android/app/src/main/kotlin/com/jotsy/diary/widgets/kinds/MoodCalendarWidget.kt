package com.jotsy.diary.widgets.kinds

import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.glance.ColorFilter
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.action.clickable
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxHeight
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.text.FontWeight
import androidx.glance.text.TextAlign
import com.jotsy.diary.widgets.JotsyGlanceWidget
import com.jotsy.diary.widgets.WidgetActions
import com.jotsy.diary.widgets.WidgetDates
import com.jotsy.diary.widgets.WidgetFrame
import com.jotsy.diary.widgets.WidgetIcon
import com.jotsy.diary.widgets.WidgetLaunch
import com.jotsy.diary.widgets.WidgetMoodFace
import com.jotsy.diary.widgets.WidgetOverlay
import com.jotsy.diary.widgets.WidgetScope
import com.jotsy.diary.widgets.WidgetShape
import com.jotsy.diary.widgets.WidgetShapeBox
import com.jotsy.diary.widgets.WidgetState
import com.jotsy.diary.widgets.WidgetText
import com.jotsy.diary.widgets.roundedBackground
import es.antonborri.home_widget.HomeWidgetGlanceWidgetReceiver
import java.time.LocalDate
import java.time.format.TextStyle
import java.util.Locale
import org.json.JSONObject

/**
 * 心情月历（Expressive 重设计，见 `MoodCalendar.dc.html`）：
 * - 有心情的日子画成圆底色（五档与应用日历同源），今天画成强调色九瓣饼干，写过日记的打点；
 * - 4×4 大尺寸：顶栏大号月份 + 年份 +“写了 N 天 · 记了 M 次心情”+ 两个中性圆形翻月按钮，
 *   底部加一排五档心情统计条（每档配应用同源心情脸与次数）；
 * - 3×3 / 2×2 / 4×2：简洁表头与完整月历网格。
 */
class MoodCalendarWidget : JotsyGlanceWidget(KIND, setOf(SMALL, MEDIUM, WIDE, LARGE, LARGE_TALL)) {
  override val featureIconKey: String = "calendar"

  @Composable
  override fun Content(scope: WidgetScope) {
    val section = scope.snapshot.section("calendar")
    val offset =
      scope.appWidgetId?.let { WidgetState.monthOffset(scope.context, it) }?.coerceIn(-MONTHS_BACK, 0) ?: 0
    val month = scope.today.withDayOfMonth(1).plusMonths(offset.toLong())
    val data = section?.optJSONObject("months")?.optJSONObject("%04d-%02d".format(Locale.ROOT, month.year, month.monthValue))
    val large = scope.size.width >= LARGE.width && scope.size.height >= LARGE.height
    val compact = scope.size.width < MEDIUM.width || scope.size.height < MEDIUM.height
    val pad = if (large) 14.dp else if (compact) 10.dp else 12.dp
    WidgetFrame(scope, null, padding = pad) {
      Column(modifier = GlanceModifier.fillMaxSize()) {
        Header(scope, month, data, offset, large, compact)
        Spacer(GlanceModifier.height(if (compact) 3.dp else 6.dp))
        Box(modifier = GlanceModifier.fillMaxWidth().defaultWeight()) {
          Grid(scope, month, data, section, large, compact)
        }
        if (large) {
          Spacer(GlanceModifier.height(8.dp))
          MoodSummaryBar(scope, month, data)
        }
      }
    }
  }

  companion object {
    const val KIND = "mood_calendar"
    const val MONTHS_BACK = 2
    val SMALL = DpSize(110.dp, 110.dp)
    val MEDIUM = DpSize(180.dp, 180.dp)
    val WIDE = DpSize(250.dp, 110.dp)
    val LARGE = DpSize(250.dp, 250.dp)
    val LARGE_TALL = DpSize(250.dp, 320.dp)
  }
}

class MoodCalendarWidgetReceiver : HomeWidgetGlanceWidgetReceiver<MoodCalendarWidget>() {
  override val glanceAppWidget = MoodCalendarWidget()
}

@Composable
private fun Header(
  scope: WidgetScope,
  month: LocalDate,
  data: JSONObject?,
  offset: Int,
  large: Boolean,
  compact: Boolean,
) {
  val colors = scope.colors
  val monthName =
    data?.optString("monthName")?.ifEmpty { null }
      ?: month.month.getDisplayName(TextStyle.FULL_STANDALONE, Locale.forLanguageTag(scope.snapshot.locale))
  val title = data?.optString("title")?.ifEmpty { null } ?: "$monthName ${month.year}"
  val openToday =
    WidgetLaunch.action(scope.context, "calendar", mapOf("day" to WidgetDates.key(scope.today)))
  val canBack = offset > -MoodCalendarWidget.MONTHS_BACK
  val canForward = offset < 0

  Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
    if (large) {
      Column(modifier = GlanceModifier.defaultWeight().clickable(openToday)) {
        Row(verticalAlignment = Alignment.Bottom) {
          WidgetText(scope, monthName, 20f, colors.content, FontWeight.Bold)
          Spacer(GlanceModifier.width(6.dp))
          WidgetText(
            scope,
            month.year.toString(),
            13f,
            colors.contentVariant,
            modifier = GlanceModifier.padding(bottom = 2.dp),
          )
        }
        val written = data?.optString("writtenLabel")?.ifEmpty { null }
        val moods = data?.optString("moodCountLabel")?.ifEmpty { null }
        val sub = listOfNotNull(written, moods).joinToString(" · ")
        if (sub.isNotEmpty()) {
          Spacer(GlanceModifier.height(2.dp))
          WidgetText(scope, sub, 11.5f, colors.contentVariant)
        }
      }
      Arrow(scope, "previous", canBack, -1, 32.dp, circled = true)
      Spacer(GlanceModifier.width(6.dp))
      Arrow(scope, "next", canForward, 1, 32.dp, circled = true)
    } else {
      Row(
        modifier = GlanceModifier.defaultWeight().clickable(openToday),
        verticalAlignment = Alignment.CenterVertically,
      ) {
        WidgetText(scope, if (compact) title else monthName, if (compact) 12.5f else 16f, colors.content, FontWeight.Bold)
        if (!compact) {
          data?.optString("writtenLabel")?.ifEmpty { null }?.let {
            Spacer(GlanceModifier.width(8.dp))
            WidgetText(scope, it, 11f, colors.contentVariant)
          }
        }
      }
      Arrow(scope, "previous", canBack, -1, if (compact) 22.dp else 26.dp, circled = false)
      Arrow(scope, "next", canForward, 1, if (compact) 22.dp else 26.dp, circled = false)
    }
  }
}

@Composable
private fun Arrow(
  scope: WidgetScope,
  icon: String,
  enabled: Boolean,
  delta: Int,
  size: Dp,
  circled: Boolean,
) {
  var modifier = GlanceModifier.size(size)
  if (circled) modifier = modifier.roundedBackground(scope.colors.neutralTile, size / 2)
  if (enabled) modifier = modifier.clickable(WidgetActions.shiftMonth(delta))
  Box(modifier = modifier, contentAlignment = Alignment.Center) {
    WidgetIcon(
      scope,
      icon,
      if (circled) 12.dp else 11.dp,
      if (enabled) (if (circled) scope.colors.onNeutralTile else scope.colors.contentVariant) else scope.colors.track,
    )
  }
}

@Composable
private fun Grid(
  scope: WidgetScope,
  month: LocalDate,
  data: JSONObject?,
  section: JSONObject?,
  large: Boolean,
  compact: Boolean,
) {
  val colors = scope.colors
  val firstWeekday = section?.optInt("firstWeekday", 1)?.coerceIn(1, 7) ?: 1
  val names = section?.optJSONArray("weekdays")
  val lead = (month.dayOfWeek.value - firstWeekday + 7) % 7
  val days = month.lengthOfMonth()
  val rows = (lead + days + 6) / 7
  val circleSize =
    when {
      large -> 29.dp
      compact -> 19.dp
      else -> 25.dp
    }
  val numberSize =
    when {
      large -> 12f
      compact -> 9.5f
      else -> 11f
    }

  Column(modifier = GlanceModifier.fillMaxSize()) {
    Row(modifier = GlanceModifier.fillMaxWidth()) {
      for (i in 0 until 7) {
        val weekday = (firstWeekday - 1 + i) % 7
        val name =
          names?.optString(weekday)?.ifEmpty { null }
            ?: java.time.DayOfWeek.of(weekday + 1)
              .getDisplayName(TextStyle.NARROW, Locale.forLanguageTag(scope.snapshot.locale))
        WidgetText(
          scope,
          name,
          if (compact) 8.5f else 10f,
          colors.contentVariant,
          align = TextAlign.Center,
          modifier = GlanceModifier.defaultWeight(),
        )
      }
    }
    Spacer(GlanceModifier.height(2.dp))
    for (row in 0 until rows) {
      Row(modifier = GlanceModifier.fillMaxWidth().defaultWeight()) {
        for (column in 0 until 7) {
          val day = row * 7 + column - lead + 1
          Box(
            modifier = GlanceModifier.defaultWeight().fillMaxHeight(),
            contentAlignment = Alignment.Center,
          ) {
            if (day in 1..days) {
              Cell(scope, month.withDayOfMonth(day), data, circleSize, numberSize, compact)
            }
          }
        }
      }
    }
  }
}

@Composable
private fun Cell(
  scope: WidgetScope,
  date: LocalDate,
  data: JSONObject?,
  circleSize: Dp,
  numberSize: Float,
  compact: Boolean,
) {
  val colors = scope.colors
  val key = WidgetDates.key(date)
  val node = data?.optJSONObject("days")?.optJSONObject(date.dayOfMonth.toString())
  val showMoods = scope.content.optBoolean("moods", true)
  val showWritten = scope.content.optBoolean("written", true)
  val showHoliday = scope.content.optBoolean("holiday", false)
  val stored = node?.takeIf { it.has("b") }?.optInt("b")
  val band = WidgetOverlay.moodBand(scope.overlay, scope.snapshot, key, stored)
  val tile = if (showMoods && band != null && band in 0..4) colors.moodTiles[band] else null
  val written = showWritten && (node?.optInt("w", 0) ?: 0) > 0
  val isToday = date == scope.today
  val isFuture = date.isAfter(scope.today)
  val click = GlanceModifier.clickable(WidgetLaunch.action(scope.context, "calendar", mapOf("day" to key)))

  Box(modifier = click.fillMaxSize(), contentAlignment = Alignment.Center) {
    when {
      isToday -> {
        WidgetShapeBox(scope, WidgetShape.COOKIE9, circleSize + 3.dp, colors.accent) {
          WidgetText(scope, date.dayOfMonth.toString(), numberSize, colors.onAccent, FontWeight.Bold)
        }
      }
      tile != null -> {
        Box(
          modifier = GlanceModifier.size(circleSize).roundedBackground(tile.first, circleSize / 2),
          contentAlignment = Alignment.Center,
        ) {
          Column(horizontalAlignment = Alignment.CenterHorizontally) {
            WidgetText(scope, date.dayOfMonth.toString(), numberSize, tile.second, FontWeight.Medium)
            if (written && !compact) {
              Box(modifier = GlanceModifier.size(3.dp).roundedBackground(tile.second, 1.5.dp)) {}
            }
          }
        }
      }
      else -> {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
          WidgetText(
            scope,
            date.dayOfMonth.toString(),
            numberSize,
            if (isFuture) colors.contentVariant else colors.content,
            FontWeight.Normal,
          )
          if (written) {
            Box(modifier = GlanceModifier.size(if (compact) 2.5.dp else 3.5.dp).roundedBackground(colors.accent, 2.dp)) {}
          }
        }
      }
    }
    if (showHoliday && !compact) {
      node?.optString("h")?.ifEmpty { null }?.let { mark ->
        Box(modifier = GlanceModifier.fillMaxSize(), contentAlignment = Alignment.TopEnd) {
          WidgetText(
            scope,
            mark,
            7f,
            if (node.optBoolean("hw")) colors.contentVariant else colors.accent,
            FontWeight.Bold,
          )
        }
      }
    }
  }
}

/** 4×4 底部的五档心情统计条（中性块胶囊，每档显示圆底心情脸 + 本月次数）。 */
@Composable
private fun MoodSummaryBar(scope: WidgetScope, month: LocalDate, data: JSONObject?) {
  val colors = scope.colors
  val counts = IntArray(5)
  val raw = data?.optJSONArray("moodCounts")
  if (raw != null && raw.length() >= 5) {
    for (i in 0 until 5) counts[i] = raw.optInt(i, 0)
  } else {
    // 兜底：从 days 现场汇总，也兼容乐观更新。
    val days = data?.optJSONObject("days")
    for (d in 1..month.lengthOfMonth()) {
      val date = month.withDayOfMonth(d)
      val stored = days?.optJSONObject(d.toString())?.takeIf { it.has("b") }?.optInt("b")
      val band = WidgetOverlay.moodBand(scope.overlay, scope.snapshot, WidgetDates.key(date), stored)
      if (band != null && band in 0..4) counts[band]++
    }
  }
  Row(
    modifier =
      GlanceModifier.fillMaxWidth()
        .roundedBackground(colors.neutralTile, 16.dp)
        .padding(horizontal = 12.dp, vertical = 7.dp),
    verticalAlignment = Alignment.CenterVertically,
  ) {
    WidgetMoodFace.MOODS.forEachIndexed { index, mood ->
      if (index > 0) Spacer(GlanceModifier.defaultWeight())
      val (tile, onTile) = colors.moodTiles[index]
      Row(verticalAlignment = Alignment.CenterVertically) {
        Box(
          modifier = GlanceModifier.size(22.dp).roundedBackground(tile, 11.dp),
          contentAlignment = Alignment.Center,
        ) {
          Image(
            provider = ImageProvider(WidgetMoodFace.bitmap(scope.context, mood, 13f)),
            contentDescription = scope.snapshot.string("mood_$mood"),
            modifier = GlanceModifier.size(13.dp),
            colorFilter = ColorFilter.tint(onTile),
          )
        }
        Spacer(GlanceModifier.width(4.dp))
        WidgetText(scope, counts[index].toString(), 12f, colors.onNeutralTile, FontWeight.Bold)
      }
    }
  }
}
