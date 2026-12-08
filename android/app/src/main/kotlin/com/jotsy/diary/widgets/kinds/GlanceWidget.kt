package com.jotsy.diary.widgets.kinds

import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.glance.GlanceModifier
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
import androidx.glance.layout.width
import androidx.glance.text.FontWeight
import com.jotsy.diary.widgets.DisplayText
import com.jotsy.diary.widgets.JotsyGlanceWidget
import com.jotsy.diary.widgets.WidgetDates
import com.jotsy.diary.widgets.WidgetFrame
import com.jotsy.diary.widgets.WidgetIcon
import com.jotsy.diary.widgets.WidgetLaunch
import com.jotsy.diary.widgets.WidgetPhoto
import com.jotsy.diary.widgets.WidgetPhotos
import com.jotsy.diary.widgets.WidgetScope
import com.jotsy.diary.widgets.WidgetShape
import com.jotsy.diary.widgets.WidgetShapeBox
import com.jotsy.diary.widgets.WidgetText
import com.jotsy.diary.widgets.WidgetWavyRing
import com.jotsy.diary.widgets.roundedBackground
import es.antonborri.home_widget.HomeWidgetGlanceWidgetReceiver

/**
 * 今日速览（新增，见 `Glance.dc.html`）：
 * - 4×2 四格便当：左侧日期主容器块 + 右上（连续记录第三容器块 + 待办波浪环中性块）+ 右下五张心情按钮组；
 * - 4×4 六格便当：在四格之下再加最近纪念日次容器块 + 那年今日照片格（开启应用锁时显示小锁定格）。
 * 每一格点按直达对应模块，心情脸点一下直接记下。
 */
class GlanceWidget : JotsyGlanceWidget(KIND, setOf(WIDE, WIDE_TALL, LARGE, LARGE_TALL)) {
  override val featureIconKey: String = "grid"

  @Composable
  override fun Content(scope: WidgetScope) {
    val day = TodayDay.of(scope)
    val stats = WritingStats.read(scope)
    val (openTodos, doneTodos) = TodoEntry.read(scope)
    val todayTodosOpen = openTodos.filter { it.due != null && !it.due.isAfter(scope.todoToday) }
    val todoDone = doneTodos.size
    val todoTotal = todayTodosOpen.size + todoDone
    val showStreak = scope.content.optBoolean("streak", true) && stats != null
    val showTodos = scope.content.optBoolean("todos", true)
    val showMood = scope.content.optBoolean("mood", true)
    val large = scope.size.height >= LARGE.height

    if (large) {
      LargeBento(scope, day, stats, todayTodosOpen.size, todoDone, todoTotal, showStreak, showTodos, showMood)
    } else {
      WideBento(scope, day, stats, todayTodosOpen.size, todoDone, todoTotal, showStreak, showTodos, showMood)
    }
  }

  companion object {
    const val KIND = "glance"
    val WIDE = DpSize(250.dp, 110.dp)
    val WIDE_TALL = DpSize(250.dp, 150.dp)
    val LARGE = DpSize(250.dp, 250.dp)
    val LARGE_TALL = DpSize(250.dp, 320.dp)
  }
}

class GlanceWidgetReceiver : HomeWidgetGlanceWidgetReceiver<GlanceWidget>() {
  override val glanceAppWidget = GlanceWidget()
}

