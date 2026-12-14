package com.jotsy.diary.widgets.kinds

import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.glance.GlanceModifier
import androidx.glance.action.Action
import androidx.glance.action.clickable
import androidx.glance.appwidget.appWidgetBackground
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
import androidx.glance.text.TextAlign
import com.jotsy.diary.widgets.DisplayText
import com.jotsy.diary.widgets.JotsyGlanceWidget
import com.jotsy.diary.widgets.WidgetFrame
import com.jotsy.diary.widgets.WidgetLaunch
import com.jotsy.diary.widgets.WidgetScope
import com.jotsy.diary.widgets.WidgetShape
import com.jotsy.diary.widgets.WidgetShapeBox
import com.jotsy.diary.widgets.WidgetText
import com.jotsy.diary.widgets.WidgetWavyBar
import com.jotsy.diary.widgets.WidgetWavyRing
import com.jotsy.diary.widgets.roundedBackground
import es.antonborri.home_widget.HomeWidgetGlanceWidgetReceiver
import java.util.Locale
import kotlin.math.roundToInt

/**
 * 时光进度（支持 1×1 / 2×1 / 4×1 / 2×2 / 4×2）：
 * 纯本机时钟实时计算，应用锁开启时照常显示。
 * - 1×1：圆形波浪环 + 百分比 + 时间段；
 * - 2×1：胶囊，顶部时间段 + 百分比，下方全宽波浪进度条；
 * - 4×1：一行全圆角胶囊，左侧 30sp 强调色百分比 + 中部说明 + 右侧波浪线；
 * - 2×2：太阳形状主容器徽章（大号百分比）+ 年份/时间段 + 12dp 波浪线 + 剩余天数与周次；
 * - 4×2：今天、本周、本月、今年四条 12dp 波浪进度线并排。
 */
class TimeProgressWidget :
  JotsyGlanceWidget(KIND, setOf(TINY, ROW, ROW_WIDE, SQUARE, SQUARE_ROOMY, WIDE, WIDE_TALL)) {
  override val featureIconKey: String = "hourglass"

  @Composable
  override fun Content(scope: WidgetScope) {
    val firstWeekday = scope.snapshot.section("calendar")?.optInt("firstWeekday", 1)?.coerceIn(1, 7) ?: 1
    val periods = computePeriods(scope, firstWeekday)
    val chosenKey = scope.content.optString("period", "year")
    val focused = periods.firstOrNull { it.key == chosenKey } ?: periods.last()
    val day = TodayDay.of(scope)
    val open = WidgetLaunch.action(scope.context, "home")

    when {
      scope.size.width < SQUARE.width && scope.size.height < SQUARE.height ->
        TinyTimeLayout(scope, focused, open)
      scope.size.height < SQUARE.height && scope.size.width < ROW_WIDE.width ->
        CompactPillTimeLayout(scope, focused, open)
      scope.size.height < SQUARE.height ->
        PillTimeLayout(scope, focused, open)
      scope.size.width >= WIDE.width ->
        WideTimeLayout(scope, day, periods, open)
      else ->
        SquareTimeLayout(scope, day, focused, open)
    }
  }

  companion object {
    const val KIND = "time_progress"
    val TINY = DpSize(40.dp, 40.dp)
    val ROW = DpSize(110.dp, 40.dp)
    val ROW_WIDE = DpSize(250.dp, 40.dp)
    val SQUARE = DpSize(110.dp, 110.dp)
    val SQUARE_ROOMY = DpSize(150.dp, 150.dp)
    val WIDE = DpSize(250.dp, 110.dp)
    val WIDE_TALL = DpSize(250.dp, 150.dp)
  }
}

class TimeProgressWidgetReceiver : HomeWidgetGlanceWidgetReceiver<TimeProgressWidget>() {
  override val glanceAppWidget = TimeProgressWidget()
}

private class TimePeriodInfo(
  val key: String,
  val rowLabel: String,
  val heading: String,
  val fraction: Float,
  val leftLabel: String,
) {
  val percent: Int get() = (fraction * 100f).roundToInt().coerceIn(0, 100)
}

