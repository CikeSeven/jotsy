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
        tightBoxesForRange: (start, end) => start == 0
            ? [
                // 第 0 行 BiDi 视觉分离的两段（中间 30..70 是未高亮文字）。
                box(0, 0.2, 30, 19.0),
                box(70, 0.2, 110, 19.0),
              ]
            : [
                // 第 2 行（空行 \n 已被跳过，不触发无效查询）。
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

    test('clamps only horizontally overlapping group on tight lines without '
        'cropping independent sibling bands', () {
      const green = ui.Color(0x6600AA00);
      final rects = computeDiaryTextBackgroundRects(
        runs: const [
          DiaryTextBackgroundRun(start: 0, end: 2, color: red),
          DiaryTextBackgroundRun(start: 5, end: 7, color: green),
          DiaryTextBackgroundRun(start: 8, end: 10, color: blue),
        ],
        plainText: 'ab   cd\nef',
        fullLineMaxBoxes: [box(0, 0, 200, 48), box(0, 48, 200, 96)],
        tightBoxesForRange: (start, end) {
          if (start == 0) return [box(0, 0, 60, 56.1)];
          if (start == 5) return [box(120, 0, 180, 56.1)];
          return [box(0, 47.7, 60, 103.8)];
        },
      );

      expect(rects, hasLength(3));
      // 左侧红与蓝水平相交 -> 在中线 51.9 截断。
      expect(rects[0].color, red);
      expect(rects[0].rect.bottom, closeTo(51.9, 0.001));
      expect(rects[0].touchesBottom, isTrue);
      // 右侧绿与第二行蓝完全不相交 -> 保留原始 56.1 下沿，不被误裁。
      expect(rects[1].color, green);
      expect(rects[1].rect.bottom, closeTo(56.1, 0.001));
      expect(rects[1].touchesBottom, isFalse);
      // 第二行蓝上沿截到 51.9。
      expect(rects[2].color, blue);
      expect(rects[2].rect.top, closeTo(51.9, 0.001));
      expect(rects[2].touchesTop, isTrue);
    });

    test('clips overflowing boxes to maxWidth and drops boxes completely '
        'outside content bounds', () {
      final rects = computeDiaryTextBackgroundRects(
        runs: const [
          DiaryTextBackgroundRun(start: 0, end: 10, color: red, rounded: true),
        ],
        plainText: 'abc       ',
        fullLineMaxBoxes: [box(0, 0, 79, 24)],
        tightBoxesForRange: (_, _) => [
          box(0, 0.2, 155.9, 19.0),
          box(160, 0.2, 180, 19.0),
        ],
        maxWidth: 79.0,
      );

      expect(rects, hasLength(1));
      expect(rects.first.rect, const ui.Rect.fromLTRB(0, 0.2, 79.0, 19.0));
      expect(rects.first.touchesRight, isTrue);
      // 右侧裁切边退回直角，左侧自由外角保留圆角。
      final rrect = rects.first.toRRect()!;
      expect(rrect.tlRadiusX, greaterThan(0));
      expect(rrect.trRadiusX, 0);
    });

    test('merges visually adjacent same-color bands after BiDi reordering', () {
      final rects = computeDiaryTextBackgroundRects(
        runs: const [
          DiaryTextBackgroundRun(start: 0, end: 1, color: red),
          DiaryTextBackgroundRun(start: 2, end: 3, color: red),
        ],
        plainText: 'Aאב',
        fullLineMaxBoxes: [box(0, 0, 40, 24)],
        tightBoxesForRange: (start, end) => start == 0
            ? [box(0, 0.2, 10.6, 19.0)]
            : [box(10.6, 0.2, 26.6, 19.0)],
      );

      expect(rects, hasLength(1));
      expect(rects.first.rect, const ui.Rect.fromLTRB(0, 0.2, 26.6, 19.0));
    });

    test('alignDiaryBackgroundRunsToGraphemeClusters keeps full combining '
        'cluster assigned to base run or first colored run', () {
      (int, int)? combiningCluster(int offset) => offset == 1 ? (0, 2) : null;

      // e(红) + \u0301x(蓝) -> é 归红，x 归蓝。
      final splitDifferent = alignDiaryBackgroundRunsToGraphemeClusters(
        const [
          DiaryTextBackgroundRun(start: 0, end: 1, color: red),
          DiaryTextBackgroundRun(start: 1, end: 3, color: blue),
        ],
        'e\u0301x',
        combiningCluster,
      );
      expect(splitDifferent, const [
        DiaryTextBackgroundRun(start: 0, end: 2, color: red),
        DiaryTextBackgroundRun(start: 2, end: 3, color: blue),
      ]);

      // e(无) + \u0301x(蓝) -> 完整 éx 归蓝。
      final markOnly = alignDiaryBackgroundRunsToGraphemeClusters(
        const [DiaryTextBackgroundRun(start: 1, end: 3, color: blue)],
        'e\u0301x',
        combiningCluster,
      );
      expect(markOnly, const [
        DiaryTextBackgroundRun(start: 0, end: 3, color: blue),
      ]);

      // e(红) + \u0301(无) -> 完整 é 归红。
      final baseOnly = alignDiaryBackgroundRunsToGraphemeClusters(
        const [DiaryTextBackgroundRun(start: 0, end: 1, color: red)],
        'e\u0301x',
        combiningCluster,
      );
      expect(baseOnly, const [
        DiaryTextBackgroundRun(start: 0, end: 2, color: red),
      ]);
    });

    test('snappedPaintRect aligns shared fractional edge to exact device pixel '
        'boundary across DPRs', () {
      const left = DiaryTextBackgroundRect(
        rect: ui.Rect.fromLTRB(0, 0.2, 23.7, 19.0),
        color: red,
        rounded: true,
        touchesRight: true,
      );
      const right = DiaryTextBackgroundRect(
        rect: ui.Rect.fromLTRB(23.7, 0.2, 48.0, 19.0),
        color: blue,
        rounded: false,
        touchesLeft: true,
      );

      for (final dpr in [1.0, 1.5, 2.0, 3.0]) {
        const origin = ui.Offset(10.3, 4.0);
        final a = left.snappedPaintRect(origin: origin, devicePixelRatio: dpr);
        final b = right.snappedPaintRect(origin: origin, devicePixelRatio: dpr);
        expect(a.right, b.left);
        // 共享边严格落在物理像素整数边界上。
        expect((a.right * dpr) % 1.0, closeTo(0.0, 1e-6));
      }
    });

    test(
      'handles 10,000-line paragraph efficiently and slices visible window',
      () {
        const lineCount = 10000;
        final textBuf = StringBuffer();
        final maxBoxes = <ui.TextBox>[];
        final runs = <DiaryTextBackgroundRun>[];
        for (var i = 0; i < lineCount; i++) {
          final start = textBuf.length;
          textBuf.write('abcd\n');
          final top = i * 24.0;
          maxBoxes.add(box(0, top, 120, top + 24.0));
          runs.add(
            DiaryTextBackgroundRun(start: start, end: start + 2, color: red),
          );
          runs.add(
            DiaryTextBackgroundRun(
              start: start + 2,
              end: start + 4,
              color: blue,
            ),
          );
        }
        final plainText = textBuf.toString();

        // 视口切片（仅第 5000..5040 行）：只查询窗口内区段。
        var tightCalls = 0;
        final swWindow = Stopwatch()..start();
        final windowRects = computeDiaryTextBackgroundRects(
          runs: runs,
          plainText: plainText,
          fullLineMaxBoxes: maxBoxes.sublist(5000, 5040),
          tightBoxesForRange: (start, end) {
            tightCalls++;
            final line = start ~/ 5;
            final col = start % 5;
            final top = line * 24.0 + 2.0;
            return [box(col * 16.0, top, (col + 2) * 16.0, top + 19.0)];
          },
          windowStart: 5000 * 5,
          windowEnd: 5040 * 5,
        );
        swWindow.stop();
        expect(windowRects, hasLength(80));
        expect(tightCalls, 80);
        expect(swWindow.elapsedMilliseconds, lessThan(200));

        // 全量 10,000 行（20,000 个异色 run）线性 + 二分算法仍应极快。
        final swFull = Stopwatch()..start();
        final fullRects = computeDiaryTextBackgroundRects(
          runs: runs,
          plainText: plainText,
          fullLineMaxBoxes: maxBoxes,
          tightBoxesForRange: (start, end) {
            final line = start ~/ 5;
            final col = start % 5;
            final top = line * 24.0 + 2.0;
            return [box(col * 16.0, top, (col + 2) * 16.0, top + 19.0)];
          },
        );
        swFull.stop();
        expect(fullRects, hasLength(20000));
        expect(swFull.elapsedMilliseconds, lessThan(1500));
      },
    );

    test(
      'alignDiaryBackgroundRunsToGraphemeClusters preserves combining lead '
      'cluster under first-line indent and stays linear on 16,000 clusters',
      () {
        // 首行缩进把偏移 0 的 e 换成了 \uFFFC，仅附加符 \u0301x 有红底时，
        // 依靠原文 rawText 仍把整簇 é（0..2）归属给红底，不丢失首字底色。
        final alignedIndent = alignDiaryBackgroundRunsToGraphemeClusters(
          const [DiaryTextBackgroundRun(start: 1, end: 3, color: red)],
          '\uFFFC\u0301x',
          (offset) => offset == 1 ? (0, 2) : null,
          rawText: 'e\u0301x',
          indentReplacedLength: 1,
        );
        expect(alignedIndent, const [
          DiaryTextBackgroundRun(start: 0, end: 3, color: red),
        ]);

        // 16,000 个跨格式组合字素（32,000 个交替红蓝 run）：线性扫描不退化。
        const count = 16000;
        final text = 'e\u0301' * count;
        final runs = <DiaryTextBackgroundRun>[];
        for (var i = 0; i < count; i++) {
          final base = i * 2;
          runs.add(
            DiaryTextBackgroundRun(start: base, end: base + 1, color: red),
          );
          runs.add(
            DiaryTextBackgroundRun(start: base + 1, end: base + 2, color: blue),
          );
        }
        final sw = Stopwatch()..start();
        final aligned = alignDiaryBackgroundRunsToGraphemeClusters(
          runs,
          text,
          (offset) => offset.isOdd ? (offset - 1, offset + 1) : null,
        );
        sw.stop();
        // 每个 é 均归属基字符红底，相邻红底全部合并成单一区段 [0, 32000)。
        expect(aligned, const [
          DiaryTextBackgroundRun(start: 0, end: count * 2, color: red),
        ]);
        expect(sw.elapsedMilliseconds, lessThan(500));
      },
    );

    test('tight line height 2D overlap graph does not crop non-overlapping '
        'band chained through a non-overlapping middle band', () {
      const green = ui.Color(0x6600AA00);
      const magenta = ui.Color(0x66AA00AA);
      // 第一行：红(0..40, b=32.3) + 蓝(40..120, b=32.3)
      // 第二行：绿(0..80, t=38.0，不重叠) + 品红(80..120, t=26.0，仅与蓝重叠)
      final rects = computeDiaryTextBackgroundRects(
        runs: const [
          DiaryTextBackgroundRun(start: 0, end: 2, color: red),
          DiaryTextBackgroundRun(start: 2, end: 6, color: blue),
          DiaryTextBackgroundRun(start: 7, end: 11, color: green),
          DiaryTextBackgroundRun(start: 11, end: 13, color: magenta),
        ],
        plainText: 'WWBBBB\nGGGGMM',
        fullLineMaxBoxes: [box(0, 0, 120, 34), box(0, 34, 120, 74)],
        tightBoxesForRange: (start, end) {
          return switch (start) {
            0 => [box(0, 10.0, 40, 32.3)],
            2 => [box(40, 10.0, 120, 32.3)],
            7 => [box(0, 38.0, 80, 60.0)],
            _ => [box(80, 26.0, 120, 72.0)],
          };
        },
      );

      expect(rects, hasLength(4));
      // 左侧红与绿并不相交：红下沿保持 32.3，不被右侧蓝-品红的重叠拖累裁短。
      expect(rects[0].color, red);
      expect(rects[0].rect.bottom, closeTo(32.3, 0.001));
      expect(rects[0].touchesBottom, isFalse);
      // 蓝与品红真实 2D 重叠 -> 在中线 29.15 截断。
      expect(rects[1].color, blue);
      expect(rects[1].rect.bottom, closeTo(29.15, 0.001));
      expect(rects[2].color, green);
      expect(rects[2].rect.top, closeTo(38.0, 0.001));
      expect(rects[3].color, magenta);
      expect(rects[3].rect.top, closeTo(29.15, 0.001));
    });

    test(
      'snappedPaintRect compensates for outer compositor fractional shift',
      () {
        const left = DiaryTextBackgroundRect(
          rect: ui.Rect.fromLTRB(0, 0.2, 23.7, 19.0),
          color: red,
          rounded: true,
          touchesRight: true,
        );
        const right = DiaryTextBackgroundRect(
          rect: ui.Rect.fromLTRB(23.7, 0.2, 48.0, 19.0),
          color: blue,
          rounded: false,
          touchesLeft: true,
        );
        // 外层合成层平移 +0.5px：本地共享边应落在 23.5，加上外层 0.5 后恰好为整数 24.0。
        final a = left.snappedPaintRect(
          devicePixelRatio: 1.0,
          globalDelta: const ui.Offset(0.5, 0),
        );
        final b = right.snappedPaintRect(
          devicePixelRatio: 1.0,
          globalDelta: const ui.Offset(0.5, 0),
        );
        expect(a.right, closeTo(23.5, 1e-6));
        expect(b.left, closeTo(23.5, 1e-6));
      },
    );
  });
}
