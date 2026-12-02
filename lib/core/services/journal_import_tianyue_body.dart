import 'dart:convert';

import 'package:path/path.dart' as p;

import '../database/divider_embed_codec.dart';
import '../database/file_embed_codec.dart';
import 'journal_import_block_writer.dart';
import 'journal_import_media.dart';
import 'journal_import_media_format.dart';
import 'journal_import_quill.dart';
import 'journal_import_support.dart';

/// 天悦日记数据库 `medias` 表的单条媒体元数据。
///
/// - `type`：0 图片、1 视频、2 音频、3/4 其他文件；
/// - `application`：0 正文内嵌、1 缩略图格附件；
/// - `duration`：音视频时长，单位毫秒。
class TianyueMediaRecord {
  const TianyueMediaRecord({
    required this.path,
    this.type,
    this.application,
    this.name,
    this.durationMs,
  });

  final String path;
  final int? type;
  final int? application;
  final String? name;
  final int? durationMs;

  JournalMediaKind? get kind => switch (type) {
    0 => JournalMediaKind.image,
    1 => JournalMediaKind.video,
    2 => JournalMediaKind.audio,
    3 || 4 => JournalMediaKind.attachment,
    _ => null,
  };

  Duration? get duration =>
      durationMs != null && durationMs! > 0 && durationMs! < 86400000
      ? Duration(milliseconds: durationMs!)
      : null;
}

/// 天悦日记数据库 `comments` 表的单条评论（含挂在该评论下的媒体）。
class TianyueCommentRecord {
  const TianyueCommentRecord({
    required this.content,
    required this.plainContent,
    required this.medias,
    this.createdAt,
    this.role,
  });

  final String content;
  final String plainContent;
  final List<TianyueMediaRecord> medias;
  final DateTime? createdAt;
  final String? role;
}

/// 天悦日记的媒体文件索引，按 `Assets/{Images,Videos,Audios,Others,Fonts}`
/// 分桶保存小写文件名 → 暂存路径，同时维护全局兜底索引（兼容导出包里的
/// `assets/` 目录和旧路径）。
class TianyueMediaIndex {
  TianyueMediaIndex({
    this.images = const <String, String>{},
    this.videos = const <String, String>{},
    this.audios = const <String, String>{},
    this.others = const <String, String>{},
    this.all = const <String, String>{},
    this.fallbackAll = const <String, String?>{},
    this.recordsByKey = const <String, TianyueMediaRecord>{},
  });

  final Map<String, String> images;
  final Map<String, String> videos;
  final Map<String, String> audios;
  final Map<String, String> others;
  final Map<String, String> all;

  /// 只读共享的全包唯一文件名兜底表（值为 null 表示重名歧义）：优先查本目录
  /// [all]，命中不到再查这里，避免为每篇 JSON 日记复制整份全包索引。
  final Map<String, String?> fallbackAll;
  final Map<String, TianyueMediaRecord> recordsByKey;

  /// 按类型优先在对应子目录中查找，找不到再回退本目录索引与全包唯一索引。
  String? find(String rawPath, {JournalMediaKind? kind}) {
    final decodedKey = tianyueMediaKey(rawPath);
    final rawKey = p.posix
        .basename(rawPath.trim().replaceAll('\\', '/'))
        .toLowerCase();
    String? lookup(Map<String, String> bucket) =>
        bucket[decodedKey] ?? bucket[rawKey];

    final primary = switch (kind) {
      JournalMediaKind.image => images,
      JournalMediaKind.video => videos,
      JournalMediaKind.audio => audios,
      JournalMediaKind.attachment => others,
      null => null,
    };
    return (primary == null ? null : lookup(primary)) ??
        lookup(all) ??
        fallbackAll[decodedKey] ??
        fallbackAll[rawKey];
  }

