package com.jotsy.diary.widgets

import android.app.Application
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProviderInfo
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.View
import android.view.ViewGroup
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.glance.GlanceId
import androidx.glance.action.actionParametersOf
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.glance.appwidget.action.ActionCallback
import androidx.glance.appwidget.action.RunCallbackAction
import com.jotsy.diary.TodoReminderRecord
import com.jotsy.diary.TodoReminderStore
import com.jotsy.diary.widgets.kinds.ActiveFocusInfo
import com.jotsy.diary.widgets.kinds.FocusWidget
import com.jotsy.diary.widgets.kinds.GlanceWidget
import com.jotsy.diary.widgets.kinds.GlanceWidgetReceiver
import com.jotsy.diary.widgets.kinds.HabitBoardSnapshot
import com.jotsy.diary.widgets.kinds.HabitsWidget
import com.jotsy.diary.widgets.kinds.HabitsWidgetReceiver
import com.jotsy.diary.widgets.kinds.MoodCalendarWidget
import com.jotsy.diary.widgets.kinds.MoodCalendarWidgetReceiver
import com.jotsy.diary.widgets.kinds.OnThisDayWidget
import com.jotsy.diary.widgets.kinds.PhotoMemoriesWidget
import com.jotsy.diary.widgets.kinds.QuickAction
import com.jotsy.diary.widgets.kinds.QuickCaptureWidget
import com.jotsy.diary.widgets.kinds.QuickShortcutWidget
import com.jotsy.diary.widgets.kinds.QuickShortcutWidgetReceiver
import com.jotsy.diary.widgets.kinds.RecentDiariesWidgetReceiver
import com.jotsy.diary.widgets.kinds.TodayWidget
import com.jotsy.diary.widgets.kinds.TodayWidgetReceiver
import com.jotsy.diary.widgets.kinds.TodoEntry
import com.jotsy.diary.widgets.kinds.TodosWidget
import com.jotsy.diary.widgets.kinds.TodosWidgetReceiver
import com.jotsy.diary.widgets.kinds.WeekWidget
import com.jotsy.diary.widgets.kinds.WeekWidgetReceiver
import com.jotsy.diary.widgets.kinds.YearPixelsWidget
import com.jotsy.diary.widgets.kinds.YearPixelsWidgetReceiver
import es.antonborri.home_widget.HomeWidgetBackgroundReceiver
import java.io.File
import java.time.LocalDate
import java.time.LocalDateTime
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/**
 * 桌面小组件原地交互（[WidgetActions]）的单元测试：
 * - 校验全部 [ActionCallback] 子类均可按 Glance `RunCallbackAction` 的反射口径通过无参构造实例化；
 * - 校验待办勾选 / 恢复、心情切换、翻月 / 翻篇 / 换照片的乐观状态、提醒取消与后台广播；
 * - 校验缺失参数与 `AppWidgetManager` 实例查找等边界路径。
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30, 34])
class WidgetActionsTest {
  private lateinit var context: Application
  private val redrawn = mutableListOf<Pair<String, GlanceId>>()

  @Before
  fun setUp() {
    context = RuntimeEnvironment.getApplication()
    redrawn.clear()
    WidgetState.redrawOverride = { _, widget, id ->
      val kind = (widget as? JotsyGlanceWidget)?.kind ?: widget.javaClass.simpleName
      redrawn.add(kind to id)
    }
    WidgetState.homeWidgetPreferences(context).edit().clear().commit()
    context.getSharedPreferences("JotsyWidgetState", Context.MODE_PRIVATE).edit().clear().commit()
    context.getSharedPreferences("jotsy_todo_reminders", Context.MODE_PRIVATE).edit().clear().commit()
    shadowOf(context).clearBroadcastIntents()
  }

  @After
  fun tearDown() {
    WidgetState.redrawOverride = null
    WidgetState.homeWidgetPreferences(context).edit().clear().commit()
    context.getSharedPreferences("JotsyWidgetState", Context.MODE_PRIVATE).edit().clear().commit()
    context.getSharedPreferences("jotsy_todo_reminders", Context.MODE_PRIVATE).edit().clear().commit()
    File(context.filesDir, "datastore").deleteRecursively()
  }

  private fun seedSnapshot(builtAt: Long = 1_000L): WidgetSnapshot {
    val raw =
      javaClass.classLoader!!.getResource("widget_snapshot_fixture.json")!!.readText()
    val json = JSONObject(raw).put("builtAt", builtAt)
    val prefs = WidgetState.homeWidgetPreferences(context)
    prefs.edit().putString(WidgetSnapshot.KEY, json.toString()).commit()
    return WidgetSnapshot.read(prefs)
  }

  private fun bindWidget(receiverClass: Class<*>, appWidgetId: Int): GlanceId {
    val manager = AppWidgetManager.getInstance(context)
    val provider = ComponentName(context, receiverClass)
    val info = AppWidgetProviderInfo().apply { this.provider = provider }
    shadowOf(manager).addBoundWidget(appWidgetId, info)
    return GlanceAppWidgetManager(context).getGlanceIdBy(appWidgetId)
  }

  /**
   * 统计带指定 `contentDescription` 且自身或祖先容器具备点击监听的视图数。
   * Glance 会把 `clickable` 挂在外层包装 `FrameLayout`，把 `contentDescription` 挂在内层 `mainViewId`。
   */
  private fun countClickableTargets(
    view: View,
    labels: Set<String>,
    ancestorClickable: Boolean = false,
  ): Int {
    val clickableHere = ancestorClickable || (view.isClickable && view.hasOnClickListeners())
    var count = if (clickableHere && view.contentDescription?.toString() in labels) 1 else 0
    if (view is ViewGroup) {
      for (i in 0 until view.childCount) {
        count += countClickableTargets(view.getChildAt(i), labels, clickableHere)
      }
    }
    return count
  }

  @Test
  fun everyWidgetActionCallbackHasPublicNoArgConstructor() {
    val actions =
      listOf(
        WidgetActions.completeTodo("t1", "2026-11-15"),
        WidgetActions.reopenTodo("t1"),
        WidgetActions.logHabit("h1", 250.0, "2026-11-15"),
        WidgetActions.setMood("2026-11-15", "good"),
        WidgetActions.shiftMonth(-1),
        WidgetActions.shufflePhoto(),
        WidgetActions.shiftEntry(1),
        WidgetActions.shiftRecentEntry(1),
      )

    val classes = actions.map { (it as RunCallbackAction).callbackClass }.distinct()
    assertEquals(8, classes.size)
    for (callbackClass in classes) {
      assertTrue(
        "${callbackClass.name} must implement ActionCallback",
        ActionCallback::class.java.isAssignableFrom(callbackClass),
      )
      val instance = callbackClass.getDeclaredConstructor().newInstance()
      assertTrue(instance is ActionCallback)
    }
  }

  @Test
  fun completeAndReopenTodoUpdateOverlayCancelReminderAndBroadcast() = runBlocking {
    val snapshot = seedSnapshot(builtAt = 1_000L)
    val glanceId = bindWidget(TodosWidgetReceiver::class.java, 42)
    val summaryWidgetId = bindWidget(GlanceWidgetReceiver::class.java, 49)
    val firstOpen =
      TodoEntry.read(
        WidgetScope(
          context = context,
          snapshot = snapshot,
          instance = snapshot.instanceFor(42, TodosWidget.KIND),
          appWidgetId = 42,
          size = DpSize(328.dp, 160.dp),
          overlay = null,
          now = snapshot.builtAtDateTime() ?: LocalDateTime.of(2026, 11, 15, 10, 0),
        ),
      ).first.first()
    val due = firstOpen.due?.toString() ?: ""

    TodoReminderStore.save(
      context,
      TodoReminderRecord(
        id = 701,
        todoId = firstOpen.id,
        occurrence = due,
        title = firstOpen.title,
        body = "Due today",
        payload = "todo:{\"t\":\"${firstOpen.id}\",\"o\":\"$due\"}",
        fireAtMillis = 2_000_000_000_000L,
        localYear = 2026,
        localMonth = 11,
        localDay = 15,
        localHour = 9,
        localMinute = 0,
        snoozeMinutes = 10,
        hideOnLockScreen = false,
        channelName = "Reminders",
        channelDescription = "",
        completeLabel = "Complete",
        snoozeLabel = "Snooze",
      ),
    )

    val completeAction = WidgetActions.completeTodo(firstOpen.id, due.ifEmpty { null }) as RunCallbackAction
    completeAction.callbackClass.getDeclaredConstructor().newInstance()
      .onAction(context, glanceId, completeAction.parameters)

    val prefs = WidgetState.homeWidgetPreferences(context)
    val afterCompleteOverlay = WidgetOverlay.read(prefs)
    assertEquals(true, WidgetOverlay.todoDone(afterCompleteOverlay, snapshot, firstOpen.id))
    assertTrue(TodoReminderStore.loadAll(context).isEmpty())
    assertTrue(redrawn.contains(TodosWidget.KIND to glanceId))
    assertTrue(redrawn.contains(GlanceWidget.KIND to summaryWidgetId))

    val scopeAfterComplete =
      WidgetScope(
        context = context,
        snapshot = snapshot,
        instance = snapshot.instanceFor(42, TodosWidget.KIND),
        appWidgetId = 42,
        size = DpSize(328.dp, 160.dp),
        overlay = afterCompleteOverlay,
        now = snapshot.builtAtDateTime() ?: LocalDateTime.of(2026, 11, 15, 10, 0),
      )
    val (openAfterComplete, doneAfterComplete) = TodoEntry.read(scopeAfterComplete)
    assertFalse(openAfterComplete.any { it.id == firstOpen.id })
    assertTrue(doneAfterComplete.any { it.id == firstOpen.id && it.done })

    val completeBroadcast =
      shadowOf(context).broadcastIntents.last {
        it.component?.className == HomeWidgetBackgroundReceiver::class.java.name
      }
    assertEquals("jotsy", completeBroadcast.data?.scheme)
    assertEquals("widget-action", completeBroadcast.data?.host)
    assertEquals("/todo-complete", completeBroadcast.data?.path)
    assertEquals(firstOpen.id, completeBroadcast.data?.getQueryParameter("id"))
    assertEquals(due, completeBroadcast.data?.getQueryParameter("due"))

    shadowOf(context).clearBroadcastIntents()
    val reopenAction = WidgetActions.reopenTodo(firstOpen.id) as RunCallbackAction
    reopenAction.callbackClass.getDeclaredConstructor().newInstance()
      .onAction(context, glanceId, reopenAction.parameters)

    val afterReopenOverlay = WidgetOverlay.read(prefs)
    assertEquals(false, WidgetOverlay.todoDone(afterReopenOverlay, snapshot, firstOpen.id))
    val reopenBroadcast =
      shadowOf(context).broadcastIntents.last {
        it.component?.className == HomeWidgetBackgroundReceiver::class.java.name
      }
    assertEquals("/todo-reopen", reopenBroadcast.data?.path)
    assertEquals(firstOpen.id, reopenBroadcast.data?.getQueryParameter("id"))
  }

  @Test
  fun completeTodoWithoutDueDateSendsEmptyDueParameter() = runBlocking {
    seedSnapshot(builtAt = 1_000L)
    val glanceId = bindWidget(TodosWidgetReceiver::class.java, 43)
    val action = WidgetActions.completeTodo("todo-no-due", null) as RunCallbackAction

    action.callbackClass.getDeclaredConstructor().newInstance()
      .onAction(context, glanceId, action.parameters)

    val broadcast =
      shadowOf(context).broadcastIntents.last {
        it.component?.className == HomeWidgetBackgroundReceiver::class.java.name
      }
    assertEquals("/todo-complete", broadcast.data?.path)
    assertEquals("todo-no-due", broadcast.data?.getQueryParameter("id"))
    assertEquals("", broadcast.data?.getQueryParameter("due"))
  }

  @Test
  fun setMoodTogglesSelectionAndBroadcastsToDart() = runBlocking {
    val snapshot = seedSnapshot(builtAt = 1_000L)
    val todayId = bindWidget(TodayWidgetReceiver::class.java, 44)
    val glanceId = bindWidget(GlanceWidgetReceiver::class.java, 61)
    val weekId = bindWidget(WeekWidgetReceiver::class.java, 62)
    val calendarId = bindWidget(MoodCalendarWidgetReceiver::class.java, 63)
    val yearId = bindWidget(YearPixelsWidgetReceiver::class.java, 64)
    val day = "2026-11-15"

    val setAction = WidgetActions.setMood(day, "great") as RunCallbackAction
    setAction.callbackClass.getDeclaredConstructor().newInstance()
      .onAction(context, todayId, setAction.parameters)

    val prefs = WidgetState.homeWidgetPreferences(context)
    assertEquals("great", WidgetOverlay.mood(WidgetOverlay.read(prefs), snapshot, day))
    assertEquals(
      setOf(
        TodayWidget.KIND to todayId,
        GlanceWidget.KIND to glanceId,
        WeekWidget.KIND to weekId,
        MoodCalendarWidget.KIND to calendarId,
        YearPixelsWidget.KIND to yearId,
      ),
      redrawn.toSet(),
    )
    val setBroadcast =
      shadowOf(context).broadcastIntents.last {
        it.component?.className == HomeWidgetBackgroundReceiver::class.java.name
      }
    assertEquals("/mood", setBroadcast.data?.path)
    assertEquals(day, setBroadcast.data?.getQueryParameter("day"))
    assertEquals("great", setBroadcast.data?.getQueryParameter("mood"))

    // 再次点按同一个心情应当取消。
    shadowOf(context).clearBroadcastIntents()
    setAction.callbackClass.getDeclaredConstructor().newInstance()
      .onAction(context, todayId, setAction.parameters)
    assertNull(WidgetOverlay.mood(WidgetOverlay.read(prefs), snapshot, day))
    val clearBroadcast =
      shadowOf(context).broadcastIntents.last {
        it.component?.className == HomeWidgetBackgroundReceiver::class.java.name
      }
    assertEquals("", clearBroadcast.data?.getQueryParameter("mood"))
  }

  @Test
  fun localDisplayOnlyActionsUpdateNativeState() = runBlocking {
    seedSnapshot(builtAt = 1_000L)
    val glanceId = bindWidget(TodosWidgetReceiver::class.java, 45)

    val shiftMonth = WidgetActions.shiftMonth(-1) as RunCallbackAction
    shiftMonth.callbackClass.getDeclaredConstructor().newInstance()
      .onAction(context, glanceId, shiftMonth.parameters)
    assertEquals(-1, WidgetState.monthOffset(context, 45))

    val shufflePhoto = WidgetActions.shufflePhoto() as RunCallbackAction
    shufflePhoto.callbackClass.getDeclaredConstructor().newInstance()
      .onAction(context, glanceId, shufflePhoto.parameters)
    assertEquals(1, WidgetState.photoOffset(context, 45))

    val shiftEntry = WidgetActions.shiftEntry(1) as RunCallbackAction
    shiftEntry.callbackClass.getDeclaredConstructor().newInstance()
      .onAction(context, glanceId, shiftEntry.parameters)
    assertEquals(1, WidgetState.entryIndex(context, 45, WidgetDates.key(LocalDate.now())))

    val recentId = bindWidget(RecentDiariesWidgetReceiver::class.java, 47)
    val shiftRecent = WidgetActions.shiftRecentEntry(1) as RunCallbackAction
    shiftRecent.callbackClass.getDeclaredConstructor().newInstance()
      .onAction(context, recentId, shiftRecent.parameters)
    assertEquals(1, WidgetState.recentEntryIndex(context, 47, WidgetDates.key(LocalDate.now())))

    assertTrue(
      shadowOf(context).broadcastIntents.none {
        it.component?.className == HomeWidgetBackgroundReceiver::class.java.name
      },
    )
  }

  @Test
  fun logHabitAccumulatesOverlayRedrawsWidgetsAndBroadcastsToDart() = runBlocking {
    val snapshot = seedSnapshot(builtAt = 1_000L)
    val habitsId = bindWidget(HabitsWidgetReceiver::class.java, 81)
    val shortcutId = bindWidget(QuickShortcutWidgetReceiver::class.java, 82)
    val day = "2026-11-15"

    val logAction = WidgetActions.logHabit("habit-water", 250.0, day) as RunCallbackAction
    logAction.callbackClass.getDeclaredConstructor().newInstance()
      .onAction(context, habitsId, logAction.parameters)
    logAction.callbackClass.getDeclaredConstructor().newInstance()
      .onAction(context, habitsId, logAction.parameters)

    val prefs = WidgetState.homeWidgetPreferences(context)
    val overlay = WidgetOverlay.read(prefs)
    assertEquals(500.0, WidgetOverlay.habitDelta(overlay, snapshot, "habit-water", day), 0.001)
    assertTrue(redrawn.contains(HabitsWidget.KIND to habitsId))
    assertTrue(redrawn.contains(QuickShortcutWidget.KIND to shortcutId))

    val scope =
      WidgetScope(
        context = context,
        snapshot = snapshot,
        instance = snapshot.instanceFor(81, HabitsWidget.KIND),
        appWidgetId = 81,
        size = DpSize(160.dp, 160.dp),
        overlay = overlay,
        now = LocalDateTime.of(2026, 11, 15, 14, 30),
      )
    val water = HabitBoardSnapshot.read(scope).items.first { it.id == "habit-water" }
    assertEquals(2000.0, water.value, 0.001)
    assertTrue(water.reached)

    val broadcast =
      shadowOf(context).broadcastIntents.last {
        it.component?.className == HomeWidgetBackgroundReceiver::class.java.name
      }
    assertEquals("/habit-log", broadcast.data?.path)
    assertEquals("habit-water", broadcast.data?.getQueryParameter("id"))
    assertEquals("250.0", broadcast.data?.getQueryParameter("value"))
    assertEquals(day, broadcast.data?.getQueryParameter("day"))
  }

  @Test
  fun activeFocusInfoExpiresAutomaticallyPastEndsAt() {
    val raw = javaClass.classLoader!!.getResource("widget_snapshot_fixture.json")!!.readText()
    val now = LocalDateTime.of(2026, 11, 15, 14, 30)
    val nowMs = now.atZone(java.time.ZoneId.systemDefault()).toInstant().toEpochMilli()
    val futureEndsMs = nowMs + 15 * 60 * 1000L
    val json = JSONObject(raw)
    json.getJSONObject("focus").put(
      "active",
      JSONObject()
        .put("phase", "focus")
        .put("paused", false)
        .put("plannedSeconds", 25 * 60)
        .put("elapsedSeconds", 10 * 60)
        .put("remainingMinutes", 15)
        .put("endsAtMs", futureEndsMs)
        .put("endsAtLabel", "14:45"),
    )
    val prefs = WidgetState.homeWidgetPreferences(context)
    prefs.edit().putString(WidgetSnapshot.KEY, json.toString()).commit()
    val snap = WidgetSnapshot.read(prefs)

    val activeScope =
      WidgetScope(
        context = context,
        snapshot = snap,
        instance = snap.instanceFor(null, FocusWidget.KIND),
        appWidgetId = null,
        size = DpSize(76.dp, 76.dp),
        overlay = null,
        now = now,
      )
    val info = ActiveFocusInfo.read(activeScope)
    assertNotNull(info)
    assertEquals("14:45", info!!.endsAtLabel)

    val expiredScope =
      WidgetScope(
        context = context,
        snapshot = snap,
        instance = snap.instanceFor(null, FocusWidget.KIND),
        appWidgetId = null,
        size = DpSize(76.dp, 76.dp),
        overlay = null,
        now = now.plusMinutes(20),
      )
    assertNull(ActiveFocusInfo.read(expiredScope))
  }

  @Test
  fun missingActionParametersAreIgnoredSafely() = runBlocking {
    seedSnapshot(builtAt = 1_000L)
    val glanceId = bindWidget(TodosWidgetReceiver::class.java, 46)
    val empty = actionParametersOf()

    WidgetActions.CompleteTodoAction().onAction(context, glanceId, empty)
    WidgetActions.ReopenTodoAction().onAction(context, glanceId, empty)
    WidgetActions.LogHabitAction().onAction(context, glanceId, empty)
    WidgetActions.SetMoodAction().onAction(context, glanceId, empty)
    WidgetActions.ShiftMonthAction().onAction(context, glanceId, empty)
    WidgetActions.ShiftEntryAction().onAction(context, glanceId, empty)
    WidgetActions.ShiftRecentEntryAction().onAction(context, glanceId, empty)

    assertNull(WidgetOverlay.read(WidgetState.homeWidgetPreferences(context)))
    assertEquals(0, WidgetState.monthOffset(context, 46))
    assertTrue(
      shadowOf(context).broadcastIntents.none {
        it.component?.className == HomeWidgetBackgroundReceiver::class.java.name
      },
    )
  }

  @Test
  fun resolveGlanceIdsFindsWidgetsViaAppWidgetManagerWithoutGlanceCache() {
    bindWidget(TodosWidgetReceiver::class.java, 51)
    bindWidget(TodosWidgetReceiver::class.java, 52)

    val resolved = WidgetState.resolveGlanceIds(context, TodosWidget())
    val manager = GlanceAppWidgetManager(context)
    val appWidgetIds = resolved.map { manager.getAppWidgetId(it) }.toSet()
    assertEquals(setOf(51, 52), appWidgetIds)
  }

  @Test
  fun completeTodoDoesNotReadGlanceDataStoreWhenOtherWidgetNotPinned() = runBlocking {
    val snapshot = seedSnapshot(builtAt = 1_000L)
    val todosId = bindWidget(TodosWidgetReceiver::class.java, 53)
    // 故意写坏 GlanceAppWidgetManager 的 DataStore 文件：未固定今日速览时不得回退读取缓存。
    val dataStoreDir = File(context.filesDir, "datastore").apply { mkdirs() }
    File(dataStoreDir, "GlanceAppWidgetManager-${Application.getProcessName()}.preferences_pb")
      .writeBytes(byteArrayOf(0xFF.toByte(), 0xFF.toByte(), 0xFF.toByte(), 0xFF.toByte()))

    TodoReminderStore.save(
      context,
      TodoReminderRecord(
        id = 702,
        todoId = "todo-only-pinned",
        occurrence = "2026-11-15",
        title = "Pinned todo",
        body = "Due today",
        payload = "todo:{\"t\":\"todo-only-pinned\",\"o\":\"2026-11-15\"}",
        fireAtMillis = 2_000_000_000_000L,
        localYear = 2026,
        localMonth = 11,
        localDay = 15,
        localHour = 9,
        localMinute = 0,
        snoozeMinutes = 10,
        hideOnLockScreen = false,
        channelName = "Reminders",
        channelDescription = "",
        completeLabel = "Complete",
        snoozeLabel = "Snooze",
      ),
    )

    assertTrue(WidgetState.resolveGlanceIds(context, GlanceWidget()).isEmpty())

    val action = WidgetActions.completeTodo("todo-only-pinned", "2026-11-15") as RunCallbackAction
    action.callbackClass.getDeclaredConstructor().newInstance()
      .onAction(context, todosId, action.parameters)

    val prefs = WidgetState.homeWidgetPreferences(context)
    assertEquals(true, WidgetOverlay.todoDone(WidgetOverlay.read(prefs), snapshot, "todo-only-pinned"))
    assertEquals(listOf(TodosWidget.KIND to todosId), redrawn)
    assertTrue(TodoReminderStore.loadAll(context).isEmpty())

    val broadcast =
      shadowOf(context).broadcastIntents.last {
        it.component?.className == HomeWidgetBackgroundReceiver::class.java.name
      }
    assertEquals("/todo-complete", broadcast.data?.path)
    assertEquals("todo-only-pinned", broadcast.data?.getQueryParameter("id"))
    assertEquals("2026-11-15", broadcast.data?.getQueryParameter("due"))
  }

  @Test
  fun completeAndReopenTodoSkipRemovedGuaranteedIdAndStillPersist() = runBlocking {
    val snapshot = seedSnapshot(builtAt = 1_000L)
    val removedId =
      GlanceAppWidgetManager(context)
        .getGlanceIdBy(Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, 77))!!

    TodoReminderStore.save(
      context,
      TodoReminderRecord(
        id = 703,
        todoId = "todo-removed-widget",
        occurrence = "2026-11-15",
        title = "Removed widget todo",
        body = "Due today",
        payload = "todo:{\"t\":\"todo-removed-widget\",\"o\":\"2026-11-15\"}",
        fireAtMillis = 2_000_000_000_000L,
        localYear = 2026,
        localMonth = 11,
        localDay = 15,
        localHour = 9,
        localMinute = 0,
        snoozeMinutes = 10,
        hideOnLockScreen = false,
        channelName = "Reminders",
        channelDescription = "",
        completeLabel = "Complete",
        snoozeLabel = "Snooze",
      ),
    )

    val completeAction =
      WidgetActions.completeTodo("todo-removed-widget", "2026-11-15") as RunCallbackAction
    completeAction.callbackClass.getDeclaredConstructor().newInstance()
      .onAction(context, removedId, completeAction.parameters)

    val prefs = WidgetState.homeWidgetPreferences(context)
    assertTrue(redrawn.isEmpty())
    assertEquals(
      true,
      WidgetOverlay.todoDone(WidgetOverlay.read(prefs), snapshot, "todo-removed-widget"),
    )
    assertTrue(TodoReminderStore.loadAll(context).isEmpty())
    val completeBroadcast =
      shadowOf(context).broadcastIntents.last {
        it.component?.className == HomeWidgetBackgroundReceiver::class.java.name
      }
    assertEquals("/todo-complete", completeBroadcast.data?.path)
    assertEquals("todo-removed-widget", completeBroadcast.data?.getQueryParameter("id"))

    // 另一枚待办小组件仍在桌面上时，仅重画剩余实例、跳过已移除的兜底 ID，且继续发写库广播。
    val remainingId = bindWidget(TodosWidgetReceiver::class.java, 78)
    shadowOf(context).clearBroadcastIntents()
    val reopenAction = WidgetActions.reopenTodo("todo-removed-widget") as RunCallbackAction
    reopenAction.callbackClass.getDeclaredConstructor().newInstance()
      .onAction(context, removedId, reopenAction.parameters)

    assertEquals(listOf(TodosWidget.KIND to remainingId), redrawn)
    assertEquals(
      false,
      WidgetOverlay.todoDone(WidgetOverlay.read(prefs), snapshot, "todo-removed-widget"),
    )
    val reopenBroadcast =
      shadowOf(context).broadcastIntents.last {
        it.component?.className == HomeWidgetBackgroundReceiver::class.java.name
      }
    assertEquals("/todo-reopen", reopenBroadcast.data?.path)
    assertEquals("todo-removed-widget", reopenBroadcast.data?.getQueryParameter("id"))
  }

  @Test
  fun redrawAllSkipsInvalidOrDifferentReceiverGuaranteedId() = runBlocking {
    val wrongReceiverId = bindWidget(GlanceWidgetReceiver::class.java, 88)
    val nonAppWidgetId = object : GlanceId {}

    WidgetState.redrawAll(context, TodosWidget(), guaranteedId = wrongReceiverId)
    WidgetState.redrawAll(context, TodosWidget(), guaranteedId = nonAppWidgetId)

    assertTrue(redrawn.isEmpty())
  }

  @Test
  fun interactiveWidgetsRenderClickableActionTargetsAcrossLayouts() {
    val snapshot = WidgetRenderSupport.fixture(context)
    val checkLabel = snapshot.string("todoCheck")
    val uncheckLabel = snapshot.string("todoUncheck")
    assertNotNull(checkLabel)
    assertTrue(checkLabel.isNotEmpty())
    assertTrue(uncheckLabel.isNotEmpty())

    for (size in listOf(DpSize(160.dp, 160.dp), DpSize(328.dp, 160.dp), DpSize(328.dp, 328.dp))) {
      val state =
        WidgetPreviewState(
          snapshot = snapshot,
          instance = snapshot.instanceFor(null, TodosWidget.KIND),
          now = snapshot.builtAtDateTime(),
        )
      val root = WidgetRenderSupport.render(context, TodosWidget(), size, state)
      val hits = countClickableTargets(root, setOf(checkLabel, uncheckLabel))
      assertTrue("TodosWidget at $size must expose clickable check targets", hits > 0)
    }

    val shuffleLabel = snapshot.string("photoShuffle")
    val photoRoot =
      WidgetRenderSupport.render(
        context,
        PhotoMemoriesWidget(),
        DpSize(328.dp, 160.dp),
        WidgetPreviewState(
          snapshot = snapshot,
          instance = snapshot.instanceFor(null, PhotoMemoriesWidget.KIND),
          now = snapshot.builtAtDateTime(),
        ),
      )
    assertTrue(countClickableTargets(photoRoot, setOf(shuffleLabel)) > 0)

    val nextLabel = snapshot.string("entryNext")
    val memoryRoot =
      WidgetRenderSupport.render(
        context,
        OnThisDayWidget(),
        DpSize(328.dp, 160.dp),
        WidgetPreviewState(
          snapshot = snapshot,
          instance = snapshot.instanceFor(null, OnThisDayWidget.KIND),
          now = snapshot.builtAtDateTime(),
        ),
      )
    assertTrue(countClickableTargets(memoryRoot, setOf(nextLabel)) > 0)
  }

  @Test
  fun quickCaptureActionsCarryNotebookAndChapterInWriteUris() {
    val snapshot = WidgetRenderSupport.fixture(context)
    val content =
      JSONObject()
        .put("actions", org.json.JSONArray(listOf("write", "camera", "voice", "search")))
        .put("notebook", "nb-travel")
        .put("chapter", "ch-kyoto")
    val instance =
      WidgetRenderSupport.instance(
        snapshot,
        QuickCaptureWidget.KIND,
        JSONObject(),
        content,
      )
    val scope =
      WidgetScope(
        context = context,
        snapshot = snapshot,
        instance = instance,
        appWidgetId = 91,
        size = DpSize(328.dp, 160.dp),
        overlay = null,
        now = snapshot.builtAtDateTime() ?: LocalDateTime.of(2026, 11, 15, 10, 0),
      )

    val actions = QuickAction.listOf(scope)
    assertEquals(4, actions.size)
    assertEquals("nb-travel", actions[0].uri.getQueryParameter("notebook"))
    assertEquals("ch-kyoto", actions[0].uri.getQueryParameter("chapter"))
    assertNull(actions[0].uri.getQueryParameter("with"))

    assertEquals("nb-travel", actions[1].uri.getQueryParameter("notebook"))
    assertEquals("ch-kyoto", actions[1].uri.getQueryParameter("chapter"))
    assertEquals("camera", actions[1].uri.getQueryParameter("with"))

    assertEquals("nb-travel", actions[2].uri.getQueryParameter("notebook"))
    assertEquals("ch-kyoto", actions[2].uri.getQueryParameter("chapter"))
    assertEquals("voice", actions[2].uri.getQueryParameter("with"))

    // 缺少日记本时不会携带孤立章节参数。
    val orphanScope =
      WidgetScope(
        context = context,
        snapshot = snapshot,
        instance =
          WidgetRenderSupport.instance(
            snapshot,
            QuickCaptureWidget.KIND,
            JSONObject(),
            JSONObject()
              .put("actions", org.json.JSONArray(listOf("write")))
              .put("chapter", "ch-kyoto"),
          ),
        appWidgetId = 92,
        size = DpSize(160.dp, 160.dp),
        overlay = null,
        now = snapshot.builtAtDateTime() ?: LocalDateTime.of(2026, 11, 15, 10, 0),
      )
    val orphanAction = QuickAction.listOf(orphanScope).single()
    assertNull(orphanAction.uri.getQueryParameter("notebook"))
    assertNull(orphanAction.uri.getQueryParameter("chapter"))
  }
}
