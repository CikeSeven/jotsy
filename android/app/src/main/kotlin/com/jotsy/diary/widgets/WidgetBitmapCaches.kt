package com.jotsy.diary.widgets

import com.jotsy.diary.widgets.kinds.YearPixelsBitmaps

/**
 * 集中回收全部原生桌面小组件静态位图与快照缓存。
 *
 * 小组件渲染器分布在不同 `object` 的静态 `LruCache` 中；退到后台、收到系统
 * `onTrimMemory` / `onLowMemory`、Dart 内存清理指令或关闭应用内小组件预览页后统一
 * 调用 [evictAll]，避免进程常驻十余 MB 桌面小组件离屏位图。
 */
object WidgetBitmapCaches {
  fun evictAll() {
    WidgetPhotos.clearCache()
    WidgetBitmaps.clearCache()
    WidgetGlyphs.clearCache()
    WidgetShapes.clearCache()
    WidgetMoodFace.clearCache()
    YearPixelsBitmaps.clearCache()
    WidgetSnapshot.clearCache()
  }
}
