package com.jotsy.diary.widgets.kinds

import com.jotsy.diary.widgets.WidgetScope
import java.time.LocalDate
import java.time.temporal.ChronoUnit

/**
 * 写作统计主数字呈现信息（用于 1×1 / 2×1 / 2×2 / 4×1 与 4×2 / 4×4 三格联动）。
 */
internal data class PrimaryStatInfo(
  val metric: String,
  val icon: String,
  /** 完整数字（用于 2×1 / 2×2 大号位，如 "1,284"、"286,420"、"7"）。 */
  val displayValue: String,
  /** 1×1 爆炸形内紧凑数字（超 4 位缩写，如 "1284"、"28.6万"）。 */
  val compactValue: String,
  /** 1×1 爆炸形内短单位（天 / 篇 / 字）。 */
  val unitShort: String,
  /** 主标题（如“连续记录” / “写过的天数” / “累计字数”）。 */
  val title: String,
  /** 2×1 / 2×2 主副文案（如“最长 23 天” / “始于 2023 年 3 月”）。 */
  val subtitle: String,
  /** 2×2 右上角小标签 + 数值（可选）。 */
  val cornerLabel: String?,
  val cornerValue: String?,
  /** 2×1 / 2×2 是否适合放进爆炸形里（短数字 ≤ 4 字符放形状内，长数字放形状外）。 */
  val fitsInBadge: Boolean,
)

internal data class StatColumnItem(val value: String, val label: String)

/**
 * 快照「写作统计」一节（home_widget_stats_section.dart）按本机日期读出来的样子。
 */
