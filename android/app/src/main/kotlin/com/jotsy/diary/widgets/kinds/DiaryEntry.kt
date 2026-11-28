package com.jotsy.diary.widgets.kinds

import com.jotsy.diary.widgets.WidgetDates
import com.jotsy.diary.widgets.WidgetScope
import com.jotsy.diary.widgets.WidgetSnapshot
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import org.json.JSONArray

/**
 * 快照 `diaries` 一节里的一篇日记（home_widget_diary_sections.dart），那年今日、最近日记与
 * 今日速览共用。
 */
class DiaryEntry private constructor(
  val id: String,
  val title: String,
  private val excerpt: String,
  val created: LocalDate?,
  val day: Int,
  val month: String,
  val monthDay: String,
  val date: String,
  val time: String?,
  val weekdayShort: String?,
  val mood: String?,
  val moodBand: Int?,
  val photo: String?,
  val label: String?,
  val shortLabel: String?,
) {
  /** 大字那一行：标题；没有标题时用正文开头，都没有时“记录了一则内容”。 */
  fun headline(snapshot: WidgetSnapshot): String =
    title.ifEmpty { excerpt.ifEmpty { snapshot.string("untitled") } }

  /** 标题下面的摘要：没有标题时正文已经当了标题，不再重复。 */
  val body: String?
    get() = if (title.isEmpty()) null else excerpt.ifEmpty { null }

  /** 最近日记里的日期说法：今天 / 昨天，本周内写星期，今年的写月日，往年的写完整日期。 */
  fun relativeDate(scope: WidgetScope): String {
    val created = created ?: return monthDay
    val diff = ChronoUnit.DAYS.between(created, scope.today)
    return when {
      diff == 0L -> scope.snapshot.string("todoToday", monthDay)
      diff == 1L -> scope.snapshot.string("todoYesterday", monthDay)
      diff in 2L..6L && !weekdayShort.isNullOrEmpty() -> weekdayShort
      else -> if (created.year == scope.today.year) monthDay else date
    }
  }

  /** 头条照片上的时间签：今天带时刻（“今天 07:20”），其余为相对日期。 */
  fun relativeTime(scope: WidgetScope): String {
    val base = relativeDate(scope)
    val diff = created?.let { ChronoUnit.DAYS.between(it, scope.today) }
    return if (diff == 0L && !time.isNullOrEmpty()) "$base $time" else base
  }

  companion object {
    private fun read(
      snapshot: WidgetSnapshot,
      id: String,
      label: String?,
      shortLabel: String? = null,
    ): DiaryEntry? {
      val node = snapshot.section("diaries")?.optJSONObject(id) ?: return null
      val band = if (node.has("moodBand")) node.optInt("moodBand", -1).takeIf { it in 0..4 } else null
      return DiaryEntry(
        id = id,
        title = node.optString("title"),
        excerpt = node.optString("excerpt"),
        created = runCatching { LocalDate.parse(node.optString("created")) }.getOrNull(),
        day = node.optInt("day"),
        month = node.optString("month"),
        monthDay = node.optString("monthDay"),
        date = node.optString("date"),
        time = node.optString("time").ifEmpty { null },
        weekdayShort = node.optString("weekdayShort").ifEmpty { null },
        mood = node.optString("mood").ifEmpty { null },
        moodBand = band,
        photo = node.optString("photo").ifEmpty { null },
        label = label?.ifEmpty { null },
        shortLabel = shortLabel?.ifEmpty { null },
      )
    }

    fun onThisDay(
      scope: WidgetScope,
      match: String = scope.content.optString("match", "sameDay"),
    ): List<DiaryEntry>? {
      val days = scope.snapshot.section("onThisDay")?.optJSONObject("days") ?: return null
      val day = days.optJSONObject(WidgetDates.key(scope.today)) ?: return null
      val list = day.optJSONArray(match) ?: day.optJSONArray("sameDay") ?: JSONArray()
      return (0 until list.length()).mapNotNull { index ->
        val item = list.optJSONObject(index) ?: return@mapNotNull null
        read(
          scope.snapshot,
          item.optString("id"),
          item.optString("label"),
          item.optString("shortLabel"),
        )
      }
    }

    fun byId(snapshot: WidgetSnapshot, id: String): DiaryEntry? = read(snapshot, id, null)

    fun recent(scope: WidgetScope): List<DiaryEntry> {
      val recent = scope.snapshot.section("recent") ?: return emptyList()
      val list =
        recent.optJSONArray(scope.content.optString("source", "all"))
          ?: recent.optJSONArray("all")
          ?: return emptyList()
      return (0 until list.length()).mapNotNull { read(scope.snapshot, list.optString(it), null) }
    }
  }
}
