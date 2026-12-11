package com.jotsy.diary.widgets

import android.view.View
import android.view.ViewGroup
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import com.jotsy.diary.widgets.kinds.AnniversaryWidget
import com.jotsy.diary.widgets.kinds.FocusWidget
import com.jotsy.diary.widgets.kinds.GlanceWidget
import com.jotsy.diary.widgets.kinds.HabitsWidget
import com.jotsy.diary.widgets.kinds.MoodCalendarWidget
import com.jotsy.diary.widgets.kinds.NotebookWidget
import com.jotsy.diary.widgets.kinds.OnThisDayWidget
import com.jotsy.diary.widgets.kinds.PhotoMemoriesWidget
import com.jotsy.diary.widgets.kinds.QuickCaptureWidget
import com.jotsy.diary.widgets.kinds.QuickShortcutWidget
import com.jotsy.diary.widgets.kinds.RecentDiariesWidget
import com.jotsy.diary.widgets.kinds.TimeProgressWidget
import com.jotsy.diary.widgets.kinds.TodayWidget
import com.jotsy.diary.widgets.kinds.TodosWidget
import com.jotsy.diary.widgets.kinds.WeekWidget
import com.jotsy.diary.widgets.kinds.WritingStatsWidget
import com.jotsy.diary.widgets.kinds.YearPixelsWidget
import java.io.File
import org.json.JSONObject
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * 一组渲染用例：名字（出图文件名的前缀）、种类、小组件、尺寸与内容覆盖；[redacted] 为按
 * 开了应用锁的快照画（锁定占位）。
 */
private class RenderCase(
  val name: String,
  val kind: String,
  val widget: () -> JotsyGlanceWidget,
  val sizes: List<DpSize>,
  val content: JSONObject? = null,
  val redacted: Boolean = false,
)

/** 各档的代表尺寸（与 Dart `HomeWidgetCellSize.previewSize` 对齐：84 * cols - 8）。 */
private val S1 = DpSize(76.dp, 76.dp)
private val ROW2 = DpSize(160.dp, 76.dp)
private val ROW4 = DpSize(328.dp, 76.dp)
private val SQ2 = DpSize(160.dp, 160.dp)
private val TALL2 = DpSize(160.dp, 244.dp)
private val SQ3 = DpSize(244.dp, 244.dp)
private val WIDE4 = DpSize(328.dp, 160.dp)
private val LARGE4 = DpSize(328.dp, 328.dp)

