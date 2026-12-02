import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:markdown/markdown.dart' as md;
import 'package:path/path.dart' as p;

import '../database/diary_blocks/diary_blocks_codec.dart';
import '../database/diary_blocks/diary_blocks_schema.dart';
import '../database/diary_blocks/diary_blocks_walk.dart';
import 'backup_import_models.dart';
import 'journal_import_block_writer.dart';
import 'journal_import_html.dart';
import 'journal_import_markdown.dart';
import 'journal_import_markdown_references.dart';
import 'journal_import_media.dart';
import 'journal_import_models.dart';
import 'journal_import_quill.dart';
import 'journal_import_support.dart';
import 'journal_import_tianyue_body.dart';
import 'journal_import_tianyue_meta.dart';

part 'journal_import_tianyue_file_assets.dart';

/// 解析天悦日记的非数据库导出（`ExportCubit.s` 产出的 JSON / TextBundle /
/// Markdown / HTML / TXT 压缩包，以及单个 Quill Delta JSON 文件）。
///
/// 目录结构（依据应用 1.9.0 反编译）：
/// - 顶层通常包着 `TYDiaryExport-<type>-<device>-v<ver>-<ts>/` 目录；
/// - 按分类层级建立子目录（未分类日记直接放在导出根目录）；
/// - 每篇日记以 `yyyyMMddHHmmss.<ext>` 命名（TextBundle 为
///   `yyyyMMddHHmmss.textbundle/{info.json, text.md, assets/}`）；
/// - JSON / Markdown / HTML 同级目录下有 `assets/` 存放该分类下引用的媒体；
///   Markdown 与 TextBundle 中的视频、音频和其他文件写作
///   `[文件名](assets/文件名)`，图片写作 `![](assets/文件名)`；HTML 中写作
///   `<img src="./assets/文件名">` 并带 `ql-align-*` / `ql-size-*` 样式类。
JournalImportParseResult parseTianyueFileExport(
  JournalImportInput input,
  JournalMediaStager media, {
  List<File>? prelistedFiles,
  BackupImportProgressCallback? onProgress,
}) {
  final root = input.extractedPath;
  if (root == null) {
    return _parseSingleJsonFile(input.filePath, media);
  }
  final files = prelistedFiles ?? listJournalExportFiles(root);
  if (files.isEmpty) {
    throw const JournalImportFormatException(JournalImportSource.tianyueDiary);
  }

  final layout = _unwrapExportRoot(root, files);
  final entries = <JournalImportEntry>[];
  final issues = JournalImportIssues();
  final keys = JournalKeyRegistry();
  final pendingAudioPaths = <String>{};
  var recognizedAny = layout.hasTianyueWrapper;

  // 1. 先一次遍历登记每个 TextBundle 及其成员路径，避免每识别一个 bundle
  // 就重新扫描整个导出文件列表（防大导出包下的平方级开销），并防止其中的
  // `text.md` 与 `info.json` 再被当作普通 Markdown / JSON 重复扫描。
  final consumedPaths = <String>{};
  final bundleMembers = <String, List<String>>{};
  for (final file in files) {
    final segments = _relativeSegments(file.path, layout.root);
    final bundleIndex = segments.indexWhere(
      (segment) => segment.toLowerCase().endsWith('.textbundle'),
    );
    if (bundleIndex >= 0) {
      final bundleDir = p.joinAll([
        layout.root,
        ...segments.sublist(0, bundleIndex + 1),
      ]);
      (bundleMembers[bundleDir] ??= <String>[]).add(file.path);
    }
  }
  final assetIndex = _indexExportAssets(layout.root, files, bundleMembers);
  final sortedBundles = bundleMembers.keys.toList()..sort();
  final bundleConsumed = <String>{
    for (final members in bundleMembers.values) ...members,
  };
  final candidateFiles =
      <({File file, List<String> segments, String ext, DateTime createdAt})>[];
  for (final file in files) {
    if (bundleConsumed.contains(file.path)) continue;
    final segments = _relativeSegments(file.path, layout.root);
    if (segments.isEmpty ||
        assetIndex.assetPaths.contains(p.normalize(file.path))) {
      continue;
    }
    final ext = p.extension(segments.last).toLowerCase();
    if (!_supportedExtensions.contains(ext)) continue;
    final createdAt = parseTianyueFileNameDate(
      p.basenameWithoutExtension(segments.last),
    );
    if (createdAt == null) continue;
    candidateFiles.add((
      file: file,
      segments: segments,
      ext: ext,
      createdAt: createdAt,
    ));
  }
  final progress = ImportProgressThrottler(
    stage: BackupImportStage.parsing,
    total: sortedBundles.length + candidateFiles.length,
    onProgress: onProgress,
  );
  var processed = 0;
  for (final bundleDir in sortedBundles) {
    processed++;
    final parsed = _parseTextBundle(
      bundleDir,
      layout.root,
      assetIndex,
      media,
      keys,
      issues,
      pendingAudioPaths,
    );
    if (parsed == null) {
      progress.update(processed);
      continue;
    }
    recognizedAny = true;
    consumedPaths.addAll(bundleMembers[bundleDir]!);
    if (parsed.entry != null) entries.add(parsed.entry!);
    progress.update(processed);
  }

  // 2. 扫描其余 `.json` / `.md` / `.html` / `.htm` / `.txt` 日记文件。
  for (final candidate in candidateFiles) {
    processed++;
    final file = candidate.file;
    if (consumedPaths.contains(file.path)) {
      progress.update(processed);
      continue;
    }
    final segments = candidate.segments;
    final ext = candidate.ext;
    final createdAt = candidate.createdAt;

    final dirPath = p.dirname(file.path);
    final categorySegments = segments.sublist(0, segments.length - 1);
    final notebooks = categorySegments.isEmpty
        ? const <String>[]
        : <String>[categorySegments.join(' / ')];

    final String text;
    try {
      text = readJournalText(file);
    } on FormatException {
      // 先累计候选日记失败数：若整包最终未识别为天悦导出会直接报错拒绝；
      // 一旦后续文件确认了来源，先前排在前面的损坏日记也会如实进入预检统计。
      issues.skip(JournalSkipReason.unreadable);
      progress.update(processed);
      continue;
    }
    final sourceKey = keys.unique(
      _fileEntrySourceKey(segments.join('/'), text),
    );

    switch (ext) {
      case '.json':
        final ops = decodeTianyueQuillOps(text);
        if (ops == null) {
          issues.skip(JournalSkipReason.unreadable);
          progress.update(processed);
          continue;
        }
        recognizedAny = true;
        final extracted = extractTianyueLeadingQuillH1(ops);
        final body = TianyueDiaryBody(
          media: media,
          index: _mediaIndexFor(dirPath, assetIndex),
          pendingAudioPaths: pendingAudioPaths,
        );
        final writer = JournalBlockWriter();
        final used = <String>{};
        appendJournalQuillOps(
          writer,
          extracted.ops,
          resolveEmbed: (embed) => body.resolveQuillEmbed(embed, used),
        );
        final built = writer.build();
        entries.add(
          JournalImportEntry(
            sourceKey: sourceKey,
            title: extracted.title,
            contentJson: built.contentJson,
            contentText: built.contentText,
            createdAt: createdAt,
            notebooks: notebooks,
          ),
        );
      case '.md':
        recognizedAny = true;
        final extracted = _extractMarkdownLeadingH1(text);
        final resolver = _FileAssetResolver(
          exportRoot: layout.root,
          baseDir: dirPath,
          media: media,
          assetIndex: assetIndex,
          pendingAudioPaths: pendingAudioPaths,
        );
        final writer = JournalBlockWriter();
        JournalMarkdownConverter(
          writer,
          inlineHtml: true,
          resolveEmbed: resolver.resolveEmbed,
          resolveLink: resolver.resolveLink,
        ).append(extracted.body);
        final built = writer.build();
        entries.add(
          JournalImportEntry(
            sourceKey: sourceKey,
            title: extracted.title,
            contentJson: built.contentJson,
            contentText: built.contentText,
            createdAt: createdAt,
            notebooks: notebooks,
          ),
        );
      case '.html' || '.htm':
        recognizedAny = true;
        final resolver = _FileAssetResolver(
          exportRoot: layout.root,
          baseDir: dirPath,
          media: media,
          assetIndex: assetIndex,
          pendingAudioPaths: pendingAudioPaths,
        );
        final writer = JournalBlockWriter();
        final fragment = html_parser.parseFragment(text);
        _applyQuillHtmlClasses(fragment.nodes);
        final title = _extractHtmlLeadingH1(fragment.nodes);
        JournalHtmlConverter(
          writer,
          resolveEmbed: resolver.resolveEmbed,
          resolveLink: resolver.resolveLink,
        ).appendNodes(fragment.nodes);
        final built = writer.build();
        entries.add(
          JournalImportEntry(
            sourceKey: sourceKey,
            title: title,
            contentJson: built.contentJson,
            contentText: built.contentText,
            createdAt: createdAt,
            notebooks: notebooks,
          ),
        );
      case '.txt':
        recognizedAny = true;
        final writer = JournalBlockWriter(preserveWhitespace: true);
        appendJournalPlainText(writer, text);
        final built = writer.build();
        entries.add(
          JournalImportEntry(
            sourceKey: sourceKey,
            contentJson: built.contentJson,
            contentText: built.contentText,
            createdAt: createdAt,
            notebooks: notebooks,
          ),
        );
    }
    progress.update(processed);
  }
  progress.complete();

  if (!recognizedAny) {
    throw const JournalImportFormatException(JournalImportSource.tianyueDiary);
  }
  return JournalImportParseResult(
    entries: entries,
    missingMediaCount: media.missingCount,
    skippedNotes: issues.skipped,
    pendingAudioAttachmentPaths: pendingAudioPaths,
  );
}

