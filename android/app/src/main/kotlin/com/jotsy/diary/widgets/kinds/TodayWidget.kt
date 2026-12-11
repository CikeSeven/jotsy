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
import androidx.glance.layout.width
import androidx.glance.text.FontWeight
import com.jotsy.diary.widgets.DisplayText
import com.jotsy.diary.widgets.JotsyGlanceWidget
import com.jotsy.diary.widgets.WidgetDates
import com.jotsy.diary.widgets.WidgetFrame
import com.jotsy.diary.widgets.WidgetLaunch
import com.jotsy.diary.widgets.WidgetScope
import com.jotsy.diary.widgets.WidgetShape
import com.jotsy.diary.widgets.WidgetShapeBox
import com.jotsy.diary.widgets.WidgetText
import com.jotsy.diary.widgets.WidgetWavyBar
import com.jotsy.diary.widgets.roundedBackground
import es.antonborri.home_widget.HomeWidgetGlanceWidgetReceiver

/**
 * 今日小组件（支持 1×1 / 2×1 / 4×1 / 2×2 / 4×2）：
 * - 1×1：76dp 九瓣饼干即组件，内放短星期 + 大号日期；
 * - 2×1 / 4×1：一行全圆角胶囊，左侧 54dp 九瓣饼干，右侧日期与当日字数胶囊；
 * - 2×2：上方 74dp 九瓣饼干 + 月份星期，下方农历/今年进度百分比 + 10dp 波浪进度条；
 * - 4×2：左侧 128dp 九瓣饼干日期徽章，右侧月份/周次眉标、农历、写作状态与五张心情按钮组。
 */
class TodayWidget :
  JotsyGlanceWidget(KIND, setOf(TINY, ROW, ROW_WIDE, SQUARE, SQUARE_ROOMY, TALL, WIDE, WIDE_TALL)) {
  @Composable
  override fun Content(scope: WidgetScope) {
    val day = TodayDay.of(scope)
    val tap = tapAction(scope)
    when {
      scope.size.width < SQUARE.width && scope.size.height < SQUARE.height -> TinyLayout(scope, day, tap)
      scope.size.height < SQUARE.height -> RowLayout(scope, day, tap, scope.size.width >= ROW_WIDE.width)
      scope.size.width >= WIDE.width -> WideLayout(scope, day, tap)
      else -> SquareLayout(scope, day, tap)
    }
  }

  private fun tapAction(scope: WidgetScope): Action =
    when (scope.content.optString("tap", "calendar")) {
      "write" -> WidgetLaunch.action(scope.context, "write")
      "app" -> WidgetLaunch.action(scope.context, "home")
      else -> WidgetLaunch.action(scope.context, "calendar", mapOf("day" to WidgetDates.key(scope.today)))
    }

  companion object {
    const val KIND = "today"
    val TINY = DpSize(40.dp, 40.dp)
    val ROW = DpSize(110.dp, 40.dp)
    val ROW_WIDE = DpSize(250.dp, 40.dp)
    val SQUARE = DpSize(110.dp, 110.dp)
    val TALL = DpSize(110.dp, 170.dp)
    val WIDE = DpSize(250.dp, 110.dp)
    val SQUARE_ROOMY = DpSize(150.dp, 150.dp)
    val WIDE_TALL = DpSize(250.dp, 150.dp)
  }
}

class TodayWidgetReceiver : HomeWidgetGlanceWidgetReceiver<TodayWidget>() {
  override val glanceAppWidget = TodayWidget()
}

@Composable
private fun TinyLayout(scope: WidgetScope, day: TodayDay, tap: Action) {
  val side = minOf(scope.size.width, scope.size.height).coerceIn(52.dp, 76.dp)
  Box(
    modifier = GlanceModifier.fillMaxSize().appWidgetBackground().clickable(tap),
    contentAlignment = Alignment.Center,
  ) {
    WidgetShapeBox(scope, WidgetShape.COOKIE9, side, scope.colors.primaryTile) {
      Column(horizontalAlignment = Alignment.CenterHorizontally) {
        WidgetText(scope, day.weekdayShort, 11f, scope.colors.onPrimaryTile, FontWeight.Medium)
        DisplayText(
          scope,
          day.dayOfMonth,
          if (side >= 68.dp) 30f else 24f,
          scope.colors.onPrimaryTile,
          side - 14.dp,
        )
      }
    }
  }
}

