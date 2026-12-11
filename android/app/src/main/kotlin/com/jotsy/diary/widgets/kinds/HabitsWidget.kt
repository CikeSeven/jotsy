package com.jotsy.diary.widgets.kinds

import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.glance.GlanceModifier
import androidx.glance.action.Action
import androidx.glance.action.clickable
import androidx.glance.appwidget.appWidgetBackground
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.semantics.contentDescription
import androidx.glance.semantics.semantics
import androidx.glance.text.FontWeight
import com.jotsy.diary.widgets.DisplayText
import com.jotsy.diary.widgets.JotsyGlanceWidget
import com.jotsy.diary.widgets.WidgetActions
import com.jotsy.diary.widgets.WidgetEmptyState
import com.jotsy.diary.widgets.WidgetFrame
import com.jotsy.diary.widgets.WidgetIcon
import com.jotsy.diary.widgets.WidgetLaunch
import com.jotsy.diary.widgets.WidgetScope
import com.jotsy.diary.widgets.WidgetShape
import com.jotsy.diary.widgets.WidgetShapeBox
import com.jotsy.diary.widgets.WidgetText
import com.jotsy.diary.widgets.WidgetWavyBar
import com.jotsy.diary.widgets.WidgetWavyRing
import com.jotsy.diary.widgets.roundedBackground
import es.antonborri.home_widget.HomeWidgetGlanceWidgetReceiver

/**
 * 打卡小组件（1×1 / 2×1 / 4×1 / 2×2 / 4×2 / 4×4）：
 * - 1×1：只放一项（圆形底板 + 波浪环 + 图标/进度，达成时变成九瓣饼干对勾；休息日月亮）；
 * - 2×1：全圆角胶囊，左 52dp 圆环（可点记一次）+ 右名称与进度；
 * - 4×1：左侧汇总（今日打卡 N/M）+ 最多 4 枚独立可点圆环；
 * - 2×2：单项大波浪环 + 右下角记一次圆形 `+` 钮（或 today 模式下取首项/前两项）；
 * - 4×2：标题行 + 2×2 便当格（最多 4 项，每格圆环独立可点）；
 * - 4×4：顶部总进度环 + 列表（最多 5 行，行尾本周七天状态点）+ 底部本周完成率波浪条。
 */
class HabitsWidget :
  JotsyGlanceWidget(
    KIND,
    setOf(TINY, ROW, ROW_WIDE, SQUARE, SQUARE_ROOMY, WIDE, WIDE_TALL, LARGE, LARGE_TALL),
  ) {
  override val featureIconKey: String = "habit"

  @Composable
  override fun Content(scope: WidgetScope) {
    val board = HabitBoardSnapshot.read(scope)
    val openHabits = WidgetLaunch.action(scope.context, "habits")
    if (board.items.isEmpty()) {
      EmptyHabits(scope, openHabits)
      return
    }
    val mode = scope.content.optString("mode", "today")
    val wantedId = scope.content.optString("habit").ifEmpty { null }
    val tapLog = scope.content.optString("tap", "log") != "open"
    val explicitSingle = mode == "single" && wantedId != null
    val selectedSingle =
      if (explicitSingle) board.items.firstOrNull { it.id == wantedId } else null
    val fallbackSingle =
      board.dueItems.firstOrNull { !it.settledToday }
        ?: board.dueItems.firstOrNull()
        ?: board.items.first()
    val effectiveBoard = if (selectedSingle != null) board.forSingle(selectedSingle) else board

    val size = scope.size
    when {
      size.width < SQUARE.width && size.height < SQUARE.height -> {
        // 指定了某一项但快照中不存在（已结束或未收录）时，不静默替换成其他可直接记一笔的项目。
        if (explicitSingle && selectedSingle == null) {
          EmptyHabits(scope, openHabits)
        } else {
          TinyHabitLayout(scope, board.todayKey, selectedSingle ?: fallbackSingle, tapLog)
        }
      }
      size.height < SQUARE.height ->
        if (size.width >= ROW_WIDE.width) {
          PillWideHabitsLayout(scope, effectiveBoard, tapLog, openHabits)
        } else if (explicitSingle && selectedSingle == null) {
          EmptyHabits(scope, openHabits)
        } else {
          PillSingleHabitLayout(scope, board.todayKey, selectedSingle ?: fallbackSingle, tapLog)
        }
      size.height >= LARGE.height -> LargeHabitsLayout(scope, effectiveBoard, tapLog, openHabits)
      size.width >= WIDE.width -> WideHabitsLayout(scope, effectiveBoard, tapLog, openHabits)
      else -> {
        if (explicitSingle && selectedSingle == null) {
          EmptyHabits(scope, openHabits)
        } else {
          SquareSingleHabitLayout(scope, board.todayKey, selectedSingle ?: fallbackSingle, tapLog)
        }
      }
    }
  }

  companion object {
    const val KIND = "habits"
    val TINY = DpSize(40.dp, 40.dp)
    val ROW = DpSize(110.dp, 40.dp)
    val ROW_WIDE = DpSize(250.dp, 40.dp)
    val SQUARE = DpSize(110.dp, 110.dp)
    val WIDE = DpSize(250.dp, 110.dp)
    val LARGE = DpSize(250.dp, 250.dp)
    val SQUARE_ROOMY = DpSize(150.dp, 150.dp)
    val WIDE_TALL = DpSize(250.dp, 150.dp)
    val LARGE_TALL = DpSize(250.dp, 320.dp)
  }
}

