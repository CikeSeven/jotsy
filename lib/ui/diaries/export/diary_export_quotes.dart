/// 导出正文中的留言引用标注与编号解析器。
///
/// - 输入：一篇 [DiaryExportEntry]（正文块列表 + 待导出的留言）与文档内的篇目
///   序号 [entryIndex]；
/// - 输出：[DiaryExportQuotes]，提供：
///   - 每条可定位引用留言对应的篇内编号与双向跳转锚点（[ExportQuoteRef]）；
///   - 把引用下划线（`quoted`）、起点锚点（`quoteAnchors`）与句尾上标编号
///     （`quoteRef`）精准叠加到行内片段（[applyToInlines]）或代码高亮片段
///     （[applyToCodeRuns]）上的纯函数；
/// - 无副作用：不改动 [DiaryExportEntry.blocks]，没有可定位引用时返回
///   [DiaryExportQuotes.empty]，调用方原样输出、保持无引用产物逐字节不变。
library;

import 'dart:math' as math;

import 'package:meta/meta.dart';

import '../../../core/database/diary_comment_quote.dart';
import '../../../core/database/diary_comment_quote_matcher.dart';
import 'diary_export_blocks.dart';
import 'diary_export_code.dart';
import 'diary_export_entry.dart';

/// 一条已定位引用留言在导出文档中的展示编号与双向跳转锚点。
@immutable
class ExportQuoteRef {
  const ExportQuoteRef({
    required this.number,
    required this.commentId,
    required this.bodyAnchor,
    required this.commentAnchor,
  });

  /// 篇内 1 起的引用编号（按正文出现顺序排列）。
  final int number;
  final String commentId;

  /// 正文引用位置的锚点 ID（只含字母、数字与下划线，同时兼容 HTML/XHTML、
  /// Word 书签与 PDF 命名目标）。
  final String bodyAnchor;

  /// 留言区对应留言位置的锚点 ID。
  final String commentAnchor;

  /// 正文句尾与留言区共用的编号文字（如 `[1]`）。
  String get label => '[$number]';
}

/// 单个文本容器（普通块、代码行或表格单元格）上的一段引用标注切片。
@immutable
class _SlotQuoteSpan {
  const _SlotQuoteSpan({
    required this.ref,
    required this.start,
    required this.end,
    required this.isStartOfQuote,
    required this.isEndOfQuote,
  });

  final ExportQuoteRef ref;
  final int start;
  final int end;
  final bool isStartOfQuote;
  final bool isEndOfQuote;
}

typedef _SlotKey = ({int blockIndex, int? row, int? col});

/// 逻辑平铺块内的一段容器映射（连续代码行共享同一个逻辑块，每行占其中一段；
/// 表格格子的每一段占一个逻辑块，映射回所在单元格的局部偏移）。
class _SubMapping {
  const _SubMapping({
    required this.key,
    required this.blockLocalStart,
    required this.blockLocalEnd,
    required this.targetOffset,
  });

  final _SlotKey key;
  final int blockLocalStart;
  final int blockLocalEnd;
  final int targetOffset;
}

/// 一篇待导出日记的正文引用标注索引（供 PDF / Word / HTML / EPUB 共用）。
@immutable
class DiaryExportQuotes {
  const DiaryExportQuotes._(this.byCommentId, this._bySlot);

  static const DiaryExportQuotes empty = DiaryExportQuotes._(
    <String, ExportQuoteRef>{},
    <_SlotKey, List<_SlotQuoteSpan>>{},
  );

  final Map<String, ExportQuoteRef> byCommentId;
  final Map<_SlotKey, List<_SlotQuoteSpan>> _bySlot;

  bool get isEmpty => byCommentId.isEmpty;
  bool get isNotEmpty => byCommentId.isNotEmpty;

  /// 查询某条留言的导出引用编号与锚点；普通留言或原文已变动无法定位时为 null。
  ExportQuoteRef? refForComment(String commentId) => byCommentId[commentId];

  /// 某个正文块（非表格单元格）是否带有引用标注。
  bool hasBlock(int blockIndex) =>
      _bySlot.containsKey((blockIndex: blockIndex, row: null, col: null));

