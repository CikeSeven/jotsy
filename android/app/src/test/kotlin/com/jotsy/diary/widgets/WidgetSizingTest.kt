package com.jotsy.diary.widgets

import android.appwidget.AppWidgetProviderInfo
import android.view.View
import android.view.ViewGroup
import android.widget.ImageView
import android.widget.TextView
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.glance.appwidget.SizeMode
import com.jotsy.diary.R
import com.jotsy.diary.widgets.kinds.FocusWidget
import com.jotsy.diary.widgets.kinds.HabitsWidget
import com.jotsy.diary.widgets.kinds.NotebookWidget
import com.jotsy.diary.widgets.kinds.QuickCaptureWidget
import com.jotsy.diary.widgets.kinds.TimeProgressWidget
import com.jotsy.diary.widgets.kinds.TodayWidget
import com.jotsy.diary.widgets.kinds.WritingStatsWidget
import kotlin.math.abs
import kotlin.math.roundToInt
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.xmlpull.v1.XmlPullParser

/**
 * 桌面小组件尺寸与宽度自适应回归测试（对应 #462）：
 * - 所有桌面实例采用 `SizeMode.Exact` 按启动器实际容器宽高组合，避免被锁死在 250dp；
 * - 即使启动器未及时上报精确宽度（按 250dp 组合却在 360dp 容器展开），波浪进度条与单动作主卡
 *   也应弹性铺满，不出现右侧大块空白；
 * - 默认 4 列宽的 `widget_info_*.xml` 具备足够的 `minWidth`（≥ 276dp）并允许横向缩放，避免
 *   大屏 4 列桌面落成 3 列且无法拉宽。
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30, 34])
class WidgetSizingTest {
  @Test
  fun allWidgetsUseExactDesktopSizeModeAndResponsivePreviewSizeMode() {
    for (kind in WidgetKinds.receiverClasses.keys) {
      val widget = WidgetKinds.create(kind)!!
      assertEquals("$kind sizeMode should be Exact", SizeMode.Exact, widget.sizeMode)
      assertTrue(
        "$kind previewSizeMode should be Responsive",
        widget.previewSizeMode is SizeMode.Responsive,
      )
    }
  }

  @Test
  fun timeProgressWideAlignsPercentColumnToRightEdgeInExactAndStretchedContainers() {
    val context = RuntimeEnvironment.getApplication()
    val snapshot = WidgetRenderSupport.fixture(context)
    val style = WidgetRenderSupport.styles.getValue("surface")
    val scenarios =
      listOf(
        // 主流程：SizeMode.Exact 拿到 4 列大屏手机的真实宽度（360dp）。
        DpSize(360.dp, 160.dp) to DpSize(360.dp, 160.dp),
        // 边界路径：旧档位 250dp 组合但在 360dp 宽容器中展开（#462 现场）。
        DpSize(250.dp, 150.dp) to DpSize(360.dp, 160.dp),
      )

    for (isDark in listOf(false, true)) {
      val themed = WidgetRenderSupport.themed(context, isDark)
      val density = themed.resources.displayMetrics.density
      val instance = WidgetRenderSupport.instance(snapshot, TimeProgressWidget.KIND, style)
      val state = WidgetPreviewState(snapshot, instance, now = snapshot.builtAtDateTime())

      for ((composeSize, layoutSize) in scenarios) {
        val root = WidgetRenderSupport.render(themed, TimeProgressWidget(), composeSize, state, layoutSize)
        val texts = collectViews<TextView>(root)
        val headerClock =
          texts.firstOrNull { it.text.toString().contains(":") }
            ?: error("missing header clock TextView")
        val percents = texts.filter { it.text.toString().endsWith("%") }
        assertEquals("should render 4 period percentage rows", 4, percents.size)

        val headerRight = rightInRoot(root, headerClock)
        val expectedMinRight = ((layoutSize.width.value - 16f) * density).roundToInt()
        assertTrue(
          "header right ($headerRight) should reach right edge ($expectedMinRight)",
          headerRight >= expectedMinRight,
        )
        for (percent in percents) {
          val right = rightInRoot(root, percent)
          assertTrue(
            "percent '${percent.text}' right ($right) should align with header right ($headerRight) " +
              "at compose=$composeSize layout=$layoutSize dark=$isDark",
            abs(right - headerRight) <= (2f * density).roundToInt(),
          )
        }
      }
    }
  }

  @Test
  fun wavyBarsStretchToFillParentWidthEvenWhenComposedNarrower() {
    val context = RuntimeEnvironment.getApplication()
    val snapshot = WidgetRenderSupport.fixture(context)
    val style = WidgetRenderSupport.styles.getValue("surface")
    val density = context.resources.displayMetrics.density

    // WritingStats 4×4：目标波浪条应撑满 360dp 宽（扣 28dp 边距 = 332dp），而非卡在 222dp。
    val statsState =
      WidgetPreviewState(
        snapshot,
        WidgetRenderSupport.instance(snapshot, WritingStatsWidget.KIND, style, JSONObject().put("goal", 20)),
        now = snapshot.builtAtDateTime(),
      )
    val statsRoot =
      WidgetRenderSupport.render(
        context,
        WritingStatsWidget(),
        size = DpSize(250.dp, 320.dp),
        state = statsState,
        layoutSize = DpSize(360.dp, 340.dp),
      )
    val barHeightPx = (12f * density).roundToInt()
    val statsBar =
      collectViews<ImageView>(statsRoot).firstOrNull {
        abs(it.height - barHeightPx) <= 2 && it.width > it.height * 2
      } ?: error("missing WritingStats wavy bar ImageView")
    assertTrue(
      "WritingStats wavy bar width (${statsBar.width}) should stretch near 332dp",
      statsBar.width >= (320f * density).roundToInt(),
    )

    // Today 4×2（关闭心情，显示年度进度条）：右侧波浪条应撑满右栏（~190dp），而非卡在 80dp。
    val todayState =
      WidgetPreviewState(
        snapshot,
        WidgetRenderSupport.instance(
          snapshot,
          TodayWidget.KIND,
          style,
          JSONObject().put("mood", false).put("yearProgress", true),
        ),
        now = snapshot.builtAtDateTime(),
      )
    val todayRoot =
      WidgetRenderSupport.render(
        context,
        TodayWidget(),
        size = DpSize(250.dp, 150.dp),
        state = todayState,
        layoutSize = DpSize(360.dp, 160.dp),
      )
    val thinBarHeightPx = (10f * density).roundToInt()
    val todayBar =
      collectViews<ImageView>(todayRoot).firstOrNull {
        abs(it.height - thinBarHeightPx) <= 2 && it.width > it.height * 2
      } ?: error("missing Today wavy bar ImageView")
    assertTrue(
      "Today wavy bar width (${todayBar.width}) should stretch past 160dp",
      todayBar.width >= (160f * density).roundToInt(),
    )

    // Notebook 4×2（有目标时）：右侧波浪条也应随容器伸展（~224dp），而非卡在 114dp。
    val notebookState =
      WidgetPreviewState(
        snapshot,
        WidgetRenderSupport.instance(snapshot, NotebookWidget.KIND, style, JSONObject().put("goal", true)),
        now = snapshot.builtAtDateTime(),
      )
    val notebookRoot =
      WidgetRenderSupport.render(
        context,
        NotebookWidget(),
        size = DpSize(250.dp, 150.dp),
        state = notebookState,
        layoutSize = DpSize(360.dp, 160.dp),
      )
    val notebookBar =
      collectViews<ImageView>(notebookRoot).firstOrNull {
        abs(it.height - thinBarHeightPx) <= 2 && it.width > it.height * 2
      }
    if (notebookBar != null) {
      assertTrue(
        "Notebook wavy bar width (${notebookBar.width}) should stretch past 200dp",
        notebookBar.width >= (200f * density).roundToInt(),
      )
    }

    // TimeProgress 2×2：波浪条在宽于 140dp 的 2×2 容器（180dp）下应铺满（156dp）。
    val timeSquareState =
      WidgetPreviewState(
        snapshot,
        WidgetRenderSupport.instance(snapshot, TimeProgressWidget.KIND, style),
        now = snapshot.builtAtDateTime(),
      )
    val timeSquareRoot =
      WidgetRenderSupport.render(
        context,
        TimeProgressWidget(),
        size = DpSize(140.dp, 140.dp),
        state = timeSquareState,
        layoutSize = DpSize(180.dp, 180.dp),
      )
    val timeSquareBar =
      collectViews<ImageView>(timeSquareRoot).firstOrNull {
        abs(it.height - barHeightPx) <= 2 && it.width > it.height * 2
      } ?: error("missing TimeProgress 2x2 wavy bar ImageView")
    assertTrue(
      "TimeProgress 2x2 wavy bar width (${timeSquareBar.width}) should stretch near 156dp",
      timeSquareBar.width >= (150f * density).roundToInt(),
    )

    // TimeProgress 2×1：胶囊里的短波浪条也应随容器拉宽。
    val timePillRoot =
      WidgetRenderSupport.render(
        context,
        TimeProgressWidget(),
        size = DpSize(150.dp, 76.dp),
        state = timeSquareState,
        layoutSize = DpSize(210.dp, 76.dp),
      )
    val timePillBar =
      collectViews<ImageView>(timePillRoot).firstOrNull {
        abs(it.height - thinBarHeightPx) <= 2 && it.width > it.height * 2
      } ?: error("missing TimeProgress 2x1 wavy bar ImageView")
    assertTrue(
      "TimeProgress 2x1 wavy bar width (${timePillBar.width}) should stretch past 110dp",
      timePillBar.width >= (110f * density).roundToInt(),
    )
  }

  @Test
  fun focusWidgetRendersActiveSessionAtAllFiveSizes() {
    val context = RuntimeEnvironment.getApplication()
    val raw = javaClass.classLoader!!.getResource("widget_snapshot_fixture.json")!!.readText()
    val now = java.time.LocalDateTime.of(2026, 11, 15, 14, 30)
    val nowMs = now.atZone(java.time.ZoneId.systemDefault()).toInstant().toEpochMilli()
    val style = WidgetRenderSupport.styles.getValue("surface")
    val sizes =
      listOf(
        DpSize(76.dp, 76.dp),
        DpSize(160.dp, 76.dp),
        DpSize(328.dp, 76.dp),
        DpSize(160.dp, 160.dp),
        DpSize(328.dp, 160.dp),
      )

    for (paused in listOf(false, true)) {
      val json = JSONObject(raw)
      json.getJSONObject("focus").put(
        "active",
        JSONObject()
          .put("phase", "focus")
          .put("paused", paused)
          .put("plannedSeconds", 25 * 60)
          .put("elapsedSeconds", 10 * 60)
          .put("remainingMinutes", 15)
          .put("endsAtMs", nowMs + 15 * 60 * 1000L)
          .put("endsAtLabel", "14:45"),
      )
      val prefs = context.getSharedPreferences("widget-focus-active-test-$paused", android.content.Context.MODE_PRIVATE)
      prefs.edit().putString(WidgetSnapshot.KEY, json.toString()).commit()
      val snapshot = WidgetSnapshot.read(prefs)
      val expectedStatus = snapshot.string(if (paused) "focusPaused" else "focusRunning")
      val expectedEndShort = snapshot.string("focusEndShort")

      for (isDark in listOf(false, true)) {
        val themed = WidgetRenderSupport.themed(context, isDark)
        val instance = WidgetRenderSupport.instance(snapshot, FocusWidget.KIND, style)
        val state = WidgetPreviewState(snapshot, instance, now = now)
        for (size in sizes) {
          val root = WidgetRenderSupport.render(themed, FocusWidget(), size, state)
          val texts = collectViews<TextView>(root).map { it.text.toString() }
          val descs = collectAllViews(root).mapNotNull { it.contentDescription?.toString() }
          assertTrue(
            "Focus active (paused=$paused) at $size dark=$isDark should expose status '$expectedStatus', got texts=$texts descs=$descs",
            texts.any { it.contains(expectedStatus) } || descs.any { it.contains(expectedStatus) },
          )
          if (!paused) {
            assertTrue(
              "Focus running at $size dark=$isDark should show end time or end label, got texts=$texts",
              texts.any { it.contains("14:45") || it.contains(expectedEndShort) },
            )
          }
        }
      }
    }
  }

  @Test
  fun quickCaptureWideWithSingleActionFillsFullContainerWidth() {
    val context = RuntimeEnvironment.getApplication()
    val snapshot = WidgetRenderSupport.fixture(context)
    val style = WidgetRenderSupport.styles.getValue("surface")
    val density = context.resources.displayMetrics.density
    val state =
      WidgetPreviewState(
        snapshot,
        WidgetRenderSupport.instance(
          snapshot,
          QuickCaptureWidget.KIND,
          style,
          JSONObject().put("actions", JSONArray(listOf("write"))),
        ),
        now = snapshot.builtAtDateTime(),
      )
    val root =
      WidgetRenderSupport.render(
        context,
        QuickCaptureWidget(),
        size = DpSize(250.dp, 150.dp),
        state = state,
        layoutSize = DpSize(360.dp, 160.dp),
      )
    val primaryCard =
      collectViews<View>(root).firstOrNull { it.contentDescription?.isNotEmpty() == true }
        ?: error("missing QuickCapture primary card")
    assertTrue(
      "primary card width (${primaryCard.width}) should fill container (~340dp)",
      primaryCard.width >= (330f * density).roundToInt(),
    )
  }

  @Test
  fun fourColumnWidgetProviderXmlsKeepSafeMinWidthAndHorizontalResize() {
    val context = RuntimeEnvironment.getApplication()
    val res = context.resources
    val density = res.displayMetrics.density
    val allInfos =
      listOf(
        "anniversary" to R.xml.widget_info_anniversary,
        "focus" to R.xml.widget_info_focus,
        "glance" to R.xml.widget_info_glance,
        "habits" to R.xml.widget_info_habits,
        "mood_calendar" to R.xml.widget_info_mood_calendar,
        "notebook" to R.xml.widget_info_notebook,
        "on_this_day" to R.xml.widget_info_on_this_day,
        "photo_memories" to R.xml.widget_info_photo_memories,
        "quick_capture" to R.xml.widget_info_quick_capture,
        "quick_shortcut" to R.xml.widget_info_quick_shortcut,
        "recent_diaries" to R.xml.widget_info_recent_diaries,
        "time_progress" to R.xml.widget_info_time_progress,
        "today" to R.xml.widget_info_today,
        "todos" to R.xml.widget_info_todos,
        "week" to R.xml.widget_info_week,
        "writing_stats" to R.xml.widget_info_writing_stats,
        "year_pixels" to R.xml.widget_info_year_pixels,
      )
    val fourColumnKinds = mutableListOf<String>()

    for ((name, xmlId) in allInfos) {
      res.getXml(xmlId).use { parser ->
        while (parser.eventType != XmlPullParser.END_DOCUMENT) {
          if (parser.eventType == XmlPullParser.START_TAG && parser.name == "appwidget-provider") {
            val targetCols = parser.getAttributeIntValue(ANDROID_NS, "targetCellWidth", 0)
            if (targetCols == 4) {
              fourColumnKinds += name
              val minWidthRaw = parser.getAttributeValue(ANDROID_NS, "minWidth").orEmpty()
              val minWidthDp = parseDp(minWidthRaw, density)
              assertTrue(
                "$name has targetCellWidth=4 but minWidth=$minWidthRaw (< 276dp risks 3-column fallback)",
                minWidthDp >= 276f,
              )
              val resizeMode = parser.getAttributeIntValue(ANDROID_NS, "resizeMode", 0)
              assertTrue(
                "$name should allow horizontal resize so users can widen if a launcher narrows it",
                (resizeMode and AppWidgetProviderInfo.RESIZE_HORIZONTAL) != 0,
              )
            }
          }
          parser.next()
        }
      }
    }

    assertEquals(
      setOf("glance", "recent_diaries", "time_progress", "todos", "week", "year_pixels"),
      fourColumnKinds.toSet(),
    )
  }

  @Test
  fun wideHabitsWidgetRespectsSingleModeFilterAndFallsBackOnlyWhenMissing() {
    val context = RuntimeEnvironment.getApplication()
    val snapshot = WidgetRenderSupport.fixture(context)
    val style = WidgetRenderSupport.styles.getValue("surface")
    val wideSizes =
      listOf(
        DpSize(328.dp, 76.dp),
        DpSize(328.dp, 160.dp),
        DpSize(328.dp, 328.dp),
      )

    // 选定「少喝咖啡」时，4×1 / 4×2 / 4×4 只显示该项，不混入其他打卡项。
    val singleContent = JSONObject().put("mode", "single").put("habit", "habit-coffee")
    val singleState =
      WidgetPreviewState(
        snapshot,
        WidgetRenderSupport.instance(snapshot, HabitsWidget.KIND, style, singleContent),
        now = snapshot.builtAtDateTime(),
      )
    for (size in wideSizes) {
      val root = WidgetRenderSupport.render(context, HabitsWidget(), size, singleState)
      val texts = collectViews<TextView>(root).map { it.text.toString() }
      val descs = collectAllViews(root).mapNotNull { it.contentDescription?.toString() }
      val allLabels = texts + descs
      assertTrue(
        "wide HabitsWidget single mode at $size should show habit-coffee, got=$allLabels",
        allLabels.any { it.contains("少喝咖啡") },
      )
      assertFalse(
        "wide HabitsWidget single mode at $size must not show habit-water, got=$allLabels",
        allLabels.any { it.contains("喝水") },
      )
    }

    // 选定项已失效时，宽版退回「今天全部」。
    val missingContent = JSONObject().put("mode", "single").put("habit", "habit-missing")
    val fallbackState =
      WidgetPreviewState(
        snapshot,
        WidgetRenderSupport.instance(snapshot, HabitsWidget.KIND, style, missingContent),
        now = snapshot.builtAtDateTime(),
      )
    val wideRoot = WidgetRenderSupport.render(context, HabitsWidget(), DpSize(328.dp, 160.dp), fallbackState)
    val fallbackTexts = collectViews<TextView>(wideRoot).map { it.text.toString() }
    assertTrue(
      "wide HabitsWidget should fall back to today's habits when selected item is missing, got=$fallbackTexts",
      fallbackTexts.any { it.contains("喝水") },
    )
  }

  @Test
  fun smallHabitsWidgetDoesNotSubstituteAnotherHabitWhenSelectedMissing() {
    val context = RuntimeEnvironment.getApplication()
    val snapshot = WidgetRenderSupport.fixture(context)
    val style = WidgetRenderSupport.styles.getValue("surface")
    val missingContent = JSONObject().put("mode", "single").put("habit", "habit-17-not-in-snapshot")
    val state =
      WidgetPreviewState(
        snapshot,
        WidgetRenderSupport.instance(snapshot, HabitsWidget.KIND, style, missingContent),
        now = snapshot.builtAtDateTime(),
      )
    val smallSizes =
      listOf(
        DpSize(76.dp, 76.dp),
        DpSize(160.dp, 76.dp),
        DpSize(160.dp, 160.dp),
      )

    for (size in smallSizes) {
      val root = WidgetRenderSupport.render(context, HabitsWidget(), size, state)
      val texts = collectViews<TextView>(root).map { it.text.toString() }
      val descs = collectAllViews(root).mapNotNull { it.contentDescription?.toString() }
      val allLabels = texts + descs
      assertFalse(
        "small HabitsWidget at $size must not substitute habit-water when target is missing, got=$allLabels",
        allLabels.any { it.contains("喝水") },
      )
    }
  }

  @Test
  fun largeHabitsWidgetAt250dpHeightBoundsRowsToPreserveWeekFooter() {
    val context = RuntimeEnvironment.getApplication()
    val raw = javaClass.classLoader!!.getResource("widget_snapshot_fixture.json")!!.readText()
    val json = JSONObject(raw)
    val habits = json.getJSONObject("habits")
    val items = habits.getJSONArray("items")
    // 补足到 5 个今日打卡项。
    val fifth = JSONObject(items.getJSONObject(0).toString())
      .put("id", "habit-stretch")
      .put("title", "拉伸放松")
    items.put(fifth)
    habits.put("dueCount", 5)

    val prefs = context.getSharedPreferences("widget-habits-250dp-test", android.content.Context.MODE_PRIVATE)
    prefs.edit().putString(WidgetSnapshot.KEY, json.toString()).commit()
    val snapshot = WidgetSnapshot.read(prefs)
    val style = WidgetRenderSupport.styles.getValue("surface")
    val titles = listOf("喝水", "跑步", "背单词", "少喝咖啡", "拉伸放松")

    for (isDark in listOf(false, true)) {
      val themed = WidgetRenderSupport.themed(context, isDark)
      val state =
        WidgetPreviewState(
          snapshot,
          WidgetRenderSupport.instance(snapshot, HabitsWidget.KIND, style),
          now = snapshot.builtAtDateTime(),
        )
      val root = WidgetRenderSupport.render(themed, HabitsWidget(), DpSize(250.dp, 250.dp), state)
      val textViews = collectViews<TextView>(root)
      val texts = textViews.map { it.text.toString() }
      val renderedHabitCount = titles.count { title -> texts.any { it == title } }
      assertTrue(
        "4x4 at 250dp height (dark=$isDark) should cap rows to <= 2, got $renderedHabitCount in $texts",
        renderedHabitCount in 1..2,
      )
      val weekRateLabel = snapshot.string("habitsWeekRate")
      val weekRateView =
        textViews.firstOrNull { it.text.toString() == weekRateLabel }
          ?: error("missing bottom week-rate label '$weekRateLabel' at 250dp height (dark=$isDark), texts=$texts")
      val labelBottom = bottomInRoot(root, weekRateView)
      val layoutTrace =
        textViews
          .filter { it.text.isNotEmpty() }
          .joinToString("; ") { v ->
            val b = bottomInRoot(root, v)
            "'${v.text}'[h=${v.height},b=$b]"
          }
      assertTrue(
        "bottom week-rate label (bottom=$labelBottom) must stay inside root height (${root.height}) (dark=$isDark) trace=$layoutTrace",
        labelBottom <= root.height && weekRateView.height > 0,
      )
      val density = themed.resources.displayMetrics.density
      val barHeightPx = (10f * density).roundToInt()
      val bottomBar =
        collectViews<ImageView>(root).firstOrNull {
          abs(it.height - barHeightPx) <= 2 && it.width > it.height * 4
        } ?: error("missing bottom week-rate wavy bar at 250dp height (dark=$isDark)")
      val barBottom = bottomInRoot(root, bottomBar)
      assertTrue(
        "bottom week-rate wavy bar (bottom=$barBottom) must stay inside root height (${root.height}) (dark=$isDark)",
        barBottom <= root.height && bottomBar.height > 0,
      )
    }
  }

  private fun bottomInRoot(root: View, target: View): Int {
    var y = target.bottom
    var parent = target.parent
    while (parent is View && parent !== root) {
      y += parent.top
      parent = parent.parent
    }
    return y
  }

  private fun parseDp(raw: String, density: Float): Float {
    val trimmed = raw.trim()
    return when {
      trimmed.endsWith("dip") -> trimmed.removeSuffix("dip").toFloat()
      trimmed.endsWith("dp") -> trimmed.removeSuffix("dp").toFloat()
      trimmed.endsWith("px") -> trimmed.removeSuffix("px").toFloat() / density
      else -> error("unexpected dimension format: $raw")
    }
  }

  private inline fun <reified T : View> collectViews(root: View): List<T> =
    collectAllViews(root).filterIsInstance<T>()

  private fun collectAllViews(root: View): List<View> {
    val result = mutableListOf<View>()
    fun walk(view: View) {
      result += view
      if (view is ViewGroup) {
        for (i in 0 until view.childCount) walk(view.getChildAt(i))
      }
    }
    walk(root)
    return result
  }

  private fun rightInRoot(root: View, target: View): Int {
    var x = target.right
    var parent = target.parent
    while (parent is View && parent !== root) {
      x += parent.left
      parent = parent.parent
    }
    return x
  }

  private companion object {
    const val ANDROID_NS = "http://schemas.android.com/apk/res/android"
  }
}