  TianyueMediaRecord? recordFor(String rawPath) {
    final decodedKey = tianyueMediaKey(rawPath);
    final rawKey = p.posix
        .basename(rawPath.trim().replaceAll('\\', '/'))
        .toLowerCase();
    return recordsByKey[decodedKey] ?? recordsByKey[rawKey];
  }
}

/// 把天悦日记的正文（Quill Delta 或纯文本回退）、缩略图格媒体与评论写入
/// [JournalBlockWriter]。
///
/// 天悦日记的 Quill 嵌入（依据应用 1.9.0 反编译）：
/// - `{"image": "<文件名或网址>"}`
/// - `{"video": "<文件名>"}`
/// - `{"audio": "<文件名>"}`
/// - `{"other": "<文件名>"}`（天悦从 Markdown 导入时写出）
/// - `{"custom": "{\"custom\":\"<文件名>\"}"}`（天悦 `StringEx.toBlockEmbed`
///   经 `BlockEmbed.custom(CustomBlockEmbed('custom', path))` 序列化，也兼容
///   裸字符串或 `{"divider": ...}`）
/// - `{"divider": ...}`（分割线）
class TianyueDiaryBody {
  TianyueDiaryBody({
    required this.media,
    required this.index,
    this.pendingAudioPaths,
  });

  final JournalMediaStager media;
  final TianyueMediaIndex index;

  /// 记录缺少已知时长的音频暂存路径（先暂存到 `diary_attachments/` 作为普通
  /// 附件），待主 isolate 经 `probeAudioDuration` 读出正时长后再升为录音块。
  final Set<String>? pendingAudioPaths;

  /// 写出一篇日记正文：先 Quill Delta（非法时回退 `plainContent` / 纯文本），
  /// 再补挂在该日记下但正文未引用的媒体（缩略图格 `application == 1` 等）。
  ///
  /// [extractLeadingTitle] 为 true（即 `diaries.title` 为空）且正文为合法
  /// Quill Delta 时，若首个非空行是纯文本一级标题（`header == 1` 且无嵌入），
  /// 将其剥离并返回作为日记标题，避免导入本应用后显示“无标题”。
  String writeDiary(
    JournalBlockWriter writer, {
    required String content,
    required String plainContent,
    required List<TianyueMediaRecord> diaryMedias,
    bool extractLeadingTitle = false,
  }) {
    final used = <String>{};
    final result = _writeContent(
      writer,
      content: content,
      plainContent: plainContent,
      used: used,
      extractLeadingTitle: extractLeadingTitle,
    );
    for (final record in diaryMedias) {
      // 正文为合法 Quill Delta 时，application == 0 的内嵌媒体以正文实际引用为准，
      // 避免把正文中删掉但表里残留的媒体行重新附回；application == 1（缩略图格）
      // 或旧版缺少 application 列的行则按序号补在正文后。
      if (result.usedQuill && record.application == 0) continue;
      final key = tianyueMediaKey(record.path);
      if (key.isEmpty || used.contains(key)) continue;
      final embed = resolveMedia(
        record.path,
        kind: record.kind,
        record: record,
        used: used,
      );
      if (embed != null) writer.embed(embed);
    }
    return result.extractedTitle;
  }

  /// 评论接在正文末尾的分割线之后，按时间排列；AI 评论（`comment_role == 'tian'`）
  /// 在时间旁标注 `AI`，支持富文本正文与评论附图/附件。
  void writeComments(
    JournalBlockWriter writer,
    List<TianyueCommentRecord> comments,
  ) {
    final visible = <TianyueCommentRecord>[
      for (final comment in comments)
        if (comment.content.trim().isNotEmpty ||
            comment.plainContent.trim().isNotEmpty ||
            comment.medias.isNotEmpty)
          comment,
    ];
    if (visible.isEmpty) return;
    writer.embed(diaryDividerEmbed);
    for (final comment in visible) {
      final headerParts = <String>[
        if (comment.createdAt case final time?)
          journalWallClockKey(time).replaceFirst('T', ' '),
        if (comment.role?.toLowerCase() == 'tian') 'AI',
      ];
      if (headerParts.isNotEmpty) {
        writer
          ..text(headerParts.join(' · '), const <String, Object?>{'bold': true})
          ..endLine();
      }
      final used = <String>{};
      _writeContent(
        writer,
        content: comment.content,
        plainContent: comment.plainContent,
        used: used,
      );
      for (final record in comment.medias) {
        final key = tianyueMediaKey(record.path);
        if (key.isEmpty || used.contains(key)) continue;
        final embed = resolveMedia(
          record.path,
          kind: record.kind,
          record: record,
          used: used,
        );
        if (embed != null) writer.embed(embed);
      }
    }
  }

