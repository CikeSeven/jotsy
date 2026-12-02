package com.jotsy.diary.widgets.kinds

import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.glance.GlanceModifier
import androidx.glance.action.clickable
import androidx.glance.appwidget.appWidgetBackground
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
import androidx.glance.text.FontWeight
import androidx.glance.text.TextAlign
import androidx.glance.unit.ColorProvider
import com.jotsy.diary.widgets.DisplayText
import com.jotsy.diary.widgets.JotsyGlanceWidget
import com.jotsy.diary.widgets.WidgetEmptyState
import com.jotsy.diary.widgets.WidgetFrame
import com.jotsy.diary.widgets.WidgetIcon
import com.jotsy.diary.widgets.WidgetLaunch
import com.jotsy.diary.widgets.WidgetScope
import com.jotsy.diary.widgets.WidgetShape
import com.jotsy.diary.widgets.WidgetShapeBox
import com.jotsy.diary.widgets.WidgetText
import com.jotsy.diary.widgets.roundedBackground
import es.antonborri.home_widget.HomeWidgetGlanceWidgetReceiver

/**
 * 纪念日小组件（Expressive 重设计，见 `Anniversary.dc.html`）：
 * 重复纪念日用心形 + 第三容器，非重复倒数用花朵 + 主容器，已过去的正数日用饼干 + 中性块。
 * 1×1 直接把形状当作整个小组件；2×1 / 4×1 为全圆角胶囊；4×2 左侧主角块配水印形状，右侧排后续几项。
 */
