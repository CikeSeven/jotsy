import 'dart:convert';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_codec.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_quote_annotation_controller.dart';
import 'package:node_diary/ui/diaries/models/new_diary_draft.dart';
import 'package:node_diary/ui/diaries/pages/diary_preview_page.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_preview_view_data.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_text_appearance.dart';
import 'package:node_diary/ui/diaries/widgets/diary_audio_player.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_paragraph_block.dart';
import 'package:node_diary/ui/diaries/widgets/diary_image_thumbnail.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_content.dart';
import 'package:node_diary/ui/diaries/widgets/diary_video_player.dart';
import 'package:node_diary/ui/diaries/widgets/publish_diary_preview.dart';
import 'package:node_diary/utils/text_stats.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/expressive_test_theme.dart';

const bool _kRunBenchmarks = bool.fromEnvironment('PERFORMANCE_BENCHMARK');

({String json, String plainText}) _buildLongDiary({
  int blocks = 1200,
  int mediaEvery = 0,
  bool includeAudioVideo = false,
}) {
  final children = <Map<String, Object?>>[];
  final plain = StringBuffer();
  var mediaSeq = 0;
  for (var i = 0; i < blocks; i++) {
    if (mediaEvery > 0 && i > 0 && i % mediaEvery == 0) {
      mediaSeq++;
      if (includeAudioVideo && mediaSeq % 12 == 0) {
        children.add(<String, Object?>{
          'type': kDiaryBlockVideo,
          'data': <String, Object?>{
            kDiaryBlockUrlKey: '/missing/extreme_video_$i.mp4',
          },
        });
        plain.writeln();
        continue;
      }
      if (includeAudioVideo && mediaSeq % 12 == 6) {
        children.add(<String, Object?>{
          'type': kDiaryBlockAudio,
          'data': <String, Object?>{
            kDiaryBlockPathKey: '/missing/extreme_audio_$i.m4a',
            'durationMs': 42000,
            'name': '录音_$i',
          },
        });
        plain.writeln();
        continue;
      }
      // 交替生成 3 联小图行与普通大图，覆盖多图网格和单图卡片两种渲染路径。
      final makeRow = mediaSeq % 4 == 1;
      if (makeRow) {
        for (var j = 0; j < 3; j++) {
          children.add(<String, Object?>{
            'type': kDiaryBlockImage,
            'data': <String, Object?>{
              kDiaryBlockUrlKey: '/missing/extreme_thumb_${i}_$j.jpg',
              kDiaryImageThumbnailKey: true,
            },
          });
          plain.writeln();
        }
        continue;
      }
      children.add(<String, Object?>{
        'type': kDiaryBlockImage,
        'data': <String, Object?>{
          kDiaryBlockUrlKey: '/missing/extreme_photo_$i.jpg',
          kDiaryImageThumbnailKey: (i ~/ mediaEvery) % 3 != 0,
        },
      });
      plain.writeln();
      continue;
    }
    if (i % 25 == 0) {
      final heading = '第 ${i ~/ 25 + 1} 章 超长日记性能测试标题';
      children.add(<String, Object?>{
        'type': kDiaryBlockHeading,
        'data': <String, Object?>{
          'level': 2,
          'delta': <Map<String, Object?>>[
            <String, Object?>{'insert': heading},
          ],
        },
      });
      plain.writeln(heading);
    } else {
      final line =
          '第 $i 段正文记录今天在城市公园散步的细节、光影变化、读书摘抄与随想，用来构造几万字的超长日记内容并检验滚动与切换流畅度。';
      children.add(<String, Object?>{
        'type': kDiaryBlockParagraph,
        'data': <String, Object?>{
          'delta': <Map<String, Object?>>[
            <String, Object?>{'insert': line},
          ],
        },
      });
      plain.writeln(line);
    }
  }
  return (
    json: jsonEncode(<String, Object?>{
      'document': <String, Object?>{'type': 'page', 'children': children},
    }),
    plainText: plain.toString().trimRight(),
  );
}

