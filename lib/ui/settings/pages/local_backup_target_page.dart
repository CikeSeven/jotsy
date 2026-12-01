import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../core/services/app_service.dart';
import '../../../core/services/cloud_backup_incremental_prune.dart';
import '../../../core/services/cloud_backup_models.dart';
import '../../../core/services/local_backup_models.dart';
import '../../../core/services/local_backup_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../app_surface/models/app_surface_enums.dart';
import '../../app_surface/widgets/app_page_background.dart';
import '../../home/widgets/home_hint_visibility_scope.dart';
import '../../widgets/action_loading_overlay.dart';
import '../../widgets/app_top_bar.dart';
import '../../widgets/delayed_loading_gate.dart';
import '../../widgets/expressive_menu/expressive_menu_button.dart';
import '../../widgets/expressive_menu/expressive_menu_item.dart';
import '../../widgets/form_width.dart';
import '../controllers/local_backup_controller.dart';
import '../controllers/local_backup_failure.dart';
import '../sections/local_backup_folder_card.dart';
import '../sections/local_backup_list_section.dart';
import '../sections/local_backup_policy_section.dart';

/// 单个本地备份文件夹的管理页：目录健康与空间卡、立即备份操作行、备份策略
/// 与定时设置、加密密码管理，以及备份历史列表（支持恢复、完整性校验、导出与删除）。
///
/// 职责边界：只负责装配与忙碌/提示出口，业务编排见 [LocalBackupController]。
class LocalBackupTargetPage extends ConsumerStatefulWidget {
  const LocalBackupTargetPage({super.key, required this.target});

  final LocalBackupTarget target;

  @override
  ConsumerState<LocalBackupTargetPage> createState() =>
      _LocalBackupTargetPageState();
}

