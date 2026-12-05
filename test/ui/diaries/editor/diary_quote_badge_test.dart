import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_quote_badge.dart';

/// 句尾评论图钉的排版几何：上标 / 行中 / 镜像三种落位、全角标点内收，以及
/// 短段落收缩宽度时仍能识别行尾余白。
///
/// 测试字体 FlutterTest 每个字形都是 1em 方格，字号 10 时每字 10 宽、紧致
/// 字框高 10，几何可以精确断言。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  RenderParagraph layOut(String text, {double maxWidth = 200}) {
    final paragraph = RenderParagraph(
      TextSpan(text: text, style: const TextStyle(fontSize: 10, height: 1)),
      textDirection: TextDirection.ltr,
    )..layout(BoxConstraints(maxWidth: maxWidth), parentUsesSize: true);
    addTearDown(paragraph.dispose);
    return paragraph;
  }

  Rect lastLineBox(RenderParagraph paragraph, int start, int end) {
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: start, extentOffset: end),
    );
    return boxes.last.toRect();
  }

  DiaryQuoteBadgeSpec badgeFor(
    RenderParagraph paragraph,
    String text,
    int start,
    int end, {
    int count = 1,
  }) {
    return layoutDiaryQuoteBadge(
      paragraph: paragraph,
      plainText: text,
      endOffset: end,
      lastBox: lastLineBox(paragraph, start, end),
      count: count,
      active: false,
      glowBoost: 0,
    );
  }

  test(
    'short paragraph still counts the rest of the line as trailing room',
    () {
      const text = '一二三四';
      final paragraph = layOut(text);
      // 短段落收缩到文字宽度，但这一行右侧其实还有大片空白。
      expect(paragraph.size.width, 40);
      expect(diaryQuoteLineWidthOf(paragraph), 200);

      final badge = badgeFor(paragraph, text, 0, text.length);
      expect(badge.inline, isTrue);
      expect(badge.mirrored, isFalse);
      // 上标位紧贴句尾、不压字：图钉整体在最后一个字右侧，可越出收缩宽度。
      expect(badge.rect.left, greaterThanOrEqualTo(40));
      expect(badge.rect.right, greaterThan(paragraph.size.width));
      expect(badge.tip, Offset(badge.rect.left, badge.rect.bottom));
    },
  );

  test(
    'full-width sentence punctuation lets the pin tuck into its blank half',
    () {
      const text = '一二三。';
      final paragraph = layOut(text);
      final badge = badgeFor(paragraph, text, 0, text.length);
      expect(badge.inline, isTrue);
      // “。”字格右半是空白，尖角内收到字格里，而不是挂在字格外面。
      expect(badge.tip.dx, lessThan(40));
      expect(badge.tip.dx, greaterThan(30));
    },
  );

  test(
    'mid-line quote rises into the leading with its tip at the glyph seam',
    () {
      const text = '一二三四五六';
      final paragraph = layOut(text);
      final box = lastLineBox(paragraph, 0, 3);
      final badge = badgeFor(paragraph, text, 0, 3);
      expect(badge.inline, isFalse);
      expect(badge.mirrored, isFalse);
      expect(badge.tip.dx, closeTo(box.right, 1));
      // 比上标位抬得更高，只轻擦下一字的左上角。
      expect(badge.tip.dy, lessThan(box.top + box.height * 0.5));
      expect(badge.rect.top, lessThan(box.top));
    },
  );

  test('quote ending flush at the right edge mirrors the pin leftwards', () {
    // 每行 10 字，引用正好落在首行行末，下一字折到第二行。
    const text = '一二三四五六七八九十甲乙丙';
    final paragraph = layOut(text, maxWidth: 100);
    final badge = badgeFor(paragraph, text, 5, 10);
    expect(badge.mirrored, isTrue);
    expect(badge.tip, Offset(badge.rect.right, badge.rect.bottom));
    expect(badge.rect.right, lessThanOrEqualTo(104));
    expect(badge.tip.dx, closeTo(100, 1));
  });

  test('counts above nine get a wider pin than single digits', () {
    const text = '一二三四';
    final paragraph = layOut(text);
    final one = badgeFor(paragraph, text, 0, 4);
    final two = badgeFor(paragraph, text, 0, 4, count: 2);
    final many = badgeFor(paragraph, text, 0, 4, count: 12);
    expect(two.rect.width, one.rect.width);
    expect(many.rect.width, greaterThan(two.rect.width));
    expect(many.rect.height, two.rect.height);
  });
}
