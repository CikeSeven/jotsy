import 'package:appflowy_editor/appflowy_editor.dart' as quill;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/ai/pages/settings/ai_settings_page.dart';
import 'package:node_diary/ui/app_surface/models/app_surface_settings.dart';
import 'package:node_diary/ui/app_surface/widgets/app_glass_scope.dart';
import 'package:node_diary/ui/lan_sync/providers/lan_sync_providers.dart';
import 'package:node_diary/ui/settings/models/settings_spotlight_ids.dart';
import 'package:node_diary/ui/settings/pages/app_surface_page.dart';
import 'package:node_diary/ui/settings/pages/appearance_page.dart';
import 'package:node_diary/ui/settings/pages/editor_settings_page.dart';
import 'package:node_diary/ui/settings/pages/home_bar_style_page.dart';
import 'package:node_diary/ui/settings/pages/settings_page.dart';
import 'package:node_diary/ui/settings/pages/settings_search_page.dart';
import 'package:node_diary/ui/settings/widgets/settings_spotlight.dart';
import 'package:node_diary/ui/storage/providers/storage_providers.dart';
import 'package:node_diary/ui/todos/pages/todo_settings_page.dart';
import 'package:node_diary/ui/widgets/glass/glass_reveal.dart';
import 'package:node_diary/ui/widgets/glass/glass_surface.dart';
import 'package:node_diary/ui/widgets/search_pill_field.dart';

import '../../support/diary_drafts_harness.dart';
import '../../support/expressive_test_theme.dart';
import '../../support/fake_lan_sync_controller.dart';

