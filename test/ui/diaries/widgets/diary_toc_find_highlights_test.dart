import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_find_replace.dart';
import 'package:node_diary/ui/diaries/models/diary_find_query.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_behavior.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_settings.dart';
import 'package:node_diary/ui/diaries/models/new_diary_draft.dart';
import 'package:node_diary/ui/diaries/pages/diary_preview_page.dart';
import 'package:node_diary/ui/diaries/pages/edit_diary_page.dart';
import 'package:node_diary/ui/diaries/widgets/diary_find_bar/diary_find_bar.dart';
import 'package:node_diary/ui/diaries/widgets/diary_toc/diary_find_overlay.dart';
import 'package:node_diary/ui/diaries/widgets/diary_toc/diary_find_rail.dart';
import 'package:node_diary/ui/diaries/widgets/diary_toc/diary_toc_card.dart';
import 'package:node_diary/ui/diaries/widgets/diary_toc/diary_toc_find_widgets.dart';
import 'package:node_diary/ui/diaries/widgets/diary_toc/diary_toc_rail.dart';
import 'package:node_diary/ui/diaries/widgets/diary_toc/diary_toc_sidebar.dart';
import 'package:node_diary/ui/widgets/keyboard_visibility.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/expressive_test_theme.dart';

Map<String, Object?> _h(int level, String text) => <String, Object?>{
  'type': kDiaryBlockHeading,
  'data': <String, Object?>{
    'level': level,
    'delta': <Map<String, Object?>>[
      <String, Object?>{'insert': text},
    ],
  },
};

Map<String, Object?> _p(String text) => <String, Object?>{
  'type': kDiaryBlockParagraph,
  'data': <String, Object?>{
    'delta': <Map<String, Object?>>[
      <String, Object?>{'insert': text},
    ],
  },
};

String _docJson(List<Map<String, Object?>> children) =>
    jsonEncode(<String, Object?>{
      'document': <String, Object?>{'type': 'page', 'children': children},
    });

String _longArticleWithHeadings() {
  final blocks = <Map<String, Object?>>[
    _p('开篇引子：在第一个标题之前就提到了星辰一次。'),
    _h(1, '第一章 启程'),
    for (var i = 0; i < 10; i += 1)
      _p('第一章普通正文第 ${i + 1} 段，用于撑开足够多屏高度以便触发标题目录细条。'),
    _p('第一章结尾再次看见星辰，而且还有一片星辰大海。'),
    _h(1, '第二章 静默'),
    for (var i = 0; i < 10; i += 1) _p('第二章完全不含搜索目标词的正文段落 ${i + 1}。'),
    _h(2, '第三章 归途'),
    for (var i = 0; i < 10; i += 1) _p('第三章过渡段落 ${i + 1}，继续撑开多屏长度。'),
    _p('第三章尾声记录最后一个星辰。'),
  ];
  return _docJson(blocks);
}

String _longArticleWithoutHeadings() {
  final blocks = <Map<String, Object?>>[];
  for (var i = 0; i < 40; i += 1) {
    if (i == 1 || i == 15 || i == 28 || i == 38) {
      blocks.add(_p('第 ${i + 1} 段包含关键词：灯塔，用来测试无标题长文右侧定位条。'));
    } else {
      blocks.add(_p('第 ${i + 1} 段普通长日记内容，模拟数千行无标题日记里的正文段落。'));
    }
  }
  return _docJson(blocks);
}

