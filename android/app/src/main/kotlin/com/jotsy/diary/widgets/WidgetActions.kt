package com.jotsy.diary.widgets

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import java.util.UUID
import androidx.glance.GlanceId
import androidx.glance.action.Action
import androidx.glance.action.ActionParameters
import androidx.glance.action.actionParametersOf
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.glance.appwidget.action.ActionCallback
import androidx.glance.appwidget.action.actionRunCallback
import androidx.glance.appwidget.state.updateAppWidgetState
import com.jotsy.diary.TodoReminderManager
import com.jotsy.diary.TodoSystemCalendarManager
import com.jotsy.diary.widgets.kinds.GlanceWidget
import com.jotsy.diary.widgets.kinds.HabitsWidget
import com.jotsy.diary.widgets.kinds.MoodCalendarWidget
import com.jotsy.diary.widgets.kinds.OnThisDayWidget
import com.jotsy.diary.widgets.kinds.PhotoMemoriesWidget
import com.jotsy.diary.widgets.kinds.QuickCaptureWidget
import com.jotsy.diary.widgets.kinds.QuickShortcutWidget
import com.jotsy.diary.widgets.kinds.RecentDiariesWidget
import com.jotsy.diary.widgets.kinds.TodayWidget
import com.jotsy.diary.widgets.kinds.TodosWidget
import com.jotsy.diary.widgets.kinds.WeekWidget
import com.jotsy.diary.widgets.kinds.YearPixelsWidget
import es.antonborri.home_widget.HomeWidgetGlanceStateDefinition

/**
 * 桌面上不打开应用就完成的点按（docs/rules/home_widgets.md「桌面上的操作」）。
 *
 * 流程：先改原生这边看得到的状态并立即重画（乐观更新，[WidgetOverlay]），再把
 * `jotsy://widget-action/...` 经 home_widget 的后台广播交给 Dart 写库
 * （`homeWidgetBackgroundCallback`：应用在运行时转交主 isolate，否则后台引擎自己写库
 * 并重建快照）。翻月、翻篇、换照片这类只影响显示的操作不经过 Dart。
 */
object WidgetActions {
  private val DayKey = ActionParameters.Key<String>("day")
  private val MoodKey = ActionParameters.Key<String>("mood")
  private val DeltaKey = ActionParameters.Key<Int>("delta")

  /** 点某天的一张心情脸：已是这种心情时取消。 */
  fun setMood(day: String, mood: String): Action =
    actionRunCallback<SetMoodAction>(actionParametersOf(DayKey to day, MoodKey to mood))

  /** 心情月历翻月（[delta] 为 -1 / +1）。 */
  fun shiftMonth(delta: Int): Action =
    actionRunCallback<ShiftMonthAction>(actionParametersOf(DeltaKey to delta))

  /** 照片回忆“换一张”：轮到下一张（只记在原生）。 */
  fun shufflePhoto(): Action = actionRunCallback<ShufflePhotoAction>()

  /** 那年今日翻到上一篇 / 下一篇（[delta] 为 -1 / +1，首尾相接）。 */
  fun shiftEntry(delta: Int): Action =
    actionRunCallback<ShiftEntryAction>(actionParametersOf(DeltaKey to delta))

  /** 最近日记 2×2 翻到上一篇 / 下一篇（[delta] 为 -1 / +1，首尾相接）。 */
  fun shiftRecentEntry(delta: Int): Action =
    actionRunCallback<ShiftRecentEntryAction>(actionParametersOf(DeltaKey to delta))

  private val TodoKey = ActionParameters.Key<String>("todo")
  private val DueKey = ActionParameters.Key<String>("due")
  private val HabitValueKey = ActionParameters.Key<Double>("value")

  /** 勾选一条待办的这一次（[due] 为小组件上显示的截止日，没有为空串）。 */
  fun completeTodo(todoId: String, due: String?): Action =
    actionRunCallback<CompleteTodoAction>(actionParametersOf(TodoKey to todoId, DueKey to (due ?: "")))

  /** 把今天完成的一条恢复为未完成。 */
  fun reopenTodo(todoId: String): Action =
    actionRunCallback<ReopenTodoAction>(actionParametersOf(TodoKey to todoId))