  ({bool usedQuill, String extractedTitle}) _writeContent(
    JournalBlockWriter writer, {
    required String content,
    required String plainContent,
    required Set<String> used,
    bool extractLeadingTitle = false,
  }) {
    final ops = decodeTianyueQuillOps(content);
    if (ops != null) {
      var bodyOps = ops;
      var extractedTitle = '';
      if (extractLeadingTitle) {
        final extracted = extractTianyueLeadingQuillH1(ops);
        extractedTitle = extracted.title;
        bodyOps = extracted.ops;
      }
      appendJournalQuillOps(
        writer,
        bodyOps,
        resolveEmbed: (embed) => resolveQuillEmbed(embed, used),
      );
      return (usedQuill: true, extractedTitle: extractedTitle);
    }
    final fallback = (plainContent.trim().isNotEmpty ? plainContent : content)
        .replaceAll('\uFFFC', '');
    if (fallback.trim().isNotEmpty) {
      appendJournalPlainText(writer, fallback);
    }
    return (usedQuill: false, extractedTitle: '');
  }

  /// 把天悦 Quill 的一条嵌入转成本应用嵌入。
  List<Map<String, Object?>> resolveQuillEmbed(
    Map<Object?, Object?> embed,
    Set<String> used,
  ) {
    if (embed.containsKey('divider')) return const [diaryDividerEmbed];
    if (embed['image'] case final String raw) {
      final data = resolveMedia(raw, kind: JournalMediaKind.image, used: used);
      return data == null ? const [] : [data];
    }
    if (embed['video'] case final String raw) {
      final data = resolveMedia(raw, kind: JournalMediaKind.video, used: used);
      return data == null ? const [] : [data];
    }
    if (embed['audio'] case final String raw) {
      final data = resolveMedia(raw, kind: JournalMediaKind.audio, used: used);
      return data == null ? const [] : [data];
    }
    if (embed['other'] case final String raw) {
      final data = resolveMedia(raw, used: used);
      return data == null ? const [] : [data];
    }
    if (embed.containsKey('custom')) {
      return _resolveCustomEmbed(embed['custom'], used);
    }
    return const [];
  }

  List<Map<String, Object?>> _resolveCustomEmbed(
    Object? rawValue,
    Set<String> used,
  ) {
    final decoded = _unwrapCustomEmbed(rawValue);
    if (decoded == null) return const [];
    if (decoded is Map) {
      if (decoded.containsKey('divider')) return const [diaryDividerEmbed];
      for (final (key, kind) in const <(String, JournalMediaKind?)>[
        ('image', JournalMediaKind.image),
        ('video', JournalMediaKind.video),
        ('audio', JournalMediaKind.audio),
        ('custom', null),
        ('other', null),
      ]) {
        if (decoded[key] case final String path) {
          final data = resolveMedia(path, kind: kind, used: used);
          return data == null ? const [] : [data];
        }
      }
      if (decoded.length == 1 && decoded.values.first is String) {
        final data = resolveMedia(decoded.values.first as String, used: used);
        return data == null ? const [] : [data];
      }
      return const [];
    }
    if (decoded is String) {
      final data = resolveMedia(decoded, used: used);
      return data == null ? const [] : [data];
    }
    return const [];
  }

