package com.jotsy.diary.widgets

import android.app.Activity
import android.app.AppOpsManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.os.Process
import android.util.SizeF
import androidx.annotation.Keep
import com.jotsy.diary.TodoNotificationsChannel
import java.util.Locale

/**
 * 桌面小组件一键固定到桌面与国产系统权限适配。
 *
 * 相比 `home_widget` 插件自带的 `requestPinWidget`（忽略 `requestPinAppWidget` 的布尔返回值、
 * 不传 `successCallback`）：
 * 1. 显式传入带 `PendingIntent.FLAG_MUTABLE` 的 [WidgetPinCallbackReceiver] 回调，满足部分国产桌面
 *    对回调参数的要求；
 * 2. 检查 `requestPinAppWidget` 实际返回值——系统拒绝时直接返回 `"unsupported"`，不再假报已发起；
 * 3. 在小米 / HyperOS 上提前核对 `OP_INSTALL_SHORTCUT`（10017「桌面快捷方式」）权限，明确受限时
 *    返回 `"permission_denied"` 并提供跳转权限页 / 应用详情页入口。
 */
object WidgetPinHelper {
  const val ACTION_PINNED = "com.jotsy.diary.widgets.ACTION_WIDGET_PINNED"
  private const val MIUI_OP_INSTALL_SHORTCUT = 10017

  /** 请求系统固定小组件，返回 `"requested"` / `"unsupported"` / `"permission_denied"` / `"failed"`。 */
  fun requestPin(context: Context, qualifiedAndroidName: String): String {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return "unsupported"
    val appContext = context.applicationContext
    val providerClass =
      try {
        Class.forName(qualifiedAndroidName)
      } catch (_: Throwable) {
        return "failed"
      }
    val manager = AppWidgetManager.getInstance(appContext) ?: return "unsupported"
    if (!manager.isRequestPinAppWidgetSupported) return "unsupported"
    if (isMiuiShortcutPermissionDenied(appContext)) return "permission_denied"

    val provider = ComponentName(appContext, providerClass)
    val callbackIntent =
      Intent(appContext, WidgetPinCallbackReceiver::class.java)
        .setAction(ACTION_PINNED)
        .putExtra(AppWidgetManager.EXTRA_APPWIDGET_PROVIDER, provider)
    val flags =
      PendingIntent.FLAG_UPDATE_CURRENT or
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
    val callback =
      PendingIntent.getBroadcast(
        appContext,
        qualifiedAndroidName.hashCode(),
        callbackIntent,
        flags,
      )
    return try {
      if (manager.requestPinAppWidget(provider, null, callback)) "requested" else "unsupported"
    } catch (_: SecurityException) {
      "permission_denied"
    } catch (_: Throwable) {
      "failed"
    }
  }

  /**
   * 批量读取桌面上各实例的当前宽高（单位 dp），供应用内“已在桌面上”列表与工作室对齐桌面真实尺寸。
   * 未获取到有效尺寸的实例不写入结果（Dart 侧回退为该种类的默认尺寸）。
   */
  fun installedSizes(context: Context, widgetIds: List<Int>): Map<Int, List<Double>> {
    if (widgetIds.isEmpty()) return emptyMap()
    val appContext = context.applicationContext
    val manager = AppWidgetManager.getInstance(appContext) ?: return emptyMap()
    val landscape = appContext.resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
    val result = HashMap<Int, List<Double>>(widgetIds.size)
    for (id in widgetIds) {
      val options = runCatching { manager.getAppWidgetOptions(id) }.getOrNull() ?: continue
      val pair = extractSizeDp(options, landscape) ?: continue
      result[id] = listOf(pair.first.toDouble(), pair.second.toDouble())
    }
    return result
  }

