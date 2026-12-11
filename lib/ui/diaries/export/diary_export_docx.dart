import 'dart:convert';
import 'dart:ui' show Color;

import '../../../core/database/app_database.dart' show DiaryCommentRowImages;
import '../../../core/database/diary_blocks/diary_blocks_schema.dart';
import '../../../core/services/diary_typography.dart';
import '../models/diary_callout_tone.dart';
import '../models/diary_code_block/diary_code_theme.dart';
import '../models/diary_text_colors.dart';
import 'diary_export_blocks.dart';
import 'diary_export_image_box.dart';
import 'diary_export_book.dart';
import 'diary_export_code.dart';
import 'diary_export_entry.dart';
import 'diary_export_format.dart';
import 'diary_export_media.dart';
import 'diary_export_quotes.dart';

/// Word（.docx）写出器：不依赖第三方库，直接生成 WordprocessingML 包。
///
/// 结构：每篇日记以“标题 + 日期行 + 信息行 + 标签行”开头，第二篇起另起
/// 一页；正文块映射为段落样式（标题、引用、代码），列表用带悬挂缩进的
/// 前缀符号（Word 的自动编号需要额外的 numbering 部件，前缀在任何编辑器
/// 里都显示一致）；图片按原比例缩放到版心宽度内嵌入，Word 不支持的格式
/// （WebP、HEIC）写成一行“[图片]”。给了代码配色（[DiaryExportCodeTheme]）
/// 时代码段落的底色与正文字色取纸面配色，记号按角色写成带颜色的 run。
/// 有留言的日记在正文之后写留言区（见 [_writeComments]）。
///
/// 正文的文字色与背景色写成 run 的 `w:color` 与 `w:shd`。Word 的颜色没有
/// 透明度，半透明的颜色（背景预设都是）先叠到纸面上再写（[flattenDiaryColors]）：
/// 正文叠在白纸上，代码块里的叠在代码底色上；代码里设过文字色的片段保留
/// 原色、不取记号色，与应用一致。
///
/// 产物是交给控制器打包的文件列表（容器扩展名 `.docx`）：图片按原文件
/// 流式写入，识别尺寸只读文件头，导出几百张照片也不会整份读进内存。
///
/// 导出成书（`book` 不为 null）时：第一页是扉页（封面、书名、简介、统计行与
/// 导出日期），另起一页是目录（章节与“日期  标题”，点按经书签跳到对应
/// 位置；不写页码——Word 的页码要靠目录域在打开后更新，生成时给不出真实
/// 值），每章另起一页、以大纲 1 级的章节标题开头，每篇标题降到大纲 2 级，
/// 正文标题的大纲级别随之顺延（字号不变），Word 的导航窗格按章、篇、小标题
/// 分层。普通导出的样式表与正文保持原样。
///
/// 标注写成带底色与左侧色条的段落（颜色取 [DiaryCalloutTone] 的纸面配色），
/// 以图标开头；折叠列表一律展开，标题前加 `▸ `，子块照常缩进跟在后面；表格
/// 写成铺满版心、等宽列、单线边框的 `w:tbl`（首行为表头时加粗、垫浅灰底并
/// 标为跨页重复的标题行），格里每段一个 `w:p`。上下标写成 `w:vertAlign`，
/// 行内字号按正文字号的倍数写 `w:sz`；引用与列表同样带段落对齐。
///
/// 注意：Word 严格校验 `w:pPr` / `w:rPr` 子元素的顺序，顺序错了会提示
/// “无法读取的内容”，下面拼接属性时都按 schema 顺序写出。
class DiaryDocxWriter {
  const DiaryDocxWriter._();

  /// A4 纸、四边 2.54cm 页边距时的版心宽度（twip），表格按它分列。
  static const int _textWidthTwips = 11906 - 2 * 1440;

  /// 应用的逻辑像素按 96 DPI 换到纸面（1px = 0.75pt），Word 字号用半磅。
  static int _bodyHalfPoints(DiaryTypography typography) =>
      (typography.fontSize * 1.5).round();

  /// A4 纸、四边 2.54cm 页边距时的版心宽度（EMU）；图片最大高度留出页眉。
  static const int _maxImageWidthEmu = 5731510;
  static const int _maxImageHeightEmu = 7315200;

  /// 扉页封面的最大高度（约 11.4cm），书名与统计行留在同一页。
  static const int _maxCoverHeightEmu = 4114800;

  /// 按 96 DPI 把像素换算成 EMU（1 英寸 = 914400 EMU）。
  static const int _emuPerPixel = 9525;

  /// 纸面颜色：文档不设页面背景，即白纸。
  static const Color _paper = Color(0xFFFFFFFF);

  /// 正文留言引用标识的虚线下划线与编号色（与 Hyperlink 同色系）、白纸淡底纹。
  static const String _quoteAccentHex = '1E6586';
  static const String _quoteTintHex = 'E9F0F3';

  static Future<DiaryExportOutput> write(
    List<DiaryExportEntry> entries, {
    required DiaryExportOptions options,
    required DiaryExportLabels labels,
    required DiaryExportMediaLibrary media,
    required String documentTitle,
    required String languageTag,
    List<String> fontFamilies = const <String>[],
    DateTime? now,
    DiaryExportBookLayout? book,
    DiaryExportCodeTheme? code,
    DiaryTypography typography = const DiaryTypography(),
  }) async {
    // 首行缩进按正文的字步进换成 twip（1px = 0.75pt = 15 twip），与 Normal
    // 样式的字号、字间距同一口径，缩进两字正好空出两个汉字。
    final builder = _DocxBuilder(
      firstLineTwips: (typography.firstLineIndentExtent * 15).round(),
      markedFirstLineTwips: (typography.paragraphFirstLineIndentExtent * 15)
          .round(),
      bodyHalfPoints: _bodyHalfPoints(typography),
    );
    if (book != null) {
      await _writeBook(
        builder,
        book,
        options: options,
        labels: labels,
        media: media,
        code: code,
      );
    } else {
      for (var i = 0; i < entries.length; i++) {
        await _writeEntry(
          builder,
          entries[i],
          entryIndex: i,
          pageBreakBefore: i > 0,
          options: options,
          labels: labels,
          media: media,
          code: code,
        );
      }
    }
    DiaryExportBundleFile text(String path, String content) =>
        DiaryExportBundleFile.bytes(path, utf8.encode(content));
    return DiaryExportOutput.bundle(
      <DiaryExportBundleFile>[
        // [Content_Types].xml 放在最前：部分读取器只按顺序查找它。
        text('[Content_Types].xml', _contentTypes),
        text('_rels/.rels', _packageRels),
        text(
          'docProps/core.xml',
          _coreProps(documentTitle, now ?? DateTime.now()),
        ),
        text('docProps/app.xml', _appProps),
        text(
          'word/styles.xml',
          _styles(
            languageTag,
            fontFamilies: fontFamilies,
            book: book == null
                ? null
                : (chapterHeadings: book.hasChapterHeadings),
            code: code?.paper,
            typography: typography.copyWith(),
          ),
        ),
        text('word/document.xml', builder.document()),
        text('word/_rels/document.xml.rels', builder.relationships()),
        for (final image in builder.images)
          image.media.file != null
              ? DiaryExportBundleFile.file(
                  'word/media/${image.name}',
                  image.media.file!,
                )
              : DiaryExportBundleFile.bytes(
                  'word/media/${image.name}',
                  image.media.bytes!,
                ),
      ],
      containerExtension: DiaryExportFormat.word.extension,
      containerMimeType: DiaryExportFormat.word.mimeType,
    );
  }

