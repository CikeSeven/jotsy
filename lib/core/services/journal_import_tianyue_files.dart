import 'dart:convert';
import 'dart:io';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:path/path.dart' as p;

import 'journal_import_block_writer.dart';
import 'journal_import_html.dart';
import 'journal_import_markdown.dart';
import 'journal_import_media.dart';
import 'journal_import_models.dart';
import 'journal_import_quill.dart';
import 'journal_import_support.dart';
import 'journal_import_tianyue_body.dart';
import 'journal_import_tianyue_meta.dart';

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
  final assetIndex = _indexExportAssets(layout.root, files);
  final entries = <JournalImportEntry>[];
  final issues = JournalImportIssues();
  final keys = JournalKeyRegistry();
  var recognizedAny = layout.hasTianyueWrapper;

  // 1. 先识别 TextBundle（`*.textbundle/text.md`），避免它的 `text.md` 与
  // `info.json` 再被当作普通 Markdown / JSON 重复扫描。
  final consumedPaths = <String>{};
  final bundleDirs = <String>{};
  for (final file in files) {
    final segments = _relativeSegments(file.path, layout.root);
    final bundleIndex = segments.indexWhere(
      (segment) => segment.toLowerCase().endsWith('.textbundle'),
    );
    if (bundleIndex >= 0) {
      bundleDirs.add(
        p.joinAll([layout.root, ...segments.sublist(0, bundleIndex + 1)]),
      );
    }
  }
  final sortedBundles = bundleDirs.toList()..sort();
  for (final bundleDir in sortedBundles) {
    final parsed = _parseTextBundle(
      bundleDir,
      layout.root,
      assetIndex,
      media,
      keys,
      issues,
    );
    if (parsed == null) continue;
    recognizedAny = true;
    for (final file in files) {
      if (p.isWithin(bundleDir, file.path)) consumedPaths.add(file.path);
    }
    if (parsed.entry != null) entries.add(parsed.entry!);
  }

  // 2. 扫描其余 `.json` / `.md` / `.html` / `.htm` / `.txt` 日记文件。
  for (final file in files) {
    if (consumedPaths.contains(file.path)) continue;
    final segments = _relativeSegments(file.path, layout.root);
    if (segments.isEmpty || _isInsideAssets(segments)) continue;
    final ext = p.extension(segments.last).toLowerCase();
    if (!_supportedExtensions.contains(ext)) continue;

    final stem = p.basenameWithoutExtension(segments.last);
    final createdAt = parseTianyueFileNameDate(stem);
    if (createdAt == null) continue;

    final dirPath = p.dirname(file.path);
    final categorySegments = segments.sublist(0, segments.length - 1);
    final notebooks = categorySegments.isEmpty
        ? const <String>[]
        : <String>[categorySegments.join(' / ')];
    final sourceKey = keys.unique(segments.join('/'));

    final String text;
    try {
      text = readJournalText(file);
    } on FormatException {
      if (recognizedAny) issues.skip(JournalSkipReason.unreadable);
      continue;
    }

    switch (ext) {
      case '.json':
        final ops = decodeTianyueQuillOps(text);
        if (ops == null) {
          if (recognizedAny) issues.skip(JournalSkipReason.unreadable);
          continue;
        }
        recognizedAny = true;
        final body = TianyueDiaryBody(
          media: media,
          index: _mediaIndexFor(dirPath, assetIndex),
        );
        final writer = JournalBlockWriter();
        final used = <String>{};
        appendJournalQuillOps(
          writer,
          ops,
          resolveEmbed: (embed) => body.resolveQuillEmbed(embed, used),
        );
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
      case '.md':
        recognizedAny = true;
        final resolver = _FileAssetResolver(
          baseDir: dirPath,
          media: media,
          assetIndex: assetIndex,
        );
        final writer = JournalBlockWriter();
        JournalMarkdownConverter(
          writer,
          inlineHtml: true,
          resolveEmbed: resolver.resolveEmbed,
          resolveLink: resolver.resolveLink,
        ).append(text);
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
      case '.html' || '.htm':
        recognizedAny = true;
        final resolver = _FileAssetResolver(
          baseDir: dirPath,
          media: media,
          assetIndex: assetIndex,
        );
        final writer = JournalBlockWriter();
        final fragment = html_parser.parseFragment(text);
        _applyQuillHtmlClasses(fragment.nodes);
        JournalHtmlConverter(
          writer,
          resolveEmbed: resolver.resolveEmbed,
          resolveLink: resolver.resolveLink,
        ).appendNodes(fragment.nodes);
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
  }

  if (!recognizedAny) {
    throw const JournalImportFormatException(JournalImportSource.tianyueDiary);
  }
  return JournalImportParseResult(
    entries: entries,
    missingMediaCount: media.missingCount,
    skippedNotes: issues.skipped,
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
  final body = TianyueDiaryBody(media: media, index: TianyueMediaIndex());
  final writer = JournalBlockWriter();
  final used = <String>{};
  appendJournalQuillOps(
    writer,
    ops,
    resolveEmbed: (embed) => body.resolveQuillEmbed(embed, used),
  );
  final built = writer.build();
  return JournalImportParseResult(
    entries: <JournalImportEntry>[
      JournalImportEntry(
        sourceKey: p.basename(filePath),
        contentJson: built.contentJson,
        contentText: built.contentText,
        createdAt: createdAt,
      ),
    ],
    missingMediaCount: media.missingCount,
  );
}

({JournalImportEntry? entry})? _parseTextBundle(
  String bundleDir,
  String exportRoot,
  _ExportAssetIndex assetIndex,
  JournalMediaStager media,
  JournalKeyRegistry keys,
  JournalImportIssues issues,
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
    baseDir: bundleDir,
    fallbackDir: p.dirname(bundleDir),
    media: media,
    assetIndex: assetIndex,
  );
  final writer = JournalBlockWriter();
  JournalMarkdownConverter(
    writer,
    inlineHtml: true,
    resolveEmbed: resolver.resolveEmbed,
    resolveLink: resolver.resolveLink,
  ).append(text);
  final built = writer.build();
  return (
    entry: JournalImportEntry(
      sourceKey: keys.unique(segments.join('/')),
      contentJson: built.contentJson,
      contentText: built.contentText,
      createdAt: createdAt,
      notebooks: notebooks,
    ),
  );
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
  if (rel == '.' || rel.startsWith('..')) return const <String>[];
  return p.split(rel);
}

