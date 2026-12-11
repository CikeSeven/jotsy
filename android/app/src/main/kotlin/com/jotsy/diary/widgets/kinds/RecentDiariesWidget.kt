package com.jotsy.diary.widgets.kinds

import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.glance.ColorFilter
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.action.Action
import androidx.glance.action.clickable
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
import com.jotsy.diary.widgets.JotsyGlanceWidget
import com.jotsy.diary.widgets.WidgetActions
import com.jotsy.diary.widgets.WidgetDates
import com.jotsy.diary.widgets.WidgetEmptyState
import com.jotsy.diary.widgets.WidgetFrame
import com.jotsy.diary.widgets.WidgetIcon
import com.jotsy.diary.widgets.WidgetLaunch
import com.jotsy.diary.widgets.WidgetLocked
import com.jotsy.diary.widgets.WidgetMoodFace
import com.jotsy.diary.widgets.WidgetPhoto
import com.jotsy.diary.widgets.WidgetPhotos
import com.jotsy.diary.widgets.WidgetScope
import com.jotsy.diary.widgets.WidgetState
import com.jotsy.diary.widgets.WidgetText
import com.jotsy.diary.widgets.roundedBackground
import es.antonborri.home_widget.HomeWidgetGlanceWidgetReceiver

/**
 * 最近日记（支持 2×2 / 4×2 / 4×4）：
 * - 2×2：展示单篇日记（日期眉标、标题、两行摘要、底部页码与翻页圆钮）；
 * - 4×2：顶栏 + 2 行 44dp 列表项（有照片用缩略图，无照片用主容器日期块，元信息行附同源心情脸）；
 * - 4×4：顶栏大标题 + 34dp 强调色 + 钮；最新一篇做成带 100dp 大图的头条（左下角实色时间胶囊），
 *   下方接 2 行带缩略图 / 日期块的列表项。
 */
class RecentDiariesWidget :
  JotsyGlanceWidget(KIND, setOf(SQUARE, SQUARE_ROOMY, WIDE, WIDE_TALL, LARGE, LARGE_TALL)) {
  override val featureIconKey: String = "diary"

  @Composable
  override fun Content(scope: WidgetScope) {
    if (scope.snapshot.redacted) {
      WidgetLocked(scope, titleKey = "recentTitle")
      return
    }
    val entries = DiaryEntry.recent(scope)
    val source = scope.content.optString("source", "all")
    val title =
      scope.content.optString("title").ifEmpty {
        scope.snapshot.string(if (source == "pinned") "recentPinned" else "recentTitle")
      }
    val notebook = scope.content.optString("notebook").ifEmpty { null }
    val write = WidgetLaunch.action(scope.context, "write", mapOf("notebook" to notebook))
    if (entries.isEmpty()) {
      WidgetFrame(scope, write) {
        WidgetEmptyState(
          scope,
          "diary",
          scope.snapshot.string("recentEmpty"),
          ctaLabel = scope.snapshot.string("writeOne"),
          onCtaClick = write,
        )
      }
      return
    }
    val showPhotos = scope.content.optBoolean("photos", true)
    val showExcerpt = scope.content.optBoolean("excerpt", true)
    when {
      scope.size.height >= LARGE.height -> LargeLayout(scope, title, entries, showPhotos, showExcerpt, write)
      scope.size.width >= WIDE.width -> WideLayout(scope, title, entries, showPhotos, showExcerpt, write)
      else -> SquareLayout(scope, entries, showExcerpt)
    }
  }

  companion object {
    const val KIND = "recent_diaries"
    val SQUARE = DpSize(110.dp, 110.dp)
    val SQUARE_ROOMY = DpSize(140.dp, 140.dp)
    val WIDE = DpSize(250.dp, 110.dp)
    val LARGE = DpSize(250.dp, 250.dp)
    val WIDE_TALL = DpSize(250.dp, 150.dp)
    val LARGE_TALL = DpSize(250.dp, 320.dp)
  }
}

class RecentDiariesWidgetReceiver : HomeWidgetGlanceWidgetReceiver<RecentDiariesWidget>() {
  override val glanceAppWidget = RecentDiariesWidget()
}

