import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart' show Color, TextDirection;
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/database/app_database.dart' show DiaryCommentRowImages;
import '../../../core/services/diary_typography.dart';
import '../../../core/services/font_file_info.dart';
import '../models/diary_text_colors.dart';
import 'diary_export_blocks.dart';
import 'diary_export_book.dart';
import 'diary_export_code.dart';
import 'diary_export_entry.dart';
import 'diary_export_font.dart';
import 'diary_export_format.dart';
import 'diary_export_media.dart';
import 'diary_export_pdf_body.dart';
import 'diary_export_pdf_comments.dart';
import 'diary_export_pdf_emoji.dart';
import 'diary_export_pdf_inline.dart';
import 'diary_export_pdf_line_break.dart';
import 'diary_export_pdf_text_effects.dart';
import 'diary_export_quotes.dart';

/// PDF 用的字体，生成时按实际字符做子集嵌入。字体文件各约 8MB 起，加载一次
/// 后由调用方复用。
///
/// - 默认为内置 HarmonyOS Sans SC 常规与粗体；
/// - 正文排版选了导入字体（[load] 给出 `bodyFont`）且 pdf 库能嵌入时，整份
///   文档（标题、信息行、正文、目录与页码）改用它。导入字体只有一个字重，
///   粗体也用它（正文经 [DiaryPdfTextEffects] 补粗），避免在同一段里混用
///   两种字形；
/// - [bundled] 始终是内置常规体：导入字体缺字时回落到它（如只含西文的字体
///   遇到中文），代码块也用它（应用内代码块同样不跟随正文字体）。
class DiaryPdfFonts {
  const DiaryPdfFonts(this.regular, this.bold, {pw.Font? bundled})
    : bundled = bundled ?? regular;

  final pw.Font regular;
  final pw.Font bold;
  final pw.Font bundled;

  static Future<DiaryPdfFonts> load([DiaryExportFont? bodyFont]) async {
    const base = 'assets/fonts/harmonyos_sans_sc/HarmonyOS_Sans_SC';
    // 依次加载：资源包可能返回 SynchronousFuture，交给 Future.wait 会在
    // 结果写入前就完成，得到空列表。
    final regular = pw.Font.ttf(await rootBundle.load('${base}_Regular.ttf'));
    final imported = bodyFont == null ? null : embeddable(bodyFont.bytes);
    if (imported != null) {
      // 用不到内置粗体，不再读入。
      return DiaryPdfFonts(imported, imported, bundled: regular);
    }
    final bold = pw.Font.ttf(await rootBundle.load('${base}_Bold.ttf'));
    return DiaryPdfFonts(regular, bold);
  }

  /// 导入字体能否交给 pdf 库：先取出 TrueType 字面（TTC 取第一个），再试
  /// 解析一遍。CFF 轮廓、缺表、没有 Unicode 字符映射或解析出错时返回 null，
  /// 整份文档回落内置字体——字体在排版途中才被解析，那时出错会让整次导出
  /// 失败。
  @visibleForTesting
  static pw.Font? embeddable(Uint8List bytes) {
    final face = extractTrueTypeFace(bytes);
    if (face == null) {
      return null;
    }
    final data = ByteData.sublistView(face);
    try {
      final parser = TtfParser(data);
      // 子集写出时空格的字形是直接取用的（没有就会抛出）。
      if (parser.glyphOffsets.isEmpty ||
          !parser.charToGlyphIndexMap.containsKey(0x20)) {
        return null;
      }
    } catch (_) {
      // 调试模式下是断言失败，发布模式下多为越界；都按无法嵌入处理。
      return null;
    }
    return pw.Font.ttf(data);
  }
}

