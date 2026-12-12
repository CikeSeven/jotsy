import 'package:flutter/foundation.dart';

/// 直接编辑时按列表顺序相邻的一篇（#539）：日记 id 与标题（还不知道时为
/// null，卡片只写“上一篇 / 下一篇”）。
@immutable
class DiaryEditNeighbor {
  const DiaryEditNeighbor({required this.diaryId, this.title});

  final String diaryId;
  final String? title;

  @override
  bool operator ==(Object other) =>
      other is DiaryEditNeighbor &&
      other.diaryId == diaryId &&
      other.title == title;

  @override
  int get hashCode => Object.hash(diaryId, title);
}

/// 交给编辑页的上一篇 / 下一篇与换篇入口（由 `DiaryEditSequencePage` 给出）。
/// 编辑页在正文末尾按预览页样式的“正文末尾显示上一篇 / 下一篇”开关画卡片；
/// 点按时先像返回一样收尾（补存，手动保存有未保存的修改时先问），能离开才
/// 调 [onOpen]，宿主据此换成那一篇。按值比较，宿主重建时编辑页不必跟着重建。
@immutable
class DiaryEditNeighbors {
  const DiaryEditNeighbors({this.previous, this.next, required this.onOpen});

  final DiaryEditNeighbor? previous;
  final DiaryEditNeighbor? next;
  final ValueChanged<String> onOpen;

  bool get isEmpty => previous == null && next == null;

  @override
  bool operator ==(Object other) =>
      other is DiaryEditNeighbors &&
      other.previous == previous &&
      other.next == next &&
      other.onOpen == onOpen;

  @override
  int get hashCode => Object.hash(previous, next, onOpen);
}

/// 直接编辑换篇期间此刻打开的是哪一篇、打开过哪些（入口在路由结束后据此
/// 知道删掉的是哪一篇、要刷新哪些详情）。普通可变对象：只在宿主换篇时写。
class DiaryEditSequenceTracker {
  DiaryEditSequenceTracker(String initialId)
    : _currentId = initialId,
      _visited = <String>{initialId};

  String _currentId;
  final Set<String> _visited;

  String get currentId => _currentId;
  Set<String> get visited => Set<String>.unmodifiable(_visited);

  void moveTo(String diaryId) {
    _currentId = diaryId;
    _visited.add(diaryId);
  }
}