  /** 桌面上为打卡直接记一次（[value] 为快捷步长，[day] 为逻辑今天）。 */
  fun logHabit(todoId: String, value: Double, day: String): Action =
    actionRunCallback<LogHabitAction>(
      actionParametersOf(TodoKey to todoId, HabitValueKey to value, DayKey to day),
    )

  /** 交给 Dart 写库：`jotsy://widget-action/<动作>?参数`（经精简无头引擎，挂载提醒通道）。 */
  private fun sendToDart(context: Context, action: String, params: Map<String, String>) {
    val uri =
      android.net.Uri.Builder().scheme("jotsy").authority("widget-action").appendPath(action).apply {
        params.forEach { (key, value) -> appendQueryParameter(key, value) }
      }.build()
    context.sendBroadcast(
      Intent(context, WidgetBackgroundActionReceiver::class.java).setData(uri),
    )
  }

  class SetMoodAction : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
      val day = parameters[DayKey] ?: return
      val mood = parameters[MoodKey] ?: return
      val preferences = WidgetState.homeWidgetPreferences(context)
      val snapshot = WidgetSnapshot.read(preferences)
      val current = WidgetOverlay.mood(WidgetOverlay.read(preferences), snapshot, day)
      val next = if (current == mood) "" else mood
      WidgetOverlay.putMood(context, day, next)
      WidgetState.redrawAll(context, TodayWidget())
      WidgetState.redrawAll(context, GlanceWidget())
      WidgetState.redrawAll(context, WeekWidget())
      WidgetState.redrawAll(context, MoodCalendarWidget())
      WidgetState.redrawAll(context, YearPixelsWidget())
      sendToDart(context, "mood", mapOf("day" to day, "mood" to next))
    }
  }

  class CompleteTodoAction : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
      val todoId = parameters[TodoKey] ?: return
      val due = parameters[DueKey] ?: ""
      WidgetOverlay.putTodo(context, todoId, done = true)
      WidgetState.redrawAll(context, TodosWidget(), guaranteedId = glanceId)
      WidgetState.redrawAll(context, GlanceWidget())
      WidgetState.redrawAll(context, QuickCaptureWidget())
      WidgetState.redrawAll(context, QuickShortcutWidget())
      TodoReminderManager.cancelOccurrence(context, todoId, due.ifEmpty { null })
      TodoSystemCalendarManager.cancelOccurrenceIfPermitted(context, todoId, due.ifEmpty { null })
      sendToDart(context, "todo-complete", mapOf("id" to todoId, "due" to due))
    }
  }

  class ReopenTodoAction : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
      val todoId = parameters[TodoKey] ?: return
      WidgetOverlay.putTodo(context, todoId, done = false)
      WidgetState.redrawAll(context, TodosWidget(), guaranteedId = glanceId)
      WidgetState.redrawAll(context, GlanceWidget())
      WidgetState.redrawAll(context, QuickCaptureWidget())
      WidgetState.redrawAll(context, QuickShortcutWidget())
      sendToDart(context, "todo-reopen", mapOf("id" to todoId))
    }
  }

  class LogHabitAction : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
      val todoId = parameters[TodoKey] ?: return
      val value = parameters[HabitValueKey] ?: return
      val day = parameters[DayKey] ?: return
      if (!value.isFinite() || value <= 0.0) return
      val opId = UUID.randomUUID().toString()
      WidgetOverlay.addHabitDelta(context, todoId, day, value, opId = opId)
      WidgetState.redrawAll(context, HabitsWidget(), guaranteedId = glanceId)
      WidgetState.redrawAll(context, QuickCaptureWidget())
      WidgetState.redrawAll(context, QuickShortcutWidget())
      sendToDart(
        context,
        "habit-log",
        mapOf("id" to todoId, "value" to value.toString(), "day" to day, "op" to opId),
      )
    }
  }

  class ShiftRecentEntryAction : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
      val delta = parameters[DeltaKey] ?: return
      val appWidgetId = GlanceAppWidgetManager(context).getAppWidgetId(glanceId)
      val snapshot = WidgetSnapshot.read(WidgetState.homeWidgetPreferences(context))
      val today = WidgetDates.key(snapshot.diaryToday(java.time.LocalDateTime.now()))
      val next = WidgetState.recentEntryIndex(context, appWidgetId, today) + delta
      WidgetState.setRecentEntryIndex(context, appWidgetId, today, next)
      WidgetState.redraw(context, RecentDiariesWidget(), glanceId)
    }
  }

  class ShiftMonthAction : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
      val delta = parameters[DeltaKey] ?: return
      val appWidgetId = GlanceAppWidgetManager(context).getAppWidgetId(glanceId)
      val offset = WidgetState.monthOffset(context, appWidgetId) + delta
      WidgetState.setMonthOffset(context, appWidgetId, offset)
      WidgetState.redraw(context, MoodCalendarWidget(), glanceId)
    }
  }

  class ShufflePhotoAction : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
      val appWidgetId = GlanceAppWidgetManager(context).getAppWidgetId(glanceId)
      WidgetState.setPhotoOffset(context, appWidgetId, WidgetState.photoOffset(context, appWidgetId) + 1)
      WidgetState.redraw(context, PhotoMemoriesWidget(), glanceId)
    }
  }

  class ShiftEntryAction : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
      val delta = parameters[DeltaKey] ?: return
      val appWidgetId = GlanceAppWidgetManager(context).getAppWidgetId(glanceId)
      val snapshot = WidgetSnapshot.read(WidgetState.homeWidgetPreferences(context))
      val today = WidgetDates.key(snapshot.diaryToday(java.time.LocalDateTime.now()))
      WidgetState.setEntryIndex(context, appWidgetId, today, WidgetState.entryIndex(context, appWidgetId, today) + delta)
      WidgetState.redraw(context, OnThisDayWidget(), glanceId)
    }
  }
}

