/// 预览页留言的写入流程：写、改（文字与格式、心情与图片）、复制、删除
/// （可撤销）与点按留言里的链接。
///
/// 职责边界：输入为日记与留言行，读写经 [appDatabaseProvider]，反馈一律经
/// [HomeHintVisibilityScope.showTrackedSnackBar]（带撤销的提示
/// `persist: false`）；面板只负责挑选内容（`showDiaryCommentSheet`），不构建
/// 页面 UI。留言区由数据库流驱动，写入后自动刷新。
///
/// 数据库在打开面板之前取得：面板期间预览页可能被翻走或关闭，之后不再用
/// [WidgetRef]；每次 await 之后检查 `context.mounted` 再提示。
///
/// 写与改从打开面板到写库结束是局域网同步的阻塞者（[_whileEditing]）：编辑
/// 面板带入的是打开时的留言，同步在这期间改了它，保存会把旧文字写回去。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/diary_blocks/diary_link_target.dart';
import '../../../core/database/rich_text/inline_rich_text.dart';
import '../../../core/services/app_service.dart';
import '../../../core/services/editing_session_registry.dart';
import '../../../l10n/app_localizations.dart';
import '../../home/widgets/home_hint_visibility_scope.dart';
import '../../settings/widgets/external_link.dart';
import '../providers/diary_card_style_provider.dart';
import '../viewmodels/diary_comment_timeline.dart';
import 'diary_comment_images_controller.dart';
import 'diary_link_open_flow.dart';
import '../widgets/diary_comments/diary_comment_sheet.dart';

/// 撤销提示的时长，与日记页、归档页一致。
const Duration _undoDuration = Duration(seconds: 4);
const Duration _hintDuration = Duration(seconds: 2);

/// 在阻塞同步的登记里运行 [body]（面板 + 写库），结束（含失败）即注销；
/// 失败提示放在登记之外，提示显示期间不必挡住同步。
Future<T> _whileEditing<T>(Future<T> Function() body) async {
  final lease = EditingSessionRegistry.instance.beginEditing('diary-comment');
  try {
    return await body();
  } finally {
    lease.end();
  }
}

/// 给 [diary] 写一条留言：打开面板，保存后写库并轻震（动作生效，DESIGN
/// §4.3）。返回是否写下了；取消或失败为 false（失败时提示）。
/// [initialContent] 完整预填进面板，过长时由用户编辑，流程不截断文字；
/// [quote] 为从正文选区带入的引用片段与锚点；[onSaved] 在写库成功后回调新
/// 留言的业务 id。
Future<bool> writeDiaryComment(
  BuildContext context,
  WidgetRef ref, {
  required Diary diary,
  String initialContent = '',
  DiaryCommentQuote? quote,
  ValueChanged<String>? onSaved,
}) async {
  final l10n = context.l10n;
  final db = ref.read(appDatabaseProvider);
  final relative = diaryCommentRelativeLabel(
    l10n,
    diary.createdAt,
    DateTime.now(),
  );
  final moodOptions = ref.read(diaryCardMoodOptionsProvider);
  final ({bool ok, String? commentId})? result = await _whileEditing(() async {
    final draft = await showDiaryCommentSheet(
      context,
      title: '${l10n.diaryCommentSheetNew} · $relative',
      moodOptions: moodOptions,
      diaryId: diary.diaryId,
      initialDraft: DiaryCommentDraft(content: initialContent),
      initialQuote: quote,
    );
    if (draft == null) return null;
    try {
      final commentId = await db.addDiaryComment(
        diaryId: diary.diaryId,
        content: draft.content,
        runs: draft.runs,
        mood: draft.mood,
        images: draft.images,
        quote: draft.quote,
      );
      return (ok: true, commentId: commentId);
    } catch (_) {
      // 本次新复制的图片没有写进库，不留到媒体回收。
      await DiaryCommentImagesController.discardImages(draft.freshImages);
      return (ok: false, commentId: null);
    }
  });
  if (result == null) return false;
  if (!result.ok) {
    if (context.mounted) await _showHint(context, l10n.diaryCommentSaveFailed);
    return false;
  }
  unawaited(HapticFeedback.lightImpact());
  if (result.commentId case final id?) {
    onSaved?.call(id);
  }
  return true;
}

