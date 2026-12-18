import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../core/services/app_features.dart';
import '../../../core/services/app_platform.dart';
import '../../app_surface/models/app_surface_enums.dart';
import '../../app_surface/widgets/app_card_surface.dart';
import '../../app_surface/widgets/app_page_background.dart';
import '../../widgets/glass/glass_reveal.dart';
import '../../widgets/primary_shortcut.dart';
import '../../widgets/route_entrance_waiter.dart';
import '../../widgets/width_layout_builder.dart';
import '../controllers/settings_search_catalog.dart';
import '../controllers/settings_search_navigation.dart';
import '../models/settings_search_engine.dart';
import '../models/settings_search_entry.dart';
import '../providers/app_features_provider.dart';
import '../providers/settings_search_provider.dart';
import '../sections/settings_search_results.dart';
import '../sections/settings_search_suggestions.dart';
import '../sections/settings_search_top_bar.dart';

/// 打开设置搜索页的统一入口（设置首页顶栏、推入式设置页顶栏、桌面 Ctrl/⌘+F 共用）。
Future<void> openSettingsSearchPage(BuildContext context) =>
    Navigator.of(context).push<void>(SettingsSearchPage.buildRoute());

/// 设置搜索页（标准页面转场，风格与设置页、待办搜索页保持统一）。
///
/// 职责（AGENTS.md §3）：只负责装配状态、焦点、快捷键与视图切换；
/// 检索与相关性排序在 [SettingsSearchEngine]，目录构建在
/// `settings_search_catalog.dart`，页面直达与落点微光在
/// `settings_search_navigation.dart`。
///
/// 键盘：经 [RouteEntranceWaiter] 推迟首次聚焦到路由入场结束后，页面只读
/// `viewPaddingOf` 与 [WidthLayoutBuilder]，软键盘升降时不逐帧重建内容区。
class SettingsSearchPage extends ConsumerStatefulWidget {
  const SettingsSearchPage({super.key, this.initialQuery = ''});

  final String initialQuery;

  /// 构建设置搜索页路由：走应用统一页面转场（`appPageTransitionsTheme`），
  /// 不包裹整页 `FadeTransition` / `Opacity`，确保玻璃顶栏与玻璃卡片的
  /// 背景模糊在转场全程正常采样（AGENTS.md §6）。
  static Route<void> buildRoute({String initialQuery = ''}) =>
      MaterialPageRoute<void>(
        builder: (BuildContext context) =>
            SettingsSearchPage(initialQuery: initialQuery),
      );

  @override
  ConsumerState<SettingsSearchPage> createState() => _SettingsSearchPageState();
}

