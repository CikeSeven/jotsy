import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/ui/diaries/widgets/diary_markdown_source/diary_markdown_source_controller.dart';

import '../../../support/expressive_test_theme.dart';

void main() {
  const sampleMarkdown = '''# Heading One
Plain **bold** and *italic* and ~~strike~~ and `inline`
- [ ] Task item
1. Numbered [link](https://example.com)
> Quoted text {align=center}
[Photo 1]
<callout icon="💡" tone="yellow">Note</callout>
| A | B |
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
          embedMarks: const <String>{'[Photo 1]'},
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

        // 确认媒体标记获得了突出底色。
        final markSpan = built.children!.whereType<TextSpan>().firstWhere(
          (span) => span.text == '[Photo 1]',
        );
        expect(markSpan.style?.backgroundColor, isNotNull);
        expect(markSpan.style?.fontWeight, FontWeight.w600);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'keeps 1:1 text offsets while IME composing underline is active',
    (tester) async {
      const text = '你好 **世界** 测试';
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
