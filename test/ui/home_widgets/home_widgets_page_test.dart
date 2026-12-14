import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_content.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_gateway.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_kind.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_settings.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_style.dart';
import 'package:node_diary/ui/home_widgets/models/home_widget_cell_size.dart';
import 'package:node_diary/ui/home_widgets/models/home_widget_style_library.dart';
import 'package:node_diary/ui/home_widgets/pages/home_widget_studio_page.dart';
import 'package:node_diary/ui/home_widgets/pages/home_widgets_page.dart';
import 'package:node_diary/ui/home_widgets/pages/installed_home_widgets_page.dart';
import 'package:node_diary/ui/home_widgets/providers/home_widget_providers.dart';
import 'package:node_diary/ui/home_widgets/sections/home_widget_gallery_card.dart';
import 'package:node_diary/ui/home_widgets/sections/home_widget_quick_capture_options.dart';
import 'package:node_diary/ui/settings/sections/settings_home_groups.dart';
import 'package:node_diary/ui/widgets/expressive_button_group.dart';

import '../../support/diary_drafts_harness.dart';
import '../../support/fake_home_widget_gateway.dart';

void main() {
  group('settings entry', () {
    testWidgets('appears in the General group on Android', (tester) async {
      final h = await DiaryDraftsHarness.create(tester);
      await h.pump(
        const Scaffold(
          body: SingleChildScrollView(child: SettingsGeneralGroup()),
        ),
      );
      expect(find.text(h.l10n.homeWidgetsTitle), findsOneWidget);
      await h.unmount();
    });

    testWidgets('is hidden on desktop', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final h = await DiaryDraftsHarness.create(tester);
      await h.pump(
        const Scaffold(
          body: SingleChildScrollView(child: SettingsGeneralGroup()),
        ),
      );
      expect(find.text(h.l10n.homeWidgetsTitle), findsNothing);
      await h.unmount();
      debugDefaultTargetPlatformOverride = null;
    });
  });

  testWidgets('lists the widgets on the home screen and the gallery', (
    tester,
  ) async {
    final h = await DiaryDraftsHarness.create(tester);
    final gateway = FakeHomeWidgetGateway(
      installed: const <InstalledHomeWidget>[
        InstalledHomeWidget(widgetId: 3, kind: HomeWidgetKind.today),
      ],
    );
    await h.pump(
      HomeWidgetsPage(settingsService: h.settings),
      overrides: [homeWidgetGatewayProvider.overrideWithValue(gateway)],
    );
    final l10n = h.l10n;
    expect(find.text(l10n.homeWidgetsInstalledGroup), findsOneWidget);
    expect(find.text(l10n.homeWidgetsInstalledEmpty), findsNothing);
    expect(find.text(l10n.homeWidgetsInstalledSummary(1)), findsOneWidget);
    expect(find.text(l10n.homeWidgetKindQuickCapture), findsWidgets);

    // 点进独立已添加清单页可以看到桌面上的今日与外观摘要。
    await tester.tap(find.text(l10n.homeWidgetsInstalledGroup));
    await tester.pumpAndSettle();
    expect(find.text(l10n.homeWidgetKindToday), findsOneWidget);
    expect(
      find.text(
        '${l10n.homeWidgetPaletteApp} · ${l10n.homeWidgetBackgroundSurface}',
      ),
      findsOneWidget,
    );
    await h.unmount();
  });

  testWidgets(
    'size filter narrows gallery cards and shortcut strip pins 1x1 directly',
    (tester) async {
      final h = await DiaryDraftsHarness.create(tester);
      tester.view.physicalSize = const Size(420, 2400);
      addTearDown(tester.view.reset);
      final gateway = FakeHomeWidgetGateway();
      await h.pump(
        HomeWidgetsPage(settingsService: h.settings),
        overrides: [homeWidgetGatewayProvider.overrideWithValue(gateway)],
      );
      final l10n = h.l10n;

      // 切到 1×1 筛选：只显示支持 1×1 的小组件（不含 4×2 起的今日速览）。
      await tester.tap(find.widgetWithText(ChoiceChip, '1×1'));
      await tester.pumpAndSettle();
      expect(find.text(l10n.homeWidgetsSizeMatchTitle('1×1')), findsOneWidget);
      expect(find.text(l10n.homeWidgetKindWritingStats), findsWidgets);
      expect(find.text(l10n.homeWidgetKindGlance), findsNothing);

      // 点按单键快捷条带里的“拍照记”直接固定单键快捷小组件。
      await tester.tap(find.text(l10n.homeWidgetQuickActionCamera).first);
      await h.settle();
      expect(gateway.pinRequests, <HomeWidgetKind>[
        HomeWidgetKind.quickShortcut,
      ]);
      final stored = HomeWidgetSettings.decode(
        h.settings.homeWidgetsRawNotifier.value,
      );
      expect(
        (stored.pending.single.instance.content as QuickShortcutContent).action,
        QuickCaptureAction.camera,
      );
      await h.unmount();
    },
  );

  testWidgets(
    'stats, habits and notebook studios persist new content options',
    (tester) async {
      final h = await DiaryDraftsHarness.create(tester);
      _wide(tester);
      final gateway = FakeHomeWidgetGateway(
        installed: const <InstalledHomeWidget>[
          InstalledHomeWidget(widgetId: 11, kind: HomeWidgetKind.writingStats),
          InstalledHomeWidget(widgetId: 12, kind: HomeWidgetKind.habits),
          InstalledHomeWidget(widgetId: 13, kind: HomeWidgetKind.notebook),
        ],
      );
      final l10n = h.l10n;

      await h.pump(
        HomeWidgetStudioPage(
          key: const ValueKey<String>('stats-studio'),
          settingsService: h.settings,
          kind: HomeWidgetKind.writingStats,
          widgetId: 11,
        ),
        overrides: [homeWidgetGatewayProvider.overrideWithValue(gateway)],
      );
      await _openTab(tester, l10n.homeWidgetTabContent);
      await _tapInPanel(
        tester,
        find.text(l10n.homeWidgetStatsMetricTotalWords),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await h.settle();
      expect(
        (HomeWidgetSettings.decode(
                  h.settings.homeWidgetsRawNotifier.value,
                ).instances[11]!.content
                as WritingStatsContent)
            .primaryMetric,
        WritingStatsMetric.totalWords,
      );

      await h.pump(
        HomeWidgetStudioPage(
          key: const ValueKey<String>('habits-studio'),
          settingsService: h.settings,
          kind: HomeWidgetKind.habits,
          widgetId: 12,
        ),
        overrides: [homeWidgetGatewayProvider.overrideWithValue(gateway)],
      );
      await _openTab(tester, l10n.homeWidgetTabContent);
      await _tapInPanel(tester, find.text(l10n.homeWidgetHabitsTapOpen));
      await tester.pump(const Duration(milliseconds: 400));
      await h.settle();
      expect(
        (HomeWidgetSettings.decode(
                  h.settings.homeWidgetsRawNotifier.value,
                ).instances[12]!.content
                as HabitsWidgetContent)
            .tapAction,
        HabitsTapAction.open,
      );

      await h.pump(
        HomeWidgetStudioPage(
          key: const ValueKey<String>('notebook-studio'),
          settingsService: h.settings,
          kind: HomeWidgetKind.notebook,
          widgetId: 13,
        ),
        overrides: [homeWidgetGatewayProvider.overrideWithValue(gateway)],
      );
      await _openTab(tester, l10n.homeWidgetTabContent);
      await _tapInPanel(tester, find.text(l10n.homeWidgetNotebookSmallTapOpen));
      await tester.pump(const Duration(milliseconds: 400));
      await h.settle();
      expect(
        (HomeWidgetSettings.decode(
                  h.settings.homeWidgetsRawNotifier.value,
                ).instances[13]!.content
                as NotebookWidgetContent)
            .smallTapAction,
        NotebookSmallTapAction.open,
      );
      await h.unmount();
    },
  );

  testWidgets('the gallery only offers kinds whose feature is on', (
    tester,
  ) async {
    final h = await DiaryDraftsHarness.create(tester);
    // 足够高，整个组件库一次建好，不必滚动去找。
    tester.view.physicalSize = const Size(400, 4000);
    await h.pump(
      HomeWidgetsPage(settingsService: h.settings),
      overrides: [
        homeWidgetGatewayProvider.overrideWithValue(FakeHomeWidgetGateway()),
      ],
    );
    final l10n = h.l10n;
    // 纪念日默认关闭：组件库里没有纪念日小组件；心情月历跟着日历（默认开）。
    expect(find.text(l10n.homeWidgetKindMoodCalendar), findsWidgets);
    expect(find.text(l10n.homeWidgetKindAnniversary), findsNothing);

    await h.settings.setAppFeaturesRaw(
      '{"calendar":true,"anniversaries":true}',
    );
    await h.settle();
    expect(find.text(l10n.homeWidgetKindAnniversary), findsWidgets);

    await h.settings.setAppFeaturesRaw('{"calendar":false}');
    await h.settle();
    expect(find.text(l10n.homeWidgetKindMoodCalendar), findsNothing);
    await h.unmount();
  });

  testWidgets('designing a new widget pins it and keeps the design pending', (
    tester,
  ) async {
    final h = await DiaryDraftsHarness.create(tester);
    _wide(tester);
    final gateway = FakeHomeWidgetGateway();
    await h.pump(
      HomeWidgetStudioPage(
        settingsService: h.settings,
        kind: HomeWidgetKind.quickCapture,
      ),
      overrides: [homeWidgetGatewayProvider.overrideWithValue(gateway)],
    );
    final l10n = h.l10n;
    await _openTab(tester, l10n.homeWidgetTabStyle);
    await _tapInPanel(tester, find.text(l10n.homeWidgetBackgroundVivid));
    await h.settle();
    await tester.tap(find.text(l10n.homeWidgetAddToHome));
    await h.settle();
    expect(gateway.pinRequests, <HomeWidgetKind>[HomeWidgetKind.quickCapture]);
    final stored = HomeWidgetSettings.decode(
      h.settings.homeWidgetsRawNotifier.value,
    );
    expect(
      stored.pending.single.instance.style.background,
      HomeWidgetBackground.vivid,
    );
    expect(find.text(l10n.homeWidgetPinRequested), findsOneWidget);
    await h.unmount();
  });

  testWidgets('a new recent entries design shows its source in the preview', (
    tester,
  ) async {
    final h = await DiaryDraftsHarness.create(tester);
    _wide(tester);
    final gateway = FakeHomeWidgetGateway();
    await h.pump(
      HomeWidgetStudioPage(
        settingsService: h.settings,
        kind: HomeWidgetKind.recentDiaries,
      ),
      overrides: [homeWidgetGatewayProvider.overrideWithValue(gateway)],
    );
    final l10n = h.l10n;
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomeWidgetStudioPage)),
    );
    // 草稿交给快照，预览才算得出它选的来源。
    expect(
      container.read(homeWidgetPreviewContentProvider),
      RecentDiariesContent.defaults,
    );
    await _openTab(tester, l10n.homeWidgetTabContent);
    await _tapInPanel(tester, find.text(l10n.diaryPinnedBadge));
    await h.settle();
    expect(
      container.read(homeWidgetPreviewContentProvider),
      const RecentDiariesContent(source: RecentDiariesSource.pinned),
    );
    await tester.tap(find.text(l10n.homeWidgetAddToHome));
    await h.settle();
    final stored = HomeWidgetSettings.decode(
      h.settings.homeWidgetsRawNotifier.value,
    );
    expect(
      (stored.pending.single.instance.content as RecentDiariesContent).source,
      RecentDiariesSource.pinned,
    );
    await h.unmount();
  });

  testWidgets('presets restyle the widget and the look can be saved', (
    tester,
  ) async {
    final h = await DiaryDraftsHarness.create(tester);
    _wide(tester);
    final gateway = FakeHomeWidgetGateway(
      installed: const <InstalledHomeWidget>[
        InstalledHomeWidget(widgetId: 4, kind: HomeWidgetKind.today),
      ],
    );
    await h.pump(
      HomeWidgetStudioPage(
        settingsService: h.settings,
        kind: HomeWidgetKind.today,
        widgetId: 4,
      ),
      overrides: [homeWidgetGatewayProvider.overrideWithValue(gateway)],
    );
    final l10n = h.l10n;
    await _openTab(tester, l10n.homeWidgetTabPresets);
    await _tapInPanel(tester, find.text(l10n.homeWidgetPresetNight));
    await tester.pump(const Duration(milliseconds: 400));
    await h.settle();
    HomeWidgetSettings stored() =>
        HomeWidgetSettings.decode(h.settings.homeWidgetsRawNotifier.value);
    expect(stored().instances[4]!.style, HomeWidgetStylePreset.night.style);
    // 存为“我的样式”：命名对话框里直接确认默认名字。
    await _tapInPanel(tester, find.text(l10n.styleEditorSaveCurrent));
    await tester.tap(find.text(l10n.commonConfirm).last);
    await h.settle();
    final saved = homeWidgetSavedStyles(stored());
    expect(saved.single.style, HomeWidgetStylePreset.night.style);
    expect(find.text(saved.single.name), findsWidgets);
    // 外观改动与“我的样式”各自写回，不互相覆盖。
    expect(stored().instances[4]!.style, HomeWidgetStylePreset.night.style);
    await h.unmount();
  });

  testWidgets('a launcher that cannot pin explains how to add it by hand', (
    tester,
  ) async {
    final h = await DiaryDraftsHarness.create(tester);
    final gateway = FakeHomeWidgetGateway()..pinSupported = false;
    await h.pump(
      HomeWidgetStudioPage(
        settingsService: h.settings,
        kind: HomeWidgetKind.today,
      ),
      overrides: [homeWidgetGatewayProvider.overrideWithValue(gateway)],
    );
    await tester.tap(find.text(h.l10n.homeWidgetAddToHome));
    await h.settle();
    expect(find.text(h.l10n.homeWidgetPinUnsupportedTitle), findsOneWidget);
    expect(gateway.pinRequests, isEmpty);
    await h.unmount();
  });

  testWidgets('editing a widget on the home screen saves it right away', (
    tester,
  ) async {
    final h = await DiaryDraftsHarness.create(tester);
    _wide(tester);
    final gateway = FakeHomeWidgetGateway(
      installed: const <InstalledHomeWidget>[
        InstalledHomeWidget(widgetId: 3, kind: HomeWidgetKind.today),
      ],
    );
    await h.pump(
      HomeWidgetStudioPage(
        settingsService: h.settings,
        kind: HomeWidgetKind.today,
        widgetId: 3,
      ),
      overrides: [homeWidgetGatewayProvider.overrideWithValue(gateway)],
    );
    final l10n = h.l10n;
    expect(find.text(l10n.homeWidgetAddToHome), findsNothing);
    expect(find.text(l10n.homeWidgetsInstalledHint), findsOneWidget);
    await _openTab(tester, l10n.homeWidgetTabStyle);
    await _tapInPanel(tester, find.text(l10n.homeWidgetBackgroundTonal));
    await tester.pump(const Duration(milliseconds: 400));
    await h.settle();
    final stored = HomeWidgetSettings.decode(
      h.settings.homeWidgetsRawNotifier.value,
    );
    expect(stored.instances[3]!.style.background, HomeWidgetBackground.tonal);
    await h.unmount();
  });

  testWidgets(
    'quick capture studio lets user pick a chapter for a notebook and resets it on notebook switch',
    (tester) async {
      final h = await DiaryDraftsHarness.create(tester);
      _wide(tester);
      late String travelId;
      late String plainId;
      final kyoto = NotebookChapter(id: 'ch-kyoto', title: '京都');
      final osaka = NotebookChapter(id: 'ch-osaka', title: '大阪');
      await tester.runAsync(() async {
        travelId = await h.database.createNotebook(
          name: '旅行手账',
          payload: NotebookPayload(chapters: <NotebookChapter>[kyoto, osaka]),
        );
        plainId = await h.database.createNotebook(name: '随手记');
      });
      final gateway = FakeHomeWidgetGateway(
        installed: const <InstalledHomeWidget>[
          InstalledHomeWidget(widgetId: 7, kind: HomeWidgetKind.quickCapture),
        ],
      );
      await h.pump(
        HomeWidgetStudioPage(
          settingsService: h.settings,
          kind: HomeWidgetKind.quickCapture,
          widgetId: 7,
        ),
        overrides: [homeWidgetGatewayProvider.overrideWithValue(gateway)],
      );
      final l10n = h.l10n;
      await _openTab(tester, l10n.homeWidgetTabContent);

      // 未选日记本时不显示章节行。
      expect(find.text(l10n.homeWidgetQuickNotebook), findsOneWidget);
      expect(find.text(l10n.homeWidgetQuickChapter), findsNothing);

      // 选中有章节的日记本后出现章节行，默认“未分章”。
      await _tapInPanel(tester, find.text(l10n.homeWidgetQuickNotebook));
      await tester.tap(find.text('旅行手账'));
      await tester.pumpAndSettle();
      await h.settle();
      expect(find.text(l10n.homeWidgetQuickChapter), findsOneWidget);
      expect(find.text(l10n.notebookChapterUnassigned), findsOneWidget);

      // 选择一个章节后立即持久化。
      await _tapInPanel(tester, find.text(l10n.homeWidgetQuickChapter));
      await tester.tap(find.text('京都'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 400));
      await h.settle();
      expect(find.text('京都'), findsOneWidget);
      QuickCaptureContent storedContent() =>
          HomeWidgetSettings.decode(
                h.settings.homeWidgetsRawNotifier.value,
              ).instances[7]!.content
              as QuickCaptureContent;
      expect(storedContent().notebookId, travelId);
      expect(storedContent().chapterId, kyoto.id);

      // 切回“未分章”会清空 chapterId，保留日记本。
      await _tapInPanel(tester, find.text(l10n.homeWidgetQuickChapter));
      await tester.tap(find.text(l10n.notebookChapterUnassigned));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 400));
      await h.settle();
      expect(storedContent().notebookId, travelId);
      expect(storedContent().chapterId, isNull);

      // 再选上章节后切换到无章节的日记本：章节行隐藏且 chapterId 清空。
      await _tapInPanel(tester, find.text(l10n.homeWidgetQuickChapter));
      await tester.tap(find.text('大阪'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 400));
      await h.settle();
      expect(storedContent().chapterId, osaka.id);

      await _tapInPanel(tester, find.text(l10n.homeWidgetQuickNotebook));
      await tester.tap(find.text('随手记'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 400));
      await h.settle();
      expect(find.text(l10n.homeWidgetQuickChapter), findsNothing);
      expect(storedContent().notebookId, plainId);
      expect(storedContent().chapterId, isNull);

      await h.unmount();
    },
  );

  testWidgets(
    'quick capture notebook and chapter rows do not overflow on 320dp dark screen',
    (tester) async {
      final h = await DiaryDraftsHarness.create(tester);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 800);
      addTearDown(tester.view.reset);
      final longChapter = NotebookChapter(
        id: 'ch-long',
        title: '这是一段很长很长用来检验窄屏下是否溢出的章节标题名字',
      );
      late String travelId;
      await tester.runAsync(() async {
        travelId = await h.database.createNotebook(
          name: '一本很长很长用来检验窄屏下是否溢出的旅行日记本名称',
          payload: NotebookPayload(chapters: <NotebookChapter>[longChapter]),
        );
      });
      var current = QuickCaptureContent(
        actions: const <QuickCaptureAction>[QuickCaptureAction.camera],
        notebookId: travelId,
        chapterId: longChapter.id,
      );
      await h.pump(
        Theme(
          data: ThemeData.dark(useMaterial3: true),
          child: StatefulBuilder(
            builder: (BuildContext context, StateSetter setState) => Scaffold(
              body: HomeWidgetQuickCaptureOptions(
                content: current,
                onChanged: (QuickCaptureContent next) =>
                    setState(() => current = next),
              ),
            ),
          ),
        ),
      );
      await h.settle();
      // 仅含“拍照记”时仍显示日记本与章节选择行。
      expect(find.text(h.l10n.homeWidgetQuickNotebook), findsOneWidget);
      expect(find.text(h.l10n.homeWidgetQuickChapter), findsOneWidget);
      await tester.tap(find.text(h.l10n.homeWidgetQuickChapter));
      await tester.pumpAndSettle();
      expect(find.text(longChapter.title), findsWidgets);
      await tester.tap(find.text(h.l10n.notebookChapterUnassigned));
      await tester.pumpAndSettle();
      expect(current.notebookId, travelId);
      expect(current.chapterId, isNull);
      expect(tester.takeException(), isNull);
      await h.unmount();
    },
  );

  testWidgets(
    'home widgets page keeps 16dp horizontal gutters on phone and hides unconfigured AI shortcut',
    (tester) async {
      final h = await DiaryDraftsHarness.create(tester);
      tester.view.physicalSize = const Size(390, 844);
      final gateway = FakeHomeWidgetGateway();
      await h.pump(
        HomeWidgetsPage(settingsService: h.settings),
        overrides: [homeWidgetGatewayProvider.overrideWithValue(gateway)],
      );
      final l10n = h.l10n;
      final cardRect = tester.getRect(find.byType(HomeWidgetGalleryCard).first);
      expect(cardRect.left, greaterThanOrEqualTo(16));
      expect(390 - cardRect.right, greaterThanOrEqualTo(16));
      // 默认未配置 AI 服务商，单键快捷横条不出现「问 AI」。
      expect(find.text(l10n.homeWidgetQuickActionAi), findsNothing);
      await h.unmount();
    },
  );

  testWidgets(
    'quick shortcut pin shows blocked guidance with settings shortcut when launcher ignores request',
    (tester) async {
      final h = await DiaryDraftsHarness.create(tester);
      final gateway = FakeHomeWidgetGateway()
        ..observeWindow = const Duration(milliseconds: 30);
      await h.pump(
        HomeWidgetsPage(settingsService: h.settings),
        overrides: [homeWidgetGatewayProvider.overrideWithValue(gateway)],
      );
      final l10n = h.l10n;
      await tester.tap(find.text(l10n.homeWidgetQuickActionWrite).first);
      await tester.pump(const Duration(milliseconds: 80));
      await h.settle();
      expect(find.text(l10n.homeWidgetPinBlockedTitle), findsOneWidget);
      await tester.tap(find.text(l10n.homeWidgetPinOpenSettings));
      await h.settle();
      expect(gateway.openPinSettingsCalls, 1);
      await h.unmount();
    },
  );

  testWidgets(
    'quick shortcut pin shows added confirmation when launcher silently pins a new widget',
    (tester) async {
      final h = await DiaryDraftsHarness.create(tester);
      final gateway = _SilentPinGateway(
        observeWindow: const Duration(milliseconds: 30),
      );
      await h.pump(
        HomeWidgetsPage(settingsService: h.settings),
        overrides: [homeWidgetGatewayProvider.overrideWithValue(gateway)],
      );
      final l10n = h.l10n;
      await tester.tap(find.text(l10n.homeWidgetQuickActionVoice).first);
      await tester.pump(const Duration(milliseconds: 80));
      await h.settle();
      expect(find.text(l10n.homeWidgetPinAdded), findsOneWidget);
      await h.unmount();
    },
  );

  test(
    'HomeWidgetCellSize.fromActualDp maps desktop bounds to widget buckets',
    () {
      expect(
        HomeWidgetCellSize.fromActualDp(HomeWidgetKind.quickShortcut, 76, 76),
        HomeWidgetCellSize.s1x1,
      );
      expect(
        HomeWidgetCellSize.fromActualDp(HomeWidgetKind.quickShortcut, 168, 76),
        HomeWidgetCellSize.s2x1,
      );
      expect(
        HomeWidgetCellSize.fromActualDp(HomeWidgetKind.quickShortcut, 280, 76),
        HomeWidgetCellSize.s2x1,
      );
      expect(
        HomeWidgetCellSize.fromActualDp(HomeWidgetKind.habits, 328, 328),
        HomeWidgetCellSize.s4x4,
      );
      expect(
        HomeWidgetCellSize.fromActualDp(HomeWidgetKind.moodCalendar, 210, 210),
        HomeWidgetCellSize.s3x3,
      );
      expect(
        HomeWidgetCellSize.fromActualDp(HomeWidgetKind.quickShortcut, null, 76),
        isNull,
      );
      expect(
        HomeWidgetCellSize.fromActualDp(HomeWidgetKind.quickShortcut, 0, 76),
        isNull,
      );
    },
  );

  testWidgets(
    'editing an installed widget reads its actual desktop size and hides size picker',
    (tester) async {
      final h = await DiaryDraftsHarness.create(tester);
      _wide(tester);
      final gateway = FakeHomeWidgetGateway(
        installed: const <InstalledHomeWidget>[
          InstalledHomeWidget(
            widgetId: 12,
            kind: HomeWidgetKind.quickShortcut,
            widthDp: 168,
            heightDp: 76,
          ),
        ],
      );
      await h.pump(
        InstalledHomeWidgetsPage(settingsService: h.settings),
        overrides: [homeWidgetGatewayProvider.overrideWithValue(gateway)],
      );
      final l10n = h.l10n;
      expect(find.textContaining('2×1'), findsOneWidget);

      await tester.tap(find.textContaining(l10n.homeWidgetKindQuickShortcut));
      await h.settle();

      // 编辑已有实例时：读取真实桌面尺寸 2×1、隐藏可切换尺寸按钮组，并给出桌面拖动说明。
      expect(find.text(l10n.homeWidgetCurrentSize('2×1')), findsOneWidget);
      expect(find.text(l10n.homeWidgetsInstalledHint), findsOneWidget);
      expect(
        find.byType(ExpressiveButtonGroup<HomeWidgetCellSize>),
        findsNothing,
      );

      // 模拟用户在桌面上把它缩回 1×1 后切回应用：自动同步为 1×1。
      gateway.installedWidgets = const <InstalledHomeWidget>[
        InstalledHomeWidget(
          widgetId: 12,
          kind: HomeWidgetKind.quickShortcut,
          widthDp: 76,
          heightDp: 76,
        ),
      ];
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await h.settle();
      expect(find.text(l10n.homeWidgetCurrentSize('1×1')), findsOneWidget);
      await h.unmount();
    },
  );

  testWidgets(
    'new widget studio keeps preview size switcher with preview-only hint',
    (tester) async {
      final h = await DiaryDraftsHarness.create(tester);
      _wide(tester);
      final gateway = FakeHomeWidgetGateway();
      await h.pump(
        HomeWidgetStudioPage(
          settingsService: h.settings,
          kind: HomeWidgetKind.quickShortcut,
        ),
        overrides: [homeWidgetGatewayProvider.overrideWithValue(gateway)],
      );
      final l10n = h.l10n;
      expect(
        find.byType(ExpressiveButtonGroup<HomeWidgetCellSize>),
        findsOneWidget,
      );
      expect(find.text(l10n.homeWidgetPreviewSizeHint), findsOneWidget);
      await h.unmount();
    },
  );
}

