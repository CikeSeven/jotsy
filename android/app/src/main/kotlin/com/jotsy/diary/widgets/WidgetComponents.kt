package com.jotsy.diary.widgets

import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import android.os.Build
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.ColorFilter
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.action.Action
import androidx.glance.action.clickable
import androidx.glance.appwidget.appWidgetBackground
import androidx.glance.appwidget.cornerRadius
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.ContentScale
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextAlign
import androidx.glance.text.TextDecoration
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import com.jotsy.diary.MainActivity
import es.antonborri.home_widget.actionStartActivity
import java.time.LocalDate
import java.util.Locale

private val FALLBACK_WRITE_ICON =
  WidgetIconRef("packages/font_awesome_flutter/FontAwesomeSolid", 0xf5ad)
private val FALLBACK_LOCK_ICON =
  WidgetIconRef("packages/font_awesome_flutter/FontAwesomeSolid", 0xf023)

/**
 * 小组件的外框：整块底色（透明底时没有）、外圆角（一行自动胶囊）、内边距，点按打开 [onClick]。
 * 标了 [appWidgetBackground]，Android 12+ 的启动器据此做展开动画与圆角裁切。
 */
@Composable
fun WidgetFrame(
  scope: WidgetScope,
  onClick: Action?,
  padding: Dp = scope.metrics.padding,
  content: @Composable () -> Unit,
) {
  var modifier = GlanceModifier.fillMaxSize().appWidgetBackground()
  val radius = scope.metrics.frameRadius(scope.size)
  scope.colors.background?.let { modifier = modifier.roundedBackground(it, radius) }
  if (onClick != null) modifier = modifier.clickable(onClick)
  Box(modifier = modifier.padding(padding)) { content() }
}

/** 一个 FontAwesome 图标（按 [tint] 着色）；字形读不到时留出同样大小的空位。 */
@Composable
fun WidgetIcon(scope: WidgetScope, key: String, size: Dp, tint: ColorProvider) {
  val ref =
    scope.snapshot.icon(key)
      ?: when (key) {
        "write" -> FALLBACK_WRITE_ICON
        "lock" -> FALLBACK_LOCK_ICON
        else -> null
      }
  val bitmap = WidgetGlyphs.icon(scope.context, ref, size.value)
  if (bitmap == null) {
    Spacer(GlanceModifier.size(size))
    return
  }
  Image(
    provider = ImageProvider(bitmap),
    contentDescription = null,
    modifier = GlanceModifier.size(size),
    colorFilter = ColorFilter.tint(tint),
  )
}

/**
 * 展示文字（大号日期数字等）：应用的展示字体（HarmonyOS Sans 粗体），画成位图后着色。
 * [maxWidth] 为这行最多能占的宽度，放不下时省略号截断。
 */
@Composable
fun DisplayText(
  scope: WidgetScope,
  text: String,
  sizeSp: Float,
  color: ColorProvider,
  maxWidth: Dp,
  weight: Int = 700,
) {
  val bitmap =
    WidgetGlyphs.text(
      scope.context,
      scope.snapshot.displayFont,
      text,
      scope.metrics.sp(sizeSp),
      weight,
      maxWidth.value,
    )
  Image(
    provider = ImageProvider(bitmap),
    contentDescription = text,
    colorFilter = ColorFilter.tint(color),
  )
}

/** 系统字体的一行或多行文字，字号按外观的文字缩放换算。 */
@Composable
fun WidgetText(
  scope: WidgetScope,
  text: String,
  sizeSp: Float,
  color: ColorProvider,
  weight: FontWeight = FontWeight.Normal,
  maxLines: Int = 1,
  modifier: GlanceModifier = GlanceModifier,
  align: TextAlign? = null,
  strikeThrough: Boolean = false,
) {
  Text(
    text = text,
    modifier = modifier,
    maxLines = maxLines,
    style =
      TextStyle(
        color = color,
        fontSize = scope.metrics.sp(sizeSp).sp,
        fontWeight = weight,
        textAlign = align,
        textDecoration = if (strikeThrough) TextDecoration.LineThrough else TextDecoration.None,
      ),
  )
}