class HabitsWidgetReceiver : HomeWidgetGlanceWidgetReceiver<HabitsWidget>() {
  override val glanceAppWidget = HabitsWidget()
}

private fun habitRingAction(
  scope: WidgetScope,
  todayKey: String,
  item: HabitItem,
  tapLog: Boolean,
  openWhenReached: Boolean = false,
): Action {
  val detail = WidgetLaunch.action(scope.context, "habit", mapOf("id" to item.id))
  if (!tapLog || !item.canQuickLog || item.isOffToday) return detail
  if (openWhenReached && item.reached) return detail
  val step = item.step ?: return detail
  return WidgetActions.logHabit(item.id, step, todayKey)
}

@Composable
private fun EmptyHabits(scope: WidgetScope, openHabits: Action) {
  val colors = scope.colors
  val snap = scope.snapshot
  val tiny = scope.size.width < 110.dp && scope.size.height < 110.dp
  val row = scope.size.height < 110.dp && !tiny
  WidgetFrame(scope, openHabits, padding = if (tiny) 6.dp else 12.dp) {
    if (row) {
      Row(modifier = GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
        Column(modifier = GlanceModifier.defaultWeight()) {
          WidgetText(scope, snap.string("habitsEmptyTitle"), 13.5f, colors.content, FontWeight.Bold)
          Spacer(GlanceModifier.height(2.dp))
          WidgetText(scope, snap.string("habitsEmptyHint"), 11f, colors.contentVariant)
        }
        Spacer(GlanceModifier.width(8.dp))
        Box(
          modifier = GlanceModifier.size(40.dp).roundedBackground(colors.accent, 20.dp),
          contentAlignment = Alignment.Center,
        ) {
          WidgetIcon(scope, "plus", 14.dp, colors.onAccent)
        }
      }
    } else {
      WidgetEmptyState(
        scope,
        "habit",
        snap.string("habitsEmptyTitle"),
        ctaLabel = if (tiny) null else snap.string("habitsEmptyHint"),
        onCtaClick = openHabits,
      )
    }
  }
}