bool _isInsideAssets(List<String> segments) {
  for (var i = 0; i < segments.length - 1; i++) {
    if (segments[i].toLowerCase() == 'assets') return true;
  }
  return false;
}

/// 在移动任何解压文件前先建立索引，保证多篇日记共享同一附件时仍能命中缓存。
class _ExportAssetIndex {
  _ExportAssetIndex({
    required this.allPaths,
    required this.byParentDir,
    required this.uniqueGlobal,
  });

  final Set<String> allPaths;
  final Map<String, Map<String, String>> byParentDir;
  final Map<String, String?> uniqueGlobal;
}

_ExportAssetIndex _indexExportAssets(String root, List<File> files) {
  final allPaths = <String>{};
  final byParentDir = <String, Map<String, String>>{};
  final uniqueGlobal = <String, String?>{};
  for (final file in files) {
    allPaths.add(p.normalize(file.path));
    final segments = _relativeSegments(file.path, root);
    if (!_isInsideAssets(segments)) continue;
    final assetsIdx = segments.lastIndexWhere(
      (segment) => segment.toLowerCase() == 'assets',
    );
    final ownerDir = p.normalize(
      assetsIdx == 0
          ? root
          : p.joinAll([root, ...segments.sublist(0, assetsIdx)]),
    );
    final key = segments.last.toLowerCase();
    (byParentDir[ownerDir] ??= <String, String>{}).putIfAbsent(
      key,
      () => file.path,
    );
    if (!uniqueGlobal.containsKey(key)) {
      uniqueGlobal[key] = file.path;
    } else if (uniqueGlobal[key] != file.path) {
      uniqueGlobal[key] = null;
    }
  }
  return _ExportAssetIndex(
    allPaths: allPaths,
    byParentDir: byParentDir,
    uniqueGlobal: uniqueGlobal,
  );
}