  /// 解析一篇日记中全部可定位的引用留言并按正文出现顺序编号。
  ///
  /// [entryIndex] 用于拼出跨多篇合集 / 成书时全局唯一的跳转锚点 ID。
  static DiaryExportQuotes resolve(
    DiaryExportEntry entry, {
    int entryIndex = 0,
  }) {
    final quoted = <({int order, String commentId, DiaryCommentQuote quote})>[];
    for (var i = 0; i < entry.comments.length; i++) {
      final comment = entry.comments[i];
      final quote = decodeDiaryCommentQuote(comment.quote);
      if (quote != null) {
        quoted.add((order: i, commentId: comment.commentId, quote: quote));
      }
    }
    if (quoted.isEmpty || entry.blocks.isEmpty) return empty;

    final flatView = _ExportFlatView.from(entry.blocks);
    if (flatView.flat.blocks.isEmpty || flatView.flat.fullText.isEmpty) {
      return empty;
    }

    DiaryQuoteNormalizedText? normalizedCache;
    final matched =
        <
          ({
            int order,
            String commentId,
            int flatStart,
            int flatEnd,
            List<({_SlotKey key, int start, int end})> pieces,
          })
        >[];

    for (final item in quoted) {
      final range = resolveDiaryQuoteFlatRange(
        flatView.flat,
        item.quote,
        readNormalized: () => normalizedCache ??= DiaryQuoteNormalizedText.from(
          flatView.flat.fullText,
        ),
      );
      if (range == null) continue;
      final pieces = flatView.piecesForRange(range.$1, range.$2);
      if (pieces.isEmpty) continue;
      matched.add((
        order: item.order,
        commentId: item.commentId,
        flatStart: range.$1,
        flatEnd: range.$2,
        pieces: pieces,
      ));
    }
    if (matched.isEmpty) return empty;

    // 按正文出现位置先后编排 1, 2, 3...，确保从上往下阅读正文时编号自然递增。
    matched.sort((a, b) {
      final byStart = a.flatStart.compareTo(b.flatStart);
      if (byStart != 0) return byStart;
      final byEnd = a.flatEnd.compareTo(b.flatEnd);
      if (byEnd != 0) return byEnd;
      return a.order.compareTo(b.order);
    });

    final byCommentId = <String, ExportQuoteRef>{};
    final bySlotMutable = <_SlotKey, List<_SlotQuoteSpan>>{};
    for (var i = 0; i < matched.length; i++) {
      final item = matched[i];
      final number = i + 1;
      final ref = ExportQuoteRef(
        number: number,
        commentId: item.commentId,
        bodyAnchor: 'qref_${entryIndex}_$number',
        commentAnchor: 'qcmt_${entryIndex}_$number',
      );
      byCommentId[item.commentId] = ref;
      final pieces = item.pieces;
      for (var p = 0; p < pieces.length; p++) {
        final piece = pieces[p];
        (bySlotMutable[piece.key] ??= <_SlotQuoteSpan>[]).add(
          _SlotQuoteSpan(
            ref: ref,
            start: piece.start,
            end: piece.end,
            isStartOfQuote: p == 0,
            isEndOfQuote: p == pieces.length - 1,
          ),
        );
      }
    }

    return DiaryExportQuotes._(
      Map<String, ExportQuoteRef>.unmodifiable(byCommentId),
      Map<_SlotKey, List<_SlotQuoteSpan>>.unmodifiable(
        <_SlotKey, List<_SlotQuoteSpan>>{
          for (final entry in bySlotMutable.entries)
            entry.key: List<_SlotQuoteSpan>.unmodifiable(entry.value),
        },
      ),
    );
  }