@Composable
private fun TinyHabitLayout(
  scope: WidgetScope,
  todayKey: String,
  item: HabitItem,
  tapLog: Boolean,
) {
  val colors = scope.colors
  val hc = item.colors(scope)
  val side = (minOf(scope.size.width, scope.size.height) - 2.dp).coerceAtLeast(52.dp)
  // 1×1 达成后不再显示数值，点按改为打开详情避免盲点误加。
  val tap = habitRingAction(scope, todayKey, item, tapLog, openWhenReached = true)
  Box(
    modifier =
      GlanceModifier.fillMaxSize()
        .appWidgetBackground()
        .clickable(tap)
        .semantics { contentDescription = item.title },
    contentAlignment = Alignment.Center,
  ) {
    when {
      item.restToday -> {
        var mod = GlanceModifier.size(side)
        colors.background?.let { mod = mod.roundedBackground(it, side / 2) }
        Box(modifier = mod, contentAlignment = Alignment.Center) {
          Column(horizontalAlignment = Alignment.CenterHorizontally) {
            WidgetIcon(scope, "moon", 15.dp, colors.contentVariant)
            Spacer(GlanceModifier.height(3.dp))
            WidgetText(scope, scope.snapshot.string("habitsRestToday"), 9.5f, colors.contentVariant, FontWeight.Medium)
          }
        }
      }
      item.isOffToday -> {
        var mod = GlanceModifier.size(side)
        colors.background?.let { mod = mod.roundedBackground(it, side / 2) }
        Box(modifier = mod, contentAlignment = Alignment.Center) {
          Column(horizontalAlignment = Alignment.CenterHorizontally) {
            WidgetIcon(scope, item.icon, 15.dp, colors.contentVariant)
            Spacer(GlanceModifier.height(3.dp))
            WidgetText(scope, scope.snapshot.string("habitsOffToday"), 9.5f, colors.contentVariant, FontWeight.Medium)
          }
        }
      }
      item.reached ->
        WidgetShapeBox(scope, WidgetShape.COOKIE9, side, hc.accent) {
          WidgetIcon(scope, "check", 24.dp, hc.onAccent)
        }
      else -> {
        var mod = GlanceModifier.size(side)
        colors.background?.let { mod = mod.roundedBackground(it, side / 2) }
        Box(modifier = mod, contentAlignment = Alignment.Center) {
          WidgetWavyRing(
            scope = scope,
            fraction = item.fraction,
            size = side,
            activeColor = hc.accent,
            trackColor = hc.track,
            radiusUnits = 38f,
            ampUnits = 2.4f,
            strokeUnits = 8f,
          ) {
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
              WidgetIcon(scope, item.icon, 14.dp, hc.accent)
              Spacer(GlanceModifier.height(2.dp))
              DisplayText(
                scope,
                item.valueShort,
                11.5f,
                if (item.over) hc.accent else colors.content,
                side - 20.dp,
              )
            }
          }
        }
      }
    }
  }
}

@Composable
private fun PillSingleHabitLayout(
  scope: WidgetScope,
  todayKey: String,
  item: HabitItem,
  tapLog: Boolean,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  val detail = WidgetLaunch.action(scope.context, "habit", mapOf("id" to item.id))
  val ringTap = habitRingAction(scope, todayKey, item, tapLog)
  WidgetFrame(scope, detail, padding = 10.dp) {
    Row(modifier = GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
      HabitRingGlyph(scope, item, size = 52.dp, iconSize = 15.dp, strokeUnits = 9.5f, onClick = ringTap)
      Spacer(GlanceModifier.width(10.dp))
      Column(modifier = GlanceModifier.defaultWeight()) {
        WidgetText(scope, item.title, 14.5f, colors.content, FontWeight.Bold)
        Spacer(GlanceModifier.height(2.dp))
        val sub =
          when {
            item.restToday -> snap.string("habitsRestToday")
            item.isOffToday -> snap.string("habitsOffToday")
            item.reached -> snap.string("habitsDone")
            else -> item.progressLabel
          }
        val hc = item.colors(scope)
        WidgetText(scope, sub, 11f, if (item.over) hc.accent else colors.contentVariant)
      }
    }
  }
}

