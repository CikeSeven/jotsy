import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../core/services/home_widgets/home_widget_content.dart';
import '../../../core/services/home_widgets/home_widget_gateway.dart';
import '../../../core/services/home_widgets/home_widget_settings.dart';
import '../../../core/services/home_widgets/home_widget_style.dart';
import '../../../core/services/settings_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../app_surface/models/app_surface_enums.dart';
import '../../app_surface/widgets/app_page_background.dart';
import '../../settings/widgets/settings_card_group.dart';
import '../../settings/widgets/settings_nav_tile.dart';
import '../../widgets/app_top_bar.dart';
import '../../widgets/form_width.dart';
import '../models/home_widget_cell_size.dart';
import '../providers/home_widget_providers.dart';
import '../widgets/home_widget_kind_labels.dart';
import 'home_widget_studio_page.dart';

/// 已放到桌面的小组件清单：点按任意一项进入工作室即时调整内容与外观。
class InstalledHomeWidgetsPage extends ConsumerStatefulWidget {
  const InstalledHomeWidgetsPage({super.key, required this.settingsService});

  final SettingsService settingsService;

  @override
  ConsumerState<InstalledHomeWidgetsPage> createState() =>
      _InstalledHomeWidgetsPageState();
}

class _InstalledHomeWidgetsPageState
    extends ConsumerState<InstalledHomeWidgetsPage> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (mounted) ref.invalidate(installedHomeWidgetsProvider);
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.invalidate(installedHomeWidgetsProvider);
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _openStudio(InstalledHomeWidget item) async {
    final size = HomeWidgetCellSize.fromActualDp(
      item.kind,
      item.widthDp,
      item.heightDp,
    );
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => HomeWidgetStudioPage(
          settingsService: widget.settingsService,
          kind: item.kind,
          widgetId: item.widgetId,
          initialSize: size,
        ),
      ),
    );
    if (mounted) ref.invalidate(installedHomeWidgetsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final installed =
        ref.watch(installedHomeWidgetsProvider).value ??
        const <InstalledHomeWidget>[];
    final settings = ref.watch(homeWidgetSettingsProvider);

    return AppPageBackground(
      area: AppBackgroundArea.settings,
      child: Builder(
        builder: (BuildContext context) => Scaffold(
          backgroundColor: AppPageBackdrop.pageColorOf(context),
          appBar: AppTopBar(
            contentMaxWidth: FormWidth.maxWidth,
            title: Text(l10n.homeWidgetsInstalledGroup),
            leading: IconButton(
              tooltip: l10n.commonBack,
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const FaIcon(FontAwesomeIcons.angleLeft, size: 18),
            ),
          ),
          body: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final side = FormWidth.extra(constraints.maxWidth);
              return ListView(
                padding: EdgeInsets.fromLTRB(side, 12, side, 32),
                children: <Widget>[
                  SettingsCardGroup(
                    children: <Widget>[
                      if (installed.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            l10n.homeWidgetsInstalledEmpty,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ),
                      for (final item in installed)
                        _InstalledTile(
                          item: item,
                          instance: settings.instanceFor(
                            item.widgetId,
                            item.kind,
                          ),
                          onTap: () => _openStudio(item),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _InstalledTile extends StatelessWidget {
  const _InstalledTile({
    required this.item,
    required this.instance,
    required this.onTap,
  });

  final InstalledHomeWidget item;
  final HomeWidgetInstance instance;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final content = instance.content;
    final title = content is QuickShortcutContent
        ? '${homeWidgetKindName(l10n, item.kind)} · ${quickCaptureActionName(l10n, content.action)}'
        : homeWidgetKindName(l10n, item.kind);
    final icon = content is QuickShortcutContent
        ? quickCaptureActionIcon(content.action)
        : homeWidgetKindIcon(item.kind);
    final actualSize = HomeWidgetCellSize.fromActualDp(
      item.kind,
      item.widthDp,
      item.heightDp,
    );
    final styleSummary = homeWidgetStyleSummary(l10n, instance.style);
    final subtitle = actualSize == null
        ? styleSummary
        : '${actualSize.label} · $styleSummary';
    return SettingsNavTile(
      icon: icon,
      title: title,
      subtitle: subtitle,
      onTap: onTap,
    );
  }
}

/// 已添加的小组件的一句话外观：配色 · 底色。
String homeWidgetStyleSummary(AppLocalizations l10n, HomeWidgetStyle style) {
  final palette = switch (style.palette) {
    HomeWidgetPalette.app => l10n.homeWidgetPaletteApp,
    HomeWidgetPalette.wallpaper => l10n.homeWidgetPaletteWallpaper,
    HomeWidgetPalette.seed => l10n.homeWidgetPaletteCustom,
  };
  final background = switch (style.background) {
    HomeWidgetBackground.surface => l10n.homeWidgetBackgroundSurface,
    HomeWidgetBackground.tonal => l10n.homeWidgetBackgroundTonal,
    HomeWidgetBackground.vivid => l10n.homeWidgetBackgroundVivid,
    HomeWidgetBackground.clear => l10n.homeWidgetBackgroundClear,
  };
  return '$palette · $background';
}
