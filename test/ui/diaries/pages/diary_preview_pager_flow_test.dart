import 'package:node_diary/ui/widgets/floating_top_bar/floating_island.dart';
import 'package:node_diary/ui/widgets/floating_top_bar/floating_action_island.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_sliver_page.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_pager_effects.dart';
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:appflowy_editor/appflowy_editor.dart' as quill;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_behavior.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_settings.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_style.dart';
import 'package:node_diary/ui/diaries/pages/diary_preview_page.dart';
import 'package:node_diary/ui/diaries/pages/locked_diary_page.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_block_markers.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_pager_view.dart';
import 'package:node_diary/ui/diaries/widgets/diary_card/diary_card.dart'
    show diaryCardTransitionTag;
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_view.dart';
import 'package:node_diary/ui/widgets/container_transform/container_transform_route.dart';
import 'package:node_diary/ui/widgets/container_transform/container_transform_source.dart';
import 'package:node_diary/ui/widgets/container_transform/container_transform_transition.dart';
import 'package:node_diary/ui/widgets/image_viewer_hero.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/expressive_test_theme.dart';

const String _todoContent =
    '[{"insert":"买菜"},{"insert":"\\n","attributes":{"list":"unchecked"}}]';

String _textContent(String text) => '[{"insert":"$text\\n"}]';

/// 按标题依次建日记（更新时间递减，按“最近更新”排序时就是这个顺序）。
Future<List<DiaryWithTags>> _seed(
  WidgetTester tester,
  AppDatabase database,
  List<String> titles, {
  Map<String, String> contents = const <String, String>{},
  Set<String> locked = const <String>{},
}) async {
  return (await tester.runAsync(() async {
    final base = DateTime(2026, 10, 1, 9);
    final result = <DiaryWithTags>[];
    for (var i = 0; i < titles.length; i++) {
      final title = titles[i];
      final id = await database.createDiary(
        title: title,
        contentDocJson: contents[title] ?? _textContent('$title 的正文'),
        contentText: '$title 的正文',
        metadataJson: '{}',
        createdAtOverride: base.subtract(Duration(days: i)),
        capsuleLockedAt: locked.contains(title) ? base : null,
        capsuleUnlockAt: locked.contains(title)
            ? DateTime.now().add(const Duration(days: 365))
            : null,
      );
      result.add((await database.getDiaryWithTagsByDiaryId(id))!);
    }
    return result;
  }))!;
}

class _Harness {
  _Harness(this.database, this.results);

  final AppDatabase database;
  final List<Object?> results;
}

/// 列表页替身：点“打开”推入预览页，记下返回结果。
Future<_Harness> _open(
  WidgetTester tester,
  AppDatabase database, {
  required String diaryId,
  DiaryPreviewSequence? sequence,
  DiaryWithTags? initialDetail,
  DiaryPreviewStyle style = DiaryPreviewStyle.defaults,
  DiaryPreviewBehavior behavior = DiaryPreviewBehavior.defaults,
  bool settle = true,
}) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(<String, Object>{
    'app.settings.diary_preview_style': ?DiaryPreviewSettings(
      current: style,
      behavior: behavior,
    ).encode(),
  });
  final settings = await SettingsService.create();
  final results = <Object?>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        settingsServiceProvider.overrideWith((ref) async => settings),
      ],
      child: MaterialApp(
        theme: expressiveTestTheme(Brightness.light),
        locale: const Locale('zh'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          ...AppLocalizations.localizationsDelegates,
          quill.AppFlowyEditorLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (BuildContext context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context)
                    .push<DiaryPreviewResult?>(
                      MaterialPageRoute<DiaryPreviewResult?>(
                        builder: (BuildContext context) => DiaryPreviewPage(
                          diaryId: diaryId,
                          initialDetail: initialDetail,
                          sequence: sequence,
                        ),
                      ),
                    )
                    .then(results.add),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('打开'));
  if (settle) {
    await tester.pumpAndSettle();
  }
  return _Harness(database, results);
}