class AnniversaryWidget :
  JotsyGlanceWidget(
    KIND,
    setOf(TINY, ROW, ROW_WIDE, SQUARE, SQUARE_ROOMY, WIDE, WIDE_TALL, LARGE, LARGE_TALL),
  ) {
  override val featureIconKey: String = "anniversary"

  @Composable
  override fun Content(scope: WidgetScope) {
    val items = AnniversaryItem.sorted(AnniversaryItem.listOf(scope.snapshot.array("anniversaries")), scope.today)
    if (items.isEmpty()) {
      WidgetFrame(scope, WidgetLaunch.action(scope.context, "anniversary")) {
        WidgetEmptyState(scope, "anniversary", scope.snapshot.string("anniversaryEmpty"))
      }
      return
    }
    val chosenId = scope.content.optString("id").ifEmpty { null }
    val hero = items.firstOrNull { it.first.id == chosenId } ?: items.first()
    val listMode = scope.content.optString("display", "single") == "list"
    val showDate = scope.content.optBoolean("date", true)
    val size = scope.size
    when {
      size.width < SQUARE.width && size.height < SQUARE.height -> TinyLayout(scope, hero)
      size.height < SQUARE.height -> RowLayout(scope, hero, size.width >= ROW_WIDE.width, showDate)
      size.height >= LARGE.height -> LargeLayout(scope, hero, items, listMode, showDate)
      size.width >= WIDE.width -> WideLayout(scope, hero, items, listMode, showDate)
      else -> SquareLayout(scope, hero, showDate)
    }
  }

  companion object {
    const val KIND = "anniversary"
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

class AnniversaryWidgetReceiver : HomeWidgetGlanceWidgetReceiver<AnniversaryWidget>() {
  override val glanceAppWidget = AnniversaryWidget()
}

private fun shapeStyle(
  scope: WidgetScope,
  item: AnniversaryItem,
  state: AnniversaryItem.State,
): Triple<WidgetShape, ColorProvider, ColorProvider> {
  val c = scope.colors
  return when {
    state.phase == AnniversaryItem.Phase.PAST -> Triple(WidgetShape.COOKIE9, c.primaryTile, c.onPrimaryTile)
    item.repeats -> Triple(WidgetShape.HEART, c.tertiaryTile, c.onTertiaryTile)
    else -> Triple(WidgetShape.FLOWER, c.primaryTile, c.onPrimaryTile)
  }
}

private fun unitText(scope: WidgetScope, state: AnniversaryItem.State): String =
  when (state.phase) {
    AnniversaryItem.Phase.TODAY -> scope.snapshot.string("isToday")
    AnniversaryItem.Phase.UPCOMING -> scope.snapshot.plural("daysToGo", state.days).replace(state.days.toString(), "").trim()
    AnniversaryItem.Phase.PAST -> scope.snapshot.plural("daysAgo", state.days).replace(state.days.toString(), "").trim()
  }

private fun phraseText(scope: WidgetScope, state: AnniversaryItem.State): String =
  when (state.phase) {
    AnniversaryItem.Phase.TODAY -> state.next?.todayLabel ?: scope.snapshot.string("isToday")
    AnniversaryItem.Phase.UPCOMING -> scope.snapshot.plural("daysLeft", state.days)
    AnniversaryItem.Phase.PAST -> scope.snapshot.plural("daysSince", state.days)
  }

private fun detailAction(scope: WidgetScope, item: AnniversaryItem) =
  WidgetLaunch.action(scope.context, "anniversary", mapOf("id" to item.id))

@Composable
private fun TinyLayout(scope: WidgetScope, pair: Pair<AnniversaryItem, AnniversaryItem.State>) {
  val (item, state) = pair
  val (shape, bg, fg) = shapeStyle(scope, item, state)
  val side = (minOf(scope.size.width, scope.size.height) - 2.dp).coerceAtLeast(52.dp)
  Box(
    modifier = GlanceModifier.fillMaxSize().appWidgetBackground().clickable(detailAction(scope, item)),
    contentAlignment = Alignment.Center,
  ) {
    WidgetShapeBox(scope, shape, side, bg) {
      Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        modifier = GlanceModifier.padding(bottom = if (shape == WidgetShape.HEART) 6.dp else 0.dp),
      ) {
        if (state.phase == AnniversaryItem.Phase.TODAY) {
          WidgetIcon(scope, "anniversary", 22.dp, fg)
        } else {
          DisplayText(scope, state.days.toString(), 24f, fg, side - 14.dp)
          WidgetText(scope, unitText(scope, state), 9.5f, fg, FontWeight.Medium)
        }
      }
    }
  }
}

@Composable
private fun RowLayout(
  scope: WidgetScope,
  pair: Pair<AnniversaryItem, AnniversaryItem.State>,
  wide: Boolean,
  showDate: Boolean,
) {
  val (item, state) = pair
  val (shape, bg, fg) = shapeStyle(scope, item, state)
  val colors = scope.colors
  WidgetFrame(scope, detailAction(scope, item), padding = 10.dp) {
    Row(modifier = GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
      WidgetShapeBox(scope, shape, 54.dp, bg) {
        Box(modifier = GlanceModifier.padding(bottom = if (shape == WidgetShape.HEART) 5.dp else 0.dp)) {
          if (state.phase == AnniversaryItem.Phase.TODAY) {
            WidgetIcon(scope, "anniversary", 18.dp, fg)
          } else {
            DisplayText(scope, state.days.toString(), 22f, fg, 44.dp)
          }
        }
      }
      Spacer(GlanceModifier.width(if (wide) 12.dp else 9.dp))
      Column(modifier = GlanceModifier.defaultWeight()) {
        WidgetText(scope, item.title, if (wide) 15f else 13.5f, colors.content, FontWeight.Bold)
        Spacer(GlanceModifier.height(2.dp))
        val sub =
          if (wide && showDate) {
            listOfNotNull(phraseText(scope, state), state.next?.dateLabel?.ifEmpty { null }).joinToString(" · ")
          } else {
            phraseText(scope, state)
          }
        WidgetText(scope, sub, 11f, colors.contentVariant)
      }
      if (wide && showDate) {
        state.next?.ordinalLabel?.let { ord ->
          Spacer(GlanceModifier.width(8.dp))
          Box(
            modifier =
              GlanceModifier.height(26.dp)
                .roundedBackground(colors.neutralTile, 13.dp)
                .padding(horizontal = 10.dp),
            contentAlignment = Alignment.Center,
          ) {
            WidgetText(scope, ord, 11f, colors.onNeutralTile, FontWeight.Medium)
          }
        }
      }
    }
  }
}

@Composable
private fun SquareLayout(
  scope: WidgetScope,
  pair: Pair<AnniversaryItem, AnniversaryItem.State>,
  showDate: Boolean,
) {
  val (item, state) = pair
  val (shape, bg, fg) = shapeStyle(scope, item, state)
  val colors = scope.colors
  val badge = if (minOf(scope.size.width, scope.size.height) >= 150.dp) 76.dp else 64.dp
  WidgetFrame(scope, detailAction(scope, item), padding = 12.dp) {
    Column(modifier = GlanceModifier.fillMaxSize()) {
      Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        WidgetIcon(scope, if (item.repeats) "anniversary" else "countdown", 12.dp, colors.accent)
        Spacer(GlanceModifier.width(5.dp))
        WidgetText(scope, item.title, 13.5f, colors.content, FontWeight.Bold, modifier = GlanceModifier.defaultWeight())
      }
      Spacer(GlanceModifier.defaultWeight())
      Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        WidgetShapeBox(scope, shape, badge, bg) {
          Box(modifier = GlanceModifier.padding(bottom = if (shape == WidgetShape.HEART) 6.dp else 0.dp)) {
            if (state.phase == AnniversaryItem.Phase.TODAY) {
              WidgetIcon(scope, "anniversary", 24.dp, fg)
            } else {
              DisplayText(scope, state.days.toString(), if (badge >= 72.dp) 34f else 26f, fg, badge - 14.dp)
            }
          }
        }
        Spacer(GlanceModifier.width(8.dp))
        Column(modifier = GlanceModifier.defaultWeight()) {
          WidgetText(
            scope,
            unitText(scope, state),
            if (state.phase == AnniversaryItem.Phase.TODAY) 12.5f else 16f,
            colors.content,
            FontWeight.Bold,
          )
          state.next?.ordinalLabel?.let { ord ->
            Spacer(GlanceModifier.height(2.dp))
            WidgetText(scope, ord, 11f, colors.contentVariant)
          }
        }
      }
      Spacer(GlanceModifier.defaultWeight())
      if (showDate) {
        val dateText = state.next?.dateLabel?.ifEmpty { null } ?: item.lunar ?: ""
        if (dateText.isNotEmpty()) {
          WidgetText(scope, dateText, 11f, colors.contentVariant)
        }
      }
    }
  }
}

