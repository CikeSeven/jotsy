import 'package:appflowy_editor/appflowy_editor.dart' as af;

/// 基于父节点 `children` 快照列表的 O(1) 节点下标与路径缓存。
///
/// 为什么：上游 `af.Node.path` 每次调用都执行 `parent.children.indexOf(this)`
/// （O(N) 线性扫描），在几千块的长文档里于选区、渲染与目录计算中反复触发会
/// 放大成 O(N²)。而上游 `af.Node.children` 返回的是定长缓存列表，只要该父节点
/// 发生任意子块增删就会置空并生成新列表实例；因此以该列表实例为键挂接
/// [Expando] 索引表可实现自动失效、零内存泄漏且严格一致的 O(1) 查询。
final Expando<Map<af.Node, int>> _childIndexByList = Expando<Map<af.Node, int>>(
  'diary_node_child_index',
);

/// 返回 [node] 在其父节点 `children` 中的下标；无父节点或已摘除时返回 -1。
int fastIndexInParent(af.Node node) {
  final parent = node.parent;
  if (parent == null) return -1;
  final siblings = parent.children;
  var map = _childIndexByList[siblings];
  if (map == null) {
    map = Map<af.Node, int>.identity();
    for (var i = 0; i < siblings.length; i++) {
      map[siblings[i]] = i;
    }
    _childIndexByList[siblings] = map;
  }
  return map[node] ?? -1;
}

/// 等价于 `node.path`，但单次查询为 O(深度) 而非 O(兄弟数)。
af.Path fastNodePath(af.Node node) {
  final parent = node.parent;
  if (parent == null) return const <int>[];
  final grandParent = parent.parent;
  if (grandParent == null) {
    // 95% 以上为顶层块：零中间数组分配，直接返回单元素路径。
    return <int>[fastIndexInParent(node)];
  }
  final reversed = <int>[];
  af.Node? current = node;
  while (current != null && current.parent != null) {
    reversed.add(fastIndexInParent(current));
    current = current.parent;
  }
  if (reversed.length <= 1) return reversed;
  return reversed.reversed.toList(growable: false);
}

/// 返回 [node] 所属顶层块（page 直接子节点）的下标；不在树中时返回 -1。
int fastTopLevelIndex(af.Node node) {
  af.Node current = node;
  while (current.parent != null && current.parent!.parent != null) {
    current = current.parent!;
  }
  if (current.parent == null) return -1;
  return fastIndexInParent(current);
}
