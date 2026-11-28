package com.jotsy.diary.widgets.kinds

import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.glance.GlanceModifier
import androidx.glance.action.Action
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
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.semantics.contentDescription
import androidx.glance.semantics.semantics
import androidx.glance.text.FontWeight
import androidx.glance.unit.ColorProvider
import com.jotsy.diary.widgets.JotsyGlanceWidget
import com.jotsy.diary.widgets.WidgetColors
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
import com.jotsy.diary.widgets.WidgetText
import com.jotsy.diary.widgets.WidgetWavyBar
import com.jotsy.diary.widgets.roundedBackground
import es.antonborri.home_widget.HomeWidgetGlanceWidgetReceiver
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import org.json.JSONObject

/**
 * 日记本小组件（新增，见 `Notebook.dc.html`）：
 * 只选普通、非私密、未合上的日记本；开启应用锁时显示锁定占位。
 * - 4×2：左侧 102dp 竖版书本封面（书脊 + 花朵装饰或封面图）+ 右侧名称、简介、写作目标波浪条、
 *   篇数/更新日期与“写一篇”强调色胶囊；
 * - 2×2：上方横版封面 + 右下角浮动强调色 + 圆钮 + 下方名称与写作目标或最近更新日期。
 */
class NotebookWidget : JotsyGlanceWidget(KIND, setOf(SQUARE, SQUARE_ROOMY, WIDE, WIDE_TALL)) {
  override val featureIconKey: String = "book"

  @Composable
  override fun Content(scope: WidgetScope) {
    if (scope.snapshot.redacted) {
      WidgetLocked(scope, titleKey = "notebookTitle")
      return
    }
    val list = scope.snapshot.array("notebooks")
    val wanted = scope.content.optString("notebook").ifEmpty { null }
    val node = pickNotebook(list, wanted)
    if (node == null) {
      WidgetFrame(scope, WidgetLaunch.action(scope.context, "home")) {
        WidgetEmptyState(scope, "book", scope.snapshot.string("notebookEmpty"))
      }
      return
    }
    val nb = NotebookItem.parse(scope, node)
    val showGoal = scope.content.optBoolean("goal", true)
    val showDesc = scope.content.optBoolean("desc", true)
    val open = WidgetLaunch.action(scope.context, "notebook", mapOf("id" to nb.id))
    val write = WidgetLaunch.action(scope.context, "write", mapOf("notebook" to nb.id))
    if (scope.size.width >= WIDE.width) {
      WideNotebookLayout(scope, nb, showGoal, showDesc, open, write)
    } else {
      SquareNotebookLayout(scope, nb, showGoal, open, write)
    }
  }

  private fun pickNotebook(array: org.json.JSONArray?, wantedId: String?): JSONObject? {
    if (array == null || array.length() == 0) return null
    if (wantedId != null) {
      for (i in 0 until array.length()) {
        val item = array.optJSONObject(i) ?: continue
        if (item.optString("id") == wantedId) return item
      }
    }
    return array.optJSONObject(0)
  }

  companion object {
    const val KIND = "notebook"
    val SQUARE = DpSize(110.dp, 110.dp)
    val SQUARE_ROOMY = DpSize(140.dp, 140.dp)
    val WIDE = DpSize(250.dp, 110.dp)
    val WIDE_TALL = DpSize(250.dp, 150.dp)
  }
}

class NotebookWidgetReceiver : HomeWidgetGlanceWidgetReceiver<NotebookWidget>() {
  override val glanceAppWidget = NotebookWidget()
}

private class NotebookGoalItem(
  val label: String,
  val shortLabel: String,
  val current: Int,
  val target: Int,
) {
  val fraction: Float get() = if (target <= 0) 0f else (current.toFloat() / target).coerceIn(0f, 1f)
}

