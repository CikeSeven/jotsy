import 'dart:math' as math;

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../utils/pangu_spacing.dart';
import '../models/diary_text_style_options.dart';
import 'diary_export_blocks.dart';
import 'diary_export_pdf_canvas.dart';
import 'diary_export_pdf_line_break.dart';
import 'diary_export_pdf_text_effects.dart';
import 'diary_export_quotes.dart';

/// 正文与留言区共用的引用标识强调色（与 HTML `--accent`、Word 书签同色系）。
const PdfColor kDiaryPdfQuoteAccent = PdfColor.fromInt(0xFF1E6586);

/// 正文引用文字的圆头虚线下划线颜色（经 [DiaryPdfTextCanvas] 绘制为虚线）。
const DiaryPdfDashedColor kDiaryPdfQuoteUnderline = DiaryPdfDashedColor.fromInt(
  0xFF1E6586,
);

/// 正文引用文字在白纸上的柔和底纹（约 10% 强调色叠在白纸上，保持高对比度）。
const PdfColor kDiaryPdfQuoteBackground = PdfColor.fromInt(0xFFE9F0F3);

/// 把一组行内片段（段落、标题、表格单元格共用）转为 PDF 片段；开启
/// [panguSpacing] 且不是代码块时，片段内部与跨片段交界处一并补齐盘古之白。
List<pw.InlineSpan> buildDiaryPdfInlines(
  List<ExportInline> runs,
  pw.TextStyle base, {
  required DiaryPdfTextEffects effects,
  required double bodyFontSize,
  bool isCodeBlock = false,
  bool panguSpacing = false,
  bool strike = false,
}) {
  final spans = <pw.InlineSpan>[];
  ExportInline? previous;
  // 高度取 0.6 倍字号（严格小于常见西文与中文字体的 ascent），既保证锚点落在
  // 该行文字上半部，又绝不撑大行高。
  final anchorHeight = (base.fontSize ?? bodyFontSize) * 0.6;
  for (final raw in runs) {
    if (raw.quoteAnchors.isNotEmpty) {
      for (final anchor in raw.quoteAnchors) {
        spans.add(
          pw.WidgetSpan(
            child: pw.Anchor(
              name: anchor,
              child: pw.SizedBox(width: 0, height: anchorHeight),
            ),
          ),
        );
      }
    }
    if (raw.quoteRef case final ref?) {
      spans.add(_buildQuoteBadgeSpan(ref, base, effects: effects));
      previous = null;
      continue;
    }
    final run = strike ? raw.copyWith(strike: true) : raw;
    if (panguSpacing &&
        !isCodeBlock &&
        previous != null &&
        previous.script == null &&
        run.script == null &&
        !(previous.code && run.code) &&
        hasPanguBoundaryBetween(previous.text, run.text)) {
      final prevSize = previous.sizeScale == null
          ? (base.fontSize ?? bodyFontSize)
          : bodyFontSize * previous.sizeScale!;
      final nextSize = run.sizeScale == null
          ? (base.fontSize ?? bodyFontSize)
          : bodyFontSize * run.sizeScale!;
      spans.add(diaryPdfPanguGap(math.min(prevSize, nextSize)));
    }
    spans.add(
      buildDiaryPdfInline(
        run,
        base,
        effects: effects,
        bodyFontSize: bodyFontSize,
        isCodeBlock: isCodeBlock,
        panguSpacing: panguSpacing,
      ),
    );
    if (run.text.isNotEmpty) {
      previous = run;
    }
  }
  return spans;
}

/// 正文引用句尾的上标编号角标（如 `[1]`），点按直达留言区对应留言。
pw.TextSpan _buildQuoteBadgeSpan(
  ExportQuoteRef ref,
  pw.TextStyle base, {
  required DiaryPdfTextEffects effects,
}) {
  final size = base.fontSize ?? 12;
  final style = effects.apply(
    base.copyWith(
      fontWeight: pw.FontWeight.bold,
      fontStyle: pw.FontStyle.normal,
      fontSize: size * DiaryScript.scale,
      color: kDiaryPdfQuoteAccent,
      decoration: pw.TextDecoration.none,
    ),
    isBold: true,
    isItalic: false,
  );
  return pw.TextSpan(
    text: ref.label,
    style: style,
    baseline: size * DiaryScript.superscript.baselineShift,
    annotation: pw.AnnotationLink(ref.commentAnchor),
  );
}

