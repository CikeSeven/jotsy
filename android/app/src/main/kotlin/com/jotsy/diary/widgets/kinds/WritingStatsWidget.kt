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
import androidx.glance.layout.fillMaxHeight
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.width
import androidx.glance.text.FontWeight
import androidx.glance.unit.ColorProvider
import com.jotsy.diary.widgets.DisplayText
import com.jotsy.diary.widgets.JotsyGlanceWidget
import com.jotsy.diary.widgets.WidgetBitmaps
import com.jotsy.diary.widgets.WidgetFrame
import com.jotsy.diary.widgets.WidgetIcon
import com.jotsy.diary.widgets.WidgetLaunch
import com.jotsy.diary.widgets.WidgetScope
import com.jotsy.diary.widgets.WidgetShape
import com.jotsy.diary.widgets.WidgetShapeBox
import com.jotsy.diary.widgets.WidgetText
import com.jotsy.diary.widgets.WidgetWavyBar
import com.jotsy.diary.widgets.roundedBackground
import es.antonborri.home_widget.HomeWidgetGlanceWidgetReceiver

/**
 * 写作统计（Expressive 重设计，见 `WritingStats.dc.html`）：
 * 连续天数放进第三容器柔和爆炸形（`BURST`）勋章里；
 * - 2×2：86dp 爆炸形 + 右上“最长”记录 + 底部本月篇数与字数；
 * - 4×2：左侧 112dp 爆炸形 + 右侧近 17 周热力图 + 底部三项计数；
 * - 4×4：顶部 96dp 爆炸形与破纪录倒计时 + 本月目标波浪条 + 近半年热力图 + 底部三色便当统计块。
 */
class WritingStatsWidget :
  JotsyGlanceWidget(KIND, setOf(SQUARE, SQUARE_ROOMY, WIDE, WIDE_TALL, LARGE, LARGE_TALL)) {
  override val featureIconKey: String = "stats"

  @Composable
  override fun Content(scope: WidgetScope) {
    val stats = WritingStats.read(scope) ?: return
    val open = WidgetLaunch.action(scope.context, "explore")
    val showHeatmap = scope.content.optBoolean("heatmap", true)
    val goal = scope.content.optInt("goal", 20)
    when {
      scope.size.height >= LARGE.height -> LargeLayout(scope, stats, showHeatmap, goal, open)
      scope.size.width >= WIDE.width -> WideLayout(scope, stats, showHeatmap, open)
      else -> SquareLayout(scope, stats, open)
    }
  }

  companion object {
    const val KIND = "writing_stats"
    val SQUARE = DpSize(110.dp, 110.dp)
    val WIDE = DpSize(250.dp, 110.dp)
    val LARGE = DpSize(250.dp, 250.dp)
    val SQUARE_ROOMY = DpSize(150.dp, 150.dp)
    val WIDE_TALL = DpSize(250.dp, 150.dp)
    val LARGE_TALL = DpSize(250.dp, 320.dp)
  }
}

class WritingStatsWidgetReceiver : HomeWidgetGlanceWidgetReceiver<WritingStatsWidget>() {
  override val glanceAppWidget = WritingStatsWidget()
}

@Composable
private fun SquareLayout(
  scope: WidgetScope,
  stats: WritingStats,
  open: androidx.glance.action.Action,
) {
  val colors = scope.colors
  val badge = if (minOf(scope.size.width, scope.size.height) >= 150.dp) 84.dp else 68.dp
  WidgetFrame(scope, open, padding = 12.dp) {
    Column(modifier = GlanceModifier.fillMaxSize()) {
      Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
        WidgetShapeBox(scope, WidgetShape.BURST, badge, colors.tertiaryTile) {
          Column(horizontalAlignment = Alignment.CenterHorizontally) {
            WidgetIcon(scope, "streak", 13.dp, colors.onTertiaryTile)
            DisplayText(
              scope,
              stats.streak.toString(),
              if (badge >= 80.dp) 30f else 24f,
              colors.onTertiaryTile,
              badge - 14.dp,
            )
          }
        }
        Spacer(GlanceModifier.defaultWeight())
        Column(horizontalAlignment = Alignment.End, modifier = GlanceModifier.padding(top = 4.dp)) {
          WidgetText(scope, scope.snapshot.string("statsBestLabel"), 10.5f, colors.contentVariant)
          DisplayText(scope, stats.longestStreak.toString(), 18f, colors.content, 52.dp)
        }
      }
      Spacer(GlanceModifier.defaultWeight())
      val unit = scope.snapshot.plural("streakUnit", stats.streak.toLong()).replace(stats.streak.toString(), "").trim()
      WidgetText(scope, unit, 13f, colors.content, FontWeight.Bold)
      Spacer(GlanceModifier.height(2.dp))
      WidgetText(scope, stats.monthSummary, 10.5f, colors.contentVariant)
    }
  }
}

