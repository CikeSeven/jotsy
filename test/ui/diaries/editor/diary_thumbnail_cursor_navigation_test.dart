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
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_embed_navigation.dart';
import 'package:node_diary/ui/diaries/models/diary_code_block/diary_code_block_style.dart';
import 'package:node_diary/ui/diaries/models/diary_thumbnail_rows.dart';
import 'package:node_diary/ui/diaries/providers/diary_code_block_style_provider.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_text_appearance.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_embed_keys.dart';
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