private fun computePeriods(scope: WidgetScope, firstWeekday: Int): List<TimePeriodInfo> {
  val now = scope.now
  val today = scope.today
  val snap = scope.snapshot

  val startHour = snap.diaryDayStartHour
  val logicalHour = (now.hour - startHour + 24) % 24
  val dayFrac = (logicalHour * 60 + now.minute) / 1440f
  val hoursLeft = (24 - logicalHour).coerceAtLeast(1)

  val daysIntoWeek = (today.dayOfWeek.value - firstWeekday + 7) % 7
  val weekFrac = (daysIntoWeek + dayFrac) / 7f
  val weekDaysLeft = (6 - daysIntoWeek).coerceAtLeast(0)

  val monthLen = today.lengthOfMonth()
  val monthFrac = (today.dayOfMonth - 1 + dayFrac) / monthLen
  val monthDaysLeft = (monthLen - today.dayOfMonth).coerceAtLeast(0)

  val yearLen = today.lengthOfYear()
  val yearFrac = (today.dayOfYear - 1 + dayFrac) / yearLen
  val yearDaysLeft = (yearLen - today.dayOfYear).coerceAtLeast(0)

  return listOf(
    TimePeriodInfo(
      key = "day",
      rowLabel = snap.string("timeDay"),
      heading = snap.string("timeDay"),
      fraction = dayFrac.coerceIn(0f, 1f),
      leftLabel = snap.plural("timeHoursLeft", hoursLeft.toLong()),
    ),
    TimePeriodInfo(
      key = "week",
      rowLabel = snap.string("timeWeek"),
      heading = snap.string("timeWeek"),
      fraction = weekFrac.coerceIn(0f, 1f),
      leftLabel = snap.plural("timeDaysLeft", weekDaysLeft.toLong()),
    ),
    TimePeriodInfo(
      key = "month",
      rowLabel = snap.string("timeMonth"),
      heading = snap.string("timeMonth"),
      fraction = monthFrac.coerceIn(0f, 1f),
      leftLabel = snap.plural("timeDaysLeft", monthDaysLeft.toLong()),
    ),
    TimePeriodInfo(
      key = "year",
      rowLabel = snap.string("timeYear"),
      heading = today.year.toString(),
      fraction = yearFrac.coerceIn(0f, 1f),
      leftLabel = snap.plural("timeDaysLeft", yearDaysLeft.toLong()),
    ),
  )
}

@Composable
private fun TinyTimeLayout(scope: WidgetScope, info: TimePeriodInfo, open: Action) {
  val colors = scope.colors
  val side = minOf(scope.size.width, scope.size.height).coerceIn(52.dp, 76.dp)
  var circleMod = GlanceModifier.size(side).appWidgetBackground().clickable(open)
  colors.background?.let { circleMod = circleMod.roundedBackground(it, side / 2) }
  Box(modifier = GlanceModifier.fillMaxSize(), contentAlignment = Alignment.Center) {
    Box(modifier = circleMod, contentAlignment = Alignment.Center) {
      WidgetWavyRing(
        scope = scope,
        fraction = info.fraction,
        size = side,
        radiusUnits = 38f,
        ampUnits = 2.4f,
        waves = 12,
        strokeUnits = 8f,
      ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
          DisplayText(scope, "${info.percent}%", 17f, colors.content, side - 18.dp)
          WidgetText(scope, info.rowLabel, 10f, colors.contentVariant, FontWeight.Medium)
        }
      }
    }
  }
}

@Composable
private fun CompactPillTimeLayout(scope: WidgetScope, info: TimePeriodInfo, open: Action) {
  val colors = scope.colors
  val barW = (scope.size.width.value - 36f).coerceAtLeast(80f)
  WidgetFrame(scope, open, padding = 10.dp) {
    Column(
      modifier = GlanceModifier.fillMaxSize().padding(horizontal = 6.dp),
      verticalAlignment = Alignment.CenterVertically,
    ) {
      Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        WidgetText(
          scope,
          info.rowLabel,
          11.5f,
          colors.accent,
          FontWeight.Medium,
          modifier = GlanceModifier.defaultWeight(),
        )
        DisplayText(scope, "${info.percent}%", 18f, colors.content, 56.dp)
      }
      Spacer(GlanceModifier.height(6.dp))
      WidgetWavyBar(scope, info.fraction, widthDp = barW, heightDp = 10f)
    }
  }
}

