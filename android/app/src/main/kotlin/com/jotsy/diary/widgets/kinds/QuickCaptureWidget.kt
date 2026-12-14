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
 * 快速记录小组件（支持单键模式与 11 个动作库）：
 * - 1×1：形状即组件（无底框，按动作库固定的形状与色槽直接画纯图标）；
 * - 2×1 单键：小组件底色全圆角胶囊 + 左侧 52dp 动作徽章 + 动作名与当前状态；
 * - 2×1 多键 / 4×1：一行胶囊，主动作占强调色大胶囊，其余动作排成动作库标志形状；
 * - 2×2：上方强调色主卡 + 下方最多 3 个动作徽章；
 * - 4×2：左侧强调色大主卡 + 右侧 2×2 便当格（最多 4 个次要动作）。
 */
class QuickCaptureWidget :
  JotsyGlanceWidget(KIND, setOf(TINY, ROW, ROW_WIDE, SQUARE, SQUARE_ROOMY, WIDE, WIDE_TALL)) {
  @Composable
  override fun Content(scope: WidgetScope) {
    val actions = QuickAction.listOf(scope)
    val size = scope.size
    when {
      size.width < SQUARE.width && size.height < SQUARE.height ->
        SingleShortcutTinyLayout(scope, actions.first())
      size.height < SQUARE.height -> {
        val wide = size.width >= ROW_WIDE.width
        if (!wide && actions.size == 1) {
          SingleShortcutPillLayout(scope, actions.first())
        } else {
          RowLayout(scope, actions, wide)
        }
      }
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

private fun todaySubtitle(scope: WidgetScope): String {
  if (!scope.showGreeting()) return ""
  val key = WidgetDates.key(scope.today)
  val written = scope.snapshot.section("today")?.optJSONObject("wordsLabel")?.optString(key)?.ifEmpty { null }
  return written ?: scope.snapshot.string("todayNotWritten", scope.greeting())
}

/** 1×1 单键：形状即组件，只放图标（动作名留给长按菜单与无障碍朗读）。 */
@Composable
internal fun SingleShortcutTinyLayout(scope: WidgetScope, action: QuickAction) {
  val side = (minOf(scope.size.width, scope.size.height) - 2.dp).coerceAtLeast(48.dp)
  val (bg, fg) = action.palette(scope, isPrimary = true)
  Box(
    modifier =
      GlanceModifier.fillMaxSize()
        .appWidgetBackground()
        .clickable(action.action)
        .semantics { contentDescription = action.label },
    contentAlignment = Alignment.Center,
  ) {
    ActionGlyphBadge(scope, action, side, 24.dp, bg, fg, cornerRadius = 22.dp)
  }
}

/** 2×1 单键胶囊：小组件底色全圆角胶囊 + 左侧 52dp 动作徽章 + 右侧动作名与第二行状态。 */
@Composable
internal fun SingleShortcutPillLayout(scope: WidgetScope, action: QuickAction) {
  val colors = scope.colors
  val (bg, fg) = action.palette(scope, isPrimary = true)
  val status = action.liveStatus(scope)
  WidgetFrame(scope, action.action, padding = 10.dp) {
    Row(
      modifier = GlanceModifier.fillMaxSize().semantics { contentDescription = action.label },
      verticalAlignment = Alignment.CenterVertically,
    ) {
      ActionGlyphBadge(scope, action, 52.dp, 17.dp, bg, fg, cornerRadius = 16.dp)
      Spacer(GlanceModifier.width(10.dp))
      Column(modifier = GlanceModifier.defaultWeight()) {
        WidgetText(scope, action.label, 14.5f, colors.content, FontWeight.Bold)
        if (status.isNotEmpty()) {
          Spacer(GlanceModifier.height(2.dp))
          WidgetText(scope, status, 11f, colors.contentVariant)
        }
      }
    }
  }
}

@Composable
internal fun ActionGlyphBadge(
  scope: WidgetScope,
  action: QuickAction,
  size: Dp,
  iconSize: Dp,
  bg: androidx.glance.unit.ColorProvider,
  fg: androidx.glance.unit.ColorProvider,
  cornerRadius: Dp = 14.dp,
  modifier: GlanceModifier = GlanceModifier,
) {
  val shape = action.shape
  when {
    shape != null ->
      WidgetShapeBox(scope, shape, size, bg, modifier = modifier) {
        WidgetIcon(scope, action.icon, iconSize, fg)
      }
    action.glyphStyle == QuickActionGlyphStyle.CIRCLE ->
      Box(
        modifier = modifier.size(size).roundedBackground(bg, size / 2),
        contentAlignment = Alignment.Center,
      ) {
        WidgetIcon(scope, action.icon, iconSize, fg)
      }
    else ->
      Box(
        modifier = modifier.size(size).roundedBackground(bg, cornerRadius),
        contentAlignment = Alignment.Center,
      ) {
        WidgetIcon(scope, action.icon, iconSize, fg)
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
          ActionGlyphBadge(
            scope,
            primary,
            38.dp,
            15.dp,
            colors.onAccent,
            colors.accent,
            cornerRadius = 12.dp,
          )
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
      others.forEach { action ->
        Spacer(GlanceModifier.width(if (wide) 8.dp else 6.dp))
        SecondaryShapeButton(scope, action, 48.dp)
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
        ActionGlyphBadge(
          scope,
          primary,
          36.dp,
          15.dp,
          colors.onAccent,
          colors.accent,
          cornerRadius = 12.dp,
        )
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
            SecondaryShapeButton(scope, action, btnSize)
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
        ActionGlyphBadge(
          scope,
          primary,
          48.dp,
          20.dp,
          colors.onAccent,
          colors.accent,
          cornerRadius = 14.dp,
        )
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
          BentoActionRow(scope, topRow, showLabels, GlanceModifier.fillMaxWidth().defaultWeight())
          if (bottomRow.isNotEmpty()) {
            Spacer(GlanceModifier.height(8.dp))
            BentoActionRow(scope, bottomRow, showLabels, GlanceModifier.fillMaxWidth().defaultWeight())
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
  showLabels: Boolean,
  modifier: GlanceModifier,
) {
  Row(modifier = modifier) {
    row.forEachIndexed { i, action ->
      if (i > 0) Spacer(GlanceModifier.width(8.dp))
      val (bg, fg) = action.palette(scope)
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
        ActionGlyphBadge(scope, action, 30.dp, 12.dp, fg, bg, cornerRadius = 9.dp)
        if (showLabels) {
          Spacer(GlanceModifier.height(4.dp))
          WidgetText(scope, action.label, 11.5f, fg, FontWeight.Medium)
        }
      }
    }
  }
}

@Composable
private fun SecondaryShapeButton(scope: WidgetScope, action: QuickAction, size: Dp) {
  val (bg, fg) = action.palette(scope)
  val clickMod = GlanceModifier.clickable(action.action).semantics { contentDescription = action.label }
  ActionGlyphBadge(scope, action, size, 17.dp, bg, fg, cornerRadius = 14.dp, modifier = clickMod)
}