/** 原生自己记的小状态与重画入口。 */
object WidgetState {
  /** 翻月的状态多久后回到这个月：只是临时往回看看，下次看到时应在这个月。 */
  private const val MONTH_OFFSET_LIFETIME_MS = 10 * 60 * 1000L

  fun homeWidgetPreferences(context: Context): SharedPreferences =
    context.getSharedPreferences(HOME_WIDGET_PREFERENCES, Context.MODE_PRIVATE)

  private fun own(context: Context): SharedPreferences =
    context.getSharedPreferences("JotsyWidgetState", Context.MODE_PRIVATE)

  /** 心情月历往回翻了几个月（0 为这个月，负数为之前）；过期后回到 0。 */
  fun monthOffset(context: Context, appWidgetId: Int): Int {
    val raw = own(context).getString("month.$appWidgetId", null) ?: return 0
    val (offset, at) = raw.split('|').let { (it.getOrNull(0)?.toIntOrNull() ?: 0) to (it.getOrNull(1)?.toLongOrNull() ?: 0L) }
    return if (System.currentTimeMillis() - at > MONTH_OFFSET_LIFETIME_MS) 0 else offset
  }

  fun setMonthOffset(context: Context, appWidgetId: Int, offset: Int) {
    own(context).edit().putString("month.$appWidgetId", "$offset|${System.currentTimeMillis()}").apply()
  }

  /**
   * 那年今日翻到了第几篇（未取模，绘制时按篇数取模）。只在同一天内有效：换了一天
   * 回到第一篇（最近的那一年）。
   */
  fun entryIndex(context: Context, appWidgetId: Int, day: String): Int {
    val raw = own(context).getString("entry.$appWidgetId", null) ?: return 0
    val parts = raw.split('|')
    return if (parts.getOrNull(0) == day) parts.getOrNull(1)?.toIntOrNull() ?: 0 else 0
  }

  fun setEntryIndex(context: Context, appWidgetId: Int, day: String, index: Int) {
    own(context).edit().putString("entry.$appWidgetId", "$day|$index").apply()
  }

  /** 最近日记 2×2 翻到了第几篇；换了一天回到最新一篇（0）。 */
  fun recentEntryIndex(context: Context, appWidgetId: Int, day: String): Int {
    val raw = own(context).getString("recent.$appWidgetId", null) ?: return 0
    val parts = raw.split('|')
    return if (parts.getOrNull(0) == day) parts.getOrNull(1)?.toIntOrNull() ?: 0 else 0
  }

