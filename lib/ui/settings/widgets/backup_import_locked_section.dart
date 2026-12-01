import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/expressive_motion.dart';
import '../../../core/services/backup_import_models.dart';
import '../../../core/services/journal_import_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../widgets/expressive_button_group.dart';
import 'choice_sheet_parts.dart';

/// 无法在本机创建或打开上锁日记本的原因。
enum BackupImportLockedUnavailableReason {
  /// 用户在功能管理里关闭了日记本功能。
  notebooksDisabled,

  /// 当前设备不支持身份验证且未设置应用密码（`!identityVerificationPossible`）。
  authUnavailable,
}

/// 导入方式面板里“上锁的日记”一节的输入与结果。
///
/// 只有来源中解析出上锁 / 私密日记（如天悦日记 `secret = 1`）时，调用方才构造它
/// 并传给 `chooseBackupImportMode`：
/// - 日记本功能开启且本机支持身份验证（`identityVerificationPossible`）时，
///   默认放入受保护的上锁日记本（`NotebookVisibility.locked`，首页与全局搜索
///   均自动排除），也可改选“暂不导入”；
/// - 否则无法建立或打开上锁日记本，默认“暂不导入”并按 [unavailableReason]
///   说明原因；只有用户显式切换为“按普通日记导入”（带醒目提示说明保护会丢失）
///   后才会导入。
class BackupImportLockedChoice {
  BackupImportLockedChoice({
    required this.lockedCount,
    required this.canUseLockedNotebook,
    this.unavailableReason,
    required this.lockedNotebookName,
    required this.previewFor,
    required JournalImportLockedMode initial,
  }) : selected = initial;

  /// 来源中处于上锁状态的日记篇数。
  final int lockedCount;

  /// 能否放入受保护的上锁日记本（须同时开启日记本功能且支持身份验证）。
  final bool canUseLockedNotebook;

  /// [canUseLockedNotebook] 为 false 时的具体原因。
  final BackupImportLockedUnavailableReason? unavailableReason;

  /// 放入上锁日记本时实际落入的本子名称（含本机已改名的既有上锁本）。
  final String lockedNotebookName;

  /// 给定文件夹与上锁选项时的预检结果（会话里已预先算好，同步取用）。
  final BackupArchivePreview Function(
    JournalImportFolderMode? folderMode,
    JournalImportLockedMode lockedMode,
  )
  previewFor;

  /// 当前所选方式，由面板写入。
  JournalImportLockedMode selected;
}

/// 两段按钮 + 随所选方式变化的保护说明；选择失去保护的方式时以 error 色警示。
class BackupImportLockedSection extends StatelessWidget {
  const BackupImportLockedSection({
    super.key,
    required this.lockedCount,
    required this.canUseLockedNotebook,
    this.unavailableReason,
    required this.lockedNotebookName,
    required this.selected,
    required this.onChanged,
  });

  final int lockedCount;
  final bool canUseLockedNotebook;
  final BackupImportLockedUnavailableReason? unavailableReason;
  final String lockedNotebookName;
  final JournalImportLockedMode selected;
  final ValueChanged<JournalImportLockedMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isWarning = selected == JournalImportLockedMode.importUnprotected;
    final hint = switch (selected) {
      JournalImportLockedMode.lockedNotebook =>
        l10n.backupImportLockedModeNotebookHint(
          lockedCount,
          lockedNotebookName,
        ),
      JournalImportLockedMode.skip when canUseLockedNotebook =>
        l10n.backupImportLockedModeSkipHint(lockedCount),
      JournalImportLockedMode.skip
          when unavailableReason ==
              BackupImportLockedUnavailableReason.authUnavailable =>
        l10n.backupImportLockedModeSkipNoAuthHint(lockedCount),
      JournalImportLockedMode.skip =>
        l10n.backupImportLockedModeSkipNoNotebooksHint(lockedCount),
      JournalImportLockedMode.importUnprotected =>
        l10n.backupImportLockedModeUnprotectedHint(lockedCount),
    };
    final segments = canUseLockedNotebook
        ? <ButtonSegment<JournalImportLockedMode>>[
            ButtonSegment<JournalImportLockedMode>(
              value: JournalImportLockedMode.lockedNotebook,
              label: Text(l10n.backupImportLockedModeNotebook),
            ),
            ButtonSegment<JournalImportLockedMode>(
              value: JournalImportLockedMode.skip,
              label: Text(l10n.backupImportLockedModeSkip),
            ),
          ]
        : <ButtonSegment<JournalImportLockedMode>>[
            ButtonSegment<JournalImportLockedMode>(
              value: JournalImportLockedMode.skip,
              label: Text(l10n.backupImportLockedModeSkip),
            ),
            ButtonSegment<JournalImportLockedMode>(
              value: JournalImportLockedMode.importUnprotected,
              label: Text(l10n.backupImportLockedModeUnprotected),
            ),
          ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ChoiceSheetSectionHeader(
          icon: FontAwesomeIcons.lock,
          label: l10n.backupImportLockedModeTitle,
        ),
        ExpressiveButtonGroup<JournalImportLockedMode>(
          minSegmentWidth: 110,
          segments: segments,
          selected: <JournalImportLockedMode>{selected},
          onSelectionChanged: (Set<JournalImportLockedMode> selection) =>
              onChanged(selection.single),
        ),
        const SizedBox(height: AppSpacing.s),
        AnimatedSize(
          duration: ExpressiveMotion.durationNonZero(
            context,
            ExpressiveMotion.medium,
          ),
          curve: ExpressiveMotion.effects,
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: Text(
              hint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: isWarning
                    ? colorScheme.error
                    : colorScheme.onSurfaceVariant,
                height: 1.35,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