@Composable
private fun WideLayout(
  scope: WidgetScope,
  stats: WritingStats,
  showHeatmap: Boolean,
  open: androidx.glance.action.Action,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  val badge = if (scope.size.height >= 145.dp) 112.dp else 88.dp
  WidgetFrame(scope, open, padding = 12.dp) {
    Row(modifier = GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
      WidgetShapeBox(scope, WidgetShape.BURST, badge, colors.tertiaryTile) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
          WidgetIcon(scope, "streak", 13.dp, colors.onTertiaryTile)
          DisplayText(
            scope,
            stats.streak.toString(),
            if (badge >= 108.dp) 38f else 30f,
            colors.onTertiaryTile,
            badge - 16.dp,
          )
          val unit = snap.plural("glanceStreakUnit", stats.streak.toLong()).replace(stats.streak.toString(), "").trim()
          WidgetText(scope, unit, 10.5f, colors.onTertiaryTile, FontWeight.Medium)
        }
      }
      Spacer(GlanceModifier.width(12.dp))
      Column(modifier = GlanceModifier.defaultWeight().fillMaxHeight()) {
        val weeks = 16
        Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
          WidgetText(
            scope,
            snap.string("statsTitle"),
            12f,
            colors.accent,
            FontWeight.Medium,
            modifier = GlanceModifier.defaultWeight(),
          )
          if (showHeatmap) {
            WidgetText(scope, snap.plural("recentWeeks", weeks.toLong()), 10.5f, colors.contentVariant)
          }
        }
        if (showHeatmap) {
          Spacer(GlanceModifier.height(6.dp))
          Heatmap(scope, stats, weeks = weeks, cellDp = 7.2f, gapDp = 2.4f)
        }
        Spacer(GlanceModifier.defaultWeight())
        Row(modifier = GlanceModifier.fillMaxWidth()) {
          MiniStat(scope, stats.monthEntries, snap.string("statsMonthShort"), GlanceModifier.defaultWeight())
          MiniStat(scope, stats.monthWords, snap.string("statsMonthWordsShort"), GlanceModifier.defaultWeight())
          MiniStat(scope, stats.yearEntries, snap.string("statsYearShort"), GlanceModifier.defaultWeight())
        }
      }
    }
  }
}

