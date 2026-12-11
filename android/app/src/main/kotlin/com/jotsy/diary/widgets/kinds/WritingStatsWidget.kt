package com.jotsy.diary.widgets.kinds

import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.glance.ColorFilter
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.action.Action
import androidx.glance.action.clickable
import androidx.glance.appwidget.appWidgetBackground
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
import androidx.glance.semantics.contentDescription
import androidx.glance.semantics.semantics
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
 * 写作统计（支持 1×1 / 2×1 / 4×1 / 2×2 / 4×2 / 4×4 与 7 种可选主数字）：
 * - 1×1：爆炸形勋章即组件，含图标、紧凑主数字与单位；
 * - 2×1：全圆角胶囊，短数字放左爆炸形内、长数字放右栏；
 * - 4×1：全圆角胶囊，左侧连续天数爆炸形 + 右侧三项计数（第三项随主数字不重复）；
 * - 2×2：短数字用大爆炸形，长数字用左上图标爆炸形 + 底部大号数字；
 * - 4×2：左侧连续天数爆炸形 + 右侧近 16 周热力图 + 底部三项计数；
 * - 4×4：顶部连续天数与破纪录倒计时 + 本月目标波浪条 + 近半年热力图 + 底部三色便当块。
 */
class WritingStatsWidget :
  JotsyGlanceWidget(
    KIND,
    setOf(TINY, ROW, ROW_WIDE, SQUARE, SQUARE_ROOMY, WIDE, WIDE_TALL, LARGE, LARGE_TALL),
  ) {
  override val featureIconKey: String = "stats"

  @Composable
  override fun Content(scope: WidgetScope) {
    val stats = WritingStats.read(scope) ?: return
    val open = WidgetLaunch.action(scope.context, "explore")
    val showHeatmap = scope.content.optBoolean("heatmap", true)
    val goal = scope.content.optInt("goal", 20)
    val primary = stats.primary(scope)
    when {
      scope.size.width < SQUARE.width && scope.size.height < SQUARE.height ->
        TinyLayout(scope, primary, open)
      scope.size.height < SQUARE.height ->
        if (scope.size.width >= ROW_WIDE.width) {
          PillWideLayout(scope, stats, open)
        } else {
          PillCompactLayout(scope, primary, open)
        }
      scope.size.height >= LARGE.height -> LargeLayout(scope, stats, showHeatmap, goal, open)
      scope.size.width >= WIDE.width -> WideLayout(scope, stats, showHeatmap, open)
      else -> SquareLayout(scope, stats, primary, open)
    }
  }

  companion object {
    const val KIND = "writing_stats"
    val TINY = DpSize(40.dp, 40.dp)
    val ROW = DpSize(110.dp, 40.dp)
    val ROW_WIDE = DpSize(250.dp, 40.dp)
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
private fun TinyLayout(scope: WidgetScope, primary: PrimaryStatInfo, open: Action) {
  val colors = scope.colors
  val side = (minOf(scope.size.width, scope.size.height) - 2.dp).coerceAtLeast(52.dp)
  val numSize =
    when {
      primary.compactValue.length >= 5 -> 15.5f
      primary.compactValue.length >= 4 -> 20f
      else -> 26f
    }
  Box(
    modifier =
      GlanceModifier.fillMaxSize()
        .appWidgetBackground()
        .clickable(open)
        .semantics { contentDescription = "${primary.title} ${primary.displayValue}" },
    contentAlignment = Alignment.Center,
  ) {
    WidgetShapeBox(scope, WidgetShape.BURST, side, colors.tertiaryTile) {
      Column(horizontalAlignment = Alignment.CenterHorizontally) {
        WidgetIcon(scope, primary.icon, 11.dp, colors.onTertiaryTile)
        Spacer(GlanceModifier.height(1.dp))
        DisplayText(scope, primary.compactValue, numSize, colors.onTertiaryTile, side - 14.dp)
        WidgetText(scope, primary.unitShort, 9.5f, colors.onTertiaryTile, FontWeight.Medium)
      }
    }
  }
}

@Composable
private fun PillCompactLayout(scope: WidgetScope, primary: PrimaryStatInfo, open: Action) {
  val colors = scope.colors
  WidgetFrame(scope, open, padding = 10.dp) {
    Row(modifier = GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
      WidgetShapeBox(scope, WidgetShape.BURST, 54.dp, colors.tertiaryTile) {
        if (primary.fitsInBadge) {
          Column(horizontalAlignment = Alignment.CenterHorizontally) {
            WidgetIcon(scope, primary.icon, 9.dp, colors.onTertiaryTile)
            val sp = if (primary.displayValue.length >= 3) 18f else 22f
            DisplayText(scope, primary.displayValue, sp, colors.onTertiaryTile, 44.dp)
          }
        } else {
          WidgetIcon(scope, primary.icon, 18.dp, colors.onTertiaryTile)
        }
      }
      Spacer(GlanceModifier.width(10.dp))
      Column(modifier = GlanceModifier.defaultWeight()) {
        if (primary.fitsInBadge) {
          WidgetText(scope, primary.title, 14.5f, colors.content, FontWeight.Bold)
          Spacer(GlanceModifier.height(2.dp))
          WidgetText(scope, primary.subtitle, 11f, colors.contentVariant)
        } else {
          DisplayText(scope, primary.displayValue, 21f, colors.content, 92.dp)
          Spacer(GlanceModifier.height(3.dp))
          WidgetText(scope, primary.title, 11f, colors.contentVariant)
        }
      }
    }
  }
}

@Composable
private fun PillWideLayout(scope: WidgetScope, stats: WritingStats, open: Action) {
  val colors = scope.colors
  val trio = stats.trioColumns(scope, isPill = true)
  WidgetFrame(scope, open, padding = 10.dp) {
    Row(modifier = GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
      WidgetShapeBox(scope, WidgetShape.BURST, 56.dp, colors.tertiaryTile) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
          WidgetIcon(scope, "streak", 9.dp, colors.onTertiaryTile)
          val text = stats.streak.toString()
          DisplayText(scope, text, if (text.length >= 3) 18f else 22f, colors.onTertiaryTile, 46.dp)
        }
      }
      Spacer(GlanceModifier.width(12.dp))
      trio.forEachIndexed { idx, item ->
        if (idx > 0) Spacer(GlanceModifier.width(8.dp))
        Column(modifier = GlanceModifier.defaultWeight()) {
          DisplayText(scope, item.value, 17f, colors.content, 76.dp)
          Spacer(GlanceModifier.height(2.dp))
          WidgetText(scope, item.label, 10.5f, colors.contentVariant)
        }
      }
    }
  }
}

