package com.jotsy.diary.widgets.kinds

import androidx.compose.runtime.Composable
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
import com.jotsy.diary.widgets.WidgetMoodFace
import com.jotsy.diary.widgets.WidgetOverlay
import com.jotsy.diary.widgets.WidgetScope
import com.jotsy.diary.widgets.WidgetShape
import com.jotsy.diary.widgets.WidgetShapeBox
import com.jotsy.diary.widgets.WidgetText
import com.jotsy.diary.widgets.roundedBackground
import es.antonborri.home_widget.HomeWidgetGlanceWidgetReceiver
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.format.TextStyle
import java.util.Locale

/**
 * 本周（新增，见 `Week.dc.html`）：
 * 一周七天一眼看完：每天的字数纵向胶囊柱、星期名与心情脸圆徽章，今天是强调色九瓣饼干。
 * 点某一天打开日历的那一天；数据与心情月历同源（快照 `calendar` 一节）。
 */
class WeekWidget : JotsyGlanceWidget(KIND, setOf(ROW_WIDE, WIDE, WIDE_TALL)) {
  override val featureIconKey: String = "calendar"

  @Composable
  override fun Content(scope: WidgetScope) {
    val section = scope.snapshot.section("calendar")
    val firstWeekday = section?.optInt("firstWeekday", 1)?.coerceIn(1, 7) ?: 1
    val offset = (scope.today.dayOfWeek.value - firstWeekday + 7) % 7
    val start = scope.today.minusDays(offset.toLong())
    val weekdayNames = section?.optJSONArray("weekdays")
    val months = section?.optJSONObject("months")
    val locale = Locale.forLanguageTag(scope.snapshot.locale)

    val days =
      (0 until 7).map { i ->
        val date = start.plusDays(i.toLong())
        val key = WidgetDates.key(date)
        val monthKey = "%04d-%02d".format(Locale.ROOT, date.year, date.monthValue)
        val node = months?.optJSONObject(monthKey)?.optJSONObject("days")?.optJSONObject(date.dayOfMonth.toString())
        val stored = node?.takeIf { it.has("b") }?.optInt("b")
        val band = WidgetOverlay.moodBand(scope.overlay, scope.snapshot, key, stored)
        val written = (node?.optInt("w", 0) ?: 0) > 0
        val words = node?.optInt("wc", 0) ?: 0
        val dowIdx = date.dayOfWeek.value - 1
        val dowName =
          weekdayNames?.optString(dowIdx)?.ifEmpty { null }
            ?: DayOfWeek.of(dowIdx + 1).getDisplayName(TextStyle.NARROW, locale)
        WeekDayItem(date, key, dowName, band, written, words, date == scope.today)
      }

    val showMoods = scope.content.optBoolean("moods", true)
    val showWords = scope.content.optBoolean("words", true)
    if (scope.size.height < WIDE.height) {
      PillWeekLayout(scope, days, showMoods)
    } else {
      WideWeekLayout(scope, days, showMoods, showWords)
    }
  }

  companion object {
    const val KIND = "week"
    val ROW_WIDE = DpSize(250.dp, 40.dp)
    val WIDE = DpSize(250.dp, 110.dp)
    val WIDE_TALL = DpSize(250.dp, 150.dp)
  }
}

class WeekWidgetReceiver : HomeWidgetGlanceWidgetReceiver<WeekWidget>() {
  override val glanceAppWidget = WeekWidget()
}

private class WeekDayItem(
  val date: LocalDate,
  val key: String,
  val weekday: String,
  val band: Int?,
  val written: Boolean,
  val words: Int,
  val isToday: Boolean,
)

@Composable
private fun PillWeekLayout(scope: WidgetScope, days: List<WeekDayItem>, showMoods: Boolean) {
  val colors = scope.colors
  WidgetFrame(scope, null, padding = 10.dp) {
    Row(modifier = GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
      days.forEach { item ->
        Column(
          modifier =
            GlanceModifier.defaultWeight()
              .clickable(WidgetLaunch.action(scope.context, "calendar", mapOf("day" to item.key))),
          horizontalAlignment = Alignment.CenterHorizontally,
        ) {
          WidgetText(
            scope,
            item.weekday,
            10f,
            if (item.isToday) colors.accent else colors.contentVariant,
            if (item.isToday) FontWeight.Bold else FontWeight.Normal,
          )
          Spacer(GlanceModifier.height(4.dp))
          DayBadge(scope, item, showMoods, size = 30.dp)
        }
      }
    }
  }
}