@Composable
private fun WideLayout(
  scope: WidgetScope,
  hero: Pair<AnniversaryItem, AnniversaryItem.State>,
  all: List<Pair<AnniversaryItem, AnniversaryItem.State>>,
  listMode: Boolean,
  showDate: Boolean,
) {
  val colors = scope.colors
  if (listMode) {
    WidgetFrame(scope, WidgetLaunch.action(scope.context, "anniversary"), padding = 12.dp) {
      Column(modifier = GlanceModifier.fillMaxSize()) {
        all.take(3).forEachIndexed { idx, pair ->
          if (idx > 0) Spacer(GlanceModifier.height(6.dp))
          AnniversaryRow(scope, pair, showDate)
        }
      }
    }
    return
  }
  val (item, state) = hero
  val (shape, heroBg, heroFg) = shapeStyle(scope, item, state)
  val others = all.filter { it.first.id != item.id }.take(3).ifEmpty { listOf(hero) }
  WidgetFrame(scope, null, padding = 10.dp) {
    Row(modifier = GlanceModifier.fillMaxSize()) {
      Box(
        modifier =
          GlanceModifier.width(138.dp)
            .fillMaxHeight()
            .roundedBackground(heroBg, 20.dp)
            .clickable(detailAction(scope, item)),
      ) {
        Box(modifier = GlanceModifier.fillMaxSize().padding(4.dp), contentAlignment = Alignment.BottomEnd) {
          WidgetShapeBox(scope, shape, 64.dp, colors.tertiarySubtle10)
        }
        Column(modifier = GlanceModifier.fillMaxSize().padding(12.dp)) {
          Row(verticalAlignment = Alignment.CenterVertically) {
            WidgetIcon(scope, if (item.repeats) "anniversary" else "countdown", 11.dp, heroFg)
            Spacer(GlanceModifier.width(5.dp))
            WidgetText(scope, item.title, 12.5f, heroFg, FontWeight.Bold)
          }
          Spacer(GlanceModifier.defaultWeight())
          Row(verticalAlignment = Alignment.Bottom) {
            if (state.phase == AnniversaryItem.Phase.TODAY) {
              WidgetText(scope, scope.snapshot.string("isToday"), 22f, heroFg, FontWeight.Bold)
            } else {
              DisplayText(scope, state.days.toString(), 44f, heroFg, 92.dp)
              Spacer(GlanceModifier.width(4.dp))
              WidgetText(
                scope,
                unitText(scope, state),
                12f,
                heroFg,
                FontWeight.Bold,
                modifier = GlanceModifier.padding(bottom = 4.dp),
              )
            }
          }
          if (showDate) {
            val sub = state.next?.dateLabel?.ifEmpty { null } ?: item.lunar ?: ""
            if (sub.isNotEmpty()) {
              Spacer(GlanceModifier.height(3.dp))
              WidgetText(scope, sub, 11f, heroFg)
            }
          }
        }
      }
      Spacer(GlanceModifier.width(10.dp))
      Column(
        modifier = GlanceModifier.defaultWeight().fillMaxHeight(),
        verticalAlignment = Alignment.CenterVertically,
      ) {
        others.forEachIndexed { idx, pair ->
          if (idx > 0) Spacer(GlanceModifier.height(6.dp))
          AnniversaryRow(scope, pair, showDate)
        }
      }
    }
  }
}

