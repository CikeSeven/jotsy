import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_card_view_data.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_preview_view_data.dart';
import 'package:node_diary/ui/explore/controllers/explore_content_extractor.dart';

Diary _diary({
  String id = 'd1',
  DateTime? updatedAt,
  String metadata = '{}',
  String contentText = 'body',
  String content = '[{"insert":"body\\n"}]',
  String? cover,
}) {
  final at = DateTime(2026, 10, 5, 9);
  return Diary(
    id: 1,
    diaryId: id,
    title: 'Title',
    content: content,
    contentText: contentText,
    metadata: metadata,
    cover: cover,
    createdAt: at,
    updatedAt: updatedAt ?? at,
    isArchived: false,
    isPinned: false,
    isDeleted: false,
  );
}

void main() {
  setUp(DiaryCardViewData.debugClearCache);

  test('parses context fields written by the publish composer', () {
    final data = DiaryCardViewData.of(
      _diary(
        metadata:
            '{"context":{"moodEmoji":"😊","weather":"晴","weatherIconCode":"100",'
            '"location":"杭州","energyLevel":"4"}}',
      ),
    );
    expect(data.moodEmoji, '😊');
    expect(data.weather, '晴');
    expect(data.weatherIconCode, '100');
    expect(data.location, '杭州');
    expect(data.energyLevel, 4);
  });

  test('reuses parsed data until the diary is updated', () {
    final first = DiaryCardViewData.of(_diary());
    expect(identical(DiaryCardViewData.of(_diary()), first), isTrue);

    final updated = DiaryCardViewData.of(
      _diary(updatedAt: DateTime(2026, 10, 6)),
    );
    expect(identical(updated, first), isFalse);
  });

  test('long bodies evict the least recently used text within the budget', () {
    final body = '字' * (DiaryCardViewData.cacheTextCodeUnitLimit ~/ 3);
    final a = _diary(id: 'a', contentText: body);
    final b = _diary(id: 'b', contentText: body);
    final c = _diary(id: 'c', contentText: body);
    final first = DiaryCardViewData.of(a);
    final second = DiaryCardViewData.of(b);
    // 访问 a 刷新 LRU 次序；第三篇使文本总量超过预算，应先释放 b。
    expect(identical(DiaryCardViewData.of(a), first), isTrue);
    DiaryCardViewData.of(c);
    expect(identical(DiaryCardViewData.of(a), first), isTrue);
    expect(identical(DiaryCardViewData.of(b), second), isFalse);
  });

  test(
    'an oversized entry renders without displacing ordinary cached entries',
    () {
      final ordinary = _diary();
      final cached = DiaryCardViewData.of(ordinary);
      final huge = _diary(
        id: 'huge',
        contentText: '字' * (DiaryCardViewData.cacheTextCodeUnitLimit + 1),
        cover: '/cover.jpg',
      );
      final view = DiaryCardViewData.of(huge);
      expect(view.previewText, '字' * DiaryCardViewData.previewTextMaxLength);
      expect(view.previewCover, '/cover.jpg');
      expect(identical(DiaryCardViewData.of(huge), view), isFalse);
      expect(identical(DiaryCardViewData.of(ordinary), cached), isTrue);
    },
  );

  test('truncates long bodies into a single-line preview', () {
    final data = DiaryCardViewData.of(
      _diary(contentText: '${'a' * 300}\nsecond line'),
    );
    expect(data.previewText.length, DiaryCardViewData.previewTextMaxLength);
    expect(data.previewText, isNot(contains('\n')));
  });

  test('preview truncation does not split emoji surrogate pairs', () {
    final prefix = '字' * (DiaryCardViewData.previewTextMaxLength - 1);
    final data = DiaryCardViewData.of(_diary(contentText: '$prefix📈更多内容'));
    expect(data.previewText, prefix);
    expect(
      data.previewText.runes.every((r) => r < 0xD800 || r > 0xDFFF),
      isTrue,
    );

    final afterFirst = DiaryCardViewData.of(
      _diary(id: 'd-after-emoji', contentText: '首行\n$prefix📈更多内容'),
    );
    expect(afterFirst.previewTextAfterLeadingLine, prefix);
    expect(
      afterFirst.previewTextAfterLeadingLine.runes.every(
        (r) => r < 0xD800 || r > 0xDFFF,
      ),
      isTrue,
    );
  });

  test('splits the first line off for untitled cards', () {
    final data = DiaryCardViewData.of(
      _diary(contentText: '\n 第一行 \n第二行\n${'b' * 300}'),
    );
    expect(data.leadingLine?.line, '第一行');
    expect(data.previewTextAfterLeadingLine, startsWith('第二行 b'));
    expect(
      data.previewTextAfterLeadingLine.length,
      DiaryCardViewData.previewTextMaxLength,
    );
    // 不当标题时的摘要照旧从头开始。
    expect(data.previewText, startsWith('第一行'));
  });

  test('bodies without text have no first line and no remaining preview', () {
    final data = DiaryCardViewData.of(_diary(contentText: '\n\n'));
    expect(data.leadingLine, isNull);
    expect(data.previewTextAfterLeadingLine, isEmpty);
    expect(data.multilinePreviewText, isEmpty);
    expect(data.multilinePreviewTextAfterLeadingLine, isEmpty);
  });

  test('multiline preview preserves line breaks and skips blank lines', () {
    final data = DiaryCardViewData.of(
      _diary(
        id: 'd-multi',
        contentText: '\n  买菜清单：\n\n  1. 鸡蛋  \r\n   \n2. 牛奶\n3. 面包\n',
      ),
    );
    expect(data.multilinePreviewText, '买菜清单：\n1. 鸡蛋\n2. 牛奶\n3. 面包');
    expect(data.multilinePreviewTextAfterLeadingLine, '1. 鸡蛋\n2. 牛奶\n3. 面包');
    // 单行摘要仍折叠为空格，供单行场景与 1 行卡片复用。
    expect(data.previewText, isNot(contains('\n')));
  });

  test(
    'multiline preview caps lines and code units safely without splitting emoji',
    () {
      final manyLines = List<String>.generate(
        15,
        (i) => '第${i + 1}行',
      ).join('\n');
      final capped = DiaryCardViewData.of(
        _diary(id: 'd-many-lines', contentText: manyLines),
      );
      final lines = capped.multilinePreviewText.split('\n');
      expect(lines.length, 10);
      expect(lines.first, '第1行');
      expect(lines.last, '第10行');

      final prefix =
          '字' * (DiaryCardViewData.multilinePreviewTextMaxLength - 1);
      final emojiBoundary = DiaryCardViewData.of(
        _diary(id: 'd-multi-emoji', contentText: '$prefix📈更多内容'),
      );
      expect(emojiBoundary.multilinePreviewText, prefix);
      expect(
        emojiBoundary.multilinePreviewText.runes.every(
          (r) => r < 0xD800 || r > 0xDFFF,
        ),
        isTrue,
      );
    },
  );

  test('falls back to the first image embedded in the body', () {
    final data = DiaryCardViewData.of(
      _diary(content: '[{"insert":"intro\\n"},{"insert":{"image":"/a.png"}}]'),
    );
    expect(data.previewCover, '/a.png');
    final explicit = DiaryCardViewData.of(
      _diary(id: 'd2', cover: ' /cover.png '),
    );
    expect(explicit.previewCover, '/cover.png');
  });

  test('card cover can skip the first body image and keep explicit covers', () {
    final bodyOnly = DiaryCardViewData.of(
      _diary(content: '[{"insert":"intro\\n"},{"insert":{"image":"/a.png"}}]'),
    );
    expect(bodyOnly.cardCover(firstImage: true), '/a.png');
    expect(bodyOnly.cardCover(firstImage: false), isNull);
    // 关闭只影响卡片：其他位置的预览封面照旧取正文第一张图。
    expect(bodyOnly.previewCover, '/a.png');

    final explicit = DiaryCardViewData.of(
      _diary(
        id: 'd2',
        cover: ' /cover.png ',
        content: '[{"insert":{"image":"/a.png"}}]',
      ),
    );
    expect(explicit.cardCover(firstImage: false), '/cover.png');
    expect(explicit.cardCover(firstImage: true), '/cover.png');
  });

  test('tolerates corrupted metadata and content', () {
    final data = DiaryCardViewData.of(
      _diary(metadata: '{broken', content: 'not json'),
    );
    expect(data.moodEmoji, isNull);
    expect(data.energyLevel, isNull);
    expect(data.previewCover, isNull);
  });

  test('block media feed cards, preview galleries and explore in order', () {
    final diary = _diary(
      cover: '/cover.png',
      content: jsonEncode({
        'document': {
          'type': 'page',
          'children': [
            {
              'type': 'quote',
              'data': {'delta': []},
              'children': [
                {
                  'type': 'image',
                  'data': {'url': ' /first.png '},
                },
                {
                  'type': 'audio',
                  'data': {'path': '/a.m4a', 'durationMs': 100},
                },
                {
                  'type': 'video',
                  'data': {'url': '/v.mp4'},
                },
                {
                  'type': 'attachment',
                  'data': {'path': '/a.pdf'},
                },
              ],
            },
            {'type': 'image', 'data': 'bad'},
            {
              'type': 'image',
              'data': {'url': '/first.png'},
            },
            {
              'type': 'image',
              'data': {'url': '/last.png'},
            },
          ],
        },
      }),
    );
    final card = DiaryCardViewData.of(diary);
    expect(card.previewCover, '/cover.png');
    expect(DiaryCardViewData.firstImageInContent(diary.content), '/first.png');
    expect(card.collageImages, ['/cover.png', '/first.png', '/last.png']);
    expect(card.media.imageCount, 3);
    expect(card.media.audioCount, 1);
    expect(card.media.videoCount, 1);
    expect(card.media.attachmentCount, 1);
    expect(DiaryPreviewViewData.resolve(diary).images, [
      '/cover.png',
      '/first.png',
      '/first.png',
      '/last.png',
    ]);
    expect(const ExploreContentExtractor().resolveMediaSources(diary), [
      '/cover.png',
      '/first.png',
      '/last.png',
    ]);
  });
}
