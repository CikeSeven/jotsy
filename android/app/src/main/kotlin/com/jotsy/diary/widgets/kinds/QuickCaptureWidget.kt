package com.jotsy.diary.widgets.kinds

import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.Dp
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
import androidx.glance.semantics.contentDescription
import androidx.glance.semantics.semantics
import androidx.glance.text.FontWeight
import androidx.glance.unit.ColorProvider
import com.jotsy.diary.widgets.JotsyGlanceWidget
import com.jotsy.diary.widgets.WidgetDates
import com.jotsy.diary.widgets.WidgetFrame
import com.jotsy.diary.widgets.WidgetIcon
import com.jotsy.diary.widgets.WidgetScope
import com.jotsy.diary.widgets.WidgetShape
import com.jotsy.diary.widgets.WidgetShapeBox
import com.jotsy.diary.widgets.WidgetText
import com.jotsy.diary.widgets.roundedBackground
import es.antonborri.home_widget.HomeWidgetGlanceWidgetReceiver

/**
 * 快速记录小组件（Expressive 重设计，见 `QuickCapture.dc.html`）：
 * - 1×1：形状即组件（无底框，直接用标志形状作整个小组件）；
 * - 2×1 / 4×1：一行胶囊，主动作占强调色大胶囊，其余动作排成各色标志形状；
 * - 2×2：上方强调色主卡（带九瓣饼干图标、标题与今天写作状态），下方最多 3 个标志形状；
 * - 4×2：左侧强调色大主卡 + 右侧 2×2 便当格（最多 4 个次要动作，每个块带反色形状图标）。
 */
class QuickCaptureWidget :
  JotsyGlanceWidget(KIND, setOf(TINY, ROW, ROW_WIDE, SQUARE, SQUARE_ROOMY, WIDE, WIDE_TALL)) {
  @Composable
  override fun Content(scope: WidgetScope) {
    val actions = QuickAction.listOf(scope)
    val size = scope.size
    when {
      size.width < SQUARE.width && size.height < SQUARE.height -> TinyLayout(scope, actions.first())
      size.height < SQUARE.height -> RowLayout(scope, actions, size.width >= ROW_WIDE.width)
      size.width >= WIDE.width -> WideLayout(scope, actions)
      else -> SquareLayout(scope, actions)
    }
  }

  companion object {
    const val KIND = "quick_capture"
    val TINY = DpSize(40.dp, 40.dp)
    val ROW = DpSize(110.dp, 40.dp)
    val ROW_WIDE = DpSize(250.dp, 40.dp)
    val SQUARE = DpSize(110.dp, 110.dp)
    val WIDE = DpSize(250.dp, 110.dp)
    val SQUARE_ROOMY = DpSize(140.dp, 140.dp)
    val WIDE_TALL = DpSize(250.dp, 150.dp)
  }
}

class QuickCaptureWidgetReceiver : HomeWidgetGlanceWidgetReceiver<QuickCaptureWidget>() {
  override val glanceAppWidget = QuickCaptureWidget()
}

private fun shapeOf(icon: String): WidgetShape? =
  when (icon) {
    "write" -> WidgetShape.COOKIE9
    "camera" -> WidgetShape.CLOVER4
    "voice" -> WidgetShape.SUNNY
    else -> null
  }

private fun secondaryPalette(scope: WidgetScope, action: QuickAction, index: Int): Pair<ColorProvider, ColorProvider> {
  val c = scope.colors
  return when (action.icon) {
    "camera" -> c.tertiaryTile to c.onTertiaryTile
    "voice" -> c.secondaryTile to c.onSecondaryTile
    "write" -> c.primaryTile to c.onPrimaryTile
    else ->
      when (index) {
        0 -> c.tertiaryTile to c.onTertiaryTile
        1 -> c.secondaryTile to c.onSecondaryTile
        else -> c.neutralTile to c.onNeutralTile
      }
  }
}

private fun todaySubtitle(scope: WidgetScope): String {
  if (!scope.showGreeting()) return ""
  val key = WidgetDates.key(scope.today)
  val written = scope.snapshot.section("today")?.optJSONObject("wordsLabel")?.optString(key)?.ifEmpty { null }
  return written ?: scope.snapshot.string("todayNotWritten", scope.greeting())
}

