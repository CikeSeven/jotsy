import 'dart:convert';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/services/diary_typography.dart';
import 'package:node_diary/core/services/image_dimensions.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_clipboard.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_embed_navigation.dart';
import 'package:node_diary/ui/diaries/controllers/diary_embed_selection.dart';
import 'package:node_diary/ui/diaries/controllers/diary_table_selection.dart';
import 'package:node_diary/ui/diaries/models/diary_code_block/diary_code_block_style.dart';
import 'package:node_diary/ui/diaries/models/diary_thumbnail_rows.dart';
import 'package:node_diary/ui/diaries/providers/diary_code_block_style_provider.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_text_appearance.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor_selection_gestures.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_embed_caret_input.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_embed_keys.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_table_keyboard_interceptor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_table_shortcuts.dart';
import 'package:node_diary/ui/diaries/widgets/diary_image_thumbnail.dart';

import '../../../support/expressive_test_theme.dart';
import '../../../support/soft_keyboard_keys.dart';

/// 小图模式下的光标移动（软键盘自带方向键 / 扩选 / 浮动光标）与拖动光标到
/// 一排小图的行首、行尾及各小图之间。

Map<String, Object?> _p(String text) => {
  'type': 'paragraph',
  'data': {
    'delta': [
      if (text.isNotEmpty) {'insert': text},
    ],
  },
};

Map<String, Object?> _thumb(String name) => {
  'type': 'image',
  'data': {'url': '/missing/$name.jpg', kDiaryImageThumbnailKey: true},
};

Map<String, Object?> _videoThumb(String name) => {
  'type': 'video',
  'data': {
    'path': '/missing/$name.mp4',
    'name': '$name.mp4',
    kDiaryImageThumbnailKey: true,
  },
};

Map<String, Object?> _image(String name) => {
  'type': 'image',
  'data': {'url': '/missing/$name.jpg'},
};

Map<String, Object?> _divider() => {'type': 'divider', 'data': {}};

DiaryEditorController _document(List<Map<String, Object?>> blocks) {
  final controller = DiaryEditorController.fromContent(
    jsonEncode({
      'document': {'type': 'page', 'children': blocks},
    }),
  );
  addTearDown(controller.dispose);
  return controller;
}

af.Selection _caret(af.Path path, [int offset = 0]) =>
    af.Selection.collapsed(af.Position(path: path, offset: offset));

af.Node _block(DiaryEditorController controller, int index) =>
    controller.document.root.children[index];

Rect _squareOf(WidgetTester tester, DiaryEditorController controller, int i) {
  final square = find.descendant(
    of: find.byKey(_block(controller, i).key),
    matching: find.byType(DiaryImageThumbnail),
  );
  return tester.getRect(square);
}