  static Future<void> _writeBook(
    _DocxBuilder b,
    DiaryExportBookLayout book, {
    required DiaryExportOptions options,
    required DiaryExportLabels labels,
    required DiaryExportMediaLibrary media,
    DiaryExportCodeTheme? code,
  }) async {
    final hasCover =
        options.includeMedia &&
        book.coverPath != null &&
        await _image(
          b,
          book.coverPath!,
          media,
          maxHeightEmu: _maxCoverHeightEmu,
        );
    if (!hasCover) {
      // 没有封面时书名往下放，扉页不至于头重脚轻。
      b.paragraph(style: 'BookSpacer', runs: const <String>[]);
    }
    b.paragraph(style: 'BookTitle', runs: <String>[b.run(book.title)]);
    if (book.description != null) {
      b.paragraph(
        style: 'BookDescription',
        runs: <String>[b.run(book.description!)],
      );
    }
    for (final line in <String>[book.summaryLine, book.exportedLine]) {
      if (line.isNotEmpty) {
        b.paragraph(style: 'BookMeta', runs: <String>[b.run(line)]);
      }
    }

    b.paragraph(
      style: 'TocHeading',
      pageBreakBefore: true,
      runs: <String>[b.run(book.contentsTitle)],
    );
    final chapters = book.hasChapterHeadings;
    for (final section in book.sections) {
      if (section.title != null) {
        b.paragraph(
          style: 'TocChapter',
          runs: <String>[
            b.internalLink(_bookmark(section.anchor), b.run(section.title!)),
          ],
        );
      }
      for (final entry in section.entries) {
        final line =
            '${labels.formatDate(entry.createdAt.toLocal())}\t'
            '${labels.titleOf(entry)}';
        b.paragraph(
          style: 'TocEntry',
          indentTwips: chapters ? 420 : null,
          runs: <String>[
            b.internalLink(_bookmark(book.anchorOf(entry)), b.run(line)),
          ],
        );
      }
    }

    var bookEntryIndex = 0;
    for (final section in book.sections) {
      final title = section.title;
      if (title != null) {
        b.paragraph(
          style: 'BookChapter',
          pageBreakBefore: true,
          bookmark: _bookmark(section.anchor),
          runs: <String>[b.run(title)],
        );
      }
      for (var i = 0; i < section.entries.length; i++) {
        final entry = section.entries[i];
        await _writeEntry(
          b,
          entry,
          entryIndex: bookEntryIndex++,
          // 章节标题后的第一篇与标题同页；其余每篇照常另起一页。
          pageBreakBefore: title == null || i > 0,
          options: options,
          labels: labels,
          media: media,
          code: code,
          titleStyle: 'BookEntry',
          bookmark: _bookmark(book.anchorOf(entry)),
        );
      }
    }
  }

  /// Word 书签名只能含字母、数字与下划线。
  static String _bookmark(String anchor) => anchor.replaceAll('-', '_');

  /// 内嵌一张图片；不带图片、找不到或 Word 不支持的格式（WebP）返回 false。
  static Future<bool> _image(
    _DocxBuilder b,
    String source,
    DiaryExportMediaLibrary media, {
    int maxHeightEmu = _maxImageHeightEmu,
    ExportBlock? block,
  }) async {
    final image = await _loadImage(source, media);
    if (image == null) return false;
    b.imageParagraph(
      image.$1,
      image.$2,
      maxHeightEmu: maxHeightEmu,
      block: block,
    );
    return true;
  }

  /// 找到一张能内嵌的图片；找不到或 Word 不支持的格式（WebP）为 null。
  static Future<(DiaryExportMediaFile, ExportImageInfo)?> _loadImage(
    String source,
    DiaryExportMediaLibrary media,
  ) async {
    final file = await media.resolve(source);
    final info = file == null ? null : await media.imageInfoOf(source);
    if (file == null || info == null || info.mimeType == 'image/webp') {
      return null;
    }
    return (file, info);
  }

