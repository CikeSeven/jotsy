import 'package:meta/meta.dart';

import 'mind_map_document.dart';

/// 导图节点的图片数据模型与全树媒体遍历 / 改写（纯 Dart）。
///
/// 节点 `image` 字段格式为 `{"url": 托管路径, "w": 宽, "h": 高}`（见
/// `mind_map_schema.dart`）；认不出的键原样保留在 [MindMapNodeImage.extra]
/// 里写回，不丢失未来版本的扩展属性。
@immutable
final class MindMapNodeImage {
  const MindMapNodeImage({
    required this.url,
    this.width,
    this.height,
    this.extra = const <String, Object?>{},
  });

  static const String kUrlKey = 'url';
  static const String kWidthKey = 'w';
  static const String kHeightKey = 'h';

  static const Set<String> _knownKeys = <String>{
    kUrlKey,
    kWidthKey,
    kHeightKey,
  };

  /// 长图高宽比阈值，与 `kLongImageAspectThreshold` 口径一致（纯 Dart 不引入
  /// `dart:ui`）。
  static const double longImageAspectThreshold = 3;

  final String url;
  final double? width;
  final double? height;
  final Map<String, Object?> extra;

  /// 容错解码节点 `image` 字段；不是对象或缺少有效 `url` 时返回 null。
  static MindMapNodeImage? tryDecode(Object? raw) {
    if (raw is! Map) return null;
    final rawUrl = raw[kUrlKey];
    if (rawUrl is! String || rawUrl.trim().isEmpty) return null;
    final url = rawUrl.trim();
    final width = _positiveFinite(raw[kWidthKey]);
    final height = _positiveFinite(raw[kHeightKey]);
    final extra = <String, Object?>{
      for (final entry in raw.entries)
        if (entry.key is String && !_knownKeys.contains(entry.key))
          entry.key as String: entry.value,
    };
    return MindMapNodeImage(
      url: url,
      width: width,
      height: height,
      extra: extra.isEmpty ? const <String, Object?>{} : extra,
    );
  }

  double? get aspectRatio {
    final w = width;
    final h = height;
    if (w == null || h == null || w <= 0 || h <= 0) return null;
    return w / h;
  }

  bool get isLongImage {
    final w = width;
    final h = height;
    if (w == null || h == null || w <= 0 || h <= 0) return false;
    return h >= w * longImageAspectThreshold;
  }

  MindMapNodeImage copyWith({
    String? url,
    double? width,
    double? height,
    Map<String, Object?>? extra,
  }) => MindMapNodeImage(
    url: url ?? this.url,
    width: width ?? this.width,
    height: height ?? this.height,
    extra: extra ?? this.extra,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    ...extra,
    kUrlKey: url,
    if (width != null) kWidthKey: _compactNum(width!),
    if (height != null) kHeightKey: _compactNum(height!),
  };

  @override
  bool operator ==(Object other) =>
      other is MindMapNodeImage &&
      other.url == url &&
      other.width == width &&
      other.height == height &&
      _shallowMapEquals(other.extra, extra);

  @override
  int get hashCode => Object.hash(
    url,
    width,
    height,
    extra.isEmpty ? 0 : Object.hashAllUnordered(extra.keys),
  );

  static double? _positiveFinite(Object? raw) {
    if (raw is! num) return null;
    final value = raw.toDouble();
    return value.isFinite && value > 0 ? value : null;
  }

  static num _compactNum(double value) {
    final rounded = value.roundToDouble();
    return (value - rounded).abs() < 1e-6 ? value.round() : value;
  }

  static bool _shallowMapEquals(
    Map<String, Object?> a,
    Map<String, Object?> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (!b.containsKey(entry.key) || b[entry.key] != entry.value) {
        return false;
      }
    }
    return true;
  }
}

/// 解析节点附带的图片；没有或格式损坏时为 null。
MindMapNodeImage? mindMapImageOf(MindMapNode node) =>
    MindMapNodeImage.tryDecode(node.image);

/// 按先序列出导图里全部带图片的节点与其图片。
List<({String nodeId, MindMapNodeImage image})> mindMapImageEntries(
  MindMapDocument document,
) {
  final out = <({String nodeId, MindMapNodeImage image})>[];
  void visit(MindMapNode node) {
    if (mindMapImageOf(node) case final image?) {
      out.add((nodeId: node.id, image: image));
    }
    for (final child in node.children) {
      visit(child);
    }
  }

  visit(document.root);
  return out;
}

/// 按先序列出导图里全部节点的图片路径（保留重复项，顺序与节点先序一致）。
List<String> mindMapImagePaths(MindMapDocument document) => <String>[
  for (final entry in mindMapImageEntries(document)) entry.image.url,
];

/// 同步改写或清除导图里各节点的图片路径：[transform] 返回新路径时原地替换
/// `url`（保留宽高与未知键），返回 null 时清空该节点的 `image` 字段。全部未
/// 变化时返回 null，避免无谓写回。
MindMapDocument? rewriteMindMapImagePaths(
  MindMapDocument document,
  String? Function(String path) transform,
) {
  var changed = false;
  MindMapNode visit(MindMapNode node) {
    var nextNode = node;
    if (mindMapImageOf(node) case final image?) {
      final target = transform(image.url);
      if (target == null) {
        changed = true;
        nextNode = nextNode.copyWith(image: null);
      } else if (target != image.url) {
        changed = true;
        nextNode = nextNode.copyWith(
          image: image.copyWith(url: target).toJson(),
        );
      }
    }
    if (nextNode.children.isNotEmpty) {
      var childrenChanged = false;
      final children = <MindMapNode>[];
      for (final child in nextNode.children) {
        final nextChild = visit(child);
        if (!identical(nextChild, child)) childrenChanged = true;
        children.add(nextChild);
      }
      if (childrenChanged) {
        changed = true;
        nextNode = nextNode.copyWith(children: children);
      }
    }
    return nextNode;
  }

  final nextRoot = visit(document.root);
  return changed ? document.copyWith(root: nextRoot) : null;
}

/// 异步改写导图里各节点的图片路径（供备份恢复、数据目录迁移、存储管理
/// 压缩与去重合并、HEIC 修复共用）。全部未变化时返回 null。
Future<MindMapDocument?> rewriteMindMapImagePathsAsync(
  MindMapDocument document,
  Future<String> Function(String path) rewrite,
) async {
  var changed = false;
  Future<MindMapNode> visit(MindMapNode node) async {
    var nextNode = node;
    if (mindMapImageOf(node) case final image?) {
      final target = await rewrite(image.url);
      if (target != image.url) {
        changed = true;
        nextNode = nextNode.copyWith(
          image: image.copyWith(url: target).toJson(),
        );
      }
    }
    if (nextNode.children.isNotEmpty) {
      var childrenChanged = false;
      final children = <MindMapNode>[];
      for (final child in nextNode.children) {
        final nextChild = await visit(child);
        if (!identical(nextChild, child)) childrenChanged = true;
        children.add(nextChild);
      }
      if (childrenChanged) {
        changed = true;
        nextNode = nextNode.copyWith(children: children);
      }
    }
    return nextNode;
  }

  final nextRoot = await visit(document.root);
  return changed ? document.copyWith(root: nextRoot) : null;
}
