import 'dart:convert';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/diary_typography.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:node_diary/ui/diaries/models/diary_code_block/diary_code_block_style.dart';
import 'package:node_diary/ui/diaries/providers/diary_code_block_style_provider.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_text_appearance.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_find_highlight.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_script_spans.dart';

import '../../../support/expressive_test_theme.dart';

/// 查找高亮改的是匹配那几个字的文字样式（与搜索结果卡片同一种标法）：
/// 片段按匹配切开、文字与码元不变；跨行内格式（加粗、链接、行内代码）的
/// 匹配逐段标出，链接色同样被高亮盖过；相邻的非当前匹配合成一段；当前
/// 那一处换成更深的样式；字色归块管的已勾选待办与代码块改衬半透明主色，
/// 引用照常走标准高亮并保留未命中文字的颜色；关掉查找后恢复原样。
void main() {
  Map<String, Object?> block(
    String type,
    List<Map<String, Object?>> delta, {
    Map<String, Object?> data = const {},
  }) => {
    'type': type,
    'data': {'delta': delta, ...data},
  };

  Map<String, Object?> run(String text, [Map<String, Object?>? attributes]) => {
    'insert': text,
    if (attributes != null) 'attributes': attributes,
  };

  Future<DiaryEditorController> pump(
    WidgetTester tester,
    List<Map<String, Object?>> blocks, {
    bool readOnly = true,
  }) async {
    final controller = DiaryEditorController.fromContent(
      jsonEncode({
        'document': {'type': 'page', 'children': blocks},
      }),
      readOnly: readOnly,
    );
    addTearDown(controller.dispose);
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          diaryCodeBlockStyleProvider.overrideWith(() => _CodeStyle()),
        ],
        child: MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          locale: const Locale('zh'),
          localizationsDelegates: const [
            ...AppLocalizations.localizationsDelegates,
            af.AppFlowyEditorLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: DiaryEditor(
              controller: controller,
              appearance: const DiaryTextAppearance(
                typography: DiaryTypography(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  /// 文字恰为 [plain] 的那个文字块的整段片段。
  InlineSpan spanOf(WidgetTester tester, String plain) {
    for (final element
        in find
            .descendant(
              of: find.byType(DiaryEditor),
              matching: find.byType(RichText),
            )
            .evaluate()) {
      final text = (element.widget as RichText).text;
      if (text.toPlainText(includePlaceholders: false) == plain) return text;
    }
    throw StateError('no rich text for "$plain"');
  }

  /// [span] 里自带文字、底色为 [background] 的片段。
  List<String> withBackground(InlineSpan span, Color? background) {
    final out = <String>[];
    span.visitChildren((child) {
      if (child is TextSpan &&
          child.text != null &&
          child.style?.backgroundColor == background) {
        out.add(child.text!);
      }
      return true;
    });
    return out;
  }

  DiaryFindHighlightStyles stylesOf(WidgetTester tester) =>
      DiaryFindHighlightStyles.of(
        Theme.of(tester.element(find.byType(DiaryEditor))).colorScheme,
      );

  testWidgets('matches across formats keep the text and take the style', (
    tester,
  ) async {
    const plain = 'see the link and code now';
    final controller = await pump(tester, [
      block('paragraph', [
        run('see '),
        run('the', {'bold': true}),
        run(' '),
        run('link', {'href': 'https://example.com'}),
        run(' and '),
        run('code', {'code': true}),
        run(' now'),
      ]),
    ]);
    final styles = stylesOf(tester);
    controller.find.open(text: 'link and code');
    await tester.pumpAndSettle();

    final span = spanOf(tester, plain);
    // 文字与码元不变（光标、选区的偏移照旧对应文档）。
    expect(span.toPlainText(), plain);
    // 当前那一处跨三个行内片段：逐段标出，链接色与行内代码的底色都被盖过。
    expect(withBackground(span, styles.current.backgroundColor), [
      'link',
      ' and ',
      'code',
    ]);
    span.visitChildren((child) {
      if (child is TextSpan &&
          child.text != null &&
          child.style?.backgroundColor == styles.current.backgroundColor) {
        expect(child.style?.color, styles.current.color);
        expect(child.style?.fontWeight, FontWeight.w600);
      }
      return true;
    });

    // 加粗的匹配保持原来更粗的字重。
    controller.find.setOptions(regex: true);
    controller.find.setText('the');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    final bold = spanOf(tester, plain);
    final weights = <FontWeight?>[];
    bold.visitChildren((child) {
      if (child is TextSpan && child.text == 'the') {
        weights.add(child.style?.fontWeight);
      }
      return true;
    });
    expect(weights, [FontWeight.w700]);

    // 关掉查找：没有任何片段带高亮底色。
    controller.find.close();
    await tester.pumpAndSettle();
    final closed = spanOf(tester, plain);
    expect(withBackground(closed, styles.current.backgroundColor), isEmpty);
    expect(withBackground(closed, styles.match.backgroundColor), isEmpty);
  });

  testWidgets('adjacent matches merge and the current one is marked apart', (
    tester,
  ) async {
    final controller = await pump(tester, [
      block('paragraph', [run('aaaa b aa')]),
    ]);
    final styles = stylesOf(tester);
    controller.find.open(text: 'a');
    await tester.pumpAndSettle();
    final span = spanOf(tester, 'aaaa b aa');
    // 第一处是当前；其后紧挨着的三处合成一段，后面两处同样合成一段。
    expect(withBackground(span, styles.current.backgroundColor), ['a']);
    expect(withBackground(span, styles.match.backgroundColor), ['aaa', 'aa']);

    controller.find.next();
    await tester.pumpAndSettle();
    final moved = spanOf(tester, 'aaaa b aa');
    expect(withBackground(moved, styles.current.backgroundColor), ['a']);
    expect(withBackground(moved, styles.match.backgroundColor), [
      'a',
      'aa',
      'aa',
    ]);
  });

  testWidgets('blocks that own their ink get a tint and quotes take standard '
      'highlight', (tester) async {
    const red = Color(0xFFE53935);
    final controller = await pump(tester, [
      block('code', [run('final value = 42;')], data: {'language': 'dart'}),
      block('todo_list', [run('done value')], data: {'checked': true}),
      block('quote', [
        run('a quoted '),
        run('value', {'font_color': '#FFE53935'}),
        run(' here'),
      ]),
      block('paragraph', [run('plain value')]),
    ]);
    final colors = Theme.of(
      tester.element(find.byType(DiaryEditor)),
    ).colorScheme;
    final styles = stylesOf(tester);
    controller.find.open(text: 'value');
    await tester.pumpAndSettle();

    // 代码块（当前那一处）与已勾选待办：半透明主色衬底，字色仍是块自己的。
    final code = spanOf(tester, 'final value = 42;');
    expect(withBackground(code, styles.currentTint.backgroundColor), ['value']);
    expect(withBackground(code, styles.current.backgroundColor), isEmpty);
    final done = spanOf(tester, 'done value');
    expect(withBackground(done, styles.matchTint.backgroundColor), ['value']);
    final doneInk = <Color?>{};
    done.visitChildren((child) {
      if (child is TextSpan && child.text != null) {
        doneInk.add(child.style?.color);
      }
      return true;
    });
    expect(doneInk, {colors.onSurfaceVariant});

    // 引用不再由块级压色：命中处走标准高亮，未命中部分保留引用次要色。
    final quote = spanOf(tester, 'a quoted value here');
    expect(withBackground(quote, styles.match.backgroundColor), ['value']);
    final matchedInk = <Color?>[];
    final plainQuoteInk = <Color?>[];
    quote.visitChildren((child) {
      if (child is TextSpan && child.text != null) {
        if (child.text == 'value') {
          matchedInk.add(child.style?.color);
        } else {
          plainQuoteInk.add(child.style?.color);
        }
      }
      return true;
    });
    expect(matchedInk, [styles.match.color]);
    expect(plainQuoteInk, everyElement(colors.onSurfaceVariant));

    // 关闭查找后，引用内的红字恢复红色，其余仍是引用次要色。
    controller.find.close();
    await tester.pumpAndSettle();
    final closedQuote = spanOf(tester, 'a quoted value here');
    final restored = <String, Color?>{};
    closedQuote.visitChildren((child) {
      if (child is TextSpan && child.text != null) {
        restored[child.text!] = child.style?.color;
      }
      return true;
    });
    expect(restored['value'], red);
    expect(restored['a quoted '], colors.onSurfaceVariant);

    // 普通段落照常是搜索页的样式。
    controller.find.open(text: 'value');
    await tester.pumpAndSettle();
    final plain = spanOf(tester, 'plain value');
    expect(withBackground(plain, styles.match.backgroundColor), ['value']);
  });

  testWidgets(
    'quote superscript match uses highlight ink instead of quote ink',
    (tester) async {
      final controller = await pump(tester, [
        block('quote', [
          run('q'),
          run('x', {'script': 'super'}),
        ]),
      ]);
      final styles = stylesOf(tester);
      controller.find.open(text: 'x');
      await tester.pumpAndSettle();

      final glyph = tester.widget<DiaryScriptGlyph>(
        find.byType(DiaryScriptGlyph),
      );
      expect(glyph.style.color, styles.current.color);
      expect(glyph.style.backgroundColor, styles.current.backgroundColor);
    },
  );
}

class _CodeStyle extends DiaryCodeBlockStyleNotifier {
  @override
  DiaryCodeBlockStyle build() => DiaryCodeBlockStyle.defaults;
}
