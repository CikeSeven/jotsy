import 'dart:convert';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/app_features.dart';
import 'package:node_diary/core/services/diary_typography.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:node_diary/ui/diaries/models/diary_code_block/diary_code_block_style.dart';
import 'package:node_diary/ui/diaries/providers/diary_code_block_style_provider.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_code_block_look.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_text_appearance.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_script_spans.dart';
import 'package:node_diary/ui/settings/providers/app_features_provider.dart';

import '../../../support/expressive_test_theme.dart';

/// 引用块（`quote`）的行内颜色渲染（#469）：
/// - 未自定文字色的引用正文保持 `onSurfaceVariant` 次要色；
/// - 用户设置的 `font_color`、链接色、行内代码前景色、上下标与下划线颜色
///   均不被引用块的默认色覆盖；
/// - 段落改引用 / 引用内改色与清色、只读预览、盘古之白、非法颜色值与关闭
///   日记本时的退化日记本链接等边界均正确生效。
void main() {
  const red = Color(0xFFE53935);
  const blue = Color(0xFF1E88E5);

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
    Brightness brightness = Brightness.light,
    bool readOnly = false,
    DiaryTypography typography = const DiaryTypography(),
    AppFeatures features = AppFeatures.defaults,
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
          diaryCodeBlockStyleProvider.overrideWith(_CodeStyle.new),
          appFeaturesProvider.overrideWith(() => _FixedFeatures(features)),
        ],
        child: MaterialApp(
          theme: expressiveTestTheme(brightness),
          locale: const Locale('zh'),
          localizationsDelegates: const [
            ...AppLocalizations.localizationsDelegates,
            af.AppFlowyEditorLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: DiaryEditor(
              controller: controller,
              appearance: DiaryTextAppearance(typography: typography),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  TextStyle styleOf(WidgetTester tester, String text) {
    TextStyle? found;
    for (final widget in tester.widgetList<RichText>(find.byType(RichText))) {
      widget.text.visitChildren((span) {
        if (span is! TextSpan || span.text != text) return true;
        found = span.style;
        return false;
      });
      if (found != null) return found!;
    }
    throw StateError('no span "$text"');
  }

  List<Color?> colorsInRichText(WidgetTester tester, String plain) {
    for (final widget in tester.widgetList<RichText>(find.byType(RichText))) {
      if (widget.text.toPlainText(includePlaceholders: false) != plain) {
        continue;
      }
      final out = <Color?>[];
      widget.text.visitChildren((span) {
        if (span is TextSpan && span.text != null && span.text!.isNotEmpty) {
          out.add(span.style?.color);
        }
        return true;
      });
      return out;
    }
    throw StateError('no rich text "$plain"');
  }

  for (final brightness in Brightness.values) {
    testWidgets(
      'quotes keep explicit inline colors while defaulting plain runs to '
      'onSurfaceVariant in ${brightness.name}',
      (tester) async {
        await pump(
          tester,
          [
            block('quote', [
              run('默认'),
              run('红字', {'font_color': '#FFE53935', 'underline': true}),
              run('蓝删', {'font_color': '#FF1E88E5', 'strikethrough': true}),
              run('网址', {'href': 'https://example.com'}),
              run('红链', {
                'href': 'https://example.com',
                'font_color': '#FFE53935',
              }),
              run('code', {'code': true}),
              run('redCode', {'code': true, 'font_color': '#FFE53935'}),
              run('1', {'script': 'super'}),
              run('2', {'script': 'super', 'font_color': '#FFE53935'}),
            ]),
          ],
          brightness: brightness,
          readOnly: true,
        );
        final editorContext = tester.element(find.byType(DiaryEditor));
        final colors = Theme.of(editorContext).colorScheme;
        final codeLook = DiaryCodeBlockLook.resolve(
          editorContext,
          style: DiaryCodeBlockStyle.defaults,
          appearance: const DiaryTextAppearance(typography: DiaryTypography()),
        );

        expect(styleOf(tester, '默认').color, colors.onSurfaceVariant);

        final redRun = styleOf(tester, '红字');
        expect(redRun.color, red);
        expect(redRun.decorationColor, red);

        final blueRun = styleOf(tester, '蓝删');
        expect(blueRun.color, blue);
        expect(blueRun.decorationColor, blue);

        expect(styleOf(tester, '网址').color, colors.primary);
        expect(styleOf(tester, '红链').color, red);
        expect(
          styleOf(tester, 'code').color,
          codeLook.inlinePalette.inlineForeground,
        );
        expect(styleOf(tester, 'redCode').color, red);

        final glyphs = {
          for (final glyph in tester.widgetList<DiaryScriptGlyph>(
            find.byType(DiaryScriptGlyph),
          ))
            glyph.glyph: glyph.style,
        };
        expect(glyphs['1']?.color, colors.onSurfaceVariant);
        expect(glyphs['2']?.color, red);
      },
    );
  }

  testWidgets(
    'converting colored text into a quote and editing quote color updates ink',
    (tester) async {
      final controller = await pump(tester, [
        block('paragraph', [
          run('红段', {'font_color': '#FFE53935'}),
          run('普通'),
        ]),
      ]);
      final colors = Theme.of(
        tester.element(find.byType(DiaryEditor)),
      ).colorScheme;

      controller.select(
        af.Selection.single(path: [0], startOffset: 0, endOffset: 4),
      );
      controller.setBlockType('quote');
      await tester.pumpAndSettle();

      expect(styleOf(tester, '红段').color, red);
      expect(styleOf(tester, '普通').color, colors.onSurfaceVariant);

      // 引用内清除文字色应回到次要色，重新设色应立即生效。
      controller.select(
        af.Selection.single(path: [0], startOffset: 0, endOffset: 2),
      );
      controller.format('font_color', null);
      await tester.pumpAndSettle();
      expect(
        colorsInRichText(tester, '红段普通'),
        everyElement(colors.onSurfaceVariant),
      );

      controller.select(
        af.Selection.single(path: [0], startOffset: 2, endOffset: 4),
      );
      controller.format('font_color', '#FF1E88E5');
      await tester.pumpAndSettle();
      expect(styleOf(tester, '红段').color, colors.onSurfaceVariant);
      expect(styleOf(tester, '普通').color, blue);
    },
  );

  testWidgets(
    'invalid font_color and disabled notebook links fall back to quote ink',
    (tester) async {
      await pump(tester, [
        block('quote', [
          run('非法色', {'font_color': 'not-a-color'}),
          run('空色', {'font_color': ''}),
          run('日记本', {'href': 'jotsy://notebook/7'}),
          run('彩色本', {'href': 'jotsy://notebook/7', 'font_color': '#FFE53935'}),
          run('坏色本', {
            'href': 'jotsy://notebook/7',
            'font_color': 'not-a-color',
          }),
        ]),
      ], features: AppFeatures.defaults.copyWith(notebooks: false));
      final colors = Theme.of(
        tester.element(find.byType(DiaryEditor)),
      ).colorScheme;

      expect(styleOf(tester, '非法色').color, colors.onSurfaceVariant);
      expect(styleOf(tester, '空色').color, colors.onSurfaceVariant);
      expect(styleOf(tester, '日记本').color, colors.onSurfaceVariant);
      expect(styleOf(tester, '彩色本').color, red);
      expect(styleOf(tester, '坏色本').color, colors.onSurfaceVariant);
    },
  );

  testWidgets('pangu spacing preserves quote default and custom colors', (
    tester,
  ) async {
    await pump(tester, [
      block('quote', [
        run('默认abc'),
        run('红色xyz', {'font_color': '#FFE53935'}),
      ]),
    ], typography: const DiaryTypography(panguSpacing: true));
    final colors = Theme.of(
      tester.element(find.byType(DiaryEditor)),
    ).colorScheme;

    final spanColors = colorsInRichText(tester, '默认abc红色xyz');
    expect(spanColors.length, greaterThan(2));
    expect(spanColors, contains(colors.onSurfaceVariant));
    expect(spanColors, contains(red));
    expect(spanColors.toSet(), {colors.onSurfaceVariant, red});
  });
}

class _CodeStyle extends DiaryCodeBlockStyleNotifier {
  @override
  DiaryCodeBlockStyle build() => DiaryCodeBlockStyle.defaults;
}

class _FixedFeatures extends AppFeaturesNotifier {
  _FixedFeatures(this.features);

  final AppFeatures features;

  @override
  AppFeatures build() => features;
}
