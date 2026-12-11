package com.jotsy.diary.widgets.kinds

import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.glance.GlanceModifier
import androidx.glance.action.Action
import androidx.glance.action.clickable
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxHeight
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.semantics.contentDescription
import androidx.glance.semantics.semantics
import androidx.glance.text.FontWeight
import com.jotsy.diary.widgets.JotsyGlanceWidget
import com.jotsy.diary.widgets.WidgetActions
import com.jotsy.diary.widgets.WidgetEmptyState
import com.jotsy.diary.widgets.WidgetFrame
import com.jotsy.diary.widgets.WidgetIcon
import com.jotsy.diary.widgets.WidgetLaunch
import com.jotsy.diary.widgets.WidgetScope
import com.jotsy.diary.widgets.WidgetText
import com.jotsy.diary.widgets.WidgetWavyRing
import com.jotsy.diary.widgets.roundedBackground
import es.antonborri.home_widget.HomeWidgetGlanceWidgetReceiver
import org.json.JSONObject

/**
 * 待办清单（支持 2×1 / 4×1 / 2×2 / 4×2 / 4×4）：
 * - 2×1：胶囊，左圆圈直接勾选下一件 + 标题 + 截止/剩余件数；
 * - 4×1：胶囊，左勾选 + 标题与截止/清单 + 剩余中性胶囊 + 右侧强调色 + 新待办圆钮；
 * - 2×2：顶部 34dp 小波浪环（含勾选图标）+ 标题 + 强调色 + 钮 + 3 条紧凑待办；
 * - 4×2：左侧 106dp 主容器进度块（76dp 波浪环 + 完成分数 + 视图名），右侧剩余数 + 强调色 + 钮 + 3 条待办；
 * - 4×4：顶部 46dp 波浪环 + 标题日期 + 更多圆钮，中部按“逾期 / 今天 / 已完成”分组，底部 38dp 主容器“新待办”胶囊。
 */
class TodosWidget :
  JotsyGlanceWidget(KIND, setOf(ROW, ROW_WIDE, SQUARE, SQUARE_ROOMY, WIDE, WIDE_TALL, LARGE, LARGE_TALL)) {
  override val featureIconKey: String = "todo"

  @Composable
  override fun Content(scope: WidgetScope) {
    val section = scope.snapshot.section("todos")
    val lists = section?.optJSONObject("lists")
    val listId = scope.content.optString("list")
    val requested = scope.content.optString("view", "today")
    val view = if (requested == "list" && (listId.isEmpty() || lists?.has(listId) != true)) "all" else requested
    val (open, done) = TodoEntry.read(scope)
    val today = scope.todoToday
    fun matches(entry: TodoEntry) =
      when (view) {
        "today" -> entry.due != null && !entry.due.isAfter(today)
        "planned" -> entry.due != null
        "list" -> entry.list == listId
        else -> true
      }
    val shownOpen = open.filter(::matches)
    val doneToday = done.filter { view != "list" || it.list == listId }
    val shownDone = if (scope.content.optBoolean("completed", true)) doneToday else emptyList()
    val title =
      when (view) {
        "today" -> scope.snapshot.string("todoViewToday")
        "planned" -> scope.snapshot.string("todoViewPlanned")
        "list" -> lists?.optString(listId).orEmpty()
        else -> scope.snapshot.string("todoViewAll")
      }
    val add = WidgetLaunch.action(scope.context, "todo-new", mapOf("list" to listId.takeIf { view == "list" }))
    val openTab = WidgetLaunch.action(scope.context, "todos")
    val total = shownOpen.size + doneToday.size
    val frac = if (total == 0) 0f else doneToday.size.toFloat() / total
    val remainingText =
      if (shownOpen.isEmpty()) scope.snapshot.string("todoAllDone")
      else scope.snapshot.plural("todosRemaining", shownOpen.size.toLong())

    when {
      scope.size.height < SQUARE.height && scope.size.width < ROW_WIDE.width ->
        CompactRowLayout(scope, title, view == "today", shownOpen, openTab)
      scope.size.height < SQUARE.height ->
        WideRowLayout(scope, title, view == "today", shownOpen, lists, add, openTab)
      scope.size.height >= LARGE.height ->
        LargeLayout(scope, title, view == "today", shownOpen, shownDone, doneToday.size, total, frac, remainingText, add, openTab)
      scope.size.width >= WIDE.width ->
        WideLayout(scope, title, view == "today", shownOpen, shownDone, doneToday.size, total, frac, remainingText, add, openTab)
      else ->
        SquareLayout(scope, title, view == "today", shownOpen, shownDone, doneToday.size, total, frac, add)
    }
  }

  companion object {
    const val KIND = "todos"
    val ROW = DpSize(110.dp, 40.dp)
    val ROW_WIDE = DpSize(250.dp, 40.dp)
    val SQUARE = DpSize(110.dp, 110.dp)
    val WIDE = DpSize(250.dp, 110.dp)
    val LARGE = DpSize(250.dp, 250.dp)
    val SQUARE_ROOMY = DpSize(140.dp, 140.dp)
    val WIDE_TALL = DpSize(250.dp, 150.dp)
    val LARGE_TALL = DpSize(250.dp, 320.dp)
  }
}