  static Future<void> _writeEntry(
    _DocxBuilder b,
    DiaryExportEntry entry, {
    required int entryIndex,
    required bool pageBreakBefore,
    required DiaryExportOptions options,
    required DiaryExportLabels labels,
    required DiaryExportMediaLibrary media,
    DiaryExportCodeTheme? code,
    String titleStyle = 'Title',
    String? bookmark,
  }) async {
    final quotes = DiaryExportQuotes.resolve(entry, entryIndex: entryIndex);
    b.paragraph(
      style: titleStyle,
      pageBreakBefore: pageBreakBefore,
      bookmark: bookmark,
      runs: entry.titleInlines.isEmpty
          ? <String>[b.run(labels.titleOf(entry))]
          : b.inlines(entry.titleInlines),
    );
    if (entry.dated) {
      b.paragraph(
        style: 'DiaryMeta',
        runs: <String>[b.run(labels.formatDateTime(entry.createdAt.toLocal()))],
      );
    }
    if (options.includeMeta) {
      final meta = labels.metaLine(entry);
      if (meta.isNotEmpty) {
        b.paragraph(style: 'DiaryMeta', runs: <String>[b.run(meta)]);
      }
      if (entry.tagNames.isNotEmpty) {
        b.paragraph(
          style: 'DiaryMeta',
          runs: <String>[
            b.run(entry.tagNames.map((String t) => '#$t').join('  ')),
          ],
        );
      }
    }

    Future<bool> image(String source, {ExportBlock? block}) async =>
        options.includeMedia && await _image(b, source, media, block: block);

    // 并排的一排小图写成一段（见 _DocxBuilder.thumbnailRowParagraph）；与
    // 单张一样，与封面相同的那张不再重复，写不进去的写成占位、排在这一排
    // 后面。
    Future<void> thumbnailRow(List<ExportBlock> row) async {
      if (!options.includeMedia) return;
      final shown = <(DiaryExportMediaFile, ExportImageInfo, ExportBlock)>[];
      final missing = <ExportBlock>[];
      for (final block in row) {
        if (block.source == entry.cover) continue;
        final loaded = await _loadImage(block.source!, media);
        if (loaded == null) {
          missing.add(block);
        } else {
          shown.add((loaded.$1, loaded.$2, block));
        }
      }
      if (shown.isNotEmpty) b.thumbnailRowParagraph(shown);
      for (final block in missing) {
        b.paragraph(
          style: 'DiaryMeta',
          runs: <String>[b.run(labels.mediaLine(block))],
        );
      }
    }

    if (entry.cover != null) {
      await image(entry.cover!);
    }
    final blocks = entry.blocks;
    final codeRuns = code?.highlightBlocks(blocks);
    for (var index = 0; index < blocks.length; index++) {
      final block = blocks[index];
      switch (block.kind) {
        case ExportBlockKind.image when block.thumbnailRow != null:
          final end = exportThumbnailRowEnd(blocks, index);
          await thumbnailRow(blocks.sublist(index, end));
          // 这一排其余几块已经写进同一段。
          index = end - 1;
        case ExportBlockKind.image:
          if (block.source == entry.cover) {
            break;
          }
          if (!await image(block.source!, block: block) &&
              options.includeMedia) {
            b.paragraph(
              style: 'DiaryMeta',
              runs: <String>[b.run(labels.mediaLine(block))],
            );
          }
        case ExportBlockKind.media:
          b.paragraph(
            style: 'DiaryMeta',
            runs: <String>[b.run(labels.mediaLine(block))],
          );
        case ExportBlockKind.divider:
          b.paragraph(style: 'Divider', runs: const <String>[]);
        case ExportBlockKind.heading:
          b.paragraph(
            style: 'Heading${block.level.clamp(1, 6)}',
            align: block.align,
            runs: b.inlines(quotes.applyToInlines(block.inlines, index)),
          );
        case ExportBlockKind.quote:
          b.paragraph(
            style: 'Quote',
            align: block.align,
            runs: b.inlines(quotes.applyToInlines(block.inlines, index)),
          );
        case ExportBlockKind.code:
          final runs = codeRuns?[index];
          b.paragraph(
            style: 'CodeBlock',
            runs: runs == null
                ? (quotes.hasBlock(index)
                      ? b.inlines(
                          quotes.applyToInlines(block.inlines, index),
                          isCodeBlock: true,
                        )
                      : <String>[b.run(block.plainText)])
                : <String>[
                    for (final run
                        in (quotes.hasBlock(index)
                            ? quotes.applyToCodeRuns(runs, index)
                            : runs))
                      _codeRun(b, run, code!),
                  ],
          );
        case ExportBlockKind.bullet ||
            ExportBlockKind.ordered ||
            ExportBlockKind.checked ||
            ExportBlockKind.unchecked:
          final marker = switch (block.kind) {
            ExportBlockKind.checked => '☑',
            ExportBlockKind.unchecked => '☐',
            _ => block.listMarker,
          };
          b.paragraph(
            style: 'DiaryList',
            indentTwips: 420 * (block.indent + 1),
            hangingTwips: 420,
            align: block.align,
            runs: <String>[
              b.run('$marker\t'),
              ...b.inlines(quotes.applyToInlines(block.inlines, index)),
            ],
          );
        case ExportBlockKind.callout:
          final tone = DiaryCalloutTone.fromId(block.calloutTone);
          final fill = _hex(tone.paperBackground);
          // 上、下、右三边是与底色同色的细线，只用来留内边距（同代码块）；
          // 左边是 3pt 的强调色条。缩进让色条留在版心里，不压到页边距。
          String edge(String side, int size, int space, String color) =>
              '<w:$side w:val="single" w:sz="$size" w:space="$space" '
              'w:color="$color"/>';
          b.paragraph(
            style: 'Callout',
            align: block.align,
            indentTwips: 240 + 420 * block.indent,
            border:
                '${edge('top', 4, 4, fill)}'
                '${edge('left', 24, 8, _hex(tone.paperAccent))}'
                '${edge('bottom', 4, 4, fill)}${edge('right', 4, 6, fill)}',
            fill: fill,
            runs: <String>[
              b.run('${block.calloutIcon ?? kDiaryCalloutDefaultIcon} '),
              ...b.inlines(quotes.applyToInlines(block.inlines, index)),
            ],
          );
        case ExportBlockKind.toggle:
          // 导出时一律展开：标题前加 ▸，子块照常缩进跟在后面。
          b.paragraph(
            align: block.align,
            indentTwips: block.indent > 0 ? 420 * block.indent : null,
            runs: <String>[
              b.run('▸ '),
              ...b.inlines(quotes.applyToInlines(block.inlines, index)),
            ],
          );
        case ExportBlockKind.table:
          b.table(block, blockIndex: index, quotes: quotes);
        case ExportBlockKind.paragraph:
          // 口径见 ExportBlock.firstLineIndentOf（居中、右对齐与链接卡片的
          // 标题行不缩进，带工具栏缩进标记的按两字与全局取较大者）。
          final firstLine = block
              .firstLineIndentOf(
                regular: b.firstLineTwips.toDouble(),
                marked: b.markedFirstLineTwips.toDouble(),
              )
              .round();
          b.paragraph(
            align: block.align,
            indentTwips: block.indent > 0 ? 420 * block.indent : null,
            firstLineTwips: firstLine > 0 ? firstLine : null,
            runs: b.inlines(quotes.applyToInlines(block.inlines, index)),
          );
      }
    }
    await _writeComments(
      b,
      entry,
      labels,
      media: options.includeMedia ? media : null,
      quotes: quotes,
    );
  }

  /// 留言图片的最大高度（约 1.6 英寸）：比正文图片小得多，几张图不会占满
  /// 好几页。
  static const int _commentImageHeightEmu = 1463040;

  /// 留言区（没有留言时不写）：一条分隔线、加粗的“留言”，每条留言为一段
  /// 说明行（DiaryMeta，心情在开头）加一段文字，带图片时文字后面逐张内嵌（最高
  /// [_commentImageHeightEmu]）；[media] 为 null（不带媒体）或图片写不进去
  /// 时，这几张在文字里写成占位。
  ///
  /// 只用已有样式：样式表不随有没有留言变化，没有留言时文档逐字节不变。
  /// 标题不用 Heading 样式，免得每篇的“留言”都进 Word 的导航窗格；留言里的
  /// 换行写成 `w:br`，一条留言仍是一段，段间距不会把它拆散。
  static Future<void> _writeComments(
    _DocxBuilder b,
    DiaryExportEntry entry,
    DiaryExportLabels labels, {
    required DiaryExportMediaLibrary? media,
    DiaryExportQuotes quotes = DiaryExportQuotes.empty,
  }) async {
    if (entry.comments.isEmpty) {
      return;
    }
    b
      ..paragraph(style: 'Divider', runs: const <String>[])
      ..paragraph(runs: <String>[b.run(labels.commentsHeading, bold: true)]);
    for (final comment in entry.comments) {
      final quoteRef = quotes.refForComment(comment.commentId);
      if (quoteRef == null) {
        b.paragraph(
          style: 'DiaryMeta',
          runs: <String>[b.run(labels.commentMetaLine(entry, comment))],
        );
      } else {
        b.paragraph(
          style: 'DiaryMeta',
          bookmark: quoteRef.commentAnchor,
          runs: <String>[
            b.internalLink(
              quoteRef.bodyAnchor,
              b.run(quoteRef.label, bold: true, color: _quoteAccentHex),
            ),
            b.run(' ${labels.commentMetaLine(entry, comment)}'),
          ],
        );
      }
      if (comment.parsedQuote case final quote?) {
        b.paragraph(
          style: 'Quote',
          runs: <String>[
            for (final (index, line)
                in quote.text.split('\n').indexed) ...<String>[
              if (index > 0) '<w:r><w:br/></w:r>',
              b.run(line),
            ],
          ],
        );
      }
      // 先数清写得进去的图片：写不进去的在文字里写成占位，文字段落排在
      // 图片前面。
      final images = <(DiaryExportMediaFile, ExportImageInfo)>[];
      if (media != null) {
        for (final source in comment.imagePaths) {
          final image = await _loadImage(source, media);
          if (image != null) images.add(image);
        }
      }
      final text = labels.commentText(
        comment,
        unrenderedImages: comment.imagePaths.length - images.length,
      );
      if (labels.commentHasFormats(comment)) {
        // 有格式的留言按正文的行内写法写出（颜色本就不写，不必叠到纸面）。
        final lines = labels.commentLines(
          comment,
          unrenderedImages: comment.imagePaths.length - images.length,
        );
        b.paragraph(
          runs: <String>[
            for (final (index, line) in lines.indexed) ...<String>[
              if (index > 0) '<w:r><w:br/></w:r>',
              ...b.inlines(line),
            ],
          ],
        );
      } else if (text.isNotEmpty) {
        b.paragraph(
          runs: <String>[
            for (final (index, line) in text.split('\n').indexed) ...<String>[
              if (index > 0) '<w:r><w:br/></w:r>',
              b.run(line),
            ],
          ],
        );
      }
      for (final (file, info) in images) {
        b.imageParagraph(file, info, maxHeightEmu: _commentImageHeightEmu);
      }
    }
  }

