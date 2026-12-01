part of 'journal_import_tianyue_files.dart';

/// 天悦非数据库导出的附件索引、歧义日期附件消歧与本地媒体解析器。
///
/// 职责边界：
/// - 输入：导出根目录、已列出的导出文件列表、TextBundle 成员表；
/// - 输出：[_ExportAssetIndex]（仅包含确认的附件文件）与 [_FileAssetResolver]；
/// - 副作用：索引与消歧阶段严格只读；[_FileAssetResolver] 经 [JournalMediaStager]
///   将附件移入暂存区并登记待实测时长的音频路径。

/// 是否位于精确小写 `assets` 直接子目录（天悦非数据库导出的附件目录位置）。
bool _isDirectLowercaseAssetsChild(List<String> segments) =>
    segments.length >= 2 && segments[segments.length - 2] == 'assets';

bool _isInsideTextBundleAssets(List<String> segments) =>
    _isDirectLowercaseAssetsChild(segments) &&
    segments.length >= 3 &&
    segments[segments.length - 3].toLowerCase().endsWith('.textbundle');

/// 按天悦非数据库导出结构区分明确附件与歧义候选：
/// - `*.textbundle/assets/` 下的全部文件均为明确附件；
/// - 其余位置位于精确小写 `assets/` 直接子目录且本身不是天悦时间戳日记文件名的
///   文件为明确附件；
/// - 位于非 TextBundle 的精确小写 `assets/` 直接子目录、且文件名形如天悦日期
///   日记（如 `assets/20240101120000.txt`）的文件可能是原日记的附件，也可能是
///   名为 `assets` 的用户分类里的日记，须结合其他日记正文中的附件引用进一步消歧。
bool _isClearExportAssetFile(List<String> segments) {
  if (!_isDirectLowercaseAssetsChild(segments)) return false;
  if (_isInsideTextBundleAssets(segments)) return true;
  return !_looksLikeTianyueDiaryFileName(segments.last);
}

bool _isAmbiguousExportAssetFile(List<String> segments) =>
    _isDirectLowercaseAssetsChild(segments) &&
    !_isInsideTextBundleAssets(segments) &&
    _looksLikeTianyueDiaryFileName(segments.last);

bool _looksLikeTianyueDiaryFileName(String fileName) {
  final ext = p.extension(fileName).toLowerCase();
  if (!_supportedExtensions.contains(ext)) return false;
  return parseTianyueFileNameDate(p.basenameWithoutExtension(fileName)) != null;
}

/// 在移动任何解压文件前先建立附件索引：只收录附件文件，绝不收录日记文件本身，
/// 既保证多篇日记共享同一附件时仍能命中缓存，也防止一篇日记链接到另一篇日记时
/// 把目标日记移进媒体暂存区导致后续扫描抛 `PathNotFoundException`。
class _ExportAssetIndex {
  _ExportAssetIndex({
    required this.assetPaths,
    required this.byParentDir,
    required this.uniqueGlobal,
  });

  final Set<String> assetPaths;
  final Map<String, Map<String, String>> byParentDir;
  final Map<String, String?> uniqueGlobal;
}