class WritingStats private constructor(
  val streak: Int,
  val longestStreak: Int,
  val wroteToday: Boolean,
  val writtenDays: String,
  val writtenDaysCount: Int,
  val writtenDaysCompact: String,
  val totalEntries: String,
  val totalEntriesCount: Int,
  val totalEntriesCompact: String,
  val totalWords: String,
  val totalWordsCount: Int,
  val totalWordsCompact: String,
  val firstWrittenLabel: String,
  val monthEntries: String,
  val monthEntriesCount: Int,
  val monthEntriesCompact: String,
  val monthWords: String,
  val monthWordsCount: Int,
  val monthWordsCompact: String,
  val monthSummary: String,
  val yearEntries: String,
  val yearEntriesCount: Int,
  val yearEntriesCompact: String,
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

  internal fun primary(scope: WidgetScope): PrimaryStatInfo {
    val snap = scope.snapshot
    val metric = scope.content.optString("metric", "streak")
    val sinceOrEmpty = firstWrittenLabel.ifEmpty { snap.string("statsNoEntriesYet") }
    return when (metric) {
      "writtenDays" -> {
        val fits = writtenDays.length <= 4
        PrimaryStatInfo(
          metric = metric,
          icon = "calendarCheck",
          displayValue = writtenDays,
          compactValue = writtenDaysCompact,
          unitShort = snap.string("statsUnitDays"),
          title = snap.string("statsMetricWrittenDays"),
          subtitle = sinceOrEmpty,
          cornerLabel = null,
          cornerValue = null,
          fitsInBadge = fits,
        )
      }
      "totalEntries" -> {
        val fits = totalEntries.length <= 4
        PrimaryStatInfo(
          metric = metric,
          icon = "diary",
          displayValue = totalEntries,
          compactValue = totalEntriesCompact,
          unitShort = snap.string("statsUnitEntries"),
          title = snap.string("statsMetricTotalEntries"),
          subtitle = snap.format("statsMonthDelta", monthEntries),
          cornerLabel = snap.string("statsMonthLabel"),
          cornerValue = "+$monthEntries",
          fitsInBadge = fits,
        )
      }
      "totalWords" -> {
        val fits = totalWords.length <= 4
        PrimaryStatInfo(
          metric = metric,
          icon = "words",
          displayValue = totalWords,
          compactValue = totalWordsCompact,
          unitShort = snap.string("statsUnitWords"),
          title = snap.string("statsMetricTotalWords"),
          subtitle = snap.format("statsMonthDelta", monthWords),
          cornerLabel = snap.string("statsMonthLabel"),
          cornerValue = "+$monthWords",
          fitsInBadge = fits,
        )
      }
      "monthEntries" -> {
        val fits = monthEntries.length <= 4
        PrimaryStatInfo(
          metric = metric,
          icon = "diary",
          displayValue = monthEntries,
          compactValue = monthEntriesCompact,
          unitShort = snap.string("statsUnitEntries"),
          title = snap.string("statsMetricMonthEntries"),
          subtitle = monthSummary,
          cornerLabel = snap.string("statsYearShort"),
          cornerValue = yearEntries,
          fitsInBadge = fits,
        )
      }
      "monthWords" -> {
        val fits = monthWords.length <= 4
        PrimaryStatInfo(
          metric = metric,
          icon = "words",
          displayValue = monthWords,
          compactValue = monthWordsCompact,
          unitShort = snap.string("statsUnitWords"),
          title = snap.string("statsMetricMonthWords"),
          subtitle = monthSummary,
          cornerLabel = snap.string("statsMonthShort"),
          cornerValue = monthEntries,
          fitsInBadge = fits,
        )
      }
      "yearEntries" -> {
        val fits = yearEntries.length <= 4
        PrimaryStatInfo(
          metric = metric,
          icon = "diary",
          displayValue = yearEntries,
          compactValue = yearEntriesCompact,
          unitShort = snap.string("statsUnitEntries"),
          title = snap.string("statsMetricYearEntries"),
          subtitle = monthSummary,
          cornerLabel = snap.string("statsTotalEntriesShort"),
          cornerValue = totalEntries,
          fitsInBadge = fits,
        )
      }
      else -> {
        val streakStr = streak.toString()
        val unit = snap.plural("streakUnit", streak.toLong()).replace(streakStr, "").trim()
        PrimaryStatInfo(
          metric = "streak",
          icon = "streak",
          displayValue = streakStr,
          compactValue = streakStr,
          unitShort = snap.string("statsUnitDays"),
          title = snap.string("glanceStreakLabel").ifEmpty { unit },
          subtitle = snap.plural("statsLongest", longestStreak.toLong()),
          cornerLabel = snap.string("statsBestLabel"),
          cornerValue = longestStreak.toString(),
          fitsInBadge = streakStr.length <= 4,
        )
      }
    }
  }

  /**
   * 4×1 / 4×2 / 4×4 底部三项计数：确保不与前两项（本月篇、本月字）重复，且当选了累计/写过天数时带出。
   */
  internal fun trioColumns(scope: WidgetScope, isPill: Boolean): List<StatColumnItem> {
    val snap = scope.snapshot
    val metric = scope.content.optString("metric", "streak")
    val first = StatColumnItem(monthEntries, snap.string(if (isPill) "statsMonthShort" else "statsMonthShort"))
    val second = StatColumnItem(monthWords, snap.string("statsMonthWordsShort"))
    val third =
      when (metric) {
        "writtenDays" -> StatColumnItem(writtenDays, snap.string("statsWrittenDaysShort"))
        "totalEntries" -> StatColumnItem(totalEntries, snap.string("statsTotalEntriesShort"))
        "totalWords" -> StatColumnItem(totalWords, snap.string("statsTotalWordsShort"))
        "monthEntries" -> StatColumnItem(totalEntries, snap.string("statsTotalEntriesShort"))
        "monthWords" -> StatColumnItem(totalWords, snap.string("statsTotalWordsShort"))
        "yearEntries" -> StatColumnItem(yearEntries, snap.string("statsYearShort"))
        else ->
          if (isPill) StatColumnItem(totalEntries, snap.string("statsTotalEntriesShort"))
          else StatColumnItem(yearEntries, snap.string("statsYearShort"))
      }
    return listOf(first, second, third)
  }

  /** 4×4 底部三块完整标签。 */
  internal fun largeTrio(scope: WidgetScope): List<StatColumnItem> {
    val snap = scope.snapshot
    val metric = scope.content.optString("metric", "streak")
    val first = StatColumnItem(monthEntries, snap.string("statsMonthEntries"))
    val second = StatColumnItem(monthWords, snap.string("statsMonthWords"))
    val third =
      when (metric) {
        "writtenDays" -> StatColumnItem(writtenDays, snap.string("statsMetricWrittenDays"))
        "totalEntries", "monthEntries" -> StatColumnItem(totalEntries, snap.string("statsMetricTotalEntries"))
        "totalWords", "monthWords" -> StatColumnItem(totalWords, snap.string("statsMetricTotalWords"))
        else -> StatColumnItem(yearEntries, snap.string("statsYearEntries"))
      }
    return listOf(first, second, third)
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
      val yearEntries = if (sameYear) section.optString("yearEntries", "0") else "0"
      val writtenDays = section.optString("writtenDays").ifEmpty { streak.toString() }
      val totalEntries = section.optString("totalEntries").ifEmpty { yearEntries }
      val totalWords = section.optString("totalWords").ifEmpty { monthWords }
      return WritingStats(
        streak = streak,
        longestStreak = longest,
        wroteToday = gap == 0L && streak > 0,
        writtenDays = writtenDays,
        writtenDaysCount = section.optInt("writtenDaysCount", streak),
        writtenDaysCompact = section.optString("writtenDaysCompact").ifEmpty { writtenDays },
        totalEntries = totalEntries,
        totalEntriesCount = section.optInt("totalEntriesCount", 0),
        totalEntriesCompact = section.optString("totalEntriesCompact").ifEmpty { totalEntries },
        totalWords = totalWords,
        totalWordsCount = section.optInt("totalWordsCount", 0),
        totalWordsCompact = section.optString("totalWordsCompact").ifEmpty { totalWords },
        firstWrittenLabel = section.optString("firstWrittenLabel"),
        monthEntries = monthEntries,
        monthEntriesCount = if (sameMonth) section.optInt("monthEntriesCount", 0) else 0,
        monthEntriesCompact = if (sameMonth) section.optString("monthEntriesCompact").ifEmpty { monthEntries } else "0",
        monthWords = monthWords,
        monthWordsCount = if (sameMonth) section.optInt("monthWordsCount", 0) else 0,
        monthWordsCompact = if (sameMonth) section.optString("monthWordsCompact").ifEmpty { monthWords } else "0",
        monthSummary =
          if (sameMonth) section.optString("monthSummary").ifEmpty { "$monthEntries · $monthWords" }
          else "0 · 0",
        yearEntries = yearEntries,
        yearEntriesCount = if (sameYear) section.optInt("yearEntriesCount", 0) else 0,
        yearEntriesCompact = if (sameYear) section.optString("yearEntriesCompact").ifEmpty { yearEntries } else "0",
        halfYearRange = section.optString("halfYearRange"),
        heatStart = heat?.let { runCatching { LocalDate.parse(it.optString("start")) }.getOrNull() },
        levels = heat?.optString(if (basis == "words") "words" else "entries").orEmpty(),
      )
    }
  }
}