  /// 一段代码：用户设过的文字色优先于记号色，颜色叠在代码底色上；没设
  /// 颜色的无角色文字用 CodeBlock 样式里的正文字色。
  static String _codeRun(
    _DocxBuilder b,
    DiaryExportCodeRun run,
    DiaryExportCodeTheme code,
  ) {
    if (run.quoteRef case final ref?) {
      return b.quoteBadgeRun(ref);
    }
    final palette = code.paper;
    final own = _flatColors(run.color, run.background, palette.background);
    final xml = b.run(
      run.text,
      italic: code.italicFor(run.role),
      underlineStyle: run.quoted ? 'dash' : null,
      underlineColor: run.quoted ? _quoteAccentHex : null,
      color:
          own.color ??
          (run.role == null ? null : _hex(palette.tokens[run.role]!)),
      background: own.fill,
    );
    return b.wrapBookmarks(run.quoteAnchors, xml);
  }

  static String _coreProps(String title, DateTime now) {
    final stamp = '${now.toUtc().toIso8601String().split('.').first}Z';
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
        'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" '
        'xmlns:dcmitype="http://purl.org/dc/dcmitype/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">'
        '<dc:title>${_xml(title)}</dc:title><dc:creator>Jotsy</dc:creator>'
        '<dcterms:created xsi:type="dcterms:W3CDTF">$stamp</dcterms:created>'
        '<dcterms:modified xsi:type="dcterms:W3CDTF">$stamp</dcterms:modified>'
        '</cp:coreProperties>';
  }

  static const String _appProps =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
      '<Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties">'
      '<Application>Jotsy</Application></Properties>';

  static const String _contentTypes =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Default Extension="png" ContentType="image/png"/>'
      '<Default Extension="jpeg" ContentType="image/jpeg"/>'
      '<Default Extension="gif" ContentType="image/gif"/>'
      '<Default Extension="bmp" ContentType="image/bmp"/>'
      '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
      '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
      '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>'
      '<Override PartName="/docProps/app.xml" ContentType="application/vnd.openxmlformats-officedocument.extended-properties+xml"/>'
      '</Types>';

  static const String _packageRels =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
      '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>'
      '<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/extended-properties" Target="docProps/app.xml"/>'
      '</Relationships>';