/// PDF 写出器：多篇日记连续排版进一个 A4 文档，页脚为页码。
///
/// 正文与其他格式读同一份块（[DiaryExportEntry.blocks]，块文档直接解析，
/// 保留嵌套深度与列表样式），经 prepareBody 检查图片、把媒体换为可读名称、
/// 压平透明色与代码着色，再由 pdf 库直接绘制，保持标题、列表、嵌套、引用与
/// 行内格式。所有图片先检查/载入后换成虚拟地址，避免缺图中断或泄露私有
/// 路径；高亮与应用配色同源。中文字体的粗斜体经 DiaryPdfTextEffects 在绘制时补偿。
/// 段落对齐、首行缩进与段间距同应用：首行缩进字数与段间距取 `write` 的
/// `typography` 快照（与 Word 同一口径），写出器不自行读取设置。
///
/// emoji（正文、标题、信息行里的心情、标签、留言、扉页与目录）经
/// [DiaryPdfEmoji] 画成图片：嵌入的字体没有 emoji 字形，写成文字会印成方框。
/// 所有组件先建好（emoji 只按字号占位并登记），再统一栅格化，最后才
/// `addPage` 与保存——扉页 `pw.Page` 的 `build` 到保存时才调用，所以扉页与
/// 目录也提前建好。有留言的日记在正文之后接留言区（[buildDiaryPdfComments]）。
///
/// 排版库生成文档时要同时持有全部图片；图片总量超过 [maxImageBytes] 时
/// 抛出 [DiaryExportTooLargeException]，请用户缩小范围或关闭图片，而不是
/// 让应用因内存不足被系统结束。
///
/// 导出成书（`book` 不为 null）时文档分三部分：扉页（单页：封面、书名、
/// 简介、统计行与导出日期，封面同样计入图片总量）、目录、正文（每章另起
/// 一页，以章节标题开头）。章节与各篇标题同时是 PDF 书签与命名目标，目录
/// 每行可点按跳转，并带真实页码：
/// - 页码只有正文绘制时才确定（`MultiPage` 排版时放不下的组件会挪到下一页
///   重排，排版阶段记下的页码不可靠），所以由 [_BookAnchor] 在绘制时记下；
/// - pdf 库按 `addPage` 的先后绘制，目录因此最后加入、以 `index` 插在扉页
///   之后：正文先绘制、页码已记下，目录绘制时再填（[pw.DelayedWidget]）。
///   页码与页脚同一套编号（扉页算第 1 页）。
class DiaryPdfWriter {
  const DiaryPdfWriter._();

  static const String _virtualImageHost = 'https://jotsy.export/';

  /// 图片总量上限（字节）：手机照片约 3~5MB 一张，约等于 40 张左右。
  static const int maxImageBytes = 160 * 1024 * 1024;
  static final PdfPageFormat _pageFormat = PdfPageFormat(
    21.0 * PdfPageFormat.cm,
    29.7 * PdfPageFormat.cm,
    marginAll: 2.0 * PdfPageFormat.cm,
  );

  /// 扉页封面的最大高度：书名、简介与统计行要留在同一页。
  static const double _maxCoverHeight = 11.0 * PdfPageFormat.cm;

  static Future<DiaryExportOutput> write(
    List<DiaryExportEntry> entries, {
    required DiaryExportOptions options,
    required DiaryExportLabels labels,
    required DiaryExportMediaLibrary media,
    required DiaryPdfFonts fonts,
    required String documentTitle,
    TextDirection textDirection = TextDirection.ltr,
    DiaryExportBookLayout? book,
    DiaryExportCodeTheme? code,
    DiaryTypography typography = const DiaryTypography(),
  }) async {
    final emoji = DiaryPdfEmoji(
      fontCovers: diaryPdfFontCoverage(<pw.Font>[fonts.regular, fonts.bundled]),
    );
    final textEffects = DiaryPdfTextEffects(
      regular: fonts.regular,
      bold: fonts.bold,
      bundled: fonts.bundled,
      emoji: emoji,
    );
    final theme = pw.ThemeData.withFont(
      base: fonts.regular,
      bold: fonts.bold,
      italic: fonts.regular,
      boldItalic: fonts.bold,
      fontFallback: <pw.Font>[fonts.bundled],
    );
    final images = <Uint8List>[];
    final imageCache = <String, Uint8List?>{};
    final document = pw.Document(
      theme: theme,
      title: documentTitle,
      creator: 'Jotsy',
      producer: 'Jotsy',
    );
    if (book != null) {
      await _writeBook(
        document,
        book,
        options: options,
        labels: labels,
        media: media,
        fonts: fonts,
        theme: theme,
        textEffects: textEffects,
        images: images,
        imageCache: imageCache,
        textDirection: textDirection,
        code: code,
        typography: typography,
        emoji: emoji,
      );
      return DiaryExportOutput.single(await document.save());
    }

    final content = <pw.Widget>[];
    for (var i = 0; i < entries.length; i++) {
      if (i > 0) {
        content.addAll(_entrySeparator());
      }
      content.addAll(
        await _entryWidgets(
          entries[i],
          entryIndex: i,
          options: options,
          labels: labels,
          media: media,
          fonts: fonts,
          theme: theme,
          textEffects: textEffects,
          images: images,
          imageCache: imageCache,
          textDirection: textDirection,
          code: code,
          typography: typography,
          emoji: emoji,
        ),
      );
    }
    // 组件已全部建好，emoji 都已登记（见类注释）。
    await emoji.rasterize();
    document.addPage(
      pw.MultiPage(
        pageFormat: _pageFormat,
        theme: theme,
        maxPages: 100000,
        footer: _footer,
        build: (pw.Context context) => content,
      ),
    );
    return DiaryExportOutput.single(await document.save());
  }