@Composable
private fun SquareLayout(
  scope: WidgetScope,
  stats: WritingStats,
  primary: PrimaryStatInfo,
  open: Action,
) {
  val colors = scope.colors
  val roomy = minOf(scope.size.width, scope.size.height) >= 150.dp
  WidgetFrame(scope, open, padding = 12.dp) {
    Column(modifier = GlanceModifier.fillMaxSize()) {
      if (primary.fitsInBadge) {
        val badge = if (roomy) 84.dp else 68.dp
        Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
          WidgetShapeBox(scope, WidgetShape.BURST, badge, colors.tertiaryTile) {
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
              WidgetIcon(scope, primary.icon, 13.dp, colors.onTertiaryTile)
              val sp =
                when {
                  primary.displayValue.length >= 4 -> if (badge >= 80.dp) 22f else 18f
                  badge >= 80.dp -> 30f
                  else -> 24f
                }
              DisplayText(scope, primary.displayValue, sp, colors.onTertiaryTile, badge - 14.dp)
            }
          }
          if (primary.cornerLabel != null && primary.cornerValue != null) {
            Spacer(GlanceModifier.defaultWeight())
            Column(horizontalAlignment = Alignment.End, modifier = GlanceModifier.padding(top = 4.dp)) {
              WidgetText(scope, primary.cornerLabel, 10.5f, colors.contentVariant)
              DisplayText(scope, primary.cornerValue, 16f, colors.content, 56.dp)
            }
          }
        }
        Spacer(GlanceModifier.defaultWeight())
        val heading =
          if (primary.metric == "streak") {
            scope.snapshot.plural("streakUnit", stats.streak.toLong()).replace(stats.streak.toString(), "").trim()
          } else {
            primary.title
          }
        WidgetText(scope, heading, 13.5f, colors.content, FontWeight.Bold)
        Spacer(GlanceModifier.height(2.dp))
        val sub = if (primary.metric == "streak") stats.monthSummary else primary.subtitle
        WidgetText(scope, sub, 10.5f, colors.contentVariant)
      } else {
        // 长数字版式：左上 60dp 图标爆炸形 + 右上角本月增量 + 底部大号数字与标题。
        Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
          WidgetShapeBox(scope, WidgetShape.BURST, 58.dp, colors.tertiaryTile) {
            WidgetIcon(scope, primary.icon, 18.dp, colors.onTertiaryTile)
          }
          if (primary.cornerLabel != null && primary.cornerValue != null) {
            Spacer(GlanceModifier.defaultWeight())
            Column(horizontalAlignment = Alignment.End, modifier = GlanceModifier.padding(top = 4.dp)) {
              WidgetText(scope, primary.cornerLabel, 10.5f, colors.contentVariant)
              Spacer(GlanceModifier.height(2.dp))
              DisplayText(scope, primary.cornerValue, 14f, colors.content, 70.dp)
            }
          }
        }
        Spacer(GlanceModifier.defaultWeight())
        val numW = (scope.size.width.value - 24f).coerceAtLeast(96f).dp
        DisplayText(scope, primary.displayValue, if (roomy) 28f else 24f, colors.content, numW)
        Spacer(GlanceModifier.height(4.dp))
        WidgetText(scope, primary.title, 12.5f, colors.contentVariant, FontWeight.Bold)
      }
    }
  }
}

@Composable
private fun WideLayout(
  scope: WidgetScope,
  stats: WritingStats,
  showHeatmap: Boolean,
  open: Action,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  val badge = if (scope.size.height >= 145.dp) 112.dp else 88.dp
  val trio = stats.trioColumns(scope, isPill = false)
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
          trio.forEach { item ->
            MiniStat(scope, item.value, item.label, GlanceModifier.defaultWeight())
          }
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
  open: Action,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  val innerW = (scope.size.width.value - 28f).coerceAtLeast(180f)
  val trio = stats.largeTrio(scope)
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
          trio[0].value,
          trio[0].label,
          colors.primaryTile,
          colors.onPrimaryTile,
          GlanceModifier.defaultWeight().fillMaxHeight(),
        )
        Spacer(GlanceModifier.width(8.dp))
        BentoStatTile(
          scope,
          trio[1].value,
          trio[1].label,
          colors.secondaryTile,
          colors.onSecondaryTile,
          GlanceModifier.defaultWeight().fillMaxHeight(),
        )
        Spacer(GlanceModifier.width(8.dp))
        BentoStatTile(
          scope,
          trio[2].value,
          trio[2].label,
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