@Composable
private fun WideWeekLayout(
  scope: WidgetScope,
  days: List<WeekDayItem>,
  showMoods: Boolean,
  showWords: Boolean,
) {
  val colors = scope.colors
  val todayDay = TodayDay.of(scope)
  val writtenDays = days.count { it.written }
  val maxWords = maxOf(1, days.maxOf { it.words })
  val barMax = if (scope.size.height >= 145.dp) 44f else 28f

  WidgetFrame(scope, null, padding = 12.dp) {
    Column(modifier = GlanceModifier.fillMaxSize()) {
      Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        WidgetText(scope, todayDay.weekLabel, 14.5f, colors.content, FontWeight.Bold)
        if (todayDay.weekRange.isNotEmpty()) {
          Spacer(GlanceModifier.width(7.dp))
          WidgetText(
            scope,
            todayDay.weekRange,
            11.5f,
            colors.contentVariant,
            modifier = GlanceModifier.defaultWeight(),
          )
        } else {
          Spacer(GlanceModifier.defaultWeight())
        }
        Box(
          modifier =
            GlanceModifier.height(24.dp)
              .roundedBackground(colors.primaryTile, 12.dp)
              .padding(horizontal = 10.dp),
          contentAlignment = Alignment.Center,
        ) {
          WidgetText(
            scope,
            scope.snapshot.plural("weekWrittenDays", writtenDays.toLong()),
            11f,
            colors.onPrimaryTile,
            FontWeight.Bold,
          )
        }
      }
      Spacer(GlanceModifier.defaultWeight())
      Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.Bottom) {
        days.forEach { item ->
          Column(
            modifier =
              GlanceModifier.defaultWeight()
                .clickable(WidgetLaunch.action(scope.context, "calendar", mapOf("day" to item.key))),
            horizontalAlignment = Alignment.CenterHorizontally,
          ) {
            if (showWords) {
              val h =
                if (item.words > 0) (8f + (barMax - 8f) * item.words / maxWords).coerceIn(8f, barMax)
                else 6f
              Box(
                modifier = GlanceModifier.height(barMax.dp).fillMaxWidth(),
                contentAlignment = Alignment.BottomCenter,
              ) {
                Box(
                  modifier =
                    GlanceModifier.width(15.dp)
                      .height(h.dp)
                      .roundedBackground(if (item.words > 0) colors.accent else colors.track, 7.5.dp),
                ) {}
              }
              Spacer(GlanceModifier.height(5.dp))
            }
            WidgetText(
              scope,
              item.weekday,
              10.5f,
              if (item.isToday) colors.accent else colors.contentVariant,
              if (item.isToday) FontWeight.Bold else FontWeight.Normal,
            )
            Spacer(GlanceModifier.height(4.dp))
            DayBadge(scope, item, showMoods, size = 32.dp)
          }
        }
      }
    }
  }
}

@Composable
private fun DayBadge(
  scope: WidgetScope,
  item: WeekDayItem,
  showMoods: Boolean,
  size: androidx.compose.ui.unit.Dp,
) {
  val colors = scope.colors
  val moodBand = if (showMoods) item.band?.takeIf { it in 0..4 } else null
  when {
    item.isToday -> {
      WidgetShapeBox(scope, WidgetShape.COOKIE9, size + 2.dp, colors.accent) {
        if (moodBand != null) {
          Image(
            provider = ImageProvider(WidgetMoodFace.bitmap(scope.context, WidgetMoodFace.MOODS[moodBand], 16f)),
            contentDescription = null,
            modifier = GlanceModifier.size(16.dp),
            colorFilter = ColorFilter.tint(colors.onAccent),
          )
        } else {
          WidgetText(scope, item.date.dayOfMonth.toString(), 12f, colors.onAccent, FontWeight.Bold)
        }
      }
    }
    moodBand != null -> {
      val (tile, onTile) = colors.moodTiles[moodBand]
      Box(
        modifier = GlanceModifier.size(size).roundedBackground(tile, size / 2),
        contentAlignment = Alignment.Center,
      ) {
        Image(
          provider = ImageProvider(WidgetMoodFace.bitmap(scope.context, WidgetMoodFace.MOODS[moodBand], 16f)),
          contentDescription = null,
          modifier = GlanceModifier.size(16.dp),
          colorFilter = ColorFilter.tint(onTile),
        )
      }
    }
    else -> {
      Box(
        modifier = GlanceModifier.size(size).roundedBackground(colors.neutralTile, size / 2),
        contentAlignment = Alignment.Center,
      ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
          WidgetText(
            scope,
            item.date.dayOfMonth.toString(),
            11f,
            if (item.date.isAfter(scope.today)) colors.contentVariant else colors.onNeutralTile,
            FontWeight.Medium,
          )
          if (item.written) {
            Box(modifier = GlanceModifier.size(3.dp).roundedBackground(colors.accent, 1.5.dp)) {}
          }
        }
      }
    }
  }
}
