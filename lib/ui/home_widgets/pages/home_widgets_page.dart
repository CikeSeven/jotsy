import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../core/services/home_widgets/home_widget_content.dart';
import '../../../core/services/home_widgets/home_widget_gateway.dart';
import '../../../core/services/home_widgets/home_widget_kind.dart';
import '../../../core/services/home_widgets/home_widget_settings.dart';
import '../../../core/services/settings_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../app_surface/models/app_surface_enums.dart';
import '../../app_surface/widgets/app_page_background.dart';
import '../../settings/providers/app_features_provider.dart';
import '../../settings/widgets/settings_card_group.dart';
import '../../settings/widgets/settings_nav_tile.dart';
import '../../widgets/app_top_bar.dart';
import '../../widgets/desktop_horizontal_scroll.dart';
import '../../widgets/form_width.dart';
import '../controllers/home_widget_studio_controller.dart';
import '../controllers/home_widget_sync_controller.dart';
import '../models/home_widget_cell_size.dart';
import '../providers/home_widget_providers.dart';
import '../sections/home_widget_gallery_card.dart';
import '../sections/home_widget_pin_flow.dart';
import '../sections/home_widget_quick_shortcut_strip.dart';
import '../viewmodels/home_widget_native_config.dart';
import '../widgets/home_widget_kind_labels.dart';
import '../widgets/home_widget_preview_demand.dart';
import 'home_widget_studio_page.dart';
import 'installed_home_widgets_page.dart';

/// 设置 → 桌面小组件。
///
/// 上方是桌面已有小组件入口（收拢为一行概要，点进独立清单修改）；下方是
/// 带尺寸筛选与「单键快捷」横向条带的组件库。点按单键快捷直接放到桌面，
/// 点按组件卡片打开工作室（按筛选尺寸预置预览）。
class HomeWidgetsPage extends ConsumerStatefulWidget {
  const HomeWidgetsPage({super.key, required this.settingsService});

  final SettingsService settingsService;

  @override
  ConsumerState<HomeWidgetsPage> createState() => _HomeWidgetsPageState();
}