@Composable
private fun PillWideHabitsLayout(
  scope: WidgetScope,
  board: HabitBoardSnapshot,
  tapLog: Boolean,
  openHabits: Action,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  val shown = (board.dueItems.ifEmpty { board.items }).take(4)
  WidgetFrame(scope, openHabits, padding = 10.dp) {
    Row(modifier = GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
      Column(modifier = GlanceModifier.width(66.dp).padding(start = 6.dp)) {
        WidgetText(scope, snap.string("habitsTitle"), 11.5f, colors.accent, FontWeight.Medium)
        Spacer(GlanceModifier.height(3.dp))
        if (board.dueCount == 0) {
          WidgetText(scope, snap.string("habitsOffToday"), 11f, colors.contentVariant, FontWeight.Medium)
        } else {
          DisplayText(scope, "${board.doneCount}/${board.dueCount}", 18f, colors.content, 60.dp)
        }
      }
      Spacer(GlanceModifier.defaultWeight())
      shown.forEachIndexed { idx, item ->
        if (idx > 0) Spacer(GlanceModifier.width(8.dp))
        val ringTap = habitRingAction(scope, board.todayKey, item, tapLog)
        HabitRingGlyph(scope, item, size = 48.dp, iconSize = 14.dp, strokeUnits = 9f, onClick = ringTap)
      }
    }
  }
}

@Composable
private fun SquareSingleHabitLayout(
  scope: WidgetScope,
  todayKey: String,
  item: HabitItem,
  tapLog: Boolean,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  val hc = item.colors(scope)
  val detail = WidgetLaunch.action(scope.context, "habit", mapOf("id" to item.id))
  val logTap = habitRingAction(scope, todayKey, item, tapLog)
  val roomy = minOf(scope.size.width, scope.size.height) >= 150.dp
  val ringSize = if (roomy) 100.dp else 84.dp
  WidgetFrame(scope, detail, padding = 12.dp) {
    Box(modifier = GlanceModifier.fillMaxSize()) {
      Column(modifier = GlanceModifier.fillMaxSize()) {
        Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
          WidgetText(
            scope,
            item.title,
            12.5f,
            hc.accent,
            FontWeight.Medium,
            modifier = GlanceModifier.defaultWeight(),
          )
          if (item.canQuickLog && item.stepLabel != null && !item.isOffToday) {
            Spacer(GlanceModifier.width(4.dp))
            WidgetText(scope, snap.format("habitsStep", item.stepLabel), 10.5f, colors.contentVariant)
          }
        }
        Spacer(GlanceModifier.defaultWeight())
        Box(
          modifier = GlanceModifier.fillMaxWidth(),
          contentAlignment = Alignment.CenterStart,
        ) {
          when {
            item.restToday ->
              Box(
                modifier = GlanceModifier.size(ringSize).roundedBackground(colors.neutralTile, ringSize / 2),
                contentAlignment = Alignment.Center,
              ) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                  WidgetIcon(scope, "moon", 20.dp, colors.contentVariant)
                  Spacer(GlanceModifier.height(4.dp))
                  WidgetText(scope, snap.string("habitsRestToday"), 11f, colors.contentVariant, FontWeight.Medium)
                }
              }
            item.isOffToday ->
              Box(
                modifier = GlanceModifier.size(ringSize).roundedBackground(colors.neutralTile, ringSize / 2),
                contentAlignment = Alignment.Center,
              ) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                  WidgetIcon(scope, item.icon, 20.dp, colors.contentVariant)
                  Spacer(GlanceModifier.height(4.dp))
                  WidgetText(scope, snap.string("habitsOffToday"), 11f, colors.contentVariant, FontWeight.Medium)
                }
              }
            item.reached ->
              WidgetShapeBox(scope, WidgetShape.COOKIE9, ringSize, hc.accent) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                  WidgetIcon(scope, "check", 24.dp, hc.onAccent)
                  Spacer(GlanceModifier.height(2.dp))
                  WidgetText(scope, item.valueShort, 11f, hc.onAccent, FontWeight.Medium)
                }
              }
            else ->
              WidgetWavyRing(
                scope = scope,
                fraction = item.fraction,
                size = ringSize,
                activeColor = hc.accent,
                trackColor = hc.track,
                radiusUnits = 42f,
                strokeUnits = 7f,
              ) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                  DisplayText(
                    scope,
                    item.valueOnly,
                    if (roomy) 24f else 20f,
                    if (item.over) hc.accent else colors.content,
                    ringSize - 24.dp,
                  )
                  Spacer(GlanceModifier.height(2.dp))
                  WidgetText(scope, item.goalShort, 10.5f, colors.contentVariant)
                }
              }
          }
        }
      }
      if (item.canQuickLog && !item.isOffToday) {
        Box(
          modifier = GlanceModifier.fillMaxSize(),
          contentAlignment = Alignment.BottomEnd,
        ) {
          val cutoutBg = colors.background
          var outerMod = GlanceModifier.size(48.dp)
          if (cutoutBg != null) outerMod = outerMod.roundedBackground(cutoutBg, 24.dp)
          Box(modifier = outerMod, contentAlignment = Alignment.Center) {
            Box(
              modifier =
                GlanceModifier.size(42.dp)
                  .roundedBackground(hc.accent, 21.dp)
                  .clickable(logTap)
                  .semantics { contentDescription = snap.string("habitsLogAction") },
              contentAlignment = Alignment.Center,
            ) {
              WidgetIcon(scope, "plus", 15.dp, hc.onAccent)
            }
          }
        }
      }
    }
  }
}

