package com.jotsy.diary.widgets

import android.content.Context
import android.os.Build
import androidx.compose.ui.graphics.Color
import androidx.glance.color.ColorProvider
import androidx.glance.unit.ColorProvider
import org.json.JSONObject

/** 一个配色的明暗两套色槽（色槽名 → ARGB），见 home_widget_palette.dart。 */
class WidgetPalettePair(val light: Map<String, Int>, val dark: Map<String, Int>) {
  companion object {
    fun parse(node: JSONObject): WidgetPalettePair? {
      val light = roles(node.optJSONObject("light")) ?: return null
      val dark = roles(node.optJSONObject("dark")) ?: return null
      return WidgetPalettePair(light, dark)
    }

    private fun roles(node: JSONObject?): Map<String, Int>? {
      if (node == null) return null
      val map = HashMap<String, Int>()
      node.keys().forEach { key ->
        val value = node.optLong(key, Long.MIN_VALUE)
        if (value != Long.MIN_VALUE) map[key] = value.toInt()
      }
      return map.ifEmpty { null }
    }

    /**
     * 快照还没到时的兜底：应用默认主题色（海盐蓝）的完整 Material 3 色槽，与启动画面同一套。
     */
    val FALLBACK =
      WidgetPalettePair(
        light =
          mapOf(
            "primary" to 0xFF1E6586.toInt(),
            "onPrimary" to 0xFFFFFFFF.toInt(),
            "primaryContainer" to 0xFFC3E8FF.toInt(),
            "onPrimaryContainer" to 0xFF001E2C.toInt(),
            "secondary" to 0xFF4E616D.toInt(),
            "onSecondary" to 0xFFFFFFFF.toInt(),
            "secondaryContainer" to 0xFFD1E5F4.toInt(),
            "onSecondaryContainer" to 0xFF0A1E28.toInt(),
            "tertiary" to 0xFF605A7D.toInt(),
            "onTertiary" to 0xFFFFFFFF.toInt(),
            "tertiaryContainer" to 0xFFE6DEFF.toInt(),
            "onTertiaryContainer" to 0xFF1C1736.toInt(),
            "error" to 0xFFBA1A1A.toInt(),
            "errorContainer" to 0xFFFFDAD6.toInt(),
            "onErrorContainer" to 0xFF410002.toInt(),
            "surface" to 0xFFF6FAFE.toInt(),
            "onSurface" to 0xFF171C1F.toInt(),
            "onSurfaceVariant" to 0xFF41484D.toInt(),
            "surfaceContainerLowest" to 0xFFFFFFFF.toInt(),
            "surfaceContainerLow" to 0xFFF0F4F8.toInt(),
            "surfaceContainer" to 0xFFEAEFF3.toInt(),
            "surfaceContainerHigh" to 0xFFE5E9ED.toInt(),
            "surfaceContainerHighest" to 0xFFDEE3E7.toInt(),
            "outline" to 0xFF71787E.toInt(),
            "outlineVariant" to 0xFFC1C7CE.toInt(),
          ),
        dark =
          mapOf(
            "primary" to 0xFF90CEF4.toInt(),
            "onPrimary" to 0xFF003549.toInt(),
            "primaryContainer" to 0xFF004C68.toInt(),
            "onPrimaryContainer" to 0xFFC3E8FF.toInt(),
            "secondary" to 0xFFB5C9D7.toInt(),
            "onSecondary" to 0xFF20333D.toInt(),
            "secondaryContainer" to 0xFF364955.toInt(),
            "onSecondaryContainer" to 0xFFD1E5F4.toInt(),
            "tertiary" to 0xFFC9C1EA.toInt(),
            "onTertiary" to 0xFF312C4C.toInt(),
            "tertiaryContainer" to 0xFF484264.toInt(),
            "onTertiaryContainer" to 0xFFE6DEFF.toInt(),
            "error" to 0xFFFFB4AB.toInt(),
            "errorContainer" to 0xFF93000A.toInt(),
            "onErrorContainer" to 0xFFFFDAD6.toInt(),
            "surface" to 0xFF0F1417.toInt(),
            "onSurface" to 0xFFDEE3E7.toInt(),
            "onSurfaceVariant" to 0xFFC0C7CD.toInt(),
            "surfaceContainerLowest" to 0xFF0A0F12.toInt(),
            "surfaceContainerLow" to 0xFF171C1F.toInt(),
            "surfaceContainer" to 0xFF1B2023.toInt(),
            "surfaceContainerHigh" to 0xFF252B2E.toInt(),
            "surfaceContainerHighest" to 0xFF303539.toInt(),
            "outline" to 0xFF8B9198.toInt(),
            "outlineVariant" to 0xFF41484D.toInt(),
          ),
      )
  }
}