  fun setRecentEntryIndex(context: Context, appWidgetId: Int, day: String, index: Int) {
    own(context).edit().putString("recent.$appWidgetId", "$day|$index").apply()
  }

  /**
   * 照片回忆在按日期轮换之外多换了几张。不随日期清零：换过之后每天照样往下轮，只是
   * 整体错开几张。
   */
  fun photoOffset(context: Context, appWidgetId: Int): Int = own(context).getInt("photo.$appWidgetId", 0)

  fun setPhotoOffset(context: Context, appWidgetId: Int, offset: Int) {
    own(context).edit().putInt("photo.$appWidgetId", offset).apply()
  }

  /**
   * 让某种小组件的全部实例按最新的状态重画。
   *
   * 仅向系统 `AppWidgetManager` 按已登记的接收器查实例 id，不依赖 Glance DataStore 里
   * 缓存的 provider 类名映射：即使旧版本包经 R8 混淆后留下过期的 provider 类名、或缓存
   * 异常，都不会中断点按后的提醒取消与后台写库。
   */
  suspend fun redrawAll(
    context: Context,
    widget: JotsyGlanceWidget,
    guaranteedId: GlanceId? = null,
  ) {
    val glanceIds = LinkedHashSet(resolveGlanceIds(context, widget))
    val receiver = WidgetKinds.receiverClasses[widget.kind]?.java
    if (
      guaranteedId != null &&
        guaranteedId !in glanceIds &&
        receiver != null &&
        isBoundToReceiver(context, guaranteedId, receiver)
    ) {
      glanceIds.add(guaranteedId)
    }
    for (id in glanceIds) {
      try {
        redraw(context, widget, id)
      } catch (_: IllegalArgumentException) {
        // 小组件在重画期间被移除时跳过，不阻塞其余实例与后台写库。
      }
    }
  }

  internal fun resolveGlanceIds(
    context: Context,
    widget: JotsyGlanceWidget,
  ): List<GlanceId> {
    val receiver = WidgetKinds.receiverClasses[widget.kind]?.java ?: return emptyList()
    val appWidgetIds =
      AppWidgetManager.getInstance(context).getAppWidgetIds(ComponentName(context, receiver))
    if (appWidgetIds.isEmpty()) return emptyList()
    val glanceManager = GlanceAppWidgetManager(context)
    val resolved = ArrayList<GlanceId>(appWidgetIds.size)
    for (appWidgetId in appWidgetIds) {
      try {
        resolved.add(glanceManager.getGlanceIdBy(appWidgetId))
      } catch (_: IllegalArgumentException) {
        // 实例刚被移除，跳过即可。
      }
    }
    return resolved
  }

  private fun isBoundToReceiver(
    context: Context,
    glanceId: GlanceId,
    receiver: Class<*>,
  ): Boolean {
    val appWidgetId =
      try {
        GlanceAppWidgetManager(context).getAppWidgetId(glanceId)
      } catch (_: IllegalArgumentException) {
        return false
      }
    val info = AppWidgetManager.getInstance(context).getAppWidgetInfo(appWidgetId) ?: return false
    return info.provider == ComponentName(context, receiver)
  }

  /** 测试注入的重画钩子；正式运行时为 null，走 Glance 默认状态刷新与重组。 */
  internal var redrawOverride: (suspend (Context, GlanceAppWidget, GlanceId) -> Unit)? = null

  /** 重画一个实例：先让 Glance 重新读一遍状态（SharedPreferences），再重组。 */
  suspend fun redraw(context: Context, widget: GlanceAppWidget, id: GlanceId) {
    redrawOverride?.let {
      it(context, widget, id)
      return
    }
    updateAppWidgetState(context, HomeWidgetGlanceStateDefinition(), id) { it }
    widget.update(context, id)
  }

  /** home_widget 存数据的 SharedPreferences（插件里的常量是 internal，这里写同一个名字）。 */
  private const val HOME_WIDGET_PREFERENCES = "HomeWidgetPreferences"
}
