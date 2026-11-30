import 'dart:async';
import 'dart:convert';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/models/diary_find_query.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_behavior.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_settings.dart';
import 'package:node_diary/ui/diaries/models/diary_scroll_position.dart';
import 'package:node_diary/ui/diaries/pages/diary_preview_page.dart';
import 'package:node_diary/ui/diaries/pages/edit_diary_page.dart';
import 'package:node_diary/ui/diaries/providers/diary_detail_provider.dart';
import 'package:node_diary/ui/diaries/providers/diary_preview_style_provider.dart';
import 'package:node_diary/ui/diaries/providers/diary_scroll_position_provider.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_content.dart';
import 'package:node_diary/ui/settings/controllers/diary_preview_style_editor_controller.dart';
import 'package:node_diary/ui/settings/sections/diary_preview_style/diary_preview_style_body_tab.dart';
import 'package:node_diary/ui/settings/sections/settings_editor_section.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_top_bar_host.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/expressive_test_theme.dart';

String _docJson(List<String> paragraphs) => jsonEncode(<String, Object>{
  'document': <String, Object>{
    'type': 'page',
    'children': <Map<String, Object>>[
      for (final text in paragraphs)
        <String, Object>{
          'type': 'paragraph',
          'data': <String, Object>{
            'delta': <Map<String, Object>>[
              if (text.isNotEmpty) <String, Object>{'insert': text},
            ],
          },
        },
    ],
  },
});

List<String> _longParagraphs(int count, {String prefix = 'PARA'}) =>
    List<String>.generate(
      count,
      (int i) =>
          '$prefix-${i.toString().padLeft(3, '0')} '
          '这是一段用来模拟长篇日记阅读与编辑滚动记忆测试的正文内容，'
          '包含足够长度以便在常规手机视口下形成明显可滚动的多屏文档。',
    );