void main() {
  Future<DiaryDraftsHarness> pumpPage(
    WidgetTester tester,
    Widget home, {
    Size size = const Size(420, 900),
    Brightness brightness = Brightness.light,
    double textScale = 1.0,
    String? featuresRaw,
    bool glass = false,
  }) async {
    final h = await DiaryDraftsHarness.create(tester);
    tester.view.physicalSize = size;
    await h.settings.setAppLocaleCode('zh');
    if (featuresRaw != null) {
      await h.settings.setAppFeaturesRaw(featuresRaw);
    }
    if (glass) {
      const glassStyle = AppGlassStyle(mode: AppGlassMode.glass);
      await h.settings.setAppSurfaceRaw(
        const AppSurfaceSettings(glass: glassStyle).encode(),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(h.database),
            settingsServiceProvider.overrideWith((ref) async => h.settings),
            diaryMediaCleanupServiceProvider.overrideWithValue(h.mediaCleanup),
            lanSyncControllerProvider.overrideWithValue(
              FakeLanSyncController(),
            ),
            storageQuickTotalProvider.overrideWith(
              (ref) async => 2 * 1024 * 1024,
            ),
          ],
          child: MaterialApp(
            theme: expressiveTestTheme(brightness),
            locale: const Locale('zh'),
            localizationsDelegates: const [
              ...AppLocalizations.localizationsDelegates,
              quill.AppFlowyEditorLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (BuildContext context, Widget? child) => MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(textScale),
              ),
              child: AppGlassScope(style: glassStyle, child: child!),
            ),
            home: home,
          ),
        ),
      );
      await h.settle();
      await tester.pumpAndSettle();
      return h;
    }
    await h.pump(
      MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
        ),
        child: Theme(data: expressiveTestTheme(brightness), child: home),
      ),
      overrides: [
        lanSyncControllerProvider.overrideWithValue(FakeLanSyncController()),
        storageQuickTotalProvider.overrideWith((ref) async => 2 * 1024 * 1024),
      ],
    );
    await tester.pumpAndSettle();
    return h;
  }

  testWidgets('opens settings search from SettingsPage header button', (
    tester,
  ) async {
    final h = await pumpPage(tester, const Scaffold(body: SettingsPage()));
    final searchBtn = find.byTooltip(h.l10n.settingsSearchTooltip);
    expect(searchBtn, findsOneWidget);

    await tester.tap(searchBtn);
    await tester.pumpAndSettle();

    expect(find.byType(SettingsSearchPage), findsOneWidget);
    expect(find.byType(SearchPillField), findsOneWidget);
    expect(find.text(h.l10n.settingsSearchCommonTitle), findsOneWidget);
    await h.unmount();
  });

  testWidgets('opens settings search from SettingsRoutePage via Ctrl+F', (
    tester,
  ) async {
    final h = await pumpPage(tester, const SettingsRoutePage());
    expect(find.byTooltip(h.l10n.settingsSearchTooltip), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(find.byType(SettingsSearchPage), findsOneWidget);
    await h.unmount();
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets(
    'searches by pinyin and synonym, remembers recent query, and opens target tab',
    (tester) async {
      final h = await pumpPage(tester, const SettingsSearchPage());
      final input = find.byType(TextField);

      // 用同义词“毛玻璃”搜索并直达背景与材质的“玻璃”标签页。
      await tester.enterText(input, '毛玻璃');
      await tester.pumpAndSettle();

      final glassTile = find.byKey(
        const ValueKey<String>(
          'settings_search_result_appearance_surface_glass',
        ),
      );
      expect(glassTile, findsOneWidget);

      await tester.tap(glassTile);
      await tester.pumpAndSettle();

      expect(find.byType(AppSurfacePage), findsOneWidget);
      // 玻璃标签页应已自动选中并渲染“组件风格”。
      expect(find.text(h.l10n.appSurfaceGlassStyle), findsOneWidget);

      // 返回后清空搜索框，验证“毛玻璃”已记入最近搜索并可删除。
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(FontAwesomeIcons.circleXmark.data));
      await tester.pumpAndSettle();

      final recentChip = find.byKey(
        const ValueKey<String>('settings_search_recent_毛玻璃'),
      );
      expect(recentChip, findsOneWidget);

      // 点最近搜索复用，再清空并删掉该记录。
      await tester.tap(recentChip);
      await tester.pumpAndSettle();
      expect(find.text('毛玻璃'), findsWidgets);

      await tester.tap(find.byIcon(FontAwesomeIcons.circleXmark.data));
      await tester.pumpAndSettle();
      await tester.tap(find.text(h.l10n.autoT0130));
      await tester.pumpAndSettle();
      expect(recentChip, findsNothing);

      await h.unmount();
    },
  );

  testWidgets('navigates directly to HomeBarStylePage behavior tab', (
    tester,
  ) async {
    final h = await pumpPage(tester, const SettingsSearchPage());
    await tester.enterText(find.byType(TextField), '应用首页');
    await tester.pumpAndSettle();

    final tile = find.byKey(
      const ValueKey<String>(
        'settings_search_result_appearance_home_bar_behavior',
      ),
    );
    expect(tile, findsOneWidget);
    await tester.tap(tile);
    await tester.pumpAndSettle();

    expect(find.byType(HomeBarStylePage), findsOneWidget);
    expect(find.text(h.l10n.homeBarStyleInitialTab), findsOneWidget);
    expect(find.text(h.l10n.homeBarStyleTabOrderGroup), findsOneWidget);
    await h.unmount();
  });

  testWidgets('navigates with SettingsSpotlightScope to deep editor toggle', (
    tester,
  ) async {
    final h = await pumpPage(tester, const SettingsSearchPage());
    await tester.enterText(find.byType(TextField), '手动保存');
    await tester.pumpAndSettle();

    final tile = find.byKey(
      const ValueKey<String>('settings_search_result_editor_manual_save'),
    );
    expect(tile, findsOneWidget);
    await tester.tap(tile);
    // 等待路由转场与微光动画全部自然走完，确保无残留 Timer。
    await tester.pumpAndSettle(const Duration(seconds: 2));

    expect(find.byType(EditorSettingsPage), findsOneWidget);
    expect(find.byType(SettingsSpotlightScope), findsOneWidget);
    expect(find.text(h.l10n.settingsManualSave), findsOneWidget);
    await h.unmount();
  });

  testWidgets('opens language picker dialog directly and updates live value', (
    tester,
  ) async {
    final h = await pumpPage(tester, const SettingsSearchPage());
    final langTile = find.byKey(
      const ValueKey<String>('settings_search_quick_language'),
    );
    expect(langTile, findsOneWidget);
    expect(find.text('中文'), findsOneWidget);

    await tester.tap(langTile);
    await tester.pumpAndSettle();

    expect(find.text(h.l10n.languageDialogTitle), findsOneWidget);
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();

    expect(h.settings.appLocaleCode, 'en');
    expect(find.text('English'), findsOneWidget);
    await h.unmount();
  });

  testWidgets('category chip filters results and empty state offers recovery', (
    tester,
  ) async {
    final h = await pumpPage(tester, const SettingsSearchPage());

    // 仅选择“数据与安全”分类即可列出该分组下的所有设置。
    final dataChip = find.byKey(
      const ValueKey<String>('settings_search_category_dataSecurity'),
    );
    await tester.tap(dataChip);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('settings_search_result_app_lock')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('settings_search_result_appearance')),
      findsNothing,
    );

    // 在该分类下搜索仅存在于“通用”的词“外观”→ 显示无结果空态与“在全部设置中搜索”。
    await tester.enterText(find.byType(TextField), '外观');
    await tester.pumpAndSettle();
    expect(find.text(h.l10n.settingsSearchNoResults), findsOneWidget);

    final clearBtn = find.byKey(
      const ValueKey<String>('settings_search_clear_category_empty'),
    );
    expect(clearBtn, findsOneWidget);
    await tester.tap(clearBtn);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('settings_search_result_appearance')),
      findsOneWidget,
    );
    await h.unmount();
  });

  testWidgets(
    'desktop keyboard arrows move focus, Enter opens, and Esc steps back cleanly',
    (tester) async {
      final h = await pumpPage(
        tester,
        const SettingsRoutePage(),
        size: const Size(1280, 800),
      );

      await tester.tap(find.byTooltip(h.l10n.settingsSearchTooltip));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsSearchPage), findsOneWidget);

      await tester.enterText(find.byType(TextField), '手动保存');
      await tester.pumpAndSettle();

      // 方向键 ↓ 选中第一项并按 Enter 直接打开编辑器设置页。
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle(const Duration(seconds: 2));
      expect(find.byType(EditorSettingsPage), findsOneWidget);

      // 返回搜索页，测试 Esc 先清空关键词、再退出搜索页。
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsSearchPage), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        isEmpty,
      );
      expect(
        find.byKey(const ValueKey<String>('settings_search_recent_手动保存')),
        findsOneWidget,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsSearchPage), findsNothing);
      await h.unmount();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'locates deep AI output language on 320x640 1.3x and keeps custom input focused through glow',
    (tester) async {
      final h = await pumpPage(
        tester,
        const SettingsSearchPage(),
        size: const Size(320, 640),
        textScale: 1.3,
        featuresRaw: '{"ai":true}',
      );

      await tester.enterText(find.byType(TextField), '回答语言');
      await tester.pumpAndSettle();

      final tile = find.byKey(
        const ValueKey<String>('settings_search_result_ai_style_prefs'),
      );
      expect(tile, findsOneWidget);
      await tester.tap(tile);

      // 推进过路由转场与滚动，此时微光正在亮起但尚未结束。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 450));

      expect(find.byType(AiSettingsPage), findsOneWidget);
      final scrollable = tester.state<ScrollableState>(
        find.descendant(
          of: find.byType(AiSettingsPage),
          matching: find.byType(Scrollable),
        ),
      );
      expect(scrollable.position.pixels, greaterThan(0));

      final outputLang = find.text(h.l10n.aiOutputLanguage);
      expect(outputLang, findsOneWidget);
      final langRect = tester.getRect(outputLang);
      expect(langRect.top, greaterThanOrEqualTo(0));
      expect(langRect.bottom, lessThanOrEqualTo(640));

      // 微光结束前切到“自定义”并开始编辑，等待微光彻底结束后焦点与输入内容均保留。
      await tester.tap(find.text(h.l10n.aiLanguageCustom));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      final customInput = find.descendant(
        of: find.byType(AiSettingsPage),
        matching: find.byType(TextField),
      );
      expect(customInput, findsOneWidget);
      await tester.tap(customInput);
      await tester.pump();
      await tester.enterText(customInput, '日本語');
      await tester.pump();

      // 此时输入框已获焦；等待微光停留 + 淡出完全结束。
      final editableBefore = tester.state<EditableTextState>(
        find.descendant(of: customInput, matching: find.byType(EditableText)),
      );
      expect(editableBefore.widget.focusNode.hasFocus, isTrue);

      await tester.pumpAndSettle(const Duration(seconds: 3));

      final editableAfter = tester.state<EditableTextState>(
        find.descendant(of: customInput, matching: find.byType(EditableText)),
      );
      expect(editableAfter.widget.focusNode.hasFocus, isTrue);
      expect(editableAfter.widget.controller.text, '日本語');
      await h.unmount();
    },
  );

  testWidgets(
    'fast desktop submit before next frame opens the new query top match',
    (tester) async {
      final h = await pumpPage(
        tester,
        const SettingsSearchPage(initialQuery: '通用'),
        size: const Size(1280, 800),
      );

      // 模拟同帧内替换输入并立刻按回车（尚未经历下一次 build）。
      final field = tester.widget<TextField>(find.byType(TextField));
      field.controller!.text = '手动保存';
      field.onChanged!('手动保存');
      field.onSubmitted!('手动保存');

      await tester.pumpAndSettle(const Duration(seconds: 2));
      expect(find.byType(EditorSettingsPage), findsOneWidget);
      expect(find.byType(AppearancePage), findsNothing);
      await h.unmount();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'first arrow up scrolls the last off-screen result into view on desktop',
    (tester) async {
      final h = await pumpPage(
        tester,
        const SettingsSearchPage(initialQuery: '通用'),
        size: const Size(1280, 560),
      );

      final listFinder = find.byType(ListView);
      final scrollable = tester.state<ScrollableState>(
        find.descendant(of: listFinder, matching: find.byType(Scrollable)),
      );
      expect(scrollable.position.pixels, 0);
      expect(scrollable.position.maxScrollExtent, greaterThan(200));

      // 在顶部首次按 ↑ 跳至末尾项，列表应自动滚到底部让该项完整可见。
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();

      expect(scrollable.position.pixels, greaterThan(0));
      final focusedTile = find.byWidgetPredicate(
        (widget) =>
            widget is KeyedSubtree &&
            widget.key is GlobalKey &&
            widget.child.key is ValueKey<String> &&
            (widget.child.key! as ValueKey<String>).value.startsWith(
              'settings_search_result_',
            ),
      );
      expect(focusedTile, findsOneWidget);
      final tileRect = tester.getRect(focusedTile);
      final viewportRect = tester.getRect(listFinder);
      expect(tileRect.top, greaterThanOrEqualTo(viewportRect.top - 1));
      expect(tileRect.bottom, lessThanOrEqualTo(viewportRect.bottom + 1));
      await h.unmount();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets('changing search query resets results scroll position to top', (
    tester,
  ) async {
    final h = await pumpPage(
      tester,
      const SettingsSearchPage(initialQuery: '通用'),
      size: const Size(420, 640),
    );

    final listFinder = find.byType(ListView);
    final scrollable = tester.state<ScrollableState>(
      find.descendant(of: listFinder, matching: find.byType(Scrollable)),
    );
    await tester.drag(listFinder, const Offset(0, -1000));
    await tester.pumpAndSettle();
    expect(scrollable.position.pixels, greaterThan(200));

    await tester.enterText(find.byType(TextField), '外观');
    await tester.pumpAndSettle();

    expect(scrollable.position.pixels, 0);
    final topResult = find.byKey(
      const ValueKey<String>('settings_search_result_appearance'),
    );
    expect(topResult, findsOneWidget);
    final rect = tester.getRect(topResult);
    final viewport = tester.getRect(listFinder);
    expect(rect.top, greaterThanOrEqualTo(viewport.top));
    expect(rect.bottom, lessThanOrEqualTo(viewport.bottom));
    await h.unmount();
  });

  testWidgets(
    'to-do show completed search navigates directly to todoShowCompleted spotlight',
    (tester) async {
      final h = await pumpPage(
        tester,
        const SettingsSearchPage(),
        featuresRaw: '{"todos":true}',
      );

      await tester.enterText(find.byType(TextField), '显示已完成');
      await tester.pumpAndSettle();

      final tile = find.byKey(
        const ValueKey<String>('settings_search_result_todo_show_completed'),
      );
      expect(tile, findsOneWidget);
      await tester.tap(tile);
      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(find.byType(TodoSettingsPage), findsOneWidget);
      final scope = tester.widget<SettingsSpotlightScope>(
        find.byType(SettingsSpotlightScope),
      );
      expect(scope.targetId, SettingsSpotlightIds.todoShowCompleted);
      await h.unmount();
    },
  );

  testWidgets(
    'glass mode never wraps GlassSurface in Opacity or FadeTransition during transitions',
    (tester) async {
      void expectNoOpacityAncestorOnGlass() {
        for (final element in find.byType(GlassSurface).evaluate()) {
          var wrappedInOpacity = false;
          element.visitAncestorElements((Element ancestor) {
            final widget = ancestor.widget;
            if (widget is Opacity ||
                widget is FadeTransition ||
                widget is GlassRevealContent) {
              wrappedInOpacity = true;
              return false;
            }
            return true;
          });
          expect(
            wrappedInOpacity,
            isFalse,
            reason:
                'GlassSurface must not be wrapped in Opacity/FadeTransition',
          );
        }
      }

      final h = await pumpPage(
        tester,
        const Scaffold(body: SettingsPage()),
        glass: true,
      );

      // 路由转场中段检查。
      await tester.tap(find.byTooltip(h.l10n.settingsSearchTooltip));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(GlassSurface), findsWidgets);
      expectNoOpacityAncestorOnGlass();
      await tester.pumpAndSettle();

      // 空闲态 ↔ 搜索结果切换中段检查：玻璃卡片走 GlassRevealTransition。
      await tester.enterText(find.byType(TextField), '外观');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(GlassRevealTransition), findsWidgets);
      expect(find.byType(GlassSurface), findsWidgets);
      expectNoOpacityAncestorOnGlass();

      await tester.pumpAndSettle();
      await h.unmount();
    },
  );

  testWidgets(
    'renders without overflow on narrow 320dp 1.3x dark glass and wide 1280x800',
    (tester) async {
      // 窄屏 320dp + 1.3x 字体 + 深色玻璃。
      var h = await pumpPage(
        tester,
        const SettingsSearchPage(initialQuery: '外观'),
        size: const Size(320, 640),
        brightness: Brightness.dark,
        textScale: 1.3,
        glass: true,
      );
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey<String>('settings_search_result_appearance')),
        findsOneWidget,
      );
      await h.unmount();

      // 宽屏 1280×800 + 亮色经典。
      h = await pumpPage(
        tester,
        const SettingsSearchPage(initialQuery: '备份'),
        size: const Size(1280, 800),
        brightness: Brightness.light,
      );
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(
          const ValueKey<String>('settings_search_result_local_backup'),
        ),
        findsOneWidget,
      );
      await h.unmount();
    },
  );
}