private class NotebookItem(
  val id: String,
  val name: String,
  val desc: String,
  val icon: String,
  val coverPath: String?,
  val coverBg: ColorProvider,
  val coverFg: ColorProvider,
  val spineColor: ColorProvider,
  val watermarkColor: ColorProvider,
  val countLabel: String,
  val updatedText: String?,
  val lastDateText: String?,
  val goal: NotebookGoalItem?,
) {
  companion object {
    fun parse(scope: WidgetScope, node: JSONObject): NotebookItem {
      val colors = scope.colors
      val snap = scope.snapshot
      val brightness = scope.style.brightness
      val customBg =
        if (node.has("lightBg") && node.has("darkBg")) {
          WidgetColors.dayNightColor(node.optInt("lightBg"), node.optInt("darkBg"), brightness)
        } else {
          colors.tertiaryTile
        }
      val customFg =
        if (node.has("lightFg") && node.has("darkFg")) {
          WidgetColors.dayNightColor(node.optInt("lightFg"), node.optInt("darkFg"), brightness)
        } else {
          colors.onTertiaryTile
        }
      val spine =
        if (node.has("lightFg") && node.has("darkFg")) {
          WidgetColors.dayNightColor(node.optInt("lightFg"), node.optInt("darkFg"), brightness, alpha = 0.14f)
        } else {
          colors.tertiarySubtle14
        }
      val watermark =
        if (node.has("lightFg") && node.has("darkFg")) {
          WidgetColors.dayNightColor(node.optInt("lightFg"), node.optInt("darkFg"), brightness, alpha = 0.10f)
        } else {
          colors.tertiarySubtle10
        }
      val lastDate = runCatching { LocalDate.parse(node.optString("lastDate")) }.getOrNull()
      val lastLabel = node.optString("lastDateLabel").ifEmpty { null }
      val relDay =
        if (lastDate != null) {
          when (ChronoUnit.DAYS.between(lastDate, scope.today)) {
            0L -> snap.string("todoToday", lastLabel ?: "")
            1L -> snap.string("todoYesterday", lastLabel ?: "")
            else -> lastLabel ?: ""
          }
        } else {
          null
        }
      val updatedText = relDay?.takeIf { it.isNotEmpty() }?.let { snap.format("notebookUpdated", it) }
      val lastDateText = lastLabel?.let { snap.format("notebookLastDate", it) }
      val goalNode = node.optJSONObject("goal")
      val goal =
        goalNode?.let {
          NotebookGoalItem(
            label = it.optString("label"),
            shortLabel = it.optString("shortLabel"),
            current = it.optInt("current", 0),
            target = it.optInt("target", 1).coerceAtLeast(1),
          )
        }
      return NotebookItem(
        id = node.optString("id"),
        name = node.optString("name"),
        desc = node.optString("desc"),
        icon = node.optString("icon", "book"),
        coverPath = node.optString("cover").ifEmpty { null },
        coverBg = customBg,
        coverFg = customFg,
        spineColor = spine,
        watermarkColor = watermark,
        countLabel = node.optString("countLabel"),
        updatedText = updatedText,
        lastDateText = lastDateText,
        goal = goal,
      )
    }
  }
}

@Composable
private fun WideNotebookLayout(
  scope: WidgetScope,
  nb: NotebookItem,
  showGoal: Boolean,
  showDesc: Boolean,
  open: Action,
  write: Action,
) {
  val colors = scope.colors
  val coverW = 100.dp
  val coverH = (scope.size.height.value - 24f).coerceAtLeast(88f)
  val photo = nb.coverPath?.let { WidgetPhotos.load(scope.context, it, coverW.value, coverH, 16f) }

  WidgetFrame(scope, open, padding = 12.dp) {
    Row(modifier = GlanceModifier.fillMaxSize()) {
      Box(modifier = GlanceModifier.width(coverW).fillMaxHeight()) {
        if (photo != null) {
          WidgetPhoto(photo, 16.dp, GlanceModifier.fillMaxSize())
          Box(
            modifier =
              GlanceModifier.width(8.dp)
                .fillMaxHeight()
                .roundedBackground(ColorProvider(Color(0x40FFFFFF)), 4.dp),
          ) {}
        } else {
          Box(
            modifier = GlanceModifier.fillMaxSize().roundedBackground(nb.coverBg, 16.dp),
          ) {
            Box(
              modifier = GlanceModifier.width(8.dp).fillMaxHeight().roundedBackground(nb.spineColor, 4.dp),
            ) {}
            Box(
              modifier = GlanceModifier.fillMaxSize().padding(start = 6.dp),
              contentAlignment = Alignment.Center,
            ) {
              WidgetShapeBox(scope, WidgetShape.FLOWER, 58.dp, nb.coverFg) {
                WidgetIcon(scope, nb.icon, 20.dp, nb.coverBg)
              }
            }
          }
        }
      }
      Spacer(GlanceModifier.width(12.dp))
      Column(modifier = GlanceModifier.defaultWeight().fillMaxHeight()) {
        WidgetText(scope, nb.name, 16f, colors.content, FontWeight.Bold)
        if (showDesc && nb.desc.isNotEmpty()) {
          Spacer(GlanceModifier.height(2.dp))
          WidgetText(scope, nb.desc, 11.5f, colors.contentVariant)
        }
        if (showGoal && nb.goal != null) {
          Spacer(GlanceModifier.defaultWeight())
          Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            WidgetText(
              scope,
              nb.goal.label,
              11f,
              colors.contentVariant,
              FontWeight.Medium,
              modifier = GlanceModifier.defaultWeight(),
            )
            WidgetText(scope, "${nb.goal.current} / ${nb.goal.target}", 11f, colors.accent, FontWeight.Bold)
          }
          Spacer(GlanceModifier.height(3.dp))
          WidgetWavyBar(
            scope = scope,
            fraction = nb.goal.fraction,
            widthDp = (scope.size.width.value - 24f - coverW.value - 12f).coerceAtLeast(80f),
            heightDp = 10f,
          )
        }
        Spacer(GlanceModifier.defaultWeight())
        Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
          val meta = listOfNotNull(nb.countLabel.ifEmpty { null }, nb.updatedText).joinToString(" · ")
          WidgetText(scope, meta, 10.5f, colors.contentVariant, modifier = GlanceModifier.defaultWeight())
          Spacer(GlanceModifier.width(6.dp))
          Row(
            modifier =
              GlanceModifier.height(32.dp)
                .roundedBackground(colors.accent, 16.dp)
                .clickable(write)
                .padding(horizontal = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
          ) {
            WidgetIcon(scope, "plus", 11.dp, colors.onAccent)
            Spacer(GlanceModifier.width(4.dp))
            WidgetText(scope, scope.snapshot.string("writeOne"), 11.5f, colors.onAccent, FontWeight.Bold)
          }
        }
      }
    }
  }
}