void main() {
  late AppDatabase database;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    database = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() => database.close());

  Future<String> createDiary(String title, String docJson) {
    return database.createDiary(
      title: title,
      contentDocJson: docJson,
      contentText: title,
      metadataJson: '{}',
    );
  }

  Future<void> pumpApp(
    WidgetTester tester, {
    required Size size,
    required Widget home,
    Brightness brightness = Brightness.light,
    SettingsService? settings,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final resolvedSettings = settings ?? await SettingsService.create();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsServiceProvider.overrideWith((ref) async => resolvedSettings),
        ],
        child: MaterialApp(
          theme: expressiveTestTheme(brightness),
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (BuildContext context, Widget? child) =>
              KeyboardVisibility(child: child!),
          home: home,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  }

  testWidgets(
    'wide preview sidebar highlights matching sections, shows leading entry, and jumps to section first match',
    (WidgetTester tester) async {
      final diaryId = await createDiary('星辰日记', _longArticleWithHeadings());
      await pumpApp(
        tester,
        size: const Size(1280, 840),
        brightness: Brightness.dark,
        home: DiaryPreviewPage(
          diaryId: diaryId,
          initialFind: const DiaryFindQuery(text: '星辰'),
        ),
      );

      expect(find.byType(DiaryTocSidebar), findsOneWidget);
      expect(find.byType(DiaryFindBar), findsOneWidget);
      // 总计 4 处匹配：文首 1 + 第一章 2 + 第三章 1。
      expect(find.text('1/4'), findsOneWidget);
      expect(find.byType(DiaryTocFindLeadingRow), findsOneWidget);
      expect(find.byType(DiaryTocFindCountBadge), findsNWidgets(3));

      // 点击“第三章 归途”：直达该章首处匹配（第 4/4 处），查找栏同步更新。
      await tester.tap(
        find.descendant(
          of: find.byType(DiaryTocSidebar),
          matching: find.text('第三章 归途'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('4/4'), findsOneWidget);

      // 点击“第一章 启程”：直达该章首处匹配（第 2/4 处）；之后点“下一个”顺延到 3/4。
      await tester.tap(
        find.descendant(
          of: find.byType(DiaryTocSidebar),
          matching: find.text('第一章 启程'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('2/4'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('diary-find-next')));
      await tester.pumpAndSettle();
      expect(find.text('3/4'), findsOneWidget);

      // 点击无匹配的“第二章 静默”：仅滚动到标题，不改动查找栏的 3/4 当前项。
      await tester.tap(
        find.descendant(
          of: find.byType(DiaryTocSidebar),
          matching: find.text('第二章 静默'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('3/4'), findsOneWidget);

      // 点击文首入口“开头”：直达第 1/4 处。
      await tester.tap(find.byType(DiaryTocFindLeadingRow));
      await tester.pumpAndSettle();
      expect(find.text('1/4'), findsOneWidget);

      // 关闭查找：目录恢复干净态，不再展示计数胶囊与文首入口。
      await tester.tap(find.byKey(const ValueKey<String>('diary-find-close')));
      await tester.pumpAndSettle();
      expect(find.byType(DiaryTocFindCountBadge), findsNothing);
      expect(find.byType(DiaryTocFindLeadingRow), findsNothing);

      await unmount(tester);
    },
  );

  testWidgets(
    'narrow preview TOC rail opens floating card with match badges and jumps directly to section match',
    (WidgetTester tester) async {
      final diaryId = await createDiary('星辰日记', _longArticleWithHeadings());
      await pumpApp(
        tester,
        size: const Size(390, 844),
        home: DiaryPreviewPage(
          diaryId: diaryId,
          initialFind: const DiaryFindQuery(text: '星辰'),
        ),
      );

      expect(find.byType(DiaryTocRail), findsOneWidget);
      expect(find.byType(DiaryFindOverviewRail), findsNothing);
      expect(find.text('1/4'), findsOneWidget);

      // 点按右侧细条展开目录玻璃卡片，看到命中数与文首入口。
      await tester.tap(find.byType(DiaryTocRail));
      await tester.pumpAndSettle();
      expect(find.byType(DiaryTocCard), findsOneWidget);
      expect(find.byType(DiaryTocFindLeadingRow), findsOneWidget);
      expect(find.byType(DiaryTocFindCountBadge), findsNWidgets(3));

      // 在卡片内点按“第三章 归途”，关闭卡片并直达 4/4。
      await tester.tap(
        find.descendant(
          of: find.byType(DiaryTocCard),
          matching: find.text('第三章 归途'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DiaryTocCard), findsNothing);
      expect(find.text('4/4'), findsOneWidget);

      await unmount(tester);
    },
  );

  testWidgets(
    'no-heading long preview shows fallback DiaryFindOverviewRail and supports tap, vertical scrub, and horizontal passthrough',
    (WidgetTester tester) async {
      final diaryId = await createDiary('无标题长文', _longArticleWithoutHeadings());
      await pumpApp(
        tester,
        size: const Size(390, 844),
        home: DiaryPreviewPage(
          diaryId: diaryId,
          initialFind: const DiaryFindQuery(text: '灯塔'),
        ),
      );

      expect(find.byType(DiaryTocRail), findsNothing);
      expect(find.byType(DiaryFindOverviewRail), findsOneWidget);
      expect(find.text('1/4'), findsOneWidget);

      final railRect = tester.getRect(find.byType(DiaryFindOverviewRail));
      // 点按刻度条底部（x 在右缘命中区内、y 靠近轨道底端）直达末处匹配 4/4。
      await tester.tapAt(Offset(railRect.right - 8, railRect.bottom - 180));
      await tester.pumpAndSettle();
      expect(find.text('4/4'), findsOneWidget);

      // 纵向拖向顶端：拖动中实时切回 1/4，松手后平稳收尾。
      final drag = await tester.startGesture(
        Offset(railRect.right - 8, railRect.bottom - 180),
      );
      await drag.moveTo(Offset(railRect.right - 8, railRect.top + 140));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('1/4'), findsAtLeastNWidgets(1));
      await drag.up();
      await tester.pumpAndSettle();
      expect(find.text('1/4'), findsOneWidget);

      // 关闭查找：右侧定位条随之消失。
      await tester.tap(find.byKey(const ValueKey<String>('diary-find-close')));
      await tester.pumpAndSettle();
      expect(find.byType(DiaryFindOverviewRail), findsNothing);

      await unmount(tester);
    },
  );

  testWidgets(
    'preview with headingToc disabled still shows fallback DiaryFindOverviewRail during search',
    (WidgetTester tester) async {
      final settings = await SettingsService.create();
      const customStyle = DiaryPreviewSettings(
        behavior: DiaryPreviewBehavior(headingToc: false),
      );
      await settings.setDiaryPreviewStyleRaw(customStyle.encode());

      final diaryId = await createDiary('关闭目录长文', _longArticleWithHeadings());
      await pumpApp(
        tester,
        size: const Size(390, 844),
        settings: settings,
        home: DiaryPreviewPage(
          diaryId: diaryId,
          initialFind: const DiaryFindQuery(text: '星辰'),
        ),
      );

      expect(find.byType(DiaryTocRail), findsNothing);
      expect(find.byType(DiaryFindOverviewRail), findsOneWidget);

      await unmount(tester);
    },
  );

  testWidgets(
    'reading edit page falls back to DiaryFindOverviewRail while soft keyboard hides TOC, and hides on zero matches',
    (WidgetTester tester) async {
      final diaryId = await createDiary('编辑长文', _longArticleWithHeadings());
      await pumpApp(
        tester,
        size: const Size(390, 844),
        home: EditDiaryPage(
          diaryId: diaryId,
          initialFind: const DiaryFindQuery(text: '星辰'),
        ),
      );

      // 键盘未弹起：有标题目录，显示目录细条而非兜底条。
      expect(find.byType(DiaryTocRail), findsOneWidget);
      expect(find.byType(DiaryFindOverviewRail), findsNothing);

      // 模拟软键盘升起：目录按规则隐藏，自动兜底展示右侧全文比例定位条。
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      expect(find.byType(DiaryTocRail), findsNothing);
      expect(find.byType(DiaryFindOverviewRail), findsOneWidget);

      // 输入无结果关键词：防抖后定位条隐藏。
      await tester.enterText(
        find.byKey(const ValueKey<String>('diary-find-field')),
        '绝不存在的词语xyz',
      );
      await tester.pump(kDiaryFindDebounce + const Duration(milliseconds: 80));
      await tester.pumpAndSettle();
      expect(find.byType(DiaryFindOverviewRail), findsNothing);

      await unmount(tester);
    },
  );

  testWidgets(
    'horizontal drag starting over DiaryFindOverviewRail passes through to DiaryPreviewPage pager',
    (WidgetTester tester) async {
      final id1 = await createDiary('第一篇无标题', _longArticleWithoutHeadings());
      final id2 = await createDiary('第二篇普通日记', _docJson([_p('第二篇独有正文标记')]));
      await pumpApp(
        tester,
        size: const Size(390, 844),
        home: DiaryPreviewPage(
          diaryId: id1,
          sequence: DiaryPreviewSequence(ids: <String>[id1, id2]),
          initialFind: const DiaryFindQuery(text: '灯塔'),
        ),
      );

      expect(find.byType(DiaryFindOverviewRail), findsOneWidget);
      final railWidget = tester.widget<DiaryFindOverviewRail>(
        find.byType(DiaryFindOverviewRail),
      );
      final hitCenter = railWidget.layout.hitRect.center;

      // 从右侧关键词定位条命中区向左横滑（模拟真实手指连续滑行）：不吞横向手势，顺利翻到第二篇。
      final swipe = await tester.startGesture(hitCenter);
      for (var step = 0; step < 30; step += 1) {
        await swipe.moveBy(const Offset(-10, 0));
        await tester.pump(const Duration(milliseconds: 8));
      }
      await swipe.up();
      await tester.pumpAndSettle();
      expect(find.text('第二篇普通日记'), findsOneWidget);

      await unmount(tester);
    },
  );

  testWidgets(
    'wide no-heading preview places DiaryFindOverviewRail cleanly outside column in dark theme',
    (WidgetTester tester) async {
      final diaryId = await createDiary(
        '宽屏无标题长文',
        _longArticleWithoutHeadings(),
      );
      await pumpApp(
        tester,
        size: const Size(1280, 840),
        brightness: Brightness.dark,
        home: DiaryPreviewPage(
          diaryId: diaryId,
          initialFind: const DiaryFindQuery(text: '灯塔'),
        ),
      );

      expect(find.byType(DiaryTocSidebar), findsNothing);
      final railFinder = find.byType(DiaryFindOverviewRail);
      expect(railFinder, findsOneWidget);
      final railWidget = tester.widget<DiaryFindOverviewRail>(railFinder);
      expect(railWidget.layout.placedOutsideColumn, isTrue);

      await unmount(tester);
    },
  );

  testWidgets(
    'create-mode EditDiaryPage displays DiaryFindOverviewRail during search and jumps on tap',
    (WidgetTester tester) async {
      final draft = NewDiaryDraft(
        title: '新建草稿长文',
        contentDocJson: _longArticleWithoutHeadings(),
        contentText: '灯塔',
      );
      final draftId = await database.saveDiaryDraft(
        title: draft.title,
        contentText: draft.contentText,
        payload: jsonEncode(draft.toJson()),
      );
      await pumpApp(
        tester,
        size: const Size(390, 844),
        home: EditDiaryPage(
          entryMode: EditDiaryEntryMode.create,
          createDraftId: draftId,
        ),
      );
      // 续写草稿从数据库回填需要离开假时钟等待一次异步完成。
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();

      expect(find.byType(DiaryFindOverviewOverlay), findsOneWidget);
      expect(find.byType(DiaryFindOverviewRail), findsNothing);

      // 经顶栏“更多 → 查找和替换”打开查找栏并输入关键词。
      final l10n = tester.element(find.byType(EditDiaryPage)).l10n;
      await tester.tap(find.byTooltip(l10n.diaryEditorMoreActions));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.diaryFindReplace));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('diary-find-field')),
        '灯塔',
      );
      await tester.pump(kDiaryFindDebounce + const Duration(milliseconds: 80));
      await tester.pumpAndSettle();

      expect(find.byType(DiaryFindOverviewRail), findsOneWidget);
      expect(find.text('1/4'), findsOneWidget);

      final railWidget = tester.widget<DiaryFindOverviewRail>(
        find.byType(DiaryFindOverviewRail),
      );
      final hit = railWidget.layout.hitRect;
      await tester.tapAt(Offset(hit.center.dx, hit.bottom - 20));
      await tester.pumpAndSettle();
      expect(find.text('4/4'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('diary-find-close')));
      await tester.pumpAndSettle();
      expect(find.byType(DiaryFindOverviewRail), findsNothing);

      await unmount(tester);
    },
  );
}
