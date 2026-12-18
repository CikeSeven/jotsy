import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/app/launch_brand_mark.dart';
import 'package:node_diary/app/launch_splash_theme.dart';
import 'package:node_diary/app/node_diary_app.dart';
import 'package:node_diary/app/theme/theme.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/onboarding_preferences.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/ui/app_surface/models/app_surface_settings.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_card_style_settings.dart';
import 'package:node_diary/ui/diaries/models/diary_card_style/diary_timeline_behavior.dart';
import 'package:node_diary/ui/diaries/providers/diary_filters.dart';
import 'package:node_diary/ui/diaries/widgets/diaries_empty_state.dart';
import 'package:node_diary/ui/diaries/widgets/diary_timeline/timeline_post_card.dart';
import 'package:node_diary/ui/home/pages/home_page.dart';
import 'package:node_diary/ui/notebooks/models/home_notebook_scope_memory.dart';
import 'package:node_diary/ui/notebooks/providers/home_notebook_scope_provider.dart';
import 'package:node_diary/ui/notebooks/widgets/notebook_switcher_chip.dart';
import 'package:node_diary/ui/widgets/launch_reveal.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _loader = ValueKey<String>('bootstrap_loader');

Future<void> _pumpApp(
  WidgetTester tester, {
  Duration? diariesDelay,
  bool launchBrandMark = false,
  Color? launchSeedColor,
  Map<String, Object> preferences = const <String, Object>{},
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    SettingsService.onboardingKey: OnboardingPreferences.completedCurrent
        .encode(),
    ...preferences,
  });
  final database = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(database.close);
  final settings = await SettingsService.create();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        settingsServiceProvider.overrideWith((ref) async => settings),
        if (diariesDelay != null)
          pagedDiariesProvider.overrideWith(
            (ref, query) => Stream.fromFuture(
              Future<PagedDiariesResult>.delayed(
                diariesDelay,
                () => PagedDiariesResult(
                  items: const <DiaryWithTags>[],
                  limit: query.limit,
                  hasMore: false,
                ),
              ),
            ),
          ),
      ],
      child: NodeDiaryApp(
        launchBrandMark: launchBrandMark,
        launchSeedColor: launchSeedColor,
      ),
    ),
  );
}

