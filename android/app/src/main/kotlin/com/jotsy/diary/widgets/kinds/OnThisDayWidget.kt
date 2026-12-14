package com.jotsy.diary.widgets.kinds

import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.glance.GlanceModifier
import androidx.glance.action.Action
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
import com.jotsy.diary.widgets.JotsyGlanceWidget
import com.jotsy.diary.widgets.WidgetActions
import com.jotsy.diary.widgets.WidgetDates
import com.jotsy.diary.widgets.WidgetEmptyState
import com.jotsy.diary.widgets.WidgetFrame
import com.jotsy.diary.widgets.WidgetIcon
import com.jotsy.diary.widgets.WidgetLaunch
import com.jotsy.diary.widgets.WidgetLocked
import com.jotsy.diary.widgets.WidgetPhoto
import com.jotsy.diary.widgets.WidgetPhotos
import com.jotsy.diary.widgets.WidgetScope
import com.jotsy.diary.widgets.WidgetShape
import com.jotsy.diary.widgets.WidgetShapeBox
import com.jotsy.diary.widgets.WidgetShapedPhoto
import com.jotsy.diary.widgets.WidgetState
import com.jotsy.diary.widgets.WidgetText
import com.jotsy.diary.widgets.roundedBackground
import es.antonborri.home_widget.HomeWidgetGlanceWidgetReceiver

/**
 * 那年今日（支持 2×1 / 2×2 / 4×2 / 4×4）：
 * - 2×1：胶囊，左侧 50×58dp 拱形照片（无图时四瓣饼干引号）+ 右侧“几年前”眉标与标题；
 * - 2×2 带照片：顶部拱形照片配左下角实色胶囊（“1 年前”）+ 下方标题与日期；
 * - 4×2 带照片：左侧 134dp 四叶草裁切照片 + 右侧主容器年份胶囊、标题、两行摘要、拉长圆点页码与翻页圆钮；
 * - 只有文字：四瓣饼干第三容器引号徽章起头，正文放大至三行；
 * - 4×4：大图 + 年份胶囊 + 标题、摘要与翻页。
 */
class OnThisDayWidget :
  JotsyGlanceWidget(KIND, setOf(ROW, SQUARE, SQUARE_ROOMY, WIDE, WIDE_TALL, LARGE, LARGE_TALL)) {
  override val featureIconKey: String = "memory"

  @Composable
  override fun Content(scope: WidgetScope) {
    if (scope.snapshot.redacted) {
      WidgetLocked(scope, titleKey = "onThisDayTitle")
      return
    }
    val entries = DiaryEntry.onThisDay(scope)
    if (entries == null || entries.isEmpty()) {
      val write = WidgetLaunch.action(scope.context, "write")
      WidgetFrame(scope, write) {
        WidgetEmptyState(
          scope,
          "memory",
          scope.snapshot.string("onThisDayEmpty"),
          ctaLabel = scope.snapshot.string("writeOne"),
          onCtaClick = write,
        )
      }
      return
    }
    val rawIndex =
      scope.appWidgetId?.let { WidgetState.entryIndex(scope.context, it, WidgetDates.key(scope.today)) } ?: 0
    val index = Math.floorMod(rawIndex, entries.size)
    val entry = entries[index]
    val page = MemoryPage(index, entries.size)
    val open = WidgetLaunch.action(scope.context, "diary", mapOf("id" to entry.id))
    val wantPhoto = scope.content.optBoolean("photo", true) && entry.photo != null
    val showExcerpt = scope.content.optBoolean("excerpt", true)

    when {
      scope.size.height < SQUARE.height -> RowLayout(scope, entry, open, wantPhoto)
      scope.size.height >= LARGE.height -> LargeLayout(scope, entry, page, open, wantPhoto, showExcerpt)
      scope.size.width >= WIDE.width -> WideLayout(scope, entry, page, open, wantPhoto, showExcerpt)
      else -> SquareLayout(scope, entry, open, wantPhoto, showExcerpt)
    }
  }

  companion object {
    const val KIND = "on_this_day"
    val ROW = DpSize(110.dp, 40.dp)
    val SQUARE = DpSize(110.dp, 110.dp)
    val WIDE = DpSize(250.dp, 110.dp)
    val LARGE = DpSize(250.dp, 250.dp)
    val SQUARE_ROOMY = DpSize(140.dp, 140.dp)
    val WIDE_TALL = DpSize(250.dp, 150.dp)
    val LARGE_TALL = DpSize(250.dp, 320.dp)
  }
}

class OnThisDayWidgetReceiver : HomeWidgetGlanceWidgetReceiver<OnThisDayWidget>() {
  override val glanceAppWidget = OnThisDayWidget()
}

