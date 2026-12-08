package com.jotsy.diary.widgets

import android.content.Context
import java.time.LocalDate
import java.time.LocalDateTime
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/** 校验桌面小组件快照的跨日分界解析与 `diaryToday` / `todoToday` 独立归日。 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class WidgetDayBoundaryTest {
  @Before
  fun setUp() {
    WidgetSnapshot.clearCache()
    prefs().edit().clear().commit()
  }

  @After
  fun tearDown() {
    WidgetSnapshot.clearCache()
    prefs().edit().clear().commit()
  }

  private fun prefs() =
    RuntimeEnvironment.getApplication()
      .getSharedPreferences("WidgetDayBoundaryTestPrefs", Context.MODE_PRIVATE)

  private fun readSnapshot(json: JSONObject): WidgetSnapshot {
    WidgetSnapshot.clearCache()
    prefs().edit().putString(WidgetSnapshot.KEY, json.toString()).commit()
    return WidgetSnapshot.read(prefs())
  }

  @Test
  fun omittedDayStartHoursDefaultToMidnight() {
    val snapshot = readSnapshot(JSONObject().put("locale", "zh"))
    val overnight = LocalDateTime.of(2026, 12, 9, 1, 30)

    assertEquals(0, snapshot.diaryDayStartHour)
    assertEquals(0, snapshot.todoDayStartHour)
    assertEquals(LocalDate.of(2026, 12, 9), snapshot.diaryToday(overnight))
    assertEquals(LocalDate.of(2026, 12, 9), snapshot.todoToday(overnight))
  }

  @Test
  fun diaryAndTodoBoundariesShiftIndependentlyAcrossCutoff() {
    val snapshot =
      readSnapshot(
        JSONObject()
          .put("locale", "zh")
          .put("diaryDayStartHour", 4)
          .put("todoDayStartHour", 0),
      )

    val beforeCutoff = LocalDateTime.of(2026, 12, 9, 3, 59)
    val atCutoff = LocalDateTime.of(2026, 12, 9, 4, 0)

    assertEquals(LocalDate.of(2026, 12, 8), snapshot.diaryToday(beforeCutoff))
    assertEquals(LocalDate.of(2026, 12, 9), snapshot.todoToday(beforeCutoff))

    assertEquals(LocalDate.of(2026, 12, 9), snapshot.diaryToday(atCutoff))
    assertEquals(LocalDate.of(2026, 12, 9), snapshot.todoToday(atCutoff))
  }

  @Test
  fun clampsOutOfRangeDayStartHours() {
    val snapshot =
      readSnapshot(
        JSONObject()
          .put("diaryDayStartHour", 99)
          .put("todoDayStartHour", -5),
      )

    assertEquals(6, snapshot.diaryDayStartHour)
    assertEquals(0, snapshot.todoDayStartHour)
  }
}
