import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../core/services/app_service.dart';
import '../../../core/services/local_backup_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../app_surface/models/app_surface_enums.dart';
import '../../app_surface/widgets/app_card_surface.dart';
import '../../app_surface/widgets/app_page_background.dart';
import '../../home/widgets/home_hint_visibility_scope.dart';
import '../../widgets/action_loading_overlay.dart';
import '../../widgets/app_top_bar.dart';
import '../../widgets/delayed_loading_gate.dart';
import '../../widgets/delayed_loading_indicator.dart';
import '../../widgets/form_width.dart';
import '../controllers/local_backup_controller.dart';
import '../controllers/local_backup_failure.dart';
import '../widgets/local_backup_labels.dart';
import '../widgets/local_backup_state_builder.dart';
import '../widgets/settings_card_group.dart';
import 'local_backup_target_page.dart';

/// 本地备份首页：已配置的本地备份文件夹列表与“选择备份文件夹”入口。
///
/// 职责边界：
/// - 只做页面装配与忙碌/提示出口，目录选取与业务编排在 [LocalBackupController]；
/// - 列表随 `LocalBackupSettingsService.targetsNotifier` 实时刷新；
/// - 开着自动备份的位置在列表行直接展示上次自动备份状态（失败用 error 色）。
class LocalBackupPage extends ConsumerStatefulWidget {
  const LocalBackupPage({super.key});

  @override
  ConsumerState<LocalBackupPage> createState() => _LocalBackupPageState();
}

class _LocalBackupPageState extends ConsumerState<LocalBackupPage>
    implements LocalBackupHost {
  late final LocalBackupController _controller = LocalBackupController(this);
  bool _busy = false;
  String _busyText = '';

  @override
  bool get busy => _busy;

  @override
  void setBusy(bool busy, [String text = '']) {
    if (!mounted) return;
    setState(() {
      _busy = busy;
      if (busy) _busyText = text;
    });
  }

  @override
  void showSnack(String message) {
    unawaited(
      HomeHintVisibilityScope.showTrackedSnackBar(
        context: context,
        snackBar: SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 2),
        ),
      ),
    );
  }

  Future<void> _addFolder() async {
    final target = await _controller.addFolder();
    if (target != null && mounted) {
      _openTarget(target);
    }
  }

  void _openTarget(LocalBackupTarget target) {
    if (_busy) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) =>
            LocalBackupTargetPage(target: target),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final settingsAsync = ref.watch(localBackupSettingsServiceProvider);
    return PopScope(
      canPop: !_busy,
      child: AppPageBackground(
        area: AppBackgroundArea.settings,
        child: Builder(
          builder: (BuildContext context) => Scaffold(
            backgroundColor: AppPageBackdrop.pageColorOf(context),
            appBar: AppTopBar(
              contentMaxWidth: FormWidth.maxWidth,
              title: Text(l10n.localBackupTitle),
              leading: IconButton(
                tooltip: l10n.commonBack,
                onPressed: _busy
                    ? null
                    : () => Navigator.of(context).maybePop(),
                icon: const FaIcon(FontAwesomeIcons.angleLeft, size: 18),
              ),
            ),
            body: Stack(
              children: <Widget>[
                settingsAsync.when(
                  data: (settings) =>
                      ValueListenableBuilder<List<LocalBackupTarget>>(
                        valueListenable: settings.targetsNotifier,
                        builder: (context, targets, _) =>
                            _buildContent(context, targets),
                      ),
                  loading: () => const DelayedLoadingIndicator(),
                  error: (error, _) => ListView(
                    padding: const EdgeInsets.all(AppSpacing.l),
                    children: <Widget>[
                      Text(describeLocalBackupError(l10n, error)),
                    ],
                  ),
                ),
                Positioned.fill(
                  child: ActionLoadingOverlay(
                    visible: _busy,
                    label: _busyText,
                    semanticLabel: l10n.localBackupBusyLabel,
                    revealDelay: DelayedLoadingGate.defaultDelay,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context, List<LocalBackupTarget> targets) {
    final l10n = context.l10n;
    final service = ref.watch(localBackupServiceProvider).value;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final side = FormWidth.extra(constraints.maxWidth);
        return ListView(
          padding: EdgeInsets.fromLTRB(
            side,
            AppSpacing.m,
            side,
            AppSpacing.xxl,
          ),
          children: <Widget>[
            if (targets.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.l),
                child: AppCardSurface(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.xl),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            FaIcon(
                              FontAwesomeIcons.hardDrive,
                              size: 18,
                              color: colors.primary,
                            ),
                            const SizedBox(width: AppSpacing.s),
                            Expanded(
                              child: Text(
                                l10n.localBackupEmptyTitle,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.m),
                        Text(
                          l10n.localBackupEmptyBody,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              SettingsCardGroup(
                children: <Widget>[
                  for (final target in targets)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.l,
                        vertical: AppSpacing.xs,
                      ),
                      leading: const FaIcon(
                        FontAwesomeIcons.folderClosed,
                        size: 16,
                      ),
                      title: Text(
                        target.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            target.displayPath,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            localBackupTargetPolicySummary(
                              l10n,
                              target.options,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          if (service != null && target.options.autoBackup)
                            LocalAutoBackupTileStatus(
                              service: service,
                              targetId: target.id,
                            ),
                        ],
                      ),
                      trailing: const FaIcon(
                        FontAwesomeIcons.angleRight,
                        size: 14,
                      ),
                      onTap: () => _openTarget(target),
                    ),
                ],
              ),
            const SizedBox(height: AppSpacing.l),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.l),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  onPressed: _addFolder,
                  icon: const FaIcon(FontAwesomeIcons.folderPlus, size: 14),
                  label: Text(l10n.localBackupAddFolder),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.l),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxl),
              child: Text(
                l10n.localBackupHint,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
