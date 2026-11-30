import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../core/database/app_database.dart';
import '../../../l10n/app_localizations.dart';
import '../../notebooks/providers/notebook_providers.dart';
import '../../notebooks/sections/notebook_choice_sheet.dart';
import '../../notebooks/viewmodels/notebook_book_layout.dart';
import '../../notebooks/viewmodels/notebook_tree.dart';
import '../../notebooks/viewmodels/notebook_tree_rows.dart';
import '../../notebooks/viewmodels/notebook_view.dart';
import '../../settings/widgets/settings_card_group.dart';
import '../../settings/widgets/settings_nav_tile.dart';
import 'home_widget_choice_sheet.dart';

/// 快速记录“写日记 / 拍照记 / 录音记”写进哪个日记本与章节：点开底部面板挑选。
///
/// 只列能写进去的本子（普通、非私密含继承、未合上）：私密日记本里的日记从
/// 桌面上一点就能新建，等于在桌面上留了一个私密本子的入口，所以不提供。
/// 选中的本子后来不能写了（删除、合上、变私密）时显示“不指定”且隐藏章节行，
/// 小组件与打开时也都按不指定处理；所选本子有章节时在下方显示“写进章节”
/// （默认“未分章”，章节后来被删除或转移时回落为“未分章”）。
class HomeWidgetNotebookChoice extends ConsumerWidget {
  const HomeWidgetNotebookChoice({
    super.key,
    required this.notebookId,
    required this.chapterId,
    required this.onChanged,
  });

  final String? notebookId;
  final String? chapterId;
  final void Function(String? notebookId, String? chapterId) onChanged;

  static bool _writable(NotebookView notebook) =>
      notebook.isManual && !notebook.isPrivate && !notebook.isClosed;

  /// 挑选：“不指定”与能写进去的本子（树序缩进、可收起；上级不能写时子本
  /// 往外提一级）。切换为其他本子或“不指定”时清空章节，重选同一本则保留。
  Future<void> _pickNotebook(
    BuildContext context,
    NotebookTree? tree,
    String? currentNotebookId,
    String? currentChapterId,
  ) async {
    final l10n = context.l10n;
    final picked = await showNotebookChoiceSheet(
      context,
      title: l10n.homeWidgetQuickNotebook,
      rows: tree == null
          ? const <NotebookTreeRow>[]
          : notebookTreeRows(tree, include: _writable),
      selectedId: currentNotebookId,
      lead: NotebookChoiceLead(
        label: l10n.homeWidgetQuickNotebookNone,
        icon: FontAwesomeIcons.ban,
      ),
      leadSelected: currentNotebookId == null,
      iconOf: (_) => FontAwesomeIcons.book,
    );
    if (picked == null) return;
    final nextNotebookId = picked.notebookId;
    final nextChapterId =
        nextNotebookId != null && nextNotebookId == currentNotebookId
        ? currentChapterId
        : null;
    onChanged(nextNotebookId, nextChapterId);
  }

  /// 挑选目标日记本里的章节：空串代表“未分章”，划掉关闭返回 null 不改。
  Future<void> _pickChapter(
    BuildContext context,
    NotebookView notebook,
    String? currentChapterId,
  ) async {
    final l10n = context.l10n;
    final picked = await showHomeWidgetChoiceSheet<String>(
      context,
      title: l10n.homeWidgetQuickChapter,
      selected: currentChapterId ?? '',
      choices: <HomeWidgetChoice<String>>[
        HomeWidgetChoice<String>(
          value: '',
          label: l10n.notebookChapterUnassigned,
          icon: FontAwesomeIcons.folderMinus,
        ),
        for (final chapter in notebook.payload.chapters)
          HomeWidgetChoice<String>(
            value: chapter.id,
            label: chapter.title,
            icon: FontAwesomeIcons.folder,
          ),
      ],
    );
    if (picked == null) return;
    onChanged(notebook.id, picked.isEmpty ? null : picked);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final tree = ref.watch(notebookTreeProvider);
    final id = notebookId;
    final selected = id == null ? null : tree?[id];
    final current = selected != null && _writable(selected) ? selected : null;
    final chapters = current?.payload.chapters ?? const <NotebookChapter>[];
    final validChapterId = validNotebookChapterId(chapters, chapterId);
    final selectedChapter = validChapterId == null
        ? null
        : chapters.where((chapter) => chapter.id == validChapterId).firstOrNull;
    final notebookTile = SettingsNavTile(
      icon: FontAwesomeIcons.book,
      title: l10n.homeWidgetQuickNotebook,
      value: current?.name ?? l10n.homeWidgetQuickNotebookNone,
      onTap: () => _pickNotebook(context, tree, current?.id, validChapterId),
    );
    if (current == null || chapters.isEmpty) {
      return notebookTile;
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        notebookTile,
        const SettingsCardGroupDivider(),
        SettingsNavTile(
          icon: FontAwesomeIcons.folder,
          title: l10n.homeWidgetQuickChapter,
          value: selectedChapter?.title ?? l10n.notebookChapterUnassigned,
          onTap: () => _pickChapter(context, current, validChapterId),
        ),
      ],
    );
  }
}