  /// 样式表：正文数值跟随 [typography]；中文字体交给系统（东亚字体留空
  /// 时 Word 按语言选择默认中文字体，Windows 与 macOS 都能正常显示）。
  ///
  /// 用户选了导入字体时（[fontFamilies] 不为空）默认字体的西文与东亚槽位都
  /// 写它的第一个字族名（英文名优先，跨平台最容易匹配），整份文档跟随；复杂
  /// 文种（阿拉伯文等）槽位留给 Word 默认字体，导入字体多半没有这些字形；
  /// 代码样式仍是 Consolas。字体文件不嵌入，没装这款字体的设备由 Word 换用
  /// 默认字体。
  ///
  /// 成书时（[book] 不为 null）另加扉页、目录、章节与篇标题的样式，正文
  /// 标题的大纲级别顺延到章、篇之下（有章节标题时顺延两级，否则一级）。
  ///
  /// 给了代码配色 [code] 时，代码段落的底色与正文字色取它；没给时为浅灰底、
  /// 默认字色。
  static String _styles(
    String languageTag, {
    required List<String> fontFamilies,
    required DiaryTypography typography,
    ({bool chapterHeadings})? book,
    DiaryCodePalette? code,
  }) {
    final font = fontFamilies.isEmpty ? null : _xml(fontFamilies.first);
    final entryLevel = book == null ? 0 : (book.chapterHeadings ? 1 : 0);
    final shift = book == null ? 0 : entryLevel + 1;
    final codeFill = code == null ? 'F1F3F4' : _hex(code.background);
    // 应用的逻辑像素按 96 DPI 换到纸面：1px = 0.75pt。Word 字号用半磅，
    // 字间距 / 段后间距用 twip（1/20pt），倍数行距用 1/240 行。
    final size = _bodyHalfPoints(typography);
    final tracking = (typography.letterSpacing * 15).round();
    final after = (typography.paragraphSpacing * 15).round();
    final line = (typography.lineHeight * 240).round();
    final headingTracking = '<w:spacing w:val="$tracking"/>';
    // 盘古之白：开启时启用 Word 原生中西文 / 中数字自动间距，代码块显式关闭。
    // CT_PPr 顺序：keepNext / pBdr / shd / tabs → autoSpaceDE → autoSpaceDN →
    // spacing → ind → jc → outlineLvl。
    final autoSpace = typography.panguSpacing
        ? '<w:autoSpaceDE/><w:autoSpaceDN/>'
        : '';
    final codeNoAutoSpace = typography.panguSpacing
        ? '<w:autoSpaceDE w:val="0"/><w:autoSpaceDN w:val="0"/>'
        : '';
    // 与底色同色的边框只用来留内边距：相邻代码段落的边框相同，Word 把它们
    // 合成一个框，整块代码四周留白，文字不贴着底色边缘。CT_PPr 顺序：
    // pBdr → shd → spacing。
    String codeEdge(String side, int space) =>
        '<w:$side w:val="single" w:sz="4" w:space="$space" w:color="$codeFill"/>';
    final codeBorder =
        '<w:pBdr>${codeEdge('top', 4)}${codeEdge('left', 6)}'
        '${codeEdge('bottom', 4)}${codeEdge('right', 6)}</w:pBdr>';
    // CT_RPr 顺序：rFonts → color → sz。
    final codeColor = code == null
        ? ''
        : '<w:color w:val="${_hex(code.foreground)}"/>';
    String style(
      String id,
      String name, {
      String type = 'paragraph',
      String pPr = '',
      String rPr = '',
      bool basedOnNormal = false,
    }) =>
        '<w:style w:type="$type" w:styleId="$id"><w:name w:val="$name"/>'
        '${type == 'paragraph' && basedOnNormal ? '<w:basedOn w:val="Normal"/>' : ''}'
        '<w:qFormat/>'
        '${pPr.isEmpty ? '' : '<w:pPr>$pPr</w:pPr>'}'
        '${rPr.isEmpty ? '' : '<w:rPr>$rPr</w:rPr>'}</w:style>';

    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        '<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:docDefaults><w:rPrDefault><w:rPr>'
        // w:rFonts 必须是 w:rPr 的第一个子元素。
        '${font == null ? '' : '<w:rFonts w:ascii="$font" w:eastAsia="$font" w:hAnsi="$font"/>'}'
        '<w:sz w:val="22"/><w:szCs w:val="22"/>'
        '<w:lang w:val="${_xml(languageTag)}" w:eastAsia="${_xml(languageTag)}"/></w:rPr></w:rPrDefault>'
        '<w:pPrDefault><w:pPr><w:spacing w:after="120" w:line="360" w:lineRule="auto"/></w:pPr></w:pPrDefault>'
        '</w:docDefaults>'
        // 正文只在 Normal 上写排版数值；抬头、扉页、目录与代码块不继承
        // Normal，继续使用各自的文档规格，避免放大正文时它们也被拉开。
        '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/>'
        '<w:pPr>$autoSpace<w:spacing w:after="$after" w:line="$line" w:lineRule="auto"/></w:pPr>'
        '<w:rPr>$headingTracking<w:sz w:val="$size"/><w:szCs w:val="$size"/></w:rPr></w:style>'
        '${style('Title', 'Title', pPr: '<w:keepNext/>$autoSpace<w:spacing w:after="60"/>', rPr: '<w:b/><w:bCs/><w:sz w:val="40"/><w:szCs w:val="40"/>')}'
        '${style('DiaryMeta', 'Diary Meta', pPr: '<w:spacing w:after="60"/>', rPr: '<w:color w:val="6B7280"/><w:sz w:val="20"/><w:szCs w:val="20"/>')}'
        '${style('Heading1', 'heading 1', pPr: '<w:keepNext/>$autoSpace<w:spacing w:before="240" w:after="120"/><w:outlineLvl w:val="${0 + shift}"/>', rPr: '<w:b/><w:bCs/>$headingTracking<w:sz w:val="32"/><w:szCs w:val="32"/>')}'
        '${style('Heading2', 'heading 2', pPr: '<w:keepNext/>$autoSpace<w:spacing w:before="200" w:after="100"/><w:outlineLvl w:val="${1 + shift}"/>', rPr: '<w:b/><w:bCs/>$headingTracking<w:sz w:val="28"/><w:szCs w:val="28"/>')}'
        '${style('Heading3', 'heading 3', pPr: '<w:keepNext/>$autoSpace<w:spacing w:before="160" w:after="80"/><w:outlineLvl w:val="${2 + shift}"/>', rPr: '<w:b/><w:bCs/>$headingTracking<w:sz w:val="24"/><w:szCs w:val="24"/>')}'
        // 四到六级沿用同一写法，字号逐级再小一档，大纲级别同样顺延。
        '${style('Heading4', 'heading 4', pPr: '<w:keepNext/>$autoSpace<w:spacing w:before="140" w:after="70"/><w:outlineLvl w:val="${3 + shift}"/>', rPr: '<w:b/><w:bCs/>$headingTracking<w:sz w:val="22"/><w:szCs w:val="22"/>')}'
        '${style('Heading5', 'heading 5', pPr: '<w:keepNext/>$autoSpace<w:spacing w:before="120" w:after="60"/><w:outlineLvl w:val="${4 + shift}"/>', rPr: '<w:b/><w:bCs/>$headingTracking<w:sz w:val="21"/><w:szCs w:val="21"/>')}'
        '${style('Heading6', 'heading 6', pPr: '<w:keepNext/>$autoSpace<w:spacing w:before="120" w:after="60"/><w:outlineLvl w:val="${5 + shift}"/>', rPr: '<w:b/><w:bCs/>$headingTracking<w:sz w:val="20"/><w:szCs w:val="20"/>')}'
        // 列表与引用跟随正文字号、行距、字距，但不追加段间距（与编辑器一致）。
        '${style('DiaryList', 'Diary List', basedOnNormal: true, pPr: '<w:spacing w:after="120"/>')}'
        '${style('Quote', 'Quote', basedOnNormal: true, pPr: '<w:pBdr><w:left w:val="single" w:sz="18" w:space="8" w:color="C7CCD1"/></w:pBdr><w:spacing w:after="120"/><w:ind w:left="360"/>', rPr: '<w:i/><w:iCs/><w:color w:val="5F6368"/>')}'
        // 标注的底色、色条与缩进按档位写在段落上，样式只管段间距。
        '${style('Callout', 'Callout', basedOnNormal: true, pPr: '<w:spacing w:before="120" w:after="120"/>')}'
        // 表格格子里的段落不追加段间距；表格后的空段落压到很矮。
        '${style('TableText', 'Table Text', basedOnNormal: true, pPr: '<w:spacing w:after="0"/>')}'
        '${style('TableAfter', 'Table After', pPr: '<w:spacing w:after="0" w:line="120" w:lineRule="exact"/>', rPr: '<w:sz w:val="12"/><w:szCs w:val="12"/>')}'
        '${style('Divider', 'Divider', pPr: '<w:pBdr><w:bottom w:val="single" w:sz="6" w:space="1" w:color="C7CCD1"/></w:pBdr>')}'
        '${style('CodeBlock', 'Code Block', pPr: '$codeBorder<w:shd w:val="clear" w:color="auto" w:fill="$codeFill"/>$codeNoAutoSpace<w:spacing w:after="0" w:line="276" w:lineRule="auto"/>', rPr: '<w:rFonts w:ascii="Consolas" w:hAnsi="Consolas" w:cs="Consolas"/>$codeColor<w:sz w:val="20"/><w:szCs w:val="20"/>')}'
        '${style('InlineCode', 'Inline Code', type: 'character', rPr: '<w:rFonts w:ascii="Consolas" w:hAnsi="Consolas" w:cs="Consolas"/><w:spacing w:val="0"/><w:sz w:val="22"/><w:szCs w:val="22"/><w:shd w:val="clear" w:color="auto" w:fill="F1F3F4"/>')}'
        '${style('Hyperlink', 'Hyperlink', type: 'character', rPr: '<w:color w:val="1E6586"/><w:u w:val="single"/>')}'
        '${book == null ? '' : _bookStyles(style, entryLevel: entryLevel, autoSpace: autoSpace)}'
        '</w:styles>';
  }