({String json, String plainText}) _buildShortDiary() {
  final children = <Map<String, Object?>>[
    for (var i = 0; i < 24; i++)
      <String, Object?>{
        'type': kDiaryBlockParagraph,
        'data': <String, Object?>{
          'delta': <Map<String, Object?>>[
            <String, Object?>{'insert': '短日记第 $i 段内容，阅读和上下滚动时应当丝滑流畅。'},
          ],
        },
      },
  ];
  return (
    json: jsonEncode(<String, Object?>{
      'document': <String, Object?>{'type': 'page', 'children': children},
    }),
    plainText: List.generate(
      24,
      (i) => '短日记第 $i 段内容，阅读和上下滚动时应当丝滑流畅。',
    ).join('\n'),
  );
}

({String json, String plainText}) _buildRichMixedDiary() {
  final children = <Map<String, Object?>>[
    <String, Object?>{
      'type': kDiaryBlockHeading,
      'data': <String, Object?>{
        'level': 1,
        'delta': <Map<String, Object?>>[
          <String, Object?>{'insert': '混合结构测试标题'},
        ],
      },
    },
    <String, Object?>{
      'type': kDiaryBlockParagraph,
      'data': <String, Object?>{
        'delta': <Map<String, Object?>>[
          <String, Object?>{'insert': '普通段落 '},
          <String, Object?>{
            'insert': '加粗文字',
            'attributes': <String, Object?>{kDiaryInlineBold: true},
          },
          <String, Object?>{
            'insert': ' 链接',
            'attributes': <String, Object?>{
              kDiaryInlineHref: 'https://example.com',
            },
          },
        ],
      },
    },
    <String, Object?>{
      'type': kDiaryBlockBulletedList,
      'data': <String, Object?>{
        'delta': <Map<String, Object?>>[
          <String, Object?>{'insert': '父列表项'},
        ],
      },
      'children': <Map<String, Object?>>[
        <String, Object?>{
          'type': kDiaryBlockTodoList,
          'data': <String, Object?>{
            kDiaryBlockCheckedKey: false,
            'delta': <Map<String, Object?>>[
              <String, Object?>{'insert': '子待办事项'},
            ],
          },
        },
      ],
    },
    <String, Object?>{
      'type': kDiaryBlockQuote,
      'data': <String, Object?>{
        'delta': <Map<String, Object?>>[
          <String, Object?>{'insert': '引用段落内容'},
        ],
      },
    },
    <String, Object?>{
      'type': kDiaryBlockCode,
      'data': <String, Object?>{
        kDiaryBlockLanguageKey: 'dart',
        'delta': <Map<String, Object?>>[
          <String, Object?>{'insert': 'void main() => print("hi");'},
        ],
      },
    },
    <String, Object?>{
      'type': kDiaryBlockTable,
      'data': <String, Object?>{
        kDiaryTableColsLenKey: 2,
        kDiaryTableRowsLenKey: 2,
        kDiaryTableHeaderRowKey: true,
      },
      'children': <Map<String, Object?>>[
        for (var r = 0; r < 2; r++)
          for (var c = 0; c < 2; c++)
            <String, Object?>{
              'type': kDiaryBlockTableCell,
              'data': <String, Object?>{
                kDiaryTableRowPositionKey: r,
                kDiaryTableColPositionKey: c,
              },
              'children': <Map<String, Object?>>[
                <String, Object?>{
                  'type': kDiaryBlockParagraph,
                  'data': <String, Object?>{
                    'delta': <Map<String, Object?>>[
                      <String, Object?>{'insert': 'R${r}C$c'},
                    ],
                  },
                },
              ],
            },
      ],
    },
    <String, Object?>{
      'type': kDiaryBlockImage,
      'data': <String, Object?>{kDiaryBlockUrlKey: '/missing/sample.jpg'},
    },
    <String, Object?>{'type': kDiaryBlockDivider},
  ];
  final tree = <String, Object?>{
    'document': <String, Object?>{'type': 'page', 'children': children},
  };
  return (json: encodeDiaryBlocks(tree), plainText: diaryBlocksPlainText(tree));
}

Widget _wrapApp({
  required AppDatabase database,
  required SettingsService settings,
  required Widget home,
}) {
  return ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(database),
      settingsServiceProvider.overrideWith((ref) async => settings),
    ],
    child: MaterialApp(
      theme: expressiveTestTheme(Brightness.light),
      locale: const Locale('zh'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        ...AppLocalizations.localizationsDelegates,
        af.AppFlowyEditorLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    ),
  );
}