@Composable
private fun TinyLayout(scope: WidgetScope, primary: QuickAction) {
  val colors = scope.colors
  val side = minOf(scope.size.width, scope.size.height) - 2.dp
  val shape = shapeOf(primary.icon) ?: WidgetShape.COOKIE9
  val (bg, fg) =
    when (primary.icon) {
      "camera" -> colors.tertiaryTile to colors.onTertiaryTile
      "voice" -> colors.secondaryTile to colors.onSecondaryTile
      else -> colors.accent to colors.onAccent
    }
  Box(
    modifier =
      GlanceModifier.fillMaxSize()
        .appWidgetBackground()
        .clickable(primary.action)
        .semantics { contentDescription = primary.label },
    contentAlignment = Alignment.Center,
  ) {
    WidgetShapeBox(scope, shape, side.coerceAtLeast(48.dp), bg) {
      WidgetIcon(scope, primary.icon, 24.dp, fg)
    }
  }
}

@Composable
private fun RowLayout(scope: WidgetScope, actions: List<QuickAction>, wide: Boolean) {
  val colors = scope.colors
  val primary = actions.first()
  val others = actions.drop(1).take(if (wide) 3 else 1)
  WidgetFrame(scope, null, padding = 10.dp) {
    Row(modifier = GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
      Row(
        modifier =
          GlanceModifier.defaultWeight()
            .fillMaxHeight()
            .roundedBackground(colors.accent, 28.dp)
            .clickable(primary.action)
            .padding(horizontal = if (wide) 8.dp else 6.dp)
            .semantics { contentDescription = primary.label },
        verticalAlignment = Alignment.CenterVertically,
        horizontalAlignment = if (wide) Alignment.Start else Alignment.CenterHorizontally,
      ) {
        if (wide) {
          WidgetShapeBox(scope, shapeOf(primary.icon) ?: WidgetShape.COOKIE9, 38.dp, colors.onAccent) {
            WidgetIcon(scope, primary.icon, 15.dp, colors.accent)
          }
          if (scope.showLabels()) {
            Spacer(GlanceModifier.width(10.dp))
            WidgetText(scope, primary.label, 15f, colors.onAccent, FontWeight.Bold)
          }
        } else {
          WidgetIcon(scope, primary.icon, 14.dp, colors.onAccent)
          if (scope.showLabels()) {
            Spacer(GlanceModifier.width(5.dp))
            WidgetText(scope, primary.label, 13.5f, colors.onAccent, FontWeight.Bold)
          }
        }
      }
      others.forEachIndexed { idx, action ->
        Spacer(GlanceModifier.width(if (wide) 8.dp else 6.dp))
        SecondaryShapeButton(scope, action, idx, 48.dp)
      }
    }
  }
}

@Composable
private fun SquareLayout(scope: WidgetScope, actions: List<QuickAction>) {
  val colors = scope.colors
  val primary = actions.first()
  val others = actions.drop(1).take(3)
  val subtitle = todaySubtitle(scope)
  WidgetFrame(scope, null, padding = 10.dp) {
    Column(modifier = GlanceModifier.fillMaxSize()) {
      Row(
        modifier =
          GlanceModifier.fillMaxWidth()
            .height(if (others.isEmpty()) 136.dp else 76.dp)
            .roundedBackground(colors.accent, 20.dp)
            .clickable(primary.action)
            .padding(horizontal = 8.dp)
            .semantics { contentDescription = primary.label },
        verticalAlignment = Alignment.CenterVertically,
      ) {
        WidgetShapeBox(scope, shapeOf(primary.icon) ?: WidgetShape.COOKIE9, 36.dp, colors.onAccent) {
          WidgetIcon(scope, primary.icon, 15.dp, colors.accent)
        }
        Spacer(GlanceModifier.width(7.dp))
        Column(modifier = GlanceModifier.defaultWeight()) {
          WidgetText(scope, primary.label, 15f, colors.onAccent, FontWeight.Bold)
          if (subtitle.isNotEmpty()) {
            Spacer(GlanceModifier.height(2.dp))
            WidgetText(scope, subtitle, 10f, colors.onAccent)
          }
        }
      }
      if (others.isNotEmpty()) {
        Spacer(GlanceModifier.defaultWeight())
        Row(
          modifier = GlanceModifier.fillMaxWidth(),
          verticalAlignment = Alignment.CenterVertically,
          horizontalAlignment = Alignment.CenterHorizontally,
        ) {
          val btnSize = if (others.size >= 3) 42.dp else 48.dp
          others.forEachIndexed { idx, action ->
            if (idx > 0) Spacer(GlanceModifier.defaultWeight())
            SecondaryShapeButton(scope, action, idx, btnSize)
          }
        }
      }
    }
  }
}

