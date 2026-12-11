package com.jotsy.diary.widgets

import android.content.Context
import android.content.SharedPreferences
import java.util.UUID
import org.json.JSONArray
import org.json.JSONObject

/**
 * 桌面上操作的乐观更新：点了心情脸，立刻按新值重画，不等 Dart 写库、重建快照
 * （后台引擎冷启动要一两秒）。
 *
 * 存在 `HomeWidgetPreferences` 的 [KEY]：`{"moods": {"YYYY-MM-DD": {"m": 心情或空串, "at": 毫秒}}}`。
 * 只有比快照构建时刻（[WidgetSnapshot.builtAt]）新的条目才覆盖快照：Dart 写完库、重建
 * 快照后，快照里已经是新值，旧条目自然失效，不需要专门清理（每次写入时顺手删掉过期的）。
 */
object WidgetOverlay {
  const val KEY = "jotsy.widgets.overlay"

  /** 覆盖后的这天的心情：有更新的乐观值时取它（空串为已取消），否则取快照。 */
  fun mood(overlay: JSONObject?, snapshot: WidgetSnapshot, day: String): String? {
    val entry = overlay?.optJSONObject("moods")?.optJSONObject(day)
    if (entry != null && entry.optLong("at") > snapshot.builtAt) {
      return entry.optString("m").ifEmpty { null }
    }
    return snapshot.section("today")?.optJSONObject("moods")?.optString(day)?.ifEmpty { null }
  }

  /** 心情月历上这天的心情段：有更新的乐观值时按它（取消则退回快照里日记的平均）。 */
  fun moodBand(overlay: JSONObject?, snapshot: WidgetSnapshot, day: String, fallback: Int?): Int? {
    val entry = overlay?.optJSONObject("moods")?.optJSONObject(day)
    if (entry == null || entry.optLong("at") <= snapshot.builtAt) return fallback
    val mood = entry.optString("m")
    return if (mood.isEmpty()) fallback else WidgetMoodFace.MOODS.indexOf(mood).takeIf { it >= 0 }
  }

  /** 桌面上刚勾选 / 取消的待办：true 已完成，false 恢复为未完成，null 没有更新的乐观值。 */
  fun todoDone(overlay: JSONObject?, snapshot: WidgetSnapshot, todoId: String): Boolean? {
    val entry = overlay?.optJSONObject("todos")?.optJSONObject(todoId) ?: return null
    if (entry.optLong("at") <= snapshot.builtAt) return null
    return entry.optBoolean("done")
  }

  /** 记下一次待办的乐观更新。 */
  fun putTodo(context: Context, todoId: String, done: Boolean) =
    put(context, "todos", todoId, JSONObject().put("done", done))

  /**
   * 桌面上刚记的打卡增量：按单次点按（各自保留 `op` 与 `at`）逐笔对账，
   * 只要某笔 `op` 已进入快照的 `ops` 或早于快照构建时刻即移除，不影响后一笔尚未入库的点击。
   */
  fun habitDelta(overlay: JSONObject?, snapshot: WidgetSnapshot, habitId: String, day: String): Double {
    val habits = overlay?.optJSONObject("habits") ?: return 0.0
    val appliedOps = snapshot.habitCheckinIds(habitId)
    val rawArray = habits.optJSONArray(habitId)
    if (rawArray != null) {
      var sum = 0.0
      for (i in 0 until rawArray.length()) {
        val entry = rawArray.optJSONObject(i) ?: continue
        if (!isHabitEntryPending(entry, snapshot, appliedOps, day)) continue
        val step = entry.optDouble("delta", 0.0)
        if (step.isFinite() && step > 0.0) sum += step
      }
      return sum
    }
    // 兼容旧格式单对象。
    val legacy = habits.optJSONObject(habitId) ?: return 0.0
    if (legacy.optLong("at") <= snapshot.builtAt) return 0.0
    if (legacy.optString("day") != day) return 0.0
    return legacy.optDouble("delta", 0.0).takeIf { it.isFinite() && it > 0.0 } ?: 0.0
  }

  /** 记录单次打卡乐观增量，保留各自的操作号 [opId] 与点击时刻 [atMs]。 */
  fun addHabitDelta(
    context: Context,
    habitId: String,
    day: String,
    step: Double,
    opId: String = UUID.randomUUID().toString(),
    atMs: Long = System.currentTimeMillis(),
  ) {
    if (!step.isFinite() || step <= 0.0) return
    val preferences = WidgetState.homeWidgetPreferences(context)
    val snapshot = WidgetSnapshot.read(preferences)
    val root = read(preferences) ?: JSONObject()
    val habits = root.optJSONObject("habits") ?: JSONObject()
    val appliedOps = snapshot.habitCheckinIds(habitId)
    val kept = JSONArray()

    val existingArray = habits.optJSONArray(habitId)
    if (existingArray != null) {
      for (i in 0 until existingArray.length()) {
        val entry = existingArray.optJSONObject(i) ?: continue
        if (isHabitEntryPending(entry, snapshot, appliedOps, day)) {
          kept.put(entry)
        }
      }
    } else {
      val legacy = habits.optJSONObject(habitId)
      if (legacy != null && legacy.optString("day") == day && legacy.optLong("at") > snapshot.builtAt) {
        kept.put(legacy)
      }
    }

    kept.put(
      JSONObject()
        .put("op", opId)
        .put("day", day)
        .put("delta", step)
        .put("at", atMs),
    )
    habits.put(habitId, kept)
    root.put("habits", habits)
    preferences.edit().putString(KEY, root.toString()).apply()
  }

  private fun isHabitEntryPending(
    entry: JSONObject,
    snapshot: WidgetSnapshot,
    appliedOps: Set<String>,
    day: String,
  ): Boolean {
    if (entry.optString("day") != day) return false
    val op = entry.optString("op")
    if (op.isNotEmpty() && op in appliedOps) return false
    val at = entry.optLong("at", 0L)
    return if (op.isNotEmpty()) at >= snapshot.builtAt else at > snapshot.builtAt
  }

  fun read(preferences: SharedPreferences): JSONObject? =
    try {
      preferences.getString(KEY, null)?.let { JSONObject(it) }
    } catch (_: Exception) {
      null
    }

  /** 记下一次心情的乐观更新（[mood] 为空串表示取消）。 */
  fun putMood(context: Context, day: String, mood: String) =
    put(context, "moods", day, JSONObject().put("m", mood))

  /** 在 [group]（moods / todos）里记下 [key] 的新值，带上此刻；顺手删掉已被快照追上的旧条目。 */
  private fun put(context: Context, group: String, key: String, value: JSONObject) {
    val preferences = WidgetState.homeWidgetPreferences(context)
    val snapshot = WidgetSnapshot.read(preferences)
    val root = read(preferences) ?: JSONObject()
    val entries = root.optJSONObject(group) ?: JSONObject()
    val stale = entries.keys().asSequence().filter {
      (entries.optJSONObject(it)?.optLong("at") ?: 0L) <= snapshot.builtAt
    }.toList()
    stale.forEach { entries.remove(it) }
    entries.put(key, value.put("at", System.currentTimeMillis()))
    root.put(group, entries)
    preferences.edit().putString(KEY, root.toString()).apply()
  }
}