  /// 将对应位置的引用标注（下划线、起点锚点与句尾上标编号）叠加到行内片段上。
  ///
  /// 该位置无标注时直接原样返回 [inlines]，避免多余拷贝。
  List<ExportInline> applyToInlines(
    List<ExportInline> inlines,
    int blockIndex, {
    int? tableRow,
    int? tableCol,
  }) {
    final spans =
        _bySlot[(blockIndex: blockIndex, row: tableRow, col: tableCol)];
    if (spans == null || spans.isEmpty || inlines.isEmpty) {
      return inlines;
    }
    final totalLength = _inlinesLength(inlines);
    if (totalLength == 0) return inlines;
    final normalizedSpans = _clampSpansForInlines(spans, inlines, totalLength);
    if (normalizedSpans.isEmpty) return inlines;

    final boundaries = _collectBoundaries(normalizedSpans);
    final result = <ExportInline>[];
    final emittedAnchors = <String>{};
    final emittedBadges = <int>{};

    var cursor = 0;
    for (final run in inlines) {
      final runStart = cursor;
      final runEnd = runStart + run.text.length;
      cursor = runEnd;

      if (run.isLineBreak) {
        result.add(run);
        continue;
      }
      if (run.text.isEmpty) {
        result.add(run);
        continue;
      }

      final cuts = _cutsInRange(boundaries, run.text, runStart, runEnd);
      for (var i = 0; i + 1 < cuts.length; i++) {
        final a = cuts[i];
        final b = cuts[i + 1];
        if (b <= a) continue;
        final subText = a == runStart && b == runEnd
            ? run.text
            : run.text.substring(a - runStart, b - runStart);

        var isQuoted = run.quoted;
        final anchors = <String>[...run.quoteAnchors];
        final endBadges = <ExportQuoteRef>[];

        for (final span in normalizedSpans) {
          if (span.start <= a && span.end >= b) {
            isQuoted = true;
            if (span.isStartOfQuote &&
                span.start == a &&
                emittedAnchors.add(span.ref.bodyAnchor)) {
              anchors.add(span.ref.bodyAnchor);
            }
            if (span.isEndOfQuote &&
                span.end == b &&
                emittedBadges.add(span.ref.number)) {
              endBadges.add(span.ref);
            }
          }
        }

        result.add(
          subText == run.text &&
                  isQuoted == run.quoted &&
                  anchors.length == run.quoteAnchors.length
              ? run
              : run.copyWith(
                  text: subText,
                  quoted: isQuoted,
                  quoteAnchors: anchors,
                ),
        );

        if (endBadges.isNotEmpty) {
          endBadges.sort((x, y) => x.number.compareTo(y.number));
          for (final ref in endBadges) {
            result.add(ExportInline.quoteBadge(ref));
          }
        }
      }
    }
    return List<ExportInline>.unmodifiable(result);
  }

  /// 将代码行的引用标注叠加到已着色的 [DiaryExportCodeRun] 列表上，保留原有
  /// 语法高亮角色与用户颜色。
  List<DiaryExportCodeRun> applyToCodeRuns(
    List<DiaryExportCodeRun> runs,
    int blockIndex,
  ) {
    final spans = _bySlot[(blockIndex: blockIndex, row: null, col: null)];
    if (spans == null || spans.isEmpty || runs.isEmpty) {
      return runs;
    }
    final totalLength = runs.fold<int>(0, (sum, r) => sum + r.text.length);
    if (totalLength == 0) return runs;
    final normalizedSpans = _clampSpansForCodeRuns(spans, runs, totalLength);
    if (normalizedSpans.isEmpty) return runs;

    final boundaries = _collectBoundaries(normalizedSpans);
    final result = <DiaryExportCodeRun>[];
    final emittedAnchors = <String>{};
    final emittedBadges = <int>{};

    var cursor = 0;
    for (final run in runs) {
      final runStart = cursor;
      final runEnd = runStart + run.text.length;
      cursor = runEnd;
      if (run.text.isEmpty) {
        result.add(run);
        continue;
      }

      final cuts = _cutsInRange(boundaries, run.text, runStart, runEnd);
      for (var i = 0; i + 1 < cuts.length; i++) {
        final a = cuts[i];
        final b = cuts[i + 1];
        if (b <= a) continue;
        final subText = a == runStart && b == runEnd
            ? run.text
            : run.text.substring(a - runStart, b - runStart);

        var isQuoted = run.quoted;
        final anchors = <String>[...run.quoteAnchors];
        final endBadges = <ExportQuoteRef>[];

        for (final span in normalizedSpans) {
          if (span.start <= a && span.end >= b) {
            isQuoted = true;
            if (span.isStartOfQuote &&
                span.start == a &&
                emittedAnchors.add(span.ref.bodyAnchor)) {
              anchors.add(span.ref.bodyAnchor);
            }
            if (span.isEndOfQuote &&
                span.end == b &&
                emittedBadges.add(span.ref.number)) {
              endBadges.add(span.ref);
            }
          }
        }

        result.add(
          subText == run.text &&
                  isQuoted == run.quoted &&
                  anchors.length == run.quoteAnchors.length
              ? run
              : DiaryExportCodeRun.annotated(
                  subText,
                  role: run.role,
                  color: run.color,
                  background: run.background,
                  quoted: isQuoted,
                  quoteAnchors: anchors,
                ),
        );

        if (endBadges.isNotEmpty) {
          endBadges.sort((x, y) => x.number.compareTo(y.number));
          for (final ref in endBadges) {
            result.add(DiaryExportCodeRun.quoteBadge(ref));
          }
        }
      }
    }
    return List<DiaryExportCodeRun>.unmodifiable(result);
  }
}

/// 把 `List<ExportBlock>` 映射到与编辑器同口径的 [DiaryQuoteFlatText]。
class _ExportFlatView {
  const _ExportFlatView({required this.flat, required this.mappings});

  final DiaryQuoteFlatText flat;

