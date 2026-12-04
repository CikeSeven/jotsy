import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_text_background_layout.dart';

void main() {
  const red = ui.Color(0x80FF0000);
  const blue = ui.Color(0x800000FF);
  const clear = ui.Color(0x00FF0000);

  ui.TextBox box(
    double left,
    double top,
    double right,
    double bottom, {
    ui.TextDirection direction = ui.TextDirection.ltr,
  }) => ui.TextBox.fromLTRBD(left, top, right, bottom, direction);

  group('mergeAdjacentDiaryBackgroundRuns', () {
    test('merges adjacent runs with identical color and rounded flag', () {
      final merged = mergeAdjacentDiaryBackgroundRuns(const [
        DiaryTextBackgroundRun(start: 0, end: 2, color: red),
        DiaryTextBackgroundRun(start: 2, end: 5, color: red),
        DiaryTextBackgroundRun(start: 5, end: 7, color: red, rounded: true),
        DiaryTextBackgroundRun(start: 7, end: 9, color: blue),
        DiaryTextBackgroundRun(start: 9, end: 11, color: clear),
        DiaryTextBackgroundRun(start: 11, end: 11, color: red),
      ]);

      expect(merged, const [
        DiaryTextBackgroundRun(start: 0, end: 5, color: red),
        DiaryTextBackgroundRun(start: 5, end: 7, color: red, rounded: true),
        DiaryTextBackgroundRun(start: 7, end: 9, color: blue),
      ]);
    });

    test('keeps non-contiguous runs of the same color separate', () {
      final merged = mergeAdjacentDiaryBackgroundRuns(const [
        DiaryTextBackgroundRun(start: 0, end: 2, color: red),
        DiaryTextBackgroundRun(start: 4, end: 6, color: red),
      ]);
      expect(merged, hasLength(2));
    });
  });

  group('computeDiaryTextBackgroundRects', () {
    test(
      'merges mixed-size spans on the same visual line into one level band',
      () {
        // small + huge 落在同一视觉行（maxBoxes 纵坐标一致）。
        final rects = computeDiaryTextBackgroundRects(
          runs: const [DiaryTextBackgroundRun(start: 0, end: 4, color: red)],
          plainText: 'abcd',
          fullLineMaxBoxes: [box(0, 0, 120, 28)],
          tightBoxesForRange: (_, _) => [
            box(0, 9.5, 40, 25.5),
            box(40, 0.0, 120, 28.0),
          ],
        );

        expect(rects, hasLength(1));
        expect(rects.single.rect, const ui.Rect.fromLTRB(0, 0.0, 120, 28.0));
      },
    );

    test('trims first-line indent from LTR and RTL lead placeholder only', () {
      // LTR 首行缩进 32px，首字 emoji 占 2 码元。
      final ltr = computeDiaryTextBackgroundRects(
        runs: const [DiaryTextBackgroundRun(start: 0, end: 4, color: red)],
        plainText: '\uFFFC\uFFFCbc',
        fullLineMaxBoxes: [box(0, 0, 80, 24)],
        tightBoxesForRange: (start, end) {
          if (start == 0 && end == 1) return [box(0, 0.2, 48, 19.2)];
          if (start == 2 && end == 4) return [box(48, 0.2, 80, 19.0)];
          return const [];
        },
        scaledFirstLineIndent: 32,
        firstGraphemeLength: 2,
        indentDirection: ui.TextDirection.ltr,
      );
      expect(ltr, hasLength(1));
      // 缩进 0..32 被裁掉，首字 32..48 吸附到 0.2..19.0 并与 48..80 合成一条。
      expect(ltr.single.rect, const ui.Rect.fromLTRB(32, 0.2, 80, 19.0));

      // RTL 首行缩进 32px 在右侧。
      final rtl = computeDiaryTextBackgroundRects(
        runs: const [DiaryTextBackgroundRun(start: 0, end: 3, color: red)],
        plainText: '\uFFFCbc',
        fullLineMaxBoxes: [
          box(20, 0, 100, 24, direction: ui.TextDirection.rtl),
        ],
        tightBoxesForRange: (start, end) {
          if (start == 0 && end == 1) {
            return [box(52, 0.2, 100, 19.2, direction: ui.TextDirection.rtl)];
          }
          if (start == 1 && end == 3) {
            return [box(20, 0.2, 52, 19.0, direction: ui.TextDirection.rtl)];
          }
          return const [];
        },
        scaledFirstLineIndent: 32,
        firstGraphemeLength: 1,
        indentDirection: ui.TextDirection.rtl,
      );
      expect(rtl, hasLength(1));
      expect(rtl.single.rect, const ui.Rect.fromLTRB(20, 0.2, 68, 19.0));
    });

    test('preserves tall placeholder height instead of snapping to smaller '
        'sibling text', () {
      // 段首字是大号（0..28），同行普通文字是 7.3..26.0，差值超过容差时不吸附。
      final rects = computeDiaryTextBackgroundRects(
        runs: const [DiaryTextBackgroundRun(start: 0, end: 1, color: red)],
        plainText: '\uFFFCbc',
        fullLineMaxBoxes: [box(0, 0, 100, 28)],
        tightBoxesForRange: (start, end) {
          if (start == 0 && end == 1) return [box(0, 0, 56, 28)];
          return [box(56, 7.3, 100, 26.0)];
        },
        scaledFirstLineIndent: 32,
        firstGraphemeLength: 1,
      );
      expect(rects, hasLength(1));
      expect(rects.single.rect, const ui.Rect.fromLTRB(32, 0, 56, 28));
    });

    test('clamps vertically overlapping lines at their midpoint under tight '
        'line height', () {
      // 行距 1.0 下相邻三行紧密字框物理重叠：0..18.8, 17.6..36.4, 33.2..52.0。
      final rects = computeDiaryTextBackgroundRects(
        runs: const [DiaryTextBackgroundRun(start: 0, end: 9, color: red)],
        plainText: 'abcdefghi',
        fullLineMaxBoxes: [
          box(0, 0, 100, 19),
          box(0, 19, 100, 35),
          box(0, 35, 60, 52),
        ],
        tightBoxesForRange: (_, _) => [
          box(0, 0.0, 100, 18.8),
          box(0, 17.6, 100, 36.4),
          box(0, 33.2, 60, 52.0),
        ],
      );

      expect(rects, hasLength(3));
      expect(rects[0].rect.bottom, closeTo(18.2, 0.001));
      expect(rects[1].rect.top, closeTo(18.2, 0.001));
      expect(rects[1].rect.bottom, closeTo(34.8, 0.001));
      expect(rects[2].rect.top, closeTo(34.8, 0.001));
      expect(rects[0].touchesBottom, isTrue);
      expect(rects[1].touchesTop, isTrue);
      expect(rects[1].touchesBottom, isTrue);
      expect(rects[2].touchesTop, isTrue);
    });

    test('resolves slight horizontal overlap and subpixel gap between adjacent '
        'different colors', () {
      final rects = computeDiaryTextBackgroundRects(
        runs: const [
          DiaryTextBackgroundRun(start: 0, end: 2, color: red, rounded: true),
          DiaryTextBackgroundRun(start: 2, end: 4, color: blue, rounded: true),
        ],
        plainText: 'abcd',
        fullLineMaxBoxes: [box(0, 0, 64, 24)],
        tightBoxesForRange: (start, end) => start == 0
            ? [box(0, 0.2, 32.4, 19.0)]
            : [box(31.8, 0.2, 64.0, 19.0)],
      );

      expect(rects, hasLength(2));
      expect(rects[0].rect.right, closeTo(32.1, 0.001));
      expect(rects[1].rect.left, closeTo(32.1, 0.001));
      expect(rects[0].touchesRight, isTrue);
      expect(rects[1].touchesLeft, isTrue);
      // 紧邻边退回直角，自由外角保留圆角。
      final r0 = rects[0].toRRect()!;
      expect(r0.tlRadiusX, greaterThan(0));
      expect(r0.trRadiusX, 0);
      final r1 = rects[1].toRRect()!;
      expect(r1.tlRadiusX, 0);
      expect(r1.trRadiusX, greaterThan(0));
    });

    test('keeps visually disjoint BiDi segments separate and drops zero-width '
        'empty lines', () {
      final rects = computeDiaryTextBackgroundRects(
        runs: const [DiaryTextBackgroundRun(start: 0, end: 6, color: red)],
        plainText: 'ab\n\ncd',
        fullLineMaxBoxes: [
          box(0, 0, 120, 24),
          box(0, 24, 0, 48),
          box(0, 48, 80, 72),
        ],
        tightBoxesForRange: (_, _) => [
          // 第 0 行 BiDi 视觉分离的两段（中间 30..70 是未高亮文字）。
          box(0, 0.2, 30, 19.0),
          box(70, 0.2, 110, 19.0),
          // 第 1 行空行零宽。
          box(0, 29.2, 0, 48.0),
          // 第 2 行。
          box(0, 58.2, 60, 77.0),
        ],
      );

      expect(rects, hasLength(3));
      expect(rects[0].rect, const ui.Rect.fromLTRB(0, 0.2, 30, 19.0));
      expect(rects[1].rect, const ui.Rect.fromLTRB(70, 0.2, 110, 19.0));
      expect(rects[2].rect, const ui.Rect.fromLTRB(0, 58.2, 60, 77.0));
    });

    test(
      'does not clamp horizontally disjoint bands on adjacent tight lines',
      () {
        final rects = computeDiaryTextBackgroundRects(
          runs: const [
            DiaryTextBackgroundRun(start: 3, end: 5, color: red),
            DiaryTextBackgroundRun(start: 6, end: 8, color: blue),
          ],
          plainText: 'abcde\nfghij',
          fullLineMaxBoxes: [box(0, 0, 120, 18), box(0, 18, 120, 36)],
          tightBoxesForRange: (start, end) => start == 3
              // 第一行只在右半侧（80..120），下沿略超过第二行上沿。
              ? [box(80, 0.0, 120, 19.5)]
              // 第二行只在左半侧（0..40），与第一行色块水平互不相交。
              : [box(0, 17.5, 40, 36.5)],
        );

        expect(rects, hasLength(2));
        expect(rects[0].rect, const ui.Rect.fromLTRB(80, 0.0, 120, 19.5));
        expect(rects[1].rect, const ui.Rect.fromLTRB(0, 17.5, 40, 36.5));
        expect(rects[0].touchesBottom, isFalse);
        expect(rects[1].touchesTop, isFalse);
      },
    );
  });
}