@Composable
private fun SquareLayout(
  scope: WidgetScope,
  entries: List<DiaryEntry>,
  showExcerpt: Boolean,
) {
  val colors = scope.colors
  val rawIndex =
    scope.appWidgetId?.let { WidgetState.recentEntryIndex(scope.context, it, WidgetDates.key(scope.today)) } ?: 0
  val index = Math.floorMod(rawIndex, entries.size)
  val entry = entries[index]
  val open = WidgetLaunch.action(scope.context, "diary", mapOf("id" to entry.id))
  val dateEyebrow =
    listOfNotNull(entry.monthDay.ifEmpty { null }, entry.weekdayShort)
      .joinToString(" · ")
      .ifEmpty { entry.relativeDate(scope) }

  WidgetFrame(scope, open, padding = 14.dp) {
    Column(modifier = GlanceModifier.fillMaxSize()) {
      WidgetText(scope, dateEyebrow, 12f, colors.accent, FontWeight.Medium)
      Spacer(GlanceModifier.height(8.dp))
      WidgetText(scope, entry.headline(scope.snapshot), 16f, colors.content, FontWeight.Bold)
      if (showExcerpt) {
        entry.body?.let {
          Spacer(GlanceModifier.height(4.dp))
          WidgetText(scope, it, 12.5f, colors.contentVariant, maxLines = 2)
        }
      }
      Spacer(GlanceModifier.defaultWeight())
      Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        WidgetText(scope, "${index + 1} / ${entries.size}", 11f, colors.contentVariant)
        Spacer(GlanceModifier.defaultWeight())
        if (entries.size > 1) {
          MemoryCirclePagerButton(scope, "previous", WidgetActions.shiftRecentEntry(-1), "entryPrevious", size = 28.dp)
          Spacer(GlanceModifier.width(6.dp))
          MemoryCirclePagerButton(scope, "next", WidgetActions.shiftRecentEntry(1), "entryNext", size = 28.dp)
        }
      }
    }
  }
}

@Composable
private fun WideLayout(
  scope: WidgetScope,
  title: String,
  entries: List<DiaryEntry>,
  showPhotos: Boolean,
  showExcerpt: Boolean,
  write: Action,
) {
  WidgetFrame(scope, null, padding = 12.dp) {
    Column(modifier = GlanceModifier.fillMaxSize()) {
      RecentHeader(scope, title, 15f, 30.dp, write)
      Spacer(GlanceModifier.height(8.dp))
      Column(modifier = GlanceModifier.fillMaxWidth().defaultWeight()) {
        entries.take(2).forEachIndexed { idx, entry ->
          if (idx > 0) Spacer(GlanceModifier.height(8.dp))
          DiaryRow(scope, entry, showPhotos, showExcerpt)
        }
      }
    }
  }
}

@Composable
private fun LargeLayout(
  scope: WidgetScope,
  title: String,
  entries: List<DiaryEntry>,
  showPhotos: Boolean,
  showExcerpt: Boolean,
  write: Action,
) {
  val colors = scope.colors
  val first = entries.first()
  val photoW = (scope.size.width.value - 28f).coerceAtLeast(160f)
  val headlinePhoto =
    if (showPhotos && first.photo != null) {
      WidgetPhotos.load(scope.context, first.photo, photoW, 100f, 18f)
    } else {
      null
    }
  val rest = entries.drop(1).take(if (headlinePhoto != null) 2 else 4)

  WidgetFrame(scope, null, padding = 14.dp) {
    Column(modifier = GlanceModifier.fillMaxSize()) {
      RecentHeader(scope, title, 17f, 34.dp, write)
      Spacer(GlanceModifier.height(10.dp))
      Column(
        modifier =
          GlanceModifier.fillMaxWidth()
            .clickable(WidgetLaunch.action(scope.context, "diary", mapOf("id" to first.id))),
      ) {
        if (headlinePhoto != null) {
          Box(modifier = GlanceModifier.fillMaxWidth().height(98.dp)) {
            WidgetPhoto(headlinePhoto, 18.dp, GlanceModifier.fillMaxSize())
            Box(
              modifier = GlanceModifier.fillMaxSize().padding(8.dp),
              contentAlignment = Alignment.BottomStart,
            ) {
              Box(
                modifier =
                  GlanceModifier.height(22.dp)
                    .roundedBackground(colors.chipSurface, 11.dp)
                    .padding(horizontal = 9.dp),
                contentAlignment = Alignment.Center,
              ) {
                WidgetText(scope, first.relativeTime(scope), 10.5f, colors.onChipSurface, FontWeight.Medium)
              }
            }
          }
          Spacer(GlanceModifier.height(7.dp))
        }
        Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
          WidgetText(
            scope,
            first.headline(scope.snapshot),
            15f,
            colors.content,
            FontWeight.Bold,
            modifier = GlanceModifier.defaultWeight(),
          )
          first.moodBand?.let { band ->
            Spacer(GlanceModifier.width(6.dp))
            Image(
              provider = ImageProvider(WidgetMoodFace.bitmap(scope.context, WidgetMoodFace.MOODS[band], 15f)),
              contentDescription = null,
              modifier = GlanceModifier.size(15.dp),
              colorFilter = ColorFilter.tint(colors.accent),
            )
          }
        }
        if (showExcerpt) {
          first.body?.let {
            Spacer(GlanceModifier.height(2.dp))
            WidgetText(scope, it, 12f, colors.contentVariant)
          }
        }
      }
      if (rest.isNotEmpty()) {
        Spacer(GlanceModifier.height(10.dp))
        Column(modifier = GlanceModifier.fillMaxWidth().defaultWeight()) {
          rest.forEachIndexed { idx, entry ->
            if (idx > 0) Spacer(GlanceModifier.height(8.dp))
            DiaryRow(scope, entry, showPhotos, showExcerpt)
          }
        }
      }
    }
  }
}