@Composable
private fun WideHabitsLayout(
  scope: WidgetScope,
  board: HabitBoardSnapshot,
  tapLog: Boolean,
  openHabits: Action,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  val shown = (board.dueItems.ifEmpty { board.items }).take(4)
  WidgetFrame(scope, openHabits, padding = 12.dp) {
    Column(modifier = GlanceModifier.fillMaxSize()) {
      Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        WidgetText(
          scope,
          snap.string("habitsTitle"),
          14.5f,
          colors.content,
          FontWeight.Bold,
          modifier = GlanceModifier.defaultWeight(),
        )
        WidgetText(
          scope,
          if (board.dueCount == 0) snap.string("habitsNoDueToday")
          else snap.format("habitsDoneSummary", board.doneCount, board.dueCount),
          11.5f,
          colors.contentVariant,
        )
      }
      Spacer(GlanceModifier.height(8.dp))
      val topRow = shown.take(2)
      val bottomRow = shown.drop(2).take(2)
      HabitBentoRow(scope, board.todayKey, topRow, tapLog, GlanceModifier.fillMaxWidth().defaultWeight())
      if (bottomRow.isNotEmpty()) {
        Spacer(GlanceModifier.height(8.dp))
        HabitBentoRow(scope, board.todayKey, bottomRow, tapLog, GlanceModifier.fillMaxWidth().defaultWeight())
      }
    }
  }
}

