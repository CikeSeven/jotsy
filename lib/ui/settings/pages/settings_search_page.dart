import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:node_diary/l10n/app_localizations.dart';

import '../../../app/theme/expressive_motion.dart';
import '../../../core/services/app_platform.dart';
import '../../app_surface/models/app_surface_enums.dart';
import '../../app_surface/widgets/app_page_background.dart';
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

/// 设置搜索页（覆盖式平滑转场路由，风格与日记搜索页、设置页保持统一）。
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

  /// 构建覆盖式搜索页路由（与 `DiarySearchPage.buildRoute` 同一转场体感）。
  static Route<void> buildRoute({String initialQuery = ''}) {
    return PageRouteBuilder<void>(
      transitionDuration: ExpressiveMotion.standard,
      reverseTransitionDuration: ExpressiveMotion.medium,
      pageBuilder: (context, animation, secondaryAnimation) =>
          SettingsSearchPage(initialQuery: initialQuery),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        if (ExpressiveMotion.reduceMotion(context)) {
          return child;
        }
        final eased = CurvedAnimation(
          parent: animation,
          curve: Curves.easeInOutCubicEmphasized,
          reverseCurve: Curves.easeInOutCubic,
        );
        return FadeTransition(
          opacity: eased,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.02),
              end: Offset.zero,
            ).animate(eased),
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.992, end: 1).animate(eased),
              child: child,
            ),
          ),
        );
      },
    );
  }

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

  bool _autofocusEnabled = false;
  late String _query = widget.initialQuery;
  SettingsSearchCategory? _selectedCategory;
  int? _focusedIndex;

  /// 最近一次构建的匹配结果，供桌面端 ↑ / ↓ 与 Enter 直接操作。
  List<SettingsSearchMatch> _latestMatches = const <SettingsSearchMatch>[];

  @override
  void initState() {
    super.initState();
    _entranceWaiter.schedule(this, _enableAutofocus);
  }

  @override
  void dispose() {
    _entranceWaiter.dispose();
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

  void _onQueryChanged(String value) {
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
    setState(() {
      _query = query;
      _focusedIndex = null;
    });
  }

  void _clearQuery() {
    _controller.clear();
    setState(() {
      _query = '';
      _focusedIndex = null;
    });
  }

  void _selectCategory(SettingsSearchCategory? category) {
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

  void _moveFocus(int delta) {
    if (_latestMatches.isEmpty) return;
    final current = _focusedIndex;
    final int next;
    if (current == null) {
      next = delta > 0 ? 0 : _latestMatches.length - 1;
    } else {
      next = (current + delta).clamp(0, _latestMatches.length - 1);
    }
    if (next == current) return;
    setState(() => _focusedIndex = next);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _focusedRowKey.currentContext;
      if (ctx == null || !ctx.mounted) return;
      unawaited(
        Scrollable.ensureVisible(
          ctx,
          alignmentPolicy: delta > 0
              ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
              : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
          duration: ExpressiveMotion.duration(context, ExpressiveMotion.fast),
          curve: ExpressiveMotion.effects,
        ),
      );
    });
  }

  void _onSubmitted() {
    final trimmed = _query.trim();
    if (trimmed.isNotEmpty) {
      ref.read(settingsSearchPreferencesProvider.notifier).remember(trimmed);
    }
    // 桌面端按回车直接打开焦点项（未用方向键选过时打开第一条）；移动端按软键盘
    // “搜索”则收起键盘方便浏览全部匹配结果。
    if (AppPlatform.isDesktop && _latestMatches.isNotEmpty) {
      final index = _focusedIndex ?? 0;
      if (index >= 0 && index < _latestMatches.length) {
        unawaited(_openEntry(_latestMatches[index].entry));
        return;
      }
    }
    _focusNode.unfocus();
  }

  Future<void> _openEntry(SettingsSearchEntry entry) async {
    final trimmed = _query.trim();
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
    _latestMatches = matches;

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
                      return AnimatedSwitcher(
                        duration: ExpressiveMotion.duration(
                          context,
                          ExpressiveMotion.fast,
                        ),
                        switchInCurve: ExpressiveMotion.effects,
                        switchOutCurve: ExpressiveMotion.exit,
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