private val cases: List<RenderCase> =
  listOf(
    RenderCase(TodayWidget.KIND, TodayWidget.KIND, { TodayWidget() }, listOf(S1, ROW2, ROW4, SQ2, TALL2, WIDE4)),
    RenderCase(
      QuickCaptureWidget.KIND,
      QuickCaptureWidget.KIND,
      { QuickCaptureWidget() },
      listOf(S1, ROW2, ROW4, SQ2, WIDE4),
    ),
    RenderCase(
      QuickShortcutWidget.KIND,
      QuickShortcutWidget.KIND,
      { QuickShortcutWidget() },
      listOf(S1, ROW2),
    ),
    RenderCase(
      "quick_shortcut_habit",
      QuickShortcutWidget.KIND,
      { QuickShortcutWidget() },
      listOf(ROW2),
      JSONObject().put("action", "habit").put("status", true),
    ),
    RenderCase(
      AnniversaryWidget.KIND,
      AnniversaryWidget.KIND,
      { AnniversaryWidget() },
      listOf(S1, ROW2, ROW4, SQ2, WIDE4),
    ),
    RenderCase(
      "anniversary_list",
      AnniversaryWidget.KIND,
      { AnniversaryWidget() },
      listOf(SQ2, WIDE4, LARGE4),
      JSONObject().put("display", "list"),
    ),
    RenderCase(
      MoodCalendarWidget.KIND,
      MoodCalendarWidget.KIND,
      { MoodCalendarWidget() },
      listOf(SQ2, SQ3, WIDE4, LARGE4),
      JSONObject().put("holiday", true),
    ),
    RenderCase(
      HabitsWidget.KIND,
      HabitsWidget.KIND,
      { HabitsWidget() },
      listOf(S1, ROW2, ROW4, SQ2, WIDE4, LARGE4),
    ),
    RenderCase(
      "habits_single_at_most",
      HabitsWidget.KIND,
      { HabitsWidget() },
      listOf(S1, SQ2),
      JSONObject().put("mode", "single").put("habit", "habit-coffee").put("tap", "log"),
    ),
    RenderCase(TodosWidget.KIND, TodosWidget.KIND, { TodosWidget() }, listOf(ROW2, ROW4, SQ2, WIDE4, LARGE4)),
    RenderCase(
      "todos_all",
      TodosWidget.KIND,
      { TodosWidget() },
      listOf(WIDE4),
      JSONObject().put("view", "all"),
    ),
    RenderCase(
      "quick_capture_media",
      QuickCaptureWidget.KIND,
      { QuickCaptureWidget() },
      listOf(ROW4, SQ2),
      JSONObject().put("actions", org.json.JSONArray(listOf("camera", "voice", "write"))),
    ),
    RenderCase(OnThisDayWidget.KIND, OnThisDayWidget.KIND, { OnThisDayWidget() }, listOf(ROW2, SQ2, WIDE4, LARGE4)),
    // 第二篇（只有文字）：没有照片的版式。
    RenderCase(
      "on_this_day_text",
      OnThisDayWidget.KIND,
      { OnThisDayWidget() },
      listOf(ROW2, SQ2, WIDE4),
      JSONObject().put("photo", false),
    ),
    RenderCase(
      RecentDiariesWidget.KIND,
      RecentDiariesWidget.KIND,
      { RecentDiariesWidget() },
      listOf(SQ2, WIDE4, LARGE4),
    ),
    RenderCase("recent_locked", RecentDiariesWidget.KIND, { RecentDiariesWidget() }, listOf(SQ2), redacted = true),
    RenderCase("on_this_day_locked", OnThisDayWidget.KIND, { OnThisDayWidget() }, listOf(ROW2), redacted = true),
    RenderCase(
      WritingStatsWidget.KIND,
      WritingStatsWidget.KIND,
      { WritingStatsWidget() },
      listOf(S1, ROW2, ROW4, SQ2, WIDE4, LARGE4),
    ),
    RenderCase(
      "writing_stats_total_words",
      WritingStatsWidget.KIND,
      { WritingStatsWidget() },
      listOf(S1, ROW4),
      JSONObject().put("metric", "totalWords"),
    ),
    RenderCase(
      "writing_stats_words_plain",
      WritingStatsWidget.KIND,
      { WritingStatsWidget() },
      listOf(WIDE4, LARGE4),
      JSONObject().put("basis", "words").put("heatmap", false),
    ),
    RenderCase(
      PhotoMemoriesWidget.KIND,
      PhotoMemoriesWidget.KIND,
      { PhotoMemoriesWidget() },
      listOf(S1, ROW2, SQ2, WIDE4, LARGE4),
    ),
    RenderCase(
      "photo_memories_clover4",
      PhotoMemoriesWidget.KIND,
      { PhotoMemoriesWidget() },
      listOf(SQ2),
      JSONObject().put("shape", "clover4"),
    ),
    RenderCase(
      "photo_memories_cookie12",
      PhotoMemoriesWidget.KIND,
      { PhotoMemoriesWidget() },
      listOf(SQ2),
      JSONObject().put("shape", "cookie12"),
    ),
    RenderCase(
      "photo_memories_cookie9",
      PhotoMemoriesWidget.KIND,
      { PhotoMemoriesWidget() },
      listOf(SQ2),
      JSONObject().put("shape", "cookie9"),
    ),
    RenderCase(
      "photo_memories_locked",
      PhotoMemoriesWidget.KIND,
      { PhotoMemoriesWidget() },
      listOf(S1, ROW2),
      redacted = true,
    ),
    RenderCase(GlanceWidget.KIND, GlanceWidget.KIND, { GlanceWidget() }, listOf(WIDE4, LARGE4)),
    RenderCase("glance_locked", GlanceWidget.KIND, { GlanceWidget() }, listOf(LARGE4), redacted = true),
    RenderCase(WeekWidget.KIND, WeekWidget.KIND, { WeekWidget() }, listOf(ROW4, WIDE4)),
    RenderCase(YearPixelsWidget.KIND, YearPixelsWidget.KIND, { YearPixelsWidget() }, listOf(SQ2, WIDE4, LARGE4)),
    RenderCase(FocusWidget.KIND, FocusWidget.KIND, { FocusWidget() }, listOf(S1, ROW2, ROW4, SQ2, WIDE4)),
    RenderCase(NotebookWidget.KIND, NotebookWidget.KIND, { NotebookWidget() }, listOf(S1, ROW2, SQ2, WIDE4)),
    RenderCase(
      "notebook_locked",
      NotebookWidget.KIND,
      { NotebookWidget() },
      listOf(S1, WIDE4),
      redacted = true,
    ),
    RenderCase(TimeProgressWidget.KIND, TimeProgressWidget.KIND, { TimeProgressWidget() }, listOf(S1, ROW2, ROW4, SQ2, WIDE4)),
  )