@Composable
private fun SquareNotebookLayout(
  scope: WidgetScope,
  nb: NotebookItem,
  showGoal: Boolean,
  open: Action,
  write: Action,
) {
  val colors = scope.colors
  val coverW = (scope.size.width.value - 20f).coerceAtLeast(80f)
  val coverH = 72f
  val photo = nb.coverPath?.let { WidgetPhotos.load(scope.context, it, coverW, coverH, 16f) }

  WidgetFrame(scope, open, padding = 10.dp) {
    Column(modifier = GlanceModifier.fillMaxSize()) {
      Box(modifier = GlanceModifier.fillMaxWidth().height(84.dp)) {
        Box(modifier = GlanceModifier.fillMaxWidth().height(coverH.dp)) {
          if (photo != null) {
            WidgetPhoto(photo, 16.dp, GlanceModifier.fillMaxSize())
            Box(
              modifier =
                GlanceModifier.width(7.dp)
                  .fillMaxHeight()
                  .roundedBackground(ColorProvider(Color(0x40FFFFFF)), 3.5.dp),
            ) {}
          } else {
            Box(modifier = GlanceModifier.fillMaxSize().roundedBackground(nb.coverBg, 16.dp)) {
              Box(
                modifier = GlanceModifier.width(7.dp).fillMaxHeight().roundedBackground(nb.spineColor, 3.5.dp),
              ) {}
              Box(modifier = GlanceModifier.fillMaxSize().padding(2.dp), contentAlignment = Alignment.TopEnd) {
                WidgetShapeBox(scope, WidgetShape.FLOWER, 58.dp, nb.watermarkColor)
              }
              Box(
                modifier = GlanceModifier.fillMaxSize().padding(start = 14.dp, bottom = 10.dp),
                contentAlignment = Alignment.BottomStart,
              ) {
                WidgetIcon(scope, nb.icon, 20.dp, nb.coverFg)
              }
            }
          }
        }
        Box(
          modifier = GlanceModifier.fillMaxSize().padding(end = 6.dp),
          contentAlignment = Alignment.BottomEnd,
        ) {
          Box(
            modifier = GlanceModifier.size(38.dp).roundedBackground(colors.chipSurface, 19.dp),
            contentAlignment = Alignment.Center,
          ) {
            Box(
              modifier =
                GlanceModifier.size(32.dp)
                  .roundedBackground(colors.accent, 16.dp)
                  .clickable(write)
                  .semantics { contentDescription = scope.snapshot.string("writeOne") },
              contentAlignment = Alignment.Center,
            ) {
              WidgetIcon(scope, "plus", 13.dp, colors.onAccent)
            }
          }
        }
      }
      WidgetText(
        scope,
        nb.name,
        14.5f,
        colors.content,
        FontWeight.Bold,
        modifier = GlanceModifier.padding(end = 36.dp),
      )
      Spacer(GlanceModifier.defaultWeight())
      if (showGoal && nb.goal != null) {
        WidgetWavyBar(scope, nb.goal.fraction, widthDp = coverW, heightDp = 10f)
        Spacer(GlanceModifier.height(4.dp))
        Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
          WidgetText(scope, nb.goal.shortLabel, 10.5f, colors.contentVariant, modifier = GlanceModifier.defaultWeight())
          WidgetText(scope, nb.countLabel, 10.5f, colors.contentVariant)
        }
      } else {
        Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
          WidgetText(scope, nb.countLabel, 11f, colors.contentVariant)
          Spacer(GlanceModifier.defaultWeight())
          nb.lastDateText?.let { WidgetText(scope, it, 10.5f, colors.contentVariant) }
        }
      }
    }
  }
}
