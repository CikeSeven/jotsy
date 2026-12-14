package com.jotsy.diary.widgets

import androidx.glance.appwidget.GlanceAppWidgetReceiver
import com.jotsy.diary.widgets.kinds.AnniversaryWidget
import com.jotsy.diary.widgets.kinds.AnniversaryWidgetReceiver
import com.jotsy.diary.widgets.kinds.FocusWidget
import com.jotsy.diary.widgets.kinds.FocusWidgetReceiver
import com.jotsy.diary.widgets.kinds.GlanceWidget
import com.jotsy.diary.widgets.kinds.GlanceWidgetReceiver
import com.jotsy.diary.widgets.kinds.HabitsWidget
import com.jotsy.diary.widgets.kinds.HabitsWidgetReceiver
import com.jotsy.diary.widgets.kinds.MoodCalendarWidget
import com.jotsy.diary.widgets.kinds.MoodCalendarWidgetReceiver
import com.jotsy.diary.widgets.kinds.NotebookWidget
import com.jotsy.diary.widgets.kinds.NotebookWidgetReceiver
import com.jotsy.diary.widgets.kinds.OnThisDayWidget
import com.jotsy.diary.widgets.kinds.OnThisDayWidgetReceiver
import com.jotsy.diary.widgets.kinds.PhotoMemoriesWidget
import com.jotsy.diary.widgets.kinds.PhotoMemoriesWidgetReceiver
import com.jotsy.diary.widgets.kinds.QuickCaptureWidget
import com.jotsy.diary.widgets.kinds.QuickCaptureWidgetReceiver
import com.jotsy.diary.widgets.kinds.QuickShortcutWidget
import com.jotsy.diary.widgets.kinds.QuickShortcutWidgetReceiver
import com.jotsy.diary.widgets.kinds.RecentDiariesWidget
import com.jotsy.diary.widgets.kinds.RecentDiariesWidgetReceiver
import com.jotsy.diary.widgets.kinds.TimeProgressWidget
import com.jotsy.diary.widgets.kinds.TimeProgressWidgetReceiver
import com.jotsy.diary.widgets.kinds.TodayWidget
import com.jotsy.diary.widgets.kinds.TodayWidgetReceiver
import com.jotsy.diary.widgets.kinds.TodosWidget
import com.jotsy.diary.widgets.kinds.TodosWidgetReceiver
import com.jotsy.diary.widgets.kinds.WeekWidget
import com.jotsy.diary.widgets.kinds.WeekWidgetReceiver
import com.jotsy.diary.widgets.kinds.WritingStatsWidget
import com.jotsy.diary.widgets.kinds.WritingStatsWidgetReceiver
import com.jotsy.diary.widgets.kinds.YearPixelsWidget
import com.jotsy.diary.widgets.kinds.YearPixelsWidgetReceiver
import kotlin.reflect.KClass

/**
 * 小组件种类的登记表：种类 id（Dart `HomeWidgetKind.id`）↔ Glance 小组件 ↔ 接收器。
 * 新增种类时在这里、`AndroidManifest.xml` 与 Dart 的 `HomeWidgetKind` 三处一起登记。
 */
object WidgetKinds {
  val receiverClasses: Map<String, KClass<out GlanceAppWidgetReceiver>> =
    linkedMapOf(
      QuickCaptureWidget.KIND to QuickCaptureWidgetReceiver::class,
      QuickShortcutWidget.KIND to QuickShortcutWidgetReceiver::class,
      NotebookWidget.KIND to NotebookWidgetReceiver::class,
      OnThisDayWidget.KIND to OnThisDayWidgetReceiver::class,
      RecentDiariesWidget.KIND to RecentDiariesWidgetReceiver::class,
      GlanceWidget.KIND to GlanceWidgetReceiver::class,
      TodayWidget.KIND to TodayWidgetReceiver::class,
      WeekWidget.KIND to WeekWidgetReceiver::class,
      TimeProgressWidget.KIND to TimeProgressWidgetReceiver::class,
      AnniversaryWidget.KIND to AnniversaryWidgetReceiver::class,
      MoodCalendarWidget.KIND to MoodCalendarWidgetReceiver::class,
      HabitsWidget.KIND to HabitsWidgetReceiver::class,
      TodosWidget.KIND to TodosWidgetReceiver::class,
      FocusWidget.KIND to FocusWidgetReceiver::class,
      WritingStatsWidget.KIND to WritingStatsWidgetReceiver::class,
      YearPixelsWidget.KIND to YearPixelsWidgetReceiver::class,
      PhotoMemoriesWidget.KIND to PhotoMemoriesWidgetReceiver::class,
    )

  private val receivers: Map<String, String> =
    receiverClasses.mapValues { (_, receiver) -> receiver.java.name }

  fun create(kind: String): JotsyGlanceWidget? =
    when (kind) {
      QuickCaptureWidget.KIND -> QuickCaptureWidget()
      QuickShortcutWidget.KIND -> QuickShortcutWidget()
      NotebookWidget.KIND -> NotebookWidget()
      OnThisDayWidget.KIND -> OnThisDayWidget()
      RecentDiariesWidget.KIND -> RecentDiariesWidget()
      GlanceWidget.KIND -> GlanceWidget()
      TodayWidget.KIND -> TodayWidget()
      WeekWidget.KIND -> WeekWidget()
      TimeProgressWidget.KIND -> TimeProgressWidget()
      AnniversaryWidget.KIND -> AnniversaryWidget()
      MoodCalendarWidget.KIND -> MoodCalendarWidget()
      HabitsWidget.KIND -> HabitsWidget()
      TodosWidget.KIND -> TodosWidget()
      FocusWidget.KIND -> FocusWidget()
      WritingStatsWidget.KIND -> WritingStatsWidget()
      YearPixelsWidget.KIND -> YearPixelsWidget()
      PhotoMemoriesWidget.KIND -> PhotoMemoriesWidget()
      else -> null
    }

  fun kindOfReceiver(className: String?): String? =
    receivers.entries.firstOrNull { it.value == className }?.key
}
