package com.jotsy.diary.widgets.kinds

import android.os.Build
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.glance.GlanceModifier
import androidx.glance.action.clickable
import androidx.glance.appwidget.appWidgetBackground
import androidx.glance.appwidget.cornerRadius
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.semantics.contentDescription
import androidx.glance.semantics.semantics
import androidx.glance.text.FontWeight
import com.jotsy.diary.widgets.JotsyGlanceWidget
import com.jotsy.diary.widgets.WidgetActions
import com.jotsy.diary.widgets.WidgetEmptyState
import com.jotsy.diary.widgets.WidgetFrame
import com.jotsy.diary.widgets.WidgetIcon
import com.jotsy.diary.widgets.WidgetLaunch
import com.jotsy.diary.widgets.WidgetLocked
import com.jotsy.diary.widgets.WidgetPhoto
import com.jotsy.diary.widgets.WidgetPhotos
import com.jotsy.diary.widgets.WidgetScope
import com.jotsy.diary.widgets.WidgetShape
import com.jotsy.diary.widgets.WidgetShapedPhoto
import com.jotsy.diary.widgets.WidgetState
import com.jotsy.diary.widgets.WidgetText
import com.jotsy.diary.widgets.roundedBackground
import es.antonborri.home_widget.HomeWidgetGlanceWidgetReceiver

/**
 * 照片回忆（支持 1×1 / 2×1 / 2×2 / 4×2 / 4×4）：
 * - 1×1：默认九瓣饼干，无底框，照片本身裁成形状作小组件轮廓；
 * - 2×1：全圆角照片胶囊，满幅铺图 + 左侧实色日期胶囊（不压暗遮罩）；
 * - 2×2 / 4×2 / 4×4 默认满幅：照片铺满圆角矩形，左下角实色胶囊放标题/日期，右上角 34dp 实色换一张圆钮；
 * - 可选标志形状外观（四叶草、十二瓣饼干、九瓣饼干，2×2+ 生效）：无底框裁切，右下角放换一张圆钮。
 */