  static pw.Widget _footer(pw.Context context) => pw.Align(
    alignment: pw.Alignment.centerRight,
    child: pw.Text(
      '${context.pageNumber} / ${context.pagesCount}',
      style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
    ),
  );

  /// 篇与篇之间的细分隔线。
  static List<pw.Widget> _entrySeparator() => <pw.Widget>[
    pw.SizedBox(height: 20),
    pw.Divider(color: PdfColors.grey400, thickness: 0.5),
    pw.SizedBox(height: 16),
  ];

  /// 一篇日记的抬头与正文；[wrapTitle] 给标题套上书签锚点（成书时）。
  static Future<List<pw.Widget>> _entryWidgets(
    DiaryExportEntry entry, {
    required int entryIndex,
    required DiaryExportOptions options,
    required DiaryExportLabels labels,
    required DiaryExportMediaLibrary media,
    required DiaryPdfFonts fonts,
    required pw.ThemeData theme,
    required DiaryPdfTextEffects textEffects,
    required List<Uint8List> images,
    required Map<String, Uint8List?> imageCache,
    required TextDirection textDirection,
    DiaryExportCodeTheme? code,
    required DiaryTypography typography,
    required DiaryPdfEmoji emoji,
    pw.Widget Function(pw.Widget title)? wrapTitle,
  }) async {
    final quotes = DiaryExportQuotes.resolve(entry, entryIndex: entryIndex);
    final widgets = await _header(
      entry,
      options: options,
      labels: labels,
      media: media,
      images: images,
      imageCache: imageCache,
      emoji: emoji,
      textEffects: textEffects,
      panguSpacing: typography.panguSpacing,
      wrapTitle: wrapTitle,
    );
    final body = await prepareBody(
      entry,
      includeImages: options.includeMedia,
      labels: labels,
      media: media,
      images: images,
      imageCache: imageCache,
      code: code,
      quotes: quotes,
    );
    if (body != null) {
      widgets.addAll(
        buildDiaryPdfBody(
          body,
          theme: theme,
          codeFont: fonts.bundled,
          effects: textEffects,
          images: images,
          textDirection: textDirection,
          code: code,
          // 首行缩进字数与应用同一口径，宽度按 PDF 正文字号折算；行距与段间距
          // 同步跟随正文排版快照（PDF 不跟随应用的字号与字间距）。
          firstLineIndent: typography.firstLineIndent,
          markedFirstLineIndent: math.max(
            typography.firstLineIndent,
            DiaryTypography.paragraphFirstLineIndent,
          ),
          lineHeight: typography.lineHeight,
          paragraphSpacing: typography.paragraphSpacing,
          panguSpacing: typography.panguSpacing,
        ),
      );
    }
    // 留言图片与正文图片同样计入总量上限；不带媒体或读不出的写成占位。
    final commentImages = <String, Uint8List>{};
    if (options.includeMedia) {
      for (final comment in entry.comments) {
        for (final source in comment.imagePaths) {
          if (commentImages.containsKey(source)) continue;
          final bytes = await _loadPdfImageBytes(source, media, imageCache);
          if (bytes == null) continue;
          _addImage(images, bytes);
          commentImages[source] = bytes;
        }
      }
    }
    widgets.addAll(
      buildDiaryPdfComments(
        entry,
        labels,
        images: commentImages,
        emoji: emoji,
        effects: textEffects,
        quotes: quotes,
      ),
    );
    return widgets;
  }

