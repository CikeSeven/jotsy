package com.jotsy.diary.widgets.kinds

import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.glance.ColorFilter
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.action.clickable
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.size
import androidx.glance.unit.ColorProvider
import com.jotsy.diary.widgets.WidgetActions
import com.jotsy.diary.widgets.WidgetMoodFace
import com.jotsy.diary.widgets.WidgetScope
import com.jotsy.diary.widgets.WidgetShape
import com.jotsy.diary.widgets.WidgetShapeBox
import com.jotsy.diary.widgets.roundedBackground

/**
 * Expressive 心情按钮组（见 `Language.dc.html`、`Today.dc.html`、`Glance.dc.html`）：
 * 五张脸均匀铺满一行；选中的变成九瓣饼干形并填上对应心情容器色，未选中的是圆形底。
 * 点一张记下 [day] 的心情，再点一下取消（乐观更新 + 后台写库）。
 */
@Composable
fun MoodFaces(
  scope: WidgetScope,
  day: String,
  current: String?,
  size: Dp = 26.dp,
  selectedSize: Dp = size + 4.dp,
  unselectedBg: ColorProvider = scope.colors.neutralTile,
) {
  val colors = scope.colors
  Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
    WidgetMoodFace.MOODS.forEachIndexed { index, mood ->
      if (index > 0) Spacer(GlanceModifier.defaultWeight())
      val selected = mood == current
      val (tile, onTile) = colors.moodTiles[index]
      val action = WidgetActions.setMood(day, mood)
      if (selected) {
        WidgetShapeBox(
          scope = scope,
          shape = WidgetShape.COOKIE9,
          size = selectedSize,
          color = tile,
          modifier = GlanceModifier.clickable(action),
        ) {
          val faceSize = selectedSize * 0.56f
          Image(
            provider = ImageProvider(WidgetMoodFace.bitmap(scope.context, mood, faceSize.value)),
            contentDescription = scope.snapshot.string("mood_$mood"),
            modifier = GlanceModifier.size(faceSize),
            colorFilter = ColorFilter.tint(onTile),
          )
        }
      } else {
        Box(
          modifier =
            GlanceModifier.size(size)
              .roundedBackground(unselectedBg, size / 2)
              .clickable(action),
          contentAlignment = Alignment.Center,
        ) {
          val faceSize = size * 0.58f
          Image(
            provider = ImageProvider(WidgetMoodFace.bitmap(scope.context, mood, faceSize.value)),
            contentDescription = scope.snapshot.string("mood_$mood"),
            modifier = GlanceModifier.size(faceSize),
            colorFilter = ColorFilter.tint(colors.contentVariant),
          )
        }
      }
    }
  }
}