  static String _bookStyles(
    String Function(String id, String name, {String pPr, String rPr}) style, {
    required int entryLevel,
    String autoSpace = '',
  }) {
    return '${style('BookSpacer', 'Book Spacer', pPr: '<w:spacing w:before="2400" w:after="0"/>')}'
        '${style('BookTitle', 'Book Title', pPr: '$autoSpace<w:spacing w:before="480" w:after="240"/><w:jc w:val="center"/>', rPr: '<w:b/><w:bCs/><w:sz w:val="56"/><w:szCs w:val="56"/>')}'
        '${style('BookDescription', 'Book Description', pPr: '$autoSpace<w:spacing w:after="240"/><w:jc w:val="center"/>', rPr: '<w:color w:val="5F6368"/><w:sz w:val="24"/><w:szCs w:val="24"/>')}'
        '${style('BookMeta', 'Book Meta', pPr: '<w:spacing w:after="60"/><w:jc w:val="center"/>', rPr: '<w:color w:val="6B7280"/><w:sz w:val="20"/><w:szCs w:val="20"/>')}'
        '${style('TocHeading', 'Book Contents Heading', pPr: '<w:keepNext/>$autoSpace<w:spacing w:after="240"/>', rPr: '<w:b/><w:bCs/><w:sz w:val="36"/><w:szCs w:val="36"/>')}'
        '${style('TocChapter', 'Book Contents Chapter', pPr: '<w:keepNext/>$autoSpace<w:spacing w:before="120" w:after="60"/>', rPr: '<w:b/><w:bCs/>')}'
        '${style('TocEntry', 'Book Contents Entry', pPr: '<w:tabs><w:tab w:val="left" w:pos="2400"/></w:tabs>$autoSpace<w:spacing w:after="40"/>')}'
        '${style('BookChapter', 'Book Chapter', pPr: '<w:keepNext/>$autoSpace<w:spacing w:before="1200" w:after="480"/><w:outlineLvl w:val="0"/>', rPr: '<w:b/><w:bCs/><w:sz w:val="52"/><w:szCs w:val="52"/>')}'
        '${style('BookEntry', 'Book Entry', pPr: '<w:keepNext/>$autoSpace<w:spacing w:after="60"/><w:outlineLvl w:val="$entryLevel"/>', rPr: '<w:b/><w:bCs/><w:sz w:val="40"/><w:szCs w:val="40"/>')}';
  }
}

/// 拼接 document.xml 与其关系文件；图片与链接按出现顺序分配关系 id。
class _DocxBuilder {
  _DocxBuilder({
    this.firstLineTwips = 0,
    this.markedFirstLineTwips = 0,
    this.bodyHalfPoints = 24,
  });

  /// 正文段落的首行缩进（twip），0 为不缩进。
  final int firstLineTwips;

  /// 带首行缩进标记的段落的首行缩进（twip）。
  final int markedFirstLineTwips;

  /// 正文字号（半磅）：行内字号按它的倍数写出。
  final int bodyHalfPoints;

  final StringBuffer _body = StringBuffer();
  final List<String> _relationships = <String>[];
  final List<({String name, DiaryExportMediaFile media})> images =
      <({String name, DiaryExportMediaFile media})>[];
  final Map<String, String> _linkIds = <String, String>{};
  int _drawingId = 0;
  int _bookmarkId = 0;

  String _nextRelationshipId() => 'rId${_relationships.length + 2}';

  String run(
    String text, {
    bool bold = false,
    bool italic = false,
    bool underline = false,
    String? underlineStyle,
    String? underlineColor,
    bool strike = false,
    String? characterStyle,
    String? color,
    String? background,
    int? halfPoints,
    ExportScript? script,
  }) {
    final rPr = StringBuffer();
    // CT_RPr 顺序：rStyle → b → i → strike → color → sz → szCs → u → shd
    // → vertAlign。
    if (characterStyle != null) {
      rPr.write('<w:rStyle w:val="$characterStyle"/>');
    }
    if (bold) rPr.write('<w:b/><w:bCs/>');
    if (italic) rPr.write('<w:i/><w:iCs/>');
    if (strike) rPr.write('<w:strike/>');
    if (color != null) rPr.write('<w:color w:val="$color"/>');
    if (halfPoints != null) {
      rPr.write('<w:sz w:val="$halfPoints"/><w:szCs w:val="$halfPoints"/>');
    }
    if (underlineStyle != null) {
      final colorAttr = underlineColor == null
          ? ''
          : ' w:color="$underlineColor"';
      rPr.write('<w:u w:val="$underlineStyle"$colorAttr/>');
    } else if (underline) {
      rPr.write('<w:u w:val="single"/>');
    }
    // 用 shd 而不是 highlight：highlight 只有 16 种固定颜色。直接格式覆盖
    // 字符样式，行内代码的浅灰底与链接色都让位于用户设的颜色。
    if (background != null) {
      rPr.write('<w:shd w:val="clear" w:color="auto" w:fill="$background"/>');
    }
    // Word 自己把上下标缩小并抬高 / 降低基线。
    switch (script) {
      case ExportScript.superscript:
        rPr.write('<w:vertAlign w:val="superscript"/>');
      case ExportScript.subscript:
        rPr.write('<w:vertAlign w:val="subscript"/>');
      case null:
    }
    final props = rPr.isEmpty ? '' : '<w:rPr>$rPr</w:rPr>';
    final parts = text.split('\t');
    final content = StringBuffer();
    for (var i = 0; i < parts.length; i++) {
      if (i > 0) content.write('<w:tab/>');
      if (parts[i].isNotEmpty) {
        content.write('<w:t xml:space="preserve">${_xml(parts[i])}</w:t>');
      }
    }
    return '<w:r>$props$content</w:r>';
  }

  /// [bold] 把整段加粗（表头格子）。块内换行（[ExportInline.lineBreak]）
  /// 写成段内换行 `<w:br/>`，仍是同一段（列表项不会多出一个标记）。
  List<String> inlines(
    List<ExportInline> runs, {
    bool bold = false,
    bool isCodeBlock = false,
  }) {
    return <String>[
      for (final inline in runs)
        if (inline.isLineBreak)
          '<w:r><w:br/></w:r>'
        else if (inline.quoteRef case final ref?)
          quoteBadgeRun(ref)
        else
          wrapBookmarks(
            inline.quoteAnchors,
            _withLink(
              inline.link,
              _inline(inline, bold: bold, isCodeBlock: isCodeBlock),
            ),
          ),
    ];
  }

  String _inline(
    ExportInline inline, {
    bool bold = false,
    bool isCodeBlock = false,
  }) {
    final scale = inline.sizeScale;
    final colors = _flatColors(
      inline.color,
      inline.background,
      DiaryDocxWriter._paper,
    );
    final quoteDashedUnderline =
        inline.quoted && !inline.underline && inline.link == null;
    final fill =
        colors.fill ??
        (inline.quoted && !inline.code && !isCodeBlock
            ? DiaryDocxWriter._quoteTintHex
            : null);
    return run(
      inline.text,
      bold: bold || inline.bold,
      italic: inline.italic,
      underline: inline.underline && inline.link == null,
      underlineStyle: quoteDashedUnderline ? 'dash' : null,
      underlineColor: quoteDashedUnderline
          ? DiaryDocxWriter._quoteAccentHex
          : null,
      strike: inline.strike,
      characterStyle: inline.link != null
          ? 'Hyperlink'
          : inline.code
          ? 'InlineCode'
          : null,
      color: colors.color,
      background: fill,
      halfPoints: scale == null ? null : (bodyHalfPoints * scale).round(),
      script: inline.script,
    );
  }

  /// 正文引用句尾的上标编号（如 `[1]`），点按跳到对应留言书签。
  String quoteBadgeRun(ExportQuoteRef ref) => internalLink(
    ref.commentAnchor,
    run(
      ref.label,
      bold: true,
      color: DiaryDocxWriter._quoteAccentHex,
      script: ExportScript.superscript,
    ),
  );