/** 还没有快照（首次安装 / 未打开过应用）：九瓣饼干强调色徽章 + 钢笔图标 + 提示文案。 */
@Composable
fun WidgetSetupMessage(scope: WidgetScope, message: String) {
  val tiny = scope.size.width < 110.dp && scope.size.height < 110.dp
  val compact = scope.size.height < 110.dp
  WidgetFrame(
    scope,
    WidgetLaunch.action(scope.context, "home"),
    padding = if (tiny) 6.dp else if (compact) 10.dp else scope.metrics.padding,
  ) {
    when {
      tiny ->
        Box(modifier = GlanceModifier.fillMaxSize(), contentAlignment = Alignment.Center) {
          WidgetShapeBox(scope, WidgetShape.COOKIE9, 48.dp, scope.colors.accent) {
            WidgetIcon(scope, "write", 18.dp, scope.colors.onAccent)
          }
        }
      compact ->
        Row(
          modifier = GlanceModifier.fillMaxSize(),
          verticalAlignment = Alignment.CenterVertically,
          horizontalAlignment = Alignment.CenterHorizontally,
        ) {
          WidgetShapeBox(scope, WidgetShape.COOKIE9, 44.dp, scope.colors.accent) {
            WidgetIcon(scope, "write", 16.dp, scope.colors.onAccent)
          }
          Spacer(GlanceModifier.width(10.dp))
          WidgetText(
            scope,
            message,
            12.5f,
            scope.colors.content,
            FontWeight.Medium,
            maxLines = 2,
            modifier = GlanceModifier.defaultWeight(),
          )
        }
      else ->
        Column(
          modifier = GlanceModifier.fillMaxSize(),
          horizontalAlignment = Alignment.CenterHorizontally,
          verticalAlignment = Alignment.CenterVertically,
        ) {
          WidgetShapeBox(scope, WidgetShape.COOKIE9, 56.dp, scope.colors.accent) {
            WidgetIcon(scope, "write", 18.dp, scope.colors.onAccent)
          }
          Spacer(GlanceModifier.height(10.dp))
          WidgetText(
            scope,
            message,
            12f,
            scope.colors.content,
            FontWeight.Medium,
            maxLines = 2,
            align = TextAlign.Center,
          )
        }
    }
  }
}

/** 所需功能在功能管理里已关闭：1×1 居中图标、2×1/4×1 横排、2×2+ 竖排。 */
@Composable
fun WidgetDisabledMessage(scope: WidgetScope, message: String, iconKey: String = "grid") {
  val tiny = scope.size.width < 110.dp && scope.size.height < 110.dp
  val compact = scope.size.height < 110.dp
  WidgetFrame(
    scope,
    WidgetLaunch.action(scope.context, "home"),
    padding = if (tiny) 6.dp else if (compact) 10.dp else scope.metrics.padding,
  ) {
    when {
      tiny ->
        Box(modifier = GlanceModifier.fillMaxSize(), contentAlignment = Alignment.Center) {
          Box(
            modifier = GlanceModifier.size(48.dp).roundedBackground(scope.colors.neutralTile, 24.dp),
            contentAlignment = Alignment.Center,
          ) {
            WidgetIcon(scope, iconKey, 18.dp, scope.colors.contentVariant)
          }
        }
      compact ->
        Row(
          modifier = GlanceModifier.fillMaxSize(),
          verticalAlignment = Alignment.CenterVertically,
        ) {
          Box(
            modifier = GlanceModifier.size(40.dp).roundedBackground(scope.colors.neutralTile, 20.dp),
            contentAlignment = Alignment.Center,
          ) {
            WidgetIcon(scope, iconKey, 15.dp, scope.colors.contentVariant)
          }
          Spacer(GlanceModifier.width(8.dp))
          WidgetText(
            scope,
            message,
            11.5f,
            scope.colors.contentVariant,
            maxLines = 2,
            modifier = GlanceModifier.defaultWeight(),
          )
        }
      else ->
        Column(
          modifier = GlanceModifier.fillMaxSize(),
          horizontalAlignment = Alignment.CenterHorizontally,
          verticalAlignment = Alignment.CenterVertically,
        ) {
          Box(
            modifier = GlanceModifier.size(52.dp).roundedBackground(scope.colors.neutralTile, 26.dp),
            contentAlignment = Alignment.Center,
          ) {
            WidgetIcon(scope, iconKey, 18.dp, scope.colors.contentVariant)
          }
          Spacer(GlanceModifier.height(10.dp))
          WidgetText(
            scope,
            message,
            12f,
            scope.colors.contentVariant,
            maxLines = 2,
            align = TextAlign.Center,
          )
        }
    }
  }
}

/** 通用文案占位（兼容保留）。 */
@Composable
fun WidgetMessage(scope: WidgetScope, message: String) = WidgetSetupMessage(scope, message)

