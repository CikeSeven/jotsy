import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../app_surface/models/app_surface_enums.dart';
import '../../app_surface/widgets/app_page_background.dart';
import '../../widgets/container_transform/container_transform_route.dart';
import '../../widgets/container_transform/container_transform_source.dart';
import '../../widgets/image_viewer_hero.dart';
import '../models/diary_edit_neighbors.dart';
import '../models/diary_find_query.dart';
import '../models/diary_preview_sequence.dart';
import '../pages/diary_edit_sequence_page.dart';
import '../pages/edit_diary_page.dart';
import '../providers/diary_detail_provider.dart';
import 'diary_editor_controller.dart' show Position;

/// 从阅读处（预览页、宽窗口日记页的右栏与它的 Enter 快捷键、列表右键菜单，
/// 以及“打开日记时直接编辑”开启时的 `openDiaryPage`）打开编辑页编辑已有的
/// 一篇。
///
/// 返回 true 表示用户在编辑页里删除了这一篇（编辑页以 true 结束），调用方
/// 按“已删除”收尾并给出撤销；否则刷新这一篇的详情（预览里显示的是编辑后
/// 的内容）。经发布页保存时编辑页以日记 id（String）结束，所以结果类型放宽
/// 为 Object?。[context] 在编辑页返回前被卸载时不再刷新。
///
/// [caret]：预览页双击正文处的文字位置，编辑页打开后把光标放在那里并弹出
/// 键盘（见 `EditDiaryPage.initialCaret`）；其余入口不传。
///
/// [initialDetail]：入口已持有的同一篇，编辑页查询返回前直接用它渲染（版式
/// 与预览页相同，路由滑入时就是完整页面）。[coverHero]：入口抓取的封面
/// 画面，交给编辑页的头图作共享元素落点，所有权随之转给编辑页。[origin]：
/// 从列表直接进编辑页时点按的卡片，编辑页从它展开、返回时缩回去（见
/// `openDiaryPage`）；从预览页进入时不传，照旧按主题转场。[find]：从搜索
/// 结果直接进编辑页时带着的搜索词（见 `EditDiaryPage.initialFind`）。
Future<bool> openDiaryEditorFromPreview(
  BuildContext context,
  WidgetRef ref,
  String diaryId, {
  Position? caret,
  DiaryWithTags? initialDetail,
  ImageViewerHero? coverHero,
  ContainerTransformOrigin? origin,
  DiaryFindQuery? find,
}) async {
  final result = await _pushEditor(
    context,
    origin: origin,
    page: (BuildContext context) => EditDiaryPage(
      diaryId: diaryId,
      entryMode: EditDiaryEntryMode.edit,
      initialCaret: caret,
      initialFind: find,
      initialDetail: initialDetail,
      coverHero: coverHero,
    ),
  );
  if (result == true) {
    return true;
  }
  if (context.mounted) {
    ref.invalidate(diaryDetailProvider(diaryId));
  }
  return false;
}

/// “打开日记时直接编辑”从列表打开、入口给了列表顺序时（#539，见
/// `openDiaryPage`）：编辑页正文末尾可点“上一篇 / 下一篇”在同一个路由里
/// 换篇（[DiaryEditSequencePage]）。
///
/// 返回在编辑页里删除的那一篇的 id（换过篇时是换到的那一篇，同预览页翻页
/// 后删除），否则为 null 并刷新打开过的每一篇的详情。卡片转场在换篇后缩回
/// 当前这一篇的卡片（`ContainerTransformPageRoute.setReturnTag`）。
Future<String?> openDiaryEditorInSequence(
  BuildContext context,
  WidgetRef ref,
  String diaryId, {
  required DiaryPreviewSequence sequence,
  DiaryWithTags? initialDetail,
  ImageViewerHero? coverHero,
  ContainerTransformOrigin? origin,
  DiaryFindQuery? find,
}) async {
  final tracker = DiaryEditSequenceTracker(diaryId);
  final result = await _pushEditor(
    context,
    origin: origin,
    page: (BuildContext context) => DiaryEditSequencePage(
      sequence: sequence,
      diaryId: diaryId,
      tracker: tracker,
      initialDetail: initialDetail,
      coverHero: coverHero,
      initialFind: find,
    ),
  );
  if (result == true) {
    return tracker.currentId;
  }
  if (context.mounted) {
    for (final id in tracker.visited) {
      ref.invalidate(diaryDetailProvider(id));
    }
  }
  return null;
}

/// 推入编辑已有日记的路由：有 [origin] 时从卡片展开（删除即返回 true 时
/// 不缩回卡片：它随后会从列表里收起），否则按主题转场。
Future<Object?> _pushEditor(
  BuildContext context, {
  required WidgetBuilder page,
  ContainerTransformOrigin? origin,
}) {
  return Navigator.of(context).push<Object?>(
    origin == null
        ? MaterialPageRoute<Object?>(builder: page)
        : ContainerTransformPageRoute<Object?>(
            builder: page,
            origin: origin,
            // 编辑已有日记与预览页同一背景区域（见 EditDiaryPage 的背景）。
            backdrop: const AppPageBackgroundFill(
              area: AppBackgroundArea.preview,
            ),
            returnsToOrigin: (Object? result) => result != true,
          ),
  );
}
