import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 底部面板、对话框和单日 / 时刻选择只经 `lib/ui/widgets/app_modal/` 打开，
/// 不绕开材质和平台门控。双日期区间保留原控件。
void main() {
  const componentDir = 'lib/ui/widgets/app_modal/';
  final forbidden = <String, RegExp>{
    // showAppModalBottomSheet / showAppDialog 前面带字母，不匹配。
    'showModalBottomSheet': RegExp(
      r'(?<![A-Za-z_])showModalBottomSheet\s*[<(]',
    ),
    'showDialog': RegExp(r'(?<![A-Za-z_])showDialog\s*[<(]'),
    'showDatePicker': RegExp(r'(?<![A-Za-z_])showDatePicker\s*[<(]'),
    'showTimePicker': RegExp(r'(?<![A-Za-z_])showTimePicker\s*[<(]'),
  };
  final files = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((File file) => file.path.endsWith('.dart'))
      .where((File file) => !file.path.endsWith('.g.dart'))
      .where(
        (File file) =>
            !file.path.replaceAll(r'\', '/').startsWith(componentDir),
      )
      .toList();

  test('sheets and dialogs outside app_modal use the unified entries', () {
    expect(files, isNotEmpty);
    final offenders = <String>[];
    for (final file in files) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        // 注释里提到 SDK 函数名不算违规。
        if (line.trimLeft().startsWith('//')) continue;
        for (final entry in forbidden.entries) {
          if (entry.value.hasMatch(line)) {
            offenders.add('${file.path}:${i + 1} uses ${entry.key}');
          }
        }
      }
    }
    expect(offenders, isEmpty);
  });
}
