import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/app/node_diary_app.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/onboarding_preferences.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/app_surface/models/app_surface_settings.dart';
import 'package:node_diary/ui/app_surface/widgets/app_glass_fab.dart';
import 'package:node_diary/ui/home/models/home_bar_style/home_bar_behavior.dart';
import 'package:node_diary/ui/home/models/home_bar_style/home_bar_settings.dart';
import 'package:node_diary/ui/home/models/home_bar_style/home_bar_style.dart';
import 'package:node_diary/ui/home/pages/home_page.dart';
import 'package:node_diary/ui/home/widgets/home_bar/home_bottom_bar.dart';
import 'package:node_diary/ui/home/widgets/home_bar/home_floating_bar.dart';
import 'package:node_diary/ui/home/widgets/home_bar/home_nav_rail.dart';
import 'package:node_diary/ui/todos/sections/todos_page_header.dart';
import 'package:node_diary/ui/todos/widgets/todo_sidebar.dart';
import 'package:node_diary/ui/todos/widgets/todo_view_switcher.dart';
import 'package:node_diary/ui/widgets/glass/glass_surface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'todos_page_harness.dart';

String? _inlineBarRaw() => HomeBarSettings(
  current: HomeBarStyle.defaults.copyWith(
    fabPlacement: HomeBarFabPlacement.inline,
  ),
  behavior: HomeBarBehavior.defaults,
).encode();

String _glassControlsRaw() => AppSurfaceSettings.defaults
    .withGlass(const AppGlassStyle(mode: AppGlassMode.glass))
    .encode()!;

/// 挂载带待办 Tab 的完整首页，并预置“工作”清单与一条清单内待办。
Future<void> _pumpHomeWithTodos(
  WidgetTester tester, {
  Size size = const Size(400, 860),
  String? homeBarRaw,
  String? appSurfaceRaw,
  bool dark = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(<String, Object>{
    SettingsService.onboardingKey: OnboardingPreferences.completedCurrent
        .encode(),
    'app.settings.app_features': '{"todos":true}',
    'app.settings.home_bar_style': ?homeBarRaw,
    'app.settings.app_surface': ?appSurfaceRaw,
    if (dark) 'app.settings.theme_mode': 'dark',
  });
  final database = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(database.close);
  final settings = await SettingsService.create();
  await tester.runAsync(() async {
    final workListId = await database.createTodoList(name: '工作');
    await database.createTodo(TodoInput(title: '整理周报', listId: workListId));
    await database.createTodo(TodoInput(title: '今天要做的', dueDate: todoToday));
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        settingsServiceProvider.overrideWith((ref) async => settings),
      ],
      child: const NodeDiaryApp(),
    ),
  );
  // LIFO：无论用例是否失败，都先卸载组件树停掉计时器，再关闭内存库。
  addTearDown(() => _unmount(tester));
  await tester.pump(const Duration(milliseconds: 1500));
  await tester.pumpAndSettle();
}

AppLocalizations _l10n(WidgetTester tester) =>
    tester.element(find.byType(HomePage)).l10n;

Future<void> _switchToTodosTab(WidgetTester tester) async {
  final l10n = _l10n(tester);
  final navHost = find.byType(HomeBottomBar).evaluate().isNotEmpty
      ? find.byType(HomeBottomBar)
      : find.byType(HomeNavRail);
  await tester.tap(
    find.descendant(of: navHost, matching: find.text(l10n.navTodos)),
  );
  await tester.pumpAndSettle();
  await settleTodos(tester);
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(Duration.zero);
}

/// 全局 FAB 的玻璃表面到首页之间不得夹着任何透明度层。
bool _glassFabUnderOpacity(WidgetTester tester) {
  final surface = find.descendant(
    of: find.byType(AppGlassFab),
    matching: find.byType(GlassSurface),
  );
  var under = false;
  tester.element(surface).visitAncestorElements((Element element) {
    final widget = element.widget;
    if (widget is HomePage) return false;
    if (widget is Opacity ||
        widget is FadeTransition ||
        widget is AnimatedOpacity) {
      under = true;
      return false;
    }
    return true;
  });
  return under;
}

