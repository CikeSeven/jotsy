import 'package:appflowy_editor/appflowy_editor.dart' as quill;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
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
  /// 的时间胶囊；[neighborCards] 为预览页样式的“正文末尾显示上一篇 / 下一篇”。
  Future<void> prepare({
    List<String> titles = const <String>['Alpha', 'Beta', 'Gamma'],
    Set<int> sealed = const <int>{},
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
    ids = <String>[];
    for (var i = 0; i < titles.length; i++) {
      ids.add(
        await database.createDiary(
          title: titles[i],
          contentDocJson: '[{"insert":"Body of ${titles[i]}\\n"}]',
          contentText: 'Body of ${titles[i]}',
          metadataJson: '{}',
          capsuleLockedAt: sealed.contains(i) ? DateTime(2026, 1, 1) : null,
          capsuleUnlockAt: sealed.contains(i) ? DateTime(2099, 1, 1) : null,
        ),
      );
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

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  for (final brightness in Brightness.values) {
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
}
