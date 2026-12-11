import 'package:flutter/material.dart';

import '../../../core/database/mind_map/mind_map_ops.dart';
import '../../../core/database/mind_map/mind_map_rich_text.dart';
import '../../../core/database/mind_map/mind_map_schema.dart';
import '../../../utils/text_truncate.dart';
import '../../diaries/controllers/diary_link_editing.dart';
import '../../diaries/widgets/diary_link_dialog.dart';
import 'mind_map_editing_controller.dart';

/// 导图主题的行内链接编辑流程：复用正文与留言共用的 [showDiaryLinkDialog]
/// （网址 / 日记 / 日记本），把链接写入节点文字的 `delta` 行内 `href`，
/// 并平滑兼容旧版节点级 `node.href`。
///
/// - 编辑文字途中调用：快照当前选区（光标在或紧挨着一段行内链接时扩为整段
///   链接），先暂离编辑弹出对话框，确认后一步撤销写回行内链接并自动恢复原
///   节点编辑与目标光标位置；
/// - 非编辑态调用（工具坞 / 长按或右键菜单）：对整条节点文字设 / 改 / 移
///   除行内链接，空节点直接插入带链接的文字；同时清掉被替代的旧 `node.href`。
Future<void> editMindMapInlineLink(
  BuildContext context,
  MindMapEditingController controller,
  String id, {
  String? excludeDiaryId,
}) async {
  final node = controller.document.index[id];
  if (node == null || controller.readOnly) return;

  final wasEditing = controller.editingId == id;
  final editingText = wasEditing ? controller.textSession.current : null;
  final runs = mindMapRunsOf(node);
  final legacyHref = node.href?.trim();
  final hasLegacy = legacyHref != null && legacyHref.isNotEmpty;

  late final int start;
  late final int end;
  String? initialHref;
  var editingLegacyWhole = false;

  if (wasEditing && editingText != null && editingText.selection.isValid) {
    final selection = editingText.selection;
    final inlineLink = inlineLinkRangeAt(runs, selection.start, selection.end);
    if (inlineLink != null) {
      start = inlineLink.start;
      end = inlineLink.end;
      initialHref = inlineLink.href;
    } else if (hasLegacy) {
      // 旧版节点级 href 作用在整条主题文字上：编辑态迁移为行内链接时绑定
      // 原有整段文字，避免把预填 URL 插进光标处破坏原主题文字。
      start = 0;
      end = node.text.length;
      initialHref = legacyHref;
      editingLegacyWhole = true;
    } else {
      start = selection.start;
      end = selection.end;
    }
  } else {
    // 非编辑态：若整条文字就是单段链接（或只有一段行内链接），沿用其地址；
    // 否则回落到旧版节点级 href。
    final linkedRuns = <InlineTextRun>[
      for (final run in runs)
        if ((run.marks.href ?? '').trim().isNotEmpty) run,
    ];
    final singleInlineHref = linkedRuns.length == 1
        ? linkedRuns.single.marks.href
        : null;
    start = 0;
    end = node.text.length;
    if (singleInlineHref != null) {
      initialHref = singleInlineHref;
    } else if (hasLegacy) {
      initialHref = legacyHref;
      editingLegacyWhole = true;
    }
  }

  final fallbackCaret = wasEditing
      ? (editingText?.selection.isValid == true
            ? editingText!.selection.extentOffset
            : node.text.length)
      : null;

  if (wasEditing) controller.stopEditing();

  final choice = await showDiaryLinkDialog(
    context,
    initialHref: initialHref,
    linkTargets: true,
    excludeDiaryId: excludeDiaryId,
  );

  if (!context.mounted || !controller.document.index.contains(id)) return;
  if (choice == null) {
    if (wasEditing) controller.startEditing(id, caretOffset: fallbackCaret);
    return;
  }

  final latest = controller.document.index[id]!;
  final latestRuns = mindMapRunsOf(latest);
  final clampedStart = editingLegacyWhole
      ? 0
      : start.clamp(0, latest.text.length);
  final clampedEnd = editingLegacyWhole
      ? latest.text.length
      : end.clamp(clampedStart, latest.text.length);
  int caretAfter = clampedEnd;

  List<InlineTextRun> nextRuns = latestRuns;
  var clearLegacy = editingLegacyWhole || !wasEditing;

  switch (choice) {
    case DiaryWebLinkChoice(:final url) when url.isEmpty:
      nextRuns = setRunsLink(latestRuns, clampedStart, clampedEnd, null);
      clearLegacy = true;
    case DiaryWebLinkChoice(:final url) when clampedStart == clampedEnd:
      nextRuns = replaceRunsRange(
        latestRuns,
        clampedStart,
        clampedEnd,
        url,
        InlineTextMarks(href: url),
      );
      caretAfter = clampedStart + url.length;
    case DiaryWebLinkChoice(:final url):
      nextRuns = setRunsLink(latestRuns, clampedStart, clampedEnd, url);
      caretAfter = clampedEnd;
    case DiaryRemoveLinkChoice():
      nextRuns = setRunsLink(latestRuns, clampedStart, clampedEnd, null);
      clearLegacy = true;
    case DiaryTargetLinkChoice(:final candidate)
        when clampedStart == clampedEnd:
      final label = diaryLinkSingleLine(candidate.label);
      if (label.isNotEmpty) {
        nextRuns = replaceRunsRange(
          latestRuns,
          clampedStart,
          clampedEnd,
          label,
          InlineTextMarks(href: candidate.target.toHref()),
        );
        caretAfter = clampedStart + label.length;
      }
    case DiaryTargetLinkChoice(:final candidate):
      nextRuns = setRunsLink(
        latestRuns,
        clampedStart,
        clampedEnd,
        candidate.target.toHref(),
      );
      caretAfter = clampedEnd;
  }

  final rawText = inlineRunsText(nextRuns);
  final clippedText = truncateCodeUnits(rawText, kMindMapMaxTextLength);
  final clippedRuns = clippedText.length == rawText.length
      ? nextRuns
      : sliceInlineRuns(nextRuns, 0, clippedText.length);
  final nextDelta = encodeInlineDelta(clippedRuns);

  controller.commit(
    MindMapOps.updateNode(
      controller.document,
      id,
      (n) => n.copyWith(
        text: clippedText,
        delta: nextDelta,
        href: clearLegacy ? null : n.href,
      ),
    ),
    animate: false,
  );

  if (wasEditing && controller.document.index.contains(id)) {
    controller.startEditing(
      id,
      caretOffset: caretAfter.clamp(0, clippedText.length),
    );
  }
}