@Composable
private fun HabitBentoRow(
  scope: WidgetScope,
  todayKey: String,
  items: List<HabitItem>,
  tapLog: Boolean,
  modifier: GlanceModifier,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  Row(modifier = modifier) {
    items.forEachIndexed { idx, item ->
      if (idx > 0) Spacer(GlanceModifier.width(8.dp))
      val detail = WidgetLaunch.action(scope.context, "habit", mapOf("id" to item.id))
      val ringTap = habitRingAction(scope, todayKey, item, tapLog)
      Row(
        modifier =
          GlanceModifier.defaultWeight()
            .roundedBackground(colors.neutralTile, scope.metrics.innerRadius)
            .clickable(detail)
            .padding(horizontal = 10.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
      ) {
        HabitRingGlyph(scope, item, size = 34.dp, iconSize = 11.dp, strokeUnits = 11f, onClick = ringTap)
        Spacer(GlanceModifier.width(8.dp))
        Column(modifier = GlanceModifier.defaultWeight()) {
          WidgetText(scope, item.title, 13f, colors.onNeutralTile, FontWeight.Medium)
          Spacer(GlanceModifier.height(2.dp))
          val sub =
            when {
              item.restToday -> snap.string("habitsRestToday")
              item.isOffToday -> snap.string("habitsOffToday")
              item.reached -> snap.string("habitsDone")
              else -> item.progressLabel
            }
          val hc = item.colors(scope)
          WidgetText(scope, sub, 10.5f, if (item.over) hc.accent else colors.contentVariant)
        }
      }
    }
    if (items.size == 1) {
      Spacer(GlanceModifier.width(8.dp))
      Spacer(GlanceModifier.defaultWeight())
    }
  }
}

/**
 * 4×4 打卡列表按实际容器高度与文字缩放决定行数：
 * 先为上下内边距（28dp）、标题区（含 10dp 间距）和底部本周完成率摘要 + 波浪条留足空间，
 * 再按剩余高度切出 40dp/行的条数，避免在 250dp 起步高度的 4×4 容器中挤掉底部摘要。
 */
internal fun largeHabitMaxRows(heightDp: Float, textScale: Float): Int {
  val scale = textScale.coerceAtLeast(1f)
  val headerDp = 54f * scale + 10f
  val footerDp = 22f * scale + 6f + 10f + 8f
  val reservedDp = 28f + headerDp + footerDp
  return ((heightDp - reservedDp).coerceAtLeast(40f) / 40f).toInt().coerceIn(1, 5)
}

@Composable
private fun LargeHabitsLayout(
  scope: WidgetScope,
  board: HabitBoardSnapshot,
  tapLog: Boolean,
  openHabits: Action,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  val maxRows = largeHabitMaxRows(scope.size.height.value, scope.style.textScale)
  val shown = (board.dueItems.ifEmpty { board.items }).take(maxRows)
  val frac = if (board.dueCount == 0) 0f else (board.doneCount.toFloat() / board.dueCount).coerceIn(0f, 1f)
  val remaining = (board.dueCount - board.doneCount).coerceAtLeast(0)
  val subtitle =
    when {
      board.dueCount == 0 -> snap.string("habitsNoDueToday")
      remaining == 0 -> "${scope.eyebrow()} · ${snap.string("habitsAllDone")}"
      else -> "${scope.eyebrow()} · ${snap.plural("habitsLeft", remaining.toLong())}"
    }
  val innerW = (scope.size.width.value - 28f).coerceAtLeast(180f)
  WidgetFrame(scope, openHabits, padding = 14.dp) {
    Column(modifier = GlanceModifier.fillMaxSize()) {
      Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        WidgetWavyRing(scope, frac, 46.dp, radiusUnits = 40f, strokeUnits = 9f) {
          DisplayText(scope, "${board.doneCount}/${board.dueCount}", 13f, colors.content, 34.dp)
        }
        Spacer(GlanceModifier.width(12.dp))
        Column(modifier = GlanceModifier.defaultWeight()) {
          WidgetText(scope, snap.string("habitsTitle"), 18.5f, colors.content, FontWeight.Bold)
          Spacer(GlanceModifier.height(2.dp))
          WidgetText(scope, subtitle, 11.5f, colors.contentVariant)
        }
        Spacer(GlanceModifier.width(8.dp))
        Box(
          modifier =
            GlanceModifier.size(36.dp)
              .roundedBackground(colors.neutralTile, 18.dp)
              .clickable(openHabits),
          contentAlignment = Alignment.Center,
        ) {
          WidgetIcon(scope, "plus", 13.dp, colors.onNeutralTile)
        }
      }
      Spacer(GlanceModifier.height(10.dp))
      Column(modifier = GlanceModifier.fillMaxWidth()) {
        shown.forEach { item ->
          HabitLargeRow(scope, board.todayKey, item, tapLog)
        }
      }
      Spacer(GlanceModifier.defaultWeight())
      Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        WidgetText(
          scope,
          snap.string("habitsWeekRate"),
          11.5f,
          colors.contentVariant,
          FontWeight.Medium,
          modifier = GlanceModifier.defaultWeight(),
        )
        DisplayText(scope, "${board.weekPercent}%", 13f, colors.content, 48.dp)
      }
      Spacer(GlanceModifier.height(6.dp))
      WidgetWavyBar(
        scope = scope,
        fraction = board.weekPercent / 100f,
        widthDp = innerW,
        heightDp = 10f,
      )
    }
  }
}