@Composable
private fun LargeLayout(
  scope: WidgetScope,
  hero: Pair<AnniversaryItem, AnniversaryItem.State>,
  all: List<Pair<AnniversaryItem, AnniversaryItem.State>>,
  listMode: Boolean,
  showDate: Boolean,
) {
  val colors = scope.colors
  if (listMode) {
    WidgetFrame(scope, WidgetLaunch.action(scope.context, "anniversary"), padding = 14.dp) {
      Column(modifier = GlanceModifier.fillMaxSize()) {
        WidgetText(scope, scope.snapshot.string("anniversaryTitle"), 16f, colors.content, FontWeight.Bold)
        Spacer(GlanceModifier.height(10.dp))
        Column(modifier = GlanceModifier.fillMaxWidth().defaultWeight()) {
          all.take(6).forEachIndexed { idx, pair ->
            Box(modifier = GlanceModifier.fillMaxWidth().padding(top = if (idx > 0) 6.dp else 0.dp)) {
              AnniversaryRow(scope, pair, showDate)
            }
          }
        }
      }
    }
    return
  }
  val (item, state) = hero
  val (shape, heroBg, heroFg) = shapeStyle(scope, item, state)
  val others = all.filter { it.first.id != item.id }.take(3)
  WidgetFrame(scope, null, padding = 12.dp) {
    Column(modifier = GlanceModifier.fillMaxSize()) {
      Row(
        modifier =
          GlanceModifier.fillMaxWidth()
            .height(132.dp)
            .roundedBackground(heroBg, 20.dp)
            .clickable(detailAction(scope, item))
            .padding(14.dp),
        verticalAlignment = Alignment.CenterVertically,
      ) {
        WidgetShapeBox(scope, shape, 86.dp, heroFg) {
          Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            modifier = GlanceModifier.padding(bottom = if (shape == WidgetShape.HEART) 6.dp else 0.dp),
          ) {
            if (state.phase == AnniversaryItem.Phase.TODAY) {
              WidgetIcon(scope, "anniversary", 26.dp, heroBg)
            } else {
              DisplayText(scope, state.days.toString(), 34f, heroBg, 72.dp)
              WidgetText(scope, unitText(scope, state), 10f, heroBg, FontWeight.Medium)
            }
          }
        }
        Spacer(GlanceModifier.width(14.dp))
        Column(modifier = GlanceModifier.defaultWeight()) {
          WidgetText(scope, item.title, 18f, heroFg, FontWeight.Bold)
          Spacer(GlanceModifier.height(4.dp))
          WidgetText(scope, phraseText(scope, state), 13f, heroFg, FontWeight.Medium)
          if (showDate) {
            val sub = listOfNotNull(state.next?.dateLabel, state.next?.ordinalLabel).joinToString(" · ")
            if (sub.isNotEmpty()) {
              Spacer(GlanceModifier.height(4.dp))
              WidgetText(scope, sub, 11.5f, heroFg)
            }
          }
        }
      }
      if (others.isNotEmpty()) {
        Spacer(GlanceModifier.height(10.dp))
        Column(modifier = GlanceModifier.fillMaxWidth().defaultWeight()) {
          others.forEachIndexed { idx, pair ->
            if (idx > 0) Spacer(GlanceModifier.height(8.dp))
            AnniversaryRow(scope, pair, showDate)
          }
        }
      }
    }
  }
}

@Composable
private fun AnniversaryRow(
  scope: WidgetScope,
  pair: Pair<AnniversaryItem, AnniversaryItem.State>,
  showDate: Boolean,
) {
  val (item, state) = pair
  val (shape, bg, fg) = shapeStyle(scope, item, state)
  val colors = scope.colors
  Row(
    modifier = GlanceModifier.fillMaxWidth().height(40.dp).clickable(detailAction(scope, item)),
    verticalAlignment = Alignment.CenterVertically,
  ) {
    WidgetShapeBox(scope, shape, 32.dp, bg) {
      WidgetIcon(
        scope,
        if (item.repeats) "anniversary" else "countdown",
        13.dp,
        fg,
      )
    }
    Spacer(GlanceModifier.width(9.dp))
    Column(modifier = GlanceModifier.defaultWeight()) {
      WidgetText(scope, item.title, 13f, colors.content, FontWeight.Medium)
      if (showDate) {
        val dateText = state.next?.dateLabel?.ifEmpty { null } ?: item.lunar ?: ""
        if (dateText.isNotEmpty()) WidgetText(scope, dateText, 10.5f, colors.contentVariant)
      }
    }
    Spacer(GlanceModifier.width(6.dp))
    val right =
      if (state.phase == AnniversaryItem.Phase.TODAY) scope.snapshot.string("isToday")
      else "${state.days}${unitText(scope, state)}"
    WidgetText(
      scope,
      right,
      12.5f,
      if (state.phase == AnniversaryItem.Phase.PAST) colors.contentVariant else colors.accent,
      FontWeight.Bold,
    )
  }
}
