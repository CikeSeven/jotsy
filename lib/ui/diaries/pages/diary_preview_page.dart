import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../app_surface/models/app_surface_enums.dart';
import '../../app_surface/widgets/app_page_background.dart';
import '../../widgets/desktop_page_arrows.dart';
import '../../widgets/image_viewer_hero.dart';
import '../models/diary_find_query.dart';
import '../models/diary_preview_sequence.dart';
import '../providers/diary_preview_style_provider.dart';
import '../widgets/diary_preview/diary_preview_find.dart';
import '../widgets/diary_preview/diary_preview_pager.dart';
import '../widgets/diary_preview/diary_preview_view.dart';
import '../widgets/diary_toc/diary_toc_shortcuts.dart';

export '../models/diary_preview_result.dart';
export '../models/diary_preview_sequence.dart';

/// 日记预览页（阅读优先）的路由壳层。
///
/// 视觉策略：封面 + 标题 + 轻量元信息 + 正文直出，避免“后台详情卡片”观感，
/// 右上角保留字体与排版、编辑与“更多”（分享、导出、设为纪念日、删除）。
/// 单篇的数据、状态与动作在 [DiaryPreviewView]，版式在 `DiaryPreviewContent`。
/// 入口给出 [sequence]（进入时所在列表的顺序）且不止一篇时，可左右滑动切换
/// （[DiaryPreviewPager]）；否则只看这一篇。删除后以
/// [DiaryPreviewResult.deleted] 返回被删的那一篇，由入口给出撤销提示。
/// 桌面上 Esc 与返回按钮相同（开着正文查找时先关查找）；翻页时的 ←/→ 与
/// 悬停按钮在翻页器里；Ctrl / ⌘ + F 打开当前这一篇的查找
/// （[DiaryPreviewFindShortcuts]）。从搜索结果进来时带着搜索词
/// （[initialFind]），每一篇打开时都标出并跳到第一处。
class DiaryPreviewPage extends ConsumerWidget {
  const DiaryPreviewPage({
    super.key,
    required this.diaryId,
    this.initialDetail,
    this.coverHero,
    this.sequence,
    this.initialFind,
  });

  final String diaryId;

  /// 列表封面抓取的画面：头图以它为共享元素落点与占位，页面销毁时释放。
  final ImageViewerHero? coverHero;

  /// 入口已持有的同一篇日记（`diary.diaryId` 必须等于 [diaryId]）；提供时首帧
  /// 直接渲染，详情查询返回后由最新数据接管。
  final DiaryWithTags? initialDetail;

  /// 左右滑动的顺序；null（单篇入口）时不翻页。
  final DiaryPreviewSequence? sequence;

  /// 打开时带着的正文查找条件（从搜索结果打开）；null 时不查找。
  final DiaryFindQuery? initialFind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 预览区域的背景包在翻页器外面：左右翻页时背景不动，只有各篇（纸张
    // 跟随主题时透明）滑过。纸张选了颜色时各篇的纸色盖住背景，见
    // diaryPreviewPageColors。开了“背景遮罩随基调染色”时背景不画遮罩，
    // 由各篇按自己的基调色画（diaryPreviewScaffoldColor），随页面滑动。
    final deferScrim = ref.watch(
      diaryPreviewStyleProvider.select(
        (style) => style.page.tintsBackgroundScrim,
      ),
    );
    return AppPageBackground(
      area: AppBackgroundArea.preview,
      deferScrim: deferScrim,
      child: _buildPage(context),
    );
  }

  Widget _buildPage(BuildContext context) {
    final sequence = this.sequence;
    if (sequence == null || !sequence.canPage) {
      return DiaryPreviewFindShortcuts(
        currentDiaryId: () => diaryId,
        child: DiaryPreviewTocShortcuts(
          currentDiaryId: () => diaryId,
          child: DesktopPageKeys(
            onEscape: () => Navigator.of(context).maybePop(),
            child: DiaryPreviewView(
              diaryId: diaryId,
              initialDetail: initialDetail,
              coverHero: coverHero,
              initialFind: initialFind,
            ),
          ),
        ),
      );
    }
    return DiaryPreviewPager(
      sequence: sequence,
      diaryId: diaryId,
      initialDetail: initialDetail,
      coverHero: coverHero,
      initialFind: initialFind,
    );
  }
}
