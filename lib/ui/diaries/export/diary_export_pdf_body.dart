import 'dart:typed_data';

import 'package:flutter/widgets.dart' show TextDirection;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/services/diary_typography.dart';
import 'diary_export_blocks.dart';
import 'diary_export_code.dart';
import 'diary_export_pdf_callout.dart';
import 'diary_export_pdf_heading.dart';
import 'diary_export_pdf_inline.dart';
import 'diary_export_pdf_line_break.dart';
import 'diary_export_pdf_list_item.dart';
import 'diary_export_pdf_rich_blocks.dart';
import 'diary_export_pdf_text_effects.dart';

/// PDF 正文直接使用共用块模型渲染，不再调用编辑器插件。图片已在准备阶段
/// 载入并替换为虚拟地址，媒体已换为说明文字；这里不做 IO、不改原文。
/// 按段/代码行返回可分页的组件，避免把整篇长文放进一个不可分页的容器。
/// 图片（含并排的一排小图）、折叠列表与表格的画法见
/// `diary_export_pdf_rich_blocks.dart`，标注见 `diary_export_pdf_callout.dart`。
///
/// 正文顶层连续的小图与应用一样三张一排（[ExportBlock.thumbnailRow]）：
/// 一排的几块合成一个组件（[buildDiaryPdfThumbnailRow]），读到这一排第一张
/// 时整排画出、跳过其余几块。
///
/// 文字块一律铺满可用宽度再排版：pdf 库的 [pw.RichText] 在宽松约束下只取
/// 最长一行的宽度，单行段落的居中 / 右对齐就在这条窄框里“对齐”，落到页面
/// 上仍贴着左边（标题另经 [DiaryPdfHeading] 的 `alignment` 撑满）。
///
/// 首行缩进与应用一致（见 `DiaryParagraphBlock`）：[firstLineIndent] 为全局
/// 首行缩进的字数，[markedFirstLineIndent] 为带工具栏缩进标记的段落的字数
/// （两字与全局取较大者，由调用方换算好），按正文字号折成宽度；只缩进正文
/// 段落（媒体名称行与链接卡片标题这类 `standIn` 不算），居中、右对齐的段落不缩进，
/// 两端对齐照常缩进。中文要能在缩进之后接着排、按字换行，文字块经
/// `diary_export_pdf_line_break.dart` 逐字断行。
///
/// 行间距与应用及 Word 一致：[lineHeight] 为 `DiaryTypography.lineHeight`
/// （倍数，默认 1.55），按 `(lineHeight - 1) * 正文字号` 换算为 PDF 的
/// `lineSpacing`，作用于段落、列表、待办、折叠块、引用、标注与表格；软换行
/// 拆分出的多行组件之间与块间留白同步跟随，避免段间 / 项间比行内折行更挤。
/// 标题与代码块保持各自的紧凑行距，不跟随正文大行距。
///
/// 段间距与应用及 Word 一致：[paragraphSpacing] 为 `DiaryTypography.paragraphSpacing`
/// （逻辑像素），按 96 DPI（[diaryPdfPt]）折成磅后追加在正文段落（不含
/// `standIn`）末尾；列表、待办、折叠列表、引用、标注、标题、代码块与表格不追加，
/// 段内软换行之间也不追加。默认为 0，保持既有默认段距不变。
List<pw.Widget> buildDiaryPdfBody(
  List<ExportBlock> blocks, {
  required pw.ThemeData theme,
  required pw.Font codeFont,
  required DiaryPdfTextEffects effects,
  required List<Uint8List> images,
  required TextDirection textDirection,
  DiaryExportCodeTheme? code,
  double firstLineIndent = 0,
  double markedFirstLineIndent = 0,
  double lineHeight = DiaryTypography.defaultLineHeight,
  double paragraphSpacing = 0,
  bool panguSpacing = false,
}) {
  final result = <pw.Widget>[];
  final rtl = textDirection == TextDirection.rtl;
  final direction = rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr;
  final effectiveLineHeight = lineHeight.isFinite
      ? lineHeight.clamp(
          DiaryTypography.minLineHeight,
          DiaryTypography.maxLineHeight,
        )
      : DiaryTypography.defaultLineHeight;
  final bodyFontSize = theme.defaultTextStyle.fontSize ?? 12;
  final bodyLineSpacing = (effectiveLineHeight - 1.0) * bodyFontSize;
  final halfLineSpacing = bodyLineSpacing / 2;
  final bodyStyle = theme.defaultTextStyle.copyWith(
    lineSpacing: bodyLineSpacing,
  );
  final paragraphGap = paragraphSpacing.isFinite && paragraphSpacing > 0
      ? paragraphSpacing * diaryPdfPt
      : 0.0;
  var codeLine = 0;
  // 图片在准备阶段换成了按下标取图的虚拟地址（`…/<下标>.png`）。
  Uint8List? bytesOf(ExportBlock block) {
    final index = int.tryParse(
      Uri.tryParse(block.source ?? '')?.pathSegments.last.split('.').first ??
          '',
    );
    if (index == null || index < 0 || index >= images.length) return null;
    return images[index];
  }

  // 一个文字组件：[runs] 是整块的文字，或不能跨页的块里的一行（见循环里
  // 软换行的说明）；[first] / [last] 为它是不是块的第一 / 最后一行：标记、
  // 图标、首行缩进与段前距只在第一行，段后距只在最后一行，中间不加段距。
  // 整块一个组件时两者都为 true，与没有软换行时完全相同。
  pw.Widget textBlock(
    ExportBlock block,
    List<ExportInline> runs, {
    required bool first,
    required bool last,
  }) {
    final isCode = block.kind == ExportBlockKind.code;
    final palette = code?.paper;
    final base = isCode
        ? pw.TextStyle(
            font: codeFont,
            fontSize: 10,
            lineSpacing: 1,
            color: palette == null
                ? PdfColors.black
                : PdfColor.fromInt(palette.foreground.toARGB32()),
          )
        : bodyStyle;
    final checked = block.kind == ExportBlockKind.checked;
    // 已完成的待办与应用一样：没设颜色的文字转灰，整项划线。
    final style = checked ? base.copyWith(color: PdfColors.grey600) : base;
    final indentChars = first
        ? block.firstLineIndentOf(
            regular: firstLineIndent,
            marked: markedFirstLineIndent,
          )
        : 0.0;
    final spans = <pw.InlineSpan>[
      // pdf 库没有首行缩进，段首放一个占位宽度的空白组件：只占第一行，
      // 折行后的各行照常顶格；高度为 0，不改变行高。
      if (indentChars > 0)
        pw.WidgetSpan(
          child: pw.SizedBox(width: indentChars * (base.fontSize ?? 12)),
        ),
      ...buildDiaryPdfInlines(
        runs,
        style,
        effects: effects,
        bodyFontSize: base.fontSize ?? 12,
        isCodeBlock: isCode,
        panguSpacing: panguSpacing,
        strike: checked,
      ),
      if (runs.isEmpty) pw.TextSpan(text: ' ', style: base),
    ];
    final align = switch (block.align) {
      ExportAlign.center => pw.TextAlign.center,
      ExportAlign.end => rtl ? pw.TextAlign.left : pw.TextAlign.right,
      ExportAlign.justify => pw.TextAlign.justify,
      ExportAlign.start => rtl ? pw.TextAlign.right : pw.TextAlign.left,
    };
    // 撑满宽度，对齐才落在整行上（见本函数注释）。
    pw.Widget content = pw.SizedBox(
      width: double.infinity,
      child: pw.RichText(
        text: pw.TextSpan(children: spans),
        textDirection: direction,
        textAlign: align,
        softWrap: true,
        overflow: pw.TextOverflow.span,
        lineSplitter: diaryPdfLineSplitter,
      ),
    );
    if (isCode) {
      content = pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        color: palette == null
            ? PdfColors.grey100
            : PdfColor.fromInt(palette.background.toARGB32()),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.SizedBox(
              width: 24,
              child: pw.Text(
                '$codeLine',
                style: base.copyWith(
                  color: palette == null
                      ? PdfColors.grey600
                      : PdfColor.fromInt(palette.lineNumber.toARGB32()),
                ),
              ),
            ),
            pw.Expanded(child: content),
          ],
        ),
      );
    } else if (block.isListItem) {
      content = buildDiaryPdfListItem(
        block,
        content,
        base: base,
        textDirection: direction,
        continued: !first,
      );
    } else if (block.kind == ExportBlockKind.toggle) {
      content = buildDiaryPdfToggle(
        content,
        fontSize: base.fontSize ?? 12,
        textDirection: direction,
        continued: !first,
      );
    } else if (block.kind == ExportBlockKind.callout) {
      content = buildDiaryPdfCallout(
        block,
        content,
        base: base,
        textDirection: direction,
        emoji: effects.emoji,
        first: first,
        last: last,
        lineSpacing: bodyLineSpacing,
      );
    } else if (block.kind == ExportBlockKind.quote) {
      content = pw.Container(
        padding: const pw.EdgeInsetsDirectional.only(start: 10),
        decoration: const pw.BoxDecoration(
          border: pw.Border(
            left: pw.BorderSide(color: PdfColors.grey400, width: 2),
          ),
        ),
        child: content,
      );
    }
    final isCallout = block.kind == ExportBlockKind.callout;
    final extraBottom =
        block.kind == ExportBlockKind.paragraph && !block.standIn
        ? paragraphGap
        : 0.0;
    final topPadding = isCode || !first
        ? 0.0
        : isCallout
        ? 3.5
        : 3.5 + halfLineSpacing;
    final bottomPadding = isCode
        ? 0.0
        : !last
        ? (isCallout ? 0.0 : bodyLineSpacing)
        : isCallout
        ? 2.5
        : 2.5 + halfLineSpacing + extraBottom;
    return pw.Padding(
      padding: pw.EdgeInsetsDirectional.only(
        start: block.indent * 18.0,
        top: topPadding,
        bottom: bottomPadding,
      ),
      child: content,
    );
  }

  for (var i = 0; i < blocks.length; i++) {
    final block = blocks[i];
    final isCode = block.kind == ExportBlockKind.code;
    if (isCode) {
      codeLine++;
    } else {
      codeLine = 0;
    }
    pw.Widget content;
    if (block.kind == ExportBlockKind.image && block.thumbnailRow != null) {
      final end = exportThumbnailRowEnd(blocks, i);
      final row = buildDiaryPdfThumbnailRow(<(ExportBlock, Uint8List)>[
        for (final image in blocks.sublist(i, end))
          if (bytesOf(image) case final bytes?) (image, bytes),
      ], textDirection: direction);
      // 这一排其余几块已经画在里面。
      i = end - 1;
      if (row == null) continue;
      content = row;
    } else if (block.kind == ExportBlockKind.image) {
      final bytes = bytesOf(block);
      if (bytes == null) continue;
      final image = buildDiaryPdfImage(block, bytes, textDirection: direction);
      if (image == null) continue;
      content = image;
    } else if (block.kind == ExportBlockKind.divider) {
      // 与应用一样是一条横贯整行的细线，跟着所在层级缩进。
      content = pw.Padding(
        padding: pw.EdgeInsetsDirectional.only(start: block.indent * 18.0),
        child: pw.Divider(color: PdfColors.grey500, thickness: 0.7),
      );
    } else if (block.kind == ExportBlockKind.table) {
      // 一行一个组件（见 buildDiaryPdfTableRows），长表格能在行间换页；
      // 上下留白只加在首行之上、末行之下。
      final rows = buildDiaryPdfTableRows(
        block,
        base: bodyStyle,
        effects: effects,
        textDirection: direction,
        panguSpacing: panguSpacing,
      );
      for (final (index, row) in rows.indexed) {
        result.add(
          effects.wrap(
            pw.Padding(
              padding: pw.EdgeInsetsDirectional.only(
                start: block.indent * 18.0,
                top: index == 0 ? 6 : 0,
                bottom: index == rows.length - 1 ? 6 : 0,
              ),
              child: row,
            ),
          ),
        );
      }
      continue;
    } else if (block.kind == ExportBlockKind.heading) {
      content = DiaryPdfHeading.build(
        block,
        theme: theme,
        textDirection: direction,
        aligned: block.align != ExportAlign.start,
        effects: effects,
        panguSpacing: panguSpacing,
      );
    } else {
      // 软换行（[ExportInline.lineBreak]）：段落、引用与代码行的组件能跨页，
      // 整块一个 RichText，由 pdf 库在 `\n` 处换行。列表项、待办、折叠列表
      // 与标注是“标记 + 文字”的 Row，pdf 库不能在 Row 里分页，整块高过一页
      // 时整份导出失败，所以逐行各成一个组件（同留言），读起来仍是一块。
      final lines =
          block.isListItem ||
              block.kind == ExportBlockKind.toggle ||
              block.kind == ExportBlockKind.callout
          ? ExportBlock.splitLines(block.inlines)
          : <List<ExportInline>>[block.inlines];
      for (final (index, runs) in lines.indexed) {
        result.add(
          effects.wrap(
            textBlock(
              block,
              runs,
              first: index == 0,
              last: index == lines.length - 1,
            ),
          ),
        );
      }
      continue;
    }
    result.add(effects.wrap(content));
  }
  return result;
}
