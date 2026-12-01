import 'dart:convert';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/ui/ai/models/ai_preference_parts.dart';
import 'package:node_diary/ui/diaries/controllers/diary_ai_editing.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';

/// 写作助手写回正文：一次事务、一步撤销；保留块类型；跨块替换；插在下方。
void main() {
  DiaryEditorController controllerWith(List<Map<String, Object?>> children) =>
      DiaryEditorController.fromContent(
        jsonEncode({
          'document': {'type': 'page', 'children': children},
        }),
      );

  Map<String, Object?> block(String type, String text) => {
    'type': type,
    'data': {
      'delta': [
        {'insert': text},
      ],
    },
  };

  List<String> texts(DiaryEditorController controller) => [
    for (final node in walkDiaryEditorNodes(controller.document))
      if (node.delta != null) node.delta!.toPlainText(),
  ];

  List<String> types(DiaryEditorController controller) => [
    for (final node in controller.document.root.children) node.type,
  ];

  test('targets: selection, paragraph, before caret and document', () {
    final controller = controllerWith([
      block('paragraph', 'first line'),
      block('paragraph', 'second line'),
    ]);
    final range = af.Selection(
      start: af.Position(path: [0], offset: 6),
      end: af.Position(path: [1], offset: 6),
    );
    final selection = diaryAiTarget(
      controller,
      DiaryAiScope.selection,
      selection: range,
    )!;
    expect(selection.text, 'line\nsecond');

    final caret = af.Selection.collapsed(af.Position(path: [1], offset: 3));
    expect(
      diaryAiTarget(controller, DiaryAiScope.paragraph, selection: caret)!.text,
      'second line',
    );
    // 没有选区时“选中的文字”退回当前段落。
    expect(
      diaryAiTarget(
        controller,
        DiaryAiScope.selection,
        selection: caret,
      )!.scope,
      DiaryAiScope.paragraph,
    );
    expect(
      diaryAiTarget(
        controller,
        DiaryAiScope.beforeCaret,
        selection: caret,
      )!.text,
      'first line\nsec',
    );
    expect(
      diaryAiTarget(controller, DiaryAiScope.document)!.text,
      contains('second line'),
    );
    controller.dispose();
  });

  test(
    'a single-paragraph result merges into the block and keeps its type',
    () {
      final controller = controllerWith([
        block('bulleted_list', 'buy mlik now'),
      ]);
      final target = diaryAiTarget(
        controller,
        DiaryAiScope.selection,
        selection: af.Selection(
          start: af.Position(path: [0], offset: 4),
          end: af.Position(path: [0], offset: 8),
        ),
      )!;
      replaceDiaryAiTarget(controller, target, 'milk');
      expect(texts(controller), ['buy milk now']);
      expect(types(controller), ['bulleted_list']);
      controller.undo();
      expect(texts(controller), ['buy mlik now']);
      controller.dispose();
    },
  );

  test('replacing across blocks with markdown is one undo step', () {
    final controller = controllerWith([
      block('paragraph', 'keep A'),
      block('paragraph', 'old 1'),
      block('paragraph', 'old 2'),
      block('paragraph', 'keep B'),
    ]);
    final target = diaryAiTarget(
      controller,
      DiaryAiScope.selection,
      selection: af.Selection(
        start: af.Position(path: [1], offset: 0),
        end: af.Position(path: [2], offset: 5),
      ),
    )!;
    replaceDiaryAiTarget(controller, target, '- one\n- two');
    expect(texts(controller), ['keep A', 'one', 'two', 'keep B']);
    expect(types(controller), [
      'paragraph',
      'bulleted_list',
      'bulleted_list',
      'paragraph',
    ]);
    controller.undo();
    expect(texts(controller), ['keep A', 'old 1', 'old 2', 'keep B']);
    controller.dispose();
  });

  test('inserting below keeps the original and can be undone', () {
    final controller = controllerWith([
      block('paragraph', 'original'),
      block('paragraph', 'after'),
    ]);
    final target = diaryAiTarget(
      controller,
      DiaryAiScope.paragraph,
      selection: af.Selection.collapsed(af.Position(path: [0], offset: 2)),
    )!;
    insertDiaryAiBelow(controller, target, 'translated\n\nsecond paragraph');
    expect(texts(controller), [
      'original',
      'translated',
      'second paragraph',
      'after',
    ]);
    controller.undo();
    expect(texts(controller), ['original', 'after']);
    controller.dispose();
  });

  test(
    'cross-block replacement preserves unselected endpoint children and undo',
    () {
      for (final type in ['bulleted_list', 'toggle_list']) {
        for (final output in ['new text', '- one\n- two', '']) {
          final controller = controllerWith([
            block('paragraph', 'before old'),
            {
              ...block(type, 'selected tail'),
              'children': [
                {
                  ...block('paragraph', 'unselected child'),
                  'children': [block('paragraph', 'unselected grandchild')],
                },
              ],
            },
            block('paragraph', 'after'),
          ]);
          final original = controller.document.toJson();
          final target = diaryAiTarget(
            controller,
            DiaryAiScope.selection,
            selection: af.Selection(
              start: af.Position(path: [0], offset: 7),
              end: af.Position(path: [1], offset: 8),
            ),
          )!;
          replaceDiaryAiTarget(controller, target, output);
          expect(
            texts(controller),
            containsAllInOrder([
              'unselected child',
              'unselected grandchild',
              'after',
            ]),
          );
          expect(texts(controller).join('\n'), contains('tail'));
          controller.undo();
          expect(controller.document.toJson(), original);
          controller.dispose();
        }
      }
    },
  );

  test('ending inside a deleted subtree also preserves following siblings', () {
    final controller = controllerWith([
      block('paragraph', 'start'),
      {
        ...block('bulleted_list', 'selected parent'),
        'children': [
          {
            ...block('toggle_list', 'selected child'),
            'children': [block('paragraph', 'keep grandchild')],
          },
          block('paragraph', 'keep sibling'),
        ],
      },
    ]);
    final original = controller.document.toJson();
    final target = diaryAiTarget(
      controller,
      DiaryAiScope.selection,
      selection: af.Selection(
        start: af.Position(path: [0], offset: 0),
        end: af.Position(path: [1, 0], offset: 14),
      ),
    )!;
    replaceDiaryAiTarget(controller, target, 'new');
    expect(texts(controller), ['new', 'keep grandchild', 'keep sibling']);
    controller.undo();
    expect(controller.document.toJson(), original);
    controller.dispose();
  });

  test('a writing prompt goes in as the chosen block, ready to answer', () {
    for (final (style, type) in [
      (AiPromptInsertStyle.callout, 'callout'),
      (AiPromptInsertStyle.quote, 'quote'),
      (AiPromptInsertStyle.heading, 'heading'),
    ]) {
      final controller = controllerWith([block('paragraph', '')]);
      controller.select(
        af.Selection.collapsed(af.Position(path: [0], offset: 0)),
      );
      insertDiaryAiPrompt(controller, '今天最开心的事？', style);
      expect(types(controller), [type, 'paragraph']);
      expect(texts(controller), ['今天最开心的事？', '']);
      expect(controller.selection!.end.path, [1]);
      controller.undo();
      expect(texts(controller), ['']);
      controller.dispose();
    }
  });

  test('task list output becomes todo blocks', () {
    final nodes = diaryAiMarkdownNodes('- [ ] call mom\n- [x] pay rent');
    expect(nodes.map((node) => node.type), ['todo_list', 'todo_list']);
    expect(nodes.last.attributes['checked'], isTrue);
  });

  test('a stale target falls back to appending at the end', () {
    final controller = controllerWith([block('paragraph', 'only')]);
    final target = DiaryAiTarget(
      scope: DiaryAiScope.paragraph,
      selection: af.Selection(
        start: af.Position(path: [5], offset: 0),
        end: af.Position(path: [5], offset: 3),
      ),
      text: 'gone',
    );
    replaceDiaryAiTarget(controller, target, 'appended');
    expect(texts(controller), ['only', 'appended']);
    controller.dispose();
  });

  group('insertDiaryAiImageDescription & undoDiaryAiInsertedBlock', () {
    DiaryEditorController imageDoc() => controllerWith([
      {
        'type': 'image',
        'data': {'url': 'local/photo.jpg'},
      },
      block('paragraph', 'tail'),
    ]);

    test(
      'preserves block if user bolded, linked, changed type, or added child',
      () {
        // 1) 加粗：纯文本未变但富文本属性变化 → 撤销不删块。
        {
          final controller = imageDoc();
          final image = controller.document.root.children.first;
          final inserted = insertDiaryAiImageDescription(
            controller,
            text: 'A sunny park.',
            anchorNodeId: image.id,
          )!;
          final insertedNode = controller.document.nodeAtPath([1])!;
          controller.apply(
            controller.state.transaction
              ..formatText(insertedNode, 0, 1, {'bold': true}),
          );
          expect(undoDiaryAiInsertedBlock(controller, inserted), isFalse);
          expect(texts(controller), ['A sunny park.', 'tail']);
          controller.dispose();
        }

        // 2) 加链接：纯文本未变但带有 href 属性 → 撤销不删块。
        {
          final controller = imageDoc();
          final image = controller.document.root.children.first;
          final inserted = insertDiaryAiImageDescription(
            controller,
            text: 'A sunny park.',
            anchorNodeId: image.id,
          )!;
          final insertedNode = controller.document.nodeAtPath([1])!;
          controller.apply(
            controller.state.transaction
              ..formatText(insertedNode, 2, 5, {'href': 'https://example.com'}),
          );
          expect(undoDiaryAiInsertedBlock(controller, inserted), isFalse);
          expect(texts(controller), ['A sunny park.', 'tail']);
          controller.dispose();
        }

        // 3) 改为标题块：纯文本未变但节点类型变化 → 撤销不删块。
        {
          final controller = imageDoc();
          final image = controller.document.root.children.first;
          final inserted = insertDiaryAiImageDescription(
            controller,
            text: 'A sunny park.',
            anchorNodeId: image.id,
          )!;
          final insertedNode = controller.document.nodeAtPath([1])!;
          controller.apply(
            controller.state.transaction..updateNodeType(
              insertedNode,
              'heading',
              {...insertedNode.attributes, 'level': 2},
            ),
          );
          expect(undoDiaryAiInsertedBlock(controller, inserted), isFalse);
          expect(types(controller), ['image', 'heading', 'paragraph']);
          controller.dispose();
        }

        // 4) 新增子块：父块纯文本未变但 children 变化 → 撤销不删块。
        {
          final controller = imageDoc();
          final image = controller.document.root.children.first;
          final inserted = insertDiaryAiImageDescription(
            controller,
            text: 'A sunny park.',
            anchorNodeId: image.id,
          )!;
          controller.apply(
            controller.state.transaction
              ..insertNode([1, 0], af.paragraphNode(text: 'child note')),
          );
          expect(undoDiaryAiInsertedBlock(controller, inserted), isFalse);
          expect(controller.document.nodeAtPath([1])?.children, hasLength(1));
          controller.dispose();
        }
      },
    );

    test(
      'removes unmodified description after unrelated edit and shifts selection',
      () {
        final controller = imageDoc();
        final image = controller.document.root.children.first;
        final inserted = insertDiaryAiImageDescription(
          controller,
          text: 'A sunny park.',
          anchorNodeId: image.id,
        )!;
        final tail = controller.document.nodeAtPath([2])!;
        controller.apply(
          controller.state.transaction
            ..insertText(tail, 4, ' edited')
            ..afterSelection = af.Selection.collapsed(
              af.Position(path: [2], offset: 11),
            ),
        );
        expect(undoDiaryAiInsertedBlock(controller, inserted), isTrue);
        expect(texts(controller), ['tail edited']);
        expect(controller.selection?.end.path, [1]);
        expect(controller.selection?.end.offset, 11);
        controller.dispose();
      },
    );
  });
}