@Composable
private fun WideBento(
  scope: WidgetScope,
  day: TodayDay,
  stats: WritingStats?,
  todoOpen: Int,
  todoDone: Int,
  todoTotal: Int,
  showStreak: Boolean,
  showTodos: Boolean,
  showMood: Boolean,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  val openDate =
    if (scope.content.optBoolean("calendar", true)) {
      WidgetLaunch.action(scope.context, "calendar", mapOf("day" to WidgetDates.key(scope.today)))
    } else {
      WidgetLaunch.action(scope.context, "home")
    }
  val r = scope.metrics.innerRadius

  WidgetFrame(scope, null, padding = 10.dp) {
    Row(modifier = GlanceModifier.fillMaxSize()) {
      Column(
        modifier =
          GlanceModifier.width(114.dp)
            .fillMaxHeight()
            .roundedBackground(colors.primaryTile, r)
            .clickable(openDate)
            .padding(11.dp),
      ) {
        WidgetText(scope, "${day.month} · ${day.weekdayShort}", 10.5f, colors.onPrimaryTile, FontWeight.Medium)
        Spacer(GlanceModifier.defaultWeight())
        DisplayText(scope, day.dayOfMonth, 44f, colors.onPrimaryTile, 92.dp)
        Spacer(GlanceModifier.defaultWeight())
        WidgetText(scope, day.lunarTitle ?: day.weekLabel, 10.5f, colors.onPrimaryTile)
      }
      Spacer(GlanceModifier.width(8.dp))
      Column(modifier = GlanceModifier.defaultWeight().fillMaxHeight()) {
        if (showStreak || showTodos) {
          Row(modifier = GlanceModifier.fillMaxWidth().defaultWeight()) {
            if (showStreak && stats != null) {
              StreakMiniTile(scope, stats, GlanceModifier.defaultWeight().fillMaxHeight())
            }
            if (showStreak && stats != null && showTodos) {
              Spacer(GlanceModifier.width(8.dp))
            }
            if (showTodos) {
              TodoMiniTile(
                scope = scope,
                open = todoOpen,
                done = todoDone,
                total = todoTotal,
                compact = true,
                modifier = GlanceModifier.defaultWeight().fillMaxHeight(),
              )
            }
          }
        }
        if ((showStreak || showTodos) && showMood) {
          Spacer(GlanceModifier.height(8.dp))
        }
        if (showMood) {
          Box(
            modifier =
              GlanceModifier.fillMaxWidth()
                .height(58.dp)
                .roundedBackground(colors.neutralTile, r)
                .padding(horizontal = 8.dp),
            contentAlignment = Alignment.Center,
          ) {
            MoodFaces(
              scope = scope,
              day = day.key,
              current = day.mood,
              size = 27.dp,
              selectedSize = 31.dp,
              unselectedBg = colors.background ?: colors.track,
            )
          }
        }
      }
    }
  }
}

