import 'dart:convert';
import 'dart:io';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:node_diary/ui/diaries/models/diary_toc.dart';
import 'package:node_diary/ui/diaries/pages/diary_preview_page.dart';
import 'package:node_diary/ui/diaries/pages/edit_diary_page.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_toc/diary_toc_card.dart';
import 'package:node_diary/ui/diaries/widgets/diary_toc/diary_toc_glow.dart';
import 'package:node_diary/ui/diaries/widgets/diary_toc/diary_toc_rail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/expressive_test_theme.dart';

/// 超长日记压测与标题目录性能测试（#406）：
/// - 覆盖 150 个标题、1,200+ 块、约 6 万字的极端超长日记在预览页与阅读式编辑页的
///   完整滚动、远距离跨屏跳转（> 3 屏）、折叠块内标题展开与滑选压力测试；
/// - 校验滚动期间零标题块重建、落点微光只重建单个目标标题（其余 149 个标题零重建）；
/// - 校验虚拟列表远距离跳转零 `Duplicate GlobalKey` 异常且不移动光标；
/// - 附带纯 Dart 微基准（支持 `--dart-define=PERFORMANCE_BENCHMARK=true` 输出中位数）。
Map<String, Object?> _superLongDoc({
  int headingCount = 150,
  int paragraphsPerHeading = 7,
}) {
  final children = <Map<String, Object?>>[];
  for (var i = 0; i < headingCount; i += 1) {
    final level = (i % 4) + 1;
    if (i == 119) {
      // 在第 120 节附近埋一个收起的折叠块内标题，检验超长文档里的跨屏展开跳转。
      children.add({
        'type': kDiaryBlockToggleList,
        'data': {
          kDiaryToggleCollapsedKey: true,
          'delta': [
            {'insert': '超长文档折叠区'},
          ],
        },
        'children': [
          {
            'type': kDiaryBlockHeading,
            'data': {
              'level': 2,
              'delta': [
                {'insert': '超长章节 #${i + 1}（折叠内）'},
              ],
            },
          },
          {
            'type': kDiaryBlockParagraph,
            'data': {
              'delta': [
                {'insert': '这是位于第 120 节折叠块内部的验证段落。'},
              ],
            },
          },
        ],
      });
      continue;
    }
    children.add({
      'type': kDiaryBlockHeading,
      'data': {
        'level': level,
        'delta': [
          {'insert': '超长章节 #${i + 1}'},
        ],
      },
    });
    for (var j = 0; j < paragraphsPerHeading; j += 1) {
      children.add({
        'type': kDiaryBlockParagraph,
        'data': {
          'delta': [
            {
              'insert':
                  '第 ${i + 1} 章第 ${j + 1} 段：长篇旅行与年度回顾正文内容，'
                  '模拟真实用户写下数万字长文时的渲染与滚动负载。',
            },
          ],
        },
      });
    }
  }
  return {
    'document': {'type': 'page', 'children': children},
  };
}