  /// 成书：扉页 → 目录 → 正文（见类注释里的页码与绘制顺序）。
  static Future<void> _writeBook(
    pw.Document document,
    DiaryExportBookLayout book, {
    required DiaryExportOptions options,
    required DiaryExportLabels labels,
    required DiaryExportMediaLibrary media,
    required DiaryPdfFonts fonts,
    required pw.ThemeData theme,
    required DiaryPdfTextEffects textEffects,
    required List<Uint8List> images,
    required Map<String, Uint8List?> imageCache,
    required TextDirection textDirection,
    DiaryExportCodeTheme? code,
    required DiaryTypography typography,
    required DiaryPdfEmoji emoji,
  }) async {
    // 锚点 → 页码：正文绘制时由 _BookAnchor 写入，目录绘制时读取。
    final pages = <String, int>{};
    Uint8List? cover;
    if (options.includeMedia && book.coverPath != null) {
      final bytes = await _loadPdfImageBytes(
        book.coverPath!,
        media,
        imageCache,
      );
      if (bytes != null) {
        _addImage(images, bytes);
        cover = bytes;
      }
    }

    final content = <pw.Widget>[];
    final entryLevel = book.hasChapterHeadings ? 1 : 0;
    var bookEntryIndex = 0;
    for (var s = 0; s < book.sections.length; s++) {
      final section = book.sections[s];
      final title = section.title;
      if (title != null) {
        // 正文本身从新的一页开始，之后每章另起一页。
        if (s > 0) {
          content.add(pw.NewPage());
        }
        content.add(
          _BookAnchor(
            name: section.anchor,
            title: title,
            level: 0,
            pages: pages,
            child: pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 20),
              child: buildDiaryPdfText(
                title,
                emoji: emoji,
                panguSpacing: typography.panguSpacing,
                style: pw.TextStyle(
                  fontSize: 26,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
          ),
        );
      }
      for (var i = 0; i < section.entries.length; i++) {
        final entry = section.entries[i];
        if (i > 0) {
          content.addAll(_entrySeparator());
        }
        content.addAll(
          await _entryWidgets(
            entry,
            entryIndex: bookEntryIndex++,
            options: options,
            labels: labels,
            media: media,
            fonts: fonts,
            theme: theme,
            textEffects: textEffects,
            images: images,
            imageCache: imageCache,
            textDirection: textDirection,
            code: code,
            typography: typography,
            emoji: emoji,
            wrapTitle: (pw.Widget child) => _BookAnchor(
              name: book.anchorOf(entry),
              title: labels.titleOf(entry),
              level: entryLevel,
              pages: pages,
              child: child,
            ),
          ),
        );
      }
    }

    // 扉页与目录也先建好（emoji 要在栅格化之前登记，见类注释）。
    final titlePage = _titlePage(
      book,
      cover,
      emoji,
      panguSpacing: typography.panguSpacing,
    );
    final contents = _contents(
      book,
      labels,
      pages,
      emoji,
      panguSpacing: typography.panguSpacing,
    );
    await emoji.rasterize();
    document
      ..addPage(
        pw.Page(
          pageFormat: _pageFormat,
          theme: theme,
          build: (pw.Context context) => titlePage,
        ),
      )
      ..addPage(
        pw.MultiPage(
          pageFormat: _pageFormat,
          theme: theme,
          maxPages: 100000,
          footer: _footer,
          build: (pw.Context context) => content,
        ),
      )
      // 最后加入、插在扉页之后：绘制排在正文之后，页码已经记下。
      ..addPage(
        pw.MultiPage(
          pageFormat: _pageFormat,
          theme: theme,
          maxPages: 100000,
          footer: _footer,
          build: (pw.Context context) => contents,
        ),
        index: 1,
      );
  }

  static pw.Widget _titlePage(
    DiaryExportBookLayout book,
    Uint8List? cover,
    DiaryPdfEmoji emoji, {
    bool panguSpacing = false,
  }) {
    final info = cover == null ? null : ExportImageInfo.read(cover);
    pw.Widget? coverImage;
    if (cover != null && info != null && info.width > 0 && info.height > 0) {
      final scale = math.min(
        _pageFormat.availableWidth / info.width,
        _maxCoverHeight / info.height,
      );
      coverImage = pw.ClipRRect(
        horizontalRadius: 8,
        verticalRadius: 8,
        child: pw.Image(
          pw.MemoryImage(cover),
          width: info.width * scale,
          height: info.height * scale,
          fit: pw.BoxFit.contain,
        ),
      );
    }
    const muted = pw.TextStyle(fontSize: 11, color: PdfColors.grey700);
    return pw.Center(
      child: pw.Column(
        mainAxisSize: pw.MainAxisSize.min,
        children: <pw.Widget>[
          if (coverImage != null) ...<pw.Widget>[
            coverImage,
            pw.SizedBox(height: 28),
          ],
          buildDiaryPdfText(
            book.title,
            emoji: emoji,
            panguSpacing: panguSpacing,
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(fontSize: 30, fontWeight: pw.FontWeight.bold),
          ),
          if (book.description != null) ...<pw.Widget>[
            pw.SizedBox(height: 12),
            buildDiaryPdfText(
              book.description!,
              emoji: emoji,
              panguSpacing: panguSpacing,
              textAlign: pw.TextAlign.center,
              style: const pw.TextStyle(fontSize: 13, color: PdfColors.grey700),
            ),
          ],
          pw.SizedBox(height: 20),
          if (book.summaryLine.isNotEmpty)
            pw.Text(
              book.summaryLine,
              textAlign: pw.TextAlign.center,
              style: muted,
            ),
          pw.SizedBox(height: 4),
          pw.Text(
            book.exportedLine,
            textAlign: pw.TextAlign.center,
            style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey600),
          ),
        ],
      ),
    );
  }