/// PDF 行内样式：把共用块模型的文字、颜色、装饰和链接叠到当前段落字阶。
/// 不改正文，不读取设置；字体回退、绘制补粗与 emoji 图片由
/// DiaryPdfTextEffects 负责。
pw.TextSpan buildDiaryPdfInline(
  ExportInline run,
  pw.TextStyle base, {
  required DiaryPdfTextEffects effects,
  required double bodyFontSize,
  bool isCodeBlock = false,
  bool panguSpacing = false,
}) {
  // 文字色 / 背景色已经在 prepareBody 中叠到纸面上。链接与行内代码
  // 只在未设颜色时使用默认值，避免用户的格式被整份默认样式替换。
  final color = run.color != null
      ? PdfColor.fromInt(run.color!.toARGB32())
      : run.link != null
      ? const PdfColor.fromInt(0x002AAB)
      : run.code && !isCodeBlock
      ? PdfColors.black
      : base.color;
  final background = run.background != null
      ? PdfColor.fromInt(run.background!.toARGB32())
      : run.code && !isCodeBlock
      ? const PdfColor.fromInt(0xFFDBDBDB)
      : run.quoted && !isCodeBlock
      ? kDiaryPdfQuoteBackground
      : null;
  final quoteDashedUnderline = run.quoted && !run.underline && run.link == null;
  final bold = run.bold || base.fontWeight == pw.FontWeight.bold;
  final italic = run.italic || base.fontStyle == pw.FontStyle.italic;
  // 字号档位按正文字号的倍数（与应用同一口径，认不出的数字字号按所在块
  // 的字号）；上下标再按所在字号缩小、抬高 / 降低基线，倍数与编辑器共用
  // [DiaryScript]（pdf 库的 baseline 为正时向上）。
  final scale = run.sizeScale;
  final size = scale == null ? base.fontSize : bodyFontSize * scale;
  final script = switch (run.script) {
    ExportScript.superscript => DiaryScript.superscript,
    ExportScript.subscript => DiaryScript.subscript,
    null => null,
  };
  final fontSize = script == null || size == null
      ? size
      : size * DiaryScript.scale;
  final baseline = script == null || size == null
      ? 0.0
      : size * script.baselineShift;
  final style = effects.apply(
    base.copyWith(
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
      fontStyle: italic ? pw.FontStyle.italic : pw.FontStyle.normal,
      fontSize: fontSize,
      color: color,
      background: background == null
          ? null
          : pw.BoxDecoration(
              color: background,
              borderRadius: run.code ? pw.BorderRadius.circular(3) : null,
            ),
      decoration: pw.TextDecoration.combine(<pw.TextDecoration>[
        if (run.underline || run.link != null || quoteDashedUnderline)
          pw.TextDecoration.underline,
        if (run.strike) pw.TextDecoration.lineThrough,
      ]),
      decorationStyle: pw.TextDecorationStyle.solid,
      decorationColor: quoteDashedUnderline ? kDiaryPdfQuoteUnderline : color,
      decorationThickness: quoteDashedUnderline ? 1.4 : 1,
    ),
    isBold: bold,
    isItalic: italic,
    isCodeBlock: isCodeBlock,
  );
  // 含中日韩文字时拆成可逐字断行的子片段（见 diaryPdfLineSplitter），
  // emoji 画成图片（见 DiaryPdfEmoji）；代码块、行内代码与上下标不插盘古之白。
  return diaryPdfTextSpan(
    run.text,
    style: style,
    baseline: baseline,
    annotation: run.link == null ? null : pw.AnnotationUrl(run.link!),
    emoji: effects.emoji,
    panguSpacing: panguSpacing && !isCodeBlock && !run.code && script == null,
  );
}