const Set<String> _supportedExtensions = <String>{
  '.json',
  '.md',
  '.html',
  '.htm',
  '.txt',
};

/// 把天悦 HTML 导出中 `vsc_quill_delta_to_html` 写出的 `ql-align-*` 与
/// `ql-size-*` 类名补写成内联 `style`，交由 `JournalHtmlConverter` 统一换算。
void _applyQuillHtmlClasses(Iterable<dom.Node> nodes) {
  for (final node in nodes) {
    if (node is! dom.Element) continue;
    final classes = node.classes;
    final additions = <String>[];
    if (classes.contains('ql-align-center')) {
      additions.add('text-align: center');
    } else if (classes.contains('ql-align-right')) {
      additions.add('text-align: right');
    } else if (classes.contains('ql-align-justify')) {
      additions.add('text-align: justify');
    }
    if (classes.contains('ql-size-small')) {
      additions.add('font-size: small');
    } else if (classes.contains('ql-size-large')) {
      additions.add('font-size: large');
    } else if (classes.contains('ql-size-huge')) {
      additions.add('font-size: x-large');
    }
    if (additions.isNotEmpty) {
      final existing = node.attributes['style']?.trim() ?? '';
      node.attributes['style'] = existing.isEmpty
          ? additions.join('; ')
          : '${additions.join('; ')}; $existing';
    }
    _applyQuillHtmlClasses(node.nodes);
  }
}

