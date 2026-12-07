import 'dart:convert';

import '../legacy_content_codec.dart';
import '../mind_map/mind_map_blocks.dart';
import 'diary_blocks_from_delta.dart';
import 'diary_blocks_schema.dart';
import 'diary_blocks_table.dart';
import 'diary_blocks_walk.dart';

/// 正文存储内容 ↔ 块文档。
///
/// 库里、备份里、草稿与导入结果里的正文有三代格式，读取时一律经
/// [decodeStoredDiaryBlocks] 收敛为块文档：
/// - 块文档 JSON（当前格式，见 diary_blocks_schema.dart）；
/// - Quill Delta 的 op 列表（2026-03 起到改用块编辑器之前的正文）；
/// - 更早的旧版节点文档（`children` / `root` 结构，经 Quill Delta 中转）。
/// 解析失败或不是 JSON 的内容按纯文本处理，保证任何历史数据都能打开。
/// 写入一律经 [encodeDiaryBlocks]。

Map<String, Object?> _asStringObjectMap(Map<Object?, Object?> map) =>
    map is Map<String, Object?> ? map : map.cast<String, Object?>();

/// 将块文档树递归规范化为纯 `Map<String, dynamic>` / `List<dynamic>`，
/// 使 `appflowy_editor` 的 `Document.fromJson` / `Delta.fromJson` 无需再经历
/// 整篇 `jsonDecode(jsonEncode(...))` 往返即可直接消费。
Map<String, dynamic> coerceDiaryBlocksDynamic(Map<String, Object?> document) =>
    _coerceDynamicMap(document);

Map<String, dynamic> _coerceDynamicMap(Map<Object?, Object?> map) =>
    <String, dynamic>{
      for (final entry in map.entries)
        entry.key.toString(): _coerceDynamicValue(entry.value),
    };

Object? _coerceDynamicValue(Object? value) {
  if (value is Map) return _coerceDynamicMap(value);
  if (value is List) {
    return <dynamic>[for (final item in value) _coerceDynamicValue(item)];
  }
  return value;
}

/// 解码正文存储内容为块文档；空内容为只有一个空段落的文档。
Map<String, Object?> decodeStoredDiaryBlocks(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return diaryBlocksFromPlainText('');
  Object? decoded;
  try {
    decoded = jsonDecode(trimmed);
  } on FormatException {
    return diaryBlocksFromPlainText(raw);
  }
  if (isDiaryBlocksDocument(decoded)) {
    return liftHiddenDiaryBlockChildren(_asStringObjectMap(decoded as Map));
  }
  if (decoded is List) return diaryBlocksFromQuillOps(decoded);
  if (decoded is Map<String, dynamic>) {
    return diaryBlocksFromQuillOps(legacyDocumentToQuillDelta(decoded));
  }
  // 数字、字符串等合法但不是文档的 JSON：原文就是用户写的字。
  return diaryBlocksFromPlainText(raw);
}

/// 与 [decodeStoredDiaryBlocks] 语义一致，但保证整棵树均为
/// `Map<String, dynamic>` / `List<dynamic>`。
///
/// 标准块文档经 `jsonDecode` 解析且无需提升隐藏子块时零拷贝直接返回原对象，
/// 彻底省去百万字日记打开时多余的 `jsonEncode` + 二次 `jsonDecode`。
Map<String, dynamic> decodeStoredDiaryBlocksDynamic(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return _coerceDynamicMap(diaryBlocksFromPlainText(''));
  }
  Object? decoded;
  try {
    decoded = jsonDecode(trimmed);
  } on FormatException {
    return _coerceDynamicMap(diaryBlocksFromPlainText(raw));
  }
  if (isDiaryBlocksDocument(decoded) && decoded is Map<String, dynamic>) {
    final lifted = liftHiddenDiaryBlockChildren(decoded);
    if (identical(lifted, decoded)) {
      return decoded;
    }
    return _coerceDynamicMap(lifted);
  }
  if (decoded is List) {
    return _coerceDynamicMap(diaryBlocksFromQuillOps(decoded));
  }
  if (decoded is Map<String, dynamic>) {
    return _coerceDynamicMap(
      diaryBlocksFromQuillOps(legacyDocumentToQuillDelta(decoded)),
    );
  }
  return _coerceDynamicMap(diaryBlocksFromPlainText(raw));
}

