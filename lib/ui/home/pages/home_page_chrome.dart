part of 'home_page.dart';

/// 首页的底栏 / 侧边栏与“新建”入口（全局 FAB / 底栏并排按钮 / 侧边栏
/// 顶部按钮）的组装。
///
/// 只负责按 [HomeBarResolvedStyle] 与首页状态拼出 widget，状态（当前 Tab、
/// 切页中、滚动隐藏、提示可见）都由 [_HomePageState] 持有与更新。
extension _HomePageChrome on _HomePageState {
  /// Scaffold.bottomNavigationBar 槽位：悬浮的玻璃胶囊。
  Widget _buildBottomBar({
    required List<BottomNavItem> navItems,
    required HomeBarResolvedStyle barStyle,
    required HomeBarBehavior barBehavior,
    required bool inlineCreate,
  }) {
    // 并排按钮与 FAB 一样只属于日记页与待办页（按目标 Tab，点击即生效），
    // 但不跟随日记列表的滚动显隐：它在底栏里，不会挡住列表末尾。
    final isTodos = _effectiveTab == HomeTab.todos;
    bool showsCreate(HomeTab tab) =>
        tab.hasCreateFab && !(tab == HomeTab.todos && _todosSelecting);
    final showInlineAction = showsCreate(_effectiveTab);

    HomeBottomBar buildBar({
      Widget? inlineAction,
      IosNativeInlineActionSpec? nativeInlineAction,
    }) => HomeBottomBar(
      items: navItems,
      selectedIndex: _effectiveIndex,
      onTap: _handleNavTap,
      style: barStyle,
      position: barBehavior.indicatorFollowsSwipe ? _pagePosition : null,
      inlineAction: inlineAction,
      nativeInlineAction: nativeInlineAction,
      showInlineAction: showInlineAction,
      hidden: _barHiddenByScroll,
    );

    if (!barStyle.useNativeBottomBar) {
      return buildBar(
        inlineAction: inlineCreate ? _buildInlineCreateButton(barStyle) : null,
      );
    }
    return Consumer(
      builder: (context, ref, _) => buildBar(
        nativeInlineAction: inlineCreate
            ? IosNativeInlineActionSpec(
                visible: showInlineAction,
                visibleTabIds: [
                  for (final tab in _tabs)
                    if (showsCreate(tab)) tab.name,
                ],
                // 和独立 FAB 一样，面板盖住首页后即停止按压，避免松手再触发新建。
                interactive:
                    _canUseGlobalCreateFab &&
                    (ModalRoute.isCurrentOf(context) ?? true),
                label: _createLabel(context, ref, fab: true),
                onPressed: () => unawaited(_openCreateFromGlobalFab()),
                onLongPress: isTodos
                    ? () => unawaited(_openTodoViewsFromGlobalFab())
                    : null,
                longPressHint: isTodos ? context.l10n.todoViewSheetTitle : null,
              )
            : null,
      ),
    );
  }