@Composable
private fun RowLayout(
  scope: WidgetScope,
  entry: DiaryEntry,
  open: Action,
  wantPhoto: Boolean,
) {
  val colors = scope.colors
  val archPhoto =
    if (wantPhoto) {
      entry.photo?.let { WidgetPhotos.loadArch(scope.context, it, 50f, 58f, 12f) }
    } else {
      null
    }
  WidgetFrame(scope, open, padding = 10.dp) {
    Row(modifier = GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
      if (archPhoto != null) {
        WidgetShapedPhoto(archPhoto, GlanceModifier.width(50.dp).height(58.dp))
      } else {
        WidgetShapeBox(scope, WidgetShape.COOKIE4, 48.dp, colors.tertiaryTile) {
          WidgetIcon(scope, "quoteLeft", 16.dp, colors.onTertiaryTile)
        }
      }
      Spacer(GlanceModifier.width(10.dp))
      Column(modifier = GlanceModifier.defaultWeight()) {
        WidgetText(
          scope,
          entry.label ?: scope.snapshot.string("onThisDayTitle"),
          11f,
          colors.accent,
          FontWeight.Medium,
        )
        Spacer(GlanceModifier.height(2.dp))
        WidgetText(scope, entry.headline(scope.snapshot), 14f, colors.content, FontWeight.Bold)
      }
    }
  }
}

@Composable
private fun WideLayout(
  scope: WidgetScope,
  entry: DiaryEntry,
  page: MemoryPage,
  open: Action,
  wantPhoto: Boolean,
  showExcerpt: Boolean,
) {
  val colors = scope.colors
  val cloverSize = (scope.size.height.value - 24f).coerceIn(96f, 134f)
  val shapedPhoto =
    if (wantPhoto) {
      entry.photo?.let { WidgetPhotos.loadShaped(scope.context, it, cloverSize, WidgetShape.CLOVER4) }
    } else {
      null
    }
  if (shapedPhoto != null) {
    WidgetFrame(scope, open, padding = 12.dp) {
      Row(modifier = GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
        WidgetShapedPhoto(shapedPhoto, GlanceModifier.size(cloverSize.dp))
        Spacer(GlanceModifier.width(12.dp))
        Column(modifier = GlanceModifier.defaultWeight().fillMaxHeight()) {
          MemoryYearChip(scope, entry.label ?: scope.snapshot.string("onThisDayTitle"))
          Spacer(GlanceModifier.height(6.dp))
          WidgetText(scope, entry.headline(scope.snapshot), 16f, colors.content, FontWeight.Bold)
          if (showExcerpt) {
            entry.body?.let {
              Spacer(GlanceModifier.height(3.dp))
              WidgetText(scope, it, 12f, colors.contentVariant, maxLines = 2)
            }
          }
          Spacer(GlanceModifier.defaultWeight())
          if (page.count > 1) {
            MemoryPagerFooter(scope, page)
          } else {
            WidgetText(scope, entry.date, 11f, colors.contentVariant)
          }
        }
      }
    }
  } else {
    WidgetFrame(scope, open, padding = 14.dp) {
      Column(modifier = GlanceModifier.fillMaxSize()) {
        Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
          WidgetShapeBox(scope, WidgetShape.COOKIE4, 38.dp, colors.tertiaryTile) {
            WidgetIcon(scope, "quoteLeft", 15.dp, colors.onTertiaryTile)
          }
          Spacer(GlanceModifier.width(10.dp))
          Column(modifier = GlanceModifier.defaultWeight()) {
            WidgetText(
              scope,
              entry.label ?: scope.snapshot.string("onThisDayTitle"),
              11.5f,
              colors.accent,
              FontWeight.Medium,
            )
            WidgetText(scope, entry.headline(scope.snapshot), 15.5f, colors.content, FontWeight.Bold)
          }
          if (page.count > 1) {
            Spacer(GlanceModifier.width(8.dp))
            MemoryCirclePagerButton(scope, "next", WidgetActions.shiftEntry(1), "entryNext")
          }
        }
        Spacer(GlanceModifier.height(10.dp))
        val text = (if (showExcerpt) entry.body else null) ?: entry.headline(scope.snapshot)
        WidgetText(scope, text, 13f, colors.content, maxLines = 3)
        Spacer(GlanceModifier.defaultWeight())
        WidgetText(scope, entry.date, 11f, colors.contentVariant)
      }
    }
  }
}