class _SilentPinGateway extends FakeHomeWidgetGateway {
  _SilentPinGateway({required Duration observeWindow}) {
    this.observeWindow = observeWindow;
  }

  @override
  Future<HomeWidgetPinCallOutcome> requestPin(HomeWidgetKind kind) async {
    final outcome = await super.requestPin(kind);
    installedWidgets = <InstalledHomeWidget>[
      ...installedWidgets,
      InstalledHomeWidget(widgetId: 99, kind: kind),
    ];
    return outcome;
  }
}

/// 切到工作室的某个标签页（有切换动画，推进到结束）。
Future<void> _openTab(WidgetTester tester, String label) async {
  final tab = find.widgetWithText(Tab, label);
  await tester.ensureVisible(tab);
  await tester.pumpAndSettle();
  await tester.tap(tab);
  await tester.pumpAndSettle();
}

/// 选项列表按需构建：目标还没进树时先在当前标签页里向下滚，再点。
Future<void> _tapInPanel(WidgetTester tester, Finder target) async {
  final inPanel = find.descendant(
    of: find.byType(TabBarView),
    matching: target,
  );
  if (inPanel.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      inPanel,
      120,
      scrollable: find
          .descendant(
            of: find.byType(TabBarView),
            matching: find.byWidgetPredicate(
              (Widget widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            ),
          )
          .first,
    );
  }
  await tester.ensureVisible(inPanel);
  await tester.pumpAndSettle();
  await tester.tap(inPanel);
  await tester.pumpAndSettle();
}

/// 宽窗口：工作室的预览与选项左右并排，选项栏占满高度，按钮都点得到。
void _wide(WidgetTester tester) {
  tester.view.physicalSize = const Size(1100, 1000);
}