@Composable
private fun RecentHeader(
  scope: WidgetScope,
  title: String,
  titleSize: Float,
  buttonSize: androidx.compose.ui.unit.Dp,
  write: Action,
) {
  Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
    WidgetText(
      scope,
      title,
      titleSize,
      scope.colors.content,
      FontWeight.Bold,
      modifier = GlanceModifier.defaultWeight(),
    )
    Box(
      modifier =
        GlanceModifier.size(buttonSize)
          .roundedBackground(scope.colors.accent, buttonSize / 2)
          .clickable(write)
          .semantics { contentDescription = scope.snapshot.string("writeOne") },
      contentAlignment = Alignment.Center,
    ) {
      WidgetIcon(scope, "plus", 13.dp, scope.colors.onAccent)
    }
  }
}

@Composable
private fun DiaryRow(
  scope: WidgetScope,
  entry: DiaryEntry,
  showPhotos: Boolean,
  showExcerpt: Boolean,
) {
  val colors = scope.colors
  val thumb =
    if (showPhotos && entry.photo != null) {
      WidgetPhotos.load(scope.context, entry.photo, 44f, 44f, 14f)
    } else {
      null
    }
  Row(
    modifier =
      GlanceModifier.fillMaxWidth()
        .height(44.dp)
        .clickable(WidgetLaunch.action(scope.context, "diary", mapOf("id" to entry.id))),
    verticalAlignment = Alignment.CenterVertically,
  ) {
    if (thumb != null) {
      WidgetPhoto(thumb, 14.dp, GlanceModifier.size(44.dp))
    } else {
      Column(
        modifier = GlanceModifier.size(44.dp).roundedBackground(colors.primaryTile, 14.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalAlignment = Alignment.CenterVertically,
      ) {
        WidgetText(scope, entry.day.toString(), 16f, colors.onPrimaryTile, FontWeight.Bold)
        WidgetText(scope, entry.month, 9.5f, colors.onPrimaryTile, FontWeight.Medium)
      }
    }
    Spacer(GlanceModifier.width(10.dp))
    Column(modifier = GlanceModifier.defaultWeight()) {
      WidgetText(scope, entry.headline(scope.snapshot), 13.5f, colors.content, FontWeight.Bold)
      Spacer(GlanceModifier.height(2.dp))
      Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        WidgetText(scope, entry.relativeDate(scope), 11.5f, colors.contentVariant)
        entry.moodBand?.let { band ->
          Spacer(GlanceModifier.width(5.dp))
          Image(
            provider = ImageProvider(WidgetMoodFace.bitmap(scope.context, WidgetMoodFace.MOODS[band], 12f)),
            contentDescription = null,
            modifier = GlanceModifier.size(12.dp),
            colorFilter = ColorFilter.tint(colors.contentVariant),
          )
        }
        if (showExcerpt) {
          entry.body?.let { body ->
            Spacer(GlanceModifier.width(6.dp))
            WidgetText(scope, body, 11.5f, colors.contentVariant, modifier = GlanceModifier.defaultWeight())
          }
        }
      }
    }
  }
}