/// 不画子块的块（不在 [kDiaryContainerBlockTypes] 里，如引用、标题）带着
/// 子块时，子块依次提到它后面成为同级，子树里的同样逐级处理；表格按
/// [normalizeDiaryTable] 校验与整理（格子与格内段落保留，其余提到表格
/// 后面，结构无效的表格展开为格子里的内容），表格外的格子换成它里面的块。
///
/// 来源：早先旧版正文转换时把引用后面缩进的行挂成了引用的子块，编辑器的
/// 引用块不画子块，这些行在编辑页、预览页都看不见。提到后面只少一级缩进，
/// 阅读顺序不变（纯文本镜像、搜索与导出照旧）；保存后即为修正后的结构。
/// 没有这样的块时原样返回同一个对象，不做拷贝。
Map<String, Object?> liftHiddenDiaryBlockChildren(
  Map<String, Object?> document,
) {
  final page = document[kDiaryBlocksDocumentKey];
  if (page is! Map) return document;
  final children = page[kDiaryBlockChildrenKey];
  if (children is! List) return document;
  final lifted = _liftHiddenChildren(children);
  if (lifted == null) return document;
  return {
    ...document,
    kDiaryBlocksDocumentKey: {
      ..._asStringObjectMap(page),
      kDiaryBlockChildrenKey: lifted,
    },
  };
}

/// 返回修正后的同级列表；不需要修正时为 null。
List<Object?>? _liftHiddenChildren(List<Object?> nodes) {
  List<Object?>? out;
  for (var i = 0; i < nodes.length; i++) {
    final node = nodes[i];
    final replacement = node is! Map
        ? null
        : switch (node[kDiaryBlockTypeKey]) {
            kDiaryBlockTable => _normalizedTable(_asStringObjectMap(node)),
            // 表格外的格子没有意义（编辑器的格子组件依赖所在的表格）：
            // 换成它里面的块。
            kDiaryBlockTableCell => _unwrappedCell(_asStringObjectMap(node)),
            _ => _liftedNode(_asStringObjectMap(node)),
          };
    if (replacement != null) out ??= nodes.sublist(0, i);
    if (out == null) continue;
    if (replacement != null) {
      out.addAll(replacement);
    } else {
      out.add(node);
    }
  }
  return out;
}

/// 一个普通块修正后的同级块（它自己 + 提出来的子块）；不需要修正时为 null。
List<Object?>? _liftedNode(Map<String, Object?> node) {
  final children = node[kDiaryBlockChildrenKey];
  if (children is! List || children.isEmpty) return null;
  final fixed = _liftHiddenChildren(children);
  if (!kDiaryContainerBlockTypes.contains(node[kDiaryBlockTypeKey])) {
    return [
      {...node}..remove(kDiaryBlockChildrenKey),
      ...(fixed ?? children),
    ];
  }
  return fixed == null
      ? null
      : [
          {...node, kDiaryBlockChildrenKey: fixed},
        ];
}

List<Object?> _unwrappedCell(Map<String, Object?> cell) {
  final children = diaryBlockChildren(cell);
  return _liftHiddenChildren(children) ?? children;
}

/// 表格整理后的同级块；提到表格后面的块（或无效表格展开的内容）同样逐级
/// 修正。表格内部只由 [normalizeDiaryTable] 处理：格子不在
/// [kDiaryContainerBlockTypes] 里，按普通规则会被整片提出来。
List<Object?>? _normalizedTable(Map<String, Object?> table) {
  final normalized = normalizeDiaryTable(table);
  if (normalized == null) return null;
  final following = normalized.following;
  return [?normalized.table, ...(_liftHiddenChildren(following) ?? following)];
}

/// 块文档编码为存储用 JSON（紧凑写法，库里的 LIKE 模式依赖这一点）。
String encodeDiaryBlocks(Map<String, Object?> document) => jsonEncode(document);

