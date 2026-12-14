package com.jotsy.diary.widgets.kinds

import android.net.Uri
import androidx.glance.action.Action
import androidx.glance.unit.ColorProvider
import com.jotsy.diary.widgets.WidgetDates
import com.jotsy.diary.widgets.WidgetLaunch
import com.jotsy.diary.widgets.WidgetScope
import com.jotsy.diary.widgets.WidgetShape

// 快速记录与单键快捷的数据部分：11 个动作的图标、形状、容器色、链接与 2×1 实时状态文案。

/** 动作在动作库里固定的几何形态：程序化形状 / 圆形 / 圆角方形。 */
internal enum class QuickActionGlyphStyle {
  SHAPE,
  CIRCLE,
  ROUNDED_SQUARE,
}

/** 一个动作：持久化 id、图标键、文字、打开链接与点按动作。 */
internal class QuickAction(
  val id: String,
  val icon: String,
  val label: String,
  val uri: Uri,
  val action: Action,
) {
  /** 动作库固定形状（无程序化形状时为 null，退回圆或圆角方）。 */
  val shape: WidgetShape?
    get() =
      when (id) {
        "write" -> WidgetShape.COOKIE9
        "camera" -> WidgetShape.CLOVER4
        "voice" -> WidgetShape.SUNNY
        "habit" -> WidgetShape.COOKIE12
        "focus" -> WidgetShape.COOKIE4
        "mindMap" -> WidgetShape.FLOWER
        else -> null
      }

  val glyphStyle: QuickActionGlyphStyle
    get() =
      when {
        shape != null -> QuickActionGlyphStyle.SHAPE
        id == "calendar" || id == "search" || id == "ai" -> QuickActionGlyphStyle.CIRCLE
        else -> QuickActionGlyphStyle.ROUNDED_SQUARE
      }

  /** 动作库固定的 (背景色, 前景色)，单键与多键共用。 */
  fun palette(scope: WidgetScope, isPrimary: Boolean = false): Pair<ColorProvider, ColorProvider> {
    val c = scope.colors
    return when (id) {
      "write" -> if (isPrimary) c.accent to c.onAccent else c.primaryTile to c.onPrimaryTile
      "camera" -> c.tertiaryTile to c.onTertiaryTile
      "voice" -> c.secondaryTile to c.onSecondaryTile
      "todo" -> c.neutralTile to c.onNeutralTile
      "calendar" -> c.neutralTile to c.onNeutralTile
      "search" -> c.neutralTile to c.onNeutralTile
      "browse" -> c.primaryTile to c.onPrimaryTile
      "habit" -> c.primaryTile to c.onPrimaryTile
      "focus" -> c.tertiaryTile to c.onTertiaryTile
      "mindMap" -> c.secondaryTile to c.onSecondaryTile
      "ai" -> c.tertiaryTile to c.onTertiaryTile
      else -> c.primaryTile to c.onPrimaryTile
    }
  }

  /** 单键 2×1 胶囊第二行当前状态文案；关闭状态开关时返回空串。 */
  fun liveStatus(scope: WidgetScope): String {
    if (!scope.showStatus()) return ""
    val snap = scope.snapshot
    return when (id) {
      "write",
      "camera",
      "voice" -> {
        val key = WidgetDates.key(scope.today)
        snap.section("today")?.optJSONObject("wordsLabel")?.optString(key)?.ifEmpty { null }
          ?: snap.string("todayNotWritten", scope.greeting())
      }
      "browse" -> {
        val key = WidgetDates.key(scope.today)
        val written =
          if (snap.redacted) null
          else snap.section("today")?.optJSONObject("wordsLabel")?.optString(key)?.ifEmpty { null }
        written ?: snap.string("shortcutStatusBrowse")
      }
      "todo" -> {
        val (open, _) = TodoEntry.read(scope)
        val today = scope.todoToday
        val todayOpen = open.count { it.due != null && !it.due.isAfter(today) }
        if (todayOpen == 0) snap.string("todoAllDone")
        else snap.plural("todosRemaining", todayOpen.toLong())
      }
      "habit" -> {
        val board = HabitBoardSnapshot.read(scope)
        if (board.dueCount > 0) snap.format("shortcutStatusHabit", board.doneCount, board.dueCount)
        else snap.string("habitsNoDueToday")
      }
      "focus" -> {
        val active = ActiveFocusInfo.read(scope)
        if (active != null) {
          active.subtitle(scope)
        } else {
          val section = snap.section("focus")
          val isToday = section?.optString("date") == WidgetDates.key(scope.todoToday)
          val minutes = if (isToday) section.optInt("minutes", 0) else 0
          snap.format("shortcutStatusFocus", minutes)
        }
      }
      "calendar" -> scope.eyebrow()
      "search" -> snap.string("shortcutStatusSearch")
      "mindMap" -> snap.string("shortcutStatusMindMap")
      "ai" -> snap.string("shortcutStatusAi")
      else -> ""
    }
  }

  companion object {
    fun listOf(scope: WidgetScope): List<QuickAction> {
      val snapshot = scope.snapshot
      val names = scope.content.optJSONArray("actions")
      val notebook = scope.content.optString("notebook").ifEmpty { null }
      val chapter = if (notebook != null) scope.content.optString("chapter").ifEmpty { null } else null
      fun launch(
        id: String,
        icon: String,
        label: String,
        target: String,
        params: Map<String, String?> = emptyMap(),
      ): QuickAction {
        val uri = WidgetLaunch.uri(target, params)
        return QuickAction(id, icon, label, uri, WidgetLaunch.action(scope.context, uri))
      }
      val result = ArrayList<QuickAction>()
      for (index in 0 until (names?.length() ?: 0)) {
        when (val name = names!!.optString(index)) {
          "write" ->
            result += launch(
              "write",
              "write",
              snapshot.string("actionWrite"),
              "write",
              mapOf("notebook" to notebook, "chapter" to chapter),
            )
          "camera",
          "voice" ->
            result += launch(
              name,
              name,
              snapshot.string(if (name == "camera") "actionCamera" else "actionVoice"),
              "write",
              mapOf("notebook" to notebook, "chapter" to chapter, "with" to name),
            )
          "todo" ->
            result += launch(
              "todo",
              "todo",
              snapshot.string("actionTodo"),
              "todo-new",
            )
          "calendar" ->
            result += launch(
              "calendar",
              "calendar",
              snapshot.string("actionCalendar"),
              "calendar",
              mapOf("day" to WidgetDates.key(scope.today)),
            )
          "search" ->
            result += launch(
              "search",
              "search",
              snapshot.string("actionSearch"),
              "search",
            )
          "browse" ->
            result += launch(
              "browse",
              "browse",
              snapshot.string("actionBrowse"),
              "browse",
            )
          "habit" ->
            result += launch(
              "habit",
              "habit",
              snapshot.string("actionHabit"),
              "habits",
            )
          "focus" ->
            result += launch(
              "focus",
              "play",
              snapshot.string("actionFocus"),
              "focus",
              mapOf("start" to "1"),
            )
          "mindMap" ->
            result += launch(
              "mindMap",
              "mindMap",
              snapshot.string("actionMindMap"),
              "write",
              mapOf("notebook" to notebook, "chapter" to chapter, "with" to "mind_map"),
            )
          "ai" ->
            result += launch(
              "ai",
              "ai",
              snapshot.string("actionAi"),
              "ai",
            )
        }
      }
      if (result.isEmpty()) {
        result += launch(
          "write",
          "write",
          snapshot.string("actionWrite"),
          "write",
          mapOf("notebook" to notebook, "chapter" to chapter),
        )
      }
      return result
    }
  }
}

internal fun WidgetScope.showLabels() = content.optBoolean("labels", true)

internal fun WidgetScope.showGreeting() = content.optBoolean("greeting", true)

internal fun WidgetScope.showStatus() =
  if (content.has("status")) content.optBoolean("status", true) else showGreeting()

/** 此刻的问候：5–11 点早上，11–18 点下午，18–23 点晚上，其余深夜。 */
internal fun WidgetScope.greeting(): String =
  when (now.hour) {
    in 5..10 -> snapshot.string("greetingMorning")
    in 11..17 -> snapshot.string("greetingAfternoon")
    in 18..22 -> snapshot.string("greetingEvening")
    else -> snapshot.string("greetingNight")
  }

/** 眉标日期：“11月15日 · 周六”。 */
internal fun WidgetScope.eyebrow(): String {
  val entry =
    snapshot.section("today")?.optJSONObject("days")?.optJSONObject(WidgetDates.key(today))
  val monthDay = entry?.optString("monthDay")?.ifEmpty { null }
  val weekday = entry?.optString("weekdayShort")?.ifEmpty { null }
  return listOfNotNull(monthDay, weekday).joinToString(" · ").ifEmpty {
    "${today.monthValue}/${today.dayOfMonth}"
  }
}