  /// 用一个或多个书签包住行内片段；无书签时原样返回。
  String wrapBookmarks(List<String> names, String content) {
    if (names.isEmpty) return content;
    final ids = <int>[for (var i = 0; i < names.length; i++) _bookmarkId++];
    final out = StringBuffer();
    for (var i = 0; i < names.length; i++) {
      out.write(
        '<w:bookmarkStart w:id="${ids[i]}" w:name="${_xml(names[i])}"/>',
      );
    }
    out.write(content);
    for (var i = ids.length - 1; i >= 0; i--) {
      out.write('<w:bookmarkEnd w:id="${ids[i]}"/>');
    }
    return out.toString();
  }

  /// 文档内链接：跳到名为 [bookmark] 的书签（成书目录用）。
  String internalLink(String bookmark, String run) =>
      '<w:hyperlink w:anchor="${_xml(bookmark)}" w:history="1">$run</w:hyperlink>';

  String _withLink(String? link, String run) {
    final uri = link == null ? null : Uri.tryParse(link);
    if (uri == null || !uri.hasScheme) {
      return run;
    }
    final id = _linkIds[link!] ??= () {
      final id = _nextRelationshipId();
      _relationships.add(
        '<Relationship Id="$id" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink" '
        'Target="${_xml(link)}" TargetMode="External"/>',
      );
      return id;
    }();
    return '<w:hyperlink r:id="$id">$run</w:hyperlink>';
  }

  void paragraph({
    required List<String> runs,
    String? style,
    bool pageBreakBefore = false,
    int? indentTwips,
    int? hangingTwips,
    int? firstLineTwips,
    ExportAlign align = ExportAlign.start,
    String? bookmark,
    String? border,
    String? fill,
  }) {
    // CT_PPr 顺序：pStyle → pageBreakBefore → pBdr → shd → ind → jc。
    // [border] 为 w:pBdr 的子元素，[fill] 为段落底色。
    final pPr = StringBuffer();
    if (style != null) pPr.write('<w:pStyle w:val="$style"/>');
    if (pageBreakBefore) pPr.write('<w:pageBreakBefore/>');
    if (border != null) pPr.write('<w:pBdr>$border</w:pBdr>');
    if (fill != null) {
      pPr.write('<w:shd w:val="clear" w:color="auto" w:fill="$fill"/>');
    }
    // w:hanging 与 w:firstLine 互斥：列表只用前者，正文段落只用后者。
    if (indentTwips != null || firstLineTwips != null) {
      pPr.write(
        '<w:ind'
        '${indentTwips == null ? '' : ' w:left="$indentTwips"'}'
        '${hangingTwips == null ? '' : ' w:hanging="$hangingTwips"'}'
        '${firstLineTwips == null ? '' : ' w:firstLine="$firstLineTwips"'}/>',
      );
    }
    final jc = switch (align) {
      ExportAlign.center => 'center',
      ExportAlign.end => 'right',
      ExportAlign.justify => 'both',
      ExportAlign.start => null,
    };
    if (jc != null) pPr.write('<w:jc w:val="$jc"/>');
    final props = pPr.isEmpty ? '' : '<w:pPr>$pPr</w:pPr>';
    if (bookmark == null) {
      _body.write('<w:p>$props${runs.join()}</w:p>');
      return;
    }
    // 书签包住整段文字：目录链接跳到这一段的开头。
    final id = _bookmarkId++;
    _body.write(
      '<w:p>$props<w:bookmarkStart w:id="$id" w:name="${_xml(bookmark)}"/>'
      '${runs.join()}<w:bookmarkEnd w:id="$id"/></w:p>',
    );
  }

  /// 表格：等宽列、单线边框（与分隔线、引用同一灰），格子留内边距；首行
  /// 为表头时加粗、垫浅灰底（同行内代码的底色）并标为 `w:tblHeader`（跨页
  /// 时在每页顶部重复）。没有缩进时宽度为版心的 100%（pct 5000）；缩进的
  /// 表格（折叠列表里的）按缩进让出宽度，不伸进右页边距。格子里每段一个
  /// `w:p`（Word 要求每格至少一段）。
  ///
  /// 表格后面跟一个极矮的空段落：相邻两个表格之间没有段落时 Word 会把它们
  /// 并成一张，文末也不能以表格收尾。
  void table(
    ExportBlock block, {
    int blockIndex = 0,
    DiaryExportQuotes quotes = DiaryExportQuotes.empty,
  }) {
    final rows = block.tableRows;
    final cols = rows.isEmpty ? 0 : rows.first.length;
    if (cols == 0) return;
    final indent = 420 * block.indent;
    final width = DiaryDocxWriter._textWidthTwips - indent;
    final col = width ~/ cols;
    String line(String side) =>
        '<w:$side w:val="single" w:sz="4" w:space="0" w:color="C7CCD1"/>';
    final out = StringBuffer('<w:tbl><w:tblPr>')
      // CT_TblPr 顺序：tblW → tblInd → tblBorders → tblLayout → tblCellMar。
      ..write(
        indent == 0
            ? '<w:tblW w:w="5000" w:type="pct"/>'
            : '<w:tblW w:w="$width" w:type="dxa"/>'
                  '<w:tblInd w:w="$indent" w:type="dxa"/>',
      )
      ..write(
        '<w:tblBorders>${line('top')}${line('left')}${line('bottom')}'
        '${line('right')}${line('insideH')}${line('insideV')}</w:tblBorders>',
      )
      ..write(
        '<w:tblLayout w:type="fixed"/><w:tblCellMar>'
        '<w:top w:w="60" w:type="dxa"/><w:left w:w="100" w:type="dxa"/>'
        '<w:bottom w:w="60" w:type="dxa"/><w:right w:w="100" w:type="dxa"/>'
        '</w:tblCellMar></w:tblPr><w:tblGrid>',
      );
    for (var i = 0; i < cols; i++) {
      out.write('<w:gridCol w:w="$col"/>');
    }
    out.write('</w:tblGrid>');
    for (final (index, cells) in rows.indexed) {
      final header = block.tableHeaderRow && index == 0;
      out.write(header ? '<w:tr><w:trPr><w:tblHeader/></w:trPr>' : '<w:tr>');
      for (var colIndex = 0; colIndex < cells.length; colIndex++) {
        final cell = quotes.applyToInlines(
          cells[colIndex],
          blockIndex,
          tableRow: index,
          tableCol: colIndex,
        );
        // CT_TcPr 顺序：tcW → shd。
        out.write(
          '<w:tc><w:tcPr><w:tcW w:w="$col" w:type="dxa"/>'
          '${header ? '<w:shd w:val="clear" w:color="auto" w:fill="F1F3F4"/>' : ''}'
          '</w:tcPr>',
        );
        for (final paragraph in ExportBlock.splitLines(cell)) {
          out.write(
            '<w:p><w:pPr><w:pStyle w:val="TableText"/></w:pPr>'
            '${inlines(paragraph, bold: header).join()}</w:p>',
          );
        }
        out.write('</w:tc>');
      }
      out.write('</w:tr>');
    }
    out.write('</w:tbl>');
    _body.write(out);
    paragraph(style: 'TableAfter', runs: const <String>[]);
  }