  /**
   * 从 `AppWidgetManager.getAppWidgetOptions` 提取当前方向下的小组件宽高（dp）：
   * 1. Android 12+ 优先读取 `OPTION_APPWIDGET_SIZES`（启动器给出的精确容器列表）；
   * 2. 回退读取 `MIN_WIDTH` / `MAX_HEIGHT`（竖屏）或 `MAX_WIDTH` / `MIN_HEIGHT`（横屏）。
   */
  internal fun extractSizeDp(options: Bundle, landscape: Boolean): Pair<Float, Float>? {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
      val sizes =
        try {
          if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            options.getParcelableArrayList(AppWidgetManager.OPTION_APPWIDGET_SIZES, SizeF::class.java)
          } else {
            @Suppress("DEPRECATION")
            options.getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES)
          }
        } catch (_: Throwable) {
          null
        }
      val valid = sizes?.filter { it.width > 0f && it.height > 0f }.orEmpty()
      if (valid.size == 1) {
        return valid[0].width to valid[0].height
      }
      if (valid.size > 1) {
        val chosen =
          if (landscape) {
            valid.maxWith(compareBy<SizeF> { it.width }.thenBy { -it.height })
          } else {
            valid.minWith(compareBy<SizeF> { it.width }.thenBy { -it.height })
          }
        return chosen.width to chosen.height
      }
    }

    val minW = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0).toFloat()
    val maxW = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, 0).toFloat()
    val minH = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 0).toFloat()
    val maxH = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 0).toFloat()
    val width = if (landscape) (if (maxW > 0f) maxW else minW) else (if (minW > 0f) minW else maxW)
    val height = if (landscape) (if (minH > 0f) minH else maxH) else (if (maxH > 0f) maxH else minH)
    return if (width > 0f && height > 0f) width to height else null
  }

  /** 打开系统权限页（小米优先直达权限管理，其余机型落回系统应用详情页）。 */
  fun openPinPermissionSettings(context: Context, activity: Activity?): Boolean {
    val appContext = context.applicationContext
    val candidates = ArrayList<Intent>(2)
    if (isXiaomiBrand()) {
      candidates +=
        Intent("miui.intent.action.APP_PERM_EDITOR").apply {
          setClassName(
            "com.miui.securitycenter",
            "com.miui.permcenter.permissions.PermissionsEditorActivity",
          )
          putExtra("extra_pkgname", appContext.packageName)
        }
      candidates +=
        Intent("miui.intent.action.APP_PERM_EDITOR").apply {
          putExtra("extra_pkgname", appContext.packageName)
        }
    }
    candidates += TodoNotificationsChannel.appDetailsIntent(appContext)

    for (intent in candidates) {
      val started =
        try {
          if (activity != null && !activity.isFinishing && !activity.isDestroyed) {
            activity.startActivity(intent)
          } else {
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            appContext.startActivity(intent)
          }
          true
        } catch (_: Throwable) {
          false
        }
      if (started) return true
    }
    return false
  }

  private fun isXiaomiBrand(): Boolean {
    val manufacturer = Build.MANUFACTURER.orEmpty().lowercase(Locale.ROOT)
    val brand = Build.BRAND.orEmpty().lowercase(Locale.ROOT)
    return manufacturer.contains("xiaomi") ||
      manufacturer.contains("redmi") ||
      manufacturer.contains("poco") ||
      brand.contains("xiaomi") ||
      brand.contains("redmi") ||
      brand.contains("poco")
  }

  /**
   * 仅在小米 / HyperOS 机型探测 `OP_INSTALL_SHORTCUT`（10017）；任何异常或非受限值一律按允许处理，
   * 绝不误拦正常机型。
   */
  private fun isMiuiShortcutPermissionDenied(context: Context): Boolean {
    if (!isXiaomiBrand()) return false
    return runCatching {
      val appOps = context.getSystemService(Context.APP_OPS_SERVICE) as? AppOpsManager ?: return false
      val method =
        AppOpsManager::class.java.getMethod(
          "checkOpNoThrow",
          Int::class.javaPrimitiveType,
          Int::class.javaPrimitiveType,
          String::class.java,
        )
      val mode =
        method.invoke(appOps, MIUI_OP_INSTALL_SHORTCUT, Process.myUid(), context.packageName) as? Int
      mode == AppOpsManager.MODE_IGNORED || mode == AppOpsManager.MODE_ERRORED
    }.getOrDefault(false)
  }
}

/** 接收系统 `requestPinAppWidget` 固定成功的回调广播（仅本应用内触发，不导出）。 */
@Keep
class WidgetPinCallbackReceiver : BroadcastReceiver() {
  override fun onReceive(context: Context, intent: Intent) {
    // 部分桌面要求有效的 successCallback 才会执行固定；实际实例归属由 Dart 侧 `reconcile` 统一对账。
  }
}
