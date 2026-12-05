import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/ui/diaries/controllers/diary_comment_quote_anchor.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';

/// 引用评论选区提取与正文重定位引擎测试。
void main() {
  DiaryEditorController makeController(List<String> paragraphs) {
    final doc = af.Document(
      root: af.pageNode(
        children: <af.Node>[
          for (final text in paragraphs) af.paragraphNode(text: text),
        ],
      ),
    );
    return DiaryEditorController(document: doc, readOnly: true);
  }

  DiaryCommentRow makeComment(String id, DiaryCommentQuote quote) =>
      DiaryCommentRow(
        id: id.hashCode,
        commentId: id,
        diaryId: 'd-1',
        content: '批注 $id',
        createdAt: DateTime(2026, 4, 5),
        quote: encodeDiaryCommentQuote(quote),
      );

  group('buildDiaryCommentQuoteFromSelection', () {
    test(
      'extracts exact text, context and hints, trimming outer whitespace',
      () {
        final controller = makeController(<String>['今天天气真好，  我们去了海边  看日落。']);
        addTearDown(controller.dispose);
        controller.state.selection = af.Selection.single(
          path: <int>[0],
          startOffset: 7,
          endOffset: 17,
        ); // '  我们去了海边  '

        final quote = buildDiaryCommentQuoteFromSelection(controller);
        expect(quote, isNotNull);
        expect(quote!.text, '我们去了海边');
        expect(quote.prefix, '今天天气真好，  ');
        expect(quote.suffix, '  看日落。');
        expect(quote.blockIndex, 0);
        expect(quote.startOffset, 9);
        expect(quote.endOffset, 15);
      },
    );

    test(
      'supports multi-block selections and skips whitespace-only selections',
      () {
        final controller = makeController(<String>['第一段结尾', '第二段开头后续']);
        addTearDown(controller.dispose);

        // 空白选区返回 null。
        controller.state.selection = af.Selection.collapsed(
          af.Position(path: <int>[0], offset: 2),
        );
        expect(buildDiaryCommentQuoteFromSelection(controller), isNull);

        // 跨段落选区以 \n 连接。
        controller.state.selection = af.Selection(
          start: af.Position(path: <int>[0], offset: 3),
          end: af.Position(path: <int>[1], offset: 5),
        );
        final quote = buildDiaryCommentQuoteFromSelection(controller);
        expect(quote, isNotNull);
        expect(quote!.text, '结尾\n第二段开头');
        expect(quote.prefix, '第一段');
        expect(quote.suffix, '后续');
        expect(quote.blockIndex, 0);
        expect(quote.startOffset, 3);
        expect(quote.endOffset, 5);
      },
    );

    test('truncates long selection safely on grapheme cluster boundaries', () {
      final longText = '${'🌅' * 600}尾巴';
      final controller = makeController(<String>[longText]);
      addTearDown(controller.dispose);
      controller.state.selection = af.Selection.single(
        path: <int>[0],
        startOffset: 0,
        endOffset: longText.length,
      );

      final quote = buildDiaryCommentQuoteFromSelection(controller);
      expect(quote, isNotNull);
      expect(quote!.text.length, kDiaryCommentQuoteMaxLength * 2);
      // 紧随截断点之后的 suffix 应是完整的 emoji，不劈开代理对。
      expect(quote.suffix.startsWith('🌅'), isTrue);
    });
  });

  group('DiaryQuoteAnchorIndex.resolve', () {
    test('disambiguates duplicate phrases using prefix, suffix and hints', () {
      final controller = makeController(<String>['早上很开心。', '中午很开心。', '晚上很开心。']);
      addTearDown(controller.dispose);

      final comment = makeComment(
        'c-mid',
        const DiaryCommentQuote(
          text: '很开心',
          prefix: '中午',
          suffix: '。',
          blockIndex: 1,
          startOffset: 2,
          endOffset: 5,
        ),
      );

      final index = DiaryQuoteAnchorIndex.resolve(
        controller.document,
        <DiaryCommentRow>[comment],
      );
      final resolved = index['c-mid'];
      expect(resolved, isNotNull);
      expect(resolved!.spans, hasLength(1));
      expect(resolved.firstSpan.node.path, <int>[1]);
      expect(resolved.firstSpan.start, 2);
      expect(resolved.firstSpan.end, 5);
      expect(resolved.firstSpan.isEndOfQuote, isTrue);
    });

    test('re-anchors accurately after paragraphs are inserted above', () {
      final controller = makeController(<String>[
        '新加的第一段',
        '新加的第二段',
        '海风吹过面颊，晚霞漫天。',
      ]);
      addTearDown(controller.dispose);

      // 原来在 blockIndex 0，正文前面插入了两段后仍应精准锚到第 2 块。
      final comment = makeComment(
        'c-moved',
        const DiaryCommentQuote(
          text: '晚霞漫天',
          prefix: '海风吹过面颊，',
          suffix: '。',
          blockIndex: 0,
          startOffset: 7,
          endOffset: 11,
        ),
      );

      final index = DiaryQuoteAnchorIndex.resolve(
        controller.document,
        <DiaryCommentRow>[comment],
      );
      final resolved = index['c-moved'];
      expect(resolved, isNotNull);
      expect(resolved!.firstSpan.node.path, <int>[2]);
      expect(resolved.firstSpan.start, 7);
      expect(resolved.firstSpan.end, 11);
    });

    test(
      'resolves multi-block quote and marks only final span as isEndOfQuote',
      () {
        final controller = makeController(<String>['第一行内容', '第二行内容']);
        addTearDown(controller.dispose);

        final comment = makeComment(
          'c-multi',
          const DiaryCommentQuote(text: '内容\n第二行'),
        );
        final index = DiaryQuoteAnchorIndex.resolve(
          controller.document,
          <DiaryCommentRow>[comment],
        );
        final resolved = index['c-multi'];
        expect(resolved, isNotNull);
        expect(resolved!.spans, hasLength(2));
        expect(resolved.spans[0].node.path, <int>[0]);
        expect(resolved.spans[0].start, 3);
        expect(resolved.spans[0].end, 5);
        expect(resolved.spans[0].isEndOfQuote, isFalse);
        expect(resolved.spans[1].node.path, <int>[1]);
        expect(resolved.spans[1].start, 0);
        expect(resolved.spans[1].end, 3);
        expect(resolved.spans[1].isEndOfQuote, isTrue);
      },
    );

    test(
      'falls back to whitespace-collapsed match and gracefully handles missing text',
      () {
        final controller = makeController(<String>['星河   长明，一夜无眠']);
        addTearDown(controller.dispose);

        final soft = makeComment(
          'c-soft',
          const DiaryCommentQuote(text: '星河\n长明'),
        );
        final deleted = makeComment(
          'c-gone',
          const DiaryCommentQuote(text: '完全被删掉的句子'),
        );

        final index = DiaryQuoteAnchorIndex.resolve(
          controller.document,
          <DiaryCommentRow>[soft, deleted],
        );
        expect(index.isResolved('c-soft'), isTrue);
        expect(index['c-soft']!.firstSpan.start, 0);
        expect(index['c-soft']!.firstSpan.end, 7);
        expect(index.isResolved('c-gone'), isFalse);
      },
    );

    test(
      'verifies sole exact match against context so whitespace edit stays on original paragraph',
      () {
        // 原来两段都含双空格「海  风」；引用第一段后只把第一段改成单空格，
        // 第二段成了唯一精确匹配，但上下文与位置仍明确指向第一段。
        final controller = makeController(<String>['清晨海 风吹过窗户', '傍晚海  风吹过山坡']);
        addTearDown(controller.dispose);

        final comment = makeComment(
          'c-ws-edited',
          const DiaryCommentQuote(
            text: '海  风',
            prefix: '清晨',
            suffix: '吹过窗户',
            blockIndex: 0,
            startOffset: 2,
            endOffset: 6,
          ),
        );

        final index = DiaryQuoteAnchorIndex.resolve(
          controller.document,
          <DiaryCommentRow>[comment],
        );
        final resolved = index['c-ws-edited'];
        expect(resolved, isNotNull);
        expect(resolved!.firstSpan.node.path, <int>[0]);
        expect(resolved.firstSpan.start, 2);
        expect(resolved.firstSpan.end, 5);
      },
    );

    test(
      'verifies sole exact match by position hint when prefix and suffix are empty',
      () {
        final controller = makeController(<String>['海 风', '海  风']);
        addTearDown(controller.dispose);

        final comment = makeComment(
          'c-ws-hint',
          const DiaryCommentQuote(
            text: '海  风',
            blockIndex: 0,
            startOffset: 0,
            endOffset: 4,
          ),
        );

        final index = DiaryQuoteAnchorIndex.resolve(
          controller.document,
          <DiaryCommentRow>[comment],
        );
        final resolved = index['c-ws-hint'];
        expect(resolved, isNotNull);
        expect(resolved!.firstSpan.node.path, <int>[0]);
        expect(resolved.firstSpan.start, 0);
        expect(resolved.firstSpan.end, 3);
      },
    );

    test(
      'does not mis-anchor deleted quote onto unrelated word substring or distant uncorroborated match',
      () {
        // 原文为两段 "red!" 与 "A hundred apples."，引用第一段的 "red" 后删掉第一段：
        // 不应误锚到 "hundred" 里的 "red"，应优雅脱锚。
        final afterDeleteSubstr = makeController(<String>['A hundred apples.']);
        addTearDown(afterDeleteSubstr.dispose);
        final quoteRed = makeComment(
          'c-red',
          const DiaryCommentQuote(
            text: 'red',
            prefix: '',
            suffix: '!',
            blockIndex: 0,
            startOffset: 0,
            endOffset: 3,
          ),
        );
        final substrIndex = DiaryQuoteAnchorIndex.resolve(
          afterDeleteSubstr.document,
          <DiaryCommentRow>[quoteRed],
        );
        expect(substrIndex.isResolved('c-red'), isFalse);

        // 即使另一句有独立词 "red"，但前后文与起始位置均不吻合时也应脱锚。
        final afterDeleteWord = makeController(<String>['A red apple.']);
        addTearDown(afterDeleteWord.dispose);
        final wordIndex = DiaryQuoteAnchorIndex.resolve(
          afterDeleteWord.document,
          <DiaryCommentRow>[quoteRed],
        );
        expect(wordIndex.isResolved('c-red'), isFalse);

        // 但在原位置仅删掉感叹号（"red!" -> "red"）仍留在原偏移 0，可继续锚定。
        final inPlaceEdit = makeController(<String>['red']);
        addTearDown(inPlaceEdit.dispose);
        final inPlaceIndex = DiaryQuoteAnchorIndex.resolve(
          inPlaceEdit.document,
          <DiaryCommentRow>[quoteRed],
        );
        expect(inPlaceIndex.isResolved('c-red'), isTrue);
        expect(inPlaceIndex['c-red']!.firstSpan.start, 0);
        expect(inPlaceIndex['c-red']!.firstSpan.end, 3);
      },
    );

    test(
      'verifies quotes in-place without full-text scan on large documents with common single characters',
      () {
        // 约 16 万字且充满高频单字「的」的长文档，编辑文末时 20 条单字引用应通过
        // 原位 O(1) 校验精准定位，并可在传入 previous 索引时复用顺延位置。
        final filler = List<String>.filled(400, '的的风和日丽').join();
        final paragraphs = <String>[
          for (var i = 0; i < 60; i++) '段$i：前缀$i的后缀$i，$filler',
        ];
        final controller = makeController(paragraphs);
        addTearDown(controller.dispose);

        final comments = <DiaryCommentRow>[
          for (var i = 0; i < 20; i++)
            makeComment(
              'c-fast-$i',
              DiaryCommentQuote(
                text: '的',
                prefix: '段$i：前缀$i',
                suffix: '后缀$i，',
                blockIndex: i,
                startOffset: '段$i：前缀$i'.length,
                endOffset: '段$i：前缀$i'.length + 1,
              ),
            ),
        ];

        final first = DiaryQuoteAnchorIndex.resolve(
          controller.document,
          comments,
        );
        expect(first.byCommentId, hasLength(20));
        for (var i = 0; i < 20; i++) {
          final r = first['c-fast-$i']!;
          expect(r.firstSpan.node.path, <int>[i]);
          expect(r.firstSpan.start, '段$i：前缀$i'.length);
        }

        // 在文末追加文字并传入上次索引，所有引用继续命中且位置准确。
        final edited = makeController(<String>[...paragraphs, '新写的末尾一句']);
        addTearDown(edited.dispose);
        final second = DiaryQuoteAnchorIndex.resolve(
          edited.document,
          comments,
          previous: first,
        );
        expect(second.byCommentId, hasLength(20));
        for (var i = 0; i < 20; i++) {
          expect(second['c-fast-$i']!.firstSpan.node.path, <int>[i]);
        }
      },
    );
  });
}
