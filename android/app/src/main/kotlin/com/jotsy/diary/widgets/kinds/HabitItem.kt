package com.jotsy.diary.widgets.kinds

import androidx.compose.ui.graphics.Color
import androidx.glance.color.ColorProvider
import androidx.glance.unit.ColorProvider
import com.jotsy.diary.widgets.WidgetDates
import com.jotsy.diary.widgets.WidgetOverlay
import com.jotsy.diary.widgets.WidgetScope
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.temporal.TemporalAdjusters
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToLong
import org.json.JSONObject

/** 一个打卡在当前明暗与底色下的配色角色。 */
internal data class HabitVisualColors(
  val accent: ColorProvider,
  val onAccent: ColorProvider,
  val track: ColorProvider,
)

/** 快照「打卡」一节里的单个打卡项（已叠加上桌面上刚点击的乐观增量）。 */
internal class HabitItem(
  val id: String,
  val title: String,
  val icon: String,
  val kind: String,
  val atLeast: Boolean,
  val period: String,
  val dueToday: Boolean,
  val scheduledToday: Boolean,
  val scheduleKnown: Boolean,
  val restToday: Boolean,
  val baseValue: Double,
  val value: Double,
  val goal: Double,
  val unit: String,
  val step: Double?,
  val stepLabel: String?,
  private val baseValueShort: String,
  val goalShort: String,
  private val baseProgressLabel: String,
  val streak: Int,
  val streakUnit: String,
  val weekDoneCount: Int,
  val weekDots: String,
  private val deltaApplied: Double,
  private val colorsJson: JSONObject?,
) {
  val fraction: Float
    get() = if (goal <= 0.0) 0f else (value / goal).toFloat().coerceIn(0f, 1f)

  /** “至少”类达到目标才变成九瓣饼干达成态；“至多”与休息日不提前庆祝。 */
  val reached: Boolean
    get() = !restToday && atLeast && goal > 0.0 && value >= goal

  /** “至多”类超过目标时弧线与图标换警示色。 */
  val over: Boolean
    get() = !restToday && !atLeast && goal > 0.0 && value > goal

  /** 叠加乐观增量前今天是否算达成（用于全量汇总叠加增量）。 */
  val baseSettledToday: Boolean
    get() {
      if (restToday) return true
      val baseReached = atLeast && goal > 0.0 && baseValue >= goal
      val baseOver = !atLeast && goal > 0.0 && baseValue > goal
      return if (atLeast) baseReached else !baseOver
    }

  /** 今天这张卡是否算达成（与 Dart TodoHabitEntry.settledToday 同口径）。 */
  val settledToday: Boolean
    get() = restToday || (if (atLeast) reached else !over)

  /** 可以直接在桌面上点圆环记一次：快照含当天排期、非休息日且有快捷加量步长。 */
  val canQuickLog: Boolean
    get() = scheduleKnown && !restToday && step != null && step > 0.0

  /** 是否属于单选时“今天不用打”的计划外日子（仅在快照包含当天排期时展示）。 */
  val isOffToday: Boolean
    get() = scheduleKnown && !restToday && !dueToday && !scheduledToday && period == "day"

  val valueShort: String
    get() =
      if (deltaApplied <= 0.0) baseValueShort
      else {
        val num = formatNumber(value)
        when (kind) {
          "check" -> num
          "amount" -> if (unit.isEmpty()) num else "$num $unit"
          else -> num
        }
      }

  val valueOnly: String
    get() = formatNumber(value)

  val progressLabel: String
    get() =
      if (deltaApplied <= 0.0) baseProgressLabel
      else {
        val a = formatNumber(value)
        val b = formatNumber(goal)
        when (kind) {
          "amount" -> if (unit.isEmpty()) "$a / $b" else "$a / $b $unit"
          else -> "$a / $b"
        }
      }

  fun colors(scope: WidgetScope): HabitVisualColors {
    val c = scope.colors
    // 超量警示优先于底色与自定义色：浓郁底色使用高对比度的 errorContainer / onErrorContainer。
    if (over) {
      return if (scope.style.background == "vivid") {
        HabitVisualColors(accent = c.vividDanger, onAccent = c.onVividDanger, track = c.track)
      } else {
        HabitVisualColors(accent = c.danger, onAccent = c.onAccent, track = c.track)
      }
    }
    if (scope.style.background == "vivid") {
      return HabitVisualColors(accent = c.accent, onAccent = c.onAccent, track = c.track)
    }
    val json = colorsJson ?: return HabitVisualColors(accent = c.accent, onAccent = c.onAccent, track = c.track)
    val light = json.optJSONObject("light") ?: return HabitVisualColors(c.accent, c.onAccent, c.track)
    val dark = json.optJSONObject("dark") ?: return HabitVisualColors(c.accent, c.onAccent, c.track)
    fun role(name: String, fallback: ColorProvider): ColorProvider {
      val l = light.optLong(name, Long.MIN_VALUE)
      val d = dark.optLong(name, Long.MIN_VALUE)
      if (l == Long.MIN_VALUE || d == Long.MIN_VALUE) return fallback
      return when (scope.style.brightness) {
        "light" -> ColorProvider(Color(l.toInt()))
        "dark" -> ColorProvider(Color(d.toInt()))
        else -> ColorProvider(day = Color(l.toInt()), night = Color(d.toInt()))
      }
    }
    return HabitVisualColors(
      accent = role("accent", c.accent),
      onAccent = role("onAccent", c.onAccent),
      track = role("track", c.track),
    )
  }

  companion object {
    internal fun formatNumber(v: Double): String {
      val rounded = (v * 100.0).roundToLong() / 100.0
      return if (abs(rounded - rounded.roundToLong()) < 1e-6) {
        rounded.roundToLong().toString()
      } else {
        String.format(Locale.ROOT, "%.2f", rounded).trimEnd('0').trimEnd('.')
      }
    }
  }
}