/** 按用例逐个组合：每种小组件 × 每档尺寸 × 每种外观 × 明暗。 */
private fun forEachRender(dark: List<Boolean> = listOf(false, true), block: (String, View) -> Unit) {
  val context = RuntimeEnvironment.getApplication()
  val snapshots = mapOf(false to WidgetRenderSupport.fixture(context), true to WidgetRenderSupport.fixture(context, redacted = true))
  for (case in cases) {
    val snapshot = snapshots.getValue(case.redacted)
    for (size in case.sizes) {
      for ((name, style) in WidgetRenderSupport.styles) {
        for (isDark in dark) {
          val themed = WidgetRenderSupport.themed(context, isDark)
          val instance = WidgetRenderSupport.instance(snapshot, case.kind, style, case.content)
          val state = WidgetPreviewState(snapshot, instance, now = snapshot.builtAtDateTime())
          val root = WidgetRenderSupport.render(themed, case.widget(), size, state)
          val label =
            "${case.name}_${size.width.value.toInt()}x${size.height.value.toInt()}_${name}_${if (isDark) "dark" else "light"}"
          block(label, root)
        }
      }
    }
  }
}

/**
 * 每种小组件在每档尺寸、每种外观与明暗下都能组合、展开并排出内容（不抛异常、不是空的）。
 * Android 11（圆角用 drawable 兜底、没有动态色）与 Android 14 两条路径都走一遍。
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30, 34])
class WidgetRenderTest {
  @Test
  fun everyKindRendersAtEverySizeAndStyle() {
    forEachRender { label, root -> assertTrue("$label is empty", countViews(root) > 2) }
  }

  /** 启动器列表里的预览（生成预览与静态预览图）画的是示例快照：每种都画得出内容。 */
  @Test
  fun everyKindRendersTheSamplePreview() {
    val context = RuntimeEnvironment.getApplication()
    for (language in listOf("en", "zh", "ja", "ru")) {
      val snapshot = WidgetRenderSupport.sample(context, language)
      for (kind in WidgetKinds.receiverClasses.keys) {
        val state = WidgetPreviewState(snapshot, snapshot.instanceFor(null, kind), now = snapshot.builtAtDateTime())
        val root = WidgetRenderSupport.render(context, WidgetKinds.create(kind)!!, DpSize(160.dp, 160.dp), state)
        assertTrue("$language $kind is empty", countViews(root) > 2)
      }
    }
  }

  @Test
  fun aWidgetWithoutSnapshotAsksToOpenTheApp() {
    val context = RuntimeEnvironment.getApplication()
    val state = WidgetPreviewState(WidgetSnapshot.EMPTY, WidgetInstance.fallback(TodayWidget.KIND))
    val root = WidgetRenderSupport.render(context, TodayWidget(), DpSize(152.dp, 160.dp), state)
    assertTrue(countViews(root) > 1)
  }

  private fun countViews(view: View): Int =
    1 + if (view is ViewGroup) (0 until view.childCount).sumOf { countViews(view.getChildAt(it)) } else 0
}

/**
 * 把上面的组合画成 PNG 供人看（设计核对，不在 CI 跑）：设了环境变量
 * `JOTSY_WIDGET_RENDER_DIR` 才执行，图片写到那个目录。
 *
 * ```
 * JOTSY_WIDGET_RENDER_DIR=/tmp/widgets ./gradlew :app:testDebugUnitTest --tests '*WidgetRenderPreview*'
 * ```
 */
// 按 Android 11（SDK 30）出图，使 Robolectric 能画出真实外圆角与单行全胶囊。
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30], qualifiers = "xxhdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class WidgetRenderPreviewTest {
  @Test
  fun writePngs() {
    val dir = System.getenv("JOTSY_WIDGET_RENDER_DIR")
    assumeTrue(dir != null)
    val out = File(dir!!).apply { mkdirs() }
    forEachRender { label, root ->
      val bitmap = WidgetRenderSupport.draw(root)
      File(out, "$label.png").outputStream().use {
        bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it)
      }
    }
  }
}