  /// 一张图片单独成段。正文图片（给了 [block]）的尺寸、小图裁切与对齐
  /// 与应用一致（[ExportImageBox]，逻辑像素按 96 DPI 换成 EMU），按所在
  /// 层级缩进；封面与留言图片按原尺寸缩进版心、居中。
  void imageParagraph(
    DiaryExportMediaFile media,
    ExportImageInfo info, {
    int maxHeightEmu = DiaryDocxWriter._maxImageHeightEmu,
    ExportBlock? block,
  }) {
    _body.write(
      '<w:p>${_imageParagraphProperties(block)}'
      '${_drawing(media, info, maxHeightEmu: maxHeightEmu, block: block)}'
      '</w:p>',
    );
  }

  /// 并排的一排小图（[exportThumbnailRowEnd] 取出、已经载入的几张）写成一
  /// 段：几张行内图片依次排在同一行，中间隔一段 [_thumbnailGap]，段落的
  /// 对齐取这一排第一张（与应用的 `DiaryThumbnailRowView` 一致）。每张的
  /// 方框与裁切同 [imageParagraph]；只有一张时与它写出的完全相同。
  ///
  /// 为什么不用表格：行内图片在 Word、WPS 与 LibreOffice 里都是同一行里的
  /// 字符，三张 90pt 的小图加两道间距远小于版心宽度，不会折行；表格还要
  /// 处理边框、格边距与跨页，打开后也不像应用里的一排图片。
  void thumbnailRowParagraph(
    List<(DiaryExportMediaFile, ExportImageInfo, ExportBlock)> images,
  ) {
    final drawings = <String>[
      for (final (media, info, block) in images)
        _drawing(media, info, block: block),
    ];
    _body.write(
      '<w:p>${_imageParagraphProperties(images.first.$3)}'
      '${drawings.join(_thumbnailGap)}</w:p>',
    );
  }

  /// 一排小图之间的间距（应用的 `kDiaryThumbnailRowGap`，8px = 6pt）：一个
  /// 1pt 字号的空格（宽约 0.3pt）再加 114 缇（5.7pt）的字符间距。相邻的
  /// 行内图片之间没有可设的空隙，写成文字间距各家阅读器都认；字号压到
  /// 1pt，这一行的高度只由图片决定。
  static const String _thumbnailGap =
      '<w:r><w:rPr><w:sz w:val="2"/><w:szCs w:val="2"/>'
      '<w:spacing w:val="114"/></w:rPr><w:t xml:space="preserve"> </w:t></w:r>';

  /// 图片段落的缩进与对齐：正文图片按所在层级缩进、取块的对齐（靠起始侧
  /// 不写）；封面与留言图片（没有 [block]）居中。
  String _imageParagraphProperties(ExportBlock? block) {
    final jc = block == null
        ? 'center'
        : switch (block.align) {
            ExportAlign.center => 'center',
            ExportAlign.end => 'right',
            _ => null,
          };
    final pPr = <String>[
      if (block != null && block.indent > 0)
        '<w:ind w:left="${420 * block.indent}"/>',
      if (jc != null) '<w:jc w:val="$jc"/>',
    ].join();
    return pPr.isEmpty ? '' : '<w:pPr>$pPr</w:pPr>';
  }

  /// 登记一张图片并返回画它的行内图片 run（尺寸与裁切见 [imageParagraph]）。
  String _drawing(
    DiaryExportMediaFile media,
    ExportImageInfo info, {
    int maxHeightEmu = DiaryDocxWriter._maxImageHeightEmu,
    ExportBlock? block,
  }) {
    final id = _nextRelationshipId();
    final name =
        'image${images.length + 1}${info.extension == '.jpg' ? '.jpeg' : info.extension}';
    images.add((name: name, media: media));
    _relationships.add(
      '<Relationship Id="$id" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" '
      'Target="media/$name"/>',
    );
    const perPixel = DiaryDocxWriter._emuPerPixel;
    final maxWidth = DiaryDocxWriter._maxImageWidthEmu / perPixel;
    final maxHeight = maxHeightEmu / perPixel;
    final box = block == null
        ? null
        : ExportImageBox.of(
            block,
            info.width,
            info.height,
            maxWidth: maxWidth,
            maxHeight: maxHeight,
          );
    final scale = <double>[
      1,
      maxWidth / info.width,
      maxHeight / info.height,
    ].reduce((a, b) => a < b ? a : b);
    final cx = ((box?.width ?? info.width * scale) * perPixel).round();
    final cy = ((box?.height ?? info.height * scale) * perPixel).round();
    // 小图的 cover 裁切：srcRect 以千分之一个百分点计。
    int crop(double fraction) => (fraction * 100000).round();
    final thumbnail = box != null && box.thumbnail;
    final srcRect = !thumbnail
        ? ''
        : '<a:srcRect l="${crop(box.cropLeft)}" t="${crop(box.cropTop)}" '
              'r="${crop(box.cropRight)}" b="${crop(box.cropBottom)}"/>';
    final drawing = ++_drawingId;
    return '<w:r><w:drawing>'
        '<wp:inline distT="0" distB="0" distL="0" distR="0">'
        '<wp:extent cx="$cx" cy="$cy"/>'
        '<wp:docPr id="$drawing" name="Picture $drawing"/>'
        '<wp:cNvGraphicFramePr><a:graphicFrameLocks noChangeAspect="1"/></wp:cNvGraphicFramePr>'
        '<a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
        '<pic:pic><pic:nvPicPr><pic:cNvPr id="$drawing" name="$name"/><pic:cNvPicPr/></pic:nvPicPr>'
        '<pic:blipFill><a:blip r:embed="$id"/>$srcRect<a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
        '<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm>'
        '<a:prstGeom prst="${thumbnail ? 'roundRect' : 'rect'}"><a:avLst/></a:prstGeom></pic:spPr></pic:pic>'
        '</a:graphicData></a:graphic></wp:inline></w:drawing></w:r>';
  }

  String document() =>
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
      '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
      'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" '
      'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
      'xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">'
      '<w:body>$_body'
      '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>'
      '<w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" '
      'w:header="720" w:footer="720" w:gutter="0"/></w:sectPr>'
      '</w:body></w:document>';

  String relationships() =>
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
      '${_relationships.join()}</Relationships>';
}

/// Word 的颜色值：不带 `#` 的 `RRGGBB`。
String _hex(Color color) => diaryColorRgbHex(color).substring(1);

/// 文字色与背景色叠到纸面 [paper] 上后的 Word 颜色值；没设的为 null。
({String? color, String? fill}) _flatColors(
  Color? text,
  Color? background,
  Color paper,
) {
  final flat = flattenDiaryColors(
    text: text,
    background: background,
    paper: paper,
  );
  return (
    color: flat.text == null ? null : _hex(flat.text!),
    fill: flat.background == null ? null : _hex(flat.background!),
  );
}

/// XML 文本转义，并去掉 XML 1.0 不允许的控制字符（正文里偶见的 \u0000
/// 之类会让 Word 拒绝打开整个文件）。
String _xml(String value) => value
    .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\uFFFE\uFFFF]'), '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');