  /// 与 [flat.blocks] 一一对应：每个逻辑平铺块由一个或多个容器映射组成。
  final List<List<_SubMapping>> mappings;

  factory _ExportFlatView.from(List<ExportBlock> blocks) {
    final texts = <String>[];
    final mappings = <List<_SubMapping>>[];

    var i = 0;
    while (i < blocks.length) {
      final block = blocks[i];
      if (block.kind == ExportBlockKind.image ||
          block.kind == ExportBlockKind.media ||
          block.kind == ExportBlockKind.divider ||
          block.standIn) {
        i++;
        continue;
      }

      if (block.kind == ExportBlockKind.code) {
        // 编辑器中整个代码块是单个带 `\n` 的节点，导出拆成了每行一块；合并为
        // 一个逻辑块既对齐 blockIndex 提示，又精准记录每行对应的原始 blockIndex。
        final buf = StringBuffer();
        final subs = <_SubMapping>[];
        var offset = 0;
        var j = i;
        while (j < blocks.length &&
            blocks[j].kind == ExportBlockKind.code &&
            blocks[j].codeLanguage == block.codeLanguage) {
          if (j > i) {
            buf.write('\n');
            offset += 1;
          }
          final lineText = blocks[j].plainText;
          final start = offset;
          final end = start + lineText.length;
          subs.add(
            _SubMapping(
              key: (blockIndex: j, row: null, col: null),
              blockLocalStart: start,
              blockLocalEnd: end,
              targetOffset: 0,
            ),
          );
          buf.write(lineText);
          offset = end;
          j++;
        }
        texts.add(buf.toString());
        mappings.add(subs);
        i = j;
        continue;
      }

      if (block.kind == ExportBlockKind.table) {
        // 编辑器中表格按行优先遍历每个格子的各个段落；导出将格内各段以
        // ExportInline.lineBreak 连接在 tableRows[r][c] 中。
        for (var r = 0; r < block.tableRows.length; r++) {
          final row = block.tableRows[r];
          for (var c = 0; c < row.length; c++) {
            final cell = row[c];
            final lines = ExportBlock.splitLines(cell);
            var cellOffset = 0;
            for (final line in lines) {
              final lineText = line.map((ExportInline run) => run.text).join();
              texts.add(lineText);
              mappings.add(<_SubMapping>[
                _SubMapping(
                  key: (blockIndex: i, row: r, col: c),
                  blockLocalStart: 0,
                  blockLocalEnd: lineText.length,
                  targetOffset: cellOffset,
                ),
              ]);
              cellOffset += lineText.length + 1; // +1 跳过 lineBreak
            }
          }
        }
        i++;
        continue;
      }

      final plain = block.plainText;
      texts.add(plain);
      mappings.add(<_SubMapping>[
        _SubMapping(
          key: (blockIndex: i, row: null, col: null),
          blockLocalStart: 0,
          blockLocalEnd: plain.length,
          targetOffset: 0,
        ),
      ]);
      i++;
    }

    return _ExportFlatView(
      flat: DiaryQuoteFlatText.fromTexts(texts),
      mappings: mappings,
    );
  }

  /// 将平铺区间 `[flatStart, flatEnd)` 拆回按文档顺序排列的导出槽位局部区间。
  List<({_SlotKey key, int start, int end})> piecesForRange(
    int flatStart,
    int flatEnd,
  ) {
    final pieces = <({_SlotKey key, int start, int end})>[];
    for (var i = 0; i < flat.blocks.length; i++) {
      final block = flat.blocks[i];
      if (block.flatEnd <= flatStart) continue;
      if (block.flatStart >= flatEnd) break;
      final localStart = math.max(0, flatStart - block.flatStart);
      final localEnd = math.min(block.text.length, flatEnd - block.flatStart);
      if (localEnd <= localStart) continue;

      for (final sub in mappings[i]) {
        var subStart = math.max(localStart, sub.blockLocalStart);
        var subEnd = math.min(localEnd, sub.blockLocalEnd);
        while (subStart < subEnd && block.text.codeUnitAt(subStart) == 0x0A) {
          subStart++;
        }
        while (subEnd > subStart && block.text.codeUnitAt(subEnd - 1) == 0x0A) {
          subEnd--;
        }
        if (subEnd <= subStart) continue;
        final targetStart = sub.targetOffset + (subStart - sub.blockLocalStart);
        final targetEnd = sub.targetOffset + (subEnd - sub.blockLocalStart);
        // 同一单元格跨越格内多个段落时合并成一个连续区间，保留中间 lineBreak。
        if (pieces.isNotEmpty &&
            pieces.last.key == sub.key &&
            targetStart <= pieces.last.end + 1) {
          pieces[pieces.length - 1] = (
            key: sub.key,
            start: pieces.last.start,
            end: math.max(pieces.last.end, targetEnd),
          );
        } else {
          pieces.add((key: sub.key, start: targetStart, end: targetEnd));
        }
      }
    }
    return pieces;
  }
}