/** 整个「打卡」一节按当前逻辑日解析后的视图模型。 */
internal class HabitBoardSnapshot(
  val todayKey: String,
  val items: List<HabitItem>,
  val dueItems: List<HabitItem>,
  val doneCount: Int,
  val dueCount: Int,
  val weekPercent: Int,
) {
  /** 宽版（4×1 / 4×2 / 4×4）在用户选择「一项」时仅展示该项的过滤视图。 */
  fun forSingle(item: HabitItem): HabitBoardSnapshot {
    val due = if (item.dueToday) 1 else 0
    val done = if (due == 1 && item.settledToday) 1 else 0
    val scheduled = item.weekDots.count { it == 'o' || it == 'x' || it == 't' }
    val itemWeekPercent =
      if (scheduled > 0) ((item.weekDoneCount * 100) / scheduled).coerceIn(0, 100) else weekPercent
    return HabitBoardSnapshot(
      todayKey = todayKey,
      items = listOf(item),
      dueItems = listOf(item),
      doneCount = done,
      dueCount = due,
      weekPercent = itemWeekPercent,
    )
  }

  companion object {
    fun read(scope: WidgetScope): HabitBoardSnapshot {
      val todayKey = WidgetDates.key(scope.todoToday)
      val section = scope.snapshot.section("habits")
      if (section == null) {
        return HabitBoardSnapshot(todayKey, emptyList(), emptyList(), 0, 0, 0)
      }
      val sectionDate = section.optString("date")
      val sameDay = sectionDate == todayKey
      val currentMondayKey = WidgetDates.key(scope.todoToday.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY)))
      val snapshotMondayKey =
        section.optString("weekStart").ifEmpty {
          try {
            WidgetDates.key(LocalDate.parse(sectionDate).with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY)))
          } catch (_: Exception) {
            ""
          }
        }
      val sameWeek = sameDay || (snapshotMondayKey.isNotEmpty() && snapshotMondayKey == currentMondayKey)

      val raw = section.optJSONArray("items")
      val items = ArrayList<HabitItem>()
      for (i in 0 until (raw?.length() ?: 0)) {
        val node = raw!!.optJSONObject(i) ?: continue
        val id = node.optString("id").ifEmpty { continue }
        val period = node.optString("period", "day")
        val keepBase = sameDay || (period == "week" && sameWeek)
        val delta = WidgetOverlay.habitDelta(scope.overlay, scope.snapshot, id, todayKey)
        val baseValue = if (keepBase) node.optDouble("value", 0.0) else 0.0
        val value = baseValue + delta
        val step = if (node.has("step")) node.optDouble("step", 0.0).takeIf { it > 0.0 } else null
        val restToday = sameDay && node.optBoolean("restToday", false)

        // 按逻辑日读取预计算排期；快照过期且缺少当天排期时绝不误当成今天该打，只允许打开详情。
        val daySchedule = node.optJSONObject("days")?.optJSONObject(todayKey)
        val scheduleKnown: Boolean
        val dueToday: Boolean
        val scheduledToday: Boolean
        when {
          sameDay -> {
            scheduleKnown = true
            dueToday = node.optBoolean("dueToday", true)
            scheduledToday = node.optBoolean("scheduledToday", true)
          }
          daySchedule != null -> {
            scheduleKnown = true
            dueToday = daySchedule.optBoolean("due", false)
            scheduledToday = daySchedule.optBoolean("scheduled", false)
          }
          else -> {
            scheduleKnown = false
            dueToday = false
            scheduledToday = false
          }
        }

        items +=
          HabitItem(
            id = id,
            title = node.optString("title"),
            icon = node.optString("icon", "habit_check"),
            kind = node.optString("kind", "check"),
            atLeast = node.optBoolean("atLeast", true),
            period = period,
            dueToday = dueToday,
            scheduledToday = scheduledToday,
            scheduleKnown = scheduleKnown,
            restToday = restToday,
            baseValue = baseValue,
            value = value,
            goal = node.optDouble("goal", 1.0),
            unit = node.optString("unit"),
            step = step,
            stepLabel = node.optString("stepLabel").ifEmpty { null },
            baseValueShort = if (keepBase) node.optString("valueShort", "0") else "0",
            goalShort = node.optString("goalShort"),
            baseProgressLabel =
              if (keepBase) node.optString("progressLabel")
              else "0 ${node.optString("goalShort")}".trim(),
            streak = node.optInt("streak", 0),
            streakUnit = node.optString("streakUnit", "day"),
            weekDoneCount = node.optInt("weekDoneCount", 0),
            weekDots = node.optString("weekDots", "fffffff"),
            deltaApplied = if (keepBase) delta else value,
            colorsJson = node.optJSONObject("colors"),
          )
      }
      val dueItems = items.filter { it.dueToday }
      var optimisticDoneDelta = 0
      for (item in dueItems) {
        if (!item.baseSettledToday && item.settledToday) optimisticDoneDelta++
        else if (item.baseSettledToday && !item.settledToday) optimisticDoneDelta--
      }

      // 以快照里完整看板的汇总为基准（避免超过 16 项时截断总数），只叠加乐观更新变化。
      val dayTotals = section.optJSONObject("dailyTotals")?.optJSONObject(todayKey)
      val baseDueCount: Int
      val baseDoneCount: Int
      when {
        sameDay && section.has("dueCount") && section.has("doneCount") -> {
          baseDueCount = section.optInt("dueCount", dueItems.size).coerceAtLeast(dueItems.size)
          baseDoneCount = section.optInt("doneCount", 0)
        }
        dayTotals != null -> {
          baseDueCount = dayTotals.optInt("due", dueItems.size).coerceAtLeast(dueItems.size)
          baseDoneCount = dayTotals.optInt("done", 0)
        }
        else -> {
          baseDueCount = dueItems.size
          baseDoneCount = dueItems.count { it.baseSettledToday }
        }
      }
      val doneCount = (baseDoneCount + optimisticDoneDelta).coerceIn(0, baseDueCount)
      val weekPercent = section.optInt("weekPercent", 0).coerceIn(0, 100)
      return HabitBoardSnapshot(
        todayKey = todayKey,
        items = items,
        dueItems = dueItems,
        doneCount = doneCount,
        dueCount = baseDueCount,
        weekPercent = weekPercent,
      )
    }
  }
}