/// 由纯文本构建块文档：每行一个段落，保留空行。
Map<String, Object?> diaryBlocksFromPlainText(String text) {
  final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final lines = normalized.endsWith('\n')
      ? normalized.substring(0, normalized.length - 1).split('\n')
      : normalized.split('\n');
  return <String, Object?>{
    kDiaryBlocksDocumentKey: <String, Object?>{
      kDiaryBlockTypeKey: kDiaryBlockPage,
      kDiaryBlockChildrenKey: <Map<String, Object?>>[
        for (final line in lines)
          <String, Object?>{
            kDiaryBlockTypeKey: kDiaryBlockParagraph,
            kDiaryBlockDataKey: <String, Object?>{
              kDiaryBlockDeltaKey: <Map<String, Object?>>[
                if (line.isNotEmpty) <String, Object?>{'insert': line},
              ],
            },
          },
      ],
    },
  };
}

/// 单个顶层块（含其嵌套子块或表格）的纯文本镜像片段（每行自带末尾 `\n`，
/// 已剔除嵌入占位符并规范化 CRLF，未裁剪末尾空白），供增量快照按块缓存拼装。
String diaryBlockNodePlainText(Map<String, Object?> blockNode) {
  final buffer = StringBuffer();
  _writeBlockSubtreePlainText(blockNode, buffer);
  return buffer.toString().replaceAll('￼', '').replaceAll('\r\n', '\n');
}

void _writeBlockSubtreePlainText(
  Map<String, Object?> node,
  StringBuffer buffer,
) {
  final grid = DiaryTableGrid.of(node);
  if (grid != null) {
    for (final row in grid.rowTexts()) {
      buffer
        ..write(row)
        ..write('\n');
    }
    return;
  }
  buffer
    ..write(_mirrorText(node))
    ..write('\n');
  final children = node[kDiaryBlockChildrenKey];
  if (children is List) {
    for (final child in children) {
      if (child is Map) {
        _writeBlockSubtreePlainText(_asStringObjectMap(child), buffer);
      }
    }
  }
}

/// 块文档的纯文本镜像（列表摘要、搜索与字数统计的来源）。
///
/// 每个块一行，媒体与分隔线只占一个空行；与 Quill `Document.toPlainText`
/// 去掉嵌入占位符后的结果一致，去掉末尾空白。结构有效的表格每行一行、
/// 格与格之间 ` | `（[DiaryTableGrid.rowTexts]），不再逐格逐段各占一行。
String diaryBlocksPlainText(Map<String, Object?> document) {
  final buffer = StringBuffer();
  final root = diaryBlocksRoot(document);
  if (root != null) {
    for (final child in diaryBlockChildren(root)) {
      _writeBlockSubtreePlainText(child, buffer);
    }
  }
  return buffer
      .toString()
      .replaceAll('￼', '')
      .replaceAll('\r\n', '\n')
      .trimRight();
}

/// 块在纯文本镜像里的文字：文字块为行内文字，导图为它的纯文本镜像（搜索、
/// 字数与 AI 都读得到节点文字），其余为空。
String _mirrorText(Map<String, Object?> node) => isMindMapBlock(node)
    ? mindMapBlockPlainText(diaryBlockData(node))
    : diaryBlockText(node);

/// 嵌入块是否算内容：空导图（只有一个没写字的根节点）不算，其余都算。
bool _embedIsContent(Map<String, Object?> node) =>
    !isMindMapBlock(node) || !mindMapBlockIsBlank(diaryBlockData(node));

/// 是否有可见内容：非空白文字（含表格格子里的段落），或任一媒体 / 分隔线块，
/// 或写了东西的导图。
bool diaryBlocksHaveVisibleContent(Map<String, Object?> document) {
  for (final (node, _) in walkDiaryBlocks(document)) {
    if (kDiaryEmbedBlockTypes.contains(node[kDiaryBlockTypeKey])) {
      if (_embedIsContent(node)) return true;
      continue;
    }
    if (diaryBlockText(node).trim().isNotEmpty) return true;
  }
  return false;
}

/// 是否含媒体、分隔线或写了东西的导图（纯文本镜像为空的草稿据此判断是否
/// 值得保留）。
bool diaryBlocksHaveEmbeds(Map<String, Object?> document) {
  for (final (node, _) in walkDiaryBlocks(document)) {
    if (kDiaryEmbedBlockTypes.contains(node[kDiaryBlockTypeKey]) &&
        _embedIsContent(node)) {
      return true;
    }
  }
  return false;
}