int _inlinesLength(List<ExportInline> inlines) =>
    inlines.fold<int>(0, (sum, run) => sum + run.text.length);

/// 修剪每个 span 的起止偏移，确保起点与终点分别落在非换行、非空的真实文字
/// 片段且对齐到 UTF-16 代理对边界，避免锚点或句尾角标意外落在换行符或半个
/// 代理对处丢失。
List<_SlotQuoteSpan> _clampSpansForInlines(
  List<_SlotQuoteSpan> spans,
  List<ExportInline> inlines,
  int totalLength,
) {
  final fullText = inlines.map((ExportInline run) => run.text).join();
  final textIntervals = <(int, int)>[];
  var cursor = 0;
  for (final run in inlines) {
    final end = cursor + run.text.length;
    if (!run.isLineBreak && run.text.isNotEmpty) {
      textIntervals.add((cursor, end));
    }
    cursor = end;
  }
  if (textIntervals.isEmpty) return const <_SlotQuoteSpan>[];

  final out = <_SlotQuoteSpan>[];
  for (final span in spans) {
    final rawStart = _alignSurrogateStart(
      fullText,
      span.start.clamp(0, totalLength),
    );
    final rawEnd = _alignSurrogateEnd(fullText, span.end.clamp(0, totalLength));
    if (rawEnd <= rawStart) continue;
    int? firstTextStart;
    int? lastTextEnd;
    for (final (a, b) in textIntervals) {
      if (b <= rawStart) continue;
      if (a >= rawEnd) break;
      final segStart = math.max(a, rawStart);
      final segEnd = math.min(b, rawEnd);
      if (segEnd <= segStart) continue;
      firstTextStart ??= segStart;
      lastTextEnd = segEnd;
    }
    if (firstTextStart == null || lastTextEnd == null) continue;
    out.add(
      _SlotQuoteSpan(
        ref: span.ref,
        start: firstTextStart,
        end: lastTextEnd,
        isStartOfQuote: span.isStartOfQuote,
        isEndOfQuote: span.isEndOfQuote,
      ),
    );
  }
  return out;
}

List<_SlotQuoteSpan> _clampSpansForCodeRuns(
  List<_SlotQuoteSpan> spans,
  List<DiaryExportCodeRun> runs,
  int totalLength,
) {
  final fullText = runs.map((DiaryExportCodeRun run) => run.text).join();
  final out = <_SlotQuoteSpan>[];
  for (final span in spans) {
    final start = _alignSurrogateStart(
      fullText,
      span.start.clamp(0, totalLength),
    );
    final end = _alignSurrogateEnd(fullText, span.end.clamp(0, totalLength));
    if (end <= start) continue;
    out.add(
      _SlotQuoteSpan(
        ref: span.ref,
        start: start,
        end: end,
        isStartOfQuote: span.isStartOfQuote,
        isEndOfQuote: span.isEndOfQuote,
      ),
    );
  }
  return out;
}

int _alignSurrogateStart(String text, int offset) {
  if (offset > 0 && offset < text.length) {
    final unit = text.codeUnitAt(offset);
    if (unit >= 0xDC00 && unit <= 0xDFFF) {
      return offset - 1;
    }
  }
  return offset;
}

int _alignSurrogateEnd(String text, int offset) {
  if (offset > 0 && offset < text.length) {
    final unit = text.codeUnitAt(offset);
    if (unit >= 0xDC00 && unit <= 0xDFFF) {
      return offset + 1;
    }
  }
  return offset;
}

List<int> _collectBoundaries(List<_SlotQuoteSpan> spans) {
  final points = <int>{};
  for (final span in spans) {
    points
      ..add(span.start)
      ..add(span.end);
  }
  return points.toList()..sort();
}

/// 收集落在 `(runStart, runEnd)` 内的切分点。
List<int> _cutsInRange(
  List<int> sortedBoundaries,
  String text,
  int runStart,
  int runEnd,
) {
  final cuts = <int>[runStart];
  for (final point in sortedBoundaries) {
    if (point <= runStart) continue;
    if (point >= runEnd) break;
    if (point > cuts.last && point < runEnd) {
      cuts.add(point);
    }
  }
  cuts.add(runEnd);
  return cuts;
}