JournalImportParseResult _parseSingleJsonFile(
  String filePath,
  JournalMediaStager media,
) {
  if (p.extension(filePath).toLowerCase() != '.json') {
    throw const JournalImportFormatException(JournalImportSource.tianyueDiary);
  }
  final stem = p.basenameWithoutExtension(filePath);
  final createdAt = parseTianyueFileNameDate(stem);
  if (createdAt == null) {
    throw const JournalImportFormatException(JournalImportSource.tianyueDiary);
  }
  final String text;
  try {
    text = readJournalText(File(filePath));
  } on FormatException {
    throw const JournalImportFormatException(JournalImportSource.tianyueDiary);
  }
  final ops = decodeTianyueQuillOps(text);
  if (ops == null) {
    throw const JournalImportFormatException(JournalImportSource.tianyueDiary);
  }
  final extracted = extractTianyueLeadingQuillH1(ops);
  final pendingAudioPaths = <String>{};
  final body = TianyueDiaryBody(
    media: media,
    index: TianyueMediaIndex(),
    pendingAudioPaths: pendingAudioPaths,
  );
  final writer = JournalBlockWriter();
  final used = <String>{};
  appendJournalQuillOps(
    writer,
    extracted.ops,
    resolveEmbed: (embed) => body.resolveQuillEmbed(embed, used),
  );
  final built = writer.build();
  return JournalImportParseResult(
    entries: <JournalImportEntry>[
      JournalImportEntry(
        sourceKey: _fileEntrySourceKey(p.basename(filePath), text),
        title: extracted.title,
        contentJson: built.contentJson,
        contentText: built.contentText,
        createdAt: createdAt,
      ),
    ],
    missingMediaCount: media.missingCount,
    pendingAudioAttachmentPaths: pendingAudioPaths,
  );
}

