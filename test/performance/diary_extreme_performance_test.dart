import 'dart:convert';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/database/content_codec.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_codec.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_quote_annotation_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_scroll_position_capture.dart';
import 'package:node_diary/ui/diaries/models/diary_scroll_position.dart';
import 'package:node_diary/ui/diaries/models/new_diary_draft.dart';
import 'package:node_diary/ui/diaries/pages/diary_preview_page.dart';
import 'package:node_diary/ui/diaries/providers/diary_scroll_position_provider.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_card_media_summary.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_preview_view_data.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_text_appearance.dart';
import 'package:node_diary/ui/diaries/widgets/diary_audio_player.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_paragraph_block.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_sliver_page.dart';
import 'package:node_diary/ui/diaries/widgets/diary_image_thumbnail.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_content.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_overlays.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_view.dart';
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

        // 离屏延迟扫描（scanBody: false）应跳过正文扫描，待正文就绪后自动补全。
        final deferred = DiaryPreviewViewData.resolve(
          base,
          scanBody: false,
          deferStats: true,
        );
        expect(deferred.images, isEmpty);
        expect(deferred.media, DiaryCardMediaSummary.empty);
        expect(deferred.textStats.words, 0);

        final hydrated = DiaryPreviewViewData.resolve(
          base,
          previous: deferred,
          document: liveDoc,
        );
        expect(hydrated.images, first.images);
        expect(hydrated.media.imageCount, first.media.imageCount);
        expect(hydrated.textStats.words, greaterThan(0));
      },
    );

    testWidgets(
      'O(1) center-anchored far jumps, footer/top reveal, anchored capture, and scroll-up to cover work cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final settings = await SettingsService.create();
        final database = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(database.close);

        final longDoc = _buildLongDiary(blocks: 2000);
        late final DiaryWithTags detail;
        await tester.runAsync(() async {
          final id = await database.createDiary(
            title: '双向锚定远距瞬跳测试',
            contentDocJson: longDoc.json,
            contentText: longDoc.plainText,
            metadataJson: '{}',
            cover: '/missing/anchored_cover.jpg',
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

        final content = tester.widget<DiaryPreviewContent>(
          find.byType(DiaryPreviewContent),
        );
        final scroll = content.scrollController!;
        final doc = content.controller!.document;
        final bridge = diarySliverPageBridgeOf(scroll)!;
        expect(bridge.isAnchored, isFalse);

        // 1. O(1) 远距瞬跳到第 1000 块：启用 center 双向锚定、块挂载受控、
        //    捕获锚点不误判为文首、返回顶部按钮显现。
        final okMidFuture = bridge.revealBlockIndex(1000);
        await tester.pumpAndSettle();
        expect(await okMidFuture, isTrue);
        expect(bridge.isAnchored, isTrue);
        expect(scroll.position.minScrollExtent, lessThan(0));
        expect(doc.root.children[1000].key.currentContext, isNotNull);
        expect(
          find
              .byType(DiaryParagraphBlock, skipOffstage: false)
              .evaluate()
              .length,
          lessThan(60),
        );
        final captured = capturePreviewScrollPosition(scroll, doc);
        expect(captured.measurable, isTrue);
        expect(captured.position, isNotNull);
        expect(captured.position!.kind, DiaryScrollAnchorKind.block);
        expect((captured.position!.blockIndex - 1000).abs(), lessThan(20));

        // 2. O(1) 跳到文末页尾。
        final okFooterFuture = bridge.revealFooter();
        await tester.pumpAndSettle();
        expect(await okFooterFuture, isTrue);
        expect(doc.root.children.last.key.currentContext, isNotNull);
        expect(
          find
              .byType(DiaryParagraphBlock, skipOffstage: false)
              .evaluate()
              .length,
          lessThan(60),
        );

        // 3. 回到顶部重置回标准正向布局（anchorIndex == 0，minScrollExtent == 0）。
        final topFuture = bridge.revealTop(duration: Duration.zero);
        await tester.pumpAndSettle();
        await topFuture;
        expect(bridge.isAnchored, isFalse);
        expect(scroll.position.minScrollExtent, 0.0);
        expect(scroll.offset, 0.0);
        expect(find.text('双向锚定远距瞬跳测试'), findsWidgets);

        // 4. 边界路径：锚定在第 150 块后向上滚回带封面的页头，不应触发反向 sliver 异常；
        //    再从深处（block #1200）跨回首部阈值内但超首屏的第 80 块也应精准命中。
        final okNearFuture = bridge.reanchorTo(150);
        await tester.pumpAndSettle();
        expect(await okNearFuture, isTrue);
        expect(bridge.isAnchored, isTrue);
        scroll.jumpTo(scroll.position.minScrollExtent);
        await tester.pumpAndSettle();
        expect(find.text('双向锚定远距瞬跳测试'), findsWidgets);
        expect(tester.takeException(), isNull);

        final okDeepFuture = bridge.reanchorTo(1200);
        await tester.pumpAndSettle();
        expect(await okDeepFuture, isTrue);
        final okHeadBufferFuture = bridge.reanchorTo(80);
        await tester.pumpAndSettle();
        expect(await okHeadBufferFuture, isTrue);
        expect(bridge.isAnchored, isFalse);
        expect(doc.root.children[80].key.currentContext, isNotNull);

        // 回到顶部入口函数（带动画收尾）也能从重锚态正确复位。
        final okBackFuture = bridge.reanchorTo(1200);
        await tester.pumpAndSettle();
        expect(await okBackFuture, isTrue);
        scrollDiaryPreviewToTop(
          tester.element(find.byType(DiaryPreviewContent)),
          scroll,
        );
        await tester.pumpAndSettle();
        expect(bridge.isAnchored, isFalse);
        expect(scroll.offset, closeTo(0.0, 1.0));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'offscreen huge pager neighbor (>128KB) with saved bottom scroll memory defers decode & restore until swiped into view',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final settings = await SettingsService.create();
        final database = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(database.close);

        final shortDoc = _buildShortDiary();
        final hugeDoc = _buildLongDiary(blocks: 1600);
        expect(
          hugeDoc.json.length,
          greaterThan(DiaryPreviewView.kOffscreenDeferContentBytes),
        );

        late final DiaryWithTags shortDetail;
        late final DiaryWithTags hugeDetail;
        await tester.runAsync(() async {
          final shortId = await database.createDiary(
            title: '短日记主视角',
            contentDocJson: shortDoc.json,
            contentText: shortDoc.plainText,
            metadataJson: '{}',
            createdAtOverride: DateTime(2026, 10, 2, 9),
          );
          final hugeId = await database.createDiary(
            title: '超长邻页含底端记忆',
            contentDocJson: hugeDoc.json,
            contentText: hugeDoc.plainText,
            metadataJson: '{}',
            createdAtOverride: DateTime(2026, 10, 1, 9),
          );
          shortDetail = (await database.getDiaryWithTagsByDiaryId(shortId))!;
          hugeDetail = (await database.getDiaryWithTagsByDiaryId(hugeId))!;
        });

        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(database),
            settingsServiceProvider.overrideWith((ref) async => settings),
          ],
        );
        addTearDown(container.dispose);

        // 预先为超长邻页写入文末第 1550 块的阅读记忆。
        final store = container.read(diaryScrollMemoryProvider);
        store.record(
          hugeDetail.diary.diaryId,
          DiaryScrollPosition.block(blockIndex: 1550, offset: 8),
          writer: Object(),
        );

        final sequence = DiaryPreviewSequence(
          ids: <String>[shortDetail.diary.diaryId, hugeDetail.diary.diaryId],
          seeds: <String, DiaryWithTags>{
            shortDetail.diary.diaryId: shortDetail,
            hugeDetail.diary.diaryId: hugeDetail,
          },
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: expressiveTestTheme(Brightness.light),
              locale: const Locale('zh'),
              localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                ...AppLocalizations.localizationsDelegates,
                af.AppFlowyEditorLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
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
                      child: const Text('进入翻页器'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('进入翻页器'));
        await tester.pumpAndSettle();

        // 还在读短日记时：离屏的超长邻页必须延迟解码（controller == null），且不破坏原记忆。
        final contentsBeforeSwipe = tester
            .widgetList<DiaryPreviewContent>(
              find.byType(DiaryPreviewContent, skipOffstage: false),
            )
            .toList();
        final hugeBefore = contentsBeforeSwipe.firstWhere(
          (c) => c.detail.diary.diaryId == hugeDetail.diary.diaryId,
        );
        expect(hugeBefore.controller, isNull);
        expect(store.positionOf(hugeDetail.diary.diaryId)?.blockIndex, 1550);

        // 滑到超长邻页：立即绑定控制器并以 O(1) 中心锚定恢复到第 1550 块附近。
        await tester.fling(find.byType(PageView), const Offset(-350, 0), 1200);
        await tester.pumpAndSettle();

        final contentsAfterSwipe = tester
            .widgetList<DiaryPreviewContent>(
              find.byType(DiaryPreviewContent, skipOffstage: false),
            )
            .toList();
        final hugeAfter = contentsAfterSwipe.firstWhere(
          (c) => c.detail.diary.diaryId == hugeDetail.diary.diaryId,
        );
        expect(hugeAfter.controller, isNotNull);
        final bridge = diarySliverPageBridgeOf(hugeAfter.scrollController!)!;
        expect(bridge.isAnchored, isTrue);
        expect(
          hugeAfter.controller!.document.root.children[1550].key.currentContext,
          isNotNull,
        );
        expect(
          find
              .byType(DiaryParagraphBlock, skipOffstage: false)
              .evaluate()
              .length,
          lessThan(70),
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'zero-copy decodeDiaryContentToDocument parity & background Isolate decode pipeline end-to-end',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        // 1. 零拷贝解码对全部历史格式与隐藏子块提升保持完全一致。
        final rich = _buildRichMixedDiary();
        final richDoc = decodeDiaryContentToDocument(rich.json);
        expect(
          jsonDecode(encodeDiaryDocumentToJson(richDoc)),
          jsonDecode(rich.json),
        );
        expect(extractPlainTextFromDiaryDocument(richDoc), rich.plainText);

        final hiddenQuoteJson = jsonEncode(<String, Object?>{
          'document': <String, Object?>{
            'type': 'page',
            'children': <Map<String, Object?>>[
              <String, Object?>{
                'type': kDiaryBlockQuote,
                'data': <String, Object?>{
                  'delta': <Map<String, Object?>>[
                    <String, Object?>{'insert': '外层引用'},
                  ],
                },
                'children': <Map<String, Object?>>[
                  <String, Object?>{
                    'type': kDiaryBlockParagraph,
                    'data': <String, Object?>{
                      'delta': <Map<String, Object?>>[
                        <String, Object?>{'insert': '被提升的子段'},
                      ],
                    },
                  },
                ],
              },
            ],
          },
        });
        final liftedDoc = decodeDiaryContentToDocument(hiddenQuoteJson);
        expect(liftedDoc.root.children.length, 2);
        expect(extractPlainTextFromDiaryDocument(liftedDoc), '外层引用\n被提升的子段');

        final legacyQuillJson = jsonEncode(<Map<String, Object?>>[
          <String, Object?>{'insert': '旧版 Quill 正文\n'},
        ]);
        expect(
          extractPlainTextFromDiaryDocument(
            decodeDiaryContentToDocument(legacyQuillJson),
          ),
          '旧版 Quill 正文',
        );
        expect(
          extractPlainTextFromDiaryDocument(
            decodeDiaryContentToDocument('纯文本第一行\n第二行'),
          ),
          '纯文本第一行\n第二行',
        );
        expect(decodeDiaryContentToDocument('').root.children.length, 1);

        // 2. 真实 Isolate.run 后台解码与预览页异步装配 + O(1) 滚动恢复端到端验证。
        final bigDoc = _buildLongDiary(blocks: 2600);
        expect(bigDoc.json.length, greaterThan(kBackgroundDecodeContentBytes));
        late final Map<String, dynamic> bgPrepared;
        await tester.runAsync(() async {
          bgPrepared = await decodeDiaryBlocksForDocumentInBackground(
            bigDoc.json,
          );
        });
        final bgDoc = diaryDocumentFromPreparedBlocks(bgPrepared);
        expect(bgDoc.root.children.length, 2600);
        bgDoc.dispose();

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final settings = await SettingsService.create();
        final database = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(database.close);

        late final DiaryWithTags detail;
        await tester.runAsync(() async {
          final id = await database.createDiary(
            title: '后台 Isolate 解码测试',
            contentDocJson: bigDoc.json,
            contentText: bigDoc.plainText,
            metadataJson: '{}',
          );
          detail = (await database.getDiaryWithTagsByDiaryId(id))!;
        });

        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(database),
            settingsServiceProvider.overrideWith((ref) async => settings),
          ],
        );
        addTearDown(container.dispose);
        container
            .read(diaryScrollMemoryProvider)
            .record(
              detail.diary.diaryId,
              DiaryScrollPosition.block(blockIndex: 1800, offset: 0),
              writer: Object(),
            );

        DiaryPreviewView.debugForceBackgroundDecode = true;
        addTearDown(() => DiaryPreviewView.debugForceBackgroundDecode = null);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: expressiveTestTheme(Brightness.light),
              locale: const Locale('zh'),
              localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                ...AppLocalizations.localizationsDelegates,
                af.AppFlowyEditorLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: DiaryPreviewPage(
                diaryId: detail.diary.diaryId,
                initialDetail: detail,
              ),
            ),
          ),
        );
        await tester.pump();
        // 首帧即画出标题，尚未阻塞等待 Isolate 返回。
        expect(find.text('后台 Isolate 解码测试'), findsWidgets);

        // 等待后台 Isolate 解码完成并排帧收敛。
        for (var i = 0; i < 200; i++) {
          final preview = tester.widget<DiaryPreviewContent>(
            find.byType(DiaryPreviewContent),
          );
          if (preview.controller != null) break;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        final loaded = tester.widget<DiaryPreviewContent>(
          find.byType(DiaryPreviewContent),
        );
        expect(loaded.controller, isNotNull);
        final bridge = diarySliverPageBridgeOf(loaded.scrollController!)!;
        expect(bridge.isAnchored, isTrue);
        expect(
          loaded.controller!.document.root.children[1800].key.currentContext,
          isNotNull,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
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

    testWidgets(
      '1,000,000-char (16,000 blocks) preview O(1) far jumps, decode, and cross-diary pager w/ bottom memory benchmark',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final settings = await SettingsService.create();
        final database = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(database.close);

        // 构造真实 100 万字以上日记（16,000 块，约 1.16M 字符 / 1.93 MiB JSON）。
        final children = <Map<String, Object?>>[];
        final plain = StringBuffer();
        for (var i = 0; i < 16000; i++) {
          if (i % 40 == 0) {
            final heading = '第 ${i ~/ 40 + 1} 章 百万字长文章节标题';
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
                '第 $i 段百万字压测正文内容，记录日常观察、读书摘录、思考推演与旅行见闻，用于评估一百万文字体量下的真实解码、首屏打开、远距瞬跳与邻页隔离性能。';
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
        final millionJson = jsonEncode(<String, Object?>{
          'document': <String, Object?>{'type': 'page', 'children': children},
        });
        final millionPlain = plain.toString().trimRight();
        final shortDoc = _buildShortDiary();

        // 1. 测量同步零拷贝解码 vs 后台 Isolate 解码 + 主线程装配。
        final syncDecodeWatch = Stopwatch()..start();
        final syncDoc = decodeDiaryContentToDocument(millionJson);
        syncDecodeWatch.stop();
        syncDoc.dispose();

        late Map<String, dynamic> bgPrepared;
        final bgIsolateWatch = Stopwatch()..start();
        await tester.runAsync(() async {
          bgPrepared = await decodeDiaryBlocksForDocumentInBackground(
            millionJson,
          );
        });
        bgIsolateWatch.stop();
        final mainAssembleWatch = Stopwatch()..start();
        final assembledDoc = diaryDocumentFromPreparedBlocks(bgPrepared);
        mainAssembleWatch.stop();
        assembledDoc.dispose();

        late final DiaryWithTags millionDetail;
        late final DiaryWithTags shortDetail;
        await tester.runAsync(() async {
          final mId = await database.createDiary(
            title: '百万字日记',
            contentDocJson: millionJson,
            contentText: millionPlain,
            metadataJson: '{}',
            createdAtOverride: DateTime(2026, 10, 1, 9),
          );
          final sId = await database.createDiary(
            title: '短日记',
            contentDocJson: shortDoc.json,
            contentText: shortDoc.plainText,
            metadataJson: '{}',
            createdAtOverride: DateTime(2026, 10, 2, 9),
          );
          millionDetail = (await database.getDiaryWithTagsByDiaryId(mId))!;
          shortDetail = (await database.getDiaryWithTagsByDiaryId(sId))!;
        });

        // 2. 100 万字预览页打开 + O(1) 远距瞬跳 + 稳态滚动。
        final openWatch = Stopwatch()..start();
        await tester.pumpWidget(
          _wrapApp(
            database: database,
            settings: settings,
            home: DiaryPreviewPage(
              diaryId: millionDetail.diary.diaryId,
              initialDetail: millionDetail,
            ),
          ),
        );
        await tester.pumpAndSettle();
        openWatch.stop();

        final content = tester.widget<DiaryPreviewContent>(
          find.byType(DiaryPreviewContent),
        );
        final scroll = content.scrollController!;
        final bridge = diarySliverPageBridgeOf(scroll)!;

        final jumpMidWatch = Stopwatch()..start();
        final jumpMidFuture = bridge.revealBlockIndex(8000);
        await tester.pumpAndSettle();
        expect(await jumpMidFuture, isTrue);
        jumpMidWatch.stop();

        final midScrollWatch = Stopwatch()..start();
        for (var i = 0; i < 40; i++) {
          scroll.jumpTo(
            (scroll.offset + 120).clamp(
              scroll.position.minScrollExtent,
              scroll.position.maxScrollExtent,
            ),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        midScrollWatch.stop();

        final jumpEndWatch = Stopwatch()..start();
        final jumpEndFuture = bridge.revealBlockIndex(15980);
        await tester.pumpAndSettle();
        expect(await jumpEndFuture, isTrue);
        jumpEndWatch.stop();

        final footerWatch = Stopwatch()..start();
        final footerFuture = bridge.revealFooter();
        await tester.pumpAndSettle();
        expect(await footerFuture, isTrue);
        footerWatch.stop();

        final topWatch = Stopwatch()..start();
        final topFuture = bridge.revealTop(duration: Duration.zero);
        await tester.pumpAndSettle();
        await topFuture;
        topWatch.stop();

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        // 3. 跨日记最坏场景：短日记紧邻带文末记忆（block 15981）的百万字邻页。
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(database),
            settingsServiceProvider.overrideWith((ref) async => settings),
          ],
        );
        addTearDown(container.dispose);
        container
            .read(diaryScrollMemoryProvider)
            .record(
              millionDetail.diary.diaryId,
              DiaryScrollPosition.block(blockIndex: 15981, offset: 0),
              writer: Object(),
            );
        final sequence = DiaryPreviewSequence(
          ids: <String>[shortDetail.diary.diaryId, millionDetail.diary.diaryId],
          seeds: <String, DiaryWithTags>{
            shortDetail.diary.diaryId: shortDetail,
            millionDetail.diary.diaryId: millionDetail,
          },
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: expressiveTestTheme(Brightness.light),
              locale: const Locale('zh'),
              localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                ...AppLocalizations.localizationsDelegates,
                af.AppFlowyEditorLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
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
          ),
        );
        await tester.pumpAndSettle();

        final pagerOpenWatch = Stopwatch()..start();
        await tester.tap(find.text('打开'));
        await tester.pumpAndSettle();
        pagerOpenWatch.stop();

        final shortContent = tester
            .widgetList<DiaryPreviewContent>(
              find.byType(DiaryPreviewContent, skipOffstage: false),
            )
            .firstWhere(
              (c) => c.detail.diary.diaryId == shortDetail.diary.diaryId,
            );
        final shortScroll = shortContent.scrollController!;
        final shortScrollWatch = Stopwatch()..start();
        for (var i = 1; i <= 40; i++) {
          shortScroll.jumpTo(
            (i % 2 == 0 ? 0.8 : 0.2) * shortScroll.position.maxScrollExtent,
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        shortScrollWatch.stop();

        // 滑入百万字邻页并完成 O(1) 恢复到 block #15981。
        final swipeWatch = Stopwatch()..start();
        await tester.fling(find.byType(PageView), const Offset(-350, 0), 1200);
        await tester.pumpAndSettle();
        swipeWatch.stop();

        debugPrint(
          '[1M perf] chars=${millionPlain.length}, jsonMiB=${(millionJson.length / (1024 * 1024)).toStringAsFixed(2)}: '
          'syncDecode=${syncDecodeWatch.elapsedMilliseconds}ms, '
          'bgIsolate=${bgIsolateWatch.elapsedMilliseconds}ms + mainAssemble=${mainAssembleWatch.elapsedMilliseconds}ms | '
          '1M open=${openWatch.elapsedMilliseconds}ms, '
          'jump(0->8000)=${jumpMidWatch.elapsedMilliseconds}ms, '
          'mid40Scroll=${(midScrollWatch.elapsedMicroseconds / 40000).toStringAsFixed(2)}ms/frame, '
          'jump(8000->15980)=${jumpEndWatch.elapsedMilliseconds}ms, '
          'footer=${footerWatch.elapsedMilliseconds}ms, '
          'top=${topWatch.elapsedMilliseconds}ms | '
          'shortNextTo1M(w/bottomMemory) open=${pagerOpenWatch.elapsedMilliseconds}ms, '
          'short40Scroll=${(shortScrollWatch.elapsedMicroseconds / 40000).toStringAsFixed(2)}ms/frame, '
          'swipeTo1M+restore(15981)=${swipeWatch.elapsedMilliseconds}ms',
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
      skip: !_kRunBenchmarks,
    );
  });
}