@Composable
private fun WideTimeLayout(
  scope: WidgetScope,
  day: TodayDay,
  periods: List<TimePeriodInfo>,
  open: Action,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  val clock = String.format(Locale.ROOT, "%02d:%02d", scope.now.hour, scope.now.minute)
  val barW = (scope.size.width.value - 24f - 42f - 40f - 16f).coerceAtLeast(80f)

  WidgetFrame(scope, open, padding = 12.dp) {
    Column(modifier = GlanceModifier.fillMaxSize()) {
      Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        WidgetText(
          scope,
          snap.string("timeProgressTitle"),
          14f,
          colors.content,
          FontWeight.Bold,
          modifier = GlanceModifier.defaultWeight(),
        )
        WidgetText(scope, "${day.monthDay} ${day.weekdayShort} $clock", 11.5f, colors.contentVariant)
      }
      Spacer(GlanceModifier.height(6.dp))
      periods.forEach { p ->
        Row(
          modifier = GlanceModifier.fillMaxWidth().defaultWeight(),
          verticalAlignment = Alignment.CenterVertically,
        ) {
          WidgetText(scope, p.rowLabel, 12f, colors.content, FontWeight.Medium, modifier = GlanceModifier.width(42.dp))
          Spacer(GlanceModifier.width(8.dp))
          WidgetWavyBar(scope, p.fraction, widthDp = barW, heightDp = 12f, modifier = GlanceModifier.defaultWeight())
          Spacer(GlanceModifier.width(8.dp))
          WidgetText(
            scope,
            "${p.percent}%",
            12f,
            colors.accent,
            FontWeight.Bold,
            align = TextAlign.End,
            modifier = GlanceModifier.width(40.dp),
          )
        }
      }
    }
  }
}

@Composable
private fun SquareTimeLayout(
  scope: WidgetScope,
  day: TodayDay,
  info: TimePeriodInfo,
  open: Action,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  val badge = if (minOf(scope.size.width, scope.size.height) >= 150.dp) 76.dp else 64.dp
  val barW = (scope.size.width.value - 24f).coerceAtLeast(80f)
  WidgetFrame(scope, open, padding = 12.dp) {
    Column(modifier = GlanceModifier.fillMaxSize()) {
      Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        WidgetShapeBox(scope, WidgetShape.SUNNY, badge, colors.primaryTile) {
          DisplayText(scope, "${info.percent}%", if (badge >= 72.dp) 22f else 18f, colors.onPrimaryTile, badge - 12.dp)
        }
        Spacer(GlanceModifier.width(10.dp))
        Column(modifier = GlanceModifier.defaultWeight()) {
          WidgetText(scope, info.heading, 17f, colors.content, FontWeight.Bold)
          Spacer(GlanceModifier.height(2.dp))
          WidgetText(scope, snap.string("timePassed"), 11.5f, colors.contentVariant)
        }
      }
      Spacer(GlanceModifier.defaultWeight())
      WidgetWavyBar(scope, info.fraction, widthDp = barW, heightDp = 12f)
      Spacer(GlanceModifier.height(6.dp))
      val footer = listOfNotNull(info.leftLabel, day.weekLabel.ifEmpty { null }).joinToString(" · ")
      WidgetText(scope, footer, 11f, colors.contentVariant)
    }
  }
}

@Composable
private fun PillTimeLayout(
  scope: WidgetScope,
  info: TimePeriodInfo,
  open: Action,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  WidgetFrame(scope, open, padding = 12.dp) {
    Row(modifier = GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
      DisplayText(scope, "${info.percent}%", 30f, colors.accent, 82.dp)
      Spacer(GlanceModifier.width(12.dp))
      Column(modifier = GlanceModifier.defaultWeight()) {
        WidgetText(scope, snap.format("timePassedLabel", info.heading), 13.5f, colors.content, FontWeight.Bold)
        Spacer(GlanceModifier.height(2.dp))
        WidgetText(scope, info.leftLabel, 11f, colors.contentVariant)
      }
      Spacer(GlanceModifier.width(10.dp))
      WidgetWavyBar(
        scope,
        info.fraction,
        widthDp = 96f,
        heightDp = 12f,
        modifier = GlanceModifier.width(96.dp),
      )
    }
  }
}