_ExportAssetIndex _indexExportAssets(
  String root,
  List<File> files,
  Map<String, List<String>> bundleMembers,
) {
  final clearAssetFiles = <({File file, List<String> segments})>[];
  final ambiguousFiles = <({File file, List<String> segments})>[];
  for (final file in files) {
    final segments = _relativeSegments(file.path, root);
    if (_isClearExportAssetFile(segments)) {
      clearAssetFiles.add((file: file, segments: segments));
    } else if (_isAmbiguousExportAssetFile(segments)) {
      ambiguousFiles.add((file: file, segments: segments));
    }
  }

  final referencedAmbiguous = ambiguousFiles.isEmpty
      ? const <String>{}
      : _findReferencedAmbiguousAssets(
          root: root,
          files: files,
          ambiguousFiles: ambiguousFiles,
          bundleMembers: bundleMembers,
        );

  final assetPaths = <String>{};
  final byParentDir = <String, Map<String, String>>{};
  final uniqueGlobal = <String, String?>{};

  void register(File file, List<String> segments) {
    assetPaths.add(p.normalize(file.path));
    final assetsIdx = segments.length - 2;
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

  for (final item in clearAssetFiles) {
    register(item.file, item.segments);
  }
  for (final item in ambiguousFiles) {
    if (referencedAmbiguous.contains(p.normalize(item.file.path))) {
      register(item.file, item.segments);
    }
  }
  return _ExportAssetIndex(
    assetPaths: assetPaths,
    byParentDir: byParentDir,
    uniqueGlobal: uniqueGlobal,
  );
}

/// 当导出包中存在位于 `assets/` 下且文件名像天悦日记的文件（如
/// `assets/20240101120000.txt`）时，只读扫描同包日记正文中的附件引用：
/// - 先扫描所有非歧义日记与 TextBundle，将它们指向 `assets/` 的歧义文件标记为附件；
/// - 再按目录深度由浅入深扫描尚未被标记为附件的歧义日记，使其自身位于深一层
///   `assets/` 中的同名附件也能被识别，同时不影响未被任何日记引用的 `assets` 分类日记。
Set<String> _findReferencedAmbiguousAssets({
  required String root,
  required List<File> files,
  required List<({File file, List<String> segments})> ambiguousFiles,
  required Map<String, List<String>> bundleMembers,
}) {
  final ambiguousPaths = <String>{};
  final byParentDir = <String, Map<String, String>>{};
  for (final item in ambiguousFiles) {
    final norm = p.normalize(item.file.path);
    ambiguousPaths.add(norm);
    final assetsIdx = item.segments.length - 2;
    final ownerDir = p.normalize(
      assetsIdx == 0
          ? root
          : p.joinAll([root, ...item.segments.sublist(0, assetsIdx)]),
    );
    final key = item.segments.last.toLowerCase();
    (byParentDir[ownerDir] ??= <String, String>{}).putIfAbsent(key, () => norm);
  }

  final referenced = <String>{};
  final bundleFilePaths = <String>{
    for (final members in bundleMembers.values)
      for (final path in members) p.normalize(path),
  };

  void scanDiary({
    required File file,
    required String ext,
    required String baseDir,
    String? fallbackDir,
  }) {
    final currentNorm = p.normalize(file.path);
    final refs = _extractDiaryAssetRefs(file, ext);
    if (refs.isEmpty) return;
    final fromQuill = ext == '.json';
    for (final rawRef in refs) {
      final matched = _matchAmbiguousRef(
        rawRef: rawRef,
        root: root,
        baseDir: baseDir,
        fallbackDir: fallbackDir,
        currentFileNorm: currentNorm,
        fromQuill: fromQuill,
        ambiguousPaths: ambiguousPaths,
        byParentDir: byParentDir,
      );
      if (matched != null) referenced.add(matched);
    }
  }

  // 1. 扫描所有 TextBundle 中的 `text.md`。
  for (final bundleDir in bundleMembers.keys) {
    final textFile = File(p.join(bundleDir, 'text.md'));
    if (textFile.existsSync()) {
      scanDiary(
        file: textFile,
        ext: '.md',
        baseDir: bundleDir,
        fallbackDir: p.dirname(bundleDir),
      );
    }
  }

  // 2. 扫描所有非歧义的 `.md` / `.html` / `.htm` / `.json` 日记文件。
  for (final file in files) {
    final norm = p.normalize(file.path);
    if (bundleFilePaths.contains(norm) || ambiguousPaths.contains(norm)) {
      continue;
    }
    final segments = _relativeSegments(file.path, root);
    if (segments.isEmpty || _isClearExportAssetFile(segments)) continue;
    final ext = p.extension(segments.last).toLowerCase();
    if (!_refScanningExtensions.contains(ext)) continue;
    if (parseTianyueFileNameDate(p.basenameWithoutExtension(segments.last)) ==
        null) {
      continue;
    }
    scanDiary(file: file, ext: ext, baseDir: p.dirname(file.path));
  }

  // 3. 按深度由浅入深扫描尚未被标记为附件的歧义日记（例如用户自建名为 `assets`
  // 的分类中，日记自己又引用了 `assets/assets/20240102120000.txt`）。
  final orderedAmbiguous = [...ambiguousFiles]
    ..sort((a, b) => a.segments.length.compareTo(b.segments.length));
  for (final item in orderedAmbiguous) {
    final norm = p.normalize(item.file.path);
    if (referenced.contains(norm)) continue;
    final ext = p.extension(item.segments.last).toLowerCase();
    if (!_refScanningExtensions.contains(ext)) continue;
    scanDiary(file: item.file, ext: ext, baseDir: p.dirname(item.file.path));
  }

  return referenced;
}

const Set<String> _refScanningExtensions = <String>{
  '.md',
  '.html',
  '.htm',
  '.json',
};

/// 以与正文解析完全同构的方式只读收集一篇日记中的本地引用（不触发文件 IO 副作用）。
List<String> _extractDiaryAssetRefs(File file, String ext) {
  final String text;
  try {
    text = readJournalText(file);
  } on FormatException {
    return const <String>[];
  } on FileSystemException {
    return const <String>[];
  }
  if (ext == '.json') {
    final ops = decodeTianyueQuillOps(text);
    return ops == null
        ? const <String>[]
        : extractTianyueQuillEmbedTargets(ops);
  }
  final refs = <String>[];
  Map<String, Object?>? collect(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isNotEmpty) refs.add(trimmed);
    return null;
  }

  final writer = JournalBlockWriter();
  if (ext == '.md') {
    JournalMarkdownConverter(
      writer,
      inlineHtml: true,
      resolveEmbed: collect,
      resolveLink: collect,
    ).append(text);
  } else {
    JournalHtmlConverter(
      writer,
      resolveEmbed: collect,
      resolveLink: collect,
    ).appendHtml(text);
  }
  return refs;
}