@Composable
private fun LargeBento(
  scope: WidgetScope,
  day: TodayDay,
  stats: WritingStats?,
  todoOpen: Int,
  todoDone: Int,
  todoTotal: Int,
  showStreak: Boolean,
  showTodos: Boolean,
  showMood: Boolean,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  val r = scope.metrics.innerRadius
  val openDate =
    if (scope.content.optBoolean("calendar", true)) {
      WidgetLaunch.action(scope.context, "calendar", mapOf("day" to WidgetDates.key(scope.today)))
    } else {
      WidgetLaunch.action(scope.context, "home")
    }
  val showAnniversary = scope.content.optBoolean("anniversary", true)
  val showOnThisDay = scope.content.optBoolean("onThisDay", true)

  WidgetFrame(scope, null, padding = 10.dp) {
    Column(modifier = GlanceModifier.fillMaxSize()) {
      // 上半：左侧日期主块 + 右侧堆叠的连续记录与待办块
      Row(modifier = GlanceModifier.fillMaxWidth().height(128.dp)) {
        Column(
          modifier =
            GlanceModifier.width(142.dp)
              .fillMaxHeight()
              .roundedBackground(colors.primaryTile, r)
              .clickable(openDate)
              .padding(13.dp),
        ) {
          WidgetText(scope, "${day.month} · ${day.weekdayShort}", 11.5f, colors.onPrimaryTile, FontWeight.Medium)
          Spacer(GlanceModifier.defaultWeight())
          DisplayText(scope, day.dayOfMonth, 52f, colors.onPrimaryTile, 114.dp)
          Spacer(GlanceModifier.defaultWeight())
          val sub = listOfNotNull(day.lunarTitle, day.weekLabel.ifEmpty { null }).joinToString(" · ")
          WidgetText(scope, sub, 11f, colors.onPrimaryTile)
        }
        Spacer(GlanceModifier.width(8.dp))
        Column(modifier = GlanceModifier.defaultWeight().fillMaxHeight()) {
          if (showStreak && stats != null) {
            Row(
              modifier =
                GlanceModifier.fillMaxWidth()
                  .defaultWeight()
                  .roundedBackground(colors.tertiaryTile, r)
                  .clickable(WidgetLaunch.action(scope.context, "explore"))
                  .padding(horizontal = 11.dp),
              verticalAlignment = Alignment.CenterVertically,
            ) {
              WidgetShapeBox(scope, WidgetShape.BURST, 38.dp, colors.onTertiaryTile) {
                WidgetIcon(scope, "streak", 14.dp, colors.tertiaryTile)
              }
              Spacer(GlanceModifier.width(9.dp))
              Column(modifier = GlanceModifier.defaultWeight()) {
                val unit =
                  snap.plural("glanceStreakUnit", stats.streak.toLong()).replace(stats.streak.toString(), "").trim()
                DisplayText(scope, stats.streak.toString(), 24f, colors.onTertiaryTile, 64.dp)
                WidgetText(scope, unit.ifEmpty { snap.string("glanceStreakLabel") }, 10.5f, colors.onTertiaryTile)
              }
            }
          }
          if (showStreak && stats != null && showTodos) {
            Spacer(GlanceModifier.height(8.dp))
          }
          if (showTodos) {
            TodoMiniTile(
              scope = scope,
              open = todoOpen,
              done = todoDone,
              total = todoTotal,
              compact = false,
              modifier = GlanceModifier.fillMaxWidth().defaultWeight(),
            )
          }
        }
      }

      if (showMood) {
        Spacer(GlanceModifier.height(8.dp))
        Row(
          modifier =
            GlanceModifier.fillMaxWidth()
              .height(54.dp)
              .roundedBackground(colors.neutralTile, r)
              .padding(horizontal = 12.dp),
          verticalAlignment = Alignment.CenterVertically,
        ) {
          WidgetText(scope, snap.string("glanceMoodLabel"), 11.5f, colors.contentVariant, FontWeight.Medium)
          Spacer(GlanceModifier.width(10.dp))
          Box(modifier = GlanceModifier.defaultWeight()) {
            MoodFaces(
              scope = scope,
              day = day.key,
              current = day.mood,
              size = 26.dp,
              selectedSize = 30.dp,
              unselectedBg = colors.background ?: colors.track,
            )
          }
        }
      }

      if (showAnniversary || showOnThisDay) {
        Spacer(GlanceModifier.height(8.dp))
        Row(modifier = GlanceModifier.fillMaxWidth().defaultWeight()) {
          if (showAnniversary) {
            AnniversaryBentoTile(scope, GlanceModifier.defaultWeight().fillMaxHeight())
          }
          if (showAnniversary && showOnThisDay) {
            Spacer(GlanceModifier.width(8.dp))
          }
          if (showOnThisDay) {
            OnThisDayBentoTile(scope, GlanceModifier.defaultWeight().fillMaxHeight())
          }
        }
      }
    }
  }
}

@Composable
private fun StreakMiniTile(scope: WidgetScope, stats: WritingStats, modifier: GlanceModifier) {
  val colors = scope.colors
  val snap = scope.snapshot
  Row(
    modifier =
      modifier
        .roundedBackground(colors.tertiaryTile, scope.metrics.innerRadius)
        .clickable(WidgetLaunch.action(scope.context, "explore"))
        .padding(horizontal = 8.dp),
    verticalAlignment = Alignment.CenterVertically,
  ) {
    WidgetShapeBox(scope, WidgetShape.BURST, 30.dp, colors.onTertiaryTile) {
      WidgetIcon(scope, "streak", 12.dp, colors.tertiaryTile)
    }
    Spacer(GlanceModifier.width(6.dp))
    Column(modifier = GlanceModifier.defaultWeight()) {
      DisplayText(scope, stats.streak.toString(), 20f, colors.onTertiaryTile, 44.dp)
      val unit =
        snap.plural("glanceStreakUnit", stats.streak.toLong()).replace(stats.streak.toString(), "").trim()
      WidgetText(scope, unit.ifEmpty { snap.string("glanceStreakLabel") }, 10f, colors.onTertiaryTile)
    }
  }
}