class _LocalBackupTargetPageState extends ConsumerState<LocalBackupTargetPage>
    implements LocalBackupHost {
  late final LocalBackupController _controller = LocalBackupController(this);
  late LocalBackupTarget _target = widget.target;
  LocalBackupFolderHealth? _health;
  LocalBackupListing? _listing;
  LocalBackupTarget? _listingTarget;
  bool _listLoading = false;
  String? _listError;
  int _loadGeneration = 0;
  bool _busy = false;
  String _busyText = '';

  @override
  bool get busy => _busy;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadStatusAndList());
  }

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

  Future<void> _loadStatusAndList({bool showBusy = false}) async {
    final generation = ++_loadGeneration;
    final service = await ref.read(localBackupServiceProvider.future);
    if (!mounted || generation != _loadGeneration) return;
    final current = service.targets.targetById(_target.id) ?? _target;
    if (showBusy) {
      setBusy(true, context.l10n.localBackupBusyRefresh);
    } else {
      setState(() {
        _listLoading = true;
        _listError = null;
      });
    }
    try {
      final health = await service.checkHealth(current);
      if (!mounted || generation != _loadGeneration) return;
      final refreshedTarget = service.targets.targetById(current.id) ?? current;
      setState(() {
        _target = refreshedTarget;
        _health = health;
      });
      if (!health.accessible) {
        setState(() {
          _listing = null;
          _listingTarget = null;
          _listError = describeLocalBackupFailureKind(
            context.l10n,
            health.failure ?? LocalBackupFailure.folderNotFound,
          );
        });
        return;
      }
      final listing = await service.listBackups(refreshedTarget);
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _listing = listing;
          _listingTarget = refreshedTarget;
          _listError = null;
        });
      }
    } catch (error) {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _listing = null;
          _listingTarget = null;
          _listError = describeLocalBackupError(context.l10n, error);
        });
      }
    } finally {
      if (mounted && generation == _loadGeneration) {
        if (showBusy) {
          setBusy(false);
        } else {
          setState(() => _listLoading = false);
        }
      }
    }
  }

  Future<void> _backupIncremental() async {
    if (await _controller.backupIncremental(_target)) {
      await _loadStatusAndList();
    }
  }

  Future<void> _backupFullZip({required bool useConfiguredPassword}) async {
    if (await _controller.backupFullZip(
      _target,
      useConfiguredPassword: useConfiguredPassword,
    )) {
      await _loadStatusAndList();
    }
  }

  Future<void> _changeFolder() async {
    final updated = await _controller.changeFolder(_target);
    if (updated != null && mounted) {
      // 切换目录后立即清空上一目录的备份列表与健康态并递增请求代次，
      // 防止新列表返回前或读取失败时残留旧条目并误删新目录中的同名文件。
      _loadGeneration++;
      setState(() {
        _target = updated;
        _health = null;
        _listing = null;
        _listingTarget = null;
        _listError = null;
        _listLoading = true;
      });
      await _loadStatusAndList();
    }
  }

  Future<void> _rename() async {
    if (await _controller.renameTarget(_target)) {
      final service = await ref.read(localBackupServiceProvider.future);
      final refreshed = service.targets.targetById(_target.id);
      if (refreshed != null && mounted) {
        setState(() => _target = refreshed);
      }
    }
  }

  Future<void> _cleanStale() async {
    if (await _controller.cleanStaleFiles(_target)) {
      await _loadStatusAndList();
    }
  }

  Future<void> _remove() async {
    if (await _controller.removeTarget(_target) && mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _deleteZip(CloudBackupEntry entry) async {
    if (await _controller.deleteZip(_target, entry)) {
      await _loadStatusAndList();
    }
  }

  Future<void> _deleteIncremental(IncrementalSnapshotRef snapshot) async {
    if (await _controller.deleteIncremental(_target, snapshot)) {
      await _loadStatusAndList();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final service = ref.watch(localBackupServiceProvider).value;
    final settingsAsync = ref.watch(localBackupSettingsServiceProvider);
    final liveTarget = settingsAsync.value?.targetById(_target.id) ?? _target;

    return PopScope(
      canPop: !_busy,
      child: AppPageBackground(
        area: AppBackgroundArea.settings,
        child: Builder(
          builder: (BuildContext context) => Scaffold(
            backgroundColor: AppPageBackdrop.pageColorOf(context),
            appBar: AppTopBar(
              contentMaxWidth: FormWidth.maxWidth,
              title: Text(liveTarget.name),
              leading: IconButton(
                tooltip: l10n.commonBack,
                onPressed: _busy
                    ? null
                    : () => Navigator.of(context).maybePop(),
                icon: const FaIcon(FontAwesomeIcons.angleLeft, size: 18),
              ),
              actions: <Widget>[
                ExpressiveMenuButton(
                  tooltip: l10n.localBackupMoreActions,
                  enabled: !_busy,
                  icon: const FaIcon(
                    FontAwesomeIcons.ellipsisVertical,
                    size: 16,
                  ),
                  items: <Widget>[
                    ExpressiveMenuItem(
                      leadingIcon: const FaIcon(FontAwesomeIcons.pen),
                      onPressed: _rename,
                      child: Text(l10n.localBackupRenameAction),
                    ),
                    ExpressiveMenuItem(
                      leadingIcon: const FaIcon(FontAwesomeIcons.folderOpen),
                      onPressed: _changeFolder,
                      child: Text(l10n.localBackupChangeFolderAction),
                    ),
                    ExpressiveMenuItem(
                      leadingIcon: const FaIcon(FontAwesomeIcons.broom),
                      onPressed: _cleanStale,
                      child: Text(l10n.localBackupCleanAction),
                    ),
                    ExpressiveMenuItem(
                      leadingIcon: const FaIcon(FontAwesomeIcons.trashCan),
                      destructive: true,
                      onPressed: _remove,
                      child: Text(l10n.localBackupRemoveAction),
                    ),
                  ],
                ),
              ],
            ),
            body: Stack(
              children: <Widget>[
                if (service != null)
                  ValueListenableBuilder<List<LocalBackupTarget>>(
                    valueListenable: service.targets.targetsNotifier,
                    builder: (context, _, _) {
                      final current =
                          service.targets.targetById(_target.id) ?? _target;
                      return _buildBody(context, service, current);
                    },
                  )
                else
                  _buildBody(context, null, liveTarget),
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

  Widget _buildBody(
    BuildContext context,
    LocalBackupService? service,
    LocalBackupTarget current,
  ) {
    final l10n = context.l10n;
    final isIncrementalPrimary =
        current.options.mode == LocalBackupMode.incremental;
    // 只有当前列表归属于同一底层目录时才展示与允许操作，避免切换目录尚未
    // 重新加载完成时残留旧目录条目。
    final matchesDestination =
        _listingTarget != null && _listingTarget!.sameDestinationAs(current);
    final effectiveListing = matchesDestination ? _listing : null;
    final effectiveHealth = _target.sameDestinationAs(current) ? _health : null;
    final effectiveLoading =
        _listLoading || (effectiveListing == null && _listError == null);
    final writable = !effectiveLoading && (effectiveHealth?.isHealthy ?? false);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final side = FormWidth.gutter(constraints.maxWidth);
        return ListView(
          padding: EdgeInsets.fromLTRB(
            side,
            AppSpacing.m,
            side,
            AppSpacing.xxl,
          ),
          children: <Widget>[
            LocalBackupFolderCard(
              target: current,
              health: effectiveHealth,
              listing: effectiveListing,
              onChangeFolder: _changeFolder,
              onOpenFolder: () => _controller.openInFileManager(current),
            ),
            const SizedBox(height: AppSpacing.l),
            Wrap(
              spacing: AppSpacing.s,
              runSpacing: AppSpacing.s,
              children: <Widget>[
                if (isIncrementalPrimary) ...<Widget>[
                  FilledButton.icon(
                    onPressed: writable ? _backupIncremental : null,
                    icon: const FaIcon(FontAwesomeIcons.layerGroup, size: 14),
                    label: Text(l10n.localBackupBackupNow),
                  ),
                  OutlinedButton.icon(
                    onPressed: writable
                        ? () => _backupFullZip(useConfiguredPassword: false)
                        : null,
                    icon: const FaIcon(FontAwesomeIcons.fileZipper, size: 14),
                    label: Text(l10n.localBackupBackupFullZip),
                  ),
                ] else ...<Widget>[
                  FilledButton.icon(
                    onPressed: writable
                        ? () => _backupFullZip(useConfiguredPassword: true)
                        : null,
                    icon: const FaIcon(FontAwesomeIcons.fileZipper, size: 14),
                    label: Text(l10n.localBackupBackupNow),
                  ),
                  OutlinedButton.icon(
                    onPressed: writable ? _backupIncremental : null,
                    icon: const FaIcon(FontAwesomeIcons.layerGroup, size: 14),
                    label: Text(l10n.localBackupBackupIncremental),
                  ),
                ],
                OutlinedButton.icon(
                  onPressed: () => _loadStatusAndList(showBusy: true),
                  icon: const FaIcon(FontAwesomeIcons.rotate, size: 14),
                  label: Text(l10n.localBackupRefresh),
                ),
              ],
            ),
            if (service != null) ...<Widget>[
              const SizedBox(height: AppSpacing.xl),
              LocalBackupPolicySection(
                service: service,
                targetId: current.id,
                onUpdateOptions: _controller.updateOptions,
                onConfigureZipPassword: _controller.configureFullZipPassword,
                onForgetIncrementalChain: _controller.forgetIncrementalChain,
              ),
            ],
            const SizedBox(height: AppSpacing.xl),
            LocalBackupListSection(
              listing: effectiveListing,
              loading: effectiveLoading,
              enabled: !effectiveLoading && !_busy,
              error: _listError,
              onRestoreZip: (entry) => _controller.restoreZip(current, entry),
              onVerifyZip: (entry) => _controller.verifyZip(current, entry),
              onExportZipCopy: (entry) =>
                  _controller.exportZipCopy(current, entry),
              onDeleteZip: _deleteZip,
              onRestoreIncremental: (snapshot) =>
                  _controller.restoreIncremental(current, snapshot),
              onVerifyIncremental: (snapshot) =>
                  _controller.verifyIncremental(current, snapshot),
              onExportIncrementalAsZip: (snapshot) =>
                  _controller.exportIncrementalAsZip(current, snapshot),
              onDeleteIncremental: _deleteIncremental,
            ),
          ],
        );
      },
    );
  }
}