  /// 解析单个媒体引用：支持 `http(s)://` 网络图片、`data:` URI 与本地暂存文件；
  /// 本地文件缺失时计入 `media.missingCount`。
  Map<String, Object?>? resolveMedia(
    String rawSource, {
    JournalMediaKind? kind,
    TianyueMediaRecord? record,
    Set<String>? used,
  }) {
    final source = rawSource.trim();
    if (source.isEmpty) return null;
    if (source.toLowerCase().startsWith('data:')) {
      return stageTianyueDataUri(
        media,
        source,
        kind: kind ?? record?.kind,
        pendingAudioPaths: pendingAudioPaths,
      );
    }
    if (RegExp(r'^https?://', caseSensitive: false).hasMatch(source)) {
      used?.add(tianyueMediaKey(source));
      return kind == null || kind == JournalMediaKind.image
          ? <String, Object?>{'image': source}
          : null;
    }

    final meta = record ?? index.recordFor(source);
    final effectiveKind = kind ?? meta?.kind;
    final key = tianyueMediaKey(source);
    if (key.isNotEmpty) used?.add(key);

    final file = index.find(source, kind: effectiveKind);
    if (file == null) {
      media.missingCount++;
      return null;
    }
    final rawName = meta?.name?.trim();
    final displayName = rawName != null && rawName.isNotEmpty ? rawName : null;
    // 与 JournalMediaStager.embedFile 共用同一套类型判定（含原名扩展名、文件
    // 扩展名与文件头），确保任何会被暂存器认作音频的文件都先走本机时长探测。
    final resolvedKind = media.detectFileKind(
      file,
      kind: effectiveKind,
      name: displayName,
    );
    if (resolvedKind == JournalMediaKind.audio) {
      // 无论数据库是否记录了来源时长，音频文件一律先暂存到 diary_attachments/
      // 作为普通附件，回到主 isolate 后经本机 probeAudioDuration 实测：
      // 只有本机播放器读得出正时长才移入 diary_recordings/ 升为录音块，
      // 损坏或目标设备不支持编码时保留为普通附件（docs/rules/media.md）。
      return stageTianyuePendingAudio(
        media,
        file,
        name: displayName,
        pendingAudioPaths: pendingAudioPaths,
      );
    }
    return media.embedFile(file, kind: effectiveKind, name: displayName);
  }
}

/// 解析 `data:` URI：图片、视频与普通文件直接由 [JournalMediaStager] 暂存；
/// 若 MIME、文件头或调用方指定类型 [kind] 指向音频，则与本地音频走同一条
/// 暂存及探测路径——先以普通附件暂存到 `diary_attachments/` 并登记进
/// [pendingAudioPaths]，回到主 isolate 后经 `probeAudioDuration` 实测时长，
/// 读不出时长则保留为普通附件，绝不生成时长为 0 的假录音块。
Map<String, Object?>? stageTianyueDataUri(
  JournalMediaStager media,
  String source, {
  JournalMediaKind? kind,
  Set<String>? pendingAudioPaths,
}) {
  if (!source.toLowerCase().startsWith('data:')) return null;
  final comma = source.indexOf(',');
  if (comma < 0) {
    media.missingCount++;
    return null;
  }
  final header = source.substring(5, comma).split(';');
  final mime = header.first.trim();
  final List<int> bytes;
  try {
    final body = source.substring(comma + 1);
    bytes = header.any((part) => part.trim().toLowerCase() == 'base64')
        ? base64.decode(body.replaceAll(RegExp(r'\s+'), ''))
        : utf8.encode(Uri.decodeComponent(body));
  } on FormatException {
    media.missingCount++;
    return null;
  } on ArgumentError {
    media.missingCount++;
    return null;
  }
  if (bytes.isEmpty) {
    media.missingCount++;
    return null;
  }

  final lowerMime = mime.toLowerCase();
  final resolvedExt =
      journalMediaExtensionForMime(mime) ?? sniffJournalMediaBytes(bytes);
  final uriKind = lowerMime.startsWith('audio/')
      ? JournalMediaKind.audio
      : journalMediaKindOf(resolvedExt);
  final isAudioCandidate =
      uriKind == JournalMediaKind.audio ||
      (kind == JournalMediaKind.audio &&
          !lowerMime.startsWith('image/') &&
          !lowerMime.startsWith('video/'));
  if (isAudioCandidate) {
    final fileName = resolvedExt == null ? 'media' : 'media.$resolvedExt';
    final embed = media.embedBytes(
      bytes,
      name: fileName,
      kind: JournalMediaKind.attachment,
      mime: mime,
    );
    final attachment = DiaryFileAttachment.tryDecode(
      embed[diaryAttachmentEmbedType],
    );
    if (attachment != null && pendingAudioPaths != null) {
      pendingAudioPaths.add(attachment.path);
    }
    return embed;
  }
  return media.embedBytes(bytes, name: 'media', mime: mime);
}