/// 推进到首页挂载的那一帧（快速启动，数据由内存库给出）。
Future<void> _pumpUntilHome(WidgetTester tester) async {
  for (var frame = 0; frame < 120; frame++) {
    if (find.byType(HomePage).evaluate().isNotEmpty) {
      return;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  fail('the home page never mounted');
}

/// 首页里每个启动编排槽位当前的不透明度。
List<double> _revealOpacities(WidgetTester tester) => <double>[
  for (final reveal in find.byType(LaunchReveal).evaluate())
    tester
        .widget<Opacity>(
          find
              .descendant(
                of: find.byElementPredicate((element) => element == reveal),
                matching: find.byType(Opacity),
              )
              .first,
        )
        .opacity,
];

/// 原生启动资源里的颜色（亮色取 values，暗色取 values-night）。
Color _nativeColor(
  String name, {
  required bool night,
  String file = 'colors.xml',
}) {
  final xml = File(
    'android/app/src/main/res/${night ? 'values-night' : 'values'}/$file',
  ).readAsStringSync();
  final hex = RegExp(
    '<color name="$name">#([0-9A-Fa-f]{6})</color>',
  ).firstMatch(xml)!.group(1)!;
  return Color(0xFF000000 | int.parse(hex, radix: 16));
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(Duration.zero);
}

void main() {
  testWidgets('fast bootstrap goes straight home without a loader flash', (
    tester,
  ) async {
    await _pumpApp(tester);
    for (var frame = 0; frame < 25; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byKey(_loader), findsNothing, reason: '$frame');
    }
    await tester.pumpAndSettle();
    expect(find.byType(HomePage), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('the first bootstrap frame paints a full-screen background', (
    tester,
  ) async {
    await _pumpApp(tester);
    // 首帧设置仍在加载，处于空白底阶段；它必须铺满屏幕，否则什么都不画，
    // Android 移除原生启动背景后会透出黑色 Surface。
    final blank = find.byKey(const ValueKey<String>('bootstrap_blank'));
    expect(blank, findsOneWidget);
    expect(
      tester.getSize(blank),
      tester.view.physicalSize / tester.view.devicePixelRatio,
    );
    await tester.pumpAndSettle();
    await _unmount(tester);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      'the first frame continues the native splash in ${brightness.name} mode',
      (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        await _pumpApp(tester, launchBrandMark: true);

        // 首帧尚未读到设置，用的是默认种子色主题：底色与图形颜色必须等于原生
        // 启动资源，图形在屏幕正中，系统闪屏移除时画面不变。
        final night = brightness == Brightness.dark;
        final blank = find.byKey(const ValueKey<String>('bootstrap_blank'));
        expect(
          tester.widget<ColoredBox>(blank).color,
          _nativeColor('launch_background', night: night),
        );
        final mark = find.byType(LaunchBrandMark);
        expect(tester.getCenter(mark), tester.getCenter(blank));
        expect(
          Theme.of(tester.element(mark)).colorScheme.primary,
          _nativeColor('launch_brand_mark', night: night),
        );
        await tester.pumpAndSettle();
        await _unmount(tester);
      },
    );
  }

  for (final brightness in Brightness.values) {
    testWidgets(
      'a theme-colored splash continues in its colors in ${brightness.name} mode',
      (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        // 主题色为粉色（HCT 色相约 6°）：系统闪屏按 6° 那一档画
        // （launch_splash_themes.xml），原生把档位经入口参数传来。
        const pink = Color(0xFFD81B60);
        const slot = LaunchSplashTheme.firstHueIndex + 2;
        expect(LaunchSplashTheme.indexFor(pink), slot);
        await _pumpApp(
          tester,
          launchBrandMark: true,
          launchSeedColor: LaunchSplashTheme.seedFor(slot),
          preferences: <String, Object>{
            'app.settings.theme_seed_color_value': pink.toARGB32(),
          },
        );

        // 首帧尚未读到设置：底色与图形颜色等于该档的原生闪屏主题。
        final night = brightness == Brightness.dark;
        final blank = find.byKey(const ValueKey<String>('bootstrap_blank'));
        expect(
          tester.widget<ColoredBox>(blank).color,
          _nativeColor(
            'launch_splash_hue006_background',
            night: night,
            file: 'launch_splash_themes.xml',
          ),
        );
        final mark = find.byType(LaunchBrandMark);
        expect(
          Theme.of(tester.element(mark)).colorScheme.primary,
          _nativeColor(
            'launch_splash_hue006_mark',
            night: night,
            file: 'launch_splash_themes.xml',
          ),
        );

        // 读到设置后落在真正的主题色上。
        await _pumpUntilHome(tester);
        await tester.pumpAndSettle();
        expect(
          Theme.of(tester.element(find.byType(HomePage))).colorScheme.primary,
          buildSeededAppTheme(pink, brightness).colorScheme.primary,
        );
        await _unmount(tester);
      },
    );
  }

  testWidgets('home rises in slot by slot as the brand mark recedes', (
    tester,
  ) async {
    await _pumpApp(tester, launchBrandMark: true);
    await _pumpUntilHome(tester);

    // 挂载首页的这一帧：顶栏、标签栏、导航与 FAB 都还在起点，品牌图形仍完整。
    final initial = _revealOpacities(tester);
    expect(initial, hasLength(greaterThanOrEqualTo(4)));
    expect(initial, everyElement(0));
    expect(find.byType(LaunchBrandMark), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.byType(LaunchBrandMark), findsNothing);
    expect(_revealOpacities(tester), everyElement(1));
    await _unmount(tester);
  });

  testWidgets('reduce motion goes straight to the settled home', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _pumpApp(tester, launchBrandMark: true);
    await _pumpUntilHome(tester);

    expect(find.byType(LaunchBrandMark), findsNothing);
    expect(_revealOpacities(tester), everyElement(1));
    await tester.pumpAndSettle();
    await _unmount(tester);
  });

  testWidgets('slow bootstrap shows the loader for a minimum duration', (
    tester,
  ) async {
    await _pumpApp(tester, diariesDelay: const Duration(milliseconds: 400));

    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(_loader), findsNothing);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(_loader), findsOneWidget);

    // 数据在 400ms 到达，但加载页需至少保留到 250 + 500 = 750ms。
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(HomePage), findsNothing);
    expect(find.byKey(_loader), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.byType(HomePage), findsOneWidget);
    expect(find.byKey(_loader), findsNothing);
    await _unmount(tester);
  });

  testWidgets('the diary list is already there on the first home frame', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      SettingsService.onboardingKey: OnboardingPreferences.completedCurrent
          .encode(),
    });
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final settings = await SettingsService.create();
    // 非默认排序：预热必须与日记页首帧的查询完全一致才能命中同一实例。
    await settings.setDiarySortModeRaw('titleAsc');
    await tester.runAsync(
      () => database.createDiary(
        title: 'Warm start',
        contentDocJson: '[{"insert":"body\\n"}]',
        contentText: 'body',
        metadataJson: '{}',
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsServiceProvider.overrideWith((ref) async => settings),
        ],
        child: const NodeDiaryApp(),
      ),
    );
    var sawHome = false;
    for (var frame = 0; frame < 120 && !sawHome; frame++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
      await tester.pump(const Duration(milliseconds: 16));
      if (find.byType(HomePage).evaluate().isEmpty) {
        continue;
      }
      sawHome = true;
      // 首页出现的同一帧里列表已有数据，不会先空白/转圈再硬切。
      expect(find.text('Warm start'), findsOneWidget);
    }
    expect(sawHome, isTrue);
    await _unmount(tester);
  });

  testWidgets('a restored notebook is already listed on the first home frame', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      SettingsService.onboardingKey: OnboardingPreferences.completedCurrent
          .encode(),
    });
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final settings = await SettingsService.create();
    final travel = (await tester.runAsync(
      () => database.createNotebook(
        name: 'Travel',
        kind: NotebookKind.manual,
        visibility: NotebookVisibility.normal,
        // 本子自己的排序：预热要按恢复的范围与它的排序查询，才能命中日记页
        // 首帧的同一实例。
        payload: NotebookPayload(sort: NotebookSort.createdAsc),
      ),
    ))!;
    await tester.runAsync(() async {
      await database.createDiary(
        title: 'In the notebook',
        contentDocJson: '[{"insert":"body\\n"}]',
        contentText: 'body',
        metadataJson: '{}',
        notebookIds: <String>[travel],
      );
      await database.createDiary(
        title: 'Elsewhere',
        contentDocJson: '[{"insert":"body\\n"}]',
        contentText: 'body',
        metadataJson: '{}',
      );
    });
    await settings.setHomeLastScopeRaw(
      HomeNotebookScopeMemory.encode(notebookId: travel),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsServiceProvider.overrideWith((ref) async => settings),
        ],
        child: const NodeDiaryApp(),
      ),
    );
    var sawHome = false;
    for (var frame = 0; frame < 120 && !sawHome; frame++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
      await tester.pump(const Duration(milliseconds: 16));
      if (find.byType(HomePage).evaluate().isEmpty) {
        continue;
      }
      sawHome = true;
      // 首页一出现就停在上次的本子里，不先闪全部日记或空列表。
      expect(find.text('In the notebook'), findsOneWidget);
      expect(find.text('Elsewhere'), findsNothing);
    }
    expect(sawHome, isTrue);
    await _unmount(tester);
  });

  testWidgets('MaterialApp stays mounted when settings finish loading', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      SettingsService.onboardingKey: OnboardingPreferences.completedCurrent
          .encode(),
      'app.settings.theme_mode': 'dark',
    });
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final settings = await SettingsService.create();
    final settingsCompleter = Completer<SettingsService>();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsServiceProvider.overrideWith(
            (ref) => settingsCompleter.future,
          ),
        ],
        child: const NodeDiaryApp(launchBrandMark: true),
      ),
    );

    // 首帧设置仍在加载：记下此时挂载的 MaterialApp Element。
    final shellElementBefore = tester.element(find.byType(MaterialApp));

    settingsCompleter.complete(settings);
    await _pumpUntilHome(tester);

    // 设置加载完成后仍然是同一个 MaterialApp 实例，没有整棵卸载重挂。
    final shellElementAfter = tester.element(find.byType(MaterialApp));
    expect(identical(shellElementBefore, shellElementAfter), isTrue);
    await tester.pumpAndSettle();
    expect(
      identical(shellElementBefore, tester.element(find.byType(MaterialApp))),
      isTrue,
    );
    await _unmount(tester);
  });

  testWidgets('first home frame renders notebook switcher with zero tags', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      SettingsService.onboardingKey: OnboardingPreferences.completedCurrent
          .encode(),
    });
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final settings = await SettingsService.create();
    // 0 个标签 + 1 个日记本（复现 #569 截图状态）：首帧就应直接画出
    // “全部日记”切换胶囊，不再先画空白占位或 36→0→36dp 跳变。
    await tester.runAsync(
      () => database.createNotebook(
        name: 'Work',
        kind: NotebookKind.manual,
        visibility: NotebookVisibility.normal,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsServiceProvider.overrideWith((ref) async => settings),
        ],
        child: const NodeDiaryApp(launchBrandMark: true),
      ),
    );
    await _pumpUntilHome(tester);

    expect(find.byType(NotebookSwitcherChip), findsOneWidget);
    await tester.pumpAndSettle();
    await _unmount(tester);
  });

  testWidgets('remembered tag filters are applied on the first home frame', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      SettingsService.onboardingKey: OnboardingPreferences.completedCurrent
          .encode(),
    });
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final settings = await SettingsService.create();
    late int focusTagId;
    await tester.runAsync(() async {
      focusTagId = await database.createTag(name: 'Focus', color: 0xFF336699);
      await database.createDiary(
        title: 'Tagged diary',
        contentDocJson: '[{"insert":"body\\n"}]',
        contentText: 'body',
        metadataJson: '{}',
        tagIds: <int>[focusTagId],
      );
      await database.createDiary(
        title: 'Untagged diary',
        contentDocJson: '[{"insert":"body\\n"}]',
        contentText: 'body',
        metadataJson: '{}',
      );
    });
    await settings.setTagFilterMemoryEnabled(true);
    await settings.setRememberedTagFilterIdsRaw('$focusTagId');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsServiceProvider.overrideWith((ref) async => settings),
        ],
        child: const NodeDiaryApp(),
      ),
    );
    await _pumpUntilHome(tester);

    // 首页出现的第一帧就已经按记住的标签筛选好，不先闪出全部日记。
    expect(find.text('Tagged diary'), findsOneWidget);
    expect(find.text('Untagged diary'), findsNothing);
    await tester.pumpAndSettle();
    await _unmount(tester);
  });

  testWidgets('timeline layout participates in launch reveal on cold start', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      SettingsService.onboardingKey: OnboardingPreferences.completedCurrent
          .encode(),
    });
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final settings = await SettingsService.create();
    await settings.setDiaryLayoutModeRaw('timeline');
    await tester.runAsync(
      () => database.createDiary(
        title: 'Timeline entry',
        contentDocJson: '[{"insert":"body\\n"}]',
        contentText: 'body',
        metadataJson: '{}',
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsServiceProvider.overrideWith((ref) async => settings),
        ],
        child: const NodeDiaryApp(launchBrandMark: true),
      ),
    );
    await _pumpUntilHome(tester);

    // 时间线卡片与日期锚点均纳入 LaunchReveal：首帧不透明度和其余槽位同为 0。
    expect(find.text('Timeline entry'), findsOneWidget);
    expect(_revealOpacities(tester), everyElement(0));

    // 时间线今日锚点带持续呼吸动画，不能用 pumpAndSettle；先推一帧让帧后回调
    // 启动揭幕动画，再推进过揭幕总时长即可。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(_revealOpacities(tester), everyElement(1));
    await _unmount(tester);
  });

  testWidgets('empty diary list participates in launch reveal on cold start', (
    tester,
  ) async {
    await _pumpApp(tester, launchBrandMark: true);
    await _pumpUntilHome(tester);

    final emptyReveal = find.ancestor(
      of: find.byType(DiariesEmptyState),
      matching: find.byType(LaunchReveal),
    );
    expect(emptyReveal, findsOneWidget);
    expect(_revealOpacities(tester), everyElement(0));

    await tester.pumpAndSettle();
    expect(_revealOpacities(tester), everyElement(1));
    await _unmount(tester);
  });

  testWidgets(
    'returning from a restored notebook to all diaries keeps remembered tag filters',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        SettingsService.onboardingKey: OnboardingPreferences.completedCurrent
            .encode(),
      });
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final settings = await SettingsService.create();
      late String travelId;
      late int focusTagId;
      await tester.runAsync(() async {
        travelId = await database.createNotebook(
          name: 'Travel',
          kind: NotebookKind.manual,
          visibility: NotebookVisibility.normal,
        );
        focusTagId = await database.createTag(name: 'Focus', color: 0xFF336699);
        await database.createDiary(
          title: 'Notebook entry',
          contentDocJson: '[{"insert":"body\\n"}]',
          contentText: 'body',
          metadataJson: '{}',
          notebookIds: <String>[travelId],
        );
        await database.createDiary(
          title: 'All tagged entry',
          contentDocJson: '[{"insert":"body\\n"}]',
          contentText: 'body',
          metadataJson: '{}',
          tagIds: <int>[focusTagId],
        );
        await database.createDiary(
          title: 'All untagged entry',
          contentDocJson: '[{"insert":"body\\n"}]',
          contentText: 'body',
          metadataJson: '{}',
        );
      });
      await settings.setHomeLastScopeRaw(
        HomeNotebookScopeMemory.encode(notebookId: travelId),
      );
      await settings.setTagFilterMemoryEnabled(true);
      await settings.setRememberedTagFilterIdsRaw('$focusTagId');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(database),
            settingsServiceProvider.overrideWith((ref) async => settings),
          ],
          child: const NodeDiaryApp(),
        ),
      );
      await _pumpUntilHome(tester);
      await tester.pumpAndSettle();

      // 在日记本里：只显示本子里的日记，当前筛选为空。
      expect(find.text('Notebook entry'), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(HomePage)),
      );
      expect(container.read(diaryFilterProvider).selectedTagIds, isEmpty);

      // 返回全部日记：此前记住的标签筛选必须完整恢复。
      container.read(homeNotebookScopeProvider.notifier).showAll();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pumpAndSettle();

      expect(container.read(diaryFilterProvider).selectedTagIds, <int>{
        focusTagId,
      });
      expect(find.text('All tagged entry'), findsOneWidget);
      expect(find.text('All untagged entry'), findsNothing);
      await _unmount(tester);
    },
  );

  testWidgets('a restored notebook prewarms scope tags on the first frame', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    SharedPreferences.setMockInitialValues(<String, Object>{
      SettingsService.onboardingKey: OnboardingPreferences.completedCurrent
          .encode(),
    });
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final settings = await SettingsService.create();
    late String travelId;
    await tester.runAsync(() async {
      travelId = await database.createNotebook(
        name: 'Travel',
        kind: NotebookKind.manual,
        visibility: NotebookVisibility.normal,
      );
      final globalTagId = await database.createTag(
        name: 'GlobalOnlyTag',
        color: 0xFF336699,
      );
      await database.createDiary(
        title: 'Outside diary',
        contentDocJson: '[{"insert":"body\\n"}]',
        contentText: 'body',
        metadataJson: '{}',
        tagIds: <int>[globalTagId],
      );
      await database.createDiary(
        title: 'Inside untagged diary',
        contentDocJson: '[{"insert":"body\\n"}]',
        contentText: 'body',
        metadataJson: '{}',
        notebookIds: <String>[travelId],
      );
    });
    await settings.setHomeLastScopeRaw(
      HomeNotebookScopeMemory.encode(notebookId: travelId),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsServiceProvider.overrideWith((ref) async => settings),
        ],
        child: const NodeDiaryApp(),
      ),
    );
    await _pumpUntilHome(tester);

    // 首帧即已预热该日记本的 scopeTagIdsProvider：不会先闪出全局标签再消失。
    expect(find.text('Inside untagged diary'), findsOneWidget);
    expect(find.textContaining('GlobalOnlyTag'), findsNothing);
    await tester.pumpAndSettle();
    await _unmount(tester);
  });

  testWidgets(
    'corrupted remembered tag filter preference does not block app startup',
    (tester) async {
      // 模拟偏好存储中该键类型损坏（写入整数而非字符串）。
      SharedPreferences.setMockInitialValues(<String, Object>{
        SettingsService.onboardingKey: OnboardingPreferences.completedCurrent
            .encode(),
        'app.settings.tag_filter_memory_enabled': true,
        'app.settings.remembered_tag_filter_ids': 12345,
      });
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final settings = await SettingsService.create();
      await tester.runAsync(
        () => database.createDiary(
          title: 'Healthy entry',
          contentDocJson: '[{"insert":"body\\n"}]',
          contentText: 'body',
          metadataJson: '{}',
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(database),
            settingsServiceProvider.overrideWith((ref) async => settings),
          ],
          child: const NodeDiaryApp(),
        ),
      );
      await _pumpUntilHome(tester);
      await tester.pumpAndSettle();

      expect(find.byType(HomePage), findsOneWidget);
      expect(find.text('Healthy entry'), findsOneWidget);
      await _unmount(tester);
    },
  );

  testWidgets(
    'solid timeline posts still fade in via Opacity when global glass cards is on',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        SettingsService.onboardingKey: OnboardingPreferences.completedCurrent
            .encode(),
      });
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final settings = await SettingsService.create();
      await settings.setDiaryLayoutModeRaw('timeline');
      // 全局卡片开启玻璃，但时间线独立样式保持默认实色（tl.glass == false）。
      await settings.setAppSurfaceRaw(
        const AppSurfaceSettings(
          glass: AppGlassStyle(mode: AppGlassMode.glass),
        ).encode(),
      );
      await settings.setDiaryCardStyleRaw(
        const DiaryCardStyleSettings(
          timelineStyle: DiaryTimelineStyle(glass: false, halo: false),
        ).encode(),
      );
      await tester.runAsync(
        () => database.createDiary(
          title: 'Solid timeline post',
          contentDocJson: '[{"insert":"body\\n"}]',
          contentText: 'body',
          metadataJson: '{}',
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(database),
            settingsServiceProvider.overrideWith((ref) async => settings),
          ],
          child: const NodeDiaryApp(launchBrandMark: true),
        ),
      );
      await _pumpUntilHome(tester);

      final postCard = find.byType(TimelinePostCard);
      expect(postCard, findsOneWidget);
      // 实色时间线卡片必须走普通 Opacity 淡入，首帧透明度为 0 而非已完全可见。
      final opacityAncestor = find.ancestor(
        of: postCard,
        matching: find.byType(Opacity),
      );
      expect(opacityAncestor, findsAtLeastNWidgets(1));
      expect(tester.widget<Opacity>(opacityAncestor.first).opacity, 0.0);

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      expect(tester.widget<Opacity>(opacityAncestor.first).opacity, 1.0);
      await _unmount(tester);
    },
  );

  testWidgets('timeline respects user entrance preference on cold start', (
    tester,
  ) async {
    Future<void> checkEntrance(
      TimelineEntranceStyle entrance, {
      required bool expectLaunchReveal,
      required bool expectVerticalRise,
    }) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        SettingsService.onboardingKey: OnboardingPreferences.completedCurrent
            .encode(),
      });
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final settings = await SettingsService.create();
      await settings.setDiaryLayoutModeRaw('timeline');
      await settings.setDiaryCardStyleRaw(
        DiaryCardStyleSettings(
          timelineStyle: const DiaryTimelineStyle(halo: false),
          timelineBehavior: DiaryTimelineBehavior(entrance: entrance),
        ).encode(),
      );
      await tester.runAsync(
        () => database.createDiary(
          title: 'Entrance ${entrance.name}',
          contentDocJson: '[{"insert":"body\\n"}]',
          contentText: 'body',
          metadataJson: '{}',
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(database),
            settingsServiceProvider.overrideWith((ref) async => settings),
          ],
          child: const NodeDiaryApp(launchBrandMark: true),
        ),
      );
      await _pumpUntilHome(tester);

      final post = find.byType(TimelinePostCard);
      expect(post, findsOneWidget);
      final revealAncestor = find.ancestor(
        of: post,
        matching: find.byType(LaunchReveal),
      );
      expect(
        revealAncestor,
        expectLaunchReveal ? findsOneWidget : findsNothing,
      );
      final yStart = tester.getTopLeft(post).dy;

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      final yEnd = tester.getTopLeft(post).dy;
      if (expectVerticalRise) {
        expect(yStart, greaterThan(yEnd));
      } else {
        expect(yStart, closeTo(yEnd, 0.01));
      }
      await _unmount(tester);
    }

    await checkEntrance(
      TimelineEntranceStyle.none,
      expectLaunchReveal: false,
      expectVerticalRise: false,
    );
    await checkEntrance(
      TimelineEntranceStyle.fade,
      expectLaunchReveal: true,
      expectVerticalRise: false,
    );
    await checkEntrance(
      TimelineEntranceStyle.grow,
      expectLaunchReveal: true,
      expectVerticalRise: true,
    );
  });
}
