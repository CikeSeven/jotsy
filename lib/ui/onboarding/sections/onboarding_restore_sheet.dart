// “恢复已有的日记”来源选择底部面板。
//
// 按 `AppPlatform` 门控各平台能力：
// - 局域网迁移仅在 `AppPlatform.supportsLanSync` 展示；
// - “导入其他应用的日记”在不支持云端笔记登录的桌面端省略云端笔记描述。

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../core/services/app_platform.dart';
import '../../../l10n/app_localizations.dart';
import '../../widgets/app_modal/app_modal_bottom_sheet.dart';
import '../models/onboarding_state.dart';
import '../widgets/onboarding_common_widgets.dart';

/// 弹出“恢复已有的日记”来源选择面板，返回用户选中的恢复来源。
Future<OnboardingRestoreSource?> showOnboardingRestoreSourceSheet(
  BuildContext context,
) {
  return showAppModalBottomSheet<OnboardingRestoreSource>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (BuildContext sheetContext) =>
        const _OnboardingRestoreSourceSheet(),
  );
}

class _OnboardingRestoreSourceSheet extends StatelessWidget {
  const _OnboardingRestoreSourceSheet();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(12, 4, 12, 20 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  l10n.onboardingRestoreSheetTitle,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  l10n.onboardingRestoreSheetSubtitle,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
          _RestoreSourceRow(
            icon: FontAwesomeIcons.fileZipper,
            title: l10n.onboardingRestoreFileTitle,
            subtitle: l10n.onboardingRestoreFileDesc,
            onTap: () =>
                Navigator.of(context).pop(OnboardingRestoreSource.backupFile),
          ),
          _RestoreSourceRow(
            icon: FontAwesomeIcons.cloudArrowDown,
            title: l10n.onboardingRestoreCloudTitle,
            subtitle: l10n.onboardingRestoreCloudDesc,
            onTap: () =>
                Navigator.of(context).pop(OnboardingRestoreSource.cloud),
          ),
          if (AppPlatform.supportsLanSync)
            _RestoreSourceRow(
              icon: FontAwesomeIcons.wifi,
              title: l10n.onboardingRestoreLanTitle,
              subtitle: l10n.onboardingRestoreLanDesc,
              onTap: () =>
                  Navigator.of(context).pop(OnboardingRestoreSource.lanSync),
            ),
          _RestoreSourceRow(
            icon: FontAwesomeIcons.arrowRightArrowLeft,
            title: l10n.onboardingRestoreOtherTitle,
            subtitle: AppPlatform.supportsCloudNotesLogin
                ? l10n.onboardingRestoreOtherDesc
                : l10n.onboardingRestoreOtherDescDesktop,
            onTap: () =>
                Navigator.of(context).pop(OnboardingRestoreSource.otherApp),
          ),
        ],
      ),
    );
  }
}

class _RestoreSourceRow extends StatelessWidget {
  const _RestoreSourceRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final FaIconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              OnboardingIconTile(icon: icon),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FaIcon(
                FontAwesomeIcons.angleRight,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