String? _matchAmbiguousRef({
  required String rawRef,
  required String root,
  required String baseDir,
  required String? fallbackDir,
  required String currentFileNorm,
  required bool fromQuill,
  required Set<String> ambiguousPaths,
  required Map<String, Map<String, String>> byParentDir,
}) {
  final trimmed = rawRef.trim();
  if (trimmed.isEmpty ||
      trimmed.startsWith('#') ||
      RegExp(
        r'^(https?|mailto|tel|data):',
        caseSensitive: false,
      ).hasMatch(trimmed)) {
    return null;
  }
  var cleaned = trimmed.replaceAll('\\', '/');
  final hashIdx = cleaned.indexOf('#');
  if (hashIdx >= 0) cleaned = cleaned.substring(0, hashIdx);
  final queryIdx = cleaned.indexOf('?');
  if (queryIdx >= 0) cleaned = cleaned.substring(0, queryIdx);
  if (cleaned.isEmpty) return null;

  final decoded = _FileAssetResolver._tryDecode(cleaned);
  final key = tianyueMediaKey(cleaned);
  final rawKey = p.posix.basename(cleaned).toLowerCase();

  String? lookupOwnerDir(String ownerDir) {
    final bucket = byParentDir[p.normalize(ownerDir)];
    if (bucket == null) return null;
    final found = bucket[key] ?? bucket[rawKey];
    return found != null && found != currentFileNorm ? found : null;
  }

  String? matchRelativePath(String candidate) {
    for (final dir in <String>[baseDir, ?fallbackDir]) {
      final direct = p.normalize(p.join(dir, candidate));
      if (!p.isWithin(root, direct)) continue;
      if (direct != currentFileNorm && ambiguousPaths.contains(direct)) {
        return direct;
      }
      // 目标目录本身就是 `assets/` 时，允许在该明确目标目录内做大小写不敏感
      // 文件名匹配，但绝不跨分类查找全包索引，以免把其他分类下 `assets` 子分类
      // 里的同名日记误当成缺失附件吞掉。
      final parentDir = p.dirname(direct);
      if (p.basename(parentDir) == 'assets') {
        final ownerDir = p.dirname(parentDir);
        if (p.equals(ownerDir, root) || p.isWithin(root, ownerDir)) {
          final inSameDir = lookupOwnerDir(ownerDir);
          if (inSameDir != null) return inSameDir;
        }
      }
    }
    return null;
  }

  if (fromQuill) {
    // 天悦 JSON（Quill Delta）嵌入通常只保存裸文件名（对应同目录 `assets/`）；
    // 若显式带了相对路径则先按相对路径匹配，均不跨分类回退全包索引。
    if (cleaned.contains('/') || decoded.contains('/')) {
      return matchRelativePath(decoded) ?? matchRelativePath(cleaned);
    }
    return lookupOwnerDir(baseDir);
  }

  // Markdown / HTML / TextBundle 中，只有显式经过 `assets/` 目录的链接才指向
  // 附件；普通同目录相对链接（如 `assets` 分类里互链兄弟日记）绝不误判为附件。
  bool mentionsAssetsDir(String candidate) {
    final parts = candidate.split('/');
    return parts.length >= 2 &&
        parts.sublist(0, parts.length - 1).contains('assets');
  }

  if (!mentionsAssetsDir(cleaned) && !mentionsAssetsDir(decoded)) {
    return null;
  }

  // 明确给出相对路径时只认该路径对应的 `assets/` 目录；缺失就保持失败，绝不
  // 回退全包索引去吞掉其他分类下的同名日记。
  return matchRelativePath(decoded) ?? matchRelativePath(cleaned);
}