@Composable
private fun TodoMiniTile(
  scope: WidgetScope,
  open: Int,
  done: Int,
  total: Int,
  compact: Boolean,
  modifier: GlanceModifier,
) {
  val colors = scope.colors
  val snap = scope.snapshot
  val frac = if (total == 0) 0f else done.toFloat() / total
  val subtitle =
    if (compact) {
      snap.string("glanceTodoLabel")
    } else if (open == 0) {
      snap.string("todoAllDone")
    } else {
      snap.plural("todosRemaining", open.toLong())
    }
  Row(
    modifier =
      modifier
        .roundedBackground(colors.neutralTile, scope.metrics.innerRadius)
        .clickable(WidgetLaunch.action(scope.context, "todos"))
        .padding(horizontal = if (compact) 8.dp else 11.dp),
    verticalAlignment = Alignment.CenterVertically,
  ) {
    WidgetWavyRing(
      scope = scope,
      fraction = frac,
      size = if (compact) 30.dp else 38.dp,
      radiusUnits = 40f,
      ampUnits = 2.8f,
      waves = 10,
      gap = 0.08f,
      strokeUnits = 11f,
    ) {
      WidgetIcon(scope, "check", if (compact) 10.dp else 12.dp, colors.accent)
    }
    Spacer(GlanceModifier.width(if (compact) 6.dp else 9.dp))
    Column(modifier = GlanceModifier.defaultWeight()) {
      WidgetText(scope, "$done/$total", if (compact) 18f else 20f, colors.onNeutralTile, FontWeight.Bold)
      WidgetText(scope, subtitle, if (compact) 10f else 10.5f, colors.contentVariant)
    }
  }
}

@Composable
private fun AnniversaryBentoTile(scope: WidgetScope, modifier: GlanceModifier) {
  val colors = scope.colors
  val items = AnniversaryItem.sorted(AnniversaryItem.listOf(scope.snapshot.array("anniversaries")), scope.today)
  val pair = items.firstOrNull()
  val r = scope.metrics.innerRadius
  if (pair == null) {
    Column(
      modifier =
        modifier
          .roundedBackground(colors.secondaryTile, r)
          .clickable(WidgetLaunch.action(scope.context, "anniversary"))
          .padding(12.dp),
      verticalAlignment = Alignment.CenterVertically,
    ) {
      WidgetText(scope, scope.snapshot.string("anniversaryTitle"), 11.5f, colors.onSecondaryTile, FontWeight.Bold)
      Spacer(GlanceModifier.height(4.dp))
      WidgetText(scope, scope.snapshot.string("anniversaryEmpty"), 11f, colors.onSecondaryTile)
    }
    return
  }
  val (item, state) = pair
  val shape = if (item.repeats) WidgetShape.HEART else WidgetShape.FLOWER
  val unit =
    when (state.phase) {
      AnniversaryItem.Phase.TODAY -> scope.snapshot.string("isToday")
      AnniversaryItem.Phase.UPCOMING -> scope.snapshot.plural("daysToGo", state.days).replace(state.days.toString(), "").trim()
      AnniversaryItem.Phase.PAST -> scope.snapshot.plural("daysAgo", state.days).replace(state.days.toString(), "").trim()
    }
  val phrase =
    when (state.phase) {
      AnniversaryItem.Phase.TODAY -> scope.snapshot.string("isToday")
      AnniversaryItem.Phase.UPCOMING -> "${state.days} $unit"
      AnniversaryItem.Phase.PAST -> "${state.days} $unit"
    }
  Row(
    modifier =
      modifier
        .roundedBackground(colors.secondaryTile, r)
        .clickable(WidgetLaunch.action(scope.context, "anniversary", mapOf("id" to item.id)))
        .padding(horizontal = 11.dp, vertical = 10.dp),
    verticalAlignment = Alignment.CenterVertically,
  ) {
    WidgetShapeBox(scope, shape, 50.dp, colors.onSecondaryTile) {
      Box(modifier = GlanceModifier.padding(bottom = if (shape == WidgetShape.HEART) 4.dp else 0.dp)) {
        if (state.phase == AnniversaryItem.Phase.TODAY) {
          WidgetIcon(scope, "anniversary", 18.dp, colors.secondaryTile)
        } else {
          DisplayText(scope, state.days.toString(), 22f, colors.secondaryTile, 40.dp)
        }
      }
    }
    Spacer(GlanceModifier.width(9.dp))
    Column(modifier = GlanceModifier.defaultWeight()) {
      WidgetText(scope, item.title, 13.5f, colors.onSecondaryTile, FontWeight.Bold)
      Spacer(GlanceModifier.height(2.dp))
      WidgetText(scope, phrase, 11f, colors.onSecondaryTile)
    }
  }
}