@Composable
private fun RowLayout(scope: WidgetScope, day: TodayDay, tap: Action, wide: Boolean) {
  val colors = scope.colors
  WidgetFrame(scope, tap, padding = 10.dp) {
    Row(modifier = GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
      WidgetShapeBox(scope, WidgetShape.COOKIE9, 54.dp, colors.primaryTile) {
        DisplayText(scope, day.dayOfMonth, 26f, colors.onPrimaryTile, 44.dp)
      }
      Spacer(GlanceModifier.width(if (wide) 12.dp else 9.dp))
      Column(modifier = GlanceModifier.defaultWeight()) {
        if (wide) {
          Row(verticalAlignment = Alignment.CenterVertically) {
            WidgetText(
              scope,
              "${day.weekdayShort} · ${day.monthDay}",
              14.5f,
              colors.content,
              FontWeight.Bold,
            )
            day.holiday?.let {
              Spacer(GlanceModifier.width(6.dp))
              HolidayTag(scope, it)
            }
          }
          val sub = listOfNotNull(day.almanacLine, day.weekLabel.ifEmpty { null }).joinToString(" · ")
          if (sub.isNotEmpty()) {
            Spacer(GlanceModifier.height(2.dp))
            WidgetText(scope, sub, 11.5f, colors.contentVariant)
          }
        } else {
          WidgetText(scope, day.weekday, 13.5f, colors.content, FontWeight.Bold)
          Spacer(GlanceModifier.height(2.dp))
          WidgetText(scope, day.lunarTitle ?: day.monthDay, 11f, colors.contentVariant)
        }
      }
      if (wide) {
        val pillText =
          when {
            day.showWriting && day.wordsShort != null -> day.wordsShort
            day.showYearProgress -> day.yearProgressLabel
            else -> null
          }
        if (pillText != null) {
          Spacer(GlanceModifier.width(8.dp))
          Box(
            modifier =
              GlanceModifier.height(28.dp)
                .roundedBackground(colors.tertiaryTile, 14.dp)
                .padding(horizontal = 11.dp),
            contentAlignment = Alignment.Center,
          ) {
            WidgetText(scope, pillText, 11.5f, colors.onTertiaryTile, FontWeight.Medium)
          }
        }
      }
    }
  }
}

@Composable
private fun SquareLayout(scope: WidgetScope, day: TodayDay, tap: Action) {
  val colors = scope.colors
  val pad = scope.metrics.padding
  val badgeSize = if (minOf(scope.size.width, scope.size.height) >= 150.dp) 74.dp else 62.dp
  WidgetFrame(scope, tap, padding = pad) {
    Column(modifier = GlanceModifier.fillMaxSize()) {
      Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        WidgetShapeBox(scope, WidgetShape.COOKIE9, badgeSize, colors.primaryTile) {
          DisplayText(scope, day.dayOfMonth, if (badgeSize >= 70.dp) 36f else 30f, colors.onPrimaryTile, badgeSize - 10.dp)
        }
        Spacer(GlanceModifier.width(10.dp))
        Column(modifier = GlanceModifier.defaultWeight()) {
          WidgetText(scope, day.month, 13f, colors.content, FontWeight.Bold)
          Spacer(GlanceModifier.height(2.dp))
          WidgetText(scope, day.weekday, 11.5f, colors.contentVariant)
          day.holiday?.let {
            Spacer(GlanceModifier.height(4.dp))
            HolidayTag(scope, it)
          }
        }
      }
      Spacer(GlanceModifier.defaultWeight())
      if (day.showYearProgress) {
        Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
          WidgetText(
            scope,
            day.almanacLine ?: day.writingLabel,
            11f,
            colors.contentVariant,
            modifier = GlanceModifier.defaultWeight(),
          )
          Spacer(GlanceModifier.width(6.dp))
          WidgetText(scope, day.yearProgressLabel, 11f, colors.accent, FontWeight.Medium)
        }
        Spacer(GlanceModifier.height(5.dp))
        WidgetWavyBar(
          scope = scope,
          fraction = day.yearProgress,
          widthDp = (scope.size.width.value - pad.value * 2f).coerceAtLeast(80f),
          heightDp = 10f,
        )
      } else {
        day.almanacLine?.let { WidgetText(scope, it, 11.5f, colors.contentVariant) }
        if (day.showWriting) {
          Spacer(GlanceModifier.height(3.dp))
          WidgetText(scope, day.writingLabel, 11.5f, colors.accent, FontWeight.Medium)
        }
      }
    }
  }
}