class _HomeWidgetsPageState extends ConsumerState<HomeWidgetsPage>
    with HomeWidgetPreviewDemandMixin {
  /// 尺寸筛选：null 表示全部。
  HomeWidgetCellSize? _selectedSize;
  bool _pinning = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.invalidate(installedHomeWidgetsProvider);
    });
  }

  Future<void> _openStudio(
    HomeWidgetKind kind, {
    int? widgetId,
    HomeWidgetCellSize? initialSize,
    HomeWidgetInstance? initialInstance,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => HomeWidgetStudioPage(
          settingsService: widget.settingsService,
          kind: kind,
          widgetId: widgetId,
          initialSize: initialSize,
          initialInstance: initialInstance,
        ),
      ),
    );
    // 从工作室回来时可能刚添加了一个（启动器确认框之后）。
    if (mounted) ref.invalidate(installedHomeWidgetsProvider);
  }

  Future<void> _openInstalled() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            InstalledHomeWidgetsPage(settingsService: widget.settingsService),
      ),
    );
    if (mounted) ref.invalidate(installedHomeWidgetsProvider);
  }

  Future<void> _pinQuickShortcut(QuickCaptureAction action) async {
    if (_pinning) return;
    _pinning = true;
    try {
      final instance = HomeWidgetInstance(
        kind: HomeWidgetKind.quickShortcut,
        content: QuickShortcutContent(action: action),
      );
      final result = await pinHomeWidgetInstance(
        context,
        settingsService: widget.settingsService,
        readSettings: () => ref.read(homeWidgetSettingsProvider),
        gateway: ref.read(homeWidgetGatewayProvider),
        instance: instance,
      );
      if (!mounted) return;
      if (result == HomeWidgetPinResult.pinned &&
          ref.exists(homeWidgetSyncControllerProvider)) {
        await ref.read(homeWidgetSyncControllerProvider)?.syncNow();
      }
      if (mounted) ref.invalidate(installedHomeWidgetsProvider);
    } finally {
      _pinning = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final features = ref.watch(appFeaturesProvider);
    final installed =
        ref.watch(installedHomeWidgetsProvider).value ??
        const <InstalledHomeWidget>[];
    final kinds = <HomeWidgetKind>[
      for (final kind in HomeWidgetKind.values)
        if (homeWidgetKindAvailable(kind, features)) kind,
    ];
    final availableSizes = <HomeWidgetCellSize>[
      for (final size in HomeWidgetCellSize.values)
        if (kinds.any(
          (HomeWidgetKind kind) =>
              HomeWidgetCellSize.sizesOf(kind).contains(size),
        ))
          size,
    ];
    final selectedSize =
        _selectedSize != null && availableSizes.contains(_selectedSize)
        ? _selectedSize
        : null;
    final showShortcutStrip =
        selectedSize == null ||
        selectedSize == HomeWidgetCellSize.s1x1 ||
        selectedSize == HomeWidgetCellSize.s2x1;

    return AppPageBackground(
      area: AppBackgroundArea.settings,
      child: Builder(
        builder: (BuildContext context) => Scaffold(
          backgroundColor: AppPageBackdrop.pageColorOf(context),
          appBar: AppTopBar(
            contentMaxWidth: FormWidth.maxWidth,
            title: Text(l10n.homeWidgetsTitle),
            leading: IconButton(
              tooltip: l10n.commonBack,
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const FaIcon(FontAwesomeIcons.angleLeft, size: 18),
            ),
          ),
          body: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final side = FormWidth.extra(constraints.maxWidth);
              final matched = selectedSize == null
                  ? const <HomeWidgetKind>[]
                  : <HomeWidgetKind>[
                      for (final kind in kinds)
                        if (HomeWidgetCellSize.sizesOf(
                          kind,
                        ).contains(selectedSize))
                          kind,
                    ];
              final useCompactCards =
                  selectedSize == HomeWidgetCellSize.s1x1 ||
                  selectedSize == HomeWidgetCellSize.s2x1;

              return ListView(
                padding: EdgeInsets.fromLTRB(side, 12, side, 32),
                children: <Widget>[
                  if (installed.isEmpty)
                    SettingsCardGroup(
                      title: l10n.homeWidgetsInstalledGroup,
                      children: <Widget>[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                          child: Text(
                            l10n.homeWidgetsInstalledEmpty,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    )
                  else
                    SettingsCardGroup(
                      children: <Widget>[
                        SettingsNavTile(
                          icon: FontAwesomeIcons.mobileScreen,
                          title: l10n.homeWidgetsInstalledGroup,
                          subtitle: l10n.homeWidgetsInstalledSummary(
                            installed.length,
                          ),
                          onTap: _openInstalled,
                        ),
                      ],
                    ),
                  const SizedBox(height: 22),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                    child: Text(
                      l10n.homeWidgetsGalleryGroup,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  _SizeFilterRow(
                    sizes: availableSizes,
                    selected: selectedSize,
                    onSelected: (HomeWidgetCellSize? next) =>
                        setState(() => _selectedSize = next),
                  ),
                  if (showShortcutStrip)
                    HomeWidgetQuickShortcutStrip(
                      onPin: _pinQuickShortcut,
                      onCustomize: (QuickCaptureAction action) => _openStudio(
                        HomeWidgetKind.quickShortcut,
                        initialSize: selectedSize,
                        initialInstance: HomeWidgetInstance(
                          kind: HomeWidgetKind.quickShortcut,
                          content: QuickShortcutContent(action: action),
                        ),
                      ),
                    ),
                  if (selectedSize == null) ...<Widget>[
                    for (final group in HomeWidgetGroup.values)
                      if (kinds.any((kind) => kind.group == group)) ...<Widget>[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                          child: Text(
                            homeWidgetGroupName(l10n, group),
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        for (final kind in kinds)
                          if (kind.group == group)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                              child: HomeWidgetGalleryCard(
                                kind: kind,
                                showNewBadge: kind == HomeWidgetKind.habits,
                                onTap: () => _openStudio(kind),
                              ),
                            ),
                      ],
                  ] else ...<Widget>[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          Text(
                            l10n.homeWidgetsSizeMatchTitle(selectedSize.label),
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            l10n.homeWidgetsSizeMatchCount(matched.length),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    for (final kind in matched)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: HomeWidgetGalleryCard(
                          kind: kind,
                          previewSize: selectedSize,
                          highlightedSize: selectedSize,
                          compact: useCompactCards,
                          showNewBadge: kind == HomeWidgetKind.habits,
                          onTap: () =>
                              _openStudio(kind, initialSize: selectedSize),
                        ),
                      ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _SizeFilterRow extends StatelessWidget {
  const _SizeFilterRow({
    required this.sizes,
    required this.selected,
    required this.onSelected,
  });

  final List<HomeWidgetCellSize> sizes;
  final HomeWidgetCellSize? selected;
  final ValueChanged<HomeWidgetCellSize?> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SizedBox(
      height: 40,
      child: DesktopHorizontalScroll(
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: <Widget>[
            ChoiceChip(
              label: Text(l10n.homeWidgetsFilterAll),
              selected: selected == null,
              onSelected: (_) => onSelected(null),
            ),
            for (final size in sizes) ...<Widget>[
              const SizedBox(width: 8),
              ChoiceChip(
                label: Text(size.label),
                selected: selected == size,
                onSelected: (_) => onSelected(selected == size ? null : size),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