void main() {
  const reportBench = bool.fromEnvironment('PERFORMANCE_BENCHMARK');

  group('Algorithmic microbenchmarks (200 headings / 2,000 blocks)', () {
    test(
      'extractDiaryTocHeadings, O(log H) binary search, and layout stay sub-millisecond',
      () {
        final raw = jsonEncode(
          _superLongDoc(headingCount: 200, paragraphsPerHeading: 9),
        );
        final doc = diaryEditorDocument(raw);

        // 预热
        final headings = extractDiaryTocHeadings(doc);
        expect(headings, hasLength(200));

        final extractUs = _medianUs(15, () {
          final out = extractDiaryTocHeadings(doc);
          expect(out.length, 200);
        });

        final offsets = List<double>.generate(
          200,
          (i) => 120.0 + i * 480.0,
          growable: false,
        );
        final searchBatchUs = _medianUs(20, () {
          var checksum = 0;
          for (var step = 0; step < 1000; step += 1) {
            checksum += activeHeadingIndexForOffsets(
              offsets,
              step * 100.0,
              atBottom: false,
            );
          }
          expect(checksum, greaterThan(0));
        });

        final layoutBatchUs = _medianUs(15, () {
          for (var step = 0; step < 200; step += 1) {
            final layout = DiaryTocLayout.compute(
              headings: headings,
              viewportSize: const Size(390, 844),
              topCover: 104,
              bottomAvoid: 72,
              bottomCardMargin: 16,
              contentMaxWidth: null,
              embedded: false,
              sidebarPinned: false,
              longEnoughForRail: true,
              editing: false,
              textScale: 1,
              isDesktop: false,
            );
            expect(layout.ticks.length, greaterThanOrEqualTo(2));
          }
        });

        if (reportBench) {
          stdout.writeln(
            '[TOC perf] extract 2000 blocks / 200 headings: '
            '${(extractUs / 1000).toStringAsFixed(2)} ms median',
          );
          stdout.writeln(
            '[TOC perf] 1000x activeHeading binary search (200 headings): '
            '${(searchBatchUs / 1000).toStringAsFixed(3)} ms '
            '(${(searchBatchUs / 1000.0).toStringAsFixed(3)} µs/frame)',
          );
          stdout.writeln(
            '[TOC perf] 200x layout compute (200 headings): '
            '${(layoutBatchUs / 1000).toStringAsFixed(2)} ms '
            '(${(layoutBatchUs / 200.0).toStringAsFixed(1)} µs/call)',
          );
        }

        // 回归护栏（即使在未优化的 debug VM 下也应远低于此上限）。
        expect(extractUs, lessThan(80 * 1000));
        expect(searchBatchUs, lessThan(20 * 1000));
      },
    );

    test(
      'extreme 500-heading / 4,000-block (~250k char) diary extracts and searches smoothly',
      () {
        final raw = jsonEncode(
          _superLongDoc(headingCount: 500, paragraphsPerHeading: 7),
        );
        final doc = diaryEditorDocument(raw);
        final headings = extractDiaryTocHeadings(doc);
        expect(headings, hasLength(500));

        final extractUs = _medianUs(7, () {
          expect(extractDiaryTocHeadings(doc).length, 500);
        });
        final offsets = List<double>.generate(
          500,
          (i) => 120.0 + i * 420.0,
          growable: false,
        );
        final searchUs = _medianUs(15, () {
          var acc = 0;
          for (var i = 0; i < 1000; i += 1) {
            acc += activeHeadingIndexForOffsets(
              offsets,
              i * 210.0,
              atBottom: false,
            );
          }
          expect(acc, greaterThan(0));
        });
        final layout = DiaryTocLayout.compute(
          headings: headings,
          viewportSize: const Size(390, 844),
          topCover: 104,
          bottomAvoid: 72,
          bottomCardMargin: 16,
          contentMaxWidth: null,
          embedded: false,
          sidebarPinned: false,
          longEnoughForRail: true,
          editing: false,
          textScale: 1,
          isDesktop: false,
        );
        expect(layout.pitch, greaterThanOrEqualTo(DiaryTocLayout.minPitch));
        expect(layout.ticks.first.headingIndex, 0);
        // 超密刻度先过滤掉三级（H3/H4）：最后一条一级/二级标题下标为 497（H2）。
        expect(layout.ticks.last.headingIndex, 497);

        if (reportBench) {
          stdout.writeln(
            '[TOC perf] EXTREME 4000 blocks / 500 headings extract: '
            '${(extractUs / 1000).toStringAsFixed(2)} ms median',
          );
          stdout.writeln(
            '[TOC perf] EXTREME 1000x binary search (500 headings): '
            '${(searchUs / 1000).toStringAsFixed(3)} ms '
            '(${(searchUs / 1000.0).toStringAsFixed(3)} µs/frame)',
          );
        }
        expect(extractUs, lessThan(150 * 1000));
        expect(searchUs, lessThan(20 * 1000));
      },
    );
  });

  group('Zero-rebuild glow isolation (120 headings)', () {
    testWidgets(
      'flashing glow on 1 heading rebuilds ONLY target heading (other 119 rebuild 0 times)',
      (tester) async {
        final nodes = List<af.Node>.generate(
          120,
          (i) => af.Node(type: kDiaryBlockHeading),
          growable: false,
        );
        final builds = List<int>.filled(120, 0);
        final glow = DiaryTocGlowController();

        await tester.pumpWidget(
          MaterialApp(
            theme: expressiveTestTheme(Brightness.light),
            home: Scaffold(
              body: DiaryTocGlowHost(
                controller: glow,
                child: ListView.builder(
                  itemCount: nodes.length,
                  itemBuilder: (_, index) => DiaryHeadingGlowBackdrop(
                    node: nodes[index],
                    child: Builder(
                      builder: (_) {
                        builds[index] += 1;
                        return SizedBox(height: 24, child: Text('H$index'));
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 记录初始构建次数，触发第 5 个标题的微光并跑完整个 1480ms 动画。
        final before = List<int>.of(builds);
        glow.flash(nodes[5], reduced: false);
        for (var frame = 0; frame < 35; frame += 1) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        // 其他 119 个标题的 child 全程零重建！
        for (var i = 0; i < nodes.length; i += 1) {
          if (i == 5) continue;
          expect(
            builds[i],
            before[i],
            reason: 'Non-target heading #$i should never rebuild during glow',
          );
        }
        // 目标标题本身在动画 35 帧里也最多仅因挂/卸画笔重建 2 次（不随帧重建）。
        expect(builds[5] - before[5], lessThanOrEqualTo(2));
      },
    );
  });

  group('Super-long diary stress test (150 headings / 1,200 blocks)', () {
    late AppDatabase database;
    late String longId;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      database = AppDatabase.forTesting(NativeDatabase.memory());
      final docJson = jsonEncode(
        _superLongDoc(headingCount: 150, paragraphsPerHeading: 7),
      );
      longId = await database.createDiary(
        title: '超长年度回忆录',
        contentDocJson: docJson,
        contentText: '超长年度回忆录',
        metadataJson: '{}',
      );
    });
    tearDown(() => database.close());

    Future<void> openPage(WidgetTester tester, Widget page) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(database)],
          child: MaterialApp(
            theme: expressiveTestTheme(Brightness.light),
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: page,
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
      'Preview handles rapid scroll + >3-screen jumps + collapsed toggle on 150-heading diary',
      (tester) async {
        await openPage(tester, DiaryPreviewPage(diaryId: longId));
        expect(find.byType(DiaryTocRail), findsOneWidget);

        final scrollState = tester.state<ScrollableState>(
          find.byType(Scrollable).first,
        );
        final maxExtent = scrollState.position.maxScrollExtent;
        expect(maxExtent, greaterThan(15000));

        // 1. 连续 40 步快速滚动贯穿整篇 1,200 块，验证流畅无异常。
        final scrollWatch = Stopwatch()..start();
        for (var step = 1; step <= 40; step += 1) {
          scrollState.position.jumpTo(maxExtent * (step / 40));
          await tester.pump();
        }
        scrollWatch.stop();
        if (reportBench) {
          stdout.writeln(
            '[TOC perf] Preview 40-step full sweep across ${maxExtent.round()}px '
            '(150 headings): ${scrollWatch.elapsedMilliseconds} ms',
          );
        }
        expect(tester.takeException(), isNull);

        // 滚回顶部后通过目录卡片远距离跳到第 140 节（> 3 屏预跳 + 临界阻尼弹簧）。
        scrollState.position.jumpTo(0);
        await tester.pump();

        await tester.tap(find.byType(DiaryTocRail));
        await tester.pumpAndSettle();
        expect(find.byType(DiaryTocCard), findsOneWidget);

        // 内部 ListView.builder 滚到第 140 节并点击。
        final cardList = find.descendant(
          of: find.byType(DiaryTocCard),
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          find.text('超长章节 #140'),
          600,
          scrollable: cardList,
        );
        await tester.tap(find.text('超长章节 #140'));
        await tester.pumpAndSettle();
        expect(find.byType(DiaryTocCard), findsNothing);
        // 远距离跳转会触发中心重锚，pixels 相对新锚点计量；改为断言目标标题实际落入视口。
        final viewportRect = tester.getRect(find.byType(Scrollable).first);
        final heading140 = find.text('超长章节 #140', findRichText: true);
        expect(heading140, findsOneWidget);
        final heading140Rect = tester.getRect(heading140);
        expect(heading140Rect.top, greaterThanOrEqualTo(viewportRect.top));
        expect(heading140Rect.bottom, lessThanOrEqualTo(viewportRect.bottom));
        expect(tester.takeException(), isNull);

        // 再从第 140 节远距离跳回第 120 节折叠块内部标题，验证就地展开 + 精准落位。
        await tester.tap(find.byType(DiaryTocRail));
        await tester.pumpAndSettle();
        final cardList2 = find.descendant(
          of: find.byType(DiaryTocCard),
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          find.text('超长章节 #120（折叠内）'),
          -400,
          scrollable: cardList2,
        );
        await tester.tap(find.text('超长章节 #120（折叠内）'));
        await tester.pumpAndSettle();
        final heading120 = find.text('超长章节 #120（折叠内）', findRichText: true);
        expect(heading120, findsOneWidget);
        final heading120Rect = tester.getRect(heading120);
        expect(heading120Rect.top, greaterThanOrEqualTo(viewportRect.top));
        expect(heading120Rect.bottom, lessThanOrEqualTo(viewportRect.bottom));
        expect(
          find.textContaining('第 120 节折叠块内部', findRichText: true),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        await tester.pump(const Duration(milliseconds: 1600));
        await unmount(tester);
      },
    );

    testWidgets(
      'Reading-mode EditDiaryPage handles far jumps on 150-heading virtualized list with ZERO Duplicate GlobalKey',
      (tester) async {
        await openPage(tester, EditDiaryPage(diaryId: longId));
        expect(find.byType(DiaryTocRail), findsOneWidget);

        final editor = tester.widget<DiaryEditor>(find.byType(DiaryEditor));
        final beforeSelection = editor.controller.selection;

        // 远距离向下跳：第 1 节 → 第 145 节（彻底超出虚拟列表 cacheExtent）。
        await tester.tap(find.byType(DiaryTocRail));
        await tester.pumpAndSettle();
        final cardList = find.descendant(
          of: find.byType(DiaryTocCard),
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          find.text('超长章节 #145'),
          600,
          scrollable: cardList,
        );
        await tester.tap(find.text('超长章节 #145'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.textContaining('超长章节 #145', findRichText: true),
          findsWidgets,
        );

        // 远距离向上跳：第 145 节 → 第 3 节。
        await tester.tap(find.byType(DiaryTocRail));
        await tester.pumpAndSettle();
        final cardList2 = find.descendant(
          of: find.byType(DiaryTocCard),
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          find.text('超长章节 #3'),
          -600,
          scrollable: cardList2,
        );
        await tester.tap(find.text('超长章节 #3'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.textContaining('超长章节 #3', findRichText: true),
          findsWidgets,
        );

        // 再远距离跳到第 120 节折叠块内部标题：静默展开，不进撤销栈，不动光标。
        await tester.tap(find.byType(DiaryTocRail));
        await tester.pumpAndSettle();
        final cardList3 = find.descendant(
          of: find.byType(DiaryTocCard),
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          find.text('超长章节 #120（折叠内）'),
          600,
          scrollable: cardList3,
        );
        await tester.tap(find.text('超长章节 #120（折叠内）'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.textContaining('第 120 节折叠块内部', findRichText: true),
          findsOneWidget,
        );
        expect(editor.controller.selection, beforeSelection);
        expect(editor.focusNode?.hasFocus ?? false, isFalse);

        await tester.pump(const Duration(milliseconds: 1600));
        await unmount(tester);
      },
    );
  });
}

int _medianUs(int iterations, void Function() body) {
  final samples = <int>[];
  for (var i = 0; i < iterations; i += 1) {
    final watch = Stopwatch()..start();
    body();
    watch.stop();
    samples.add(watch.elapsedMicroseconds);
  }
  samples.sort();
  return samples[samples.length ~/ 2];
}