  /// 宽窗口的 Scaffold.body：侧边栏 + 页面区。
  ///
  /// 页面区 [content] 是挂着 GlobalKey 的同一棵子树（见 `_buildHomeShell`），
  /// 外面再包切页入场 [HomeTabEntrance]，并去掉侧边栏已经避让过的那一侧
  /// 系统内边距（横屏刘海等），各 Tab 不再重复留白。Row 在从右到左的语言
  /// 下自动把侧边栏放到右侧。
  Widget _buildWideBody({
    required List<BottomNavItem> navItems,
    required HomeBarResolvedStyle barStyle,
    required Widget content,
  }) {
    final ltr = Directionality.of(context) == TextDirection.ltr;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        HomeNavRail(
          items: navItems,
          selectedIndex: _effectiveIndex,
          onTap: _handleNavTap,
          style: barStyle,
          // 设置排在导航栏末尾时固定在栏底；移到其他位置或放到“更多”菜单
          // 时按自定义顺序从上往下排。
          pinLastItem: _tabs.last == HomeTab.settings,
          leading: _buildRailCreateButton(),
        ),
        Expanded(
          // Builder 取 Scaffold.body 这一层的 MediaQuery（而不是首页外层的）。
          child: Builder(
            builder: (context) => MediaQuery.removePadding(
              context: context,
              removeLeft: ltr,
              removeRight: !ltr,
              child: HomeTabEntrance(
                generation: _wideEntranceGeneration,
                direction: _wideEntranceDirection,
                color: _wideEntranceCoverColor(context),
                child: content,
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// 宽窗口切页入场的盖层颜色（见 [HomeTabEntrance]）。
  ///
  /// 盖层模拟“内容在页面底色上淡入”：目标 Tab 没有背景时就是原来的页面
  /// 底色；有背景时页面底下是背景层（随切页交叉淡入），一块纯色盖层会在
  /// 图片上闪出一个色块，改为透明——此时只有轻微放大，淡入交给背景层。
  Color _wideEntranceCoverColor(BuildContext context) {
    final backdrop = AppPageBackdrop.of(context);
    return backdrop.hasBackground
        ? Colors.transparent
        : Theme.of(context).colorScheme.surface;
  }

  /// 侧边栏顶部的新建按钮：文字（提示）与全局 FAB 相同，在任何 Tab 都可用。
  ///
  /// “控件”为玻璃时按钮是玻璃（见 [HomeNavRailCreateButton]），启动入场
  /// 改经 [LaunchReveal.builder] + [GlassReveal]，不放进透明度层。
  Widget _buildRailCreateButton() {
    final button = HomeCreateMorphAnchor(
      borderRadius: HomeNavRailCreateButton.radius,
      face: HomeCreateMorphAnchor.plusFace,
      child: Consumer(
        builder: (context, ref, _) => HomeNavRailCreateButton(
          label: _createLabel(context, ref),
          onPressed: () {
            unawaited(_openCreate());
          },
        ),
      ),
    );
    if (AppGlass.of(context).isGlass(AppGlassComponent.controls)) {
      return LaunchReveal.builder(
        slot: LaunchRevealSlot.action,
        builder: (BuildContext context, double opacity, Widget? child) =>
            GlassReveal(progress: opacity, child: child!),
        child: button,
      );
    }
    return LaunchReveal(slot: LaunchRevealSlot.action, child: button);
  }

  /// 悬浮底栏右侧的并排新建按钮；文字与全局 FAB 相同，只作提示与读屏。
  /// 在待办 Tab 上长按弹出切换视图面板。
  /// 实色按钮放进 LaunchReveal 的 Opacity，按 action 槽位弹出；“控件”为
  /// 玻璃时按钮是玻璃，入场改经 [LaunchReveal.builder] + [GlassReveal]。
  Widget _buildInlineCreateButton(HomeBarResolvedStyle barStyle) {
    final canOpenTodoViews = _effectiveTab == HomeTab.todos;
    final button = HomeCreateMorphAnchor(
      enabled: _effectiveTab == HomeTab.diaries,
      borderRadius: barStyle.cornerRadius,
      face: (foreground) => HomeCreateMorphAnchor.plusFace(
        foreground,
        size: HomeInlineCreateButton.iconSize,
      ),
      child: Consumer(
        builder: (context, ref, _) => HomeInlineCreateButton(
          style: barStyle,
          label: _createLabel(context, ref, fab: true),
          onPressed: () {
            unawaited(_openCreateFromGlobalFab());
          },
          onLongPress: canOpenTodoViews
              ? () {
                  unawaited(_openTodoViewsFromGlobalFab());
                }
              : null,
          longPressHint: canOpenTodoViews
              ? context.l10n.todoViewSheetTitle
              : null,
        ),
      ),
    );
    return IgnorePointer(
      // 切页动画途中不响应，与全局 FAB 一致。
      ignoring: !_canUseGlobalCreateFab,
      child: HomeInlineCreateButton.isGlass(context)
          ? LaunchReveal.builder(
              slot: LaunchRevealSlot.action,
              builder: (BuildContext context, double opacity, Widget? child) =>
                  GlassReveal(progress: opacity, child: child!),
              child: button,
            )
          : LaunchReveal(slot: LaunchRevealSlot.action, child: button),
    );
  }

  /// 新建入口的文字随日记页的范围变化：在普通日记本里为“写进「旅行」”，
  /// 新建的日记预先收进这本；其余为“新建”。FAB 与并排按钮（[fab]）在待办
  /// Tab 为“新待办”；侧边栏按钮始终新建日记，不走待办分支。
  String _createLabel(BuildContext context, WidgetRef ref, {bool fab = false}) {
    if (fab && _effectiveTab == HomeTab.todos) {
      return context.l10n.todoNew;
    }
    final notebook = ref.watch(homeNotebookScopeResolutionProvider).notebook;
    return notebook != null && notebook.isManual
        ? context.l10n.notebookWriteInto(shortNotebookName(notebook.name))
        : context.l10n.commonNew;
  }

  /// “新建”FAB 只属于日记页与待办页（待办页上新建待办）：日历页的日期
  /// 长按菜单已能在任意一天写日记或时间胶囊，再叠一个 FAB 会挡住当天日记
  /// 列表的末尾。待办页的 FAB 不随滚动收起（列表末尾留了空位）。
  ///
  /// body 延伸到屏幕底部（底栏悬浮在它上面），FAB 的底边距加上悬浮槽位的
  /// 高度（胶囊 + 底部间距 + 手势条），停在胶囊上方 10dp；底栏被滚动收起
  /// 时落到手势条上方 10dp。
  /// 提示出现时的上移量在此之上照旧计算（提示同样排在底栏槽位上方）。
  Widget _buildGlobalCreateFab(HomeBarResolvedStyle barStyle) {
    final shouldShow = switch (_effectiveTab) {
      HomeTab.diaries => _diariesFabVisibleByScroll,
      HomeTab.todos => !_todosSelecting,
      HomeTab.calendar || HomeTab.explore || HomeTab.settings => false,
    };
    final fabBaseBottomOffset = _HomePageState._fabBottomGapAboveNav;
    // 没有底栏（只剩日记一个 Tab）时 body 同样止于屏幕底部，按收起的底栏
    // 处理：落到手势条上方 10dp。
    final navOffset = !_hasBottomBar || _barHiddenByScroll
        ? MediaQuery.viewPaddingOf(context).bottom
        : HomeBottomBar.floatingSlotExtent(context, barStyle);

    final hintExtent = HomeHintVisibilityScope.maybeController(
      context,
    )?.hintExtentNotifier;
    // “控件”为玻璃时换成主色玻璃 FAB（见 [_buildGlassFabReveal]）。
    final glassFab = AppGlass.of(context).isGlass(AppGlassComponent.controls);
    final canOpenTodoViews = _effectiveTab == HomeTab.todos;
    final useNativeFab = barStyle.useNativeBottomBar;
    // 只有按钮文字随日记页的范围变化：在普通日记本里为“写进「旅行」”，
    // 新建的日记预先收进这本。在待办 Tab 上长按按钮弹出切换视图面板。
    final button = Consumer(
      builder: (context, ref, _) {
        final label = _createLabel(context, ref, fab: true);
        if (useNativeFab) {
          return IosNativeHomeCreateFab(
            label: label,
            interactive: shouldShow && _canUseGlobalCreateFab,
            onPressed: () => unawaited(_openCreateFromGlobalFab()),
            onLongPress: canOpenTodoViews
                ? () => unawaited(_openTodoViewsFromGlobalFab())
                : null,
            longPressHint: canOpenTodoViews
                ? context.l10n.todoViewSheetTitle
                : null,
          );
        }
        final fab = FloatingActionButton.extended(
          onPressed: () {
            unawaited(_openCreateFromGlobalFab());
          },
          icon: const FaIcon(FontAwesomeIcons.plus, size: 20),
          label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        );
        if (!canOpenTodoViews) return fab;
        return MergeSemantics(
          child: Semantics(
            onLongPressHint: context.l10n.todoViewSheetTitle,
            child: GestureDetector(
              onLongPress: () {
                unawaited(Feedback.forLongPress(context));
                if (Theme.of(context).platform == TargetPlatform.iOS) {
                  unawaited(HapticFeedback.mediumImpact());
                }
                unawaited(_openTodoViewsFromGlobalFab());
              },
              child: fab,
            ),
          ),
        );
      },
    );
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable?>[
        widget.homeHintVisibleListenable,
        hintExtent,
      ]),
      builder: (context, child) {
        final homeHintVisible = widget.homeHintVisibleListenable.value;
        // 上移量取“实测提示高度 + 间隙”与默认值的较大者：双行提示或大字号
        // 时 SnackBar 更高，固定 60dp 会让 FAB 压在提示上。
        final measuredLift =
            (hintExtent?.value ?? 0) +
            _HomePageState._fabGapAboveHint -
            fabBaseBottomOffset;
        final fabBottomOffset =
            navOffset +
            fabBaseBottomOffset +
            (homeHintVisible
                ? math.max(
                    _HomePageState._fabLiftOffsetWhenHintVisible,
                    measuredLift,
                  )
                : 0);
        return AnimatedPositioned(
          duration: ExpressiveMotion.duration(
            context,
            useNativeFab
                ? _HomePageState._fabVisibilityDuration
                : _HomePageState._fabLiftDuration,
          ),
          curve: useNativeFab
              ? ExpressiveMotion.spatial
              : _HomePageState._fabLiftCurve,
          left: useNativeFab ? AppSpacing.xl : null,
          right: AppSpacing.xl,
          // 原生玻璃随位移完全退出视口，保留少许余量给胶囊的外投影。
          bottom: useNativeFab && !shouldShow
              ? -IosNativeHomeCreateFab.heightOf(context) - AppSpacing.xl
              : fabBottomOffset,
          child: useNativeFab
              ? Align(
                  alignment: Alignment.centerRight,
                  heightFactor: 1,
                  child: child!,
                )
              : IgnorePointer(
                  ignoring: !shouldShow || !_canUseGlobalCreateFab,
                  child: AnimatedSlide(
                    duration: ExpressiveMotion.duration(
                      context,
                      _HomePageState._fabVisibilityDuration,
                    ),
                    curve: ExpressiveMotion.spatial,
                    offset: shouldShow ? Offset.zero : const Offset(0, 1.6),
                    // 新建日记的编辑页从这里展开、没写东西时收回这里（只在日记
                    // Tab 且按钮露着时；待办 Tab 上它新建的是待办）。
                    child: Consumer(
                      builder: (context, ref, child) {
                        final label = _createLabel(context, ref, fab: true);
                        return HomeCreateMorphAnchor(
                          enabled:
                              shouldShow && _effectiveTab == HomeTab.diaries,
                          borderRadius: HomeCreateMorphAnchor.fabRadius(
                            context,
                          ),
                          face: (foreground) =>
                              _createFabFace(label, foreground),
                          child: child!,
                        );
                      },
                      child: glassFab
                          ? _buildGlassFabReveal(context, shouldShow, button)
                          : AnimatedOpacity(
                              duration: ExpressiveMotion.duration(
                                context,
                                _HomePageState._fabVisibilityDuration,
                              ),
                              curve: _HomePageState._fabVisibilityCurve,
                              opacity: shouldShow ? 1 : 0,
                              child: LaunchReveal(
                                slot: LaunchRevealSlot.action,
                                child: button,
                              ),
                            ),
                    ),
                  ),
                ),
        );
      },
      child: button,
    );
  }

  /// 全局 FAB 的样子（不含底色），供整页收放在容器里原样重画：与 FAB 同一
  /// 组件、同样的文字，只换成透明底、不带投影，不接点按（见
  /// [HomeCreateMorphAnchor]）。
  Widget _createFabFace(String label, Color foreground) {
    return FloatingActionButton.extended(
      heroTag: null,
      onPressed: () {},
      backgroundColor: Colors.transparent,
      foregroundColor: foreground,
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      highlightElevation: 0,
      disabledElevation: 0,
      icon: const FaIcon(FontAwesomeIcons.plus, size: 20),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }

  /// 玻璃 FAB 的显隐与启动入场。
  ///
  /// 经典 FAB 的两层透明度（显隐的 AnimatedOpacity、启动编排的
  /// LaunchReveal）在玻璃时都不能用：背景模糊放进透明度层后只能采到层
  /// 自己，淡入途中先露出没有模糊的底、结束时模糊“啪”地出现。改为两层
  /// [GlassReveal]：显隐由 TweenAnimationBuilder 按同样的时长与曲线补间
  /// 进度，入场取 [LaunchReveal.builder] 给出的不透明度（位移与缩放照旧由
  /// 它负责），两者相乘后由玻璃表面自己缩放底色、描边、投影与模糊，并把
  /// 按钮内容放进玻璃里面的透明度层一起淡入。
  Widget _buildGlassFabReveal(
    BuildContext context,
    bool shouldShow,
    Widget button,
  ) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: shouldShow ? 1 : 0),
      duration: ExpressiveMotion.duration(
        context,
        _HomePageState._fabVisibilityDuration,
      ),
      curve: _HomePageState._fabVisibilityCurve,
      builder: (BuildContext context, double visibility, Widget? child) =>
          GlassReveal(progress: visibility, child: child!),
      child: LaunchReveal.builder(
        slot: LaunchRevealSlot.action,
        builder: (BuildContext context, double opacity, Widget? child) =>
            GlassReveal(
              progress: opacity,
              // 浮在日记列表上：总是模糊下面的卡片。
              child: AppGlassFab(grouped: true, child: child!),
            ),
        child: button,
      ),
    );
  }
}