/**
 * 一个小组件实际用到的 Expressive 色彩角色（按外观的配色、明暗、底色、不透明度与强调色
 * 算好）：一个强调色 + 三个容器层（主容器 `primaryTile`、第三容器 `tertiaryTile`、次容器
 * `secondaryTile`）+ 中性块 `neutralTile`，外加照片上的实色胶囊 `chipSurface`、五档心情色与
 * 心情年历的五色发散色阶 `yearMoodColors`。
 */
class WidgetColors(
  /** 整块底色；透明时为 null。 */
  val background: ColorProvider?,
  val content: ColorProvider,
  val contentVariant: ColorProvider,
  /** 大数字、图标、波浪进度与主按钮的颜色。 */
  val accent: ColorProvider,
  val onAccent: ColorProvider,
  /** 主容器（日期饼干、待办进度块、那年今日胶囊）。 */
  val primaryTile: ColorProvider,
  val onPrimaryTile: ColorProvider,
  /** 第三容器（连续记录爆炸形、纪念日心形、拍照记、日记本默认封面）。 */
  val tertiaryTile: ColorProvider,
  val onTertiaryTile: ColorProvider,
  /** 次容器（录音记、纪念日次块、统计次块）。 */
  val secondaryTile: ColorProvider,
  val onSecondaryTile: ColorProvider,
  /** 中性块（心情按钮组底、次要按钮、日历翻月圆钮）。 */
  val neutralTile: ColorProvider,
  val onNeutralTile: ColorProvider,
  /** 照片上的实色胶囊底色与文字色（不压暗照片、不受透明度影响）。 */
  val chipSurface: ColorProvider,
  val onChipSurface: ColorProvider,
  /** 进度轨道、空格。 */
  val track: ColorProvider,
  /** 心情年历中还没到的未来日子（更淡的轨道色）。 */
  val futureTrack: ColorProvider,
  /** 主容器内部的进度轨道（如待办 4×2 左侧进度块里的圆环底轨）。 */
  val primaryTileTrack: ColorProvider,
  /** 第三容器上的低对比装饰色（书脊 14%、水印形状 10%）。 */
  val tertiarySubtle14: ColorProvider,
  val tertiarySubtle10: ColorProvider,
  /** 法定节假日“休 / 班”的小标签。 */
  val restTag: ColorProvider,
  val onRestTag: ColorProvider,
  val workTag: ColorProvider,
  val onWorkTag: ColorProvider,
  /** 五档心情的整格底色与其上的前景色（由低到高），与应用日历同一套色槽。 */
  val moodTiles: List<Pair<ColorProvider, ColorProvider>>,
  /** 心情年历五档发散色阶（难过 → 开心），即使在 7dp 像素格里也分得清。 */
  val yearMoodColors: List<ColorProvider>,
  /** 需要警示的文字（逾期的待办、至多打卡超量）。 */
  val danger: ColorProvider,
  /** 浓郁底色（vivid）下高对比度的警示色及其上的前景色（浅色浅红粉、深色深绯红）。 */
  val vividDanger: ColorProvider,
  val onVividDanger: ColorProvider,
) {
  /** 兼容旧名：等价于主容器。 */
  val tile: ColorProvider get() = primaryTile
  val onTile: ColorProvider get() = onPrimaryTile

  companion object {
    fun resolve(context: Context, snapshot: WidgetSnapshot, style: WidgetStyle): WidgetColors {
      val source = roleSource(context, snapshot, style)
      val accent = style.accent
      val accentRole = accent
      val onAccentRole = "on" + accent.replaceFirstChar { it.uppercase() }
      val containerRole = accent + "Container"
      val onContainerRole = "on" + accent.replaceFirstChar { it.uppercase() } + "Container"
      // 其余两个容器槽随强调色轮换，保证主 / 第三 / 次容器彼此总能拉开层次。
      val thirdRole = if (accent == "tertiary") "primaryContainer" else "tertiaryContainer"
      val onThirdRole = if (accent == "tertiary") "onPrimaryContainer" else "onTertiaryContainer"
      val secondRole = if (accent == "secondary") "primaryContainer" else "secondaryContainer"
      val onSecondRole = if (accent == "secondary") "onPrimaryContainer" else "onSecondaryContainer"

      val opacity = style.opacity
      val moods =
        listOf(
          "errorContainer" to "onErrorContainer",
          "tertiaryContainer" to "onTertiaryContainer",
          "surfaceContainerHighest" to "onSurfaceVariant",
          "secondaryContainer" to "onSecondaryContainer",
          "primaryContainer" to "onPrimaryContainer",
        ).map { (tile, on) -> source.color(tile) to source.color(on) }
      val danger = if (style.background == "vivid") source.color(onAccentRole) else source.color("error")
      val vividDanger = source.color("errorContainer")
      val onVividDanger = source.color("onErrorContainer")
      val y1 = source.color("error")
      val y2 = source.color("tertiaryContainer")
      val y3 = source.color("onSurfaceVariant", alpha = 0.38f)

      return when (style.background) {
        "tonal" ->
          WidgetColors(
            background = source.color(containerRole, alpha = opacity),
            content = source.color(onContainerRole),
            contentVariant = source.color(onContainerRole, alpha = 0.72f),
            accent = source.color(accentRole),
            onAccent = source.color(onAccentRole),
            primaryTile = source.mix(containerRole, "surfaceContainerLowest", 0.70f),
            onPrimaryTile = source.color(onContainerRole),
            tertiaryTile = source.color(thirdRole),
            onTertiaryTile = source.color(onThirdRole),
            secondaryTile = source.color(secondRole),
            onSecondaryTile = source.color(onSecondRole),
            neutralTile = source.mix(containerRole, "surfaceContainerLowest", 0.50f),
            onNeutralTile = source.color(onContainerRole),
            chipSurface = source.color(containerRole),
            onChipSurface = source.color(onContainerRole),
            track = source.mix(containerRole, onContainerRole, 0.16f),
            futureTrack = source.mix(containerRole, onContainerRole, 0.08f),
            primaryTileTrack = source.mix(containerRole, onContainerRole, 0.18f),
            tertiarySubtle14 = source.mix(thirdRole, onThirdRole, 0.14f),
            tertiarySubtle10 = source.mix(thirdRole, onThirdRole, 0.10f),
            restTag = source.color(accentRole),
            onRestTag = source.color(onAccentRole),
            workTag = source.mix(containerRole, "surfaceContainerLowest", 0.72f),
            onWorkTag = source.color(onContainerRole),
            moodTiles = moods,
            yearMoodColors = listOf(y1, y2, y3, source.color("surfaceContainerLowest"), source.color(accentRole)),
            danger = danger,
            vividDanger = vividDanger,
            onVividDanger = onVividDanger,
          )
        "vivid" ->
          WidgetColors(
            background = source.color(accentRole, alpha = opacity),
            content = source.color(onAccentRole),
            contentVariant = source.color(onAccentRole, alpha = 0.78f),
            accent = source.color(onAccentRole),
            onAccent = source.color(accentRole),
            primaryTile = source.mix(accentRole, onAccentRole, 0.20f),
            onPrimaryTile = source.color(onAccentRole),
            tertiaryTile = source.mix(accentRole, onAccentRole, 0.24f),
            onTertiaryTile = source.color(onAccentRole),
            secondaryTile = source.mix(accentRole, onAccentRole, 0.16f),
            onSecondaryTile = source.color(onAccentRole),
            neutralTile = source.mix(accentRole, onAccentRole, 0.14f),
            onNeutralTile = source.color(onAccentRole),
            chipSurface = source.color(accentRole),
            onChipSurface = source.color(onAccentRole),
            track = source.mix(accentRole, onAccentRole, 0.26f),
            futureTrack = source.mix(accentRole, onAccentRole, 0.12f),
            primaryTileTrack = source.mix(accentRole, onAccentRole, 0.28f),
            tertiarySubtle14 = source.mix(accentRole, onAccentRole, 0.18f),
            tertiarySubtle10 = source.mix(accentRole, onAccentRole, 0.12f),
            restTag = source.color(onAccentRole),
            onRestTag = source.color(accentRole),
            workTag = source.mix(accentRole, onAccentRole, 0.22f),
            onWorkTag = source.color(onAccentRole),
            moodTiles = moods,
            yearMoodColors = listOf(y1, y2, source.mix(accentRole, onAccentRole, 0.42f), source.color(containerRole), source.color(onAccentRole)),
            danger = danger,
            vividDanger = vividDanger,
            onVividDanger = onVividDanger,
          )
        "clear" ->
          WidgetColors(
            background = null,
            content = source.color("onSurface"),
            contentVariant = source.color("onSurfaceVariant"),
            accent = source.color(accentRole),
            onAccent = source.color(onAccentRole),
            primaryTile = source.color(containerRole, alpha = 0.85f),
            onPrimaryTile = source.color(onContainerRole),
            tertiaryTile = source.color(thirdRole, alpha = 0.85f),
            onTertiaryTile = source.color(onThirdRole),
            secondaryTile = source.color(secondRole, alpha = 0.85f),
            onSecondaryTile = source.color(onSecondRole),
            neutralTile = source.color("surfaceContainerHigh", alpha = 0.72f),
            onNeutralTile = source.color("onSurface"),
            chipSurface = source.dayNight("surfaceContainerLowest", "surfaceContainerLow", 1f),
            onChipSurface = source.color("onSurface"),
            track = source.color("onSurface", alpha = 0.18f),
            futureTrack = source.color("onSurface", alpha = 0.08f),
            primaryTileTrack = source.color(onContainerRole, alpha = 0.18f),
            tertiarySubtle14 = source.color(onThirdRole, alpha = 0.14f),
            tertiarySubtle10 = source.color(onThirdRole, alpha = 0.10f),
            restTag = source.color(containerRole),
            onRestTag = source.color(onContainerRole),
            workTag = source.color("surfaceContainerHighest", alpha = 0.8f),
            onWorkTag = source.color("onSurfaceVariant"),
            moodTiles = moods,
            yearMoodColors = listOf(y1, y2, y3, source.color(containerRole), source.color(accentRole)),
            danger = danger,
            vividDanger = vividDanger,
            onVividDanger = onVividDanger,
          )
        else ->
          WidgetColors(
            // 与应用卡片同一层：浅色 surfaceContainerLowest，深色 surfaceContainerLow。
            background = source.dayNight("surfaceContainerLowest", "surfaceContainerLow", opacity),
            content = source.color("onSurface"),
            contentVariant = source.color("onSurfaceVariant"),
            accent = source.color(accentRole),
            onAccent = source.color(onAccentRole),
            primaryTile = source.color(containerRole),
            onPrimaryTile = source.color(onContainerRole),
            tertiaryTile = source.color(thirdRole),
            onTertiaryTile = source.color(onThirdRole),
            secondaryTile = source.color(secondRole),
            onSecondaryTile = source.color(onSecondRole),
            neutralTile = source.color("surfaceContainerHigh"),
            onNeutralTile = source.color("onSurface"),
            chipSurface = source.dayNight("surfaceContainerLowest", "surfaceContainerLow", 1f),
            onChipSurface = source.color("onSurface"),
            track = source.color("surfaceContainerHighest"),
            futureTrack = source.mix("surfaceContainerLowest", "surfaceContainerHighest", 0.45f),
            primaryTileTrack = source.mix(containerRole, onContainerRole, 0.18f),
            tertiarySubtle14 = source.mix(thirdRole, onThirdRole, 0.14f),
            tertiarySubtle10 = source.mix(thirdRole, onThirdRole, 0.10f),
            restTag = source.color(containerRole),
            onRestTag = source.color(onContainerRole),
            workTag = source.color("surfaceContainerHighest"),
            onWorkTag = source.color("onSurfaceVariant"),
            moodTiles = moods,
            yearMoodColors = listOf(y1, y2, y3, source.color(containerRole), source.color(accentRole)),
            danger = danger,
            vividDanger = vividDanger,
            onVividDanger = onVividDanger,
          )
      }
    }

    /** 由一对明暗 ARGB 构造按外观明暗解析的 [ColorProvider]（日记本自定义封面色用）。 */
    fun dayNightColor(lightArgb: Int, darkArgb: Int, brightness: String, alpha: Float = 1f): ColorProvider {
      val day = withAlpha(lightArgb, alpha)
      val night = withAlpha(darkArgb, alpha)
      return when (brightness) {
        "light" -> ColorProvider(day)
        "dark" -> ColorProvider(night)
        else -> ColorProvider(day = day, night = night)
      }
    }

    private fun roleSource(
      context: Context,
      snapshot: WidgetSnapshot,
      style: WidgetStyle,
    ): RoleSource {
      if (style.palette == "wallpaper" && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        return DynamicRoleSource(context, style.brightness)
      }
      val palette =
        snapshot.palette(style.palette.takeIf { it != "wallpaper" } ?: "app")
          ?: snapshot.palette("app")
          ?: WidgetPalettePair.FALLBACK
      return StaticRoleSource(palette, style.brightness)
    }
  }
}

