import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_codec.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_table.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_walk.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_markdown_source.dart';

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
      expect(session.initialText, contains('[Photo 1]'));
      expect(session.initialText, contains('- [ ] Buy milk'));
      expect(session.initialText, contains('  Oat milk'));
      expect(
        session.initialText,
        contains(
          '<callout icon="💡" tone="yellow">Remember to stretch</callout>',
        ),
      );
      expect(session.initialText, contains('```dart\nvoid main() {}\n```'));
      expect(session.initialText, contains('[Audio 1: Sea Breeze]'));
      expect(session.initialText, contains('---'));
      expect(
        session.marks,
        containsAll(<String>['[Photo 1]', '[Audio 1: Sea Breeze]']),
      );

      final result = session.apply(session.initialText);
      expect(result.changed, isFalse);
      expect(identical(result.document, doc), isTrue);
    });

    test('edits Markdown syntax while preserving untouched media blocks', () {
      final doc = sampleRichDocument();
      final session = DiaryMarkdownSourceSession.fromDocument(doc, l10nZh);

      expect(session.initialText, contains('[图片 1]'));
      expect(session.initialText, contains('[录音 1: Sea Breeze]'));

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
        ..remove('[Photo 1]')
        ..remove('[Audio 1: Sea Breeze]')
        ..insert(0, '[Photo 1]');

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
}
