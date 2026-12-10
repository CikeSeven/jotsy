import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/database/app_database.dart' show DiaryCommentRowImages;
import 'diary_export_entry.dart';
import 'diary_export_pdf_emoji.dart';
import 'diary_export_pdf_inline.dart';
import 'diary_export_pdf_line_break.dart';
import 'diary_export_pdf_text_effects.dart';
import 'diary_export_quotes.dart';

/// PDF 的留言区：输入一篇日记与文案，输出接在正文之后的组件；没有留言时
/// 为空，文档与没有留言功能时相同。普通导出与成书共用（都经
/// `DiaryPdfWriter._entryWidgets`）。
///
/// - 每条留言拆成说明行与文字两个组件交给 `MultiPage` 分页：放进同一个
///   Column 会成为不可分页的整体，很长的留言整页放不下时排版会失败；
/// - 说明行（开头是心情）与留言文字里的 emoji 经 [emoji] 画成图片（嵌入字体
///   没有 emoji 字形，见 `DiaryPdfEmoji`）；有格式的留言按正文的行内样式写出
///   （[DiaryExportLabels.commentLines]，每行一段、可分页），没有格式的照旧；
/// - 留言图片：[images] 为已读出、已计入总量的图片（来源 → 字节），在文字
///   下面排成一行 [_imageExtent] 见方的圆角缩略图；不在其中的（不带媒体、
///   文件缺失）在文字里写成占位。
List<pw.Widget> buildDiaryPdfComments(
  DiaryExportEntry entry,
  DiaryExportLabels labels, {
  required DiaryPdfEmoji emoji,
  required DiaryPdfTextEffects effects,
  Map<String, Uint8List> images = const <String, Uint8List>{},
  DiaryExportQuotes quotes = DiaryExportQuotes.empty,
}) {
  if (entry.comments.isEmpty) {
    return const <pw.Widget>[];
  }
  const muted = pw.TextStyle(fontSize: 9.5, color: PdfColors.grey600);
  const quoteStyle = pw.TextStyle(
    fontSize: 10,
    color: PdfColors.grey700,
    lineSpacing: 2,
  );
  const text = pw.TextStyle(fontSize: 11, lineSpacing: 2);
  final widgets = <pw.Widget>[
    pw.SizedBox(height: 18),
    pw.Divider(color: PdfColors.grey300, thickness: 0.5),
    pw.SizedBox(height: 6),
    pw.Text(
      labels.commentsHeading,
      style: pw.TextStyle(
        fontSize: 12,
        fontWeight: pw.FontWeight.bold,
        color: PdfColors.grey800,
      ),
    ),
    pw.SizedBox(height: 6),
  ];
  for (final (index, comment) in entry.comments.indexed) {
    if (index > 0) {
      widgets.add(pw.SizedBox(height: 10));
    }
    final shown = <Uint8List>[
      for (final source in comment.imagePaths) ?images[source],
    ];
    final body = labels.commentText(
      comment,
      unrenderedImages: comment.imagePaths.length - shown.length,
    );
    final metaText = labels.commentMetaLine(entry, comment);
    final quoteRef = quotes.refForComment(comment.commentId);
    final pw.Widget metaWidget;
    if (quoteRef == null) {
      metaWidget = buildDiaryPdfText(metaText, emoji: emoji, style: muted);
    } else {
      final badgeStyle = effects.apply(
        muted.copyWith(
          color: kDiaryPdfQuoteAccent,
          fontWeight: pw.FontWeight.bold,
        ),
        isBold: true,
        isItalic: false,
      );
      metaWidget = pw.Anchor(
        name: quoteRef.commentAnchor,
        child: effects.wrap(
          pw.RichText(
            softWrap: true,
            overflow: pw.TextOverflow.span,
            lineSplitter: diaryPdfLineSplitter,
            text: pw.TextSpan(
              children: <pw.InlineSpan>[
                pw.TextSpan(
                  text: quoteRef.label,
                  style: badgeStyle,
                  annotation: pw.AnnotationLink(quoteRef.bodyAnchor),
                ),
                const pw.TextSpan(text: ' ', style: muted),
                diaryPdfTextSpan(metaText, style: muted, emoji: emoji),
              ],
            ),
          ),
        ),
      );
    }
    widgets
      ..add(metaWidget)
      ..add(pw.SizedBox(height: 2));
    if (comment.parsedQuote case final quote?) {
      // 逐行产出可跨页的引用块：配合 diaryPdfTextSpan + diaryPdfLineSplitter +
      // TextOverflow.span，既按中日韩规则逐字断行并渲染 emoji，也让旧备份恢复
      // 的超长无换行引用自动跨页，不触发 MultiPage PdfException。
      final quoteLines = quote.text.split('\n');
      for (final (lineIndex, line) in quoteLines.indexed) {
        widgets.add(
          pw.Container(
            width: double.infinity,
            decoration: const pw.BoxDecoration(
              color: PdfColors.grey100,
              border: pw.Border(
                left: pw.BorderSide(color: PdfColors.grey500, width: 2),
              ),
            ),
            padding: pw.EdgeInsets.fromLTRB(
              8,
              lineIndex == 0 ? 4 : 1,
              8,
              lineIndex == quoteLines.length - 1 ? 4 : 1,
            ),
            child: pw.RichText(
              text: line.isEmpty
                  ? const pw.TextSpan(text: ' ', style: quoteStyle)
                  : diaryPdfTextSpan(line, style: quoteStyle, emoji: emoji),
              softWrap: true,
              overflow: pw.TextOverflow.span,
              lineSplitter: diaryPdfLineSplitter,
            ),
          ),
        );
      }
      widgets.add(pw.SizedBox(height: 4));
    }
    if (labels.commentHasFormats(comment)) {
      // 有格式的留言：每行一段，片段经正文同一套行内样式
      // （[buildDiaryPdfInline]：网址链接可点，emoji 经 [effects] 画成图片），
      // 外层必须经 [DiaryPdfTextEffects.wrap] 接管画布，内置与导入字体的斜体
      // 倾斜变换和单字重补粗才会在绘制时生效。
      final lines = labels.commentLines(
        comment,
        unrenderedImages: comment.imagePaths.length - shown.length,
      );
      for (final line in lines) {
        widgets.add(
          effects.wrap(
            pw.SizedBox(
              width: double.infinity,
              child: pw.RichText(
                text: pw.TextSpan(
                  children: <pw.InlineSpan>[
                    for (final run in line)
                      buildDiaryPdfInline(
                        run,
                        text,
                        effects: effects,
                        bodyFontSize: text.fontSize!,
                      ),
                    if (line.isEmpty) const pw.TextSpan(text: ' ', style: text),
                  ],
                ),
                softWrap: true,
                overflow: pw.TextOverflow.span,
                lineSplitter: diaryPdfLineSplitter,
              ),
            ),
          ),
        );
      }
    } else if (body.isNotEmpty) {
      widgets.add(buildDiaryPdfText(body, emoji: emoji, style: text));
    }
    if (shown.isNotEmpty) {
      widgets
        ..add(pw.SizedBox(height: 4))
        ..add(
          pw.Wrap(
            spacing: 4,
            runSpacing: 4,
            children: <pw.Widget>[
              for (final bytes in shown)
                pw.ClipRRect(
                  horizontalRadius: 6,
                  verticalRadius: 6,
                  child: pw.Image(
                    pw.MemoryImage(bytes),
                    width: _imageExtent,
                    height: _imageExtent,
                    fit: pw.BoxFit.cover,
                  ),
                ),
            ],
          ),
        );
    }
  }
  return widgets;
}

/// 留言缩略图的边长（磅）：一行放得下六张，九张最多两行。
const double _imageExtent = 76;