/**
 * 锁定占位（开启应用锁时，涉及日记内容 / 日记本的小组件，见 `Styles.dc.html`）：
 * - 1×1：居中九瓣饼干 + 锁图标；
 * - 2×1 / 4×1（高 < 110dp）：横排 48dp 九瓣饼干锁 +“已锁定”+“点按解锁”；
 * - 4×2 / 4×4（宽 ≥ 230dp）：左右横排，左 84dp 饼干锁、右种类眉标 +“已锁定”+ 详细说明；
 * - 2×2：居中 56dp 饼干锁 +“已锁定”+“点按解锁”。
 */
@Composable
fun WidgetLocked(scope: WidgetScope, titleKey: String? = null) {
  val colors = scope.colors
  val snap = scope.snapshot
  val tiny = scope.size.width < 110.dp && scope.size.height < 110.dp
  val row = scope.size.height < 110.dp && !tiny
  val wide = scope.size.width >= 230.dp && scope.size.height >= 110.dp
  WidgetFrame(
    scope,
    WidgetLaunch.action(scope.context, "home"),
    padding =
      when {
        tiny -> 8.dp
        row -> 10.dp
        wide -> 20.dp
        else -> scope.metrics.padding
      },
  ) {
    when {
      tiny ->
        Box(modifier = GlanceModifier.fillMaxSize(), contentAlignment = Alignment.Center) {
          WidgetShapeBox(scope, WidgetShape.COOKIE9, 56.dp, colors.primaryTile) {
            WidgetIcon(scope, "lock", 18.dp, colors.onPrimaryTile)
          }
        }
      row ->
        Row(
          modifier = GlanceModifier.fillMaxSize(),
          verticalAlignment = Alignment.CenterVertically,
        ) {
          WidgetShapeBox(scope, WidgetShape.COOKIE9, 48.dp, colors.primaryTile) {
            WidgetIcon(scope, "lock", 16.dp, colors.onPrimaryTile)
          }
          Spacer(GlanceModifier.width(10.dp))
          Column(modifier = GlanceModifier.defaultWeight()) {
            WidgetText(scope, snap.string("locked"), 14f, colors.content, FontWeight.Bold)
            Spacer(GlanceModifier.height(2.dp))
            WidgetText(scope, snap.string("lockedHint"), 11f, colors.contentVariant)
          }
        }
      wide ->
        Row(
          modifier = GlanceModifier.fillMaxSize(),
          verticalAlignment = Alignment.CenterVertically,
        ) {
          WidgetShapeBox(scope, WidgetShape.COOKIE9, 84.dp, colors.primaryTile) {
            WidgetIcon(scope, "lock", 26.dp, colors.onPrimaryTile)
          }
          Spacer(GlanceModifier.width(16.dp))
          Column(modifier = GlanceModifier.defaultWeight()) {
            val eyebrow = titleKey?.let { snap.string(it) }.orEmpty()
            if (eyebrow.isNotEmpty()) {
              WidgetText(scope, eyebrow, 12.5f, colors.accent, FontWeight.Medium)
              Spacer(GlanceModifier.height(3.dp))
            }
            WidgetText(scope, snap.string("locked"), 17f, colors.content, FontWeight.Bold)
            Spacer(GlanceModifier.height(4.dp))
            WidgetText(
              scope,
              snap.string("lockedDetail", snap.string("lockedHint")),
              12f,
              colors.contentVariant,
              maxLines = 2,
            )
          }
        }
      else ->
        Column(
          modifier = GlanceModifier.fillMaxSize(),
          horizontalAlignment = Alignment.CenterHorizontally,
          verticalAlignment = Alignment.CenterVertically,
        ) {
          WidgetShapeBox(scope, WidgetShape.COOKIE9, 56.dp, colors.primaryTile) {
            WidgetIcon(scope, "lock", 18.dp, colors.onPrimaryTile)
          }
          Spacer(GlanceModifier.height(10.dp))
          WidgetText(scope, snap.string("locked"), 14f, colors.content, FontWeight.Bold)
          Spacer(GlanceModifier.height(3.dp))
          WidgetText(scope, snap.string("lockedHint"), 11.5f, colors.contentVariant)
        }
    }
  }
}