void main() {
  setUp(ImageDimensions.debugReset);

  group('diaryVisibleBlockRange', () {
    test('includes the trailing third thumbnail even when zero-height items '
        'share leadingEdge with the footer', () {
      final controller = _document([_thumb('1'), _thumb('2'), _thumb('3')]);
      final blocks = controller.document.root.children.toList();
      final range = diaryVisibleBlockRange(
        blocks: blocks,
        hasHeader: true,
        positions: const [
          (index: 0, leadingEdge: 0.0, trailingEdge: 0.2), // header
          (index: 1, leadingEdge: 0.2, trailingEdge: 0.4), // thumb 1 (row)
          (index: 2, leadingEdge: 0.4, trailingEdge: 0.4), // thumb 2 (0-height)
          (index: 3, leadingEdge: 0.4, trailingEdge: 0.4), // thumb 3 (0-height)
          (index: 4, leadingEdge: 0.4, trailingEdge: 0.48), // footer
        ],
      );
      expect(range, (0, 2));
    });

    test('expands to the full thumbnail row when partially clipped at bottom '
        'or top of viewport', () {
      final controller = _document([
        _p('top'),
        _thumb('1'),
        _thumb('2'),
        _thumb('3'),
        _p('bottom'),
      ]);
      final blocks = controller.document.root.children.toList();
      // 底边裁切：仅第 1 张项与视口相交，第 2、3 张 0 高项落在 1.05 >= 1。
      expect(
        diaryVisibleBlockRange(
          blocks: blocks,
          hasHeader: false,
          positions: const [
            (index: 0, leadingEdge: 0.5, trailingEdge: 0.85),
            (index: 1, leadingEdge: 0.85, trailingEdge: 1.05),
            (index: 2, leadingEdge: 1.05, trailingEdge: 1.05),
            (index: 3, leadingEdge: 1.05, trailingEdge: 1.05),
          ],
        ),
        (0, 3),
      );
      // 顶边裁切且仅报告同排后一张时仍补回排首。
      expect(
        diaryVisibleBlockRange(
          blocks: blocks,
          hasHeader: false,
          positions: const [
            (index: 3, leadingEdge: 0.1, trailingEdge: 0.1),
            (index: 4, leadingEdge: 0.1, trailingEdge: 0.3),
          ],
        ),
        (1, 4),
      );
      // 视口里只有页头 / 页尾（无正文块）时返回 null。
      expect(
        diaryVisibleBlockRange(
          blocks: blocks,
          hasHeader: true,
          positions: const [(index: 0, leadingEdge: 0.0, trailingEdge: 1.0)],
        ),
        isNull,
      );
    });
  });

  group('diary embed navigation', () {
    test('horizontal arrows step once per thumbnail across rows and adjacent '
        'paragraphs', () {
      final controller = _document([
        _p('ab'),
        _thumb('1'),
        _thumb('2'),
        _thumb('3'),
        _thumb('4'),
        _p('cd'),
      ]);
      final state = controller.state;
      state.selection = _caret([0], 2);

      // 从上一段末一路向右跨两排小图进入下一段首。
      final forwardPath = <af.Selection>[];
      for (var i = 0; i < 7; i++) {
        expect(moveDiaryEmbedHorizontal(state, forward: true), isTrue);
        forwardPath.add(state.selection!);
      }
      expect(forwardPath, [
        _caret([1], 0), // 第一排行首
        _caret([1], 1), // 第 1、2 张之间
        _caret([2], 1), // 第 2、3 张之间
        _caret([3], 1), // 第一排行尾
        _caret([4], 0), // 第二排行首
        _caret([4], 1), // 第二排行尾
        _caret([5], 0), // 下一段开头
      ]);

      // 从下一段首一路向左对称回到上一段末。
      final backwardPath = <af.Selection>[];
      for (var i = 0; i < 7; i++) {
        expect(moveDiaryEmbedHorizontal(state, forward: false), isTrue);
        backwardPath.add(state.selection!);
      }
      expect(backwardPath, [
        _caret([4], 1),
        _caret([4], 0),
        _caret([3], 1),
        _caret([2], 1),
        _caret([1], 1),
        _caret([1], 0),
        _caret([0], 2),
      ]);
    });

    test(
      'stepping from a non-canonical gap left offset does not double-hop',
      () {
        final controller = _document([_thumb('1'), _thumb('2'), _thumb('3')]);
        final state = controller.state;

        // 点在第 2 张左半边时落点在 ([1], 0)，与 ([0], 1) 处于同一道空隙。
        state.selection = _caret([1], 0);
        expect(moveDiaryEmbedHorizontal(state, forward: true), isTrue);
        expect(state.selection, _caret([1], 1));

        state.selection = _caret([1], 0);
        expect(moveDiaryEmbedHorizontal(state, forward: false), isTrue);
        expect(state.selection, _caret([0], 0));
      },
    );

    test('handles document boundaries, mixed video thumbnails, standalone '
        'embeds and collapsed toggles without throwing', () {
      final controller = _document([
        _thumb('1'),
        _videoThumb('clip'),
        _thumb('3'),
        _divider(),
        {
          'type': 'toggle_list',
          'data': {
            'delta': [
              {'insert': 'closed'},
            ],
            'collapsed': true,
          },
          'children': [_image('hidden')],
        },
        _image('full'),
      ]);
      final state = controller.state;

      // 文首按 ← 不越界、不交给上游抛异常。
      state.selection = _caret([0], 0);
      expect(moveDiaryEmbedHorizontal(state, forward: false), isTrue);
      expect(state.selection, _caret([0], 0));

      // 混合视频小图同排步进。
      expect(moveDiaryEmbedHorizontal(state, forward: true), isTrue);
      expect(state.selection, _caret([0], 1));
      expect(moveDiaryEmbedHorizontal(state, forward: true), isTrue);
      expect(state.selection, _caret([1], 1));
      expect(moveDiaryEmbedHorizontal(state, forward: true), isTrue);
      expect(state.selection, _caret([2], 1));

      // 离开小图排进入独立分隔线左右两侧。
      expect(moveDiaryEmbedHorizontal(state, forward: true), isTrue);
      expect(state.selection, _caret([3], 0));
      expect(moveDiaryEmbedHorizontal(state, forward: true), isTrue);
      expect(state.selection, _caret([3], 1));

      // 折叠块收起时跳过其隐藏子块直接进出大图。
      state.selection = _caret([4], 6);
      expect(moveDiaryEmbedHorizontal(state, forward: true), isTrue);
      expect(state.selection, _caret([5], 0));
      expect(moveDiaryEmbedHorizontal(state, forward: true), isTrue);
      expect(state.selection, _caret([5], 1));
      // 文末按 → 不越界。
      expect(moveDiaryEmbedHorizontal(state, forward: true), isTrue);
      expect(state.selection, _caret([5], 1));
    });

    test('Home and End jump to row start and row end', () {
      final controller = _document([_thumb('1'), _thumb('2'), _thumb('3')]);
      final state = controller.state;
      state.selection = _caret([1], 1);

      expect(moveDiaryEmbedLineEdge(state, toEnd: false), isTrue);
      expect(state.selection, _caret([0], 0));
      expect(moveDiaryEmbedLineEdge(state, toEnd: true), isTrue);
      expect(state.selection, _caret([2], 1));
    });

    test('vertical arrows preserve column across consecutive thumbnail rows '
        'and clamp on shorter rows', () {
      final controller = _document([
        _thumb('1'),
        _thumb('2'),
        _thumb('3'),
        _thumb('4'),
        _thumb('5'),
      ]);
      final state = controller.state;

      // 第 1 排槽位 3（行尾）按 ↓ 落到第 2 排最大槽位 2（行尾）。
      state.selection = _caret([2], 1);
      expect(moveDiaryEmbedVertical(state, up: false), isTrue);
      expect(state.selection, _caret([4], 1));

      // 第 2 排槽位 2 按 ↑ 回到第 1 排槽位 2（第 2、3 张之间）。
      expect(moveDiaryEmbedVertical(state, up: true), isTrue);
      expect(state.selection, _caret([1], 1));

      // 首排按 ↑ 退到行首，末排按 ↓ 退到行尾。
      expect(moveDiaryEmbedVertical(state, up: true), isTrue);
      expect(state.selection, _caret([0], 0));
      state.selection = _caret([3], 0);
      expect(moveDiaryEmbedVertical(state, up: false), isTrue);
      expect(state.selection, _caret([4], 1));
    });

    test('Shift arrows extend and shrink selection across thumbnails in both '
        'directions', () {
      final controller = _document([_thumb('1'), _thumb('2'), _thumb('3')]);
      final state = controller.state;

      // 从行首向右逐张扩选再向左回缩。
      state.selection = _caret([0], 0);
      expect(
        moveDiaryEmbedHorizontal(state, forward: true, extend: true),
        isTrue,
      );
      expect(
        state.selection,
        af.Selection(
          start: af.Position(path: [0], offset: 0),
          end: af.Position(path: [0], offset: 1),
        ),
      );
      expect(
        moveDiaryEmbedHorizontal(state, forward: true, extend: true),
        isTrue,
      );
      expect(
        state.selection,
        af.Selection(
          start: af.Position(path: [0], offset: 0),
          end: af.Position(path: [1], offset: 1),
        ),
      );
      expect(
        moveDiaryEmbedHorizontal(state, forward: false, extend: true),
        isTrue,
      );
      expect(
        state.selection,
        af.Selection(
          start: af.Position(path: [0], offset: 0),
          end: af.Position(path: [0], offset: 1),
        ),
      );
      expect(
        moveDiaryEmbedHorizontal(state, forward: false, extend: true),
        isTrue,
      );
      expect(state.selection, _caret([0], 0));

      // 从行尾向左逐张扩选再向右回缩，每次只多选一张。
      state.selection = _caret([2], 1);
      expect(
        moveDiaryEmbedHorizontal(state, forward: false, extend: true),
        isTrue,
      );
      expect(
        state.selection,
        af.Selection(
          start: af.Position(path: [2], offset: 1),
          end: af.Position(path: [2], offset: 0),
        ),
      );
      expect(
        moveDiaryEmbedHorizontal(state, forward: false, extend: true),
        isTrue,
      );
      expect(
        state.selection,
        af.Selection(
          start: af.Position(path: [2], offset: 1),
          end: af.Position(path: [1], offset: 0),
        ),
      );
      expect(
        moveDiaryEmbedHorizontal(state, forward: true, extend: true),
        isTrue,
      );
      expect(
        state.selection,
        af.Selection(
          start: af.Position(path: [2], offset: 1),
          end: af.Position(path: [2], offset: 0),
        ),
      );
      expect(
        moveDiaryEmbedHorizontal(state, forward: true, extend: true),
        isTrue,
      );
      expect(state.selection, _caret([2], 1));

      // 非折叠选区未按 Shift 时交给上游折叠，不吞掉。
      state.selection = af.Selection(
        start: af.Position(path: [0], offset: 0),
        end: af.Position(path: [1], offset: 1),
      );
      expect(moveDiaryEmbedHorizontal(state, forward: true), isFalse);
    });

    test(
      'extending from the gap between A and B selects only B and cut keeps A',
      () async {
        String? clipboardText;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'Clipboard.setData') {
                clipboardText = (call.arguments as Map)['text'] as String?;
              }
              if (call.method == 'Clipboard.getData') {
                return {'text': clipboardText};
              }
              return null;
            });
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('pasteboard'),
              (_) async => null,
            );
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null);
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(
                const MethodChannel('pasteboard'),
                null,
              );
        });

        final controller = _document([_thumb('a'), _thumb('b'), _thumb('c')]);
        final state = controller.state;

        // 光标停在 A 与 B 之间的间隙（A:1），按一次 Shift+→ 只选中 B（B:0 → B:1）。
        state.selection = _caret([0], 1);
        expect(
          moveDiaryEmbedHorizontal(state, forward: true, extend: true),
          isTrue,
        );
        expect(
          state.selection,
          af.Selection(
            start: af.Position(path: [1], offset: 0),
            end: af.Position(path: [1], offset: 1),
          ),
        );

        // 剪切只删 B、保留 A 与 C；剪贴板粘回另一篇日记也只包含 B。
        await DiaryEditorClipboard.cut(controller);
        expect(
          controller.document.root.children.map((n) => n.attributes['url']),
          ['/missing/a.jpg', '/missing/c.jpg'],
        );
        final pasted = DiaryEditorController();
        addTearDown(pasted.dispose);
        await DiaryEditorClipboard.paste(pasted);
        expect(
          pasted.document.root.children
              .where((n) => n.type == 'image')
              .map((n) => n.attributes['url']),
          ['/missing/b.jpg'],
        );

        // 撤销恢复 A、B、C；再从 A:1 按两次 Shift+→ 选中 B、C 后剪切，A 仍保留。
        controller.undo();
        expect(
          controller.document.root.children.map((n) => n.attributes['url']),
          ['/missing/a.jpg', '/missing/b.jpg', '/missing/c.jpg'],
        );
        state.selection = _caret([0], 1);
        expect(
          moveDiaryEmbedHorizontal(state, forward: true, extend: true),
          isTrue,
        );
        expect(
          moveDiaryEmbedHorizontal(state, forward: true, extend: true),
          isTrue,
        );
        expect(
          state.selection,
          af.Selection(
            start: af.Position(path: [1], offset: 0),
            end: af.Position(path: [2], offset: 1),
          ),
        );
        // 回缩两次应回到 A:1 间隙。
        expect(
          moveDiaryEmbedHorizontal(state, forward: false, extend: true),
          isTrue,
        );
        expect(
          state.selection,
          af.Selection(
            start: af.Position(path: [1], offset: 0),
            end: af.Position(path: [1], offset: 1),
          ),
        );
        expect(
          moveDiaryEmbedHorizontal(state, forward: false, extend: true),
          isTrue,
        );
        expect(state.selection, _caret([0], 1));

        // Shift+End 从 A:1 起选只选中 B、C，剪切同样保留 A。
        expect(
          moveDiaryEmbedLineEdge(state, toEnd: true, extend: true),
          isTrue,
        );
        expect(
          state.selection,
          af.Selection(
            start: af.Position(path: [1], offset: 0),
            end: af.Position(path: [2], offset: 1),
          ),
        );
        await DiaryEditorClipboard.cut(controller);
        expect(
          controller.document.root.children.map((n) => n.attributes['url']),
          ['/missing/a.jpg'],
        );

        // 即使外部（如把手拖动）直接写入 A:1 → B:1 的间隙选区，剪切也保留 A。
        final direct = _document([_thumb('a'), _thumb('b'), _thumb('c')]);
        direct.select(
          af.Selection(
            start: af.Position(path: [0], offset: 1),
            end: af.Position(path: [1], offset: 1),
          ),
        );
        expect(
          diaryTrimEmbedGapSelection(direct.state, direct.selection!),
          af.Selection(
            start: af.Position(path: [1], offset: 0),
            end: af.Position(path: [1], offset: 1),
          ),
        );
        await DiaryEditorClipboard.cut(direct);
        expect(direct.document.root.children.map((n) => n.attributes['url']), [
          '/missing/a.jpg',
          '/missing/c.jpg',
        ]);

        // 文字与嵌入块混合选区剪切不触发上游 deleteText 断言，剩余文字完好。
        final mixed = _document([_p('hello'), _thumb('a'), _p('world')]);
        mixed.select(
          af.Selection(
            start: af.Position(path: [0], offset: 2),
            end: af.Position(path: [1], offset: 1),
          ),
        );
        await DiaryEditorClipboard.cut(mixed);
        expect(mixed.document.root.children.length, 2);
        expect(mixed.document.root.children[0].delta!.toPlainText(), 'he');
        expect(mixed.document.root.children[1].delta!.toPlainText(), 'world');

        final leadingEmbed = _document([_thumb('a'), _p('world')]);
        leadingEmbed.select(
          af.Selection(
            start: af.Position(path: [0], offset: 0),
            end: af.Position(path: [1], offset: 2),
          ),
        );
        await DiaryEditorClipboard.cut(leadingEmbed);
        expect(leadingEmbed.document.root.children.length, 1);
        expect(
          leadingEmbed.document.root.children[0].delta!.toPlainText(),
          'rld',
        );

        // 全文小图全选后剪切：补一个空段落、不抛异常，且一步撤销恢复全部小图。
        final allThumbs = _document([_thumb('a'), _thumb('b'), _thumb('c')]);
        allThumbs.select(
          af.Selection(
            start: af.Position(path: [0], offset: 0),
            end: af.Position(path: [2], offset: 1),
          ),
        );
        await DiaryEditorClipboard.cut(allThumbs);
        expect(allThumbs.document.root.children.length, 1);
        expect(allThumbs.document.root.children[0].type, 'paragraph');
        expect(allThumbs.selection, _caret([0], 0));
        allThumbs.undo();
        expect(
          allThumbs.document.root.children.map((n) => n.attributes['url']),
          ['/missing/a.jpg', '/missing/b.jpg', '/missing/c.jpg'],
        );

        // 段落末尾按 Shift+→ 跨过独立图片再按 Shift+←，应回到原段落末尾而非图片左侧；
        // 剪切该选区时只删图片且保留原段落文字、剪贴板只含该图片。
        final paraThenImg = _document([_p('hello'), _image('solo')]);
        paraThenImg.select(_caret([0], 5));
        expect(
          moveDiaryEmbedHorizontal(
            paraThenImg.state,
            forward: true,
            extend: true,
          ),
          isTrue,
        );
        expect(
          paraThenImg.selection,
          af.Selection(
            start: af.Position(path: [0], offset: 5),
            end: af.Position(path: [1], offset: 1),
          ),
        );
        expect(
          moveDiaryEmbedHorizontal(
            paraThenImg.state,
            forward: false,
            extend: true,
          ),
          isTrue,
        );
        expect(paraThenImg.selection, _caret([0], 5));
        expect(
          moveDiaryEmbedHorizontal(
            paraThenImg.state,
            forward: true,
            extend: true,
          ),
          isTrue,
        );
        await DiaryEditorClipboard.cut(paraThenImg);
        expect(paraThenImg.document.root.children.length, 1);
        expect(
          paraThenImg.document.root.children[0].delta!.toPlainText(),
          'hello',
        );
        expect(paraThenImg.selection, _caret([0], 5));
        final pastedSolo = DiaryEditorController();
        addTearDown(pastedSolo.dispose);
        await DiaryEditorClipboard.paste(pastedSolo);
        expect(
          pastedSolo.document.root.children
              .where((n) => n.type == 'image')
              .map((n) => n.attributes['url']),
          ['/missing/solo.jpg'],
        );

        // 对称：图片后紧跟段落开头按 Shift+← 再按 Shift+→，回到原段落开头。
        final imgThenPara = _document([_image('solo'), _p('world')]);
        imgThenPara.select(_caret([1], 0));
        expect(
          moveDiaryEmbedHorizontal(
            imgThenPara.state,
            forward: false,
            extend: true,
          ),
          isTrue,
        );
        expect(
          imgThenPara.selection,
          af.Selection(
            start: af.Position(path: [1], offset: 0),
            end: af.Position(path: [0], offset: 0),
          ),
        );
        expect(
          moveDiaryEmbedHorizontal(
            imgThenPara.state,
            forward: true,
            extend: true,
          ),
          isTrue,
        );
        expect(imgThenPara.selection, _caret([1], 0));
      },
    );

    test(
      'deleting a table selection ending at a trailing image left edge keeps '
      'the unhighlighted image on both keyboard and IME paths',
      () async {
        Map<String, Object?> tableBlock(String cellText) => {
          'type': kDiaryBlockTable,
          'data': {'colsLen': 1, 'rowsLen': 1},
          'children': [
            {
              'type': kDiaryBlockTableCell,
              'data': {'colPosition': 0, 'rowPosition': 0},
              'children': [_p(cellText)],
            },
          ],
        };

        // 1. 直接调用 deleteDiaryTableSelection（硬键盘表格退格 / Delete 共用）。
        final hard = _document([tableBlock('hello'), _image('after')]);
        hard.select(
          af.Selection(
            start: af.Position(path: [0, 0, 0], offset: 2),
            end: af.Position(path: [1], offset: 0),
          ),
        );
        final backspace = diaryTableCommandShortcuts().firstWhere(
          (event) => event.key == 'diary_table_backspace',
        );
        expect(backspace.handler(hard.state), KeyEventResult.handled);
        await Future<void>.delayed(Duration.zero);
        expect(hard.document.root.children.length, 2);
        expect(
          hard.document.root.children[1].attributes['url'],
          '/missing/after.jpg',
        );
        expect(hard.document.nodeAtPath([0, 0, 0])!.delta!.toPlainText(), 'he');

        // 2. 软键盘表格拦截器退格同样保留末尾未选中的图片。
        final soft = _document([tableBlock('hello'), _image('after')]);
        soft.select(
          af.Selection(
            start: af.Position(path: [0, 0, 0], offset: 1),
            end: af.Position(path: [1], offset: 0),
          ),
        );
        final tableInterceptor = DiaryTableKeyboardInterceptor();
        expect(
          await tableInterceptor.interceptDelete(
            const TextEditingDeltaDeletion(
              oldText: 'hello',
              deletedRange: TextRange.collapsed(0),
              selection: TextSelection.collapsed(offset: 0),
              composing: TextRange.empty,
            ),
            soft.state,
          ),
          isTrue,
        );
        expect(soft.document.root.children.length, 2);
        expect(
          soft.document.root.children[1].attributes['url'],
          '/missing/after.jpg',
        );
        expect(soft.document.nodeAtPath([0, 0, 0])!.delta!.toPlainText(), 'h');

        // 3. 图片右侧（offset 1）拖进紧随其后的表格格子里再删，同样保留图片。
        final leading = _document([_image('before'), tableBlock('hello')]);
        leading.select(
          af.Selection(
            start: af.Position(path: [0], offset: 1),
            end: af.Position(path: [1, 0, 0], offset: 3),
          ),
        );
        expect(
          await deleteDiaryTableSelection(leading.state, leading.selection!),
          isTrue,
        );
        expect(leading.document.root.children.length, 2);
        expect(
          leading.document.root.children[0].attributes['url'],
          '/missing/before.jpg',
        );
        expect(
          leading.document.nodeAtPath([1, 0, 0])!.delta!.toPlainText(),
          'lo',
        );
      },
    );
  });

  group('in the editor', () {
    const appearance = DiaryTextAppearance(typography: DiaryTypography());

    Future<FocusNode> pump(
      WidgetTester tester,
      DiaryEditorController controller, {
      af.Selection? selection,
      Widget? header,
      double width = 400,
    }) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final focus = FocusNode();
      addTearDown(focus.dispose);
      if (selection != null) controller.select(selection);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            diaryCodeBlockStyleProvider.overrideWith(() => _CodeStyle()),
          ],
          child: MaterialApp(
            theme: expressiveTestTheme(Brightness.light),
            locale: const Locale('zh'),
            localizationsDelegates: const [
              ...AppLocalizations.localizationsDelegates,
              af.AppFlowyEditorLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: DiaryEditor(
                controller: controller,
                appearance: appearance,
                focusNode: focus,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                header: header,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      focus.requestFocus();
      await tester.pumpAndSettle();
      return focus;
    }

    Future<void> unmount(WidgetTester tester) async {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    }

    testWidgets(
      'soft keyboard cursor keys move between thumbnails, across rows and '
      'extend selection in select mode',
      (tester) async {
        final controller = _document([
          _p('hello world'),
          _thumb('1'),
          _thumb('2'),
          _thumb('3'),
          _thumb('4'),
          _p('end'),
        ]);
        await pump(tester, controller, selection: _caret([1], 0));
        // 模拟软键盘保持打开。
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);

        // 向右逐张穿过第 1 排小图到行尾，再进入第 2 排。
        await sendSoftKeyboardKey(tester, SoftKeyboardKey.arrowRight);
        expect(controller.selection, _caret([1], 1));
        await sendSoftKeyboardKey(tester, SoftKeyboardKey.arrowRight);
        expect(controller.selection, _caret([2], 1));
        await sendSoftKeyboardKey(tester, SoftKeyboardKey.arrowRight);
        expect(controller.selection, _caret([3], 1));
        await sendSoftKeyboardKey(tester, SoftKeyboardKey.arrowRight);
        expect(controller.selection, _caret([4], 0));

        // 向上回到第 1 排行首，再向上回到上一段。
        await sendSoftKeyboardKey(tester, SoftKeyboardKey.arrowUp);
        expect(controller.selection, _caret([1], 0));
        await sendSoftKeyboardKey(tester, SoftKeyboardKey.arrowUp);
        expect(controller.selection?.end.path, [0]);

        // 向下落回第 1 排小图，Home / End 切行首与行尾。
        await sendSoftKeyboardKey(tester, SoftKeyboardKey.arrowDown);
        expect(controller.selection?.end.path, [1]);
        await sendSoftKeyboardKey(tester, SoftKeyboardKey.end);
        expect(controller.selection, _caret([3], 1));
        await sendSoftKeyboardKey(tester, SoftKeyboardKey.home);
        expect(controller.selection, _caret([1], 0));

        // 软键盘“选择”模式在小图之间扩选。
        await sendSoftKeyboardKey(
          tester,
          SoftKeyboardKey.arrowRight,
          selecting: true,
        );
        await sendSoftKeyboardKey(
          tester,
          SoftKeyboardKey.arrowRight,
          selecting: true,
        );
        expect(
          controller.selection,
          af.Selection(
            start: af.Position(path: [1], offset: 0),
            end: af.Position(path: [2], offset: 1),
          ),
        );
        expect(tester.takeException(), isNull);
        await unmount(tester);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'cursor drag lookup reaches both row start and row end on a trailing '
      'three-thumbnail row with header',
      (tester) async {
        // 带页头且文末紧跟一排三张小图：复现上游 visibleRangeNotifier 截掉第 3
        // 张，以及 getSelectionInRange 写死 0..1 导致到不了行首的问题。
        final controller = _document([_thumb('1'), _thumb('2'), _thumb('3')]);
        await pump(
          tester,
          controller,
          selection: _caret([1], 1),
          header: const SizedBox(height: 60),
        );
        final first = _squareOf(tester, controller, 0);
        final third = _squareOf(tester, controller, 2);
        final firstBlock = _block(controller, 0).rect;
        final thirdBlock = _block(controller, 2).rect;
        final service = controller.state.service.selectionService;
        final panStart = first.center;

        af.Position? dragEndAt(Offset point) => service
            .getNodeInOffset(point)
            ?.selectable
            ?.getSelectionInRange(panStart, point)
            .end;

        // 拖到第一张左半边、左边距以及底部留白（水滴把手拖动落点）都能到行首。
        expect(
          dragEndAt(Offset(first.left + 8, first.center.dy)),
          _caret([0], 0).end,
        );
        expect(
          dragEndAt(Offset(first.left - 8, first.center.dy)),
          _caret([0], 0).end,
        );
        expect(
          dragEndAt(Offset(first.left + 8, firstBlock.bottom - 2)),
          _caret([0], 0).end,
        );

        // 拖到第三张右半边、右边距以及顶部留白都能到行尾。
        expect(
          dragEndAt(Offset(third.right - 8, third.center.dy)),
          _caret([2], 1).end,
        );
        expect(
          dragEndAt(Offset(third.right + 8, third.center.dy)),
          _caret([2], 1).end,
        );
        expect(
          dragEndAt(Offset(third.right - 8, thirdBlock.top + 2)),
          _caret([2], 1).end,
        );

        // iOS 单击（getWordEdgeInOffset）同样能落到行首与行尾。
        expect(
          _block(controller, 0).selectable!.getWordEdgeInOffset(
            Offset(first.left + 8, first.center.dy),
          ),
          _caret([0], 0),
        );
        expect(
          _block(controller, 2).selectable!.getWordEdgeInOffset(
            Offset(third.right - 8, third.center.dy),
          ),
          _caret([2], 1),
        );

        // 点按行尾右侧空白处光标落到第三张右侧。
        await tester.tapAt(Offset(third.right + 8, third.center.dy));
        await tester.pump();
        expect(controller.selection, _caret([2], 1));
        await unmount(tester);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'floating cursor fallback moves the caret across thumbnails to row start '
      'and row end when Android has no collapsed handle key',
      (tester) async {
        final controller = _document([_thumb('1'), _thumb('2'), _thumb('3')]);
        await pump(
          tester,
          controller,
          selection: _caret([1], 0),
          header: const SizedBox(height: 60),
        );
        final first = _squareOf(tester, controller, 0);
        final second = _squareOf(tester, controller, 1);
        final third = _squareOf(tester, controller, 2);
        final interceptor = DiaryEmbedKeyboardInterceptor();

        expect(
          await interceptor.interceptFloatingCursor(
            RawFloatingCursorPoint(state: FloatingCursorDragState.Start),
            controller.state,
          ),
          isTrue,
        );
        // 向左滑到第一张左半边 → 行首。
        expect(
          await interceptor.interceptFloatingCursor(
            RawFloatingCursorPoint(
              state: FloatingCursorDragState.Update,
              offset: Offset(first.left + 6 - second.left, 0),
            ),
            controller.state,
          ),
          isTrue,
        );
        expect(controller.selection, _caret([0], 0));

        // 向右滑到第三张右半边 → 行尾。
        expect(
          await interceptor.interceptFloatingCursor(
            RawFloatingCursorPoint(
              state: FloatingCursorDragState.Update,
              offset: Offset(third.right - 6 - second.left, 0),
            ),
            controller.state,
          ),
          isTrue,
        );
        expect(controller.selection, _caret([2], 1));

        expect(
          await interceptor.interceptFloatingCursor(
            RawFloatingCursorPoint(state: FloatingCursorDragState.End),
            controller.state,
          ),
          isTrue,
        );
        // 跨块选区起点落在 A 右侧（A:1 → B:1）或终点落在 C 左侧（B:0 → C:0）时，
        // 未覆盖图片返回单条 0 宽边缘矩形：BlockSelectionArea 不绘制高亮底色，
        // MobileSelectionServiceWidget 仍能据此在端点绘制选区把手。
        final gapStartSelection = af.Selection(
          start: af.Position(path: [0], offset: 1),
          end: af.Position(path: [1], offset: 1),
        );
        final aRects = _block(
          controller,
          0,
        ).selectable!.getRectsInSelection(gapStartSelection);
        expect(aRects, hasLength(1));
        expect(aRects.single.width, 0);
        expect(aRects.single.height, greaterThan(0));
        expect(
          _block(controller, 0).selectable!.getRectsInSelection(
            af.Selection.collapsed(af.Position(path: [0], offset: 1)),
          ),
          aRects,
        );
        final bRects = _block(
          controller,
          1,
        ).selectable!.getRectsInSelection(gapStartSelection);
        expect(bRects, hasLength(1));
        expect(bRects.single.width, greaterThan(0));

        final gapEndSelection = af.Selection(
          start: af.Position(path: [1], offset: 0),
          end: af.Position(path: [2], offset: 0),
        );
        final cRects = _block(
          controller,
          2,
        ).selectable!.getRectsInSelection(gapEndSelection);
        expect(cRects, hasLength(1));
        expect(cRects.single.width, 0);
        expect(cRects.single.height, greaterThan(0));
        await unmount(tester);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'RTL paragraph after an embed maps physical arrows to logical direction '
      'before crossing into adjacent embeds',
      (tester) async {
        final controller = _document([
          _image('before'),
          {
            'type': 'paragraph',
            'data': {
              'textDirection': 'rtl',
              'delta': [
                {'insert': 'مرحبا'},
              ],
            },
          },
          _image('after'),
        ]);
        await pump(tester, controller, selection: _caret([1], 0));
        expect(
          _block(controller, 1).selectable?.textDirection(),
          TextDirection.rtl,
        );

        // 逻辑起点（视觉右侧）按 ← 应进入 RTL 文字内部，不跳回上一张图。
        expect(
          moveDiaryEmbedHorizontal(controller.state, forward: false),
          isFalse,
        );
        await sendSoftKeyboardKey(tester, SoftKeyboardKey.arrowLeft);
        expect(controller.selection, _caret([1], 1));

        // 回到逻辑起点按 →（视觉向右）才跨回上一张图右侧。
        controller.select(_caret([1], 0));
        await tester.pump();
        await sendSoftKeyboardKey(tester, SoftKeyboardKey.arrowRight);
        expect(controller.selection, _caret([0], 1));

        // 逻辑终点（视觉左侧）按 → 应退回 RTL 文字内部，不跳进下一张图。
        controller.select(_caret([1], 5));
        await tester.pump();
        expect(
          moveDiaryEmbedHorizontal(controller.state, forward: true),
          isFalse,
        );
        await sendSoftKeyboardKey(tester, SoftKeyboardKey.arrowRight);
        expect(controller.selection, _caret([1], 4));

        // 回到逻辑终点按 ←（视觉向左）才跨进下一张图左侧。
        controller.select(_caret([1], 5));
        await tester.pump();
        await sendSoftKeyboardKey(tester, SoftKeyboardKey.arrowLeft);
        expect(controller.selection, _caret([2], 0));

        // Shift+← 在逻辑起点扩选文字，Shift+→ 才选中上一张图。
        controller.select(_caret([1], 0));
        await tester.pump();
        expect(
          moveDiaryEmbedHorizontal(
            controller.state,
            forward: false,
            extend: true,
          ),
          isFalse,
        );
        expect(
          moveDiaryEmbedHorizontal(
            controller.state,
            forward: true,
            extend: true,
          ),
          isTrue,
        );
        expect(
          controller.selection,
          af.Selection(
            start: af.Position(path: [1], offset: 0),
            end: af.Position(path: [0], offset: 0),
          ),
        );
        await unmount(tester);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'replacing a selected thumbnail via IME multiline paste splits lines and '
      'converts Markdown instead of flattening into one paragraph',
      (tester) async {
        final controller = _document([_thumb('a'), _thumb('b'), _thumb('c')]);
        await pump(tester, controller, selection: _caret([0], 1));
        // 模拟软键盘在嵌入块旁连接输入法，再以选择模式选中 B（[1]:0 → [1]:1）。
        expect(DiaryEmbedCaretInput.attach(controller.state), isTrue);
        await tester.pump();
        expect(
          moveDiaryEmbedHorizontal(
            controller.state,
            forward: true,
            extend: true,
          ),
          isTrue,
        );
        await tester.pump();

        // 通过编辑器的输入法拦截链提交多行纯文本：应替换 B 并拆为两段，保留 A、C。
        const multiline = '第一行\n第二行';
        final state = tester.testTextInput.editingState!;
        final oldText = state['text'] as String;
        final caret = state['selectionBase'] as int;
        tester.testTextInput.updateEditingValue(
          TextEditingValue(
            text:
                '${oldText.substring(0, caret)}$multiline${oldText.substring(caret)}',
            selection: TextSelection.collapsed(
              offset: caret + multiline.length,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(controller.document.root.children.map((n) => n.type).toList(), [
          'image',
          'paragraph',
          'paragraph',
          'image',
        ]);
        expect(
          controller.document.root.children[0].attributes['url'],
          '/missing/a.jpg',
        );
        expect(
          controller.document.root.children[1].delta!.toPlainText(),
          '第一行',
        );
        expect(
          controller.document.root.children[2].delta!.toPlainText(),
          '第二行',
        );
        expect(
          controller.document.root.children[3].attributes['url'],
          '/missing/c.jpg',
        );

        // 选中最后一张小图 C 后提交多行 Markdown：应转为标题与列表。
        controller.select(
          af.Selection(
            start: af.Position(path: [3], offset: 0),
            end: af.Position(path: [3], offset: 1),
          ),
        );
        await tester.pumpAndSettle();
        const markdown = '# 标题\n- 条目';
        final state2 = tester.testTextInput.editingState!;
        final oldText2 = state2['text'] as String;
        final caret2 = state2['selectionBase'] as int;
        tester.testTextInput.updateEditingValue(
          TextEditingValue(
            text:
                '${oldText2.substring(0, caret2)}$markdown${oldText2.substring(caret2)}',
            selection: TextSelection.collapsed(
              offset: caret2 + markdown.length,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(controller.document.root.children.map((n) => n.type).toList(), [
          'image',
          'paragraph',
          'paragraph',
          'heading',
          'bulleted_list',
        ]);
        expect(controller.document.root.children[3].delta!.toPlainText(), '标题');
        expect(controller.document.root.children[4].delta!.toPlainText(), '条目');
        expect(tester.takeException(), isNull);
        await unmount(tester);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'floating cursor fallback auto-scrolls at viewport edges in a long diary '
      'and moves the caret onto off-screen lines',
      (tester) async {
        final controller = _document([
          for (var i = 0; i < 60; i++) _p('line number $i here'),
        ]);
        await pump(tester, controller, selection: _caret([5], 4));
        final relay = tester
            .widget<DiaryEditorSelectionGestures>(
              find.byType(DiaryEditorSelectionGestures),
            )
            .floatingCursorRelay;
        expect(relay, isNotNull);
        final interceptor = DiaryEmbedKeyboardInterceptor(
          floatingCursorRelay: relay,
        );
        final position = controller.state.scrollableState!.position;
        final initialPixels = position.pixels;

        Future<void> hold(Duration duration) async {
          for (
            var t = Duration.zero;
            t < duration;
            t += const Duration(milliseconds: 16)
          ) {
            await tester.pump(const Duration(milliseconds: 16));
          }
        }

        // 启动浮动光标并拖到可见区域底边外侧，保持不动应持续向下滚动并移动光标。
        expect(
          await interceptor.interceptFloatingCursor(
            RawFloatingCursorPoint(state: FloatingCursorDragState.Start),
            controller.state,
          ),
          isTrue,
        );
        // 首次 0 位移事件不应触发自动滚动。
        expect(
          await interceptor.interceptFloatingCursor(
            RawFloatingCursorPoint(
              state: FloatingCursorDragState.Update,
              offset: Offset.zero,
            ),
            controller.state,
          ),
          isTrue,
        );
        await hold(const Duration(milliseconds: 200));
        expect(position.pixels, initialPixels);

        expect(
          await interceptor.interceptFloatingCursor(
            RawFloatingCursorPoint(
              state: FloatingCursorDragState.Update,
              offset: const Offset(0, 720),
            ),
            controller.state,
          ),
          isTrue,
        );
        await hold(const Duration(seconds: 2));
        expect(position.pixels, greaterThan(initialPixels + 200));
        expect(controller.selection!.end.path.first, greaterThan(25));

        expect(
          await interceptor.interceptFloatingCursor(
            RawFloatingCursorPoint(state: FloatingCursorDragState.End),
            controller.state,
          ),
          isTrue,
        );
        expect(relay!.isActive, isFalse);

        // 再从当前位置向上拖到可见区顶边，应滚回文首并把光标带到首行。
        expect(
          await interceptor.interceptFloatingCursor(
            RawFloatingCursorPoint(state: FloatingCursorDragState.Start),
            controller.state,
          ),
          isTrue,
        );
        expect(
          await interceptor.interceptFloatingCursor(
            RawFloatingCursorPoint(
              state: FloatingCursorDragState.Update,
              offset: const Offset(0, -720),
            ),
            controller.state,
          ),
          isTrue,
        );
        await hold(const Duration(seconds: 3));
        expect(position.pixels, position.minScrollExtent);
        expect(controller.selection!.end.path, [0]);

        expect(
          await interceptor.interceptFloatingCursor(
            RawFloatingCursorPoint(state: FloatingCursorDragState.End),
            controller.state,
          ),
          isTrue,
        );
        expect(tester.takeException(), isNull);
        await unmount(tester);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  });
}

class _CodeStyle extends DiaryCodeBlockStyleNotifier {
  @override
  DiaryCodeBlockStyle build() => DiaryCodeBlockStyle.defaults;
}