({JournalImportEntry? entry})? _parseTextBundle(
  String bundleDir,
  String exportRoot,
  _ExportAssetIndex assetIndex,
  JournalMediaStager media,
  JournalKeyRegistry keys,
  JournalImportIssues issues,
  Set<String> pendingAudioPaths,
) {
  final infoFile = File(p.join(bundleDir, 'info.json'));
  var isTianyueBundle = false;
  if (infoFile.existsSync()) {
    try {
      final decoded = jsonDecode(readJournalText(infoFile));
      if (decoded is Map &&
          decoded['creatorIdentifier'] == 'com.tianyueapp.diary') {
        isTianyueBundle = true;
      }
    } on FormatException {
      // info.json 损坏时继续按目录名判断是否天悦 TextBundle。
    }
  }
  final segments = _relativeSegments(bundleDir, exportRoot);
  if (segments.isEmpty) return null;
  final bundleName = segments.last;
  final stem = bundleName.substring(
    0,
    bundleName.length - '.textbundle'.length,
  );
  final parsedDate = parseTianyueFileNameDate(stem);
  if (!isTianyueBundle && parsedDate == null) return null;

  final textFile = File(p.join(bundleDir, 'text.md'));
  if (!textFile.existsSync()) {
    issues.skip(JournalSkipReason.unreadable);
    return (entry: null);
  }
  final createdAt = parsedDate ?? textFile.lastModifiedSync();
  final String text;
  try {
    text = readJournalText(textFile);
  } on FormatException {
    issues.skip(JournalSkipReason.unreadable);
    return (entry: null);
  }

  final categorySegments = segments.sublist(0, segments.length - 1);
  final notebooks = categorySegments.isEmpty
      ? const <String>[]
      : <String>[categorySegments.join(' / ')];
  final resolver = _FileAssetResolver(
    exportRoot: exportRoot,
    baseDir: bundleDir,
    fallbackDir: p.dirname(bundleDir),
    media: media,
    assetIndex: assetIndex,
    pendingAudioPaths: pendingAudioPaths,
  );
  final extracted = _extractMarkdownLeadingH1(text);
  final writer = JournalBlockWriter();
  JournalMarkdownConverter(
    writer,
    inlineHtml: true,
    resolveEmbed: resolver.resolveEmbed,
    resolveLink: resolver.resolveLink,
  ).append(extracted.body);
  final built = writer.build();
  return (
    entry: JournalImportEntry(
      sourceKey: keys.unique(_fileEntrySourceKey(segments.join('/'), text)),
      title: extracted.title,
      contentJson: built.contentJson,
      contentText: built.contentText,
      createdAt: createdAt,
      notebooks: notebooks,
    ),
  );
}

/// 当天悦 Markdown / TextBundle 导出的首个非空行为纯文本一级标题（`# ...`，
/// 不含图片、音视频、本地附件链接、网页/内部链接、分隔线或换行标签）时，提取
/// 为日记标题并从正文移除，其余情形原样保留。试解析前先收集全文引用式链接定义
/// （如 `[pdf]: assets/guide.pdf`），确保 `# [说明书][pdf]` 不会静默丢弃附件
/// 或链接。
({String title, String body}) _extractMarkdownLeadingH1(String text) {
  final normalized = text
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll('\u200b', '');
  final lines = normalized.split('\n');
  final first = lines.indexWhere((line) => line.trim().isNotEmpty);
  if (first < 0) return (title: '', body: text);
  final match = RegExp(r'^ {0,3}#\s+(.*)$').firstMatch(lines[first]);
  if (match == null) return (title: '', body: text);
  final raw = match
      .group(1)!
      .trim()
      .replaceFirst(RegExp(r'(?:^|\s+)#+$'), '')
      .trim();
  if (raw.isEmpty) return (title: '', body: text);

  // 先用全文收集真正的引用式链接定义（自动忽略代码围栏里的字面定义），连同
  // 候选标题行一起交给试解析器，让引用式图片、附件链接与网页链接都能准确触发。
  final definitions = collectJournalMarkdownReferences(
    lines,
    md.Document(encodeHtml: false, extensionSet: md.ExtensionSet.none),
  );
  final probeLines = <String>['# $raw'];
  var prevIndex = -2;
  for (final index in definitions.toList()..sort()) {
    if (index != prevIndex + 1) probeLines.add('');
    probeLines.add(lines[index]);
    prevIndex = index;
  }

  var trapped = false;
  Map<String, Object?>? trap(String _) {
    trapped = true;
    return null;
  }

  final probe = JournalBlockWriter();
  JournalMarkdownConverter(
    probe,
    inlineHtml: true,
    resolveEmbed: trap,
    resolveLink: trap,
  ).append(probeLines.join('\n'));
  final doc = probe.buildDocument();
  final children = diaryBlockChildren(diaryBlocksRoot(doc)!);
  if (trapped ||
      children.length != 1 ||
      children.single[kDiaryBlockTypeKey] != kDiaryBlockHeading ||
      _blockHasLink(children.single)) {
    return (title: '', body: text);
  }
  final title = diaryBlocksPlainText(doc).trim();
  if (title.isEmpty || title.contains('\n')) {
    return (title: '', body: text);
  }
  return (title: title, body: lines.sublist(first + 1).join('\n'));
}