/** 空状态占位（见 `Styles.dc.html`）：1×1 居中图标、单行横排、多行竖排 + 可选强调色胶囊按钮。 */
@Composable
fun WidgetEmptyState(
  scope: WidgetScope,
  iconKey: String,
  message: String,
  ctaLabel: String? = null,
  onCtaClick: Action? = null,
) {
  val colors = scope.colors
  val tiny = scope.size.width < 110.dp && scope.size.height < 110.dp
  val compact = scope.size.height < 110.dp
  if (tiny) {
    Box(modifier = GlanceModifier.fillMaxSize(), contentAlignment = Alignment.Center) {
      WidgetShapeBox(scope, WidgetShape.FLOWER, 48.dp, colors.tertiaryTile) {
        WidgetIcon(scope, iconKey, 18.dp, colors.onTertiaryTile)
      }
    }
  } else if (compact) {
    Row(
      modifier = GlanceModifier.fillMaxSize(),
      verticalAlignment = Alignment.CenterVertically,
      horizontalAlignment = Alignment.CenterHorizontally,
    ) {
      WidgetShapeBox(scope, WidgetShape.FLOWER, 42.dp, colors.tertiaryTile) {
        WidgetIcon(scope, iconKey, 15.dp, colors.onTertiaryTile)
      }
      Spacer(GlanceModifier.width(10.dp))
      WidgetText(
        scope,
        message,
        12f,
        colors.contentVariant,
        maxLines = 2,
        modifier = GlanceModifier.defaultWeight(),
      )
    }
  } else {
    Column(
      modifier = GlanceModifier.fillMaxSize(),
      horizontalAlignment = Alignment.CenterHorizontally,
      verticalAlignment = Alignment.CenterVertically,
    ) {
      WidgetShapeBox(scope, WidgetShape.FLOWER, 54.dp, colors.tertiaryTile) {
        WidgetIcon(scope, iconKey, 18.dp, colors.onTertiaryTile)
      }
      Spacer(GlanceModifier.height(8.dp))
      WidgetText(
        scope,
        message,
        11.5f,
        colors.contentVariant,
        maxLines = 2,
        align = TextAlign.Center,
      )
      if (ctaLabel != null && onCtaClick != null) {
        Spacer(GlanceModifier.height(10.dp))
        WidgetPillButton(scope, ctaLabel, onCtaClick)
      }
    }
  }
}

/** 强调色的小胶囊按钮（空状态里的“写一篇”、日记本“写一篇”等）。 */
@Composable
fun WidgetPillButton(
  scope: WidgetScope,
  label: String,
  onClick: Action,
  height: Dp = 28.dp,
  horizontalPadding: Dp = 14.dp,
) {
  Box(
    modifier =
      GlanceModifier.height(height)
        .roundedBackground(scope.colors.accent, height / 2)
        .clickable(onClick)
        .padding(horizontal = horizontalPadding),
    contentAlignment = Alignment.Center,
  ) {
    WidgetText(scope, label, 12f, scope.colors.onAccent, FontWeight.Medium)
  }
}

/**
 * 日记照片（位图由 [WidgetPhotos.load] 按区域的比例裁好）铺满 [modifier] 给的区域。
 * Android 12+ 由 `cornerRadius` 裁出 [radius] 的圆角；更早的系统圆角已画在位图里。
 */
@Composable
fun WidgetPhoto(bitmap: Bitmap, radius: Dp, modifier: GlanceModifier) {
  val modern = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S
  Image(
    provider = ImageProvider(bitmap),
    contentDescription = null,
    modifier = if (modern) modifier.cornerRadius(radius) else modifier,
    contentScale = if (modern) ContentScale.Crop else ContentScale.FillBounds,
  )
}

/** 已按标志形状或拱形裁切好的照片位图（不重复套圆角，直接按原轮廓铺满）。 */
@Composable
fun WidgetShapedPhoto(bitmap: Bitmap, modifier: GlanceModifier) {
  Image(
    provider = ImageProvider(bitmap),
    contentDescription = null,
    modifier = modifier,
    contentScale = ContentScale.FillBounds,
  )
}

/** 点小组件打开应用的链接（`jotsy://widget/<目标>`，Dart `HomeWidgetLaunch.parse`）。 */
object WidgetLaunch {
  fun uri(target: String, params: Map<String, String?> = emptyMap()): Uri {
    val builder = Uri.Builder().scheme("jotsy").authority("widget").appendPath(target)
    params.forEach { (key, value) -> if (value != null) builder.appendQueryParameter(key, value) }
    return builder.build()
  }

  fun action(context: Context, uri: Uri): Action =
    actionStartActivity<MainActivity>(context, uri)

  fun action(context: Context, target: String, params: Map<String, String?> = emptyMap()): Action =
    action(context, uri(target, params))
}

/** 日期键（`YYYY-MM-DD`，与 Dart `homeWidgetDayKey` 同口径）。 */
object WidgetDates {
  // Locale.ROOT：有的系统语言（阿拉伯语等）的默认数字不是 0-9。
  fun key(day: LocalDate): String =
    String.format(Locale.ROOT, "%04d-%02d-%02d", day.year, day.monthValue, day.dayOfMonth)
}