class _SettingsSearchPageState extends ConsumerState<SettingsSearchPage> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialQuery,
  );
  final FocusNode _focusNode = FocusNode();
  final RouteEntranceWaiter _entranceWaiter = RouteEntranceWaiter();
  final GlobalKey _focusedRowKey = GlobalKey();
  final ValueNotifier<int> _resultsScrollReset = ValueNotifier<int>(0);

  bool _autofocusEnabled = false;
  late String _query = widget.initialQuery;
  SettingsSearchCategory? _selectedCategory;
  int? _focusedIndex;

  @override
  void initState() {
    super.initState();
    _entranceWaiter.schedule(this, _enableAutofocus);
  }

  @override
  void dispose() {
    _entranceWaiter.dispose();
    _resultsScrollReset.dispose();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _enableAutofocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _autofocusEnabled = true);
      _focusNode.requestFocus();
    });
  }

  void _resetResultsScroll() {
    _resultsScrollReset.value++;
  }

  void _onQueryChanged(String value) {
    final termsChanged = !listEquals(
      SettingsSearchEngine.splitTerms(_query),
      SettingsSearchEngine.splitTerms(value),
    );
    if (termsChanged) {
      _resetResultsScroll();
    }
    setState(() {
      _query = value;
      _focusedIndex = null;
    });
  }

  void _applyRecentQuery(String query) {
    _controller.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
    ref.read(settingsSearchPreferencesProvider.notifier).remember(query);
    _resetResultsScroll();
    setState(() {
      _query = query;
      _focusedIndex = null;
    });
  }

  void _clearQuery() {
    _controller.clear();
    _resetResultsScroll();
    setState(() {
      _query = '';
      _focusedIndex = null;
    });
  }

  void _selectCategory(SettingsSearchCategory? category) {
    if (category != _selectedCategory) {
      _resetResultsScroll();
    }
    setState(() {
      _selectedCategory = category;
      _focusedIndex = null;
    });
  }

  void _focusSearchField() {
    _focusNode.requestFocus();
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _controller.text.length,
    );
  }

  /// 按当前输入与分类条件实时计算匹配结果，避免在连续输入后尚未重建的同一帧
  /// 触发方向键或回车时误用上一帧的旧结果。
  List<SettingsSearchMatch> _resolveMatches({
    required AppLocalizations l10n,
    required AppFeatures features,
    required String query,
    required SettingsSearchCategory? selectedCategory,
  }) {
    final catalog = buildSettingsSearchCatalog(l10n: l10n, features: features);
    final activeCategory =
        selectedCategory != null &&
            catalog.any((entry) => entry.category == selectedCategory)
        ? selectedCategory
        : null;
    final hasCondition =
        SettingsSearchEngine.splitTerms(query).isNotEmpty ||
        activeCategory != null;
    if (!hasCondition) return const <SettingsSearchMatch>[];
    return SettingsSearchEngine.search(
      entries: catalog,
      query: query,
      category: activeCategory,
    );
  }

  void _moveFocus(int delta) {
    final matches = _resolveMatches(
      l10n: context.l10n,
      features: ref.read(appFeaturesProvider),
      query: _controller.text,
      selectedCategory: _selectedCategory,
    );
    if (matches.isEmpty) return;
    final current = _focusedIndex;
    final int next;
    if (current == null || current < 0 || current >= matches.length) {
      next = delta > 0 ? 0 : matches.length - 1;
    } else {
      next = (current + delta).clamp(0, matches.length - 1);
    }
    if (next == current) return;
    setState(() => _focusedIndex = next);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scrollFocusedRowIntoView();
    });
  }

  /// 将键盘焦点行滚入可见视口：无论目标位于当前视口上方还是下方（如在顶部
  /// 首次按 ↑ 跳到末尾项）都能完整露出，已在视口内时不额外抖动滚动条。
  void _scrollFocusedRowIntoView() {
    final ctx = _focusedRowKey.currentContext;
    if (ctx == null || !ctx.mounted) return;
    final renderObject = ctx.findRenderObject();
    final scrollable = Scrollable.maybeOf(ctx);
    if (renderObject == null || scrollable == null) return;
    final viewport = RenderAbstractViewport.maybeOf(renderObject);
    if (viewport == null) return;
    final position = scrollable.position;
    final minExtent = position.minScrollExtent;
    final maxExtent = position.maxScrollExtent;
    final startOffset = viewport
        .getOffsetToReveal(renderObject, 0.0)
        .offset
        .clamp(minExtent, maxExtent);
    final endOffset = viewport
        .getOffsetToReveal(renderObject, 1.0)
        .offset
        .clamp(minExtent, maxExtent);

    const double breathingRoom = 8;
    final double? target;
    if (startOffset < endOffset) {
      target = startOffset;
    } else if (position.pixels > startOffset) {
      target = (startOffset - breathingRoom).clamp(minExtent, maxExtent);
    } else if (position.pixels < endOffset) {
      target = (endOffset + breathingRoom).clamp(minExtent, maxExtent);
    } else {
      target = null;
    }
    if (target == null || target == position.pixels) return;

    final duration = ExpressiveMotion.duration(context, ExpressiveMotion.fast);
    if (duration == Duration.zero) {
      position.jumpTo(target);
    } else {
      unawaited(
        position.animateTo(
          target,
          duration: duration,
          curve: ExpressiveMotion.effects,
        ),
      );
    }
  }

  void _onSubmitted() {
    final query = _controller.text;
    final trimmed = query.trim();
    if (trimmed.isNotEmpty) {
      ref.read(settingsSearchPreferencesProvider.notifier).remember(trimmed);
    }
    // 桌面端按回车直接打开焦点项（未用方向键选过时打开第一条）；移动端按软键盘
    // “搜索”则收起键盘方便浏览全部匹配结果。
    if (AppPlatform.isDesktop) {
      final matches = _resolveMatches(
        l10n: context.l10n,
        features: ref.read(appFeaturesProvider),
        query: query,
        selectedCategory: _selectedCategory,
      );
      if (matches.isNotEmpty) {
        final index = _focusedIndex ?? 0;
        if (index >= 0 && index < matches.length) {
          unawaited(_openEntry(matches[index].entry, queryOverride: query));
          return;
        }
      }
    }
    _focusNode.unfocus();
  }

  Future<void> _openEntry(
    SettingsSearchEntry entry, {
    String? queryOverride,
  }) async {
    final trimmed = (queryOverride ?? _controller.text).trim();
    if (trimmed.isNotEmpty) {
      ref.read(settingsSearchPreferencesProvider.notifier).remember(trimmed);
    }
    _focusNode.unfocus();
    await openSettingsSearchDestination(context, ref, entry.destination);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final features = ref.watch(appFeaturesProvider);
    final recent = ref.watch(
      settingsSearchPreferencesProvider.select((prefs) => prefs.recent),
    );
    final prefsNotifier = ref.read(settingsSearchPreferencesProvider.notifier);

    final catalog = buildSettingsSearchCatalog(l10n: l10n, features: features);
    final availableCategories = <SettingsSearchCategory>[
      for (final category in SettingsSearchCategory.values)
        if (catalog.any((entry) => entry.category == category)) category,
    ];
    final activeCategory = availableCategories.contains(_selectedCategory)
        ? _selectedCategory
        : null;
    final terms = SettingsSearchEngine.splitTerms(_query);
    final hasCondition = terms.isNotEmpty || activeCategory != null;
    final matches = hasCondition
        ? SettingsSearchEngine.search(
            entries: catalog,
            query: _query,
            category: activeCategory,
          )
        : const <SettingsSearchMatch>[];

    final quickEntries = <SettingsSearchEntry>[
      for (final entry in catalog)
        if (entry.quickAccess) entry,
    ];

    final effectiveFocus =
        _focusedIndex != null &&
            _focusedIndex! >= 0 &&
            _focusedIndex! < matches.length
        ? _focusedIndex
        : null;

    // 读 viewPadding 而不是 padding：键盘升降只改变 viewInsets，整页不随之逐帧重建。
    final viewPadding = MediaQuery.viewPaddingOf(context);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        primaryShortcut(LogicalKeyboardKey.keyF): _focusSearchField,
      },
      child: AppPageBackground(
        area: AppBackgroundArea.settings,
        child: Builder(
          builder: (BuildContext context) => Scaffold(
            backgroundColor: AppPageBackdrop.pageColorOf(context),
            body: Column(
              children: <Widget>[
                SettingsSearchTopBar(
                  controller: _controller,
                  focusNode: _focusNode,
                  autofocus: _autofocusEnabled,
                  topSafeInset: viewPadding.top,
                  categories: availableCategories,
                  selectedCategory: activeCategory,
                  onChanged: _onQueryChanged,
                  onSubmitted: _onSubmitted,
                  onClear: _clearQuery,
                  onClose: () => Navigator.of(context).maybePop(),
                  onSelectCategory: _selectCategory,
                  onMoveFocus: _moveFocus,
                ),
                Expanded(
                  child: WidthLayoutBuilder(
                    builder: (BuildContext context, double maxWidth) {
                      final cardsGlass = AppCardSurface.isGlass(context);
                      return AnimatedSwitcher(
                        duration: ExpressiveMotion.duration(
                          context,
                          ExpressiveMotion.fast,
                        ),
                        switchInCurve: ExpressiveMotion.effects,
                        switchOutCurve: ExpressiveMotion.exit,
                        // 卡片为玻璃时内容含 SettingsCardGroup（AppGlassSurface），
                        // 禁止放进 FadeTransition（模糊采不到页面），改经
                        // GlassReveal 由玻璃表面自己淡入、非玻璃内容经
                        // GlassRevealContent 同步淡入。
                        transitionBuilder: cardsGlass
                            ? (Widget child, Animation<double> animation) =>
                                  GlassRevealTransition(
                                    progress: animation,
                                    child: child,
                                  )
                            : AnimatedSwitcher.defaultTransitionBuilder,
                        child: hasCondition
                            ? SettingsSearchResults(
                                key: const ValueKey<String>(
                                  'settings_search_results',
                                ),
                                matches: matches,
                                highlightTerms: terms,
                                hasCategoryFilter: activeCategory != null,
                                maxWidth: maxWidth,
                                bottomInset: viewPadding.bottom,
                                focusedIndex: effectiveFocus,
                                focusedRowKey: _focusedRowKey,
                                scrollResetListenable: _resultsScrollReset,
                                onOpenEntry: (entry) =>
                                    unawaited(_openEntry(entry)),
                                onClearCategory: () => _selectCategory(null),
                              )
                            : SettingsSearchSuggestions(
                                key: const ValueKey<String>(
                                  'settings_search_suggestions',
                                ),
                                recent: recent,
                                quickEntries: quickEntries,
                                maxWidth: maxWidth,
                                bottomInset: viewPadding.bottom,
                                onTapRecent: _applyRecentQuery,
                                onRemoveRecent: prefsNotifier.forget,
                                onClearRecent: prefsNotifier.clearRecent,
                                onOpenEntry: (entry) =>
                                    unawaited(_openEntry(entry)),
                              ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
