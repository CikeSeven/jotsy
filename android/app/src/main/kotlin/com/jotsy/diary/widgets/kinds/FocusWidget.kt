package com.jotsy.diary.widgets.kinds

import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.glance.GlanceModifier
import androidx.glance.action.Action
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
import androidx.glance.semantics.contentDescription
import androidx.glance.semantics.semantics
import androidx.glance.text.FontWeight
import com.jotsy.diary.widgets.DisplayText
import com.jotsy.diary.widgets.JotsyGlanceWidget
import com.jotsy.diary.widgets.WidgetDates
import com.jotsy.diary.widgets.WidgetFrame
import com.jotsy.diary.widgets.WidgetIcon
import com.jotsy.diary.widgets.WidgetLaunch
import com.jotsy.diary.widgets.WidgetScope
import com.jotsy.diary.widgets.WidgetShape
import com.jotsy.diary.widgets.WidgetShapeBox
import com.jotsy.diary.widgets.WidgetText
import com.jotsy.diary.widgets.WidgetWavyRing
import com.jotsy.diary.widgets.roundedBackground
import es.antonborri.home_widget.HomeWidgetGlanceWidgetReceiver

/**
 * 专注小组件（新增，见 `Focus.dc.html`）：
 * - 2×2：大号 104dp 波浪环展示今日专注分钟数与每日目标，右下角压一枚四瓣饼干形播放键；
 * - 4×2：左侧 128dp 波浪环 + 右侧完成轮数、今日几轮记录与底部“开始专注”强调色胶囊；
 * - 4×1：一行全圆角胶囊，左侧 52dp 小波浪环（含秒表图标）+ 中部汇总 + 右侧“开始”胶囊。
 */
class FocusWidget : JotsyGlanceWidget(KIND, setOf(ROW_WIDE, SQUARE, SQUARE_ROOMY, WIDE, WIDE_TALL)) {
  override val featureIconKey: String = "stopwatch"

  @Composable
  override fun Content(scope: WidgetScope) {
    val section = scope.snapshot.section("focus")
    val isToday = section?.optString("date") == WidgetDates.key(scope.today)
    val minutes = if (isToday) section?.optInt("minutes", 0) ?: 0 else 0
    val rounds = if (isToday) section?.optInt("rounds", 0) ?: 0 else 0
    val sessions =
      if (isToday) {
        val raw = section?.optJSONArray("sessions")
        (0 until (raw?.length() ?: 0)).mapNotNull { i ->
          val node = raw!!.optJSONObject(i) ?: return@mapNotNull null
          FocusItem(node.optString("title"), node.optInt("minutes", 1))
        }
      } else {
        emptyList()
      }
    val goalMinutes = scope.content.optInt("goalMinutes", 120).coerceAtLeast(15)
    val showSessions = scope.content.optBoolean("sessions", true)
    val frac = (minutes.toFloat() / goalMinutes).coerceIn(0f, 1f)
    val open = WidgetLaunch.action(scope.context, "focus")
    val start = WidgetLaunch.action(scope.context, "focus", mapOf("start" to "1"))

    when {
      scope.size.height < SQUARE.height -> PillFocusLayout(scope, minutes, rounds, goalMinutes, frac, open, start)
      scope.size.width >= WIDE.width -> WideFocusLayout(scope, minutes, rounds, goalMinutes, frac, sessions, showSessions, open, start)
      else -> SquareFocusLayout(scope, minutes, goalMinutes, frac, open, start)
    }
  }

  companion object {
    const val KIND = "focus"
    val ROW_WIDE = DpSize(250.dp, 40.dp)
    val SQUARE = DpSize(110.dp, 110.dp)
    val SQUARE_ROOMY = DpSize(150.dp, 150.dp)
    val WIDE = DpSize(250.dp, 110.dp)
    val WIDE_TALL = DpSize(250.dp, 150.dp)
  }
}

class FocusWidgetReceiver : HomeWidgetGlanceWidgetReceiver<FocusWidget>() {
  override val glanceAppWidget = FocusWidget()
}

private class FocusItem(val title: String, val minutes: Int)

@Composable
private fun SquareFocusLayout(
  scope: WidgetScope,
  minutes: Int,
  goalMinutes: Int,
  frac: Float,
  open: Action,
  start: Action,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  val ringSize = if (minOf(scope.size.width, scope.size.height) >= 150.dp) 104.dp else 88.dp
  WidgetFrame(scope, open, padding = 10.dp) {
    Box(modifier = GlanceModifier.fillMaxSize()) {
      WidgetText(
        scope,
        snap.string("focusTitle"),
        12f,
        colors.accent,
        FontWeight.Medium,
        modifier = GlanceModifier.padding(start = 2.dp),
      )
      Box(
        modifier = GlanceModifier.fillMaxSize().padding(top = 14.dp, end = 6.dp),
        contentAlignment = Alignment.Center,
      ) {
        WidgetWavyRing(scope, frac, ringSize, radiusUnits = 42f, ampUnits = 2.4f, waves = 12, strokeUnits = 6.5f) {
          Column(horizontalAlignment = Alignment.CenterHorizontally) {
            DisplayText(scope, minutes.toString(), if (ringSize >= 100.dp) 28f else 24f, colors.content, ringSize - 24.dp)
            WidgetText(scope, "/ $goalMinutes ${snap.string("focusMinutesUnit")}", 10f, colors.contentVariant)
          }
        }
      }
      Box(modifier = GlanceModifier.fillMaxSize(), contentAlignment = Alignment.BottomEnd) {
        Box(
          modifier = GlanceModifier.size(54.dp).roundedBackground(colors.chipSurface, 27.dp),
          contentAlignment = Alignment.Center,
        ) {
          WidgetShapeBox(
            scope = scope,
            shape = WidgetShape.COOKIE4,
            size = 46.dp,
            color = colors.accent,
            modifier =
              GlanceModifier.clickable(start)
                .semantics { contentDescription = snap.string("focusStart") },
          ) {
            WidgetIcon(scope, "play", 16.dp, colors.onAccent)
          }
        }
      }
    }
  }
}

