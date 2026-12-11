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
import java.time.ZoneId

/**
 * 专注小组件（支持 1×1 / 2×1 / 4×1 / 2×2 / 4×2，含进行中 / 休息中 / 已暂停完整态）：
 * - 1×1：空闲为四瓣饼干播放键，进行中为圆形波浪环 + 结束时刻（不跳秒）或已暂停剩余分钟；
 * - 2×1：全圆角胶囊，左侧四瓣饼干播放键（或进行中波浪环）+ 右侧主文案与今日分钟 / 结束时刻；
 * - 4×1：全圆角胶囊，左侧 52dp 波浪环 + 中部汇总（或当前状态）+ 右侧“开始”或状态胶囊；
 * - 2×2：大号 104dp 波浪环 + 右下角四瓣饼干快捷钮；
 * - 4×2：左侧 128dp 波浪环 + 右侧完成轮数、今日记录与底部按钮。
 */
class FocusWidget :
  JotsyGlanceWidget(KIND, setOf(TINY, ROW, ROW_WIDE, SQUARE, SQUARE_ROOMY, WIDE, WIDE_TALL)) {
  override val featureIconKey: String = "stopwatch"

  @Composable
  override fun Content(scope: WidgetScope) {
    val section = scope.snapshot.section("focus")
    val isToday = section?.optString("date") == WidgetDates.key(scope.todoToday)
    val minutes = if (isToday) section.optInt("minutes", 0) else 0
    val rounds = if (isToday) section.optInt("rounds", 0) else 0
    val sessions =
      if (isToday) {
        val raw = section.optJSONArray("sessions")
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
    val active = ActiveFocusInfo.read(scope)
    val open = WidgetLaunch.action(scope.context, "focus")
    val start = WidgetLaunch.action(scope.context, "focus", mapOf("start" to "1"))

    when {
      scope.size.width < SQUARE.width && scope.size.height < SQUARE.height ->
        TinyFocusLayout(scope, active, open, start)
      scope.size.height < SQUARE.height && scope.size.width < ROW_WIDE.width ->
        CompactPillFocusLayout(scope, minutes, active, open, start)
      scope.size.height < SQUARE.height ->
        PillFocusLayout(scope, minutes, rounds, goalMinutes, frac, active, open, start)
      scope.size.width >= WIDE.width ->
        WideFocusLayout(scope, minutes, rounds, goalMinutes, frac, sessions, showSessions, active, open, start)
      else ->
        SquareFocusLayout(scope, minutes, goalMinutes, frac, active, open, start)
    }
  }

  companion object {
    const val KIND = "focus"
    val TINY = DpSize(40.dp, 40.dp)
    val ROW = DpSize(110.dp, 40.dp)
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

/**
 * 正在进行的专注 / 休息 / 暂停态（由快照 `focus.active` 解析）。
 * 若未暂停且本机当前时刻已超过 `endsAtMs`，则自动判定已结束并返回 null 回退空闲态。
 */
internal class ActiveFocusInfo private constructor(
  val phase: String,
  val title: String?,
  val paused: Boolean,
  val fraction: Float,
  val remainingMinutes: Int,
  val endsAtLabel: String,
) {
  val isBreak: Boolean get() = phase != "focus"

  fun statusTitle(scope: WidgetScope): String =
    when {
      paused -> scope.snapshot.string("focusPaused")
      isBreak -> scope.snapshot.string("focusBreak")
      else -> scope.snapshot.string("focusRunning")
    }

  fun subtitle(scope: WidgetScope): String =
    if (!paused && endsAtLabel.isNotEmpty()) {
      scope.snapshot.format("focusEndsAt", endsAtLabel)
    } else {
      scope.snapshot.format("focusRemainingMin", remainingMinutes)
    }

  fun iconKey(): String =
    when {
      paused -> "pause"
      isBreak -> "mug"
      else -> "stopwatch"
    }

  companion object {
    fun read(scope: WidgetScope): ActiveFocusInfo? {
      val node = scope.snapshot.section("focus")?.optJSONObject("active") ?: return null
      val phase = node.optString("phase", "focus").ifEmpty { "focus" }
      val title = node.optString("title").ifEmpty { null }
      val paused = node.optBoolean("paused", false)
      val plannedSec = node.optInt("plannedSeconds", 1500).coerceAtLeast(1)
      val storedElapsed = node.optInt("elapsedSeconds", 0).coerceIn(0, plannedSec)
      val endsAtMs = node.optLong("endsAtMs", 0L)
      val endsAtLabel = node.optString("endsAtLabel")
      if (!paused && endsAtMs > 0L) {
        val nowMs = scope.now.atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
        if (nowMs >= endsAtMs) return null
        val remSec = ((endsAtMs - nowMs) / 1000L).toInt().coerceAtLeast(1)
        val elapsed = (plannedSec - remSec).coerceIn(0, plannedSec)
        val remMin = ((remSec + 59) / 60).coerceIn(1, 999)
        return ActiveFocusInfo(
          phase = phase,
          title = title,
          paused = false,
          fraction = (elapsed.toFloat() / plannedSec.toFloat()).coerceIn(0f, 1f),
          remainingMinutes = remMin,
          endsAtLabel = endsAtLabel,
        )
      }
      val remMin = node.optInt("remainingMinutes", 1).coerceIn(1, 999)
      return ActiveFocusInfo(
        phase = phase,
        title = title,
        paused = paused,
        fraction = (storedElapsed.toFloat() / plannedSec.toFloat()).coerceIn(0f, 1f),
        remainingMinutes = remMin,
        endsAtLabel = endsAtLabel,
      )
    }
  }
}

@Composable
private fun TinyFocusLayout(
  scope: WidgetScope,
  active: ActiveFocusInfo?,
  open: Action,
  start: Action,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  val side = minOf(scope.size.width, scope.size.height).coerceIn(52.dp, 76.dp)
  if (active == null) {
    Box(
      modifier =
        GlanceModifier.fillMaxSize()
          .appWidgetBackground()
          .clickable(start)
          .semantics { contentDescription = snap.string("focusStart") },
      contentAlignment = Alignment.Center,
    ) {
      WidgetShapeBox(scope, WidgetShape.COOKIE4, side, colors.accent) {
        WidgetIcon(scope, "play", if (side >= 68.dp) 24.dp else 20.dp, colors.onAccent)
      }
    }
  } else {
    var circleMod =
      GlanceModifier.size(side)
        .appWidgetBackground()
        .clickable(open)
        .semantics { contentDescription = active.statusTitle(scope) }
    colors.background?.let { circleMod = circleMod.roundedBackground(it, side / 2) }
    Box(modifier = GlanceModifier.fillMaxSize(), contentAlignment = Alignment.Center) {
      Box(modifier = circleMod, contentAlignment = Alignment.Center) {
        WidgetWavyRing(
          scope = scope,
          fraction = active.fraction,
          size = side,
          radiusUnits = 38f,
          ampUnits = 2.4f,
          waves = 12,
          strokeUnits = 8f,
        ) {
          Column(horizontalAlignment = Alignment.CenterHorizontally) {
            if (!active.paused && active.endsAtLabel.isNotEmpty()) {
              DisplayText(scope, active.endsAtLabel, 15f, colors.content, side - 20.dp)
              WidgetText(scope, snap.string("focusEndShort"), 10f, colors.contentVariant)
            } else {
              WidgetIcon(scope, active.iconKey(), 13.dp, colors.accent)
              Spacer(GlanceModifier.height(2.dp))
              WidgetText(
                scope,
                snap.format("focusMinutesShort", active.remainingMinutes),
                10.5f,
                colors.content,
                FontWeight.Bold,
              )
            }
          }
        }
      }
    }
  }
}

@Composable
private fun CompactPillFocusLayout(
  scope: WidgetScope,
  minutes: Int,
  active: ActiveFocusInfo?,
  open: Action,
  start: Action,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  WidgetFrame(scope, if (active != null) open else start, padding = 10.dp) {
    Row(modifier = GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
      if (active == null) {
        WidgetShapeBox(scope, WidgetShape.COOKIE4, 52.dp, colors.accent) {
          WidgetIcon(scope, "play", 16.dp, colors.onAccent)
        }
        Spacer(GlanceModifier.width(10.dp))
        Column(modifier = GlanceModifier.defaultWeight()) {
          WidgetText(scope, snap.string("focusStart"), 14f, colors.content, FontWeight.Bold)
          Spacer(GlanceModifier.height(2.dp))
          WidgetText(scope, snap.format("focusSummary", minutes), 11f, colors.contentVariant)
        }
      } else {
        WidgetWavyRing(
          scope = scope,
          fraction = active.fraction,
          size = 52.dp,
          radiusUnits = 40f,
          ampUnits = 2.8f,
          waves = 10,
          strokeUnits = 10f,
        ) {
          WidgetIcon(scope, active.iconKey(), 15.dp, colors.accent)
        }
        Spacer(GlanceModifier.width(10.dp))
        Column(modifier = GlanceModifier.defaultWeight()) {
          WidgetText(scope, active.statusTitle(scope), 14f, colors.content, FontWeight.Bold)
          Spacer(GlanceModifier.height(2.dp))
          WidgetText(scope, active.subtitle(scope), 11f, colors.accent, FontWeight.Medium)
        }
      }
    }
  }
}

@Composable
private fun SquareFocusLayout(
  scope: WidgetScope,
  minutes: Int,
  goalMinutes: Int,
  frac: Float,
  active: ActiveFocusInfo?,
  open: Action,
  start: Action,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  val ringSize = if (minOf(scope.size.width, scope.size.height) >= 150.dp) 104.dp else 88.dp
  val ringFrac = active?.fraction ?: frac
  WidgetFrame(scope, open, padding = 10.dp) {
    Box(modifier = GlanceModifier.fillMaxSize()) {
      WidgetText(
        scope,
        active?.statusTitle(scope) ?: snap.string("focusTitle"),
        12f,
        colors.accent,
        FontWeight.Medium,
        modifier = GlanceModifier.padding(start = 2.dp),
      )
      Box(
        modifier = GlanceModifier.fillMaxSize().padding(top = 14.dp, end = 6.dp),
        contentAlignment = Alignment.Center,
      ) {
        WidgetWavyRing(scope, ringFrac, ringSize, radiusUnits = 42f, ampUnits = 2.4f, waves = 12, strokeUnits = 6.5f) {
          Column(horizontalAlignment = Alignment.CenterHorizontally) {
            if (active != null && !active.paused && active.endsAtLabel.isNotEmpty()) {
              DisplayText(scope, active.endsAtLabel, if (ringSize >= 100.dp) 22f else 18f, colors.content, ringSize - 22.dp)
              WidgetText(scope, snap.string("focusEndShort"), 10f, colors.contentVariant)
            } else if (active != null) {
              DisplayText(scope, active.remainingMinutes.toString(), if (ringSize >= 100.dp) 26f else 22f, colors.content, ringSize - 24.dp)
              WidgetText(scope, snap.string("focusMinutesUnit"), 10f, colors.contentVariant)
            } else {
              DisplayText(scope, minutes.toString(), if (ringSize >= 100.dp) 28f else 24f, colors.content, ringSize - 24.dp)
              WidgetText(scope, "/ $goalMinutes ${snap.string("focusMinutesUnit")}", 10f, colors.contentVariant)
            }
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
            color = if (active != null) colors.primaryTile else colors.accent,
            modifier =
              GlanceModifier.clickable(if (active != null) open else start)
                .semantics { contentDescription = active?.statusTitle(scope) ?: snap.string("focusStart") },
          ) {
            WidgetIcon(
              scope,
              active?.iconKey() ?: "play",
              16.dp,
              if (active != null) colors.onPrimaryTile else colors.onAccent,
            )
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
  active: ActiveFocusInfo?,
  open: Action,
  start: Action,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  val ringSize = if (scope.size.height >= 145.dp) 128.dp else 96.dp
  val ringFrac = active?.fraction ?: frac
  WidgetFrame(scope, open, padding = 12.dp) {
    Row(modifier = GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
      WidgetWavyRing(scope, ringFrac, ringSize, radiusUnits = 42f, ampUnits = 2.4f, waves = 12, strokeUnits = 6.5f) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
          if (active != null && !active.paused && active.endsAtLabel.isNotEmpty()) {
            DisplayText(scope, active.endsAtLabel, if (ringSize >= 120.dp) 26f else 20f, colors.content, ringSize - 24.dp)
            WidgetText(scope, snap.string("focusEndShort"), 10.5f, colors.contentVariant)
          } else if (active != null) {
            DisplayText(scope, active.remainingMinutes.toString(), if (ringSize >= 120.dp) 32f else 24f, colors.content, ringSize - 28.dp)
            WidgetText(scope, snap.string("focusMinutesUnit"), 10.5f, colors.contentVariant)
          } else {
            DisplayText(scope, minutes.toString(), if (ringSize >= 120.dp) 34f else 26f, colors.content, ringSize - 28.dp)
            WidgetText(scope, "/ $goalMinutes ${snap.string("focusMinutesUnit")}", 10.5f, colors.contentVariant)
          }
        }
      }
      Spacer(GlanceModifier.width(14.dp))
      Column(modifier = GlanceModifier.defaultWeight().fillMaxHeight()) {
        Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
          WidgetText(
            scope,
            active?.statusTitle(scope) ?: snap.string("focusTitle"),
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
        if (active != null) {
          active.title?.let {
            WidgetText(scope, it, 13.5f, colors.content, FontWeight.Bold)
            Spacer(GlanceModifier.height(2.dp))
          }
          WidgetText(scope, snap.format("focusSummary", minutes), 11.5f, colors.contentVariant)
        } else if (showSessions) {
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
              .roundedBackground(if (active != null) colors.primaryTile else colors.accent, 18.dp)
              .clickable(if (active != null) open else start),
          verticalAlignment = Alignment.CenterVertically,
          horizontalAlignment = Alignment.CenterHorizontally,
        ) {
          WidgetIcon(
            scope,
            active?.iconKey() ?: "play",
            12.dp,
            if (active != null) colors.onPrimaryTile else colors.onAccent,
          )
          Spacer(GlanceModifier.width(6.dp))
          WidgetText(
            scope,
            active?.subtitle(scope) ?: snap.string("focusStart"),
            12.5f,
            if (active != null) colors.onPrimaryTile else colors.onAccent,
            FontWeight.Bold,
          )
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
  active: ActiveFocusInfo?,
  open: Action,
  start: Action,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  val ringFrac = active?.fraction ?: frac
  WidgetFrame(scope, open, padding = 10.dp) {
    Row(modifier = GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
      WidgetWavyRing(scope, ringFrac, 52.dp, radiusUnits = 40f, ampUnits = 2.8f, waves = 10, strokeUnits = 10f) {
        WidgetIcon(scope, active?.iconKey() ?: "stopwatch", 16.dp, colors.accent)
      }
      Spacer(GlanceModifier.width(12.dp))
      Column(modifier = GlanceModifier.defaultWeight()) {
        val headline =
          if (active != null) active.title ?: active.statusTitle(scope)
          else snap.format("focusSummary", minutes)
        val sub =
          if (active != null) active.subtitle(scope)
          else snap.format("focusGoalRounds", goalMinutes, rounds)
        WidgetText(scope, headline, 14.5f, colors.content, FontWeight.Bold)
        Spacer(GlanceModifier.height(2.dp))
        WidgetText(
          scope,
          sub,
          11.5f,
          if (active != null) colors.accent else colors.contentVariant,
          if (active != null) FontWeight.Medium else FontWeight.Normal,
        )
      }
      Spacer(GlanceModifier.width(8.dp))
      Row(
        modifier =
          GlanceModifier.height(34.dp)
            .roundedBackground(if (active != null) colors.primaryTile else colors.accent, 17.dp)
            .clickable(if (active != null) open else start)
            .padding(horizontal = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
      ) {
        WidgetIcon(
          scope,
          active?.iconKey() ?: "play",
          11.dp,
          if (active != null) colors.onPrimaryTile else colors.onAccent,
        )
        Spacer(GlanceModifier.width(5.dp))
        WidgetText(
          scope,
          active?.statusTitle(scope) ?: snap.string("focusStartShort"),
          12.5f,
          if (active != null) colors.onPrimaryTile else colors.onAccent,
          FontWeight.Bold,
        )
      }
    }
  }
}