/** 按色槽名取颜色。 */
private interface RoleSource {
  fun color(role: String, alpha: Float = 1f): ColorProvider

  /** 浅色与深色取不同色槽（实色底：浅色 lowest、深色 low）。 */
  fun dayNight(lightRole: String, darkRole: String, alpha: Float): ColorProvider

  /** 按 [weight] 把 [overlayRole] 预混进 [baseRole] 得到实色（Android 11 着色滤镜不丢透明度）。 */
  fun mix(baseRole: String, overlayRole: String, weight: Float): ColorProvider
}

/** 快照导出的配色（应用主题色或自选种子色）。 */
private class StaticRoleSource(
  private val palette: WidgetPalettePair,
  private val brightness: String,
) : RoleSource {
  private fun light(role: String) =
    palette.light[role] ?: WidgetPalettePair.FALLBACK.light[role] ?: 0xFF000000.toInt()

  private fun dark(role: String) =
    palette.dark[role] ?: WidgetPalettePair.FALLBACK.dark[role] ?: 0xFFFFFFFF.toInt()

  override fun color(role: String, alpha: Float) = dayNight(role, role, alpha)

  override fun dayNight(lightRole: String, darkRole: String, alpha: Float): ColorProvider {
    val day = withAlpha(light(lightRole), alpha)
    val night = withAlpha(dark(darkRole), alpha)
    return when (brightness) {
      "light" -> ColorProvider(day)
      "dark" -> ColorProvider(night)
      else -> ColorProvider(day = day, night = night)
    }
  }

  override fun mix(baseRole: String, overlayRole: String, weight: Float): ColorProvider {
    val day = blendArgb(light(baseRole), light(overlayRole), weight)
    val night = blendArgb(dark(baseRole), dark(overlayRole), weight)
    return when (brightness) {
      "light" -> ColorProvider(day)
      "dark" -> ColorProvider(night)
      else -> ColorProvider(day = day, night = night)
    }
  }
}