Future<void> _swipe(WidgetTester tester, {bool forward = true}) async {
  final gesture = await tester.startGesture(const Offset(200, 500));
  for (var i = 0; i < 30; i++) {
    await gesture.moveBy(Offset(forward ? -10 : 10, 0));
    await tester.pump(const Duration(milliseconds: 8));
  }
  await gesture.up();
  await tester.pumpAndSettle();
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(Duration.zero);
}

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(Scaffold).last));

const DiaryPreviewStyle _positionTitle = DiaryPreviewStyle(
  page: DiaryPreviewPageStyle(topBarTitle: DiaryPreviewTopBarTitle.position),
);

void main() {
  late AppDatabase database;
  setUp(() => database = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => database.close());

  testWidgets('swipes through the list order with a position title', (
    tester,
  ) async {
    final diaries = await _seed(tester, database, <String>['甲', '乙', '丙']);
    await _open(
      tester,
      database,
      diaryId: diaries[1].diary.diaryId,
      initialDetail: diaries[1],
      sequence: DiaryPreviewSequence.fromItems(diaries),
      style: _positionTitle,
    );
    expect(find.text('乙'), findsOneWidget);
    expect(find.text('2 / 3'), findsOneWidget);

    await _swipe(tester);
    expect(find.text('丙'), findsOneWidget);
    expect(find.text('3 / 3'), findsOneWidget);

    await _swipe(tester, forward: false);
    await _swipe(tester, forward: false);
    expect(find.text('甲'), findsOneWidget);
    expect(find.text('1 / 3'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('the islands stay put while paging and follow the diary on '
      'screen', (tester) async {
    final diaries = await _seed(tester, database, <String>['甲', '乙', '丙']);
    await _open(
      tester,
      database,
      diaryId: diaries[0].diary.diaryId,
      initialDetail: diaries[0],
      sequence: DiaryPreviewSequence.fromItems(diaries),
      style: _positionTitle,
    );
    // 浮岛画在所有页之上：只有一份，不在任何一页里面。
    expect(find.byType(FloatingBackIsland), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(DiaryPreviewView),
        matching: find.byType(FloatingBackIsland),
      ),
      findsNothing,
    );
    final rest = tester.getRect(find.byType(FloatingBackIsland));

    // 拖到一半：页面在动，浮岛不动。
    final gesture = await tester.startGesture(const Offset(300, 500));
    for (var i = 0; i < 12; i++) {
      await gesture.moveBy(const Offset(-10, 0));
      await tester.pump(const Duration(milliseconds: 8));
    }
    expect(tester.getRect(find.byType(FloatingBackIsland)), rest);
    for (var i = 0; i < 18; i++) {
      await gesture.moveBy(const Offset(-10, 0));
      await tester.pump(const Duration(milliseconds: 8));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.text('2 / 3'), findsOneWidget);
    expect(find.text('1 / 3'), findsNothing);
    expect(tester.getRect(find.byType(FloatingBackIsland)), rest);
    await _unmount(tester);
  });

  testWidgets('single entries and one-item lists do not page', (tester) async {
    final diaries = await _seed(tester, database, <String>['甲']);
    await _open(
      tester,
      database,
      diaryId: diaries[0].diary.diaryId,
      sequence: DiaryPreviewSequence.fromItems(diaries),
      style: _positionTitle,
    );
    expect(find.byType(DiaryPagerView), findsNothing);
    // 单篇打开时没有位置：标题胶囊按“标题”处理，页头滚过之前不出现。
    final chip = tester.widget<FloatingTitleChip>(
      find.byType(FloatingTitleChip),
    );
    expect(chip.title, '甲');
    expect(chip.visible, isFalse);
    expect(find.textContaining(' / '), findsNothing);
    await _unmount(tester);
  });

  testWidgets('deleting after a swipe returns the diary on screen', (
    tester,
  ) async {
    final diaries = await _seed(tester, database, <String>['甲', '乙']);
    final harness = await _open(
      tester,
      database,
      diaryId: diaries[0].diary.diaryId,
      sequence: DiaryPreviewSequence.fromItems(diaries),
    );
    await _swipe(tester);
    final l10n = _l10n(tester);
    await tester.tap(find.byTooltip(l10n.autoT0125));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.commonDelete));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, l10n.commonDelete));
    await tester.pumpAndSettle();

    expect(harness.results, <Object?>[
      DiaryPreviewResult.deleted(diaries[1].diary.diaryId),
    ]);
    final deleted = await tester.runAsync(
      () => database.getDiaryWithTagsByDiaryId(diaries[1].diary.diaryId),
    );
    expect(deleted?.diary.isDeleted, isTrue);
    await _unmount(tester);
  });

  testWidgets('the end of the page offers previous and next diaries', (
    tester,
  ) async {
    final diaries = await _seed(tester, database, <String>['甲', '乙', '丙']);
    await _open(
      tester,
      database,
      diaryId: diaries[1].diary.diaryId,
      sequence: DiaryPreviewSequence.fromItems(diaries),
      style: const DiaryPreviewStyle(
        navigation: DiaryPreviewNavigationStyle(neighborCards: true),
      ),
    );
    final l10n = _l10n(tester);
    final next = find.bySemanticsLabel('${l10n.diaryPreviewNext}: 丙');
    expect(
      find.bySemanticsLabel('${l10n.diaryPreviewPrevious}: 甲'),
      findsOneWidget,
    );
    await tester.ensureVisible(next);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('丙'), findsOneWidget);
    // 最后一篇只有“上一篇”。
    expect(
      find.bySemanticsLabel(RegExp('^${l10n.diaryPreviewNext}')),
      findsNothing,
    );
    await _unmount(tester);
  });

  testWidgets('a todo ticked right before paging away is saved and an '
      'archived diary stays archived', (tester) async {
    // 减少动画时“下一篇”直接跳页：整个过程只走几帧，远短于 260ms 的防抖，
    // 勾选只能靠页面被回收时的补写落库。
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final diaries = await _seed(
      tester,
      database,
      <String>['甲', '乙', '丙'],
      contents: <String, String>{'甲': _todoContent},
    );
    final archivedId = diaries[0].diary.diaryId;
    await tester.runAsync(() => database.archiveDiary(archivedId));
    await _open(
      tester,
      database,
      diaryId: archivedId,
      sequence: DiaryPreviewSequence.fromItems(diaries),
      style: const DiaryPreviewStyle(
        navigation: DiaryPreviewNavigationStyle(neighborCards: true),
      ),
    );
    final l10n = _l10n(tester);
    void press(Finder target) => tester
        .widget<InkWell>(
          find.descendant(of: target, matching: find.byType(InkWell)).first,
        )
        .onTap!();
    tester
        .widget<DiaryTodoCheckbox>(find.byType(DiaryTodoCheckbox).first)
        .onToggle!();
    await tester.pump();
    for (final title in <String>['乙', '丙']) {
      final next = find.bySemanticsLabel(RegExp('^${l10n.diaryPreviewNext}'));
      await tester.ensureVisible(next);
      await tester.pump();
      press(next);
      await tester.pump();
      expect(find.text(title), findsOneWidget);
    }
    expect(
      find.byKey(
        PageStorageKey<String>('diary_preview_page_$archivedId'),
        skipOffstage: false,
      ),
      findsNothing,
      reason: 'the first page has been recycled',
    );

    final saved = (await tester.runAsync(
      () => database.getDiaryWithTagsByDiaryId(archivedId),
    ))!;
    expect(saved.diary.content, contains('"checked"'));
    expect(saved.diary.isArchived, isTrue);
    expect(saved.diary.isDeleted, isFalse);

    // 翻回来看到的是保存后的勾选状态。
    await tester.pumpAndSettle();
    await _swipe(tester, forward: false);
    await _swipe(tester, forward: false);
    expect(find.text('甲'), findsOneWidget);
    expect(
      tester
          .widget<DiaryEditor>(find.byType(DiaryEditor).first)
          .controller
          .document
          .root
          .children
          .first
          .attributes['checked'],
      isTrue,
    );
    await _unmount(tester);
  });

  testWidgets('swiping past the loaded window continues with the rest', (
    tester,
  ) async {
    final diaries = await _seed(tester, database, <String>[
      '一',
      '二',
      '三',
      '四',
      '五',
    ]);
    final window = diaries.take(2).toList();
    await _open(
      tester,
      database,
      diaryId: window[0].diary.diaryId,
      sequence: DiaryPreviewSequence.fromItems(
        window,
        query: const DiaryPreviewListQuery(
          keyword: '',
          requiredTagIds: <int>[],
          sortMode: DiarySortMode.updatedDesc,
        ),
      ),
      style: _positionTitle,
    );
    // 入场结束后已接上剩下的部分。
    expect(find.text('1 / 5'), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await _swipe(tester);
    }
    expect(find.text('五'), findsOneWidget);
    expect(find.text('5 / 5'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('the position title marks that more may still load', (
    tester,
  ) async {
    final diaries = await _seed(tester, database, <String>['一', '二']);
    final sequence = DiaryPreviewSequence.fromItems(
      diaries,
      query: const DiaryPreviewListQuery(
        keyword: '',
        requiredTagIds: <int>[],
        sortMode: DiarySortMode.updatedDesc,
      ),
    );
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(<String, Object>{
      'app.settings.diary_preview_style': DiaryPreviewSettings(
        current: _positionTitle,
      ).encode()!,
    });
    final settings = await SettingsService.create();
    // 设置先就绪，首帧即是“位置”标题；直接作为首页（没有入场动画）也会接上，
    // 接上之前标题带“+”。
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        settingsServiceProvider.overrideWith((ref) async => settings),
      ],
    );
    addTearDown(container.dispose);
    await container.read(settingsServiceProvider.future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: DiaryPreviewPage(
            diaryId: diaries[0].diary.diaryId,
            initialDetail: diaries[0],
            sequence: sequence,
          ),
        ),
      ),
    );
    // 浮岛由翻页器画在所有页之上，各篇构建时才登记内容：下一帧出现。
    await tester.pump();
    expect(find.text('1 / 2+'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('a locked capsule in the list shows its sealed page', (
    tester,
  ) async {
    final diaries = await _seed(
      tester,
      database,
      <String>['甲', '胶囊'],
      locked: <String>{'胶囊'},
    );
    await _open(
      tester,
      database,
      diaryId: diaries[0].diary.diaryId,
      sequence: DiaryPreviewSequence.fromItems(diaries),
    );
    await _swipe(tester);
    expect(find.byType(LockedDiaryPage), findsOneWidget);
    expect(find.text('胶囊 的正文'), findsNothing);
    await _unmount(tester);
  });

  testWidgets('neighbours are only laid out after the entrance finishes', (
    tester,
  ) async {
    final diaries = await _seed(tester, database, <String>['甲', '乙', '丙']);
    await _open(
      tester,
      database,
      diaryId: diaries[1].diary.diaryId,
      initialDetail: diaries[1],
      sequence: DiaryPreviewSequence.fromItems(diaries),
      settle: false,
    );
    int pages() =>
        find.byType(DiaryPreviewView, skipOffstage: false).evaluate().length;
    // 推入后的第一帧路由 offstage、路由动画被代理成“已完成”：不能因此
    // 误以为入场已结束，首帧只排版当前这一篇。
    await tester.pump();
    expect(pages(), 1);
    await tester.pump(const Duration(milliseconds: 100));
    expect(pages(), 1);

    await tester.pumpAndSettle();
    expect(pages(), 3);
    await _unmount(tester);
  });

  testWidgets('after paging, back collapses into that diary\'s card', (
    tester,
  ) async {
    final diaries = await _seed(tester, database, <String>['甲', '乙']);
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final settings = await SettingsService.create();
    final sequence = DiaryPreviewSequence.fromItems(diaries);
    // 列表页替身：每篇一张卡片，点按从卡片展开预览页。
    Widget card(DiaryWithTags diary) => SizedBox(
      height: 120,
      child: ContainerTransformSource(
        tag: diaryCardTransitionTag(diary.diary.diaryId),
        borderRadius: 16,
        child: Builder(
          builder: (BuildContext tapContext) => GestureDetector(
            onTap: () => Navigator.of(tapContext).push<DiaryPreviewResult?>(
              ContainerTransformPageRoute<DiaryPreviewResult?>(
                origin: ContainerTransformSource.capture(tapContext)!,
                builder: (BuildContext context) => DiaryPreviewPage(
                  diaryId: diary.diary.diaryId,
                  initialDetail: diary,
                  sequence: sequence,
                ),
              ),
            ),
            child: ColoredBox(
              color: Colors.teal,
              child: Text('卡片 ${diary.diary.title}'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsServiceProvider.overrideWith((ref) async => settings),
        ],
        child: MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          locale: const Locale('zh'),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            ...AppLocalizations.localizationsDelegates,
            quill.AppFlowyEditorLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Column(
              children: <Widget>[for (final diary in diaries) card(diary)],
            ),
          ),
        ),
      ),
    );
    final secondCard = tester.getRect(
      find.ancestor(
        of: find.text('卡片 乙'),
        matching: find.byType(ContainerTransformSource),
      ),
    );

    await tester.tap(find.text('卡片 甲'));
    await tester.pumpAndSettle();
    await _swipe(tester);
    expect(find.text('乙'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump();
    final geometry = tester
        .widget<ContainerTransformTransition>(
          find.byType(ContainerTransformTransition),
        )
        .geometry;
    expect(geometry.closed?.rect, secondCard);
    await tester.pumpAndSettle();
    expect(find.byType(DiaryPreviewPage), findsNothing);
    await _unmount(tester);
  });

  testWidgets('only the first page flies back to the list card', (
    tester,
  ) async {
    final diaries = await _seed(tester, database, <String>['甲', '乙']);
    await _open(
      tester,
      database,
      diaryId: diaries[0].diary.diaryId,
      sequence: DiaryPreviewSequence.fromItems(diaries),
    );
    DiaryPreviewView current() =>
        tester.widget<DiaryPreviewView>(find.byType(DiaryPreviewView));
    expect(current().coverHeroTag, isNull);
    expect(current().ownsCoverHero, isFalse);
    await _swipe(tester);
    expect(
      current().coverHeroTag,
      ImageViewerHeroTag('diary_preview_pager_cover', diaries[1].diary.diaryId),
    );
    await _unmount(tester);
  });

  testWidgets('the iOS edge back swipe still closes the preview', (
    tester,
  ) async {
    final diaries = await _seed(tester, database, <String>['甲', '乙', '丙']);
    final harness = await _open(
      tester,
      database,
      diaryId: diaries[1].diary.diaryId,
      sequence: DiaryPreviewSequence.fromItems(diaries),
    );
    final gesture = await tester.startGesture(const Offset(6, 400));
    for (var i = 0; i < 30; i++) {
      await gesture.moveBy(const Offset(10, 0));
      await tester.pump(const Duration(milliseconds: 8));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(DiaryPreviewPage), findsNothing);
    expect(harness.results, <Object?>[null]);
    await _unmount(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets(
    'strict swipe sensitivity preserves native 800 px/s fling threshold on body drags',
    (tester) async {
      final body = List<String>.filled(
        18,
        '这是一段用于铺满预览页正文的测试文字，确保手势起点直接落在正文块内部。',
      ).join('\n');
      final diaries = await _seed(
        tester,
        database,
        <String>['甲', '乙', '丙'],
        contents: <String, String>{
          '甲': _textContent(body),
          '乙': _textContent(body),
          '丙': _textContent(body),
        },
      );

      // 95 dp / 220 ms（约 432 px/s < 800 px/s）的短横向滑动：
      // 防误触模式下由原生 PageView 裁定并停在当前篇；标准模式下正常翻到下一篇。
      for (final sensitivity in <DiaryPreviewSwipeSensitivity>[
        DiaryPreviewSwipeSensitivity.strict,
        DiaryPreviewSwipeSensitivity.standard,
      ]) {
        await _open(
          tester,
          database,
          diaryId: diaries[0].diary.diaryId,
          initialDetail: diaries[0],
          sequence: DiaryPreviewSequence.fromItems(diaries),
          style: _positionTitle,
          behavior: DiaryPreviewBehavior(swipeSensitivity: sensitivity),
        );
        expect(find.text('1 / 3'), findsOneWidget);

        await tester.timedDragFrom(
          const Offset(300, 420),
          const Offset(-95, 0),
          const Duration(milliseconds: 220),
        );
        await tester.pumpAndSettle();

        if (sensitivity == DiaryPreviewSwipeSensitivity.strict) {
          expect(find.text('1 / 3'), findsOneWidget);
          expect(find.text('2 / 3'), findsNothing);
        } else {
          expect(find.text('2 / 3'), findsOneWidget);
        }
        await _unmount(tester);
      }

      // 防误触模式下高速甩动（> 800 px/s）或拖过半屏仍正常翻页。
      await _open(
        tester,
        database,
        diaryId: diaries[0].diary.diaryId,
        initialDetail: diaries[0],
        sequence: DiaryPreviewSequence.fromItems(diaries),
        style: _positionTitle,
        behavior: const DiaryPreviewBehavior(
          swipeSensitivity: DiaryPreviewSwipeSensitivity.strict,
        ),
      );
      await tester.flingFrom(
        const Offset(300, 420),
        const Offset(-95, 0),
        1100,
      );
      await tester.pumpAndSettle();
      expect(find.text('2 / 3'), findsOneWidget);
      await _swipe(tester);
      expect(find.text('3 / 3'), findsOneWidget);
      await _unmount(tester);
    },
  );

  testWidgets('desktop mouse drag in paged preview still selects body text', (
    tester,
  ) async {
    final diaries = await _seed(
      tester,
      database,
      <String>['甲', '乙'],
      contents: <String, String>{
        '甲': _textContent('可由桌面鼠标拖选的完整测试正文内容'),
        '乙': _textContent('第二篇日记正文'),
      },
    );
    await _open(
      tester,
      database,
      diaryId: diaries[0].diary.diaryId,
      initialDetail: diaries[0],
      sequence: DiaryPreviewSequence.fromItems(diaries),
      style: _positionTitle,
    );

    final textFinder = find.textContaining(
      '可由桌面鼠标拖选的完整测试正文内容',
      findRichText: true,
    );
    final rect = tester.getRect(textFinder);
    final start = Offset(rect.left + 8, rect.center.dy);
    final editor = tester.widget<DiaryEditor>(find.byType(DiaryEditor));
    // 用 TestPointer 连续派发鼠标拖选事件（同帧连发越过 MultiDragPointerState._startDrag
    // 的 initialPosition 首包），验证 _YieldReadOnlySelectionPan 保留了桌面鼠标
    // ImmediateMultiDragGestureRecognizer，可拖选正文且不误触发翻页。
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    tester.binding.handlePointerEvent(pointer.down(start));
    tester.binding.handlePointerEvent(
      pointer.move(start + const Offset(10, 0)),
    );
    tester.binding.handlePointerEvent(
      pointer.move(start + const Offset(120, 0)),
    );
    tester.binding.handlePointerEvent(pointer.up());
    await tester.pumpAndSettle();
    expect(editor.controller.selection, isNotNull);
    expect(editor.controller.selection!.isCollapsed, isFalse);
    // 鼠标拖选不得触发翻页。
    expect(find.text('1 / 2'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets(
    'prunes Android MobileSelectionGestureDetector PanGestureRecognizer so strict PageView adjudicates natively',
    (tester) async {
      final stubBuilders = <String, quill.BlockComponentBuilder>{
        quill.ParagraphBlockKeys.type: _StubBlockComponentBuilder(),
      };
      final states = <quill.EditorState>[
        quill.EditorState(document: quill.Document.blank(withInitialText: true))
          ..editable = false
          ..renderer = quill.BlockComponentRenderer(builders: stubBuilders),
        quill.EditorState(document: quill.Document.blank(withInitialText: true))
          ..editable = false
          ..renderer = quill.BlockComponentRenderer(builders: stubBuilders),
      ];
      final editorScrolls = <quill.EditorScrollController>[
        for (final s in states) quill.EditorScrollController(editorState: s),
      ];
      final pageScrolls = <ScrollController>[
        ScrollController(),
        ScrollController(),
      ];
      final configs = <ValueNotifier<DiarySliverPageConfig>>[
        ValueNotifier(const DiarySliverPageConfig()),
        ValueNotifier(const DiarySliverPageConfig()),
      ];
      final pageController = PageController();
      var panUpdates = 0;
      var longPresses = 0;
      var taps = 0;
      addTearDown(() {
        pageController.dispose();
        for (final c in configs) {
          c.dispose();
        }
        for (final c in pageScrolls) {
          c.dispose();
        }
        for (final s in editorScrolls) {
          s.dispose();
        }
        for (final s in states) {
          s.dispose();
        }
      });

      const sensitivity = DiaryPreviewSwipeSensitivity.strict;
      final pageSettings = DeviceGestureSettings(
        touchSlop: kTouchSlop * sensitivity.touchSlopRatio,
      );
      final pagerPhysics = PageScrollPhysics(
        parent: DiaryPagerFlingPhysics(
          flingVelocity: sensitivity.minFlingVelocity!,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(
                size: const Size(400, 800),
                gestureSettings: pageSettings,
              ),
              child: PageView.builder(
                controller: pageController,
                physics: pagerPhysics,
                itemCount: 2,
                itemBuilder: (BuildContext context, int index) {
                  final state = states[index];
                  final builder = DiarySliverPageBuilder(
                    state: state,
                    scroll: editorScrolls[index],
                    scrollController: pageScrolls[index],
                    configListenable: configs[index],
                  );
                  return MediaQuery(
                    data: const MediaQueryData(size: Size(400, 800)),
                    child: KeyedSubtree(
                      key: state.service.selectionServiceKey,
                      child: RawGestureDetector(
                        behavior: HitTestBehavior.opaque,
                        gestures: <Type, GestureRecognizerFactory>{
                          PanGestureRecognizer:
                              GestureRecognizerFactoryWithHandlers<
                                PanGestureRecognizer
                              >(() => PanGestureRecognizer(), (
                                PanGestureRecognizer instance,
                              ) {
                                instance.onUpdate = (_) => panUpdates += 1;
                              }),
                          LongPressGestureRecognizer:
                              GestureRecognizerFactoryWithHandlers<
                                LongPressGestureRecognizer
                              >(() => LongPressGestureRecognizer(), (
                                LongPressGestureRecognizer instance,
                              ) {
                                instance.onLongPressStart = (_) =>
                                    longPresses += 1;
                              }),
                          TapGestureRecognizer:
                              GestureRecognizerFactoryWithHandlers<
                                TapGestureRecognizer
                              >(() => TapGestureRecognizer(), (
                                TapGestureRecognizer instance,
                              ) {
                                instance.onTapUp = (_) => taps += 1;
                              }),
                        },
                        child: builder.build(
                          quill.BlockComponentContext(
                            context,
                            state.document.root,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. 95 dp / 220 ms 短滑：Android PanGestureRecognizer 已被摘除，由原生
      //    防误触 PageView 裁定（低于 800 px/s 甩动阈值 -> 留在第 0 页）。
      await tester.timedDragFrom(
        const Offset(300, 400),
        const Offset(-95, 0),
        const Duration(milliseconds: 220),
      );
      await tester.pumpAndSettle();
      expect(panUpdates, 0);
      expect(pageController.page?.round(), 0);

      // 2. 点按与长按识别器均完整保留。
      await tester.tapAt(const Offset(200, 400));
      await tester.pump();
      expect(taps, 1);
      await tester.longPressAt(const Offset(200, 400));
      await tester.pumpAndSettle();
      expect(longPresses, 1);

      // 3. 高速甩动（1100 px/s > 800 px/s）由原生 PageView 顺利翻到第 1 页，
      //    证明 36px PanGestureRecognizer 确实未再抢占 45px 防误触拖动手势。
      await tester.flingFrom(
        const Offset(300, 400),
        const Offset(-95, 0),
        1100,
      );
      await tester.pumpAndSettle();
      expect(panUpdates, 0);
      expect(pageController.page?.round(), 1);
    },
  );
}

class _StubBlockComponentBuilder extends quill.BlockComponentBuilder {
  @override
  quill.BlockComponentWidget build(quill.BlockComponentContext context) =>
      _StubBlockWidget(node: context.node);
}

class _StubBlockWidget extends quill.BlockComponentStatelessWidget {
  const _StubBlockWidget({required super.node})
    : super(configuration: const quill.BlockComponentConfiguration());

  @override
  Widget build(BuildContext context) => const SizedBox(height: 600);
}