  static List<pw.Widget> _contents(
    DiaryExportBookLayout book,
    DiaryExportLabels labels,
    Map<String, int> pages,
    DiaryPdfEmoji emoji, {
    bool panguSpacing = false,
  }) {
    final widgets = <pw.Widget>[
      pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 16),
        child: pw.Text(
          book.contentsTitle,
          style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
        ),
      ),
    ];
    final indent = book.hasChapterHeadings ? 16.0 : 0.0;
    for (final section in book.sections) {
      if (section.title != null) {
        widgets.add(
          _contentsRow(
            section.title!,
            section.anchor,
            pages,
            emoji: emoji,
            panguSpacing: panguSpacing,
            style: pw.TextStyle(fontSize: 12.5, fontWeight: pw.FontWeight.bold),
            top: widgets.length > 1 ? 10 : 0,
          ),
        );
      }
      for (final entry in section.entries) {
        widgets.add(
          _contentsRow(
            '${labels.formatDate(entry.createdAt.toLocal())}  '
            '${labels.titleOf(entry)}',
            book.anchorOf(entry),
            pages,
            emoji: emoji,
            panguSpacing: panguSpacing,
            style: const pw.TextStyle(fontSize: 11),
            indent: indent,
          ),
        );
      }
    }
    return widgets;
  }

  /// 目录的一行：点按跳到 [anchor]，右侧是它所在的页码。
  static pw.Widget _contentsRow(
    String text,
    String anchor,
    Map<String, int> pages, {
    required DiaryPdfEmoji emoji,
    required pw.TextStyle style,
    bool panguSpacing = false,
    double indent = 0,
    double top = 0,
  }) {
    return pw.Link(
      destination: anchor,
      child: pw.Padding(
        padding: pw.EdgeInsets.only(left: indent, top: top + 3, bottom: 3),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: <pw.Widget>[
            pw.Expanded(
              child: buildDiaryPdfText(
                text,
                emoji: emoji,
                panguSpacing: panguSpacing,
                style: style,
              ),
            ),
            pw.SizedBox(width: 12),
            // 排版时页码还不知道，先占一格；绘制时（正文已绘制完）再取。
            pw.SizedBox(
              width: 36,
              child: pw.DelayedWidget(
                build: (pw.Context context) => pw.Text(
                  pages[anchor]?.toString() ?? ' ',
                  style: style,
                  textAlign: pw.TextAlign.right,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Future<List<pw.Widget>> _header(
    DiaryExportEntry entry, {
    required DiaryExportOptions options,
    required DiaryExportLabels labels,
    required DiaryExportMediaLibrary media,
    required List<Uint8List> images,
    required Map<String, Uint8List?> imageCache,
    required DiaryPdfEmoji emoji,
    required DiaryPdfTextEffects textEffects,
    bool panguSpacing = false,
    pw.Widget Function(pw.Widget title)? wrapTitle,
  }) async {
    const muted = pw.TextStyle(fontSize: 10.5, color: PdfColors.grey700);
    final titleStyle = pw.TextStyle(
      fontSize: 20,
      fontWeight: pw.FontWeight.bold,
    );
    final title = entry.titleInlines.isEmpty
        ? buildDiaryPdfText(
            labels.titleOf(entry),
            emoji: emoji,
            panguSpacing: panguSpacing,
            style: titleStyle,
          )
        : textEffects.wrap(
            pw.RichText(
              softWrap: true,
              overflow: pw.TextOverflow.span,
              lineSplitter: diaryPdfLineSplitter,
              text: pw.TextSpan(
                children: buildDiaryPdfInlines(
                  _flattenColors(entry.titleInlines),
                  titleStyle,
                  effects: textEffects,
                  bodyFontSize: titleStyle.fontSize ?? 20,
                  panguSpacing: panguSpacing,
                ),
              ),
            ),
          );
    final widgets = <pw.Widget>[
      wrapTitle == null ? title : wrapTitle(title),
      if (entry.dated) ...<pw.Widget>[
        pw.SizedBox(height: 4),
        pw.Text(labels.formatDateTime(entry.createdAt.toLocal()), style: muted),
      ],
    ];
    if (options.includeMeta) {
      final meta = labels.metaLine(entry);
      if (meta.isNotEmpty) {
        widgets.add(buildDiaryPdfText(meta, emoji: emoji, style: muted));
      }
      if (entry.tagNames.isNotEmpty) {
        widgets.add(
          buildDiaryPdfText(
            entry.tagNames.map((String tag) => '#$tag').join('  '),
            emoji: emoji,
            style: const pw.TextStyle(
              fontSize: 10.5,
              color: PdfColors.blueGrey700,
            ),
          ),
        );
      }
    }
    if (options.includeMedia && entry.cover != null) {
      final bytes = await _loadPdfImageBytes(entry.cover!, media, imageCache);
      if (bytes != null) {
        // 计入总量（虚拟地址按下标取图，封面不经插件，放在列表里不影响）。
        _addImage(images, bytes);
        widgets
          ..add(pw.SizedBox(height: 12))
          ..add(
            pw.ClipRRect(
              horizontalRadius: 8,
              verticalRadius: 8,
              child: pw.Image(
                pw.MemoryImage(bytes),
                height: 260,
                fit: pw.BoxFit.cover,
              ),
            ),
          );
      }
    }
    widgets.add(pw.SizedBox(height: 14));
    return widgets;
  }

  /// 准备要绘制的正文块（见类注释）；没有可见内容时返回 null。除了把图片
  /// 字节计入 [images]，不改动任何东西：块与片段都不可变，结果是新列表。
  ///
  /// 依次：给了 [code] 时先为代码行着色（[DiaryExportCodeTheme.colorCodeBlocks]，
  /// 按语言整块高亮）；图片读出字节、读不出或关掉图片时整块去掉，否则计入
  /// [images] 并把来源换成按下标取图的虚拟地址；录音、视频、附件换成一行
  /// 名称（远程地址保留为链接，本地私有路径不写出）；分隔线原样保留（画成
  /// 横线）；最后把文字色与背景色压平到白纸上（表格逐格压平）。标注、折叠列表与
  /// 表格保持原来的块类型，由 [buildDiaryPdfBody] 专门绘制。
  @visibleForTesting
  static Future<List<ExportBlock>?> prepareBody(
    DiaryExportEntry entry, {
    required bool includeImages,
    required DiaryExportLabels labels,
    required DiaryExportMediaLibrary media,
    required List<Uint8List> images,
    Map<String, Uint8List?>? imageCache,
    DiaryExportCodeTheme? code,
    DiaryExportQuotes quotes = DiaryExportQuotes.empty,
  }) async {
    final cache = imageCache ?? <String, Uint8List?>{};
    final body = <ExportBlock>[];
    var hasContent = false;
    void addText(ExportBlock block, int blockIndex) {
      final annotated = quotes.applyToInlines(block.inlines, blockIndex);
      body.add(block.copyWith(inlines: _flattenColors(annotated)));
      hasContent = hasContent || block.plainText.trim().isNotEmpty;
    }

    final sourceBlocks = code?.colorCodeBlocks(entry.blocks) ?? entry.blocks;
    for (var blockIndex = 0; blockIndex < sourceBlocks.length; blockIndex++) {
      final block = sourceBlocks[blockIndex];
      switch (block.kind) {
        case ExportBlockKind.image:
          final bytes = includeImages
              ? await _loadPdfImageBytes(block.source!, media, cache)
              : null;
          if (bytes == null) {
            continue;
          }
          _addImage(images, bytes);
          body.add(
            block.copyWith(
              source: '$_virtualImageHost${images.length - 1}.png',
            ),
          );
          hasContent = true;
        case ExportBlockKind.media:
          final uri = Uri.tryParse(block.source!);
          final remote =
              uri != null && (uri.isScheme('http') || uri.isScheme('https'));
          body.add(
            block.paragraphWith(<ExportInline>[
              ExportInline(
                labels.mediaLine(block),
                link: remote ? block.source : null,
              ),
            ]),
          );
          hasContent = true;
        case ExportBlockKind.divider:
          // 由 buildDiaryPdfBody 画成横线。
          body.add(block);
          hasContent = true;
        case ExportBlockKind.table:
          body.add(
            block.copyWith(
              tableRows: <List<List<ExportInline>>>[
                for (var r = 0; r < block.tableRows.length; r++)
                  <List<ExportInline>>[
                    for (var c = 0; c < block.tableRows[r].length; c++)
                      _flattenColors(
                        quotes.applyToInlines(
                          block.tableRows[r][c],
                          blockIndex,
                          tableRow: r,
                          tableCol: c,
                        ),
                      ),
                  ],
              ],
            ),
          );
          hasContent = hasContent || block.plainText.trim().isNotEmpty;
        default:
          addText(block, blockIndex);
      }
    }
    return hasContent ? List<ExportBlock>.unmodifiable(body) : null;
  }

  /// PDF 的纸面颜色：页面不画背景，即白纸。
  static const Color _paper = Color(0xFFFFFFFF);

  /// 把文字色 / 背景色压平成叠在白纸上的不透明色（pdf 库填色时只写 RGB、
  /// 丢掉透明度，见 [flattenDiaryColors]）。完全透明与读不懂的颜色在解析
  /// 块时已经去掉（[ExportInline.fromAttributes]）。
  static List<ExportInline> _flattenColors(List<ExportInline> inlines) {
    final result = <ExportInline>[];
    for (final run in inlines) {
      if (run.color == null && run.background == null) {
        result.add(run);
        continue;
      }
      final flat = flattenDiaryColors(
        text: run.color,
        background: run.background,
        paper: _paper,
      );
      result.add(run.copyWith(color: flat.text, background: flat.background));
    }
    return result;
  }

  /// PDF 内嵌非 JPEG 大图的最大边长（A4 可用宽约 17cm，1600px 对应约 240 DPI）：
  /// - 已有 JPEG 直接直通给 `pw.MemoryImage`（`package:pdf` 原生写入 DCTDecode 流，
  ///   不做像素解码），避免在 Dart 侧把 48–50 MP 照片展开成 200+ MB 像素导致 OOM；
  /// - 非 JPEG（PNG / WebP / BMP）若直接交给 `package:pdf`，保存时会整张解码并写入
  ///   未压缩 RGBA，几十张即可撑爆内存；对中等尺寸以上且不超安全解码上限的非 JPEG
  ///   在后台 isolate 缩放、白底拍平并转为 JPEG 后直通嵌入。
  static const int _pdfMaxImageSide = 1600;
  static const int _pdfReencodeMinPixels = 512 * 512;
  static const int _pdfMaxTranscodePixels = 24 * 1024 * 1024;

  static Future<Uint8List?> _loadPdfImageBytes(
    String source,
    DiaryExportMediaLibrary media,
    Map<String, Uint8List?> cache,
  ) async {
    if (cache.containsKey(source)) {
      return cache[source];
    }
    final raw = await media.bytesOf(source);
    if (raw == null) {
      return cache[source] = null;
    }
    final info = ExportImageInfo.read(raw);
    if (info == null) {
      return cache[source] = null;
    }
    final pixels = info.width * info.height;
    final needsOptimize =
        info.mimeType != 'image/jpeg' &&
        pixels > _pdfReencodeMinPixels &&
        pixels <= _pdfMaxTranscodePixels;
    final result = needsOptimize
        ? await _transcodeNonJpegForPdf(raw) ?? raw
        : raw;
    return cache[source] = result;
  }

  static Future<Uint8List?> _transcodeNonJpegForPdf(Uint8List raw) =>
      Isolate.run(
        () => _optimizeNonJpegForPdf(raw),
        debugName: 'export.pdfImage',
      );

  /// 在后台 isolate 将高分辨率非 JPEG（PNG/WebP/BMP）烘焙方向、按需缩放到
  /// 打印清晰度并压平到白纸（[_paper]）转码为 JPEG，使 `package:pdf` 可走
  /// JPEG 零解码直通嵌入，避免数十张 PNG 展开 RGBA 撑爆内存。
  static Uint8List? _optimizeNonJpegForPdf(Uint8List raw) {
    final decoded = img.decodeImage(raw);
    if (decoded == null) return null;
    var image = img.bakeOrientation(decoded);
    final longest = math.max(image.width, image.height);
    if (longest > _pdfMaxImageSide) {
      final scale = _pdfMaxImageSide / longest;
      image = img.copyResize(
        image,
        width: math.max(1, (image.width * scale).round()),
        height: math.max(1, (image.height * scale).round()),
        interpolation: img.Interpolation.linear,
      );
    }
    if (image.hasAlpha) {
      final flat = img.Image(width: image.width, height: image.height);
      img.fill(flat, color: img.ColorRgb8(255, 255, 255));
      img.compositeImage(flat, image);
      image = flat;
    }
    return img.encodeJpg(image, quality: 86);
  }

  static void _addImage(List<Uint8List> images, Uint8List bytes) {
    images.add(bytes);
    final total = images.fold<int>(0, (int sum, Uint8List b) => sum + b.length);
    if (total > maxImageBytes) {
      throw DiaryExportTooLargeException(total);
    }
  }
}

/// 成书的章节与篇标题：PDF 书签（大纲）+ 命名目标，并在绘制时记下自己所在
/// 的页码供目录使用（见 [DiaryPdfWriter] 的类注释）。
class _BookAnchor extends pw.Outline {
  _BookAnchor({
    required super.name,
    required super.title,
    required super.level,
    required this.pages,
    required pw.Widget super.child,
  });

  final Map<String, int> pages;

  @override
  void paint(pw.Context context) {
    super.paint(context);
    pages[name] = context.pageNumber;
  }
}
