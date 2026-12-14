package com.jotsy.diary.widgets.kinds

import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.glance.GlanceModifier
import androidx.glance.action.Action
import androidx.glance.action.clickable
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.semantics.contentDescription
import androidx.glance.semantics.semantics
import androidx.glance.text.FontWeight
import com.jotsy.diary.widgets.WidgetActions
import com.jotsy.diary.widgets.WidgetIcon
import com.jotsy.diary.widgets.WidgetScope
import com.jotsy.diary.widgets.WidgetText
import com.jotsy.diary.widgets.roundedBackground

// 那年今日（OnThisDayWidget.kt）的通用小零件：翻页圆点与按钮、年份胶囊。

internal class MemoryPage(val index: Int, val count: Int)

/** 主容器色年份胶囊（“3 年前的今天”）。 */
@Composable
internal fun MemoryYearChip(scope: WidgetScope, text: String) {
  Box(
    modifier =
      GlanceModifier.height(22.dp)
        .roundedBackground(scope.colors.primaryTile, 11.dp)
        .padding(horizontal = 9.dp),
    contentAlignment = Alignment.Center,
  ) {
    WidgetText(scope, text, 11f, scope.colors.onPrimaryTile, FontWeight.Medium)
  }
}

/** 拉长圆点页码 + 右侧中性圆形翻页钮（见 `OnThisDay.dc.html`）。 */
@Composable
internal fun MemoryPagerFooter(scope: WidgetScope, page: MemoryPage, showPrevious: Boolean = false) {
  val colors = scope.colors
  val dots = minOf(page.count, 5)
  val activeDot = page.index % dots
  Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
    // 用内层 Row 包住圆点（最多 5 项），避免触发 Glance 单容器 10 项上限。
    Row(verticalAlignment = Alignment.CenterVertically) {
      for (i in 0 until dots) {
        val active = i == activeDot
        Box(modifier = GlanceModifier.padding(start = if (i > 0) 4.dp else 0.dp)) {
          Box(
            modifier =
              GlanceModifier.width(if (active) 14.dp else 6.dp)
                .height(6.dp)
                .roundedBackground(if (active) colors.accent else colors.track, 3.dp),
          ) {}
        }
      }
    }
    Spacer(GlanceModifier.defaultWeight())
    if (showPrevious) {
      MemoryCirclePagerButton(scope, "previous", WidgetActions.shiftEntry(-1), "entryPrevious")
      Spacer(GlanceModifier.width(6.dp))
    }
    MemoryCirclePagerButton(scope, "next", WidgetActions.shiftEntry(1), "entryNext")
  }
}

@Composable
internal fun MemoryCirclePagerButton(
  scope: WidgetScope,
  icon: String,
  action: Action,
  labelKey: String,
  size: Dp = 30.dp,
) {
  Box(
    modifier =
      GlanceModifier.size(size)
        .roundedBackground(scope.colors.neutralTile, size / 2)
        .clickable(action)
        .semantics { contentDescription = scope.snapshot.string(labelKey) },
    contentAlignment = Alignment.Center,
  ) {
    WidgetIcon(scope, icon, if (size >= 30.dp) 12.dp else 10.dp, scope.colors.onNeutralTile)
  }
}