void main() {
  testWidgets('long pressing the narrow global FAB opens the view sheet '
      'while tapping still opens quick add', (tester) async {
    await _pumpHomeWithTodos(tester);
    final l10n = _l10n(tester);

    // 日记 Tab 的全局 FAB 不绑定待办“切换视图”长按动作。
    expect(
      find.byWidgetPredicate(
        (Widget w) =>
            w is Semantics &&
            w.properties.hintOverrides?.onLongPressHint ==
                l10n.todoViewSheetTitle,
      ),
      findsNothing,
    );

    await _switchToTodosTab(tester);
    expect(openTodoTitles(tester), <String>['今天要做的']);
    expect(
      find.byWidgetPredicate(
        (Widget w) =>
            w is Semantics &&
            w.properties.hintOverrides?.onLongPressHint ==
                l10n.todoViewSheetTitle,
      ),
      findsOneWidget,
    );

    // 短按仍打开快速新建面板，不打开视图面板。
    await tester.tap(find.byType(FloatingActionButton));
    await settleTodos(tester);
    expect(find.text(l10n.todoQuickAddHint), findsOneWidget);
    expect(find.text(l10n.todoViewSheetTitle), findsNothing);

    // 关闭快速新建面板。
    Navigator.of(tester.element(find.text(l10n.todoQuickAddHint))).pop();
    await settleTodos(tester);

    // 长按全局 FAB 弹出切换视图面板，点选“工作”清单成功切换。
    final semantics = tester.ensureSemantics();
    expect(
      tester.getSemantics(find.byType(FloatingActionButton)),
      isSemantics(
        label: l10n.todoNew,
        isButton: true,
        hasTapAction: true,
        hasLongPressAction: true,
        onLongPressHint: l10n.todoViewSheetTitle,
        hasEnabledState: true,
        isEnabled: true,
        isFocusable: true,
      ),
    );
    semantics.dispose();

    await tester.longPress(find.byType(FloatingActionButton));
    await settleTodos(tester);
    expect(find.text(l10n.todoViewSheetTitle), findsOneWidget);
    expect(find.text(l10n.todoQuickAddHint), findsNothing);
    await tester.tap(find.widgetWithText(TodoListNavRow, '工作'));
    await settleTodos(tester);
    expect(openTodoTitles(tester), <String>['整理周报']);

    // 切换视图后再次长按：面板里当前高亮的已是新视图“工作”。
    await tester.longPress(find.byType(FloatingActionButton));
    await settleTodos(tester);
    expect(
      tester
          .widget<TodoListNavRow>(find.widgetWithText(TodoListNavRow, '工作'))
          .selected,
      isTrue,
    );
    Navigator.of(tester.element(find.text(l10n.todoViewSheetTitle))).pop();
    await settleTodos(tester);

    await _unmount(tester);
  });

  testWidgets('long pressing the dark glass FAB opens the view sheet without '
      'breaking glass constraints', (tester) async {
    await _pumpHomeWithTodos(
      tester,
      appSurfaceRaw: _glassControlsRaw(),
      dark: true,
    );
    final l10n = _l10n(tester);
    await _switchToTodosTab(tester);

    expect(find.byType(AppGlassFab), findsOneWidget);
    expect(_glassFabUnderOpacity(tester), isFalse);

    await tester.longPress(find.byType(FloatingActionButton));
    await settleTodos(tester);
    expect(find.text(l10n.todoViewSheetTitle), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _unmount(tester);
  });

  testWidgets('long pressing the inline create button opens the view sheet '
      'on the todos tab only', (tester) async {
    await _pumpHomeWithTodos(
      tester,
      homeBarRaw: _inlineBarRaw(),
      appSurfaceRaw: _glassControlsRaw(),
    );
    final l10n = _l10n(tester);
    final inlineButton = find.byType(HomeInlineCreateButton);

    // 日记 Tab 的并排新建按钮不带待办长按动作。
    expect(
      tester.widget<HomeInlineCreateButton>(inlineButton).onLongPress,
      isNull,
    );
    await tester.longPress(inlineButton);
    await tester.pumpAndSettle();
    expect(find.text(l10n.todoViewSheetTitle), findsNothing);

    await _switchToTodosTab(tester);
    final semantics = tester.ensureSemantics();
    expect(
      tester.getSemantics(find.bySemanticsLabel(l10n.todoNew)),
      isSemantics(
        label: l10n.todoNew,
        isButton: true,
        hasTapAction: true,
        hasLongPressAction: true,
        onLongPressHint: l10n.todoViewSheetTitle,
      ),
    );
    semantics.dispose();

    // 长按并排按钮弹出视图面板并切换到“工作”清单。
    await tester.longPress(inlineButton);
    await settleTodos(tester);
    expect(find.text(l10n.todoViewSheetTitle), findsOneWidget);
    await tester.tap(find.widgetWithText(TodoListNavRow, '工作'));
    await settleTodos(tester);
    expect(openTodoTitles(tester), <String>['整理周报']);

    // 短按仍打开快速新建。
    await tester.tap(inlineButton);
    await settleTodos(tester);
    expect(find.text(l10n.todoQuickAddHint), findsOneWidget);

    await _unmount(tester);
  });

  testWidgets('long pressing the header create button opens the view sheet '
      'on medium windows without a sidebar', (tester) async {
    // 窗口 800dp：宽窗口外壳（侧边栏 96 + 页头“新待办”），但页面宽 704 < 1024，
    // 无左侧待办栏。
    await _pumpHomeWithTodos(tester, size: const Size(800, 700));
    final l10n = _l10n(tester);
    await _switchToTodosTab(tester);

    expect(find.byType(TodoSidebar), findsNothing);
    final headerCreate = find.descendant(
      of: find.byType(TodosPageHeader),
      matching: find.byTooltip(l10n.todoNew),
    );
    expect(headerCreate, findsOneWidget);

    final semantics = tester.ensureSemantics();
    expect(
      tester.getSemantics(headerCreate),
      isSemantics(
        tooltip: l10n.todoNew,
        isButton: true,
        hasTapAction: true,
        hasLongPressAction: true,
        onLongPressHint: l10n.todoViewSheetTitle,
        hasEnabledState: true,
        isEnabled: true,
        isFocusable: true,
      ),
    );
    semantics.dispose();

    // 短按打开快速新建。
    await tester.tap(headerCreate);
    await settleTodos(tester);
    expect(find.text(l10n.todoQuickAddHint), findsOneWidget);
    Navigator.of(tester.element(find.text(l10n.todoQuickAddHint))).pop();
    await settleTodos(tester);

    // 长按弹出视图面板并切换清单。
    await tester.longPress(headerCreate);
    await settleTodos(tester);
    expect(find.text(l10n.todoViewSheetTitle), findsOneWidget);
    await tester.tap(find.widgetWithText(TodoListNavRow, '工作'));
    await settleTodos(tester);
    expect(openTodoTitles(tester), <String>['整理周报']);

    await _unmount(tester);
  });

  testWidgets('long pressing the header create button does not open a view '
      'sheet when the sidebar is already visible', (tester) async {
    await _pumpHomeWithTodos(tester, size: const Size(1280, 800));
    final l10n = _l10n(tester);
    await _switchToTodosTab(tester);

    expect(find.byType(TodoSidebar), findsOneWidget);
    final headerCreate = find.descendant(
      of: find.byType(TodosPageHeader),
      matching: find.byTooltip(l10n.todoNew),
    );
    await tester.longPress(headerCreate);
    await settleTodos(tester);
    expect(find.text(l10n.todoViewSheetTitle), findsNothing);

    await _unmount(tester);
  });

  testWidgets('re-entrant openViews calls only show one sheet and dispose '
      'clears the callback', (tester) async {
    Future<void> Function()? openViews;
    await pumpTodosPage(
      tester,
      onOpenViewsActionChanged: (action) => openViews = action,
    );
    final l10n = todoL10n(tester);
    expect(openViews, isNotNull);

    // 连续触发两次打开视图面板，只弹出一层面板，不会重叠。
    unawaited(openViews!());
    unawaited(openViews!());
    await settleTodos(tester);
    expect(find.text(l10n.todoViewSheetTitle), findsOneWidget);

    Navigator.of(tester.element(find.text(l10n.todoViewSheetTitle))).pop();
    await settleTodos(tester);
    expect(find.text(l10n.todoViewSheetTitle), findsNothing);

    // 页面卸载后回调被注销。
    await unmountTodos(tester);
    expect(openViews, isNull);
  });
}
