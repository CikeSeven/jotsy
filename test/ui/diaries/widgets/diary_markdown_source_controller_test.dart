import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/ui/diaries/widgets/diary_markdown_source/diary_markdown_source_controller.dart';

import '../../../support/expressive_test_theme.dart';

void main() {
  const sampleMarkdown = '''# Heading One
Plain **bold** and *italic* and ~~strike~~ and `inline` and ``a`b``
Compat __uBold__ and _uItalic_ and ==mark== with snake_case_var and ____
- [ ] Task item
1. Numbered [link](https://example.com)
> Quoted text {align=center}
> [!WARNING] 💡 Alert body
▾ Open toggle
▸ Collapsed toggle
<details><summary>HTML toggle</summary></details>
![Photo 1](media/photo_1.jpg)
[Audio 1: Clip](media/clip.m4a)
![](https://example.com/new.png)
| `a \\| b` | B |
| --- | --- |
| 1 | 2 |
```dart
final x = 1;
```
---''';

  for (final brightness in Brightness.values) {
    testWidgets(
      'preserves exact 1:1 text offsets across all Markdown constructs '
      '(${brightness.name})',
      (tester) async {
        final controller = DiaryMarkdownSourceController(
          text: sampleMarkdown,
          embedMarks: const <String>{
            '![Photo 1](media/photo_1.jpg)',
            '[Audio 1: Clip](media/clip.m4a)',
          },
        );
        addTearDown(controller.dispose);

        late TextSpan built;
        await tester.pumpWidget(
          MaterialApp(
            theme: expressiveTestTheme(brightness),
            home: Builder(
              builder: (context) {
                built = controller.buildTextSpan(
                  context: context,
                  style: Theme.of(context).textTheme.bodyMedium,
                  withComposing: true,
                );
                return const SizedBox.shrink();
              },
            ),
          ),
        );

        expect(built.toPlainText(), sampleMarkdown);
        expect(built.children, isNotEmpty);

        final spans = built.children!.whereType<TextSpan>().toList();

        // 确认媒体标记获得了突出底色。
        final photoSpan = spans.firstWhere(
          (span) => span.text == '![Photo 1](media/photo_1.jpg)',
        );
        expect(photoSpan.style?.backgroundColor, isNotNull);
        expect(photoSpan.style?.fontWeight, FontWeight.w600);

        final audioSpan = spans.firstWhere(
          (span) => span.text == '[Audio 1: Clip](media/clip.m4a)',
        );
        expect(audioSpan.style?.backgroundColor, isNotNull);

        // 确认 GitHub Alert 类型标签与折叠前缀获得主色强调。
        final alertSpan = spans.firstWhere((span) => span.text == '[!WARNING]');
        expect(alertSpan.style?.fontWeight, FontWeight.w600);

        final toggleSpan = spans.firstWhere((span) => span.text == '▾');
        expect(toggleSpan.style?.fontWeight, FontWeight.w600);

        // 确认多反引号代码、==高亮==、__粗体__ 与 _斜体_ 着色正确，且不误伤 snake_case。
        final multiCodeSpan = spans.firstWhere(
          (span) => span.text == '``a`b``',
        );
        expect(multiCodeSpan.style?.backgroundColor, isNotNull);

        final highlightSpan = spans.firstWhere((span) => span.text == 'mark');
        expect(highlightSpan.style?.backgroundColor, isNotNull);

        final uBoldSpan = spans.firstWhere((span) => span.text == 'uBold');
        expect(uBoldSpan.style?.fontWeight, FontWeight.w700);

        final uItalicSpan = spans.firstWhere((span) => span.text == 'uItalic');
        expect(uItalicSpan.style?.fontStyle, FontStyle.italic);

        expect(
          spans.any((span) => (span.text ?? '').contains('snake_case_var')),
          isTrue,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'keeps 1:1 text offsets while IME composing underline is active',
    (tester) async {
      const text = '你好 **世界** ==高亮== 测试';
      final controller = DiaryMarkdownSourceController()
        ..value = const TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: 6),
          composing: TextRange(start: 3, end: 8),
        );
      addTearDown(controller.dispose);

      late TextSpan built;
      await tester.pumpWidget(
        MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          home: Builder(
            builder: (context) {
              built = controller.buildTextSpan(
                context: context,
                style: Theme.of(context).textTheme.bodyMedium,
                withComposing: true,
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(built.toPlainText(), text);
      expect(
        built.children!.whereType<TextSpan>().any(
          (span) => span.style?.decoration == TextDecoration.underline,
        ),
        isTrue,
      );
    },
  );

  testWidgets(
    'does not treat line-leading multi-backtick inline code as a code fence',
    (tester) async {
      const text = '```a``b``` tail\n# Heading After';
      final controller = DiaryMarkdownSourceController(text: text);
      addTearDown(controller.dispose);

      late TextSpan built;
      await tester.pumpWidget(
        MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          home: Builder(
            builder: (context) {
              built = controller.buildTextSpan(
                context: context,
                style: Theme.of(context).textTheme.bodyMedium,
                withComposing: false,
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(built.toPlainText(), text);
      final spans = built.children!.whereType<TextSpan>().toList();
      final codeSpan = spans.firstWhere((span) => span.text == '```a``b```');
      expect(codeSpan.style?.backgroundColor, isNotNull);
      // 下一行标题必须按标题高亮，不能被误判为代码块内容。
      final headingSpan = spans.firstWhere(
        (span) => span.text == 'Heading After',
      );
      expect(headingSpan.style?.fontWeight, FontWeight.w700);
      expect(headingSpan.style?.backgroundColor, isNull);
    },
  );

  testWidgets(
    'skips long runs of = and ~ (including failing tilde fence lines) in linear time',
    (tester) async {
      final text = '${'~' * 19000} lang extra\n# Next';
      expect(text.length, lessThan(kDiarySourceHighlightMaxLength));
      final controller = DiaryMarkdownSourceController(text: text);
      addTearDown(controller.dispose);

      late TextSpan built;
      final watch = Stopwatch();
      await tester.pumpWidget(
        MaterialApp(
          theme: expressiveTestTheme(Brightness.dark),
          home: Builder(
            builder: (context) {
              watch.start();
              built = controller.buildTextSpan(
                context: context,
                style: Theme.of(context).textTheme.bodyMedium,
                withComposing: false,
              );
              watch.stop();
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(built.toPlainText(), text);
      expect(watch.elapsedMilliseconds, lessThan(100));
      final spans = built.children!.whereType<TextSpan>().toList();
      final nextHeading = spans.firstWhere((span) => span.text == 'Next');
      expect(nextHeading.style?.fontWeight, FontWeight.w700);
      expect(nextHeading.style?.backgroundColor, isNull);

      // 同时覆盖长串 `=` 与 `~` 行内扫描不退化。
      final equalsText = '${'=' * 10000}\n${'~' * 9900}';
      controller.text = equalsText;
      watch
        ..reset()
        ..start();
      await tester.pumpWidget(
        MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          home: Builder(
            builder: (context) {
              built = controller.buildTextSpan(
                context: context,
                style: Theme.of(context).textTheme.bodyMedium,
                withComposing: false,
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      watch.stop();
      expect(built.toPlainText(), equalsText);
      expect(watch.elapsedMilliseconds, lessThan(100));
    },
  );

  testWidgets('skips syntax highlighting for very long documents', (
    tester,
  ) async {
    final huge = '${'# Heading\n' * 2500}end';
    expect(huge.length, greaterThan(kDiarySourceHighlightMaxLength));
    final controller = DiaryMarkdownSourceController(text: huge);
    addTearDown(controller.dispose);

    late TextSpan built;
    await tester.pumpWidget(
      MaterialApp(
        theme: expressiveTestTheme(Brightness.dark),
        home: Builder(
          builder: (context) {
            built = controller.buildTextSpan(
              context: context,
              style: Theme.of(context).textTheme.bodyMedium,
              withComposing: false,
            );
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    expect(built.toPlainText(), huge);
    expect(built.children, isNull);
  });
}