/// 把缺少已知时长的音频先作为普通附件暂存，并把暂存路径记入 [pendingAudioPaths]
/// 供主 isolate 补测时长。
Map<String, Object?>? stageTianyuePendingAudio(
  JournalMediaStager media,
  String filePath, {
  String? name,
  Set<String>? pendingAudioPaths,
}) {
  final embed = media.embedFile(
    filePath,
    kind: JournalMediaKind.attachment,
    name: name,
  );
  if (embed == null) return null;
  final attachment = DiaryFileAttachment.tryDecode(
    embed[diaryAttachmentEmbedType],
  );
  if (attachment != null && pendingAudioPaths != null) {
    pendingAudioPaths.add(attachment.path);
  }
  return embed;
}

/// 解码天悦的 Quill Delta JSON（支持 op 数组 `[...]` 与 `{"ops": [...]}`）。
/// 丢弃 `retain` / `delete` 非插入 op；结构不合法、包含无效 `insert` 值（如
/// `null`、数字、空对象）或不是 Quill Delta 时返回 null，交由调用方回退纯文本。
List<Object?>? decodeTianyueQuillOps(String raw) {
  final text = raw.trim();
  if (text.isEmpty || (!text.startsWith('[') && !text.startsWith('{'))) {
    return null;
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException {
    return null;
  }
  final List<Object?>? rawOps = switch (decoded) {
    final List<Object?> list => list,
    final Map<Object?, Object?> map when map['ops'] is List =>
      map['ops'] as List<Object?>,
    _ => null,
  };
  if (rawOps == null || rawOps.isEmpty) return null;
  final ops = <Object?>[];
  for (final op in rawOps) {
    if (op is! Map) return null;
    if (op.containsKey('insert')) {
      final insert = op['insert'];
      if (insert is String) {
        ops.add(op);
      } else if (insert is Map && _isValidQuillEmbed(insert)) {
        ops.add(op);
      } else {
        // 下游无法处理的 insert 值（如 null、数值、数组、空 Map）：判定整份
        // Delta 损坏，确保回退到 plain_content 并保留附件而不产出空正文。
        return null;
      }
    } else if (!op.containsKey('retain') && !op.containsKey('delete')) {
      return null;
    }
  }
  return ops.isEmpty ? null : ops;
}

/// 校验 Quill 嵌入对象：对已知嵌入键严格按 `resolveQuillEmbed` 实际能处理的
/// 值类型校验（如 `image`/`video`/`audio`/`other` 必须为非空字符串，`custom`
/// 解包后须符合合法自定义嵌入形态，`divider` 须非 null），避免 `{"image": 42}`
/// 等损坏记录被误判为合法 Delta 而跳过 `plain_content` 回退与附件补回。
bool _isValidQuillEmbed(Map<Object?, Object?> embed) {
  if (embed.isEmpty) return false;
  if (embed.keys.any((key) => key is! String)) return false;
  var matchedKnownKey = false;
  if (embed.containsKey('divider')) {
    matchedKnownKey = true;
    if (embed['divider'] == null) return false;
  }
  for (final key in const <String>['image', 'video', 'audio', 'other']) {
    if (!embed.containsKey(key)) continue;
    matchedKnownKey = true;
    final value = embed[key];
    if (value is! String || value.trim().isEmpty) return false;
  }
  if (embed.containsKey('custom')) {
    matchedKnownKey = true;
    if (!_isValidCustomEmbedValue(embed['custom'])) return false;
  }
  if (matchedKnownKey) return true;
  for (final value in embed.values) {
    if (value is String && value.trim().isNotEmpty) return true;
    if (value is Map && value.isNotEmpty) return true;
    if (value is bool || value is num) return true;
  }
  return false;
}

bool _isValidCustomEmbedValue(Object? rawValue) {
  final decoded = _unwrapCustomEmbed(rawValue);
  if (decoded == null) return false;
  if (decoded is String) return decoded.trim().isNotEmpty;
  if (decoded is! Map || decoded.isEmpty) return false;
  if (decoded.containsKey('divider')) return decoded['divider'] != null;
  var matchedKnownKey = false;
  for (final key in const <String>[
    'image',
    'video',
    'audio',
    'custom',
    'other',
  ]) {
    if (!decoded.containsKey(key)) continue;
    matchedKnownKey = true;
    final value = decoded[key];
    if (value is! String || value.trim().isEmpty) return false;
  }
  if (matchedKnownKey) return true;
  return decoded.length == 1 &&
      decoded.values.first is String &&
      (decoded.values.first as String).trim().isNotEmpty;
}

/// 文件名查找键：URL 解码后取末段并转小写。
String tianyueMediaKey(String raw) {
  var value = raw.trim().replaceAll('\\', '/');
  if (value.isEmpty) return '';
  final query = value.indexOf('?');
  if (query > 0 &&
      !RegExp(r'^https?://', caseSensitive: false).hasMatch(value)) {
    value = value.substring(0, query);
  }
  try {
    value = Uri.decodeComponent(value);
  } on ArgumentError {
    // 含裸 `%` 字符时按原样查找。
  } on FormatException {
    // 同上。
  }
  return p.posix.basename(value).toLowerCase();
}

/// 从已解码的天悦 Quill Delta 操作列表中提取所有媒体/附件嵌入引用的原始路径
/// （只读、无 IO 副作用，供文件导出预扫描识别 `assets/` 下的日期命名附件）。
List<String> extractTianyueQuillEmbedTargets(List<Object?> ops) {
  final targets = <String>[];
  for (final op in ops) {
    if (op is! Map) continue;
    final insert = op['insert'];
    if (insert is! Map) continue;
    for (final key in const <String>['image', 'video', 'audio', 'other']) {
      if (insert[key] case final String raw when raw.trim().isNotEmpty) {
        targets.add(raw.trim());
      }
    }
    if (insert.containsKey('custom')) {
      final decoded = _unwrapCustomEmbed(insert['custom']);
      if (decoded is String && decoded.trim().isNotEmpty) {
        targets.add(decoded.trim());
      } else if (decoded is Map && !decoded.containsKey('divider')) {
        var matched = false;
        for (final key in const <String>[
          'image',
          'video',
          'audio',
          'custom',
          'other',
        ]) {
          if (decoded[key] case final String raw when raw.trim().isNotEmpty) {
            targets.add(raw.trim());
            matched = true;
            break;
          }
        }
        if (!matched && decoded.length == 1 && decoded.values.first is String) {
          final raw = (decoded.values.first as String).trim();
          if (raw.isNotEmpty) targets.add(raw);
        }
      }
    }
  }
  return targets;
}

/// 当天悦日记未填写独立标题栏（1.9.0 默认关闭标题栏）时，检查 Quill Delta
/// 的首个非空行：若它是不含嵌入与有效链接的纯文本一级标题（`header == 1`，
/// 无列表/引用/代码块属性），剥离该行并返回作标题，剩余 ops 按原文继续写入
/// 正文（其后的紧邻空行交由 `JournalBlockWriter` 自动裁剪）。其余情况原样
/// 返回，避免丢弃图片、附件或网页链接地址。
({String title, List<Object?> ops}) extractTianyueLeadingQuillH1(
  List<Object?> ops,
) {
  final lineText = StringBuffer();
  var lineHasEmbed = false;
  var lineHasLink = false;

  for (var opIndex = 0; opIndex < ops.length; opIndex++) {
    final op = ops[opIndex];
    if (op is! Map) continue;
    final insert = op['insert'];
    final rawAttrs = op['attributes'];
    final attrs = rawAttrs is Map ? rawAttrs : const <Object?, Object?>{};

    if (insert is Map) {
      lineHasEmbed = true;
      continue;
    }
    if (insert is! String) continue;

    final hasLink = _hasValidQuillLink(attrs);
    final normalized = insert.replaceAll('\r\n', '\n');
    var offset = 0;
    while (true) {
      final newline = normalized.indexOf('\n', offset);
      if (newline < 0) {
        final tail = normalized.substring(offset);
        lineText.write(tail);
        if (hasLink && tail.isNotEmpty) lineHasLink = true;
        break;
      }
      final part = normalized.substring(offset, newline);
      lineText.write(part);
      if (hasLink && part.isNotEmpty) lineHasLink = true;
      offset = newline + 1;

      final text = lineText.toString().trim();
      final isBlankLine =
          !lineHasEmbed && text.isEmpty && !_hasQuillBlockAttribute(attrs);
      if (isBlankLine) {
        lineText.clear();
        lineHasLink = false;
        continue;
      }

      if (!lineHasEmbed &&
          !lineHasLink &&
          text.isNotEmpty &&
          _isPureQuillH1(attrs)) {
        final rest = <Object?>[];
        if (offset < normalized.length) {
          rest.add(<Object?, Object?>{
            ...op,
            'insert': normalized.substring(offset),
          });
        }
        if (opIndex + 1 < ops.length) {
          rest.addAll(ops.sublist(opIndex + 1));
        }
        return (title: text, ops: rest);
      }
      return (title: '', ops: ops);
    }
  }
  return (title: '', ops: ops);
}

bool _hasValidQuillLink(Map<Object?, Object?> attrs) {
  final link = attrs['link'];
  return link is String &&
      RegExp(r'^(https?|mailto):', caseSensitive: false).hasMatch(link);
}

bool _hasQuillBlockAttribute(Map<Object?, Object?> attrs) {
  final header = attrs['header'];
  final list = attrs['list'];
  final code = attrs['code-block'];
  return (header is int && header > 0) ||
      (list is String && list.isNotEmpty) ||
      attrs['blockquote'] == true ||
      code == true ||
      (code is String && code.isNotEmpty);
}

bool _isPureQuillH1(Map<Object?, Object?> attrs) {
  final header = attrs['header'];
  if (header is! int || header != 1) return false;
  final list = attrs['list'];
  final code = attrs['code-block'];
  return !(list is String && list.isNotEmpty) &&
      attrs['blockquote'] != true &&
      code != true &&
      !(code is String && code.isNotEmpty);
}

Object? _unwrapCustomEmbed(Object? raw) {
  if (raw is Map) return raw;
  if (raw is! String) return null;
  final text = raw.trim();
  if (text.isEmpty) return null;
  if (text.startsWith('{')) {
    try {
      return jsonDecode(text);
    } on FormatException {
      return text;
    }
  }
  return text;
}