@Composable
private fun WideLayout(scope: WidgetScope, day: TodayDay, tap: Action) {
  val colors = scope.colors
  val pad = scope.metrics.padding
  val badgeSize = if (scope.size.height >= 145.dp) 128.dp else 96.dp
  WidgetFrame(scope, tap, padding = pad) {
    Row(modifier = GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
      WidgetShapeBox(scope, WidgetShape.COOKIE9, badgeSize, colors.primaryTile) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
          DisplayText(
            scope,
            day.dayOfMonth,
            if (badgeSize >= 120.dp) 56f else 42f,
            colors.onPrimaryTile,
            badgeSize - 16.dp,
          )
          WidgetText(scope, day.weekday, 12.5f, colors.onPrimaryTile, FontWeight.Medium)
        }
      }
      Spacer(GlanceModifier.width(14.dp))
      Column(modifier = GlanceModifier.defaultWeight()) {
        Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
          val eyebrow = listOfNotNull(day.month.ifEmpty { null }, day.weekLabel.ifEmpty { null }).joinToString(" · ")
          WidgetText(
            scope,
            eyebrow,
            12f,
            colors.accent,
            FontWeight.Medium,
            modifier = GlanceModifier.defaultWeight(),
          )
          day.holiday?.let { HolidayTag(scope, it) }
        }
        Spacer(GlanceModifier.height(3.dp))
        WidgetText(
          scope,
          day.almanacLine ?: day.monthDay,
          17f,
          colors.content,
          FontWeight.Bold,
        )
        val status = day.statusLines().firstOrNull()?.second
        if (status != null) {
          Spacer(GlanceModifier.height(3.dp))
          WidgetText(scope, status, 12f, colors.contentVariant)
        }
        Spacer(GlanceModifier.defaultWeight())
        if (day.showMood) {
          MoodFaces(scope, day.key, day.mood, size = 26.dp, selectedSize = 30.dp)
        } else if (day.showYearProgress) {
          WidgetText(scope, day.yearProgressLabel, 11.5f, colors.accent, FontWeight.Medium)
          Spacer(GlanceModifier.height(4.dp))
          WidgetWavyBar(
            scope = scope,
            fraction = day.yearProgress,
            widthDp = (scope.size.width.value - pad.value * 2f - badgeSize.value - 14f).coerceAtLeast(80f),
            heightDp = 10f,
          )
        }
      }
    }
  }
}

@Composable
private fun HolidayTag(scope: WidgetScope, holiday: TodayDay.Holiday) {
  val colors = scope.colors
  val bg = if (holiday.work) colors.workTag else colors.restTag
  val fg = if (holiday.work) colors.onWorkTag else colors.onRestTag
  Box(
    modifier = GlanceModifier.roundedBackground(bg, 6.dp).padding(horizontal = 5.dp, vertical = 1.dp),
    contentAlignment = Alignment.Center,
  ) {
    WidgetText(scope, holiday.mark, 10f, fg, FontWeight.Bold)
  }
}