class TodosWidgetReceiver : HomeWidgetGlanceWidgetReceiver<TodosWidget>() {
  override val glanceAppWidget = TodosWidget()
}

@Composable
private fun CompactRowLayout(
  scope: WidgetScope,
  title: String,
  todayView: Boolean,
  open: List<TodoEntry>,
  openTab: Action,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  val first = open.firstOrNull()
  WidgetFrame(scope, openTab, padding = 10.dp) {
    if (first == null) {
      Row(modifier = GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
        Box(modifier = GlanceModifier.size(44.dp), contentAlignment = Alignment.Center) {
          WidgetIcon(scope, "checked", 22.dp, colors.accent)
        }
        Spacer(GlanceModifier.width(6.dp))
        Column(modifier = GlanceModifier.defaultWeight()) {
          WidgetText(scope, snap.string("todoAllDone"), 13.5f, colors.content, FontWeight.Bold)
          Spacer(GlanceModifier.height(2.dp))
          WidgetText(scope, title, 11f, colors.contentVariant)
        }
      }
    } else {
      val restCount = open.size - 1
      val dueInfo = if (scope.content.optBoolean("due", true)) first.dueText(scope, todayView) else null
      val moreText = if (restCount > 0) snap.plural("todosMoreLeft", restCount.toLong()) else null
      Row(modifier = GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
        Box(
          modifier =
            GlanceModifier.size(44.dp)
              .clickable(WidgetActions.completeTodo(first.id, first.due?.toString()))
              .semantics { contentDescription = snap.string("todoCheck") },
          contentAlignment = Alignment.Center,
        ) {
          WidgetIcon(scope, "unchecked", 22.dp, colors.contentVariant)
        }
        Spacer(GlanceModifier.width(6.dp))
        Column(
          modifier =
            GlanceModifier.defaultWeight()
              .clickable(WidgetLaunch.action(scope.context, "todo", mapOf("id" to first.id))),
        ) {
          WidgetText(scope, first.title, 14f, colors.content, FontWeight.Bold)
          if (dueInfo != null || moreText != null) {
            Spacer(GlanceModifier.height(2.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
              if (dueInfo != null) {
                WidgetText(
                  scope,
                  dueInfo.first,
                  11f,
                  if (dueInfo.second) colors.danger else colors.contentVariant,
                  if (dueInfo.second) FontWeight.Medium else FontWeight.Normal,
                )
              }
              if (dueInfo != null && moreText != null) {
                WidgetText(scope, " · ", 11f, colors.contentVariant)
              }
              if (moreText != null) {
                WidgetText(scope, moreText, 11f, colors.contentVariant)
              }
            }
          }
        }
      }
    }
  }
}

@Composable
private fun WideRowLayout(
  scope: WidgetScope,
  title: String,
  todayView: Boolean,
  open: List<TodoEntry>,
  lists: JSONObject?,
  add: Action,
  openTab: Action,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  val first = open.firstOrNull()
  WidgetFrame(scope, openTab, padding = 10.dp) {
    Row(modifier = GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
      if (first == null) {
        Box(modifier = GlanceModifier.size(44.dp), contentAlignment = Alignment.Center) {
          WidgetIcon(scope, "checked", 22.dp, colors.accent)
        }
        Spacer(GlanceModifier.width(8.dp))
        Column(modifier = GlanceModifier.defaultWeight()) {
          WidgetText(scope, snap.string("todoAllDone"), 14.5f, colors.content, FontWeight.Bold)
          Spacer(GlanceModifier.height(2.dp))
          WidgetText(scope, title, 11.5f, colors.contentVariant)
        }
      } else {
        val restCount = open.size - 1
        val dueInfo = if (scope.content.optBoolean("due", true)) first.dueText(scope, todayView) else null
        val listName = first.list?.let { lists?.optString(it)?.ifEmpty { null } }
        Box(
          modifier =
            GlanceModifier.size(44.dp)
              .clickable(WidgetActions.completeTodo(first.id, first.due?.toString()))
              .semantics { contentDescription = snap.string("todoCheck") },
          contentAlignment = Alignment.Center,
        ) {
          WidgetIcon(scope, "unchecked", 22.dp, colors.contentVariant)
        }
        Spacer(GlanceModifier.width(8.dp))
        Column(
          modifier =
            GlanceModifier.defaultWeight()
              .clickable(WidgetLaunch.action(scope.context, "todo", mapOf("id" to first.id))),
        ) {
          WidgetText(scope, first.title, 15f, colors.content, FontWeight.Bold)
          if (dueInfo != null || listName != null) {
            Spacer(GlanceModifier.height(2.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
              if (dueInfo != null) {
                WidgetText(
                  scope,
                  dueInfo.first,
                  11f,
                  if (dueInfo.second) colors.danger else colors.contentVariant,
                  if (dueInfo.second) FontWeight.Medium else FontWeight.Normal,
                )
              }
              if (dueInfo != null && listName != null) {
                WidgetText(scope, " · ", 11f, colors.contentVariant)
              }
              if (listName != null) {
                WidgetText(scope, listName, 11f, colors.contentVariant)
              }
            }
          }
        }
        if (restCount > 0) {
          Spacer(GlanceModifier.width(8.dp))
          Box(
            modifier =
              GlanceModifier.height(32.dp)
                .roundedBackground(colors.neutralTile, 16.dp)
                .clickable(openTab)
                .padding(horizontal = 12.dp),
            contentAlignment = Alignment.Center,
          ) {
            WidgetText(
              scope,
              snap.plural("todosMoreLeft", restCount.toLong()),
              12f,
              colors.onNeutralTile,
              FontWeight.Medium,
            )
          }
        }
      }
      Spacer(GlanceModifier.width(8.dp))
      AddCircle(scope, 44.dp, add, iconSize = 14.dp)
    }
  }
}

@Composable
private fun WideLayout(
  scope: WidgetScope,
  title: String,
  todayView: Boolean,
  open: List<TodoEntry>,
  done: List<TodoEntry>,
  doneCount: Int,
  total: Int,
  frac: Float,
  remainingText: String,
  add: Action,
  openTab: Action,
) {
  val colors = scope.colors
  val rows = open + done
  WidgetFrame(scope, null, padding = 10.dp) {
    Row(modifier = GlanceModifier.fillMaxSize()) {
      Column(
        modifier =
          GlanceModifier.width(106.dp)
            .fillMaxHeight()
            .roundedBackground(colors.primaryTile, 18.dp)
            .clickable(openTab)
            .padding(10.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
      ) {
        Spacer(GlanceModifier.defaultWeight())
        WidgetWavyRing(
          scope = scope,
          fraction = frac,
          size = 76.dp,
          activeColor = colors.accent,
          trackColor = colors.primaryTileTrack,
          radiusUnits = 40f,
          ampUnits = 2.8f,
          waves = 10,
          gap = 0.07f,
          strokeUnits = 9f,
        ) {
          WidgetText(scope, "$doneCount/$total", 15f, colors.onPrimaryTile, FontWeight.Bold)
        }
        Spacer(GlanceModifier.defaultWeight())
        WidgetText(scope, title, 12.5f, colors.onPrimaryTile, FontWeight.Bold)
      }
      Spacer(GlanceModifier.width(10.dp))
      Column(modifier = GlanceModifier.defaultWeight().fillMaxHeight()) {
        Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
          WidgetText(
            scope,
            remainingText,
            12.5f,
            colors.contentVariant,
            FontWeight.Medium,
            modifier = GlanceModifier.defaultWeight(),
          )
          AddCircle(scope, 28.dp, add)
        }
        Spacer(GlanceModifier.height(4.dp))
        if (rows.isEmpty()) {
          WidgetEmptyState(scope, "checked", scope.snapshot.string(if (todayView) "todoEmptyToday" else "todoEmpty"))
        } else {
          Column(modifier = GlanceModifier.fillMaxWidth()) {
            rows.take(3).forEach { TodoRow(scope, it, todayView, rowHeight = 32.dp, compact = false) }
          }
        }
      }
    }
  }
}

@Composable
private fun SquareLayout(
  scope: WidgetScope,
  title: String,
  todayView: Boolean,
  open: List<TodoEntry>,
  done: List<TodoEntry>,
  doneCount: Int,
  total: Int,
  frac: Float,
  add: Action,
) {
  val colors = scope.colors
  val rows = open + done
  WidgetFrame(scope, null, padding = 12.dp) {
    Column(modifier = GlanceModifier.fillMaxSize()) {
      Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        WidgetWavyRing(
          scope = scope,
          fraction = frac,
          size = 34.dp,
          radiusUnits = 40f,
          ampUnits = 3f,
          waves = 10,
          gap = 0.08f,
          strokeUnits = 11f,
        ) {
          WidgetIcon(scope, "check", 12.dp, colors.accent)
        }
        Spacer(GlanceModifier.width(8.dp))
        Column(modifier = GlanceModifier.defaultWeight()) {
          WidgetText(scope, title, 13f, colors.content, FontWeight.Bold)
          WidgetText(scope, "$doneCount / $total", 10.5f, colors.contentVariant)
        }
        AddCircle(scope, 28.dp, add)
      }
      Spacer(GlanceModifier.height(6.dp))
      if (rows.isEmpty()) {
        WidgetEmptyState(scope, "checked", scope.snapshot.string(if (todayView) "todoEmptyToday" else "todoEmpty"))
      } else {
        Column(modifier = GlanceModifier.fillMaxWidth()) {
          rows.take(3).forEach { TodoRow(scope, it, todayView, rowHeight = 28.dp, compact = true) }
        }
      }
    }
  }
}

@Composable
private fun LargeLayout(
  scope: WidgetScope,
  title: String,
  todayView: Boolean,
  open: List<TodoEntry>,
  done: List<TodoEntry>,
  doneCount: Int,
  total: Int,
  frac: Float,
  remainingText: String,
  add: Action,
  openTab: Action,
) {
  val colors = scope.colors
  val day = TodayDay.of(scope)
  val overdue = open.filter { it.due != null && it.due.isBefore(scope.todoToday) }
  val active = open.filter { it.due == null || !it.due.isBefore(scope.todoToday) }
  WidgetFrame(scope, null, padding = 14.dp) {
    Column(modifier = GlanceModifier.fillMaxSize()) {
      Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        WidgetWavyRing(
          scope = scope,
          fraction = frac,
          size = 46.dp,
          radiusUnits = 40f,
          ampUnits = 2.8f,
          waves = 10,
          gap = 0.07f,
          strokeUnits = 9f,
        ) {
          WidgetText(scope, "$doneCount/$total", 11.5f, colors.content, FontWeight.Bold)
        }
        Spacer(GlanceModifier.width(10.dp))
        Column(modifier = GlanceModifier.defaultWeight()) {
          WidgetText(scope, title, 18.5f, colors.content, FontWeight.Bold)
          val sub = listOfNotNull("${day.monthDay} ${day.weekdayShort}", remainingText).joinToString(" · ")
          WidgetText(scope, sub, 11.5f, colors.contentVariant)
        }
        Box(
          modifier =
            GlanceModifier.size(34.dp)
              .roundedBackground(colors.neutralTile, 17.dp)
              .clickable(openTab)
              .semantics { contentDescription = scope.snapshot.string("todosOpenAll") },
          contentAlignment = Alignment.Center,
        ) {
          WidgetIcon(scope, "more", 14.dp, colors.onNeutralTile)
        }
      }
      Spacer(GlanceModifier.height(10.dp))
      if (open.isEmpty() && done.isEmpty()) {
        Box(modifier = GlanceModifier.fillMaxWidth().defaultWeight()) {
          WidgetEmptyState(scope, "checked", scope.snapshot.string(if (todayView) "todoEmptyToday" else "todoEmpty"))
        }
      } else {
        // 严格控制顶层子项数量 ≤ 8，确保不超过 Glance 单容器 10 项上限。
        var budget = 5
        Column(modifier = GlanceModifier.fillMaxWidth().defaultWeight()) {
          if (overdue.isNotEmpty() && budget > 0) {
            val take = overdue.take(minOf(2, budget))
            budget -= take.size
            GroupLabel(scope, scope.snapshot.string("todoOverdue"), colors.danger)
            Column(modifier = GlanceModifier.fillMaxWidth()) {
              take.forEach { TodoRow(scope, it, todayView, rowHeight = 32.dp, compact = false) }
            }
          }
          if (active.isNotEmpty() && budget > 0) {
            val take = active.take(minOf(3, budget))
            budget -= take.size
            GroupLabel(scope, if (todayView) scope.snapshot.string("todoToday") else title, colors.accent)
            Column(modifier = GlanceModifier.fillMaxWidth()) {
              take.forEach { TodoRow(scope, it, todayView, rowHeight = 32.dp, compact = false) }
            }
          }
          if (done.isNotEmpty() && budget > 0) {
            val take = done.take(minOf(2, budget))
            GroupLabel(scope, scope.snapshot.string("todosCompletedGroup"), colors.contentVariant)
            Column(modifier = GlanceModifier.fillMaxWidth()) {
              take.forEach { TodoRow(scope, it, todayView, rowHeight = 30.dp, compact = false) }
            }
          }
        }
      }
      Spacer(GlanceModifier.height(8.dp))
      Row(
        modifier =
          GlanceModifier.fillMaxWidth()
            .height(38.dp)
            .roundedBackground(colors.primaryTile, 19.dp)
            .clickable(add),
        verticalAlignment = Alignment.CenterVertically,
        horizontalAlignment = Alignment.CenterHorizontally,
      ) {
        WidgetIcon(scope, "plus", 13.dp, colors.onPrimaryTile)
        Spacer(GlanceModifier.width(6.dp))
        WidgetText(scope, scope.snapshot.string("todoAdd"), 13f, colors.onPrimaryTile, FontWeight.Medium)
      }
    }
  }
}