@Composable
private fun WideLayout(scope: WidgetScope, actions: List<QuickAction>) {
  val colors = scope.colors
  val primary = actions.first()
  val others = actions.drop(1).take(4)
  val subtitle = todaySubtitle(scope)
  val showLabels = scope.showLabels()
  WidgetFrame(scope, null, padding = 10.dp) {
    Row(modifier = GlanceModifier.fillMaxSize()) {
      Column(
        modifier =
          (if (others.isEmpty()) GlanceModifier.fillMaxWidth() else GlanceModifier.width(142.dp))
            .fillMaxHeight()
            .roundedBackground(colors.accent, 20.dp)
            .clickable(primary.action)
            .padding(14.dp)
            .semantics { contentDescription = primary.label },
      ) {
        WidgetShapeBox(scope, shapeOf(primary.icon) ?: WidgetShape.COOKIE9, 48.dp, colors.onAccent) {
          WidgetIcon(scope, primary.icon, 20.dp, colors.accent)
        }
        Spacer(GlanceModifier.defaultWeight())
        WidgetText(scope, primary.label, 19f, colors.onAccent, FontWeight.Bold)
        if (subtitle.isNotEmpty()) {
          Spacer(GlanceModifier.height(2.dp))
          WidgetText(scope, subtitle, 11.5f, colors.onAccent)
        }
      }
      if (others.isNotEmpty()) {
        Spacer(GlanceModifier.width(8.dp))
        Column(modifier = GlanceModifier.defaultWeight().fillMaxHeight()) {
          val topRow = others.take(2)
          val bottomRow = others.drop(2).take(2)
          BentoActionRow(scope, topRow, 0, showLabels, GlanceModifier.fillMaxWidth().defaultWeight())
          if (bottomRow.isNotEmpty()) {
            Spacer(GlanceModifier.height(8.dp))
            BentoActionRow(scope, bottomRow, 2, showLabels, GlanceModifier.fillMaxWidth().defaultWeight())
          }
        }
      }
    }
  }
}

@Composable
private fun BentoActionRow(
  scope: WidgetScope,
  row: List<QuickAction>,
  baseIndex: Int,
  showLabels: Boolean,
  modifier: GlanceModifier,
) {
  Row(modifier = modifier) {
    row.forEachIndexed { i, action ->
      if (i > 0) Spacer(GlanceModifier.width(8.dp))
      val (bg, fg) = secondaryPalette(scope, action, baseIndex + i)
      val shape = shapeOf(action.icon)
      Column(
        modifier =
          GlanceModifier.defaultWeight()
            .fillMaxHeight()
            .roundedBackground(bg, scope.metrics.innerRadius)
            .clickable(action.action)
            .padding(horizontal = 4.dp)
            .semantics { contentDescription = action.label },
        verticalAlignment = Alignment.CenterVertically,
        horizontalAlignment = Alignment.CenterHorizontally,
      ) {
        if (shape != null) {
          WidgetShapeBox(scope, shape, 30.dp, fg) {
            WidgetIcon(scope, action.icon, 12.dp, bg)
          }
        } else {
          Box(
            modifier =
              GlanceModifier.size(28.dp)
                .roundedBackground(fg, if (action.icon == "calendar") 14.dp else 9.dp),
            contentAlignment = Alignment.Center,
          ) {
            WidgetIcon(scope, action.icon, 12.dp, bg)
          }
        }
        if (showLabels) {
          Spacer(GlanceModifier.height(4.dp))
          WidgetText(scope, action.label, 11.5f, fg, FontWeight.Medium)
        }
      }
    }
  }
}

@Composable
private fun SecondaryShapeButton(scope: WidgetScope, action: QuickAction, index: Int, size: Dp) {
  val (bg, fg) = secondaryPalette(scope, action, index)
  val shape = shapeOf(action.icon)
  val clickMod = GlanceModifier.clickable(action.action).semantics { contentDescription = action.label }
  if (shape != null) {
    WidgetShapeBox(scope, shape, size, bg, modifier = clickMod) {
      WidgetIcon(scope, action.icon, 17.dp, fg)
    }
  } else {
    Box(
      modifier = clickMod.size(size).roundedBackground(bg, 14.dp),
      contentAlignment = Alignment.Center,
    ) {
      WidgetIcon(scope, action.icon, 17.dp, fg)
    }
  }
}