/// 编辑一条留言：面板里带入原来的文字、格式、心情与图片，有改动才写库
/// （记下编辑时间）。去掉的原有图片不在这里删文件，由媒体回收按引用处理。
Future<void> editDiaryComment(
  BuildContext context,
  WidgetRef ref, {
  required DiaryCommentRow comment,
}) async {
  final l10n = context.l10n;
  final db = ref.read(appDatabaseProvider);
  final moodOptions = ref.read(diaryCardMoodOptionsProvider);
  final bool? saved = await _whileEditing(() async {
    final draft = await showDiaryCommentSheet(
      context,
      title: l10n.diaryCommentSheetEdit,
      moodOptions: moodOptions,
      diaryId: comment.diaryId,
      initial: comment,
    );
    if (draft == null) return null;
    try {
      final changed = await db.updateDiaryComment(
        comment.commentId,
        content: draft.content,
        // 面板给出的就是全部格式：没有格式时传空表，清掉原来的。
        runs: draft.runs ?? const <InlineTextRun>[],
        mood: draft.mood,
        images: draft.images,
        quote: draft.quote,
        clearQuote: draft.quote == null,
      );
      if (changed) unawaited(HapticFeedback.lightImpact());
      return true;
    } catch (_) {
      await DiaryCommentImagesController.discardImages(draft.freshImages);
      return false;
    }
  });
  if (saved == false && context.mounted) {
    await _showHint(context, l10n.diaryCommentSaveFailed);
  }
}

/// 点按留言里的链接：日记 / 日记本链接经 [openDiaryLinkTarget]（[fromEditor]
/// 为阅读式编辑页：不打开日记本，回到首页会关掉正在写的这篇），网址经
/// [openExternalLink]（打不开时复制并提示）；认不出的地址不打开。
Future<void> openDiaryCommentLink(
  BuildContext context,
  WidgetRef ref,
  String href, {
  bool fromEditor = false,
}) async {
  final target = DiaryLinkTarget.tryParse(href);
  if (target != null) {
    await openDiaryLinkTarget(context, ref, target, fromEditor: fromEditor);
    return;
  }
  if (!isDiaryCommentLink(href)) return;
  await openExternalLink(context, href.trim());
}

/// 把留言文字复制到剪贴板并提示（只有图片的留言没有“复制”）。复制的是
/// 纯文字，格式与链接地址不带。
Future<void> copyDiaryComment(
  BuildContext context,
  DiaryCommentRow comment,
) async {
  final message = context.l10n.diaryCommentCopied;
  await Clipboard.setData(ClipboardData(text: comment.content));
  if (context.mounted) await _showHint(context, message);
}

/// 删除一条留言，提示里可撤销（原样写回，包括写下与编辑时间）。
Future<void> deleteDiaryComment(
  BuildContext context,
  WidgetRef ref, {
  required DiaryCommentRow comment,
}) async {
  final db = ref.read(appDatabaseProvider);
  final message = context.l10n.diaryCommentDeleted;
  final removed = await db.deleteDiaryComment(comment.commentId);
  if (removed == null || !context.mounted) return;
  if (await _showUndo(context, message)) {
    await db.restoreDiaryComment(removed);
  }
}

Future<void> _showHint(BuildContext context, String message) =>
    HomeHintVisibilityScope.showTrackedSnackBar(
      context: context,
      snackBar: SnackBar(content: Text(message), duration: _hintDuration),
    );

/// 带撤销按钮的提示；返回用户是否点了撤销。`persist: false` 让它到时关闭。
Future<bool> _showUndo(BuildContext context, String message) async {
  var undoRequested = false;
  final reason = await HomeHintVisibilityScope.showTrackedSnackBar(
    context: context,
    snackBar: SnackBar(
      content: Text(message),
      duration: _undoDuration,
      persist: false,
      action: SnackBarAction(
        label: context.l10n.commonUndo,
        onPressed: () => undoRequested = true,
      ),
    ),
  );
  return undoRequested || reason == SnackBarClosedReason.action;
}
