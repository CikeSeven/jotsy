import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_codec.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_table.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_walk.dart';
import 'package:node_diary/core/database/mind_map/mind_map_blocks.dart';
import 'package:node_diary/core/database/mind_map/mind_map_document.dart';
import 'package:node_diary/core/database/mind_map/mind_map_image.dart';
import 'package:node_diary/core/database/mind_map/mind_map_ops.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_markdown_source.dart';
import 'package:node_diary/ui/diaries/controllers/diary_source_scroll_sync.dart';

void main() {
  final l10nEn = lookupAppLocalizations(const Locale('en'));
  final l10nZh = lookupAppLocalizations(const Locale('zh'));

  Map<String, Object?> sampleRichDocument() => <String, Object?>{
    kDiaryBlocksDocumentKey: <String, Object?>{
      kDiaryBlockTypeKey: kDiaryBlockPage,
      kDiaryBlockChildrenKey: <Map<String, Object?>>[
        <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockHeading,
          kDiaryBlockDataKey: <String, Object?>{
            kDiaryBlockLevelKey: 2,
            kDiaryBlockDeltaKey: <Map<String, Object?>>[
              <String, Object?>{'insert': 'Morning Notes'},
            ],
          },
        },
        <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockParagraph,
          kDiaryBlockDataKey: <String, Object?>{
            kDiaryBlockDeltaKey: <Map<String, Object?>>[
              <String, Object?>{'insert': 'Plain '},
              <String, Object?>{
                'insert': 'bold',
                'attributes': <String, Object?>{kDiaryInlineBold: true},
              },
              <String, Object?>{'insert': ' and '},
              <String, Object?>{
                'insert': 'code',
                'attributes': <String, Object?>{kDiaryInlineCode: true},
              },
              <String, Object?>{'insert': ' '},
              <String, Object?>{
                'insert': 'link',
                'attributes': <String, Object?>{
                  kDiaryInlineHref: 'https://example.com',
                },
              },
            ],
            kDiaryBlockAlignKey: kDiaryAlignCenter,
          },
        },
        <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockImage,
          kDiaryBlockDataKey: <String, Object?>{
            kDiaryBlockUrlKey: '/managed/media/photo_1.jpg',
            'width': 320,
            kDiaryImageThumbnailKey: true,
          },
        },
        <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockTodoList,
          kDiaryBlockDataKey: <String, Object?>{
            kDiaryBlockCheckedKey: false,
            kDiaryBlockDeltaKey: <Map<String, Object?>>[
              <String, Object?>{'insert': 'Buy milk'},
            ],
          },
          kDiaryBlockChildrenKey: <Map<String, Object?>>[
            <String, Object?>{
              kDiaryBlockTypeKey: kDiaryBlockParagraph,
              kDiaryBlockDataKey: <String, Object?>{
                kDiaryBlockDeltaKey: <Map<String, Object?>>[
                  <String, Object?>{'insert': 'Oat milk'},
                ],
              },
            },
          ],
        },
        <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockCallout,
          kDiaryBlockDataKey: <String, Object?>{
            kDiaryCalloutIconKey: '💡',
            kDiaryCalloutToneKey: kDiaryCalloutToneYellow,
            kDiaryBlockDeltaKey: <Map<String, Object?>>[
              <String, Object?>{'insert': 'Remember to stretch'},
            ],
          },
        },
        <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockCode,
          kDiaryBlockDataKey: <String, Object?>{
            kDiaryBlockLanguageKey: 'dart',
            kDiaryBlockDeltaKey: <Map<String, Object?>>[
              <String, Object?>{'insert': 'void main() {}'},
            ],
          },
        },
        <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockAudio,
          kDiaryBlockDataKey: <String, Object?>{
            'path': '/managed/audio/clip.m4a',
            'durationMs': 4200,
            'name': 'Sea Breeze',
          },
        },
        <String, Object?>{kDiaryBlockTypeKey: kDiaryBlockDivider},
      ],
    },
  };

  group('DiaryMarkdownSourceSession', () {
    test('round-trips a rich document untouched with changed == false', () {
      final doc = sampleRichDocument();
      final session = DiaryMarkdownSourceSession.fromDocument(doc, l10nEn);

      expect(session.initialText, contains('## Morning Notes'));
      expect(
        session.initialText,
        contains(
          'Plain **bold** and `code` [link](https://example.com) {align=center}',
        ),
      );
      expect(session.initialText, contains('![Photo 1](media/photo_1.jpg)'));
      expect(session.initialText, contains('- [ ] Buy milk'));
      expect(session.initialText, contains('  Oat milk'));
      expect(
        session.initialText,
        contains('> [!WARNING]\n> Remember to stretch {icon=💡}'),
      );
      expect(session.initialText, contains('```dart\nvoid main() {}\n```'));
      expect(
        session.initialText,
        contains('[Audio 1: Sea Breeze](media/clip.m4a)'),
      );
      expect(session.initialText, contains('---'));
      expect(
        session.marks,
        containsAll(<String>[
          '![Photo 1](media/photo_1.jpg)',
          '[Audio 1: Sea Breeze](media/clip.m4a)',
        ]),
      );

      final result = session.apply(session.initialText);
      expect(result.changed, isFalse);
      expect(identical(result.document, doc), isTrue);
    });

    test('edits Markdown syntax while preserving untouched media blocks', () {
      final doc = sampleRichDocument();
      final session = DiaryMarkdownSourceSession.fromDocument(doc, l10nZh);

      expect(session.initialText, contains('![图片 1](media/photo_1.jpg)'));
      expect(
        session.initialText,
        contains('[录音 1: Sea Breeze](media/clip.m4a)'),
      );

      final edited = session.initialText
          .replaceFirst('## Morning Notes', '# Evening Notes')
          .replaceFirst('- [ ] Buy milk', '- [x] Buy milk');
      final result = session.apply(edited);

      expect(result.changed, isTrue);
      final children = diaryBlockChildren(diaryBlocksRoot(result.document)!);
      expect(children[0][kDiaryBlockTypeKey], kDiaryBlockHeading);
      expect(diaryBlockData(children[0])[kDiaryBlockLevelKey], 1);
      expect(diaryBlockText(children[0]), 'Evening Notes');

      // 图片与录音块连同其自定义字段（宽度、缩略图、路径、时长）原样保留。
      expect(children[2][kDiaryBlockTypeKey], kDiaryBlockImage);
      expect(
        diaryBlockData(children[2])[kDiaryBlockUrlKey],
        '/managed/media/photo_1.jpg',
      );
      expect(diaryBlockData(children[2])[kDiaryImageThumbnailKey], isTrue);
      expect(diaryBlockData(children[2])['width'], 320);

      expect(children[3][kDiaryBlockTypeKey], kDiaryBlockTodoList);
      expect(diaryBlockData(children[3])[kDiaryBlockCheckedKey], isTrue);
      expect(
        diaryBlockText(diaryBlockChildren(children[3]).single),
        'Oat milk',
      );

      expect(children[6][kDiaryBlockTypeKey], kDiaryBlockAudio);
      expect(diaryBlockData(children[6])['path'], '/managed/audio/clip.m4a');
    });

    test('moves and deletes media blocks via their placeholder lines', () {
      final doc = sampleRichDocument();
      final session = DiaryMarkdownSourceSession.fromDocument(doc, l10nEn);
      final lines = session.initialText.split('\n')
        ..remove('![Photo 1](media/photo_1.jpg)')
        ..remove('[Audio 1: Sea Breeze](media/clip.m4a)')
        ..insert(0, '![Photo 1](media/photo_1.jpg)');

      final result = session.apply(lines.join('\n'));
      expect(result.changed, isTrue);
      final children = diaryBlockChildren(diaryBlocksRoot(result.document)!);
      expect(children.first[kDiaryBlockTypeKey], kDiaryBlockImage);
      expect(
        diaryBlockData(children.first)[kDiaryBlockUrlKey],
        '/managed/media/photo_1.jpg',
      );
      expect(
        children.where((node) => node[kDiaryBlockTypeKey] == kDiaryBlockAudio),
        isEmpty,
      );
    });

    test(
      'keeps unknown brackets, non-remote images, and oversized tables safely',
      () {
        final empty = diaryBlocksFromPlainText('');
        final session = DiaryMarkdownSourceSession.fromDocument(empty, l10nEn);

        final cols = kDiaryTableMaxCols + 1;
        final header =
            '| ${List<String>.generate(cols, (i) => 'C$i').join(' | ')} |';
        final sep = '| ${List<String>.filled(cols, '---').join(' | ')} |';
        final row =
            '| ${List<String>.generate(cols, (i) => 'V$i').join(' | ')} |';
        final markdown = <String>[
          '[Photo 99] not a real photo',
          '![local](relative/image.png)',
          '![remote](https://example.com/pic.png)',
          'See ![inline](https://example.com/a.png) here',
          '[bad](javascript:alert(1)) and [ok](https://example.com)',
          header,
          sep,
          row,
        ].join('\n');

        final result = session.apply(markdown);
        expect(result.changed, isTrue);
        final children = diaryBlockChildren(diaryBlocksRoot(result.document)!);

        expect(diaryBlockText(children[0]), '[Photo 99] not a real photo');
        expect(diaryBlockText(children[1]), '![local](relative/image.png)');
        expect(children[2][kDiaryBlockTypeKey], kDiaryBlockImage);
        expect(
          diaryBlockData(children[2])[kDiaryBlockUrlKey],
          'https://example.com/pic.png',
        );
        expect(
          diaryBlockText(children[3]),
          'See ![inline](https://example.com/a.png) here',
        );

        // 非法协议链接去掉 href 保留文字，https 链接保留。
        final linkDelta = diaryBlockDelta(children[4]);
        expect(diaryBlockText(children[4]), 'bad and ok');
        expect(
          linkDelta.any(
            (op) =>
                (op['attributes'] as Map?)?[kDiaryInlineHref] ==
                'javascript:alert(1)',
          ),
          isFalse,
        );
        expect(
          linkDelta.any(
            (op) =>
                (op['attributes'] as Map?)?[kDiaryInlineHref] ==
                'https://example.com',
          ),
          isTrue,
        );

        // 超过 12 列的表格经统一整理展开为段落，不丢单元格文字。
        expect(
          children.any((node) => node[kDiaryBlockTypeKey] == kDiaryBlockTable),
          isFalse,
        );
        final plain = diaryBlocksPlainText(result.document);
        expect(plain, contains('C0'));
        expect(plain, contains('V${cols - 1}'));
      },
    );

    test('treats renumbered ordered list items as unchanged', () {
      final doc = <String, Object?>{
        kDiaryBlocksDocumentKey: <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockPage,
          kDiaryBlockChildrenKey: <Map<String, Object?>>[
            <String, Object?>{
              kDiaryBlockTypeKey: kDiaryBlockNumberedList,
              kDiaryBlockDataKey: <String, Object?>{
                kDiaryBlockDeltaKey: <Map<String, Object?>>[
                  <String, Object?>{'insert': 'First'},
                ],
              },
            },
            <String, Object?>{
              kDiaryBlockTypeKey: kDiaryBlockNumberedList,
              kDiaryBlockDataKey: <String, Object?>{
                kDiaryBlockDeltaKey: <Map<String, Object?>>[
                  <String, Object?>{'insert': 'Second'},
                ],
              },
            },
          ],
        },
      };
      final session = DiaryMarkdownSourceSession.fromDocument(doc, l10nEn);
      expect(session.initialText, '1. First\n2. Second');

      final result = session.apply('1. First\n9. Second');
      expect(result.changed, isFalse);
    });

    test('unclosed code fence stops before existing media placeholders', () {
      final doc = sampleRichDocument();
      final session = DiaryMarkdownSourceSession.fromDocument(doc, l10nEn);

      // 在已有图片与音频之前刚敲下未闭合的代码围栏。
      final edited = '```dart\nfinal draft = 1;\n${session.initialText}';
      final result = session.apply(edited);
      expect(result.changed, isTrue);

      final children = diaryBlockChildren(diaryBlocksRoot(result.document)!);
      expect(children.first[kDiaryBlockTypeKey], kDiaryBlockCode);
      expect(diaryBlockText(children.first), contains('final draft = 1;'));
      expect(
        diaryBlockText(children.first),
        isNot(contains('![Photo 1](media/photo_1.jpg)')),
      );

      // 原图片块与原音频块均被保留，没有被未闭合围栏吞成纯文本。
      final images = children
          .where((node) => node[kDiaryBlockTypeKey] == kDiaryBlockImage)
          .toList();
      final audios = children
          .where((node) => node[kDiaryBlockTypeKey] == kDiaryBlockAudio)
          .toList();
      expect(images, hasLength(1));
      expect(
        diaryBlockData(images.single)[kDiaryBlockUrlKey],
        '/managed/media/photo_1.jpg',
      );
      expect(audios, hasLength(1));
      expect(diaryBlockData(audios.single)['path'], '/managed/audio/clip.m4a');
    });

    test(
      'assigns distinct placeholders to two image blocks sharing a path',
      () {
        final doc = <String, Object?>{
          kDiaryBlocksDocumentKey: <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockPage,
            kDiaryBlockChildrenKey: <Map<String, Object?>>[
              <String, Object?>{
                kDiaryBlockTypeKey: kDiaryBlockImage,
                kDiaryBlockDataKey: <String, Object?>{
                  kDiaryBlockUrlKey: '/managed/media/same.jpg',
                  'width': 123,
                },
              },
              <String, Object?>{
                kDiaryBlockTypeKey: kDiaryBlockImage,
                kDiaryBlockDataKey: <String, Object?>{
                  kDiaryBlockUrlKey: '/managed/media/same.jpg',
                  'width': 456,
                },
              },
            ],
          },
        };
        final session = DiaryMarkdownSourceSession.fromDocument(doc, l10nEn);
        expect(
          session.initialText,
          '![Photo 1](media/same.jpg)\n![Photo 2](media/same.jpg)',
        );

        // 把第一条移到末尾：宽 456 的块在前、宽 123 的块在后。
        final swapped = session.apply(
          '![Photo 2](media/same.jpg)\n![Photo 1](media/same.jpg)',
        );
        expect(swapped.changed, isTrue);
        final children = diaryBlockChildren(diaryBlocksRoot(swapped.document)!);
        expect(children, hasLength(2));
        expect(diaryBlockData(children[0])['width'], 456);
        expect(diaryBlockData(children[1])['width'], 123);
      },
    );

    test('retains extra body cells beyond header column count', () {
      final empty = diaryBlocksFromPlainText('');
      final session = DiaryMarkdownSourceSession.fromDocument(empty, l10nEn);

      final result = session.apply('| Header |\n| --- |\n| Left | Right |');
      expect(result.changed, isTrue);

      // 异常表格经 normalizeDiaryTable 展开为段落，所有单元格文字完整保留。
      final children = diaryBlockChildren(diaryBlocksRoot(result.document)!);
      expect(
        children.any((node) => node[kDiaryBlockTypeKey] == kDiaryBlockTable),
        isFalse,
      );
      final plain = diaryBlocksPlainText(result.document);
      expect(plain, contains('Header'));
      expect(plain, contains('Left'));
      expect(plain, contains('Right'));
    });

    test('preserves raw image syntax inside table cells', () {
      final empty = diaryBlocksFromPlainText('');
      final session = DiaryMarkdownSourceSession.fromDocument(empty, l10nEn);

      final result = session.apply(
        '| Name | Preview |\n'
        '| --- | --- |\n'
        '| A | ![alt](file.jpg) and `![code](x.png)` |',
      );
      expect(result.changed, isTrue);

      final children = diaryBlockChildren(diaryBlocksRoot(result.document)!);
      expect(children.single[kDiaryBlockTypeKey], kDiaryBlockTable);
      final plain = diaryBlocksPlainText(result.document);
      expect(plain, contains('![alt](file.jpg)'));
      expect(plain, contains('![code](x.png)'));
    });

    test(
      'keeps CRLF code blocks untouched when unedited or edited elsewhere',
      () {
        final doc = <String, Object?>{
          kDiaryBlocksDocumentKey: <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockPage,
            kDiaryBlockChildrenKey: <Map<String, Object?>>[
              <String, Object?>{
                kDiaryBlockTypeKey: kDiaryBlockParagraph,
                kDiaryBlockDataKey: <String, Object?>{
                  kDiaryBlockDeltaKey: <Map<String, Object?>>[
                    <String, Object?>{'insert': 'Intro'},
                  ],
                },
              },
              <String, Object?>{
                kDiaryBlockTypeKey: kDiaryBlockCode,
                kDiaryBlockDataKey: <String, Object?>{
                  kDiaryBlockLanguageKey: 'dart',
                  kDiaryBlockDeltaKey: <Map<String, Object?>>[
                    <String, Object?>{'insert': 'line1\r\nline2'},
                  ],
                },
              },
            ],
          },
        };
        final session = DiaryMarkdownSourceSession.fromDocument(doc, l10nEn);
        expect(session.initialText, isNot(contains('\r')));

        // 直接往返必须零写回。
        final untouched = session.apply(session.initialText);
        expect(untouched.changed, isFalse);
        expect(identical(untouched.document, doc), isTrue);

        // 只改另一段文字时，未改动的代码块仍保留原 CRLF。
        final otherEdited = session.apply(
          session.initialText.replaceFirst('Intro', 'Updated intro'),
        );
        expect(otherEdited.changed, isTrue);
        final children = diaryBlockChildren(
          diaryBlocksRoot(otherEdited.document)!,
        );
        expect(diaryBlockText(children[1]), 'line1\r\nline2');
      },
    );

    test('applies defaultMediaThumbnail only to newly added remote images', () {
      final doc = <String, Object?>{
        kDiaryBlocksDocumentKey: <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockPage,
          kDiaryBlockChildrenKey: <Map<String, Object?>>[
            <String, Object?>{
              kDiaryBlockTypeKey: kDiaryBlockImage,
              kDiaryBlockDataKey: <String, Object?>{
                kDiaryBlockUrlKey: '/managed/media/existing.jpg',
              },
            },
          ],
        },
      };
      final session = DiaryMarkdownSourceSession.fromDocument(doc, l10nEn);
      const edited =
          '![Photo 1](media/existing.jpg)\n![remote](https://example.com/new.png)';

      final thumbOn = session.apply(edited, defaultMediaThumbnail: true);
      final onNodes = diaryBlockChildren(diaryBlocksRoot(thumbOn.document)!);
      // 已有图片保留原状态（非小图）；新写远程图片按设置设为小图。
      expect(diaryBlockData(onNodes[0])[kDiaryImageThumbnailKey], isNull);
      expect(diaryBlockData(onNodes[1])[kDiaryImageThumbnailKey], isTrue);

      final thumbOff = session.apply(edited, defaultMediaThumbnail: false);
      final offNodes = diaryBlockChildren(diaryBlocksRoot(thumbOff.document)!);
      expect(diaryBlockData(offNodes[1])[kDiaryImageThumbnailKey], isNull);
    });
  });

  group('DiaryEditorController.replaceDocument', () {
    test('replaces document in one undoable transaction', () {
      final initial = sampleRichDocument();
      final controller = DiaryEditorController(
        document: diaryEditorDocument(jsonEncode(initial)),
      );
      addTearDown(controller.dispose);

      final beforeJson = controller.contentJson;
      final session = DiaryMarkdownSourceSession.fromDocument(
        controller.document.toJson(),
        l10nEn,
      );
      final applied = session.apply('# Replaced\n**Bold line**');
      expect(applied.changed, isTrue);

      controller.replaceDocument(applied.document, recordUndo: true);
      expect(controller.plainText, 'Replaced\nBold line');
      expect(controller.hasUndo, isTrue);

      controller.undo();
      expect(controller.contentJson, beforeJson);
      expect(controller.hasRedo, isTrue);

      controller.redo();
      expect(controller.plainText, 'Replaced\nBold line');
    });
  });

  group('DiaryMarkdownSourceSession offset & scroll mapping', () {
    test('maps block paths and source offsets symmetrically across nested '
        'blocks, headings and code blocks', () {
      final doc = <String, Object?>{
        kDiaryBlocksDocumentKey: <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockPage,
          kDiaryBlockChildrenKey: <Map<String, Object?>>[
            <String, Object?>{
              kDiaryBlockTypeKey: kDiaryBlockHeading,
              kDiaryBlockDataKey: <String, Object?>{
                kDiaryBlockLevelKey: 2,
                kDiaryBlockDeltaKey: <Map<String, Object?>>[
                  <String, Object?>{'insert': 'Chapter One'},
                ],
              },
            },
            <String, Object?>{
              kDiaryBlockTypeKey: kDiaryBlockBulletedList,
              kDiaryBlockDataKey: <String, Object?>{
                kDiaryBlockDeltaKey: <Map<String, Object?>>[
                  <String, Object?>{'insert': 'Parent item'},
                ],
              },
              kDiaryBlockChildrenKey: <Map<String, Object?>>[
                <String, Object?>{
                  kDiaryBlockTypeKey: kDiaryBlockParagraph,
                  kDiaryBlockDataKey: <String, Object?>{
                    kDiaryBlockDeltaKey: <Map<String, Object?>>[
                      <String, Object?>{'insert': 'Child note'},
                    ],
                  },
                },
              ],
            },
            <String, Object?>{
              kDiaryBlockTypeKey: kDiaryBlockCode,
              kDiaryBlockDataKey: <String, Object?>{
                kDiaryBlockLanguageKey: 'dart',
                kDiaryBlockDeltaKey: <Map<String, Object?>>[
                  <String, Object?>{'insert': 'print(1);'},
                ],
              },
            },
          ],
        },
      };

      final session = DiaryMarkdownSourceSession.fromDocument(doc, l10nEn);
      // 标题 "## Chapter One" 跳过 "## " 3 个字符。
      final headingOffset = session.sourceOffsetForPosition(const [0], 4);
      expect(headingOffset, 7);
      expect(session.initialText.substring(headingOffset!), startsWith('ter'));

      // 嵌套子块 [1, 0] 对应 "  Child note"，归属于顶层块 1。
      final childOffset = session.sourceOffsetForPosition(const [1, 0], 6);
      expect(childOffset, isNotNull);
      expect(session.initialText.substring(childOffset!), startsWith('note'));
      final locatedChild = session.locateSourceOffset(childOffset)!;
      expect(locatedChild.blockIndex, 1);
      expect(locatedChild.path, const [1, 0]);
      expect(locatedChild.inlineOffset, 6);

      // 顶层块 1 的字符区间包住父块与缩进子块。
      final block1 = session.topBlockRange(1)!;
      expect(
        session.initialText.substring(block1.startOffset, block1.endOffset),
        '- Parent item\n  Child note',
      );

      // 代码块跳到围栏首行后的代码正文。
      final codeOffset = session.sourceOffsetForPosition(const [2], 0);
      expect(codeOffset, isNotNull);
      expect(session.initialText.substring(codeOffset!), startsWith('print'));
    });

    test('maps edited source offsets and ranges across line edits, insertions '
        'and CRLF normalization', () {
      const edited = 'Line 0\r\n* Old item\r\nAdded middle\r\nLine 2';
      const canonical = 'Line 0\n- Old item\nAdded middle\nLine 2';

      // 指向 "Added middle" 的 'm'（位于第 2 行列 6）。
      final rawOffset = edited.indexOf('middle');
      final mapped = mapEditedSourceOffsetToCanonical(
        editedMarkdown: edited,
        editedOffset: rawOffset,
        canonicalMarkdown: canonical,
      );
      expect(canonical.substring(mapped), startsWith('middle'));

      // 规范化后 "- Old item" 的区间应准确反查回编辑文本里的 "* Old item"。
      final canonStart = canonical.indexOf('- Old item');
      final canonEnd = canonStart + '- Old item'.length;
      final backRange = mapCanonicalRangeToEdited(
        editedMarkdown: edited,
        canonicalMarkdown: canonical,
        startOffset: canonStart,
        endOffset: canonEnd,
      );
      expect(
        edited.substring(backRange.startOffset, backRange.endOffset),
        '* Old item',
      );

      // 越界与空文本边界不抛错。
      expect(
        mapEditedSourceOffsetToCanonical(
          editedMarkdown: '',
          editedOffset: -5,
          canonicalMarkdown: '',
        ),
        0,
      );
      expect(
        mapEditedSourceOffsetToCanonical(
          editedMarkdown: 'abc',
          editedOffset: 999,
          canonicalMarkdown: 'a',
        ),
        1,
      );
    });

    test('embedded mind map with node images keeps its mind map mark in source '
        'mode', () {
      var map = MindMapDocument.blank(text: 'Trip');
      final (d1, childId) = MindMapOps.addChild(map, map.root.id, text: 'Bay');
      map = MindMapOps.setImage(
        d1,
        childId!,
        const MindMapNodeImage(url: '/mm/bay.jpg', width: 400, height: 300),
      );
      final mapBlock = mindMapBlockNode(map);
      final doc = <String, Object?>{
        kDiaryBlocksDocumentKey: <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockPage,
          kDiaryBlockChildrenKey: <Map<String, Object?>>[mapBlock],
        },
      };
      final session = DiaryMarkdownSourceSession.fromDocument(doc, l10nEn);
      expect(session.initialText, '[Mind map 1: Trip / Bay]');
      final parsed = session.apply(session.initialText);
      expect(parsed.changed, isFalse);
      expect(parsed.document, doc);
    });
  });
}