@Composable
private fun LargeLayout(
  scope: WidgetScope,
  stats: WritingStats,
  showHeatmap: Boolean,
  goal: Int,
  open: androidx.glance.action.Action,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  val innerW = (scope.size.width.value - 28f).coerceAtLeast(180f)
  WidgetFrame(scope, open, padding = 14.dp) {
    Column(modifier = GlanceModifier.fillMaxSize()) {
      Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        WidgetShapeBox(scope, WidgetShape.BURST, 94.dp, colors.tertiaryTile) {
          Column(horizontalAlignment = Alignment.CenterHorizontally) {
            WidgetIcon(scope, "streak", 13.dp, colors.onTertiaryTile)
            DisplayText(scope, stats.streak.toString(), 34f, colors.onTertiaryTile, 78.dp)
          }
        }
        Spacer(GlanceModifier.width(14.dp))
        Column(modifier = GlanceModifier.defaultWeight()) {
          WidgetText(
            scope,
            snap.plural("streakHeading", stats.streak.toLong()),
            20f,
            colors.content,
            FontWeight.Bold,
          )
          Spacer(GlanceModifier.height(4.dp))
          val recordText =
            if (stats.streak >= stats.longestStreak && stats.streak > 0) {
              snap.string("statsRecordNew")
            } else {
              val need = (stats.longestStreak - stats.streak + 1).coerceAtLeast(1)
              snap.format("statsRecordBeat", stats.longestStreak, need)
            }
          WidgetText(scope, recordText, 11.5f, colors.contentVariant, maxLines = 2)
        }
      }
      if (goal > 0) {
        Spacer(GlanceModifier.height(10.dp))
        Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
          WidgetText(
            scope,
            snap.string("statsMonthlyGoal"),
            12f,
            colors.content,
            FontWeight.Bold,
            modifier = GlanceModifier.defaultWeight(),
          )
          WidgetText(
            scope,
            snap.format("statsGoalProgress", stats.monthEntriesCount, goal),
            12f,
            colors.accent,
            FontWeight.Medium,
          )
        }
        Spacer(GlanceModifier.height(4.dp))
        WidgetWavyBar(
          scope = scope,
          fraction = (stats.monthEntriesCount.toFloat() / goal).coerceIn(0f, 1f),
          widthDp = innerW,
          heightDp = 12f,
        )
      }
      if (showHeatmap) {
        Spacer(GlanceModifier.height(10.dp))
        Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
          WidgetText(
            scope,
            snap.string("statsHalfYear"),
            11.5f,
            colors.contentVariant,
            FontWeight.Medium,
            modifier = GlanceModifier.defaultWeight(),
          )
          if (stats.halfYearRange.isNotEmpty()) {
            WidgetText(scope, stats.halfYearRange, 11f, colors.contentVariant)
          }
        }
        Spacer(GlanceModifier.height(5.dp))
        Heatmap(scope, stats, weeks = 24, cellDp = 8.8f, gapDp = 2.6f)
      }
      Spacer(GlanceModifier.defaultWeight())
      Row(modifier = GlanceModifier.fillMaxWidth().height(64.dp)) {
        BentoStatTile(
          scope,
          stats.monthEntries,
          snap.string("statsMonthEntries"),
          colors.primaryTile,
          colors.onPrimaryTile,
          GlanceModifier.defaultWeight().fillMaxHeight(),
        )
        Spacer(GlanceModifier.width(8.dp))
        BentoStatTile(
          scope,
          stats.monthWords,
          snap.string("statsMonthWords"),
          colors.secondaryTile,
          colors.onSecondaryTile,
          GlanceModifier.defaultWeight().fillMaxHeight(),
        )
        Spacer(GlanceModifier.width(8.dp))
        BentoStatTile(
          scope,
          stats.yearEntries,
          snap.string("statsYearEntries"),
          colors.neutralTile,
          colors.onNeutralTile,
          GlanceModifier.defaultWeight().fillMaxHeight(),
        )
      }
    }
  }
}

@Composable
private fun Heatmap(scope: WidgetScope, stats: WritingStats, weeks: Int, cellDp: Float, gapDp: Float) {
  val levels = stats.heatLevels(scope.today, weeks)
  val trackBmp = WidgetBitmaps.heatmap(scope.context, levels, weeks, cellDp, gapDp, track = true)
  val levelBmp = WidgetBitmaps.heatmap(scope.context, levels, weeks, cellDp, gapDp, track = false)
  val h = (7 * cellDp + 6 * gapDp).dp
  Box(modifier = GlanceModifier.fillMaxWidth().height(h)) {
    Image(
      provider = ImageProvider(trackBmp),
      contentDescription = null,
      modifier = GlanceModifier.fillMaxSize(),
      contentScale = ContentScale.Fit,
      colorFilter = ColorFilter.tint(scope.colors.track),
    )
    Image(
      provider = ImageProvider(levelBmp),
      contentDescription = null,
      modifier = GlanceModifier.fillMaxSize(),
      contentScale = ContentScale.Fit,
      colorFilter = ColorFilter.tint(scope.colors.accent),
    )
  }
}

@Composable
private fun MiniStat(scope: WidgetScope, value: String, label: String, modifier: GlanceModifier) {
  Column(modifier = modifier) {
    WidgetText(scope, value, 14.5f, scope.colors.content, FontWeight.Bold)
    WidgetText(scope, label, 10f, scope.colors.contentVariant)
  }
}

@Composable
private fun BentoStatTile(
  scope: WidgetScope,
  value: String,
  label: String,
  bg: ColorProvider,
  fg: ColorProvider,
  modifier: GlanceModifier,
) {
  Column(
    modifier = modifier.roundedBackground(bg, 16.dp).padding(horizontal = 10.dp, vertical = 8.dp),
    verticalAlignment = Alignment.CenterVertically,
  ) {
    DisplayText(scope, value, 20f, fg, 82.dp)
    Spacer(GlanceModifier.height(2.dp))
    WidgetText(scope, label, 10.5f, fg, FontWeight.Medium)
  }
}