@Composable
private fun WideFocusLayout(
  scope: WidgetScope,
  minutes: Int,
  rounds: Int,
  goalMinutes: Int,
  frac: Float,
  sessions: List<FocusItem>,
  showSessions: Boolean,
  open: Action,
  start: Action,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  val ringSize = if (scope.size.height >= 145.dp) 128.dp else 96.dp
  WidgetFrame(scope, open, padding = 12.dp) {
    Row(modifier = GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
      WidgetWavyRing(scope, frac, ringSize, radiusUnits = 42f, ampUnits = 2.4f, waves = 12, strokeUnits = 6.5f) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
          DisplayText(scope, minutes.toString(), if (ringSize >= 120.dp) 34f else 26f, colors.content, ringSize - 28.dp)
          WidgetText(scope, "/ $goalMinutes ${snap.string("focusMinutesUnit")}", 10.5f, colors.contentVariant)
        }
      }
      Spacer(GlanceModifier.width(14.dp))
      Column(modifier = GlanceModifier.defaultWeight().fillMaxHeight()) {
        Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
          WidgetText(
            scope,
            snap.string("focusTitle"),
            12.5f,
            colors.accent,
            FontWeight.Medium,
            modifier = GlanceModifier.defaultWeight(),
          )
          Box(
            modifier =
              GlanceModifier.height(22.dp)
                .roundedBackground(colors.primaryTile, 11.dp)
                .padding(horizontal = 8.dp),
            contentAlignment = Alignment.Center,
          ) {
            WidgetText(scope, snap.plural("focusRounds", rounds.toLong()), 10.5f, colors.onPrimaryTile, FontWeight.Bold)
          }
        }
        Spacer(GlanceModifier.height(6.dp))
        if (showSessions) {
          if (sessions.isEmpty()) {
            WidgetText(scope, snap.string("focusEmpty"), 11.5f, colors.contentVariant)
          } else {
            sessions.take(2).forEachIndexed { idx, item ->
              if (idx > 0) Spacer(GlanceModifier.height(4.dp))
              Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Box(modifier = GlanceModifier.size(6.dp).roundedBackground(colors.accent, 3.dp)) {}
                Spacer(GlanceModifier.width(6.dp))
                WidgetText(scope, item.title, 12f, colors.content, modifier = GlanceModifier.defaultWeight())
                Spacer(GlanceModifier.width(6.dp))
                WidgetText(scope, snap.format("focusMinutesShort", item.minutes), 11.5f, colors.contentVariant)
              }
            }
          }
        }
        Spacer(GlanceModifier.defaultWeight())
        Row(
          modifier =
            GlanceModifier.fillMaxWidth()
              .height(36.dp)
              .roundedBackground(colors.accent, 18.dp)
              .clickable(start),
          verticalAlignment = Alignment.CenterVertically,
          horizontalAlignment = Alignment.CenterHorizontally,
        ) {
          WidgetIcon(scope, "play", 12.dp, colors.onAccent)
          Spacer(GlanceModifier.width(6.dp))
          WidgetText(scope, snap.string("focusStart"), 12.5f, colors.onAccent, FontWeight.Bold)
        }
      }
    }
  }
}

@Composable
private fun PillFocusLayout(
  scope: WidgetScope,
  minutes: Int,
  rounds: Int,
  goalMinutes: Int,
  frac: Float,
  open: Action,
  start: Action,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  WidgetFrame(scope, open, padding = 10.dp) {
    Row(modifier = GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
      WidgetWavyRing(scope, frac, 52.dp, radiusUnits = 40f, ampUnits = 2.8f, waves = 10, strokeUnits = 10f) {
        WidgetIcon(scope, "stopwatch", 16.dp, colors.accent)
      }
      Spacer(GlanceModifier.width(12.dp))
      Column(modifier = GlanceModifier.defaultWeight()) {
        WidgetText(scope, snap.format("focusSummary", minutes), 14.5f, colors.content, FontWeight.Bold)
        Spacer(GlanceModifier.height(2.dp))
        WidgetText(scope, snap.format("focusGoalRounds", goalMinutes, rounds), 11.5f, colors.contentVariant)
      }
      Spacer(GlanceModifier.width(8.dp))
      Row(
        modifier =
          GlanceModifier.height(34.dp)
            .roundedBackground(colors.accent, 17.dp)
            .clickable(start)
            .padding(horizontal = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
      ) {
        WidgetIcon(scope, "play", 11.dp, colors.onAccent)
        Spacer(GlanceModifier.width(5.dp))
        WidgetText(scope, snap.string("focusStartShort"), 12.5f, colors.onAccent, FontWeight.Bold)
      }
    }
  }
}
