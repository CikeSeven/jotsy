import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_codec.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_table.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_walk.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_markdown_source.dart';
import 'package:node_diary/ui/diaries/models/diary_text_colors.dart';

void main() {
  final l10nEn = lookupAppLocalizations(const Locale('en'));
  final l10nZh = lookupAppLocalizations(const Locale('zh'));

  Map<String, Object?> docOf(List<Map<String, Object?>> children) =>
      <String, Object?>{
        kDiaryBlocksDocumentKey: <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockPage,
          kDiaryBlockChildrenKey: children,
        },
      };

  Map<String, Object?> paragraph(String text) => <String, Object?>{
    kDiaryBlockTypeKey: kDiaryBlockParagraph,
    kDiaryBlockDataKey: <String, Object?>{
      kDiaryBlockDeltaKey: <Map<String, Object?>>[
        if (text.isNotEmpty) <String, Object?>{'insert': text},
      ],
    },
  };

  group('Callout Alerts & compatibility', () {
    test('round-trips all 6 callout tones and optional custom icons', () {
      final doc = docOf(<Map<String, Object?>>[
        <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockCallout,
          kDiaryBlockDataKey: <String, Object?>{
            kDiaryBlockDeltaKey: <Map<String, Object?>>[
              <String, Object?>{'insert': 'Neutral default'},
            ],
          },
        },
        <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockCallout,
          kDiaryBlockDataKey: <String, Object?>{
            kDiaryCalloutToneKey: kDiaryCalloutToneBlue,
            kDiaryBlockDeltaKey: <Map<String, Object?>>[
              <String, Object?>{'insert': 'Blue note'},
            ],
          },
        },
        <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockCallout,
          kDiaryBlockDataKey: <String, Object?>{
            kDiaryCalloutToneKey: kDiaryCalloutToneGreen,
            kDiaryCalloutIconKey: '✅',
            kDiaryBlockDeltaKey: <Map<String, Object?>>[
              <String, Object?>{'insert': 'Green tip'},
            ],
          },
        },
        <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockCallout,
          kDiaryBlockDataKey: <String, Object?>{
            kDiaryCalloutToneKey: kDiaryCalloutTonePurple,
            kDiaryBlockDeltaKey: <Map<String, Object?>>[
              <String, Object?>{'insert': 'Purple important'},
            ],
          },
        },
        <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockCallout,
          kDiaryBlockDataKey: <String, Object?>{
            kDiaryCalloutToneKey: kDiaryCalloutToneYellow,
            kDiaryCalloutIconKey: '⚠️',
            kDiaryBlockDeltaKey: <Map<String, Object?>>[
              <String, Object?>{'insert': 'Yellow warning'},
            ],
          },
        },
        <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockCallout,
          kDiaryBlockDataKey: <String, Object?>{
            kDiaryCalloutToneKey: kDiaryCalloutToneRed,
            kDiaryBlockAlignKey: kDiaryAlignCenter,
            kDiaryBlockDeltaKey: <Map<String, Object?>>[
              <String, Object?>{'insert': 'Red caution'},
            ],
          },
        },
        // 没有自定义图标但正文以 emoji 开头时，往返不能把正文 emoji 误认为图标。
        <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockCallout,
          kDiaryBlockDataKey: <String, Object?>{
            kDiaryBlockDeltaKey: <Map<String, Object?>>[
              <String, Object?>{'insert': '🎉 Party time'},
            ],
          },
        },
      ]);

      final session = DiaryMarkdownSourceSession.fromDocument(doc, l10nEn);
      expect(
        session.initialText,
        '> [!CALLOUT]\n'
        '> Neutral default\n'
        '> [!NOTE]\n'
        '> Blue note\n'
        '> [!TIP]\n'
        '> Green tip {icon=✅}\n'
        '> [!IMPORTANT]\n'
        '> Purple important\n'
        '> [!WARNING]\n'
        '> Yellow warning {icon=⚠️}\n'
        '> [!CAUTION]\n'
        '> Red caution {align=center}\n'
        '> [!CALLOUT]\n'
        '> 🎉 Party time',
      );

      // 从空文档直接解析该规范源码，全部类型、底色、图标与对齐完全一致。
      final fresh = DiaryMarkdownSourceSession.fromDocument(
        diaryBlocksFromPlainText(''),
        l10nEn,
      ).apply(session.initialText);
      final nodes = diaryBlockChildren(diaryBlocksRoot(fresh.document)!);
      expect(nodes, hasLength(7));
      expect(diaryBlockData(nodes[0])[kDiaryCalloutToneKey], isNull);
      expect(
        diaryBlockData(nodes[1])[kDiaryCalloutToneKey],
        kDiaryCalloutToneBlue,
      );
      expect(
        diaryBlockData(nodes[2])[kDiaryCalloutToneKey],
        kDiaryCalloutToneGreen,
      );
      expect(diaryBlockData(nodes[2])[kDiaryCalloutIconKey], '✅');
      expect(
        diaryBlockData(nodes[3])[kDiaryCalloutToneKey],
        kDiaryCalloutTonePurple,
      );
      expect(
        diaryBlockData(nodes[4])[kDiaryCalloutToneKey],
        kDiaryCalloutToneYellow,
      );
      expect(diaryBlockData(nodes[4])[kDiaryCalloutIconKey], '⚠️');
      expect(
        diaryBlockData(nodes[5])[kDiaryCalloutToneKey],
        kDiaryCalloutToneRed,
      );
      expect(diaryBlockData(nodes[5])[kDiaryBlockAlignKey], kDiaryAlignCenter);
      expect(diaryBlockData(nodes[6])[kDiaryCalloutIconKey], isNull);
      expect(diaryBlockText(nodes[6]), '🎉 Party time');

      // 校验光标偏移映射跳过 `> [!WARNING]\n> ` 落到正文首字。
      final offset = session.sourceOffsetForPosition(const <int>[4], 0);
      expect(offset, isNotNull);
      expect(session.initialText.substring(offset!), startsWith('Yellow'));
    });

    test(
      'parses multi-line GitHub alerts with leading emoji, single-line alerts, Obsidian aliases, export icons and legacy callout tags',
      () {
        final session = DiaryMarkdownSourceSession.fromDocument(
          diaryBlocksFromPlainText(''),
          l10nZh,
        );
        const input = '''> [!NOTE]
> 💡 Remember this
> [!DANGER]+
> 危险操作
> 仍属同一提示
> [!TIP] ✅ 旧单行提示

> 💡 导出风格的提示
<callout icon="📌" tone="purple">旧版标签提示</callout>''';

        final result = session.apply(input);
        expect(result.changed, isTrue);
        final nodes = diaryBlockChildren(diaryBlocksRoot(result.document)!);
        expect(nodes, hasLength(7));

        // 多行 Alert 续行开头的 Emoji 保留为正文，不切块也不抽为块图标。
        expect(nodes[0][kDiaryBlockTypeKey], kDiaryBlockCallout);
        expect(
          diaryBlockData(nodes[0])[kDiaryCalloutToneKey],
          kDiaryCalloutToneBlue,
        );
        expect(diaryBlockData(nodes[0])[kDiaryCalloutIconKey], isNull);
        expect(diaryBlockText(nodes[0]), '💡 Remember this');

        expect(nodes[1][kDiaryBlockTypeKey], kDiaryBlockCallout);
        expect(
          diaryBlockData(nodes[1])[kDiaryCalloutToneKey],
          kDiaryCalloutToneRed,
        );
        expect(diaryBlockText(nodes[1]), '危险操作');

        expect(nodes[2][kDiaryBlockTypeKey], kDiaryBlockCallout);
        expect(
          diaryBlockData(nodes[2])[kDiaryCalloutToneKey],
          kDiaryCalloutToneRed,
        );
        expect(diaryBlockText(nodes[2]), '仍属同一提示');

        expect(nodes[3][kDiaryBlockTypeKey], kDiaryBlockCallout);
        expect(
          diaryBlockData(nodes[3])[kDiaryCalloutToneKey],
          kDiaryCalloutToneGreen,
        );
        expect(diaryBlockData(nodes[3])[kDiaryCalloutIconKey], '✅');
        expect(diaryBlockText(nodes[3]), '旧单行提示');

        // 中间空行后的独立导出风格引用提示块仍正常识别。
        expect(nodes[4][kDiaryBlockTypeKey], kDiaryBlockParagraph);
        expect(nodes[5][kDiaryBlockTypeKey], kDiaryBlockCallout);
        expect(diaryBlockData(nodes[5])[kDiaryCalloutIconKey], '💡');
        expect(diaryBlockText(nodes[5]), '导出风格的提示');

        expect(nodes[6][kDiaryBlockTypeKey], kDiaryBlockCallout);
        expect(diaryBlockData(nodes[6])[kDiaryCalloutIconKey], '📌');
        expect(
          diaryBlockData(nodes[6])[kDiaryCalloutToneKey],
          kDiaryCalloutTonePurple,
        );
        expect(diaryBlockText(nodes[6]), '旧版标签提示');
      },
    );

    test(
      'keeps standalone alert header line for empty callouts with attributes and ignores {icon=...} outside callouts',
      () {
        final doc = docOf(<Map<String, Object?>>[
          <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockCallout,
            kDiaryBlockDataKey: <String, Object?>{
              kDiaryCalloutToneKey: kDiaryCalloutToneBlue,
              kDiaryCalloutIconKey: '📌',
              kDiaryBlockDeltaKey: <Map<String, Object?>>[],
            },
          },
          <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockCallout,
            kDiaryBlockDataKey: <String, Object?>{
              kDiaryCalloutToneKey: kDiaryCalloutToneRed,
              kDiaryCalloutIconKey: '⚠️',
              kDiaryBlockAlignKey: kDiaryAlignCenter,
              kDiaryBlockDeltaKey: <Map<String, Object?>>[],
            },
          },
          paragraph('Use {icon=x}'),
        ]);
        final session = DiaryMarkdownSourceSession.fromDocument(doc, l10nEn);
        expect(
          session.initialText,
          '> [!NOTE]\n'
          '> {icon=📌}\n'
          '> [!CAUTION]\n'
          '> {align=center icon=⚠️}\n'
          'Use {icon=x}',
        );

        // 从空会话重读：两个带属性空提示块与普通段落/表格里的字面 {icon=x} 均完整保留。
        final reparsed = DiaryMarkdownSourceSession.fromDocument(
          diaryBlocksFromPlainText(''),
          l10nEn,
        ).apply('${session.initialText}\n| Col |\n| --- |\n| Use {icon=x} |');
        final nodes = diaryBlockChildren(diaryBlocksRoot(reparsed.document)!);
        expect(nodes, hasLength(4));
        expect(nodes[0][kDiaryBlockTypeKey], kDiaryBlockCallout);
        expect(diaryBlockText(nodes[0]), isEmpty);
        expect(diaryBlockData(nodes[0])[kDiaryCalloutIconKey], '📌');
        expect(nodes[1][kDiaryBlockTypeKey], kDiaryBlockCallout);
        expect(diaryBlockText(nodes[1]), isEmpty);
        expect(diaryBlockData(nodes[1])[kDiaryCalloutIconKey], '⚠️');
        expect(
          diaryBlockData(nodes[1])[kDiaryBlockAlignKey],
          kDiaryAlignCenter,
        );
        expect(diaryBlockText(nodes[2]), 'Use {icon=x}');
        final grid = DiaryTableGrid.of(nodes[3])!;
        expect(diaryBlockText(grid.textBlocksAt(1, 0).single), 'Use {icon=x}');
      },
    );

    test(
      'protects callout-to-quote boundaries with explicit comment even when editing adjacent quote or callout body',
      () {
        final doc = docOf(<Map<String, Object?>>[
          <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockQuote,
            kDiaryBlockDataKey: <String, Object?>{
              kDiaryBlockDeltaKey: <Map<String, Object?>>[
                <String, Object?>{'insert': '💡 Just a quote'},
              ],
            },
          },
          <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockCallout,
            kDiaryBlockDataKey: <String, Object?>{
              kDiaryCalloutToneKey: kDiaryCalloutToneBlue,
              kDiaryBlockDeltaKey: <Map<String, Object?>>[],
            },
          },
          <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockQuote,
            kDiaryBlockDataKey: <String, Object?>{
              kDiaryBlockDeltaKey: <Map<String, Object?>>[
                <String, Object?>{'insert': 'Following quote'},
              ],
            },
          },
          <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockCallout,
            kDiaryBlockDataKey: <String, Object?>{
              kDiaryCalloutToneKey: kDiaryCalloutToneGreen,
              kDiaryBlockDeltaKey: <Map<String, Object?>>[
                <String, Object?>{'insert': 'Non-empty tip'},
              ],
            },
          },
          <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockQuote,
            kDiaryBlockDataKey: <String, Object?>{
              kDiaryBlockDeltaKey: <Map<String, Object?>>[],
            },
          },
          paragraph('Tail'),
        ]);

        final session = DiaryMarkdownSourceSession.fromDocument(doc, l10nEn);
        expect(session.initialText, startsWith(r'> \💡 Just a quote'));
        expect(
          session.initialText,
          contains('> [!NOTE]\n<!-- -->\n> Following quote'),
        );
        expect(session.initialText, contains('> Non-empty tip\n<!-- -->\n>'));

        // 未编辑直接往返仍零写回。
        expect(session.apply(session.initialText).changed, isFalse);

        // 同时编辑紧随空提示块的普通引用正文 + 编辑紧邻空引用的提示块正文 + 末尾新粘贴多行 Alert：
        // 两个普通引用（含空引用）都不被合并也不消失，新粘贴 Alert 正常合并。
        final edited = session.apply(
          '${session.initialText.replaceFirst('Following quote', 'Edited quote').replaceFirst('Non-empty tip', 'Edited tip')}\n'
          '> [!NOTE]\n'
          '> Pasted alert body',
        );
        final nodes = diaryBlockChildren(diaryBlocksRoot(edited.document)!);
        expect(nodes, hasLength(7));
        expect(nodes[0][kDiaryBlockTypeKey], kDiaryBlockQuote);
        expect(diaryBlockText(nodes[0]), '💡 Just a quote');
        expect(nodes[1][kDiaryBlockTypeKey], kDiaryBlockCallout);
        expect(diaryBlockText(nodes[1]), isEmpty);
        expect(nodes[2][kDiaryBlockTypeKey], kDiaryBlockQuote);
        expect(diaryBlockText(nodes[2]), 'Edited quote');
        expect(nodes[3][kDiaryBlockTypeKey], kDiaryBlockCallout);
        expect(diaryBlockText(nodes[3]), 'Edited tip');
        expect(nodes[4][kDiaryBlockTypeKey], kDiaryBlockQuote);
        expect(diaryBlockText(nodes[4]), isEmpty);
        expect(nodes[6][kDiaryBlockTypeKey], kDiaryBlockCallout);
        expect(
          diaryBlockData(nodes[6])[kDiaryCalloutToneKey],
          kDiaryCalloutToneBlue,
        );
        expect(diaryBlockText(nodes[6]), 'Pasted alert body');
      },
    );
  });

  group('Toggle list & HTML <details> compatibility', () {
    test('round-trips open and collapsed toggles with triangle prefixes', () {
      final doc = docOf(<Map<String, Object?>>[
        <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockToggleList,
          kDiaryBlockDataKey: <String, Object?>{
            kDiaryBlockDeltaKey: <Map<String, Object?>>[
              <String, Object?>{'insert': 'Open section'},
            ],
          },
          kDiaryBlockChildrenKey: <Map<String, Object?>>[
            paragraph('Child one'),
          ],
        },
        <String, Object?>{
          kDiaryBlockTypeKey: kDiaryBlockToggleList,
          kDiaryBlockDataKey: <String, Object?>{
            kDiaryToggleCollapsedKey: true,
            kDiaryBlockDeltaKey: <Map<String, Object?>>[
              <String, Object?>{'insert': 'Closed section'},
            ],
          },
          kDiaryBlockChildrenKey: <Map<String, Object?>>[
            paragraph('Hidden child'),
          ],
        },
        paragraph('▸ Literal triangle paragraph'),
      ]);

      final session = DiaryMarkdownSourceSession.fromDocument(doc, l10nEn);
      expect(
        session.initialText,
        '▾ Open section\n'
        '  Child one\n'
        '▸ Closed section\n'
        '  Hidden child\n'
        '\\▸ Literal triangle paragraph',
      );

      final parsed = DiaryMarkdownSourceSession.fromDocument(
        diaryBlocksFromPlainText(''),
        l10nEn,
      ).apply(session.initialText);
      final nodes = diaryBlockChildren(diaryBlocksRoot(parsed.document)!);
      expect(nodes, hasLength(3));
      expect(nodes[0][kDiaryBlockTypeKey], kDiaryBlockToggleList);
      expect(diaryBlockData(nodes[0])[kDiaryToggleCollapsedKey], isNull);
      expect(diaryBlockText(diaryBlockChildren(nodes[0]).single), 'Child one');

      expect(nodes[1][kDiaryBlockTypeKey], kDiaryBlockToggleList);
      expect(diaryBlockData(nodes[1])[kDiaryToggleCollapsedKey], isTrue);
      expect(
        diaryBlockText(diaryBlockChildren(nodes[1]).single),
        'Hidden child',
      );

      expect(nodes[2][kDiaryBlockTypeKey], kDiaryBlockParagraph);
      expect(diaryBlockText(nodes[2]), '▸ Literal triangle paragraph');

      // 校验折叠块光标偏移跳过 `▾ `。
      final offset = session.sourceOffsetForPosition(const <int>[0], 5);
      expect(session.initialText.substring(offset!), startsWith('section'));
    });

    test(
      'parses single-line, multi-line, nested <details> and legacy <toggle>',
      () {
        final session = DiaryMarkdownSourceSession.fromDocument(
          diaryBlocksFromPlainText(''),
          l10nZh,
        );
        const input = '''<details>
<summary>多行折叠</summary>

第一行
- 列表项
  - 子列表

</details>
<details open><summary>单行展开</summary>单行正文</details>
<details open>
<summary>外层</summary>
<details>
<summary>内层</summary>
最里层
</details>
</details>
<toggle collapsed>旧折叠</toggle>
  旧子块''';

        final result = session.apply(input);
        final nodes = diaryBlockChildren(diaryBlocksRoot(result.document)!);
        expect(nodes, hasLength(4));

        // 1. 多行默认收起
        expect(nodes[0][kDiaryBlockTypeKey], kDiaryBlockToggleList);
        expect(diaryBlockData(nodes[0])[kDiaryToggleCollapsedKey], isTrue);
        expect(diaryBlockText(nodes[0]), '多行折叠');
        final multiChildren = diaryBlockChildren(nodes[0]);
        expect(multiChildren, hasLength(2));
        expect(diaryBlockText(multiChildren[0]), '第一行');
        expect(multiChildren[1][kDiaryBlockTypeKey], kDiaryBlockBulletedList);
        expect(
          diaryBlockText(diaryBlockChildren(multiChildren[1]).single),
          '子列表',
        );

        // 2. 单行 open
        expect(nodes[1][kDiaryBlockTypeKey], kDiaryBlockToggleList);
        expect(diaryBlockData(nodes[1])[kDiaryToggleCollapsedKey], isNull);
        expect(diaryBlockText(nodes[1]), '单行展开');
        expect(diaryBlockText(diaryBlockChildren(nodes[1]).single), '单行正文');

        // 3. 嵌套 <details>
        expect(nodes[2][kDiaryBlockTypeKey], kDiaryBlockToggleList);
        expect(diaryBlockText(nodes[2]), '外层');
        final innerToggle = diaryBlockChildren(nodes[2]).single;
        expect(innerToggle[kDiaryBlockTypeKey], kDiaryBlockToggleList);
        expect(diaryBlockData(innerToggle)[kDiaryToggleCollapsedKey], isTrue);
        expect(diaryBlockText(innerToggle), '内层');
        expect(diaryBlockText(diaryBlockChildren(innerToggle).single), '最里层');

        // 4. 旧 <toggle>
        expect(nodes[3][kDiaryBlockTypeKey], kDiaryBlockToggleList);
        expect(diaryBlockData(nodes[3])[kDiaryToggleCollapsedKey], isTrue);
        expect(diaryBlockText(nodes[3]), '旧折叠');
        expect(diaryBlockText(diaryBlockChildren(nodes[3]).single), '旧子块');
      },
    );

    test(
      'keeps unclosed <details> as plain text instead of dropping content',
      () {
        final session = DiaryMarkdownSourceSession.fromDocument(
          diaryBlocksFromPlainText(''),
          l10nEn,
        );
        final result = session.apply('<details>\nStill typing');
        final nodes = diaryBlockChildren(diaryBlocksRoot(result.document)!);
        expect(nodes, hasLength(2));
        expect(diaryBlockText(nodes[1]), 'Still typing');
      },
    );

    test(
      'preserves inline body text on the </details> closing line and parses single-line nested <details>',
      () {
        final session = DiaryMarkdownSourceSession.fromDocument(
          diaryBlocksFromPlainText(''),
          l10nZh,
        );
        const input = '''<details>
<summary>多行收尾</summary>
第一句
最后一句</details>
<details open><summary>外层</summary><details><summary>内层</summary>单行嵌套正文</details></details>''';

        final result = session.apply(input);
        final nodes = diaryBlockChildren(diaryBlocksRoot(result.document)!);
        expect(nodes, hasLength(2));

        // 1. 多行闭合标签前的同行“最后一句”不得丢失。
        expect(nodes[0][kDiaryBlockTypeKey], kDiaryBlockToggleList);
        expect(diaryBlockText(nodes[0]), '多行收尾');
        final firstChildren = diaryBlockChildren(nodes[0]);
        expect(firstChildren, hasLength(2));
        expect(diaryBlockText(firstChildren[0]), '第一句');
        expect(diaryBlockText(firstChildren[1]), '最后一句');

        // 2. 单行两层嵌套应生成外层与内层两个折叠块。
        expect(nodes[1][kDiaryBlockTypeKey], kDiaryBlockToggleList);
        expect(diaryBlockData(nodes[1])[kDiaryToggleCollapsedKey], isNull);
        expect(diaryBlockText(nodes[1]), '外层');
        final nested = diaryBlockChildren(nodes[1]).single;
        expect(nested[kDiaryBlockTypeKey], kDiaryBlockToggleList);
        expect(diaryBlockData(nested)[kDiaryToggleCollapsedKey], isTrue);
        expect(diaryBlockText(nested), '内层');
        expect(diaryBlockText(diaryBlockChildren(nested).single), '单行嵌套正文');
      },
    );

    test(
      'parses body text right after <details> open tag and multi-line nested <details> right after outer </summary>',
      () {
        final session = DiaryMarkdownSourceSession.fromDocument(
          diaryBlocksFromPlainText(''),
          l10nZh,
        );
        const input = '''<details>第一行
第二行
</details>
<details open><summary>外层</summary><details>
<summary>内层</summary>
内层正文
</details>
</details>''';

        final result = session.apply(input);
        final nodes = diaryBlockChildren(diaryBlocksRoot(result.document)!);
        expect(nodes, hasLength(2));

        // 1. 无 <summary> 且正文紧跟开标签：第一行与第二行都保留。
        expect(nodes[0][kDiaryBlockTypeKey], kDiaryBlockToggleList);
        expect(diaryBlockData(nodes[0])[kDiaryToggleCollapsedKey], isTrue);
        expect(diaryBlockText(nodes[0]), isEmpty);
        final firstChildren = diaryBlockChildren(nodes[0]);
        expect(firstChildren, hasLength(2));
        expect(diaryBlockText(firstChildren[0]), '第一行');
        expect(diaryBlockText(firstChildren[1]), '第二行');

        // 2. 紧跟外层 </summary> 起始、在后续行闭合的内层 <details> 正确解析为嵌套折叠块。
        expect(nodes[1][kDiaryBlockTypeKey], kDiaryBlockToggleList);
        expect(diaryBlockData(nodes[1])[kDiaryToggleCollapsedKey], isNull);
        expect(diaryBlockText(nodes[1]), '外层');
        final inner = diaryBlockChildren(nodes[1]).single;
        expect(inner[kDiaryBlockTypeKey], kDiaryBlockToggleList);
        expect(diaryBlockData(inner)[kDiaryToggleCollapsedKey], isTrue);
        expect(diaryBlockText(inner), '内层');
        expect(diaryBlockText(diaryBlockChildren(inner).single), '内层正文');
      },
    );
  });

  group('Media & embeds standard Markdown format', () {
    test(
      'formats remote/local images, video, audio, attachment, link card and mind map',
      () {
        final doc = docOf(<Map<String, Object?>>[
          <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockImage,
            kDiaryBlockDataKey: <String, Object?>{
              kDiaryBlockUrlKey: 'https://example.com/hero.png',
              'width': 480,
              kDiaryImageThumbnailKey: true,
            },
          },
          <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockImage,
            kDiaryBlockDataKey: <String, Object?>{
              kDiaryBlockUrlKey: r'C:\Users\me\managed\my photo (1).jpg',
            },
          },
          <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockVideo,
            kDiaryBlockDataKey: <String, Object?>{
              kDiaryBlockUrlKey: '/data/user/0/app/media/trip.mp4',
            },
          },
          <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockAudio,
            kDiaryBlockDataKey: <String, Object?>{
              'path': '/data/user/0/app/audio/voice.m4a',
              'durationMs': 3000,
              'name': 'Voice Memo',
            },
          },
          <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockAttachment,
            kDiaryBlockDataKey: <String, Object?>{
              'path': '/data/user/0/app/files/spec.pdf',
              'name': 'spec.pdf',
              'sizeBytes': 1024,
            },
          },
          <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockLinkCard,
            kDiaryBlockDataKey: <String, Object?>{
              kDiaryLinkCardTargetKey: 'jotsy://diary/abc',
              kDiaryLinkCardTitleKey: 'Yesterday',
            },
          },
        ]);

        final session = DiaryMarkdownSourceSession.fromDocument(doc, l10nEn);
        final lines = session.initialText.split('\n');
        expect(lines, <String>[
          '![Photo 1](https://example.com/hero.png)',
          '![Photo 2](media/my%20photo%20%281%29.jpg)',
          '[Video 1](media/trip.mp4)',
          '[Audio 1: Voice Memo](media/voice.m4a)',
          '[File 1: spec.pdf](media/spec.pdf)',
          '[Link card 1: Yesterday](jotsy://diary/abc)',
        ]);
        // 本地绝对路径绝不泄露进源码。
        expect(session.initialText, isNot(contains('/data/user')));
        expect(session.initialText, isNot(contains(r'C:\Users')));

        // 重排顺序并验证原块私有属性（如远程图的 width / thumbnail）无损保留。
        final reordered = session.apply(
          <String>[lines[5], lines[0], lines[2], lines[1]].join('\n'),
        );
        expect(reordered.changed, isTrue);
        final nodes = diaryBlockChildren(diaryBlocksRoot(reordered.document)!);
        expect(nodes, hasLength(4));
        expect(nodes[0][kDiaryBlockTypeKey], kDiaryBlockLinkCard);
        expect(diaryBlockData(nodes[1])['width'], 480);
        expect(diaryBlockData(nodes[1])[kDiaryImageThumbnailKey], isTrue);
        expect(nodes[2][kDiaryBlockTypeKey], kDiaryBlockVideo);
        expect(
          diaryBlockData(nodes[3])[kDiaryBlockUrlKey],
          r'C:\Users\me\managed\my photo (1).jpg',
        );
      },
    );

    test(
      'accepts legacy [Photo n] / [Audio n] placeholders for backward compatibility',
      () {
        final doc = docOf(<Map<String, Object?>>[
          <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockImage,
            kDiaryBlockDataKey: <String, Object?>{
              kDiaryBlockUrlKey: '/managed/media/pic.jpg',
              'width': 300,
            },
          },
          paragraph('Body'),
        ]);
        final session = DiaryMarkdownSourceSession.fromDocument(doc, l10nEn);
        final edited = session.apply('Body updated\n[Photo 1]');
        final nodes = diaryBlockChildren(diaryBlocksRoot(edited.document)!);
        expect(nodes, hasLength(2));
        expect(nodes[1][kDiaryBlockTypeKey], kDiaryBlockImage);
        expect(diaryBlockData(nodes[1])['width'], 300);
      },
    );

    test(
      'encodes local media filenames as URL path segments without double-encoding remote URLs',
      () {
        final doc = docOf(<Map<String, Object?>>[
          <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockAttachment,
            kDiaryBlockDataKey: <String, Object?>{
              'path': '/data/files/Checklist #1 (100% done?).pdf',
              'name': 'Checklist #1 (100% done?).pdf',
              'sizeBytes': 512,
            },
          },
          <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockImage,
            kDiaryBlockDataKey: <String, Object?>{
              kDiaryBlockUrlKey:
                  'https://example.com/a%20b.png?w=800&q=80#hero',
            },
          },
        ]);
        final session = DiaryMarkdownSourceSession.fromDocument(doc, l10nEn);
        final lines = session.initialText.split('\n');
        expect(
          lines[0],
          '[File 1: Checklist #1 (100% done?).pdf]'
          '(media/Checklist%20%231%20%28100%25%20done%3F%29.pdf)',
        );
        expect(
          lines[1],
          '![Photo 1](https://example.com/a%20b.png?w=800&q=80#hero)',
        );
      },
    );

    test(
      'editing a remote image URL replaces it with the new remote image',
      () {
        final doc = docOf(<Map<String, Object?>>[
          <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockImage,
            kDiaryBlockDataKey: <String, Object?>{
              kDiaryBlockUrlKey: 'https://example.com/old.png',
            },
          },
        ]);
        final session = DiaryMarkdownSourceSession.fromDocument(doc, l10nEn);
        expect(session.initialText, '![Photo 1](https://example.com/old.png)');

        final edited = session.apply('![Photo 1](https://example.com/new.png)');
        final nodes = diaryBlockChildren(diaryBlocksRoot(edited.document)!);
        expect(nodes.single[kDiaryBlockTypeKey], kDiaryBlockImage);
        expect(
          diaryBlockData(nodes.single)[kDiaryBlockUrlKey],
          'https://example.com/new.png',
        );
      },
    );
  });

  group('Inline code without <code> and extended Markdown compatibility', () {
    test(
      'uses multi-backtick spans in paragraphs and tables instead of <code>',
      () {
        final doc = docOf(<Map<String, Object?>>[
          <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockParagraph,
            kDiaryBlockDataKey: <String, Object?>{
              kDiaryBlockDeltaKey: <Map<String, Object?>>[
                <String, Object?>{'insert': 'Use '},
                <String, Object?>{
                  'insert': 'a`b',
                  'attributes': <String, Object?>{kDiaryInlineCode: true},
                },
                <String, Object?>{'insert': ' and '},
                <String, Object?>{
                  'insert': '`edge`',
                  'attributes': <String, Object?>{kDiaryInlineCode: true},
                },
                <String, Object?>{'insert': ' and '},
                <String, Object?>{
                  'insert': ' pad ',
                  'attributes': <String, Object?>{kDiaryInlineCode: true},
                },
              ],
            },
          },
          <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockTable,
            kDiaryBlockDataKey: <String, Object?>{
              kDiaryTableColsLenKey: 2,
              kDiaryTableRowsLenKey: 2,
              kDiaryTableHeaderRowKey: true,
            },
            kDiaryBlockChildrenKey: <Map<String, Object?>>[
              <String, Object?>{
                kDiaryBlockTypeKey: kDiaryBlockTableCell,
                kDiaryBlockDataKey: <String, Object?>{
                  kDiaryTableRowPositionKey: 0,
                  kDiaryTableColPositionKey: 0,
                },
                kDiaryBlockChildrenKey: <Map<String, Object?>>[
                  paragraph('Key'),
                ],
              },
              <String, Object?>{
                kDiaryBlockTypeKey: kDiaryBlockTableCell,
                kDiaryBlockDataKey: <String, Object?>{
                  kDiaryTableRowPositionKey: 0,
                  kDiaryTableColPositionKey: 1,
                },
                kDiaryBlockChildrenKey: <Map<String, Object?>>[
                  paragraph('Value'),
                ],
              },
              <String, Object?>{
                kDiaryBlockTypeKey: kDiaryBlockTableCell,
                kDiaryBlockDataKey: <String, Object?>{
                  kDiaryTableRowPositionKey: 1,
                  kDiaryTableColPositionKey: 0,
                },
                kDiaryBlockChildrenKey: <Map<String, Object?>>[
                  <String, Object?>{
                    kDiaryBlockTypeKey: kDiaryBlockParagraph,
                    kDiaryBlockDataKey: <String, Object?>{
                      kDiaryBlockDeltaKey: <Map<String, Object?>>[
                        <String, Object?>{
                          'insert': 'a | b',
                          'attributes': <String, Object?>{
                            kDiaryInlineCode: true,
                          },
                        },
                      ],
                    },
                  },
                ],
              },
              <String, Object?>{
                kDiaryBlockTypeKey: kDiaryBlockTableCell,
                kDiaryBlockDataKey: <String, Object?>{
                  kDiaryTableRowPositionKey: 1,
                  kDiaryTableColPositionKey: 1,
                },
                kDiaryBlockChildrenKey: <Map<String, Object?>>[
                  <String, Object?>{
                    kDiaryBlockTypeKey: kDiaryBlockParagraph,
                    kDiaryBlockDataKey: <String, Object?>{
                      kDiaryBlockDeltaKey: <Map<String, Object?>>[
                        <String, Object?>{
                          'insert': '<br>',
                          'attributes': <String, Object?>{
                            kDiaryInlineCode: true,
                          },
                        },
                      ],
                    },
                  },
                ],
              },
            ],
          },
        ]);

        final session = DiaryMarkdownSourceSession.fromDocument(doc, l10nEn);
        expect(session.initialText, isNot(contains('<code>')));
        expect(
          session.initialText,
          contains('Use ``a`b`` and `` `edge` `` and `  pad  `'),
        );
        expect(session.initialText, contains(r'| `a \| b` | `<br>` |'));

        // 从空会话解析该源码，格内代码与普通块内代码均 100% 还原。
        final reparsed = DiaryMarkdownSourceSession.fromDocument(
          diaryBlocksFromPlainText(''),
          l10nEn,
        ).apply(session.initialText);
        final nodes = diaryBlockChildren(diaryBlocksRoot(reparsed.document)!);
        expect(diaryBlockText(nodes[0]), 'Use a`b and `edge` and  pad ');

        final grid = DiaryTableGrid.of(nodes[1])!;
        final cellPipe = grid.textBlocksAt(1, 0).single;
        expect(diaryBlockText(cellPipe), 'a | b');
        expect(
          (diaryBlockDelta(cellPipe).single['attributes']
              as Map?)?[kDiaryInlineCode],
          isTrue,
        );
        final cellBr = grid.textBlocksAt(1, 1).single;
        expect(diaryBlockText(cellBr), '<br>');
        expect(
          (diaryBlockDelta(cellBr).single['attributes']
              as Map?)?[kDiaryInlineCode],
          isTrue,
        );
      },
    );

    test(
      'parses ==highlight==, __bold__, _italic_ while protecting code vars and blanks',
      () {
        final session = DiaryMarkdownSourceSession.fromDocument(
          diaryBlocksFromPlainText(''),
          l10nZh,
        );
        const input =
            '这是==重点==和==**加粗高亮**==，但 a == b && c == d 与 x === y 不变\n'
            '支持 __粗体__、_斜体_、___粗斜体___ 与 __外 _内_ 外__\n'
            '保护 foo_bar_baz、MAX_COUNT、____ 填空线与 a _ b _ c';

        final result = session.apply(input);
        final nodes = diaryBlockChildren(diaryBlocksRoot(result.document)!);
        final yellow = encodeDiaryColor(
          DiaryColorPreset.yellow.colorFor(DiaryColorTarget.background),
        );

        // 第 1 行：==高亮== 生效，算术比较与 === 保持纯文本。
        final line1Delta = diaryBlockDelta(nodes[0]);
        expect(
          line1Delta.any(
            (op) =>
                op['insert'] == '重点' &&
                (op['attributes'] as Map?)?[kDiaryInlineBackgroundColor] ==
                    yellow,
          ),
          isTrue,
        );
        expect(
          line1Delta.any(
            (op) =>
                op['insert'] == '加粗高亮' &&
                (op['attributes'] as Map?)?[kDiaryInlineBold] == true &&
                (op['attributes'] as Map?)?[kDiaryInlineBackgroundColor] ==
                    yellow,
          ),
          isTrue,
        );
        expect(
          diaryBlockText(nodes[0]),
          contains('a == b && c == d 与 x === y 不变'),
        );

        // 第 2 行：下划线粗体、斜体、粗斜体及嵌套。
        final line2Delta = diaryBlockDelta(nodes[1]);
        expect(
          line2Delta.any(
            (op) =>
                op['insert'] == '粗体' &&
                (op['attributes'] as Map?)?[kDiaryInlineBold] == true,
          ),
          isTrue,
        );
        expect(
          line2Delta.any(
            (op) =>
                op['insert'] == '斜体' &&
                (op['attributes'] as Map?)?[kDiaryInlineItalic] == true,
          ),
          isTrue,
        );
        expect(
          line2Delta.any(
            (op) =>
                op['insert'] == '粗斜体' &&
                (op['attributes'] as Map?)?[kDiaryInlineBold] == true &&
                (op['attributes'] as Map?)?[kDiaryInlineItalic] == true,
          ),
          isTrue,
        );
        expect(
          line2Delta.any(
            (op) =>
                op['insert'] == '内' &&
                (op['attributes'] as Map?)?[kDiaryInlineBold] == true &&
                (op['attributes'] as Map?)?[kDiaryInlineItalic] == true,
          ),
          isTrue,
        );

        // 第 3 行：词内下划线、填空线与空格下划线均为纯文本，无斜体/粗体属性。
        final line3Delta = diaryBlockDelta(nodes[2]);
        expect(
          diaryBlockText(nodes[2]),
          '保护 foo_bar_baz、MAX_COUNT、____ 填空线与 a _ b _ c',
        );
        expect(line3Delta.every((op) => op['attributes'] == null), isTrue);
      },
    );

    test(
      'round-trips literal _word_ and ==text== without escaping clean vars or single equals',
      () {
        final doc = docOf(<Map<String, Object?>>[
          paragraph('snake_case_name and ____ and _single and a == b and a==b'),
          paragraph('literal _word_ and ==mark=='),
        ]);
        final session = DiaryMarkdownSourceSession.fromDocument(doc, l10nEn);
        // 常规变量、填空线、单下划线与单处等号不加多余反斜杠。
        final lines = session.initialText.split('\n');
        expect(
          lines[0],
          'snake_case_name and ____ and _single and a == b and a==b',
        );

        // 重新解析两行，字面 `_word_` 与 `==mark==` 均保持纯文本不变成格式。
        final reparsed = DiaryMarkdownSourceSession.fromDocument(
          diaryBlocksFromPlainText(''),
          l10nEn,
        ).apply(session.initialText);
        final nodes = diaryBlockChildren(diaryBlocksRoot(reparsed.document)!);
        expect(diaryBlockText(nodes[0]), lines[0]);
        expect(diaryBlockText(nodes[1]), 'literal _word_ and ==mark==');
        expect(
          diaryBlockDelta(nodes[1]).every((op) => op['attributes'] == null),
          isTrue,
        );
      },
    );
    test(
      'escapes literal == and _ across inline code spans and merges adjacent code runs differing only in invisible attributes',
      () {
        final doc = docOf(<Map<String, Object?>>[
          // ==`x`== 与 _`y`_
          <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockParagraph,
            kDiaryBlockDataKey: <String, Object?>{
              kDiaryBlockDeltaKey: <Map<String, Object?>>[
                <String, Object?>{'insert': '=='},
                <String, Object?>{
                  'insert': 'x',
                  'attributes': <String, Object?>{kDiaryInlineCode: true},
                },
                <String, Object?>{'insert': '== and _'},
                <String, Object?>{
                  'insert': 'y',
                  'attributes': <String, Object?>{kDiaryInlineCode: true},
                },
                <String, Object?>{'insert': '_'},
              ],
            },
          },
          // 相邻行内代码第二段带不可写出的 bold: false，必须合并为一个代码 span。
          <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockParagraph,
            kDiaryBlockDataKey: <String, Object?>{
              kDiaryBlockDeltaKey: <Map<String, Object?>>[
                <String, Object?>{
                  'insert': 'a',
                  'attributes': <String, Object?>{kDiaryInlineCode: true},
                },
                <String, Object?>{
                  'insert': 'b',
                  'attributes': <String, Object?>{
                    kDiaryInlineCode: true,
                    kDiaryInlineBold: false,
                  },
                },
              ],
            },
          },
        ]);

        final session = DiaryMarkdownSourceSession.fromDocument(doc, l10nEn);
        final lines = session.initialText.split('\n');
        expect(lines[0], r'\==`x`\== and \_`y`\_');
        expect(lines[1], '`ab`');

        // 从空会话重读：字面 == 与 _ 均原样保留，未变高亮或斜体，且无多余反引号。
        final reparsed = DiaryMarkdownSourceSession.fromDocument(
          diaryBlocksFromPlainText(''),
          l10nEn,
        ).apply(session.initialText);
        final nodes = diaryBlockChildren(diaryBlocksRoot(reparsed.document)!);
        expect(diaryBlockText(nodes[0]), '==x== and _y_');
        final line0Delta = diaryBlockDelta(nodes[0]);
        expect(
          line0Delta.any(
            (op) =>
                (op['attributes'] as Map?)?[kDiaryInlineBackgroundColor] !=
                    null ||
                (op['attributes'] as Map?)?[kDiaryInlineItalic] == true,
          ),
          isFalse,
        );
        expect(diaryBlockText(nodes[1]), 'ab');
        expect(
          (diaryBlockDelta(nodes[1]).single['attributes']
              as Map?)?[kDiaryInlineCode],
          isTrue,
        );
      },
    );

    test(
      'preserves inline image alt formatting literally and ignores highlight/underscore inside legacy <code> tags',
      () {
        final session = DiaryMarkdownSourceSession.fromDocument(
          diaryBlocksFromPlainText(''),
          l10nZh,
        );
        const input =
            '前缀 ![__alt__ **bold** ==mark==](img.png) 后缀 __真粗体__\n'
            '<code>foo ==bar== _x_ __y__</code>\n'
            '| Col |\n'
            '| --- |\n'
            r'| <code>a\\\|b ==bar== _z_</code> |';

        final result = session.apply(input);
        final nodes = diaryBlockChildren(diaryBlocksRoot(result.document)!);

        // 第 1 行：行内图片整体保留原文字面量，仅图片外的 __真粗体__ 生效。
        expect(
          diaryBlockText(nodes[0]),
          '前缀 ![__alt__ **bold** ==mark==](img.png) 后缀 真粗体',
        );
        final line0BoldTexts = <String>[
          for (final op in diaryBlockDelta(nodes[0]))
            if ((op['attributes'] as Map?)?[kDiaryInlineBold] == true)
              op['insert']! as String,
        ];
        expect(line0BoldTexts, <String>['真粗体']);

        // 第 2 行：旧 <code> 标签内部不解析 ==高亮== 或下划线格式。
        final line1Delta = diaryBlockDelta(nodes[1]);
        expect(line1Delta, hasLength(1));
        expect(line1Delta.single['insert'], 'foo ==bar== _x_ __y__');
        expect(line1Delta.single['attributes'], const <String, Object?>{
          kDiaryInlineCode: true,
        });

        // 第 3 行：表格内 <code> 仅还原反斜杠转义，不把 ==bar== / _z_ 解析为格式。
        final grid = DiaryTableGrid.of(nodes[2])!;
        final cellDelta = diaryBlockDelta(grid.textBlocksAt(1, 0).single);
        expect(cellDelta, hasLength(1));
        expect(cellDelta.single['insert'], r'a\|b ==bar== _z_');
        expect(cellDelta.single['attributes'], const <String, Object?>{
          kDiaryInlineCode: true,
        });
      },
    );
  });
}
