import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/expressive_surfaces.dart';
import '../../../core/services/app_platform.dart';
import '../../app_surface/widgets/app_glass_scope.dart';
import '../../app_surface/widgets/app_glass_surface.dart';
import '../../app_surface/widgets/app_page_backdrop.dart';
import '../../widgets/desktop_horizontal_scroll.dart';
import '../../widgets/form_width.dart';
import '../../widgets/search_pill_field.dart';
import '../../widgets/width_layout_builder.dart';
import '../models/settings_search_entry.dart';
import '../widgets/settings_search_chip.dart';

/// 设置搜索页顶栏：返回按钮 + 胶囊搜索框（[SearchPillField]）+ 分类筛选胶囊行。
///
/// 材质遵循 `AppGlassComponent.topBars`：开启玻璃顶栏时整条栏为玻璃表面，
/// 否则为实色顶栏（不透出图片背景）。宽窗口下与下方 720dp 内容列对齐。
/// 桌面端支持 ↑ / ↓ 在结果间移动焦点、Enter 触发打开、Esc 依次清空搜索词 /
/// 分类筛选或关闭搜索页。
class SettingsSearchTopBar extends StatelessWidget {
  const SettingsSearchTopBar({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.autofocus,
    required this.topSafeInset,
    required this.categories,
    required this.selectedCategory,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
    required this.onClose,
    required this.onSelectCategory,
    required this.onMoveFocus,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool autofocus;
  final double topSafeInset;
  final List<SettingsSearchCategory> categories;
  final SettingsSearchCategory? selectedCategory;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmitted;
  final VoidCallback onClear;
  final VoidCallback onClose;
  final ValueChanged<SettingsSearchCategory?> onSelectCategory;
  final ValueChanged<int> onMoveFocus;

  @override
  Widget build(BuildContext context) {
    final glass = AppGlass.of(context);
    final isGlass = glass.isGlass(AppGlassComponent.topBars);
    final content = Builder(
      builder: (BuildContext context) => _buildContent(context),
    );
    if (isGlass) {
      return AppGlassSurface(
        component: AppGlassComponent.topBars,
        showBorder: false,
        bottomHairline: glass.hairline,
        child: content,
      );
    }
    return ColoredBox(
      color: AppPageBackdrop.solidBarColorOf(context),
      child: content,
    );
  }

  Widget _buildContent(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final isLight = scheme.brightness == Brightness.light;
    return Padding(
      padding: EdgeInsets.only(top: topSafeInset),
      child: WidthLayoutBuilder(
        builder: (BuildContext context, double maxWidth) {
          final gutter = FormWidth.gutter(maxWidth);
          // 返回按钮自带 48dp 触控区，视觉图标已有留白，左侧收 4 与列表对齐。
          final startInset = gutter - 4;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  startInset,
                  6,
                  gutter,
                  0,
                ),
                child: Row(
                  children: <Widget>[
                    IconButton(
                      tooltip: l10n.commonBack,
                      onPressed: onClose,
                      icon: const FaIcon(FontAwesomeIcons.angleLeft, size: 18),
                    ),
                    const SizedBox(width: 2),
                    Expanded(
                      child: Focus(
                        canRequestFocus: false,
                        skipTraversal: true,
                        onKeyEvent: _handleKey,
                        child: SearchPillField(
                          controller: controller,
                          focusNode: focusNode,
                          autofocus: autofocus,
                          hintText: l10n.settingsSearchHint,
                          fill: isLight
                              ? ExpressiveSurfaces.cardColor(scheme)
                              : scheme.surfaceContainerHigh,
                          idleOutline: ExpressiveSurfaces.cardBorderColor(
                            scheme,
                          ),
                          onChanged: onChanged,
                          onSubmitted: (_) => onSubmitted(),
                          onClear: () {
                            onClear();
                            focusNode.requestFocus();
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              DesktopHorizontalScroll(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.symmetric(horizontal: gutter),
                  child: Row(
                    children: <Widget>[
                      for (var i = 0; i < categories.length; i++) ...<Widget>[
                        if (i > 0) const SizedBox(width: 8),
                        _buildCategoryChip(l10n, categories[i]),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCategoryChip(
    AppLocalizations l10n,
    SettingsSearchCategory category,
  ) {
    final label = category.label(l10n);
    final active = selectedCategory == category;
    return SettingsSearchChip(
      key: ValueKey<String>('settings_search_category_${category.name}'),
      label: label,
      icon: category.icon,
      active: active,
      onTap: () => onSelectCategory(active ? null : category),
      onRemove: active ? () => onSelectCategory(null) : null,
      removeLabel: active ? l10n.settingsSearchRemoveCategory(label) : null,
    );
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (AppPlatform.isDesktop) {
      if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
        onMoveFocus(1);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
        onMoveFocus(-1);
        return KeyEventResult.handled;
      }
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape) {
        if (controller.text.isNotEmpty) {
          onClear();
        } else if (selectedCategory != null) {
          onSelectCategory(null);
        } else {
          onClose();
        }
        return KeyEventResult.handled;
      }
    }
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.backspace &&
        controller.text.isEmpty &&
        selectedCategory != null) {
      onSelectCategory(null);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }
}