@Composable
private fun GroupLabel(scope: WidgetScope, text: String, color: androidx.glance.unit.ColorProvider) {
  WidgetText(
    scope,
    text,
    11f,
    color,
    FontWeight.Bold,
    modifier = GlanceModifier.padding(top = 2.dp, bottom = 2.dp),
  )
}

@Composable
private fun AddCircle(scope: WidgetScope, size: Dp, add: Action, iconSize: Dp = 13.dp) {
  Box(
    modifier =
      GlanceModifier.size(size)
        .roundedBackground(scope.colors.accent, size / 2)
        .clickable(add)
        .semantics { contentDescription = scope.snapshot.string("todoAdd") },
    contentAlignment = Alignment.Center,
  ) {
    WidgetIcon(scope, "plus", iconSize, scope.colors.onAccent)
  }
}

@Composable
private fun TodoRow(
  scope: WidgetScope,
  entry: TodoEntry,
  todayView: Boolean,
  rowHeight: Dp,
  compact: Boolean,
) {
  val colors = scope.colors
  val showDue = scope.content.optBoolean("due", true) && !compact
  val check =
    if (entry.done) WidgetActions.reopenTodo(entry.id)
    else WidgetActions.completeTodo(entry.id, entry.due?.toString())
  Row(
    modifier = GlanceModifier.fillMaxWidth().height(rowHeight),
    verticalAlignment = Alignment.CenterVertically,
  ) {
    Box(
      modifier =
        GlanceModifier.size(24.dp)
          .clickable(check)
          .semantics {
            contentDescription =
              scope.snapshot.string(if (entry.done) "todoUncheck" else "todoCheck")
          },
      contentAlignment = Alignment.Center,
    ) {
      if (entry.done) {
        Box(
          modifier = GlanceModifier.size(18.dp).roundedBackground(colors.accent, 9.dp),
          contentAlignment = Alignment.Center,
        ) {
          WidgetIcon(scope, "check", 10.dp, colors.onAccent)
        }
      } else {
        WidgetIcon(scope, "unchecked", 17.dp, colors.contentVariant)
      }
    }
    Spacer(GlanceModifier.width(6.dp))
    WidgetText(
      scope = scope,
      text = entry.title,
      sizeSp = if (compact) 12f else 13f,
      color = if (entry.done) colors.contentVariant else colors.content,
      weight = if (entry.done) FontWeight.Normal else FontWeight.Medium,
      strikeThrough = entry.done,
      modifier =
        GlanceModifier.defaultWeight()
          .clickable(WidgetLaunch.action(scope.context, "todo", mapOf("id" to entry.id))),
    )
    if (entry.repeat && !entry.done && !compact) {
      Spacer(GlanceModifier.width(4.dp))
      WidgetIcon(scope, "repeat", 10.dp, colors.contentVariant)
    }
    if (showDue) {
      entry.dueText(scope, todayView)?.let { (text, overdue) ->
        Spacer(GlanceModifier.width(6.dp))
        WidgetText(
          scope,
          text,
          11f,
          if (overdue) colors.danger else colors.contentVariant,
          if (overdue) FontWeight.Medium else FontWeight.Normal,
        )
      }
    }
  }
}
