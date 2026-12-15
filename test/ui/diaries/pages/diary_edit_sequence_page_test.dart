import 'package:appflowy_editor/appflowy_editor.dart' as quill;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_codec.dart';
import 'package:node_diary/core/database/mind_map/mind_map_blocks.dart';
import 'package:node_diary/core/database/mind_map/mind_map_document.dart';
import 'package:node_diary/core/database/mind_map/mind_map_text.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_open_flow.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_result.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_sequence.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_behavior.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_settings.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_style.dart';
import 'package:node_diary/ui/diaries/pages/diary_edit_sequence_page.dart';
import 'package:node_diary/ui/diaries/pages/edit_diary_page.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_neighbors.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/expressive_test_theme.dart';

/// “打开日记时直接编辑”从列表按顺序打开时，编辑页正文末尾的上一篇 /
/// 下一篇（#539）：先收尾（补存 / 询问未保存的修改）再在同一个路由里换篇。
void main() {
  late AppDatabase database;
  late SettingsService settings;
  late List<String> ids;

  /// 依次建 [titles] 这几篇（顺序即列表顺序）。[sealed] 中的下标建成未解封
  /// 的时间胶囊，[mindMaps] 中的下标建成导图日记，[deleted] 中的下标移入回收站；
  /// [neighborCards] 为预览页样式的“正文末尾显示上一篇 / 下一篇”。
  Future<void> prepare({
    List<String> titles = const <String>['Alpha', 'Beta', 'Gamma'],
    Set<int> sealed = const <int>{},
    Set<int> mindMaps = const <int>{},
    Set<int> deleted = const <int>{},
    bool neighborCards = true,
    bool manualSave = false,
  }) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'app.settings.diary_preview_style': DiaryPreviewSettings(
        current: DiaryPreviewStyle(
          navigation: DiaryPreviewNavigationStyle(neighborCards: neighborCards),
        ),
        behavior: const DiaryPreviewBehavior(openInEditor: true),
      ).encode()!,
    });
    database = AppDatabase.forTesting(NativeDatabase.memory());
    settings = await SettingsService.create();
    if (manualSave) await settings.setDiaryEditPrefsRaw('{"save":"manual"}');
    final sampleMap = MindMapDocument.blank().copyWith(
      root: mindMapNodeFromOutline('Map\n  Branch')!,
    );
    final mindMapJson = encodeDiaryBlocks(mindMapDiaryDocument(sampleMap));
    final mindMapText = mindMapPlainText(sampleMap);
    ids = <String>[];
    for (var i = 0; i < titles.length; i++) {
      final isMap = mindMaps.contains(i);
      final id = await database.createDiary(
        title: titles[i],
        contentDocJson: isMap
            ? mindMapJson
            : '[{"insert":"Body of ${titles[i]}\\n"}]',
        contentText: isMap ? mindMapText : 'Body of ${titles[i]}',
        metadataJson: '{}',
        capsuleLockedAt: sealed.contains(i) ? DateTime(2026, 1, 1) : null,
        capsuleUnlockAt: sealed.contains(i) ? DateTime(2099, 1, 1) : null,
      );
      if (deleted.contains(i)) {
        await database.softDeleteDiary(id, touchUpdatedAt: false);
      }
      ids.add(id);
    }
  }

  tearDown(() => database.close());

  /// 像列表一样经 `openDiaryPage` 打开第 [index] 篇；返回路由结束时的结果。
  Future<Future<DiaryPreviewResult?>> open(
    WidgetTester tester,
    int index, {
    Brightness brightness = Brightness.light,
    bool withSequence = true,
  }) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late Future<DiaryPreviewResult?> result;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsServiceProvider.overrideWith((ref) async => settings),
        ],
        child: MaterialApp(
          theme: expressiveTestTheme(brightness),
          locale: const Locale('en'),
          localizationsDelegates: const [
            ...AppLocalizations.localizationsDelegates,
            quill.AppFlowyEditorLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Consumer(
            builder: (context, ref, _) {
              // 应用外壳一直订阅设置服务，入口能点开日记时阅读行为早已就绪。
              ref.watch(settingsServiceProvider);
              return Scaffold(
                body: TextButton(
                  onPressed: () {
                    result = openDiaryPage(
                      context,
                      ref,
                      diaryId: ids[index],
                      sequence: withSequence
                          ? DiaryPreviewSequence(ids: ids)
                          : null,
                    );
                  },
                  child: const Text('Open'),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return result;
  }

  AppLocalizations l10nOf(WidgetTester tester) =>
      tester.element(find.byType(EditDiaryPage)).l10n;

  /// 此刻编辑着的标题（换篇的滑动结束后只剩一页）。
  String currentTitle(WidgetTester tester) => tester
      .widget<TextField>(
        find
            .descendant(
              of: find.byType(EditDiaryPage),
              matching: find.byType(TextField),
            )
            .first,
      )
      .controller!
      .text;

  Finder cards() => find.byType(DiaryPreviewNeighborCards);

  Finder cardText(String text) =>
      find.descendant(of: cards(), matching: find.text(text));

  Future<void> tapCard(WidgetTester tester, String label) async {
    await tester.ensureVisible(cardText(label));
    await tester.pumpAndSettle();
    await tester.tap(cardText(label));
    await tester.pumpAndSettle();
  }

  Future<String> storedTitle(WidgetTester tester, String id) async =>
      (await tester.runAsync(
        () => database.getDiaryWithTagsByDiaryId(id),
      ))!.diary.title;

  Future<DiaryWithTags> storedDiary(WidgetTester tester, String id) async =>
      (await tester.runAsync(() => database.getDiaryWithTagsByDiaryId(id)))!;

  DiaryEditor currentEditor(WidgetTester tester) =>
      tester.widget<DiaryEditor>(find.byType(DiaryEditor).last);

  /// 往当前日记正文首段末尾追加 [text]（走编辑器事务，模拟用户真实改正文）。
  void appendBodyText(WidgetTester tester, String text) {
    final controller = currentEditor(tester).controller;
    final first = controller.document.root.children.first;
    final length = first.delta?.length ?? 0;
    final tx = controller.state.transaction..insertText(first, length, text);
    controller.state.apply(tx);
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  for (final brightness in Brightness.values) {
    testWidgets(
      'iOS edge back waits for the new diary and pops the sequence once '
      '(${brightness.name})',
      (tester) async {
        await prepare();
        final result = await open(tester, 0, brightness: brightness);
        final host = find.byType(DiaryEditSequencePage);
        final route = ModalRoute.of(tester.element(host))!;
        expect(route.popGestureEnabled, isTrue);
        final next = cardText(l10nOf(tester).diaryPreviewNext);
        await tester.ensureVisible(next);
        await tester.pumpAndSettle();
        await tester.tap(next);
        // 确认在两篇交叠的动画帧上检查，而不是等到只剩新页。
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(find.byType(EditDiaryPage), findsNWidgets(2));
        expect(route.popGestureEnabled, isFalse);
        await tester.pumpAndSettle();
        expect(currentTitle(tester), 'Beta');
        expect(route.popGestureEnabled, isTrue);
        await tester.timedDragFrom(
          const Offset(6, 400),
          const Offset(320, 0),
          const Duration(milliseconds: 250),
        );
        await tester.pumpAndSettle();
        expect(host, findsNothing);
        expect(find.text('Open'), findsOneWidget);
        expect(await result, isNull);
        await unmount(tester);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );

    testWidgets('the end of the body offers the neighbours in list order and '
        'switching keeps one route (${brightness.name})', (tester) async {
      await prepare();
      final result = await open(tester, 1, brightness: brightness);
      final l10n = l10nOf(tester);

      expect(find.byType(DiaryEditSequencePage), findsOneWidget);
      expect(currentTitle(tester), 'Beta');
      expect(cardText('Alpha'), findsOneWidget);
      expect(cardText('Gamma'), findsOneWidget);

      await tapCard(tester, l10n.diaryPreviewNext);
      expect(find.byType(EditDiaryPage), findsOneWidget);
      expect(currentTitle(tester), 'Gamma');
      // 最后一篇：只有上一篇。
      expect(cardText('Beta'), findsOneWidget);
      expect(cardText(l10n.diaryPreviewNext), findsNothing);

      await tapCard(tester, l10n.diaryPreviewPrevious);
      expect(currentTitle(tester), 'Beta');

      // 返回一次就回到列表（换篇不叠路由）。
      await tester.tap(find.byTooltip(l10n.commonBack));
      await tester.pumpAndSettle();
      expect(find.byType(EditDiaryPage), findsNothing);
      expect(find.text('Open'), findsOneWidget);
      expect(await result, isNull);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });
  }

  testWidgets('switching saves the edit first (auto save)', (tester) async {
    await prepare();
    await open(tester, 0);
    final l10n = l10nOf(tester);

    await tester.enterText(
      find
          .descendant(
            of: find.byType(EditDiaryPage),
            matching: find.byType(TextField),
          )
          .first,
      'Alpha edited',
    );
    await tapCard(tester, l10n.diaryPreviewNext);

    expect(currentTitle(tester), 'Beta');
    expect(await storedTitle(tester, ids[0]), 'Alpha edited');
    await unmount(tester);
  });

  testWidgets('with manual save, unsaved changes ask first: Cancel stays, '
      'Exit switches without writing', (tester) async {
    await prepare(manualSave: true);
    await open(tester, 0);
    final l10n = l10nOf(tester);

    await tester.enterText(
      find
          .descendant(
            of: find.byType(EditDiaryPage),
            matching: find.byType(TextField),
          )
          .first,
      'Alpha draft',
    );
    await tester.pump();

    await tapCard(tester, l10n.diaryPreviewNext);
    expect(find.text(l10n.autoT0131), findsOneWidget);
    await tester.tap(find.text(l10n.commonCancel));
    await tester.pumpAndSettle();
    expect(currentTitle(tester), 'Alpha draft');

    await tapCard(tester, l10n.diaryPreviewNext);
    await tester.tap(find.text(l10n.autoT0132));
    await tester.pumpAndSettle();
    expect(currentTitle(tester), 'Beta');
    expect(await storedTitle(tester, ids[0]), 'Alpha');
    await unmount(tester);
  });

  testWidgets('a sealed time capsule is skipped (it only opens in the '
      'preview page)', (tester) async {
    await prepare(
      titles: const <String>['Alpha', 'Sealed', 'Gamma'],
      sealed: const <int>{1},
    );
    await open(tester, 0);
    final l10n = l10nOf(tester);

    expect(cardText('Sealed'), findsNothing);
    expect(cardText('Gamma'), findsOneWidget);
    await tapCard(tester, l10n.diaryPreviewNext);
    expect(currentTitle(tester), 'Gamma');
    expect(cardText('Alpha'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('deleting after switching ends with the diary on screen', (
    tester,
  ) async {
    await prepare();
    final result = await open(tester, 0);
    final l10n = l10nOf(tester);

    await tapCard(tester, l10n.diaryPreviewNext);
    await tester.tap(find.byTooltip(l10n.autoT0125));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.commonDelete));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.commonDelete).last);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    expect(await result, DiaryPreviewResult.deleted(ids[1]));
    final stored = (await tester.runAsync(
      () => database.getDiaryWithTagsByDiaryId(ids[1]),
    ))!;
    expect(stored.diary.isDeleted, isTrue);
    await unmount(tester);
  });

  testWidgets('with the neighbour cards style off there are no cards', (
    tester,
  ) async {
    await prepare(neighborCards: false);
    await open(tester, 1);

    expect(find.byType(EditDiaryPage), findsOneWidget);
    expect(cards(), findsNothing);
    await unmount(tester);
  });

  testWidgets('an entry without a list order opens the plain editor', (
    tester,
  ) async {
    await prepare();
    await open(tester, 1, withSequence: false);

    expect(find.byType(EditDiaryPage), findsOneWidget);
    expect(find.byType(DiaryEditSequencePage), findsNothing);
    expect(cards(), findsNothing);
    await unmount(tester);
  });

  testWidgets('switching back loads the saved body and title from the '
      'database instead of stale neighbor cache', (tester) async {
    await prepare();
    await open(tester, 0);
    final l10n = l10nOf(tester);

    // 修改 A 的标题与正文，然后切到 B。
    await tester.enterText(
      find
          .descendant(
            of: find.byType(EditDiaryPage),
            matching: find.byType(TextField),
          )
          .first,
      'Alpha v2',
    );
    appendBodyText(tester, ' — freshly saved');
    await tester.pump();
    await tapCard(tester, l10n.diaryPreviewNext);

    expect(currentTitle(tester), 'Beta');
    // B 页上的“上一篇”卡片也应反映 A 刚保存的新标题。
    expect(cardText('Alpha v2'), findsOneWidget);

    // 从 B 换回 A：A 必须用库里的最新版初始化，而非保存前的旧缓存。
    await tapCard(tester, l10n.diaryPreviewPrevious);
    expect(currentTitle(tester), 'Alpha v2');
    expect(
      currentEditor(tester).controller.plainText,
      contains('freshly saved'),
    );

    // 接着只修改标题：updateDiary 写回时不得把旧正文覆盖掉刚保存的正文。
    await tester.enterText(
      find
          .descendant(
            of: find.byType(EditDiaryPage),
            matching: find.byType(TextField),
          )
          .first,
      'Alpha v3',
    );
    await tester.tap(find.byTooltip(l10n.commonBack));
    await tester.pumpAndSettle();

    final saved = await storedDiary(tester, ids[0]);
    expect(saved.diary.title, 'Alpha v3');
    expect(saved.diary.contentText, contains('freshly saved'));
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });

  testWidgets('switching skips diaries already in the recycle bin and '
      'refuses entering one soft-deleted afterwards', (tester) async {
    // 1) 打开前就已在回收站中的相邻篇，直接跳过。
    await prepare(
      titles: const <String>['Alpha', 'Deleted', 'Gamma'],
      deleted: const <int>{1},
    );
    await open(tester, 0);
    final l10n = l10nOf(tester);
    expect(cardText('Deleted'), findsNothing);
    expect(cardText('Gamma'), findsOneWidget);
    await tapCard(tester, l10n.diaryPreviewNext);
    expect(currentTitle(tester), 'Gamma');
    expect((await storedDiary(tester, ids[1])).diary.isDeleted, isTrue);
    await unmount(tester);
    await database.close();

    // 2) 相邻篇在进入编辑页之后才被软删除：点卡片不能换入（也不能在保存时
    // 把它移出回收站），并自动重扫改指向后续可编辑日记。
    await prepare(titles: const <String>['Alpha', 'Beta', 'Gamma']);
    await open(tester, 0);
    final l10n2 = l10nOf(tester);
    expect(cardText('Beta'), findsOneWidget);

    await tester.runAsync(
      () => database.softDeleteDiary(ids[1], touchUpdatedAt: false),
    );

    await tapCard(tester, l10n2.diaryPreviewNext);
    // 留在 Alpha，未误入已删除的 Beta，Beta 仍留在回收站；卡片自动改指向 Gamma。
    expect(currentTitle(tester), 'Alpha');
    expect((await storedDiary(tester, ids[1])).diary.isDeleted, isTrue);
    expect(cardText('Beta'), findsNothing);
    expect(cardText('Gamma'), findsOneWidget);

    await tapCard(tester, l10n2.diaryPreviewNext);
    expect(currentTitle(tester), 'Gamma');
    expect((await storedDiary(tester, ids[1])).diary.isDeleted, isTrue);
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });

  testWidgets('with manual save, system back mid-transition only triggers on '
      'the incoming page and exits to the list in one press', (tester) async {
    await prepare(manualSave: true);
    final result = await open(tester, 0);
    final l10n = l10nOf(tester);

    // 在 A 上产生未保存修改，点“下一篇”并在确认框里放弃修改。
    await tester.enterText(
      find
          .descendant(
            of: find.byType(EditDiaryPage),
            matching: find.byType(TextField),
          )
          .first,
      'Alpha unsaved',
    );
    await tester.pump();

    await tapCard(tester, l10n.diaryPreviewNext);
    expect(find.text(l10n.autoT0131), findsOneWidget);
    await tester.tap(find.text(l10n.autoT0132));
    // 让数据库读取完成并启动滑出/滑入动画，但停在动画中途（两页同时挂载）。
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byType(EditDiaryPage), findsNWidgets(2));

    // 在 A 滑出动画结束前按系统返回：不能再次弹出 A 的未保存确认框，
    // 一次返回即直接回到列表。
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text(l10n.autoT0131), findsNothing);
    expect(find.byType(EditDiaryPage), findsNothing);
    expect(find.text('Open'), findsOneWidget);
    expect(await result, isNull);
    expect(await storedTitle(tester, ids[0]), 'Alpha');
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });

  testWidgets('scans past more than 20 consecutive uneditable diaries to find '
      'the next and previous editable neighbors', (tester) async {
    const skippedCount = 25;
    final titles = <String>[
      'Alpha',
      for (var i = 0; i < skippedCount; i++) 'Skipped $i',
      'Omega',
    ];
    final mindMaps = <int>{
      for (var i = 1; i <= skippedCount; i++)
        if (i % 3 == 1) i,
    };
    final sealed = <int>{
      for (var i = 1; i <= skippedCount; i++)
        if (i % 3 == 2) i,
    };
    final deleted = <int>{
      for (var i = 1; i <= skippedCount; i++)
        if (i % 3 == 0) i,
    };
    await prepare(
      titles: titles,
      mindMaps: mindMaps,
      sealed: sealed,
      deleted: deleted,
    );
    await open(tester, 0);
    final l10n = l10nOf(tester);

    expect(currentTitle(tester), 'Alpha');
    expect(cardText('Omega'), findsOneWidget);

    await tapCard(tester, l10n.diaryPreviewNext);
    expect(currentTitle(tester), 'Omega');
    expect(cardText('Alpha'), findsOneWidget);
    expect(cardText(l10n.diaryPreviewNext), findsNothing);

    await tapCard(tester, l10n.diaryPreviewPrevious);
    expect(currentTitle(tester), 'Alpha');
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });

  testWidgets('shows no neighbor card when all 25 trailing diaries are '
      'uneditable', (tester) async {
    const skippedCount = 25;
    final titles = <String>[
      'Alpha',
      for (var i = 0; i < skippedCount; i++) 'Map $i',
    ];
    final mindMaps = <int>{for (var i = 1; i <= skippedCount; i++) i};
    await prepare(titles: titles, mindMaps: mindMaps);
    await open(tester, 0);

    expect(currentTitle(tester), 'Alpha');
    expect(cards(), findsNothing);
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });
}
