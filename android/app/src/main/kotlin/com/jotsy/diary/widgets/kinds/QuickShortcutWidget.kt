package com.jotsy.diary.widgets.kinds

import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import com.jotsy.diary.widgets.JotsyGlanceWidget
import com.jotsy.diary.widgets.WidgetScope
import es.antonborri.home_widget.HomeWidgetGlanceWidgetReceiver

/**
 * 单键快捷小组件（默认 1×1 纯图标，可拉宽成 2×1 状态胶囊）：
 * 直接复用快速记录的 11 个动作库与单键版式，让用户在桌面独立摆放多枚单功能快捷入口。
 */
class QuickShortcutWidget : JotsyGlanceWidget(KIND, setOf(TINY, ROW)) {
  override val featureIconKey: String = "write"

  @Composable
  override fun Content(scope: WidgetScope) {
    val action = QuickAction.listOf(scope).first()
    if (scope.size.width >= ROW.width) {
      SingleShortcutPillLayout(scope, action)
    } else {
      SingleShortcutTinyLayout(scope, action)
    }
  }

  companion object {
    const val KIND = "quick_shortcut"
    val TINY = DpSize(40.dp, 40.dp)
    val ROW = DpSize(110.dp, 40.dp)
  }
}

class QuickShortcutWidgetReceiver : HomeWidgetGlanceWidgetReceiver<QuickShortcutWidget>() {
  override val glanceAppWidget = QuickShortcutWidget()
}