@Composable
private fun OnThisDayBentoTile(scope: WidgetScope, modifier: GlanceModifier) {
  val colors = scope.colors
  val snap = scope.snapshot
  val r = scope.metrics.innerRadius
  if (snap.redacted) {
    Column(
      modifier =
        modifier
          .roundedBackground(colors.neutralTile, r)
          .clickable(WidgetLaunch.action(scope.context, "home"))
          .padding(10.dp),
      horizontalAlignment = Alignment.CenterHorizontally,
      verticalAlignment = Alignment.CenterVertically,
    ) {
      WidgetShapeBox(scope, WidgetShape.COOKIE9, 36.dp, colors.primaryTile) {
        WidgetIcon(scope, "lock", 13.dp, colors.onPrimaryTile)
      }
      Spacer(GlanceModifier.height(6.dp))
      WidgetText(scope, snap.string("locked"), 12f, colors.onNeutralTile, FontWeight.Bold)
      WidgetText(scope, snap.string("lockedHint"), 10f, colors.contentVariant)
    }
    return
  }
  val entry = DiaryEntry.onThisDay(scope, match = "sameDay")?.firstOrNull()
  if (entry == null) {
    Column(
      modifier =
        modifier
          .roundedBackground(colors.neutralTile, r)
          .clickable(WidgetLaunch.action(scope.context, "write"))
          .padding(12.dp),
      verticalAlignment = Alignment.CenterVertically,
    ) {
      WidgetText(scope, snap.string("onThisDayTitle"), 11.5f, colors.accent, FontWeight.Bold)
      Spacer(GlanceModifier.height(4.dp))
      WidgetText(scope, snap.string("onThisDayEmpty"), 11f, colors.contentVariant, maxLines = 2)
    }
    return
  }
  val open = WidgetLaunch.action(scope.context, "diary", mapOf("id" to entry.id))
  val photo = entry.photo?.let { WidgetPhotos.load(scope.context, it, 150f, 110f, r.value) }
  if (photo != null) {
    Box(modifier = modifier.clickable(open)) {
      WidgetPhoto(photo, r, GlanceModifier.fillMaxSize())
      Box(
        modifier = GlanceModifier.fillMaxSize().padding(8.dp),
        contentAlignment = Alignment.BottomStart,
      ) {
        Box(
          modifier =
            GlanceModifier.height(22.dp)
              .roundedBackground(colors.chipSurface, 11.dp)
              .padding(horizontal = 8.dp),
          contentAlignment = Alignment.Center,
        ) {
          WidgetText(
            scope,
            entry.label ?: snap.string("onThisDayTitle"),
            10f,
            colors.onChipSurface,
            FontWeight.Bold,
          )
        }
      }
    }
  } else {
    Column(
      modifier = modifier.roundedBackground(colors.neutralTile, r).clickable(open).padding(12.dp),
    ) {
      WidgetText(scope, entry.label ?: snap.string("onThisDayTitle"), 11f, colors.accent, FontWeight.Bold)
      Spacer(GlanceModifier.height(4.dp))
      WidgetText(scope, entry.headline(snap), 13f, colors.onNeutralTile, FontWeight.Bold)
      entry.body?.let {
        Spacer(GlanceModifier.height(3.dp))
        WidgetText(scope, it, 11f, colors.contentVariant, maxLines = 2)
      }
    }
  }
}