@Composable
private fun HabitLargeRow(
  scope: WidgetScope,
  todayKey: String,
  item: HabitItem,
  tapLog: Boolean,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  val hc = item.colors(scope)
  val detail = WidgetLaunch.action(scope.context, "habit", mapOf("id" to item.id))
  val ringTap = habitRingAction(scope, todayKey, item, tapLog)
  val secondary =
    when {
      item.restToday -> snap.string("habitsRestToday")
      item.isOffToday -> snap.string("habitsOffToday")
      item.reached && item.streak > 1 && item.streakUnit == "day" ->
        "${snap.string("habitsDone")} · ${snap.plural("streakHeading", item.streak.toLong())}"
      item.reached -> snap.string("habitsDone")
      item.weekDoneCount > 0 ->
        "${item.progressLabel} · ${snap.plural("habitsWeekTimes", item.weekDoneCount.toLong())}"
      else -> item.progressLabel
    }
  Row(
    modifier = GlanceModifier.fillMaxWidth().height(40.dp).clickable(detail),
    verticalAlignment = Alignment.CenterVertically,
  ) {
    HabitRingGlyph(scope, item, size = 34.dp, iconSize = 11.dp, strokeUnits = 11f, onClick = ringTap)
    Spacer(GlanceModifier.width(10.dp))
    Column(modifier = GlanceModifier.defaultWeight()) {
      WidgetText(
        scope,
        item.title,
        13.5f,
        if (item.reached) colors.contentVariant else colors.content,
        FontWeight.Medium,
      )
      WidgetText(scope, secondary, 11f, if (item.over) hc.accent else colors.contentVariant)
    }
    Spacer(GlanceModifier.width(8.dp))
    WeekDotsRow(scope, item.weekDots, hc)
  }
}

@Composable
private fun WeekDotsRow(scope: WidgetScope, dots: String, hc: HabitVisualColors) {
  val colors = scope.colors
  Row(verticalAlignment = Alignment.CenterVertically) {
    for (i in 0 until 7) {
      if (i > 0) Spacer(GlanceModifier.width(3.dp))
      val ch = dots.getOrElse(i) { 'f' }
      val dotColor =
        when (ch) {
          'o' -> hc.accent
          't' -> hc.accent
          'x', 'r' -> hc.track
          else -> colors.track
        }
      val size = if (ch == 't') 7.dp else 6.5.dp
      Box(
        modifier = GlanceModifier.size(size).roundedBackground(dotColor, size / 2),
        contentAlignment = Alignment.Center,
      ) {
        if (ch == 't' && colors.background != null) {
          Box(
            modifier = GlanceModifier.size(4.dp).roundedBackground(colors.background, 2.dp),
            content = {},
          )
        }
      }
    }
  }
}

@Composable
private fun HabitRingGlyph(
  scope: WidgetScope,
  item: HabitItem,
  size: Dp,
  iconSize: Dp,
  strokeUnits: Float,
  onClick: Action,
) {
  val hc = item.colors(scope)
  val colors = scope.colors
  val clickMod =
    GlanceModifier.clickable(onClick).semantics {
      contentDescription = "${item.title} ${scope.snapshot.string("habitsLogAction")}"
    }
  when {
    item.restToday ->
      Box(
        modifier = clickMod.size(size).roundedBackground(colors.neutralTile, size / 2),
        contentAlignment = Alignment.Center,
      ) {
        WidgetIcon(scope, "moon", iconSize, colors.contentVariant)
      }
    item.reached ->
      WidgetShapeBox(scope, WidgetShape.COOKIE9, size, hc.accent, modifier = clickMod) {
        WidgetIcon(scope, "check", iconSize + 1.dp, hc.onAccent)
      }
    else ->
      WidgetWavyRing(
        scope = scope,
        fraction = item.fraction,
        size = size,
        activeColor = hc.accent,
        trackColor = hc.track,
        radiusUnits = 38f,
        strokeUnits = strokeUnits,
        modifier = clickMod,
      ) {
        WidgetIcon(scope, item.icon, iconSize, hc.accent)
      }
  }
}