TianyueMediaIndex _mediaIndexFor(String dirPath, _ExportAssetIndex assetIndex) {
  final normalized = p.normalize(dirPath);
  final combined = <String, String>{};
  for (final entry in assetIndex.uniqueGlobal.entries) {
    if (entry.value case final path?) combined[entry.key] = path;
  }
  if (assetIndex.byParentDir[normalized] case final local?) {
    combined.addAll(local);
  }
  return TianyueMediaIndex(all: combined);
}

class _FileAssetResolver {
  _FileAssetResolver({
    required this.baseDir,
    required this.media,
    required this.assetIndex,
    this.fallbackDir,
  });

  final String baseDir;
  final String? fallbackDir;
  final JournalMediaStager media;
  final _ExportAssetIndex assetIndex;

  Map<String, Object?>? resolveEmbed(String source) {
    final trimmed = source.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.toLowerCase().startsWith('data:')) {
      return media.embedDataUri(trimmed);
    }
    if (RegExp(r'^https?://', caseSensitive: false).hasMatch(trimmed)) {
      return <String, Object?>{'image': trimmed};
    }
    final file = _findLocal(trimmed);
    if (file == null) {
      media.missingCount++;
      return null;
    }
    return media.embedFile(file);
  }

  /// Markdown 与 HTML 中指向本地 `assets/` 的链接（如视频、音频、附件）转为
  /// 对应媒体嵌入；外链与非媒体链接返回 null，保持普通链接或文字。
  Map<String, Object?>? resolveLink(String href) {
    final trimmed = href.trim();
    if (trimmed.isEmpty ||
        RegExp(
          r'^(https?|mailto|tel):',
          caseSensitive: false,
        ).hasMatch(trimmed) ||
        trimmed.startsWith('#')) {
      return null;
    }
    final file = _findLocal(trimmed);
    if (file != null) return media.embedFile(file);
    final normalized = trimmed.replaceAll('\\', '/').toLowerCase();
    if (normalized.startsWith('assets/') ||
        normalized.startsWith('./assets/')) {
      media.missingCount++;
    }
    return null;
  }

  String? _findLocal(String rawSource) {
    final cleaned = rawSource.trim().replaceAll('\\', '/');
    final decoded = _tryDecode(cleaned);
    for (final candidate in <String>[decoded, cleaned]) {
      final direct = p.normalize(p.join(baseDir, candidate));
      if (p.isWithin(baseDir, direct) && assetIndex.allPaths.contains(direct)) {
        return direct;
      }
    }
    final key = tianyueMediaKey(rawSource);
    final rawKey = p.posix.basename(cleaned).toLowerCase();
    final localBucket = assetIndex.byParentDir[p.normalize(baseDir)];
    if (localBucket != null) {
      if (localBucket[key] ?? localBucket[rawKey] case final found?) {
        return found;
      }
    }
    if (fallbackDir != null) {
      final parentBucket = assetIndex.byParentDir[p.normalize(fallbackDir!)];
      if (parentBucket != null) {
        if (parentBucket[key] ?? parentBucket[rawKey] case final found?) {
          return found;
        }
      }
    }
    return assetIndex.uniqueGlobal[key] ?? assetIndex.uniqueGlobal[rawKey];
  }

  static String _tryDecode(String value) {
    try {
      return Uri.decodeFull(value);
    } on ArgumentError {
      return value;
    } on FormatException {
      return value;
    }
  }
}