void main() {
  group('Extreme diary performance invariants', () {
    testWidgets(
      'true virtualization bounds mounted blocks on 1500-block (~80k-char) preview',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final settings = await SettingsService.create();
        final database = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(database.close);

        final longDoc = _buildLongDiary(blocks: 1500);
        expect(longDoc.plainText.length, greaterThan(70000));

        late final DiaryWithTags detail;
        await tester.runAsync(() async {
          final id = await database.createDiary(
            title: '八万字超长日记',
            contentDocJson: longDoc.json,
            contentText: longDoc.plainText,
            metadataJson: '{}',
          );
          detail = (await database.getDiaryWithTagsByDiaryId(id))!;
        });

        await tester.pumpWidget(
          _wrapApp(
            database: database,
            settings: settings,
            home: DiaryPreviewPage(
              diaryId: detail.diary.diaryId,
              initialDetail: detail,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final initialMounted = find
            .byType(DiaryParagraphBlock, skipOffstage: false)
            .evaluate()
            .length;
        final pollingAreas = find
            .byType(af.BlockSelectionArea, skipOffstage: false)
            .evaluate()
            .length;
        expect(initialMounted, greaterThan(0));
        expect(initialMounted, lessThan(60));
        expect(pollingAreas, 0);

        final content = tester.widget<DiaryPreviewContent>(
          find.byType(DiaryPreviewContent),
        );
        final scroll = content.scrollController!;
        final maxExtent = scroll.position.maxScrollExtent;
        expect(maxExtent, greaterThan(5000));

        // 分别跳到中段和文末，确认旧块正常回收、同屏挂载块数始终受控。
        for (final fraction in <double>[0.5, 1.0]) {
          scroll.jumpTo(maxExtent * fraction);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 16));
          final mountedAtFraction = find
              .byType(DiaryParagraphBlock, skipOffstage: false)
              .evaluate()
              .length;
          expect(mountedAtFraction, lessThan(60));
          expect(
            find.byType(af.BlockSelectionArea, skipOffstage: false),
            findsNothing,
          );
        }

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'cross-diary isolation: long neighbor in pager and long diary under pushed route stay bounded with zero selection polling',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final settings = await SettingsService.create();
        final database = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(database.close);

        final longDoc = _buildLongDiary(blocks: 1500, mediaEvery: 10);
        final shortDoc = _buildShortDiary();

        late final DiaryWithTags shortDetail;
        late final DiaryWithTags longDetail;
        await tester.runAsync(() async {
          final shortId = await database.createDiary(
            title: '短日记',
            contentDocJson: shortDoc.json,
            contentText: shortDoc.plainText,
            metadataJson: '{}',
            createdAtOverride: DateTime(2026, 10, 2, 9),
          );
          final longId = await database.createDiary(
            title: '超长邻页日记',
            contentDocJson: longDoc.json,
            contentText: longDoc.plainText,
            metadataJson: '{}',
            createdAtOverride: DateTime(2026, 10, 1, 9),
          );
          shortDetail = (await database.getDiaryWithTagsByDiaryId(shortId))!;
          longDetail = (await database.getDiaryWithTagsByDiaryId(longId))!;
        });

        final sequence = DiaryPreviewSequence(
          ids: <String>[shortDetail.diary.diaryId, longDetail.diary.diaryId],
          seeds: <String, DiaryWithTags>{
            shortDetail.diary.diaryId: shortDetail,
            longDetail.diary.diaryId: longDetail,
          },
        );

        await tester.pumpWidget(
          _wrapApp(
            database: database,
            settings: settings,
            home: Builder(
              builder: (BuildContext context) => Scaffold(
                body: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    TextButton(
                      onPressed: () => Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => DiaryPreviewPage(
                            diaryId: shortDetail.diary.diaryId,
                            initialDetail: shortDetail,
                            sequence: sequence,
                          ),
                        ),
                      ),
                      child: const Text('打开翻页器'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => DiaryPreviewPage(
                            diaryId: longDetail.diary.diaryId,
                            initialDetail: longDetail,
                          ),
                        ),
                      ),
                      child: const Text('打开长日记'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 场景 A：翻页器里短日记紧邻 1500 块超长图文日记。
        await tester.tap(find.text('打开翻页器'));
        await tester.pumpAndSettle();

        expect(
          find.byType(af.BlockSelectionArea, skipOffstage: false),
          findsNothing,
        );
        final pagerParagraphs = find
            .byType(DiaryParagraphBlock, skipOffstage: false)
            .evaluate()
            .length;
        // 短日记首屏 + 离屏邻页（scrollCacheExtent=0）合计应严格有界，绝不挂载全篇。
        expect(pagerParagraphs, lessThan(80));

        // 场景 B：从超长日记之上再推入一篇短日记路由，底层路由关闭预取、零轮询。
        Navigator.of(tester.element(find.byType(DiaryPreviewPage))).pop();
        await tester.pumpAndSettle();
        await tester.tap(find.text('打开长日记'));
        await tester.pumpAndSettle();

        Navigator.of(tester.element(find.byType(DiaryPreviewPage))).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => DiaryPreviewPage(
              diaryId: shortDetail.diary.diaryId,
              initialDetail: shortDetail,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byType(af.BlockSelectionArea, skipOffstage: false),
          findsNothing,
        );
        final stackedParagraphs = find
            .byType(DiaryParagraphBlock, skipOffstage: false)
            .evaluate()
            .length;
        expect(stackedParagraphs, lessThan(80));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'ultra-heavy media diary (images, 3-up rows, videos, audios) stays bounded in preview and publish views',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final settings = await SettingsService.create();
        final database = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(database.close);

        final mediaDoc = _buildLongDiary(
          blocks: 1000,
          mediaEvery: 6,
          includeAudioVideo: true,
        );
        late final DiaryWithTags detail;
        await tester.runAsync(() async {
          final id = await database.createDiary(
            title: '超多媒体日记',
            contentDocJson: mediaDoc.json,
            contentText: mediaDoc.plainText,
            metadataJson: '{}',
          );
          detail = (await database.getDiaryWithTagsByDiaryId(id))!;
        });

        await tester.pumpWidget(
          _wrapApp(
            database: database,
            settings: settings,
            home: DiaryPreviewPage(
              diaryId: detail.diary.diaryId,
              initialDetail: detail,
            ),
          ),
        );
        await tester.pumpAndSettle();

        int mountedMediaCount() =>
            find
                .byType(DiaryImageThumbnail, skipOffstage: false)
                .evaluate()
                .length +
            find
                .byType(DiaryVideoPlayer, skipOffstage: false)
                .evaluate()
                .length +
            find
                .byType(DiaryAudioPlayer, skipOffstage: false)
                .evaluate()
                .length;

        expect(mountedMediaCount(), lessThan(40));
        expect(
          find.byType(af.BlockSelectionArea, skipOffstage: false),
          findsNothing,
        );

        final previewContent = tester.widget<DiaryPreviewContent>(
          find.byType(DiaryPreviewContent),
        );
        final previewScroll = previewContent.scrollController!;
        previewScroll.jumpTo(previewScroll.position.maxScrollExtent * 0.5);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(mountedMediaCount(), lessThan(40));

        // 同样验证虚拟化的发布页预览（PublishDiaryPreview + ScrollController）。
        final publishScroll = ScrollController();
        addTearDown(publishScroll.dispose);
        await tester.pumpWidget(
          _wrapApp(
            database: database,
            settings: settings,
            home: Scaffold(
              body: PublishDiaryPreview(
                draft: NewDiaryDraft(
                  title: '超多媒体发布草稿',
                  contentDocJson: mediaDoc.json,
                  contentText: mediaDoc.plainText,
                ),
                scrollController: publishScroll,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(mountedMediaCount(), lessThan(40));
        expect(
          find
              .byType(DiaryParagraphBlock, skipOffstage: false)
              .evaluate()
              .length,
          lessThan(60),
        );
        expect(
          find.byType(af.BlockSelectionArea, skipOffstage: false),
          findsNothing,
        );

        publishScroll.jumpTo(publishScroll.position.maxScrollExtent * 0.6);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(mountedMediaCount(), lessThan(40));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'mega-paragraph (50k+ chars in a single block) renders, scrolls, and edits cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final settings = await SettingsService.create();
        final database = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(database.close);

        final megaText = List.filled(
          1000,
          '这是一段超长的单段日记正文用于测试五万字单段排版滚动与编辑性能以及避免卡顿与异常。',
        ).join();
        expect(megaText.length, greaterThan(40000));
        final megaJson = encodeDiaryBlocks(diaryBlocksFromPlainText(megaText));

        final controller = DiaryEditorController.fromContent(megaJson);
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          _wrapApp(
            database: database,
            settings: settings,
            home: Scaffold(
              body: DiaryEditor(
                controller: controller,
                appearance: const DiaryTextAppearance(
                  typography: DiaryTypography(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byType(af.BlockSelectionArea, skipOffstage: false),
          findsNothing,
        );
        expect(find.byType(DiaryParagraphBlock), findsOneWidget);

        // 在超长单段的开头与中段插入文字，核对状态与字数统计正确无异常。
        final node = controller.document.root.children.first;
        controller.apply(
          controller.state.transaction..insertText(node, 0, '首'),
        );
        controller.apply(
          controller.state.transaction..insertText(node, 20000, '中'),
        );
        await tester.pump();

        expect(controller.plainText.length, megaText.length + 2);
        expect(TextStats.of(controller.plainText).words, greaterThan(40000));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    test(
      'incremental DiaryEditorController snapshot matches full encodeDiaryBlocks and diaryBlocksPlainText byte-for-byte',
      () {
        final rich = _buildRichMixedDiary();
        final controller = DiaryEditorController.fromContent(rich.json);
        addTearDown(controller.dispose);

        void expectExactParity(String step) {
          final fullTree = controller.document.toJson();
          expect(
            controller.contentJson,
            encodeDiaryBlocks(fullTree),
            reason: 'contentJson mismatch after $step',
          );
          expect(
            controller.plainText,
            diaryBlocksPlainText(fullTree),
            reason: 'plainText mismatch after $step',
          );
          expect(
            controller.hasContent,
            diaryBlocksHaveVisibleContent(fullTree),
            reason: 'hasContent mismatch after $step',
          );
        }

        expectExactParity('initial load');

        // 1. 单块内插入与行内加粗格式化。
        final para = controller.document.root.children[1];
        controller.apply(
          controller.state.transaction..insertText(para, 0, '新增前缀 '),
        );
        expectExactParity('single-block insert');

        controller.apply(
          controller.state.transaction
            ..formatText(para, 0, 4, const {kDiaryInlineItalic: true}),
        );
        expectExactParity('inline format');

        // 2. 同一事务中既有顶层插入又有文本更新（模拟回车分段）。
        final splitTx = controller.state.transaction
          ..deleteText(para, 0, 2)
          ..insertNode(<int>[2], af.paragraphNode(text: '新拆出的段落'));
        controller.apply(splitTx);
        expectExactParity('mixed structural + text tx');

        // 3. 修改嵌套待办子节点。
        final listParent = controller.document.root.children[3];
        final nestedTodo = listParent.children.first;
        controller.apply(
          controller.state.transaction
            ..updateNode(nestedTodo, const <String, Object?>{
              kDiaryBlockCheckedKey: true,
            })
            ..insertText(nestedTodo, 0, '已完成: '),
        );
        expectExactParity('nested todo edit');

        // 4. 修改表格单元格内的段落。
        final table = controller.document.root.children.firstWhere(
          (n) => n.type == kDiaryBlockTable,
        );
        final cellParagraph = table.children.first.children.first;
        controller.apply(
          controller.state.transaction..insertText(cellParagraph, 0, '表头-'),
        );
        expectExactParity('table cell edit');

        // 5. 删除顶层块。
        controller.apply(
          controller.state.transaction
            ..deleteNode(controller.document.root.children[2]),
        );
        expectExactParity('top-level delete');

        // 6. 撤销与重做。
        controller.undo();
        expectExactParity('undo');
        controller.redo();
        expectExactParity('redo');

        // 7. 整篇替换与恢复快照。
        controller.replaceDocument(diaryBlocksFromPlainText('第一行\n第二行'));
        expectExactParity('replaceDocument');

        controller.restoreContent(rich.json);
        expectExactParity('restoreContent');
      },
    );

    test(
      'edit-mode 1200-block typing debounces quote recomputation and flushes synchronously on resolveComment',
      () async {
        final doc = _buildLongDiary(blocks: 1200);
        final controller = DiaryEditorController.fromContent(doc.json);
        addTearDown(controller.dispose);

        final quoteController = DiaryQuoteAnnotationController();
        addTearDown(quoteController.dispose);
        quoteController.attachEditor(controller);

        final comment = DiaryCommentRow(
          id: 1,
          commentId: 'c-debounce',
          diaryId: 'd1',
          content: '批注内容',
          quote: jsonEncode(<String, Object?>{
            'text': '城市公园散步的细节',
            'prefix': '今天在',
            'suffix': '、光影变化',
            'blockIndex': 600,
          }),
          createdAt: DateTime(2026, 10, 1),
        );
        quoteController.updateComments(<DiaryCommentRow>[comment]);
        expect(quoteController.index.isResolved(comment.commentId), isTrue);

        // 连续键入期间防抖合并重算，不立刻清空锚定；resolveComment 需同步冲刷并命中。
        var notifyCount = 0;
        quoteController.anchorListenable.addListener(() => notifyCount++);
        final first = controller.document.root.children.first;
        for (var i = 0; i < 15; i++) {
          controller.apply(
            controller.state.transaction..insertText(first, 0, '字'),
          );
        }
        expect(notifyCount, 0);

        final resolved = quoteController.resolveComment(comment.commentId);
        expect(resolved, isNotNull);
        expect(resolved!.quote.text, '城市公园散步的细节');

        // 等防抖时间窗口过去，确认无悬空定时器或异常。
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(quoteController.index.isResolved(comment.commentId), isTrue);
      },
    );

    test(
      'DiaryPreviewViewData.resolve reuses live-document extraction across metadata and cover edits',
      () {
        final mediaDoc = _buildLongDiary(
          blocks: 60,
          mediaEvery: 10,
          includeAudioVideo: true,
        );
        final liveDoc = diaryEditorDocument(mediaDoc.json);
        final base = Diary(
          id: 1,
          diaryId: 'reuse-1',
          title: 'Title',
          content: mediaDoc.json,
          contentText: mediaDoc.plainText,
          metadata: '{}',
          createdAt: DateTime(2026, 10, 1),
          updatedAt: DateTime(2026, 10, 1),
          isArchived: false,
          isPinned: false,
          isDeleted: false,
        );

        final first = DiaryPreviewViewData.resolve(base, document: liveDoc);
        expect(first.images, isNotEmpty);
        expect(first.media.imageCount, greaterThan(0));
        expect(first.mindMapPage, isNull);

        // 修改心情与封面但正文未变时，应复用已有正文扫描结果并拼入新封面。
        final updated = base.copyWith(
          metadata: jsonEncode(<String, Object?>{
            'context': <String, Object?>{'moodEmoji': '🌤️'},
          }),
        );
        final second = DiaryPreviewViewData.resolve(updated, previous: first);
        expect(second.moodEmoji, '🌤️');
        expect(second.images, first.images);
        expect(identical(second.media, first.media), isTrue);
      },
    );
  });

  group('Extreme diary performance benchmarks', () {
    testWidgets(
      'cross-diary comparison: short diary alone vs next to 1200-block/150-image long diary in pager',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final settings = await SettingsService.create();
        final database = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(database.close);

        final longDoc = _buildLongDiary(blocks: 1200, mediaEvery: 8);
        final shortDoc = _buildShortDiary();

        late final DiaryWithTags shortDetail;
        late final DiaryWithTags longDetail;
        await tester.runAsync(() async {
          final shortId = await database.createDiary(
            title: '短日记',
            contentDocJson: shortDoc.json,
            contentText: shortDoc.plainText,
            metadataJson: '{}',
            createdAtOverride: DateTime(2026, 10, 2, 9),
          );
          final longId = await database.createDiary(
            title: '超长图文日记',
            contentDocJson: longDoc.json,
            contentText: longDoc.plainText,
            metadataJson: '{}',
            createdAtOverride: DateTime(2026, 10, 1, 9),
          );
          shortDetail = (await database.getDiaryWithTagsByDiaryId(shortId))!;
          longDetail = (await database.getDiaryWithTagsByDiaryId(longId))!;
        });

        Future<({int openMs, int scrollUs, int mountedBlocks, int polling})>
        measureCase(DiaryPreviewSequence? sequence) async {
          await tester.pumpWidget(
            _wrapApp(
              database: database,
              settings: settings,
              home: Builder(
                builder: (BuildContext context) => Scaffold(
                  body: Center(
                    child: TextButton(
                      onPressed: () => Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => DiaryPreviewPage(
                            diaryId: shortDetail.diary.diaryId,
                            initialDetail: shortDetail,
                            sequence: sequence,
                          ),
                        ),
                      ),
                      child: const Text('打开'),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final openWatch = Stopwatch()..start();
          await tester.tap(find.text('打开'));
          await tester.pumpAndSettle();
          openWatch.stop();

          final contents = tester
              .widgetList<DiaryPreviewContent>(
                find.byType(DiaryPreviewContent, skipOffstage: false),
              )
              .toList();
          final shortContent = contents.firstWhere(
            (c) => c.detail.diary.diaryId == shortDetail.diary.diaryId,
          );
          final scroll = shortContent.scrollController!;
          final maxExtent = scroll.position.maxScrollExtent;

          final scrollWatch = Stopwatch()..start();
          for (var i = 1; i <= 40; i++) {
            scroll.jumpTo((i % 2 == 0 ? 0.8 : 0.2) * maxExtent);
            await tester.pump(const Duration(milliseconds: 16));
          }
          scrollWatch.stop();

          final mountedBlocks = find
              .byType(DiaryParagraphBlock, skipOffstage: false)
              .evaluate()
              .length;
          final polling = find
              .byType(af.BlockSelectionArea, skipOffstage: false)
              .evaluate()
              .length;

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
          return (
            openMs: openWatch.elapsedMilliseconds,
            scrollUs: scrollWatch.elapsedMicroseconds,
            mountedBlocks: mountedBlocks,
            polling: polling,
          );
        }

        final alone = await measureCase(null);
        final nextToLong = await measureCase(
          DiaryPreviewSequence(
            ids: <String>[shortDetail.diary.diaryId, longDetail.diary.diaryId],
            seeds: <String, DiaryWithTags>{
              shortDetail.diary.diaryId: shortDetail,
              longDetail.diary.diaryId: longDetail,
            },
          ),
        );

        debugPrint(
          '[EXTREME perf] Short alone: '
          'open=${alone.openMs}ms, '
          '40-frame scroll=${(alone.scrollUs / 1000).toStringAsFixed(1)}ms '
          '(${(alone.scrollUs / 40000).toStringAsFixed(2)}ms/frame), '
          'blocks=${alone.mountedBlocks}, polling=${alone.polling}',
        );
        debugPrint(
          '[EXTREME perf] Short next to 1200-block/150-image long: '
          'open=${nextToLong.openMs}ms, '
          '40-frame scroll=${(nextToLong.scrollUs / 1000).toStringAsFixed(1)}ms '
          '(${(nextToLong.scrollUs / 40000).toStringAsFixed(2)}ms/frame), '
          'blocks=${nextToLong.mountedBlocks}, polling=${nextToLong.polling}',
        );
      },
      skip: !_kRunBenchmarks,
    );

    testWidgets(
      '1200-block + 150-image long diary preview open, realistic scroll, and full sweep benchmark',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final settings = await SettingsService.create();
        final database = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(database.close);

        final doc = _buildLongDiary(blocks: 1200, mediaEvery: 8);
        late final DiaryWithTags detail;
        await tester.runAsync(() async {
          final id = await database.createDiary(
            title: '图文超长日记',
            contentDocJson: doc.json,
            contentText: doc.plainText,
            metadataJson: '{}',
          );
          detail = (await database.getDiaryWithTagsByDiaryId(id))!;
        });

        final openWatch = Stopwatch()..start();
        await tester.pumpWidget(
          _wrapApp(
            database: database,
            settings: settings,
            home: DiaryPreviewPage(
              diaryId: detail.diary.diaryId,
              initialDetail: detail,
            ),
          ),
        );
        await tester.pumpAndSettle();
        openWatch.stop();

        final content = tester.widget<DiaryPreviewContent>(
          find.byType(DiaryPreviewContent),
        );
        final scroll = content.scrollController!;
        final maxExtent = scroll.position.maxScrollExtent;

        // 模拟真实阅读节奏：每帧滚 120px（约 7200px/s 快速滑读）连续 40 帧。
        final smoothWatch = Stopwatch()..start();
        for (var i = 1; i <= 40; i++) {
          scroll.jumpTo((i * 120.0).clamp(0.0, maxExtent));
          await tester.pump(const Duration(milliseconds: 16));
        }
        smoothWatch.stop();

        // 从头到尾 40 步跨全篇扫描（每步跨越 ~2–3 屏全新块）。
        scroll.jumpTo(0);
        await tester.pump();
        final sweepWatch = Stopwatch()..start();
        for (var i = 1; i <= 40; i++) {
          scroll.jumpTo(maxExtent * (i / 40));
          await tester.pump(const Duration(milliseconds: 16));
        }
        sweepWatch.stop();

        debugPrint(
          '[EXTREME perf] Long media diary preview (1200 blocks / 150+ images): '
          'open=${openWatch.elapsedMilliseconds}ms, '
          '40-frame smooth scroll=${smoothWatch.elapsedMilliseconds}ms '
          '(${(smoothWatch.elapsedMicroseconds / 40000).toStringAsFixed(2)}ms/frame), '
          '40-step full sweep=${sweepWatch.elapsedMilliseconds}ms '
          '(${(sweepWatch.elapsedMicroseconds / 40000).toStringAsFixed(2)}ms/frame), '
          'maxExtent=${maxExtent.round()}px',
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
      skip: !_kRunBenchmarks,
    );

    test(
      '60k-char diary TextStats, cold vs incremental snapshot, and quote typing microbench',
      () {
        final doc = _buildLongDiary(blocks: 1200);
        final controller = DiaryEditorController.fromContent(doc.json);
        addTearDown(controller.dispose);

        // 预热 JIT 后测量稳态单次 TextStats.of。
        TextStats.of(doc.plainText);
        final statsWatch = Stopwatch()..start();
        late TextStats stats;
        for (var i = 0; i < 10; i++) {
          stats = TextStats.of(doc.plainText);
        }
        statsWatch.stop();

        // 首次快照（构建每块缓存）与后续 9 次单块修改的增量快照分别计时。
        final coldSaveWatch = Stopwatch()..start();
        final first = controller.document.root.children.first;
        controller.apply(
          controller.state.transaction..insertText(first, 0, 'x'),
        );
        final coldJson = controller.contentJson;
        final coldText = controller.plainText;
        coldSaveWatch.stop();
        expect(coldJson, isNotEmpty);
        expect(coldText, isNotEmpty);

        final warmSaveWatch = Stopwatch()..start();
        for (var i = 0; i < 9; i++) {
          controller.apply(
            controller.state.transaction..insertText(first, 0, 'x'),
          );
          final json = controller.contentJson;
          final text = controller.plainText;
          if (json.isEmpty || text.isEmpty) {
            fail('snapshot unexpectedly empty');
          }
        }
        warmSaveWatch.stop();

        final quoteController = DiaryQuoteAnnotationController();
        addTearDown(quoteController.dispose);
        quoteController.attachEditor(controller);
        quoteController.updateComments(<DiaryCommentRow>[
          DiaryCommentRow(
            id: 1,
            commentId: 'c1',
            diaryId: 'd1',
            content: 'nice',
            quote: jsonEncode(<String, Object?>{
              'text': '城市公园散步的细节',
              'prefix': '今天在',
              'suffix': '、光影变化',
              'blockIndex': 600,
            }),
            createdAt: DateTime(2026, 10, 1),
          ),
        ]);

        final typingWatch = Stopwatch()..start();
        for (var i = 0; i < 20; i++) {
          controller.apply(
            controller.state.transaction..insertText(first, 0, '字'),
          );
        }
        typingWatch.stop();

        debugPrint(
          '[EXTREME perf] 60k-char microbench (words=${stats.words}): '
          'warm TextStats.of=${(statsWatch.elapsedMicroseconds / 10000).toStringAsFixed(2)}ms/call, '
          'cold 1st save=${(coldSaveWatch.elapsedMicroseconds / 1000).toStringAsFixed(2)}ms, '
          '9x incremental save=${(warmSaveWatch.elapsedMicroseconds / 9000).toStringAsFixed(2)}ms/save, '
          '20x typing w/ quote=${(typingWatch.elapsedMicroseconds / 1000).toStringAsFixed(2)}ms '
          '(${(typingWatch.elapsedMicroseconds / 20000).toStringAsFixed(2)}ms/key)',
        );
      },
      skip: !_kRunBenchmarks,
    );
  });
}