void main() {
  late AppDatabase database;
  late SettingsService settings;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    database = AppDatabase.forTesting(NativeDatabase.memory());
    settings = await SettingsService.create();
  });

  tearDown(() => database.close());

  Future<String> seedLongDiary({
    int count = 60,
    String title = '长篇游记',
    List<String>? paragraphs,
  }) {
    final list = paragraphs ?? _longParagraphs(count);
    return database.createDiary(
      title: title,
      contentDocJson: _docJson(list),
      contentText: list.join('\n'),
      metadataJson: '{}',
    );
  }

  Future<void> pumpHost(
    WidgetTester tester, {
    required Widget Function() pageBuilder,
    ProviderContainer? container,
    Size size = const Size(400, 800),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final app = MaterialApp(
      theme: expressiveTestTheme(Brightness.light),
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.of(
                context,
              ).push(MaterialPageRoute<void>(builder: (_) => pageBuilder())),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(
      container != null
          ? UncontrolledProviderScope(container: container, child: app)
          : ProviderScope(
              overrides: [
                appDatabaseProvider.overrideWithValue(database),
                settingsServiceProvider.overrideWith((_) async => settings),
              ],
              child: app,
            ),
    );
    await tester.pumpAndSettle();
  }

  ScrollController previewScrollController(WidgetTester tester) => tester
      .widget<DiaryPreviewContent>(find.byType(DiaryPreviewContent))
      .scrollController!;

  DiaryEditorScrollHandle editScrollHandle(WidgetTester tester) =>
      tester.widget<DiaryEditor>(find.byType(DiaryEditor)).scrollHandle!;

  int topVisibleEditorBlock(WidgetTester tester) {
    final handle = editScrollHandle(tester);
    final visible =
        handle.visibleItems.where((it) => it.trailingEdge > 0.01).toList()
          ..sort((a, b) => a.index.compareTo(b.index));
    expect(visible, isNotEmpty);
    return visible.first.index - 1;
  }

  Future<void> scrollPreviewAndRevealTopBar(
    WidgetTester tester,
    double targetPixels,
  ) async {
    final controller = previewScrollController(tester);
    final revealDelta = FloatingTopBarHost.revealScrollThreshold + 8;
    controller.jumpTo(targetPixels + revealDelta);
    await tester.pump();
    // 上滚超过浮岛浮出阈值，让随滚动隐藏的浮岛顶栏重新浮出，便于点按返回 / 编辑按钮。
    controller.jumpTo(targetPixels);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'remembers scroll position across closing and reopening preview',
    (WidgetTester tester) async {
      final diaryId = await seedLongDiary(count: 70);
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsServiceProvider.overrideWith((_) async => settings),
        ],
      );
      addTearDown(container.dispose);

      await pumpHost(
        tester,
        container: container,
        pageBuilder: () => DiaryPreviewPage(diaryId: diaryId),
      );

      // 打开预览页，滚到中段。
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final firstScroll = previewScrollController(tester);
      expect(firstScroll.position.maxScrollExtent, greaterThan(1500));
      await scrollPreviewAndRevealTopBar(tester, 1400);

      // 返回列表（页面销毁并刷盘）。
      final l10n = tester.element(find.byType(DiaryPreviewPage)).l10n;
      await tester.tap(find.byTooltip(l10n.commonBack));
      await tester.pumpAndSettle();

      final saved = container
          .read(diaryScrollMemoryProvider)
          .positionOf(diaryId);
      expect(saved, isNotNull);
      expect(saved!.kind, DiaryScrollAnchorKind.block);
      expect(saved.blockIndex, greaterThan(5));

      // 再次打开同一篇预览页，应自动回到上次位置，且浮岛顶栏保持可见。
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final reopenedScroll = previewScrollController(tester);
      expect(reopenedScroll.offset, closeTo(1400, 4.0));
      expect(
        tester.getTopLeft(find.byTooltip(l10n.commonBack)).dy,
        greaterThanOrEqualTo(0),
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    },
  );

  testWidgets(
    'syncs scroll position back and forth between preview and reading editor',
    (WidgetTester tester) async {
      final diaryId = await seedLongDiary(count: 80);
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsServiceProvider.overrideWith((_) async => settings),
        ],
      );
      addTearDown(container.dispose);

      await pumpHost(
        tester,
        container: container,
        pageBuilder: () => DiaryPreviewPage(diaryId: diaryId),
      );

      // 1. 预览页滚到约 1500px 处。
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await scrollPreviewAndRevealTopBar(tester, 1500);

      // 2. 点击顶栏编辑进入阅读式编辑页：应直接落在预览页所在段落，而非回到顶部。
      final l10n = tester.element(find.byType(DiaryPreviewPage)).l10n;
      await tester.tap(find.byTooltip(l10n.commonEdit));
      await tester.pumpAndSettle();

      final previewAnchor = container
          .read(diaryScrollMemoryProvider)
          .positionOf(diaryId)!;
      expect(previewAnchor.kind, DiaryScrollAnchorKind.block);
      final editTopBlockOnOpen = topVisibleEditorBlock(tester);
      expect(
        (editTopBlockOnOpen - previewAnchor.blockIndex).abs(),
        lessThanOrEqualTo(1),
      );

      // 3. 在编辑页继续向下滚到更深处（例如第 50 段附近）。
      final handle = editScrollHandle(tester);
      handle.jumpToItem(51, alignment: 0.0);
      await tester.pumpAndSettle();
      final editPos = handle.scrollPosition!;
      editPos.jumpTo(
        (editPos.pixels + 30).clamp(
          editPos.minScrollExtent,
          editPos.maxScrollExtent,
        ),
      );
      await tester.pumpAndSettle();
      final editBlockBeforeBack = topVisibleEditorBlock(tester);
      expect(editBlockBeforeBack, greaterThan(45));

      // 4. 返回预览页：底层保留的预览页应立刻同步到编辑页的新位置。
      await tester.tap(find.byTooltip(l10n.commonBack));
      await tester.pumpAndSettle();

      final previewOffsetAfterBack = previewScrollController(tester).offset;
      expect(previewOffsetAfterBack, greaterThan(2500));

      // 5. 再次切到编辑页，再滚回最顶端并返回预览页：预览页应同步归顶。
      await tester.tap(find.byTooltip(l10n.commonEdit));
      await tester.pumpAndSettle();
      expect(topVisibleEditorBlock(tester), greaterThan(45));

      editScrollHandle(tester).jumpToItem(0, alignment: 0.0);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(l10n.commonBack));
      await tester.pumpAndSettle();

      expect(previewScrollController(tester).offset, lessThanOrEqualTo(2.0));
      expect(
        container.read(diaryScrollMemoryProvider).positionOf(diaryId),
        isNull,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    },
  );

  testWidgets(
    'remembers scroll position when opening directly in edit mode and reopening',
    (WidgetTester tester) async {
      final diaryId = await seedLongDiary(count: 70);
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsServiceProvider.overrideWith((_) async => settings),
        ],
      );
      addTearDown(container.dispose);

      await pumpHost(
        tester,
        container: container,
        pageBuilder: () => EditDiaryPage(diaryId: diaryId),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // 编辑页滚动到第 40 段并退出。
      editScrollHandle(tester).jumpToItem(41, alignment: 0.0);
      await tester.pumpAndSettle();
      final l10n = tester.element(find.byType(EditDiaryPage)).l10n;
      await tester.tap(find.byTooltip(l10n.commonBack));
      await tester.pumpAndSettle();

      // 重新打开编辑页，应恢复到第 40 段附近。
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect((topVisibleEditorBlock(tester) - 40).abs(), lessThanOrEqualTo(1));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    },
  );

  testWidgets(
    'skips scroll restore when initialFind is provided from search results',
    (WidgetTester tester) async {
      final paragraphs = _longParagraphs(60);
      paragraphs[1] = 'SEARCH_TARGET_NEAR_TOP 位于开头附近的命中行';
      final diaryId = await seedLongDiary(paragraphs: paragraphs);
      await settings.setDiaryScrollPositionsRaw(
        DiaryScrollPositions.empty
            .put(diaryId, DiaryScrollPosition.block(blockIndex: 45, offset: 20))
            .encode(),
      );

      await pumpHost(
        tester,
        pageBuilder: () => DiaryPreviewPage(
          diaryId: diaryId,
          initialFind: const DiaryFindQuery(text: 'SEARCH_TARGET_NEAR_TOP'),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // 从搜索结果进入时优先落在开头匹配处，不被历史滚动位置拉到底部。
      expect(previewScrollController(tester).offset, lessThan(400));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    },
  );

  testWidgets(
    'disabling rememberScrollPosition clears stored entries and opens from top',
    (WidgetTester tester) async {
      final diaryId = await seedLongDiary(count: 60);
      await settings.setDiaryScrollPositionsRaw(
        DiaryScrollPositions.empty
            .put(diaryId, DiaryScrollPosition.block(blockIndex: 35, offset: 16))
            .encode(),
      );

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsServiceProvider.overrideWith((_) async => settings),
        ],
      );
      addTearDown(container.dispose);

      // 在编辑器设置中关闭“记住滚动位置”，应持久化并清空已存位置。
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: expressiveTestTheme(Brightness.light),
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: ListView(
                children: <Widget>[
                  SettingsEditorSection(settingsAsync: AsyncData(settings)),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = tester.element(find.byType(SettingsEditorSection)).l10n;
      final toggle = find.widgetWithText(
        SwitchListTile,
        l10n.diaryPreviewStyleRememberScrollPosition,
      );
      await tester.drag(find.byType(ListView), const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      expect(
        DiaryPreviewSettings.decode(
          settings.diaryPreviewStyleRaw,
        ).behavior.rememberScrollPosition,
        isFalse,
      );
      expect(settings.diaryScrollPositionsRaw, isNull);

      // 预览页样式 → 正文标签页同步显示为关闭，且重新打开后可恢复开启。
      final styleEditor = DiaryPreviewStyleEditorController(
        settingsService: settings,
      );
      addTearDown(styleEditor.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: expressiveTestTheme(Brightness.light),
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: AnimatedBuilder(
                animation: styleEditor,
                builder: (_, _) =>
                    DiaryPreviewStyleBodyTab(controller: styleEditor),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(styleEditor.behavior.rememberScrollPosition, isFalse);

      // 关闭期间滚动预览页不记忆位置，切进编辑页也留在顶端。
      await pumpHost(
        tester,
        container: container,
        pageBuilder: () => DiaryPreviewPage(diaryId: diaryId),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await scrollPreviewAndRevealTopBar(tester, 1400);

      final previewL10n = tester.element(find.byType(DiaryPreviewPage)).l10n;
      await tester.tap(find.byTooltip(previewL10n.commonEdit));
      await tester.pumpAndSettle();
      expect(topVisibleEditorBlock(tester), lessThanOrEqualTo(0));
      expect(settings.diaryScrollPositionsRaw, isNull);

      // 顺手确认通过行为开关重新打开后生效。
      await saveDiaryPreviewSettings(
        settings,
        const DiaryPreviewSettings(
          behavior: DiaryPreviewBehavior(rememberScrollPosition: true),
        ),
      );
      expect(
        container.read(diaryPreviewBehaviorProvider).rememberScrollPosition,
        isTrue,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    },
  );

  testWidgets(
    'preserves mid-block offset inside a single very tall paragraph across preview and edit',
    (WidgetTester tester) async {
      final giantParagraph = List<String>.generate(
        180,
        (int i) => '第${i + 1}句超长单一连续段落内容，用来验证在单个超高段落中途滚动时预览与编辑页互相切换不会跳回段首。',
      ).join();
      final diaryId = await seedLongDiary(paragraphs: <String>[giantParagraph]);
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsServiceProvider.overrideWith((_) async => settings),
        ],
      );
      addTearDown(container.dispose);

      await pumpHost(
        tester,
        container: container,
        pageBuilder: () => DiaryPreviewPage(diaryId: diaryId),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final previewScroll = previewScrollController(tester);
      expect(previewScroll.position.maxScrollExtent, greaterThan(1500));
      await scrollPreviewAndRevealTopBar(tester, 1200);

      // 切到编辑页：块 0 的块内偏移应保持在 1000px 左右，而不是回到段首。
      final l10n = tester.element(find.byType(DiaryPreviewPage)).l10n;
      await tester.tap(find.byTooltip(l10n.commonEdit));
      await tester.pumpAndSettle();

      final savedInPreview = container
          .read(diaryScrollMemoryProvider)
          .positionOf(diaryId)!;
      expect(savedInPreview.kind, DiaryScrollAnchorKind.block);
      expect(savedInPreview.blockIndex, 0);
      expect(savedInPreview.offset, greaterThan(900));

      final handle = editScrollHandle(tester);
      final blockItem = handle.visibleItems.firstWhere((it) => it.index == 1);
      final vh = handle.scrollPosition!.viewportDimension;
      final editOffsetInBlock = -blockItem.leadingEdge * vh;
      expect((editOffsetInBlock - savedInPreview.offset).abs(), lessThan(12.0));

      // 编辑页再往下滚 400px 后返回预览页，预览页应随之推进约 400px。
      final editPos = handle.scrollPosition!;
      editPos.jumpTo(
        (editPos.pixels + 400).clamp(
          editPos.minScrollExtent,
          editPos.maxScrollExtent,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(l10n.commonBack));
      await tester.pumpAndSettle();

      expect(
        (previewScrollController(tester).offset - 1600).abs(),
        lessThan(20.0),
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    },
  );

  testWidgets(
    'keeps restored position in preview after editing content in edit mode and returning',
    (WidgetTester tester) async {
      final diaryId = await seedLongDiary(count: 60);
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsServiceProvider.overrideWith((_) async => settings),
        ],
      );
      addTearDown(container.dispose);

      await pumpHost(
        tester,
        container: container,
        pageBuilder: () => DiaryPreviewPage(diaryId: diaryId),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final l10n = tester.element(find.byType(DiaryPreviewPage)).l10n;
      await tester.tap(find.byTooltip(l10n.commonEdit));
      await tester.pumpAndSettle();

      // 在编辑页里修改正文块并滚到第 45 段，然后返回触发自动保存与预览页正文重载。
      final editorWidget = tester.widget<DiaryEditor>(find.byType(DiaryEditor));
      final firstNode = editorWidget.controller.document.root.children.first;
      final tx = editorWidget.controller.state.transaction
        ..insertText(firstNode, 0, '【已修改正文】');
      await editorWidget.controller.state.apply(tx);
      await tester.pumpAndSettle();
      editScrollHandle(tester).jumpToItem(46, alignment: 0.0);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip(l10n.commonBack));
      await tester.pumpAndSettle();

      // 预览页已重载为新正文，同时停在第 45 段对应的深处而非弹回顶部。
      final previewEditor = tester.widget<DiaryEditor>(
        find.byType(DiaryEditor),
      );
      expect(previewEditor.controller.plainText, contains('【已修改正文】'));
      expect(previewScrollController(tester).offset, greaterThan(2200));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    },
  );

  testWidgets(
    'waits for delayed detail refresh (>600ms) after editing height above anchor before finalizing preview alignment',
    (WidgetTester tester) async {
      final diaryId = await seedLongDiary(count: 60);
      Completer<void>? refreshGate;
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsServiceProvider.overrideWith((_) async => settings),
          diaryDetailProvider.overrideWith((Ref ref, String id) async {
            final gate = refreshGate;
            if (gate != null && id == diaryId) {
              await gate.future;
            }
            return database.getDiaryWithTagsByDiaryId(id);
          }),
        ],
      );
      addTearDown(container.dispose);

      await pumpHost(
        tester,
        container: container,
        pageBuilder: () => DiaryPreviewPage(diaryId: diaryId),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final l10n = tester.element(find.byType(DiaryPreviewPage)).l10n;
      await tester.tap(find.byTooltip(l10n.commonEdit));
      await tester.pumpAndSettle();

      // 在锚点（第 25 段）之前的首段插入大量文本，显著增加其上方高度（约 600px+）。
      final editorWidget = tester.widget<DiaryEditor>(find.byType(DiaryEditor));
      final firstNode = editorWidget.controller.document.root.children.first;
      final extraLines = List<String>.filled(
        35,
        '新增在锚点上方用来显著撑高正文前段高度的长句内容。',
      ).join('\n');
      final tx = editorWidget.controller.state.transaction
        ..insertText(firstNode, 0, '$extraLines\n');
      await editorWidget.controller.state.apply(tx);
      await tester.pumpAndSettle();

      // 编辑页停在第 25 段顶缘，并在返回前卡住详情刷新超过 600ms。
      editScrollHandle(tester).jumpToItem(26, alignment: 0.0);
      await tester.pumpAndSettle();
      refreshGate = Completer<void>();

      await tester.tap(find.byTooltip(l10n.commonBack));
      // 等路由退场完成并推进 900ms（明显超过旧的 600ms 窗口），此时详情仍在刷新。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump(const Duration(milliseconds: 450));
      expect(refreshGate.isCompleted, isFalse);

      // 放行延迟到达的新版正文，预览页须按新版正文将第 25 段准确对齐到视口顶缘。
      refreshGate.complete();
      await tester.pumpAndSettle();

      final previewEditor = tester.widget<DiaryEditor>(
        find.byType(DiaryEditor),
      );
      expect(previewEditor.controller.plainText, contains('新增在锚点上方'));
      final targetNode = previewEditor.controller.document.root.children[25];
      final targetBox =
          targetNode.key.currentContext!.findRenderObject()! as RenderBox;
      final viewportBox =
          previewScrollController(
                tester,
              ).position.context.storageContext.findRenderObject()!
              as RenderBox;
      final topInViewport = targetBox
          .localToGlobal(Offset.zero, ancestor: viewportBox)
          .dy;
      expect(topInViewport.abs(), lessThan(12.0));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    },
  );

  testWidgets(
    'cancels pending delayed refresh alignment when user manually drags preview while refresh is loading',
    (WidgetTester tester) async {
      final diaryId = await seedLongDiary(count: 60);
      Completer<void>? refreshGate;
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsServiceProvider.overrideWith((_) async => settings),
          diaryDetailProvider.overrideWith((Ref ref, String id) async {
            final gate = refreshGate;
            if (gate != null && id == diaryId) {
              await gate.future;
            }
            return database.getDiaryWithTagsByDiaryId(id);
          }),
        ],
      );
      addTearDown(container.dispose);

      await pumpHost(
        tester,
        container: container,
        pageBuilder: () => DiaryPreviewPage(diaryId: diaryId),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final l10n = tester.element(find.byType(DiaryPreviewPage)).l10n;
      await tester.tap(find.byTooltip(l10n.commonEdit));
      await tester.pumpAndSettle();

      // 编辑页滚到很深的第 45 段后返回，卡住预览页的详情刷新。
      editScrollHandle(tester).jumpToItem(46, alignment: 0.0);
      await tester.pumpAndSettle();
      refreshGate = Completer<void>();

      await tester.tap(find.byTooltip(l10n.commonBack));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      // 刷新完成前用户主动拖动预览页：应立即中止待完成的返回恢复。
      await tester.drag(
        find.byType(DiaryPreviewContent),
        const Offset(0, -180),
      );
      await tester.pump(const Duration(milliseconds: 400));
      final offsetAfterUserDrag = previewScrollController(tester).offset;
      expect(offsetAfterUserDrag, greaterThan(50));
      expect(offsetAfterUserDrag, lessThan(600));

      // 新版详情随后到达，不得再把用户拉去编辑页的第 45 段。
      refreshGate.complete();
      await tester.pumpAndSettle();
      expect(
        (previewScrollController(tester).offset - offsetAfterUserDrag).abs(),
        lessThan(20.0),
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    },
  );
}