@Composable
private fun SquareLayout(
  scope: WidgetScope,
  entry: DiaryEntry,
  open: Action,
  wantPhoto: Boolean,
  showExcerpt: Boolean,
) {
  val colors = scope.colors
  val archW = (scope.size.width.value - 20f).coerceAtLeast(80f)
  val archH = (scope.size.height.value - 62f).coerceIn(58f, 98f)
  val archPhoto =
    if (wantPhoto) {
      entry.photo?.let { WidgetPhotos.loadArch(scope.context, it, archW, archH, 14f) }
    } else {
      null
    }
  if (archPhoto != null) {
    WidgetFrame(scope, open, padding = 10.dp) {
      Column(modifier = GlanceModifier.fillMaxSize()) {
        Box(modifier = GlanceModifier.fillMaxWidth().height(archH.dp)) {
          WidgetShapedPhoto(archPhoto, GlanceModifier.fillMaxSize())
          Box(
            modifier = GlanceModifier.fillMaxSize().padding(6.dp),
            contentAlignment = Alignment.BottomStart,
          ) {
            Box(
              modifier =
                GlanceModifier.height(20.dp)
                  .roundedBackground(colors.chipSurface, 10.dp)
                  .padding(horizontal = 7.dp),
              contentAlignment = Alignment.Center,
            ) {
              WidgetText(
                scope,
                entry.shortLabel ?: entry.label ?: scope.snapshot.string("onThisDayTitle"),
                10f,
                colors.onChipSurface,
                FontWeight.Bold,
              )
            }
          }
        }
        Spacer(GlanceModifier.height(6.dp))
        WidgetText(scope, entry.headline(scope.snapshot), 13f, colors.content, FontWeight.Bold)
        Spacer(GlanceModifier.height(1.dp))
        WidgetText(scope, entry.date, 10.5f, colors.contentVariant)
      }
    }
  } else {
    WidgetFrame(scope, open, padding = 12.dp) {
      Column(modifier = GlanceModifier.fillMaxSize()) {
        WidgetShapeBox(scope, WidgetShape.COOKIE4, 34.dp, colors.tertiaryTile) {
          WidgetIcon(scope, "quoteLeft", 13.dp, colors.onTertiaryTile)
        }
        Spacer(GlanceModifier.height(8.dp))
        val text = (if (showExcerpt) entry.body else null) ?: entry.headline(scope.snapshot)
        WidgetText(scope, text, 12.5f, colors.content, maxLines = 3)
        Spacer(GlanceModifier.defaultWeight())
        val footer = listOfNotNull(entry.shortLabel ?: entry.label, entry.title.ifEmpty { null }).joinToString(" · ")
        WidgetText(scope, footer, 11f, colors.accent, FontWeight.Medium)
      }
    }
  }
}

@Composable
private fun LargeLayout(
  scope: WidgetScope,
  entry: DiaryEntry,
  page: MemoryPage,
  open: Action,
  wantPhoto: Boolean,
  showExcerpt: Boolean,
) {
  val colors = scope.colors
  val photoW = (scope.size.width.value - 24f).coerceAtLeast(120f)
  val photoH = (scope.size.height.value * 0.50f).coerceIn(110f, 166.dp.value)
  val photo =
    if (wantPhoto) {
      entry.photo?.let { WidgetPhotos.load(scope.context, it, photoW, photoH, 18f) }
    } else {
      null
    }
  WidgetFrame(scope, open, padding = 12.dp) {
    Column(modifier = GlanceModifier.fillMaxSize()) {
      if (photo != null) {
        Box(modifier = GlanceModifier.fillMaxWidth().height(photoH.dp)) {
          WidgetPhoto(photo, 18.dp, GlanceModifier.fillMaxSize())
          Box(
            modifier = GlanceModifier.fillMaxSize().padding(10.dp),
            contentAlignment = Alignment.BottomStart,
          ) {
            Box(
              modifier =
                GlanceModifier.height(24.dp)
                  .roundedBackground(colors.chipSurface, 12.dp)
                  .padding(horizontal = 10.dp),
              contentAlignment = Alignment.Center,
            ) {
              WidgetText(
                scope,
                entry.label ?: scope.snapshot.string("onThisDayTitle"),
                11f,
                colors.onChipSurface,
                FontWeight.Bold,
              )
            }
          }
        }
        Spacer(GlanceModifier.height(10.dp))
        WidgetText(scope, entry.headline(scope.snapshot), 17f, colors.content, FontWeight.Bold)
        if (showExcerpt) {
          entry.body?.let {
            Spacer(GlanceModifier.height(4.dp))
            WidgetText(scope, it, 12.5f, colors.contentVariant, maxLines = 2)
          }
        }
      } else {
        Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
          WidgetShapeBox(scope, WidgetShape.COOKIE4, 44.dp, colors.tertiaryTile) {
            WidgetIcon(scope, "quoteLeft", 17.dp, colors.onTertiaryTile)
          }
          Spacer(GlanceModifier.width(12.dp))
          Column(modifier = GlanceModifier.defaultWeight()) {
            MemoryYearChip(scope, entry.label ?: scope.snapshot.string("onThisDayTitle"))
            Spacer(GlanceModifier.height(4.dp))
            WidgetText(scope, entry.date, 11.5f, colors.contentVariant)
          }
        }
        Spacer(GlanceModifier.height(14.dp))
        WidgetText(scope, entry.headline(scope.snapshot), 18f, colors.content, FontWeight.Bold, maxLines = 2)
        if (showExcerpt) {
          entry.body?.let {
            Spacer(GlanceModifier.height(8.dp))
            WidgetText(scope, it, 13.5f, colors.contentVariant, maxLines = 5)
          }
        }
      }
      Spacer(GlanceModifier.defaultWeight())
      if (page.count > 1) {
        MemoryPagerFooter(scope, page, showPrevious = true)
      } else {
        WidgetText(scope, entry.date, 11.5f, colors.contentVariant)
      }
    }
  }
}
