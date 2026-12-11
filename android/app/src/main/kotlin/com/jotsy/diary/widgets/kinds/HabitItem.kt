package com.jotsy.diary.widgets.kinds

import androidx.compose.ui.graphics.Color
import androidx.glance.color.ColorProvider
import androidx.glance.unit.ColorProvider
import com.jotsy.diary.widgets.WidgetDates
import com.jotsy.diary.widgets.WidgetOverlay
import com.jotsy.diary.widgets.WidgetScope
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
  val restToday: Boolean,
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

  /** “至多”类超过目标时弧线与图标换 danger 色。 */
  val over: Boolean
    get() = !restToday && !atLeast && goal > 0.0 && value > goal

  /** 今天这张卡是否算达成（与 Dart TodoHabitEntry.settledToday 同口径）。 */
  val settledToday: Boolean
    get() = restToday || (if (atLeast) reached else !over)

  /** 可以直接在桌面上点圆环记一次：非休息日、有快捷加量步长。 */
  val canQuickLog: Boolean
    get() = !restToday && step != null && step > 0.0

  /** 是否属于单选时“今天不用打”的计划外日子。 */
  val isOffToday: Boolean
    get() = !restToday && !dueToday && !scheduledToday && period == "day"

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
    if (scope.style.background == "vivid") {
      return HabitVisualColors(accent = c.accent, onAccent = c.onAccent, track = c.track)
    }
    if (over) {
      return HabitVisualColors(accent = c.danger, onAccent = c.onAccent, track = c.track)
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
  companion object {
    fun read(scope: WidgetScope): HabitBoardSnapshot {
      val todayKey = WidgetDates.key(scope.todoToday)
      val section = scope.snapshot.section("habits")
      if (section == null) {
        return HabitBoardSnapshot(todayKey, emptyList(), emptyList(), 0, 0, 0)
      }
      val sameDay = section.optString("date") == todayKey
      val raw = section.optJSONArray("items")
      val items = ArrayList<HabitItem>()
      for (i in 0 until (raw?.length() ?: 0)) {
        val node = raw!!.optJSONObject(i) ?: continue
        val id = node.optString("id").ifEmpty { continue }
        val period = node.optString("period", "day")
        val delta = WidgetOverlay.habitDelta(scope.overlay, scope.snapshot, id, todayKey)
        val baseValue = if (sameDay || period == "week") node.optDouble("value", 0.0) else 0.0
        val value = baseValue + delta
        val step = if (node.has("step")) node.optDouble("step", 0.0).takeIf { it > 0.0 } else null
        val restToday = sameDay && node.optBoolean("restToday", false)
        val dueToday = if (sameDay) node.optBoolean("dueToday", true) else true
        val scheduledToday = if (sameDay) node.optBoolean("scheduledToday", true) else true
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
            restToday = restToday,
            value = value,
            goal = node.optDouble("goal", 1.0),
            unit = node.optString("unit"),
            step = step,
            stepLabel = node.optString("stepLabel").ifEmpty { null },
            baseValueShort = if (sameDay || period == "week") node.optString("valueShort", "0") else "0",
            goalShort = node.optString("goalShort"),
            baseProgressLabel =
              if (sameDay || period == "week") node.optString("progressLabel")
              else "0 ${node.optString("goalShort")}".trim(),
            streak = node.optInt("streak", 0),
            streakUnit = node.optString("streakUnit", "day"),
            weekDoneCount = node.optInt("weekDoneCount", 0),
            weekDots = node.optString("weekDots", "fffffff"),
            deltaApplied = if (sameDay || period == "week") delta else value,
            colorsJson = node.optJSONObject("colors"),
          )
      }
      val dueItems = items.filter { it.dueToday }
      val doneCount = dueItems.count { it.settledToday }
      val weekPercent = section.optInt("weekPercent", 0).coerceIn(0, 100)
      return HabitBoardSnapshot(
        todayKey = todayKey,
        items = items,
        dueItems = dueItems,
        doneCount = doneCount,
        dueCount = dueItems.size,
        weekPercent = weekPercent,
      )
    }
  }
}
