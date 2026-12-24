import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 禁止在 `lib/` 下直接调用 `Scrollable.ensureVisible`：
/// Flutter 的 `Scrollable.ensureVisible` 会沿祖先链滚遍所有方向的
/// `Scrollable`（含外层横向 `PageView` / `TabBarView`），在双栏右栏、
/// 居中翻页预览或标签页里会把外层分页器横向拉偏再弹回造成抖动（#633）。
/// 统一经 `ensureVisibleAlongAxis`（`lib/ui/widgets/scroll_ensure_visible.dart`）
/// 仅滚动目标轴向上的常规滚动容器。
void main() {
  final files = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((File file) => file.path.endsWith('.dart'))
      .where((File file) => !file.path.endsWith('.g.dart'))
      .toList();

  /// 去掉整行注释后的源码，注释里说明对比原因不算违规。
  String code(File file) => file
      .readAsLinesSync()
      .where((String line) => !line.trimLeft().startsWith('//'))
      .join('\n');

  test(
    'lib sources use ensureVisibleAlongAxis instead of Scrollable.ensureVisible',
    () {
      expect(files, isNotEmpty);
      final pattern = RegExp(r'\bScrollable\.ensureVisible\s*\(');
      final offenders = <String>[
        for (final file in files)
          if (pattern.hasMatch(code(file))) file.path,
      ];
      expect(offenders, isEmpty);
    },
  );
}