class PhotoMemoriesWidget :
  JotsyGlanceWidget(KIND, setOf(TINY, ROW, SQUARE, SQUARE_ROOMY, WIDE, WIDE_TALL, LARGE, LARGE_TALL)) {
  override val featureIconKey: String = "photo"

  @Composable
  override fun Content(scope: WidgetScope) {
    val tiny = scope.size.width < SQUARE.width && scope.size.height < SQUARE.height
    val row = scope.size.height < SQUARE.height && !tiny
    if (scope.snapshot.redacted) {
      WidgetLocked(scope, titleKey = "photoTitle")
      return
    }
    val pool = pool(scope)
    val radius = if (row) scope.metrics.frameRadius(scope.size) else scope.metrics.radius
    val offset = scope.appWidgetId?.let { WidgetState.photoOffset(scope.context, it) } ?: 0
    val shapeName = scope.content.optString("shape", "full")
    val shape =
      when {
        tiny -> WidgetShape.COOKIE9
        row -> null
        shapeName == "clover4" -> WidgetShape.CLOVER4
        shapeName == "cookie12" -> WidgetShape.COOKIE12
        shapeName == "cookie9" -> WidgetShape.COOKIE9
        else -> null
      }
    val side = (minOf(scope.size.width.value, scope.size.height.value) - 2f).coerceAtLeast(40f)
    val picked =
      pool.indices.asSequence()
        .map { pool[Math.floorMod(scope.today.toEpochDay() + offset + it, pool.size.toLong()).toInt()] }
        .firstNotNullOfOrNull { entry ->
          val path = entry.photo ?: return@firstNotNullOfOrNull null
          val bmp =
            if (shape != null) {
              WidgetPhotos.loadShaped(scope.context, path, side, shape)
            } else {
              WidgetPhotos.load(scope.context, path, scope.size.width.value, scope.size.height.value, radius.value)
            }
          bmp?.let { entry to it }
        }
    if (picked == null) {
      val write = WidgetLaunch.action(scope.context, "write")
      WidgetFrame(scope, write) {
        WidgetEmptyState(
          scope,
          "photo",
          scope.snapshot.string("photoEmpty"),
          ctaLabel = if (tiny || row) null else scope.snapshot.string("writeOne"),
          onCtaClick = write,
        )
      }
      return
    }
    val (entry, bitmap) = picked
    val open = WidgetLaunch.action(scope.context, "diary", mapOf("id" to entry.id))
    if (shape != null) {
      Box(
        modifier = GlanceModifier.fillMaxSize().appWidgetBackground().clickable(open),
        contentAlignment = Alignment.Center,
      ) {
        WidgetShapedPhoto(bitmap, GlanceModifier.size(side.dp))
        if (!tiny && pool.size > 1) {
          Box(
            modifier = GlanceModifier.fillMaxSize().padding(12.dp),
            contentAlignment = Alignment.BottomEnd,
          ) {
            ShuffleCircle(scope, 32.dp)
          }
        }
      }
    } else {
      val wide = scope.size.width >= WIDE.width
      var frame = GlanceModifier.fillMaxSize().appWidgetBackground().clickable(open)
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) frame = frame.cornerRadius(radius)
      Box(modifier = frame) {
        WidgetPhoto(bitmap, radius, GlanceModifier.fillMaxSize())
        if (scope.content.optBoolean("date", true)) {
          val caption =
            when {
              row -> entry.monthDay.ifEmpty { entry.shortLabel ?: entry.date }
              wide -> listOfNotNull(entry.title.ifEmpty { null }, entry.label ?: entry.date).joinToString(" · ")
              else -> entry.shortLabel ?: entry.monthDay.ifEmpty { entry.date }
            }
          Box(
            modifier =
              GlanceModifier.fillMaxSize().padding(
                start = if (row) 14.dp else 10.dp,
                end = 10.dp,
                top = 10.dp,
                bottom = 10.dp,
              ),
            contentAlignment = if (row) Alignment.CenterStart else Alignment.BottomStart,
          ) {
            Box(
              modifier =
                GlanceModifier.height(26.dp)
                  .roundedBackground(scope.colors.chipSurface, 13.dp)
                  .padding(horizontal = 11.dp),
              contentAlignment = Alignment.Center,
            ) {
              WidgetText(scope, caption, 11.5f, scope.colors.onChipSurface, FontWeight.Medium)
            }
          }
        }
        if (!row && pool.size > 1) {
          Box(
            modifier = GlanceModifier.fillMaxSize().padding(10.dp),
            contentAlignment = Alignment.TopEnd,
          ) {
            ShuffleCircle(scope, 34.dp)
          }
        }
      }
    }
  }

  companion object {
    const val KIND = "photo_memories"
    val TINY = DpSize(40.dp, 40.dp)
    val ROW = DpSize(110.dp, 40.dp)
    val SQUARE = DpSize(110.dp, 110.dp)
    val WIDE = DpSize(250.dp, 110.dp)
    val LARGE = DpSize(250.dp, 250.dp)
    val SQUARE_ROOMY = DpSize(140.dp, 140.dp)
    val WIDE_TALL = DpSize(250.dp, 150.dp)
    val LARGE_TALL = DpSize(250.dp, 320.dp)
  }
}

class PhotoMemoriesWidgetReceiver : HomeWidgetGlanceWidgetReceiver<PhotoMemoriesWidget>() {
  override val glanceAppWidget = PhotoMemoriesWidget()
}

private fun pool(scope: WidgetScope): List<DiaryEntry> {
  val source = scope.content.optString("source", "all")
  if (source == "onThisDay") {
    val memories = DiaryEntry.onThisDay(scope, match = "nearby")?.filter { it.photo != null }.orEmpty()
    if (memories.isNotEmpty()) return memories
  }
  val photos = scope.snapshot.section("photos") ?: return emptyList()
  val list = photos.optJSONArray(source) ?: photos.optJSONArray("all") ?: return emptyList()
  return (0 until list.length())
    .mapNotNull { DiaryEntry.byId(scope.snapshot, list.optString(it)) }
    .filter { it.photo != null }
}

@Composable
private fun ShuffleCircle(scope: WidgetScope, size: androidx.compose.ui.unit.Dp) {
  Box(
    modifier =
      GlanceModifier.size(size)
        .roundedBackground(scope.colors.chipSurface, size / 2)
        .clickable(WidgetActions.shufflePhoto())
        .semantics { contentDescription = scope.snapshot.string("photoShuffle") },
    contentAlignment = Alignment.Center,
  ) {
    WidgetIcon(scope, "shuffle", 13.dp, scope.colors.onChipSurface)
  }
}