bool _blockHasLink(Map<String, Object?> node) {
  final data = node[kDiaryBlockDataKey];
  if (data is! Map) return false;
  final delta = data[kDiaryBlockDeltaKey];
  if (delta is! List) return false;
  for (final op in delta) {
    if (op is! Map) continue;
    final attrs = op['attributes'];
    if (attrs is Map && attrs[kDiaryInlineHref] is String) return true;
  }
  return false;
}

/// 当天悦 HTML 导出的首个可见块为纯文本 `<h1>`（不含媒体、分隔线、强制换行
/// 或带 `href` 的链接）时，提取为日记标题并从 DOM 中移除该节点。
String _extractHtmlLeadingH1(dom.NodeList nodes) {
  final first = _firstVisibleHtmlNode(nodes);
  if (first is! dom.Element || first.localName != 'h1') return '';
  for (final tag in const <String>[
    'img',
    'video',
    'audio',
    'source',
    'hr',
    'iframe',
    'object',
    'embed',
    'svg',
    'br',
  ]) {
    if (first.getElementsByTagName(tag).isNotEmpty) return '';
  }
  for (final anchor in first.getElementsByTagName('a')) {
    final href = anchor.attributes['href']?.trim() ?? '';
    if (href.isNotEmpty) return '';
  }
  final title = first.text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (title.isEmpty) return '';
  first.remove();
  return title;
}

const Set<String> _ignoredHtmlTags = <String>{
  'script',
  'style',
  'head',
  'title',
  'meta',
  'link',
  'noscript',
  'template',
};

const Set<String> _wrapperHtmlTags = <String>{
  'div',
  'article',
  'main',
  'section',
  'body',
  'html',
};

dom.Node? _firstVisibleHtmlNode(dom.NodeList nodes) {
  for (final node in nodes) {
    if (node is dom.Comment) continue;
    if (node is dom.Text) {
      if (node.text.trim().isEmpty) continue;
      return node;
    }
    if (node is! dom.Element) continue;
    final tag = node.localName ?? '';
    if (_ignoredHtmlTags.contains(tag)) continue;
    if ((tag == 'p' || tag == 'div') && _isBlankHtmlContainer(node)) continue;
    if (_wrapperHtmlTags.contains(tag)) {
      final inner = _firstVisibleHtmlNode(node.nodes);
      if (inner != null) return inner;
      continue;
    }
    return node;
  }
  return null;
}

bool _isBlankHtmlContainer(dom.Element element) {
  for (final child in element.nodes) {
    if (child is dom.Comment) continue;
    if (child is dom.Text) {
      if (child.text.trim().isNotEmpty) return false;
      continue;
    }
    if (child is dom.Element && child.localName == 'br') continue;
    return false;
  }
  return true;
}

/// 为非数据库导出的日记文件生成稳定去重键：结合包内相对路径与原文摘要，
/// 既保证同一文件重复导入可准确去重，又避免两个独立导出包里同分类同秒的
/// 不同日记因同名文件撞键而被跳过或互相覆盖。
String _fileEntrySourceKey(String relativePath, String rawText) {
  final normalized = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final digest = crypto.sha256
      .convert(utf8.encode(normalized))
      .toString()
      .substring(0, 16);
  return '$relativePath#$digest';
}

({String root, bool hasTianyueWrapper}) _unwrapExportRoot(
  String root,
  List<File> files,
) {
  final topLevels = <String>{
    for (final file in files)
      if (_relativeSegments(file.path, root) case final segments
          when segments.length > 1)
        segments.first,
  };
  if (topLevels.length == 1) {
    final name = topLevels.single;
    final lower = name.toLowerCase();
    final hasFileAtRoot = files.any(
      (file) => _relativeSegments(file.path, root).length == 1,
    );
    if (!hasFileAtRoot &&
        (lower.startsWith('tydiaryexport-') ||
            lower.startsWith('tianyuediary'))) {
      return (root: p.join(root, name), hasTianyueWrapper: true);
    }
  }
  return (root: root, hasTianyueWrapper: false);
}

List<String> _relativeSegments(String path, String root) {
  final rel = p.relative(path, from: root);
  if (rel == '.') return const <String>[];
  final segments = p.split(rel);
  // 只拒绝首段恰好为 `..` 的越界路径，保留以 `..` 开头的合法分类名（如 `..旅行`）。
  if (segments.isEmpty || segments.first == '..') return const <String>[];
  return segments;
}
