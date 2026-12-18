import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/diary_blocks/diary_link_target.dart';
import '../../ai/models/ai_preference_parts.dart';
import '../../ai/pages/ai_chat_page.dart';
import '../../ai/providers/ai_providers.dart';
import '../../ai/providers/ai_records_providers.dart';
import '../../settings/providers/app_features_provider.dart';
import '../providers/diary_comments_provider.dart';
import '../providers/diary_link_providers.dart';
import '../widgets/diary_comments/diary_comment_focus_controller.dart';
import '../widgets/diary_comments/diary_comments_section.dart';
import '../widgets/diary_link/diary_backlinks_section.dart';
import 'diary_comment_flows.dart';

/// 阅读版式正文之后的几块（留言区、提到这篇的日记、AI 回应）的数据与动作。
///
/// 预览页（`DiaryPreviewView`）与阅读式编辑页共用：两处判断显隐的口径一致
/// （功能开关、回收站、私密日记），留言的写 / 改 / 复制 / 删除
/// 都经 `diary_comment_flows.dart`。全部在调用方的 build 里调用（内部
/// `ref.watch`），不持有状态。
abstract final class DiaryPreviewExtras {
  /// 留言区的数据与动作；留言功能关闭、日记在回收站或首次读取还没返回时为
  /// null（不显示留言区）。
  ///
  /// [onWrite] 为留言区末尾“写留言…”的动作；[fromEditor] 为阅读式编辑页
  /// （留言里的日记本链接不打开，见 [openDiaryCommentLink]）。
  static DiaryPreviewComments? comments(
    BuildContext context,
    WidgetRef ref, {
    required Diary diary,
    required GlobalKey sectionKey,
    required VoidCallback onWrite,
    bool fromEditor = false,
    DiaryCommentsFocusController? focusController,
    ValueChanged<DiaryCommentRow>? onJumpToQuote,
    bool Function(String commentId)? isQuoteAnchored,
    Listenable? quoteAnchorListenable,
  }) {
    if (!ref.watch(diaryCommentsEnabledProvider) || diary.isDeleted) {
      return null;
    }
    final rows = ref.watch(diaryCommentsProvider(diary.diaryId)).value;
    if (rows == null) return null;
    return DiaryPreviewComments(
      diaryCreatedAt: diary.createdAt,
      comments: rows,
      sectionKey: sectionKey,
      notebookLinks: ref.watch(appFeaturesProvider.select((f) => f.notebooks)),
      focusController: focusController,
      isQuoteAnchored: isQuoteAnchored,
      quoteAnchorListenable: quoteAnchorListenable,
      actions: DiaryCommentActions(
        onWrite: onWrite,
        onEdit: (comment) =>
            unawaited(editDiaryComment(context, ref, comment: comment)),
        onCopy: (comment) => unawaited(copyDiaryComment(context, comment)),
        onDelete: (comment) =>
            unawaited(deleteDiaryComment(context, ref, comment: comment)),
        onOpenLink: (href) => unawaited(
          openDiaryCommentLink(context, ref, href, fromEditor: fromEditor),
        ),
        onJumpToQuote: onJumpToQuote,
      ),
    );
  }

  /// 单篇 AI 回应的隐私与回收站资格（不含服务商 / 模块开关）：日记不在
  /// 回收站，且私密日记只在用户开启“允许对私密日记使用 AI”时允许。
  static bool _aiReplyPrivacyAllowed(WidgetRef ref, Diary diary) {
    if (diary.isDeleted) return false;
    if (ref.watch(
      aiPreferencesProvider.select((p) => p.privacy.allowPrivate),
    )) {
      return true;
    }
    final private = ref.watch(aiPrivateDiaryIdsProvider).value;
    return private != null && !private.contains(diary.diaryId);
  }

  /// 是否可以发起新的 AI 回应（阅读式编辑页“更多 → AI 回应”动作）：
  /// AI 可用且回应模块开启、日记不在回收站、私密日记只在用户允许时。
  static bool aiReplyAvailable(WidgetRef ref, Diary diary) {
    if (!ref.watch(aiModuleAvailableProvider(AiModule.reply))) return false;
    return _aiReplyPrivacyAllowed(ref, diary);
  }

  /// AI 回应区要挂载的日记 id；不挂载时为 null。
  ///
  /// AI 功能总开关关闭、日记在回收站或私密日记未授权时为 null；AI 总开关
  /// 开启时挂载 `AiRepliesSection`：本机已配服务商且开启回应模块时展示完整
  /// 入口，否则仅在该篇已有保存的回应（例如经局域网同步而来）时只读展示
  /// 已有回应、无回应时不占位（且删除最后一条时保持挂载以正常弹出撤销提示）。
  static String? aiRepliesFor(WidgetRef ref, Diary diary) {
    if (!ref.watch(aiFeatureEnabledProvider)) return null;
    if (!_aiReplyPrivacyAllowed(ref, diary)) return null;
    return diary.diaryId;
  }

  /// 回应卡片上的“继续聊聊”：对话模块关闭时为 null。
  static ValueChanged<AiResultRow>? aiContinueChat(
    BuildContext context,
    WidgetRef ref,
  ) => ref.watch(aiModuleAvailableProvider(AiModule.chat))
      ? (AiResultRow reply) => unawaited(
          Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (_) => AiChatPage(seedReply: reply),
            ),
          ),
        )
      : null;

  /// “提到这篇的日记”；日记在回收站或没有日记提到它时为 null（不显示）。
  static DiaryPreviewBacklinks? backlinks(WidgetRef ref, Diary diary) {
    if (diary.isDeleted) return null;
    final target = DiaryLinkTarget.diary(diary.diaryId);
    final items = ref.watch(diaryPreviewBacklinksProvider(target)).value;
    if (items == null || items.isEmpty) {
      return null;
    }
    return DiaryPreviewBacklinks(target: target, items: items);
  }
}
