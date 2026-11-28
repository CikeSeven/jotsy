package com.jotsy.diary.widgets.kinds

import com.jotsy.diary.widgets.WidgetScope
import java.time.LocalDate
import java.time.temporal.ChronoUnit

/**
 * 快照「写作统计」一节（home_widget_stats_section.dart）按本机日期读出来的样子。
 */
class WritingStats private constructor(
  val streak: Int,
  val longestStreak: Int,
  val wroteToday: Boolean,
  val monthEntries: String,
  val monthEntriesCount: Int,
  val monthWords: String,
  val monthSummary: String,
  val yearEntries: String,
  val halfYearRange: String,
  private val heatStart: LocalDate?,
  private val levels: String,
) {
  fun heatLevels(today: LocalDate, weeks: Int): IntArray {
    val start = heatStart ?: return IntArray(weeks * 7) { -1 }
    val offset = Math.floorMod(ChronoUnit.DAYS.between(start, today), 7L).toInt()
    val gridStart = today.minusDays(offset.toLong() + 7L * (weeks - 1))
    return IntArray(weeks * 7) { index ->
      val day = gridStart.plusDays(index.toLong())
      if (day.isAfter(today)) {
        -1
      } else {
        val at = ChronoUnit.DAYS.between(start, day)
        if (at >= 0 && at < levels.length) levels[at.toInt()].digitToIntOrNull() ?: 0 else 0
      }
    }
  }

  companion object {
    fun read(scope: WidgetScope): WritingStats? {
      val section = scope.snapshot.section("stats") ?: return null
      val today = scope.today
      val streakEnd = runCatching { LocalDate.parse(section.optString("streakEnd")) }.getOrNull()
      val gap = streakEnd?.let { ChronoUnit.DAYS.between(it, today) }
      val streak = if (gap != null && gap in 0L..1L) section.optInt("streak") else 0
      val longest = maxOf(streak, section.optInt("longestStreak", streak))
      val month = "%04d-%02d".format(java.util.Locale.ROOT, today.year, today.monthValue)
      val sameMonth = section.optString("month") == month
      val sameYear = section.optInt("year") == today.year
      val heat = section.optJSONObject("heat")
      val basis = scope.content.optString("basis", "entries")
      val monthEntries = if (sameMonth) section.optString("monthEntries", "0") else "0"
      val monthWords = if (sameMonth) section.optString("monthWords", "0") else "0"
      return WritingStats(
        streak = streak,
        longestStreak = longest,
        wroteToday = gap == 0L && streak > 0,
        monthEntries = monthEntries,
        monthEntriesCount = if (sameMonth) section.optInt("monthEntriesCount", 0) else 0,
        monthWords = monthWords,
        monthSummary =
          if (sameMonth) section.optString("monthSummary").ifEmpty { "$monthEntries · $monthWords" }
          else "0 · 0",
        yearEntries = if (sameYear) section.optString("yearEntries", "0") else "0",
        halfYearRange = section.optString("halfYearRange"),
        heatStart = heat?.let { runCatching { LocalDate.parse(it.optString("start")) }.getOrNull() },
        levels = heat?.optString(if (basis == "words") "words" else "entries").orEmpty(),
      )
    }
  }
}