/** 系统动态色（跟随壁纸，Android 12+）。 */
private class DynamicRoleSource(
  private val context: Context,
  private val brightness: String,
) : RoleSource {
  override fun color(role: String, alpha: Float) = dayNight(role, role, alpha)

  override fun dayNight(lightRole: String, darkRole: String, alpha: Float): ColorProvider {
    val light = WidgetDynamicColors.ROLES[lightRole] ?: WidgetDynamicColors.ROLES.getValue("onSurface")
    val dark = WidgetDynamicColors.ROLES[darkRole] ?: WidgetDynamicColors.ROLES.getValue("onSurface")
    if (alpha >= 1f && lightRole == darkRole) {
      // 资源本身随明暗切换，启动器展开时解析：换壁纸、切深色都不必重画。
      return when (brightness) {
        "light" -> ColorProvider(light.second)
        "dark" -> ColorProvider(dark.third)
        else -> ColorProvider(light.first)
      }
    }
    // 带透明度（或明暗取不同色槽）时只能读出此刻的值再组合。
    val day = withAlpha(context.getColor(light.second), alpha)
    val night = withAlpha(context.getColor(dark.third), alpha)
    return when (brightness) {
      "light" -> ColorProvider(day)
      "dark" -> ColorProvider(night)
      else -> ColorProvider(day = day, night = night)
    }
  }

  override fun mix(baseRole: String, overlayRole: String, weight: Float): ColorProvider {
    val base = WidgetDynamicColors.ROLES[baseRole] ?: WidgetDynamicColors.ROLES.getValue("surfaceContainerLow")
    val over = WidgetDynamicColors.ROLES[overlayRole] ?: WidgetDynamicColors.ROLES.getValue("onSurface")
    val day = blendArgb(context.getColor(base.second), context.getColor(over.second), weight)
    val night = blendArgb(context.getColor(base.third), context.getColor(over.third), weight)
    return when (brightness) {
      "light" -> ColorProvider(day)
      "dark" -> ColorProvider(night)
      else -> ColorProvider(day = day, night = night)
    }
  }
}

private fun blendArgb(baseArgb: Int, overlayArgb: Int, weight: Float): Color {
  val w = weight.coerceIn(0f, 1f)
  val inv = 1f - w
  val b = Color(baseArgb)
  val o = Color(overlayArgb)
  return Color(
    red = b.red * inv + o.red * w,
    green = b.green * inv + o.green * w,
    blue = b.blue * inv + o.blue * w,
    alpha = 1f,
  )
}

private fun withAlpha(argb: Int, alpha: Float): Color {
  val base = Color(argb)
  return if (alpha >= 1f) base else base.copy(alpha = base.alpha * alpha.coerceIn(0f, 1f))
}
