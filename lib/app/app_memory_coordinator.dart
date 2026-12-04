import 'package:flutter_svg/flutter_svg.dart';

import '../core/services/ai/ai_vision.dart';
import '../core/services/app_data_directory.dart';
import '../core/services/app_memory_manager.dart';
import '../core/services/image_dimensions.dart';
import '../core/services/live_photo_service.dart';
import '../core/services/storage/managed_media_content_index.dart';
import '../core/services/storage/managed_media_dedup.dart';
import '../core/services/video_poster_cache.dart';
import '../ui/calendar/providers/calendar_diary_providers.dart';
import '../ui/diaries/models/diary_code_block/diary_code_highlighter.dart';
import '../ui/diaries/viewmodels/diary_card_view_data.dart';
import '../ui/mind_maps/widgets/mind_map_painter.dart';
import '../ui/widgets/glass/glass_backdrop_blur_cache.dart';
import '../ui/widgets/live_photo/live_photo_playback_controller.dart';
import '../ui/widgets/long_image/long_image_tile_cache.dart';
import '../utils/text_stats.dart';
import 'theme/seeded_theme_cache.dart';

/// 应用级内存回收装配器：把跨模块进程级缓存统一接入 [AppMemoryManager]。
///
/// 之所以放在 `lib/app/` 而不是 `lib/core/`：遵循 AGENTS.md §2–§3 分层约束，
/// 让 `core/services/app_memory_manager.dart` 不反向依赖 `ui/` 与 `app/theme/`。
abstract final class AppMemoryCoordinator {
  static bool _registered = false;

  /// 幂等初始化：配置 `ImageCache` 预算、挂载原生通道并登记全部进程级缓存。
  static void initialize() {
    ensureRegistered();
    AppMemoryManager.instance.configure();
  }

  /// 仅登记进程级静态缓存回收回调（幂等，供 `AppRootShell` 与测试复用）。
  static void ensureRegistered() {
    if (_registered) return;
    _registered = true;
    AppMemoryManager.instance.registerTrimmer(_trimProcessCaches);
  }

  static Future<void> _trimProcessCaches(AppMemoryTrimLevel level) async {
    // 后台与压力共用：立即释放占显存与大块堆的纯派生/图片缓存。
    GlassBackdropBlurCache.clear();
    LongImageTileCache.instance.evictAllInactive();
    AiVisionImages.clearCache();
    DiaryCodeHighlighter.instance.clearCaches(
      releaseEngine: level != AppMemoryTrimLevel.background,
    );
    VideoPosterCache.shared.clearCache();
    clearCalendarInlineImageCache();

    if (level != AppMemoryTrimLevel.background) {
      // 内存压力与容器迁移：清空全部可重建进程缓存（原生 TextPainter、主题、
      // 卡片派生、字数、文件尺寸/实况探测、SVG 缓存与重复文件索引）。
      DiaryCardViewData.clearCache();
      DiaryWordCounts.clearCache();
      ImageDimensions.clearCache();
      LivePhotoService.clearCache();
      SeededThemeCache.clear();
      clearMindMapPainterTextCaches();
      ManagedMediaContentIndex.clearCache();
      if (level == AppMemoryTrimLevel.relocation) {
        ManagedMediaDedup.clearCache();
        invalidateAppDataRootCache();
        LongImageTileCache.instance.clear();
      } else {
        // 内存压力时只清大小索引缓存，保留编辑会话刚导入文件的所有权登记。
        ManagedMediaDedup.clearSizesCache();
      }
      svg.cache.clear();
    }

    // 异步释放处于暂停/空闲态的原生实况播放器（不阻断上面的同步缓存清理）。
    await LivePhotoPlaybackController.stopActive(releasePlayer: true);
  }
}
