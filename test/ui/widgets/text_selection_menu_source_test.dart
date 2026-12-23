import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'text_selection_menu/text_selection_source_scanner.dart';

/// 文字选区菜单（长按选字 / 桌面右键的复制、粘贴菜单）只经
/// `lib/ui/widgets/text_selection_menu/`：
///
/// - 输入框（`TextField` / `TextFormField` / `SelectableText` /
///   `SearchBar`）一律传 `contextMenuBuilder: appTextContextMenuBuilder`，
///   漏传就会冒出系统默认的实色工具栏，与其余输入框不一致。
/// - SDK 的文字工具栏组件只在该目录里用（例如取按钮文字）。
///
/// 检查在“去掉注释与字符串内容”的源码上进行，注释或文案里提到这些类名
/// 不算违规；构造调用按括号配对取出完整参数，再找 `contextMenuBuilder:`，
/// 并跳过 Dart 3 模式位置里的对象模式（如 `switch` 表达式的 `TextField()`）。
void main() {
  const componentDir = 'lib/ui/widgets/text_selection_menu/';
  final files = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((File file) => file.path.endsWith('.dart'))
      .where((File file) => !file.path.endsWith('.g.dart'))
      .where((File file) => !_normalized(file).startsWith('lib/l10n/'))
      .toList();

  test('text inputs pass the shared contextMenuBuilder', () {
    expect(files, isNotEmpty);
    final offenders = <String>[];
    var calls = 0;
    for (final file in files) {
      final result = findMissingContextMenuBuilders(
        file.readAsStringSync(),
        _normalized(file),
      );
      calls += result.calls;
      offenders.addAll(result.offenders);
    }
    expect(calls, greaterThan(0));
    expect(offenders, isEmpty);
  });

  test(
    'scanner ignores Dart 3 object patterns but still catches real calls',
    () {
      const snippet = '''
final class GuardedBox {
  bool isPlain(Object? child) => switch (child) {
    Text() ||
    TextField() ||
    Padding(child: TextField()) => true,
    _ => false,
  };

  Object? buildFromSwitch(int mode, Object? widget, List<Object?> items) {
    if (widget case TextField()) {
      final TextField(:controller) = widget;
      for (final TextField(:readOnly) in items) {
        assert(controller != null || readOnly != null);
      }
    }
    switch (widget) {
      case TextField(readOnly: true):
        break;
      case final Object x:
        map[TextField()] = x;
      default:
        return TextFormField();
    }
    return switch (mode) {
      0 => TextField(contextMenuBuilder: appTextContextMenuBuilder),
      1 => Foo<String, int>(child: TextField()),
      2 => a < b,
      > 0 => SearchBar(),
      _ when check(SelectableText('x')) => TextField(),
      _ => null,
    };
  }
}
''';
      final result = findMissingContextMenuBuilders(snippet, 'sample.dart');
      expect(result.calls, 7);
      expect(result.offenders, [
        'sample.dart:20 TextField without contextMenuBuilder',
        'sample.dart:22 TextFormField without contextMenuBuilder',
        'sample.dart:26 TextField without contextMenuBuilder',
        'sample.dart:28 SearchBar without contextMenuBuilder',
        'sample.dart:29 SelectableText without contextMenuBuilder',
        'sample.dart:29 TextField without contextMenuBuilder',
      ]);
    },
  );

  test('SDK text selection toolbars only appear in text_selection_menu', () {
    // 整词匹配：`TextSelectionToolbarAnchors` 等后面接着字母的名字不算。
    final forbidden = RegExp(
      r'(?<![A-Za-z0-9_$])'
      r'(AdaptiveTextSelectionToolbar|DesktopTextSelectionToolbar|'
      r'CupertinoAdaptiveTextSelectionToolbar|CupertinoTextSelectionToolbar|'
      r'TextSelectionToolbar)'
      r'(?![A-Za-z0-9_$])',
    );
    final offenders = <String>[];
    for (final file in files) {
      if (_normalized(file).startsWith(componentDir)) continue;
      final source = file.readAsStringSync();
      final code = maskDartCommentsAndStrings(source);
      for (final match in forbidden.allMatches(code)) {
        offenders.add(
          '${_normalized(file)}:${lineOfOffset(source, match.start)} '
          'uses ${match.group(1)}',
        );
      }
    }
    expect(offenders, isEmpty);
  });
}

String _normalized(File file) => file.path.replaceAll(r'\', '/');