TianyueMediaIndex _mediaIndexFor(
  String dirPath,
  _ExportAssetIndex assetIndex,
) => TianyueMediaIndex(
  all: assetIndex.byParentDir[p.normalize(dirPath)] ?? const <String, String>{},
  fallbackAll: assetIndex.uniqueGlobal,
);

class _FileAssetResolver {
  _FileAssetResolver({
    required this.exportRoot,
    required this.baseDir,
    required this.media,
    required this.assetIndex,
    required this.pendingAudioPaths,
    this.fallbackDir,
  });

  final String exportRoot;
  final String baseDir;
  final String? fallbackDir;
  final JournalMediaStager media;
  final _ExportAssetIndex assetIndex;
  final Set<String> pendingAudioPaths;

  Map<String, Object?>? resolveEmbed(String source) {
    final trimmed = source.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.toLowerCase().startsWith('data:')) {
      return stageTianyueDataUri(
        media,
        trimmed,
        pendingAudioPaths: pendingAudioPaths,
      );
    }
    if (RegExp(r'^https?://', caseSensitive: false).hasMatch(trimmed)) {
      return <String, Object?>{'image': trimmed};
    }
    final file = _findLocal(trimmed);
    if (file == null) {
      media.missingCount++;
      return null;
    }
    return _embedLocal(file);
  }

  /// Markdown 与 HTML 中指向本地 `assets/` 的链接（如视频、音频、附件）转为
  /// 对应媒体嵌入；外链与指向其他日记的链接返回 null，保持普通链接或文字。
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
    if (file != null) return _embedLocal(file);
    final normalized = trimmed.replaceAll('\\', '/').toLowerCase();
    if (normalized.startsWith('assets/') ||
        normalized.startsWith('./assets/')) {
      media.missingCount++;
    }
    return null;
  }

  Map<String, Object?>? _embedLocal(String filePath) {
    // 非数据库导出不携带音频时长：与暂存器共用同一套类型判定，命中音频则先暂存
    // 为普通附件，由主 isolate 经 probeAudioDuration 读出正时长再升为录音块，
    // 读不出则保留普通附件。
    if (media.detectFileKind(filePath) == JournalMediaKind.audio) {
      return stageTianyuePendingAudio(
        media,
        filePath,
        pendingAudioPaths: pendingAudioPaths,
      );
    }
    return media.embedFile(filePath);
  }

  String? _findLocal(String rawSource) {
    final cleaned = rawSource.trim().replaceAll('\\', '/');
    final decoded = _tryDecode(cleaned);
    for (final candidate in <String>[decoded, cleaned]) {
      final direct = p.normalize(p.join(baseDir, candidate));
      if (!p.isWithin(exportRoot, direct)) continue;
      if (assetIndex.assetPaths.contains(direct)) {
        return direct;
      }
      // 相对路径直接指向同包内存在的非附件文件（例如另一篇日记）时，不再做
      // 按文件名兜底，以免被 `assets/` 下恰好同名的附件劫持。
      if (File(direct).existsSync()) {
        return null;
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
