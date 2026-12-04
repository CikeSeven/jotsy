import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/diary_typography.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:node_diary/ui/diaries/models/diary_code_block/diary_code_block_style.dart';
import 'package:node_diary/ui/diaries/providers/diary_code_block_style_provider.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_text_appearance.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_script_spans.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_text_background.dart';

import '../../../support/expressive_test_theme.dart';

/// 正文文字背景色的统一 PDF 风格绘制回归测试：
/// - 前半部分在默认测试字体（Ahem 精确方块）下逐像素验证行高一致性、缩进、
///   上下标、多色紧邻、混排字号、软换行、动态改色、视口缩放与全块类型；
/// - 后半部分加载内置真实中文字体 `HarmonyOSSansSC`（会进入全局字体缓存，
///   放在末尾以免影响前面的 Ahem 像素断言），验证单行缩进不骤然收紧、多行
///   首/中/末行等高以及极限行距 1.0 无半透明叠深。
void main() {
  // 行距放大到 2 倍：若仍走 Skia 带行距背景，首行偏上、末行偏下与快路径差异会
  // 立刻暴露。
  const indented = DiaryTextAppearance(
    typography: DiaryTypography(firstLineIndent: 2, lineHeight: 2),
  );
  const flush = DiaryTextAppearance(typography: DiaryTypography(lineHeight: 2));

  Map<String, Object?> paragraph(
    List<Map<String, Object?>> delta, {
    Map<String, Object?> data = const {},
  }) => {
    'type': 'paragraph',
    'data': {'delta': delta, ...data},
  };

  Map<String, Object?> highlighted(String text, {String bg = '#FFFF0000'}) => {
    'insert': text,
    'attributes': {'bg_color': bg},
  };

  Map<String, Object?> plain(String text) => {'insert': text};

  // 半透明高亮（叠两次会变深）+ 透明文字（像素扫描只看得到纯背景）。
  const tint = '#80FF0000';
  const clear = '#00000000';
  Map<String, Object?> tinted(
    String text, {
    String? script,
    String? size,
    String bg = tint,
  }) => {
    'insert': text,
    'attributes': {
      'bg_color': bg,
      'font_color': clear,
      'script': ?script,
      'size': ?size,
    },
  };
  Map<String, Object?> hidden(String text) => {
    'insert': text,
    'attributes': {'font_color': clear},
  };

  final boundaryKey = GlobalKey();
  var harmonyLoaded = false;

  Future<void> ensureHarmonyFont(WidgetTester tester) async {
    if (harmonyLoaded) return;
    await tester.runAsync(() async {
      final loader = FontLoader('HarmonyOSSansSC');
      final regular = await File(
        'assets/fonts/harmonyos_sans_sc/HarmonyOS_Sans_SC_Regular.ttf',
      ).readAsBytes();
      loader.addFont(Future.value(ByteData.sublistView(regular)));
      await loader.load();
    });
    harmonyLoaded = true;
  }

  Future<DiaryEditorController> pump(
    WidgetTester tester,
    List<Map<String, Object?>> blocks, {
    double textScale = 1,
    double width = 400,
    double height = 800,
    Brightness brightness = Brightness.light,
    DiaryTextAppearance appearance = indented,
    DiaryEditorController? existing,
  }) async {
    final controller =
        existing ??
        DiaryEditorController.fromContent(
          jsonEncode({
            'document': {'type': 'page', 'children': blocks},
          }),
        );
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          diaryCodeBlockStyleProvider.overrideWith(() => _CodeStyle()),
        ],
        child: MaterialApp(
          theme: expressiveTestTheme(brightness),
          locale: const Locale('zh'),
          localizationsDelegates: const [
            ...AppLocalizations.localizationsDelegates,
            af.AppFlowyEditorLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: RepaintBoundary(
            key: boundaryKey,
            child: Scaffold(
              body: DiaryEditor(controller: controller, appearance: appearance),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  Future<void> tearDownEditor(
    WidgetTester tester,
    DiaryEditorController controller,
  ) async {
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  }

  Future<_Shot> capture(WidgetTester tester) async {
    final boundary =
        boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = (await tester.runAsync(() => boundary.toImage()))!;
    final data = (await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    ))!;
    final shot = _Shot(image.width, image.height, data);
    image.dispose();
    return shot;
  }

  Rect firstGlyphRect(WidgetTester tester, String glyph, {int index = 0}) =>
      tester.getRect(
        find
            .byWidgetPredicate(
              (widget) =>
                  widget is RichText && widget.text.toPlainText() == glyph,
            )
            .at(index),
      );

  (_Run, _Run) firstTwoColumns(_Shot shot, Rect glyph) {
    final second = glyph.right + glyph.width / 2;
    return (
      shot.inkRun(glyph.center.dx.round(), glyph.center.dy.round()),
      shot.inkRun(second.round(), glyph.center.dy.round()),
    );
  }

  testWidgets('first, middle and last lines have identical tight PDF-like '
      'highlight height across line heights', (tester) async {
    for (final lineHeight in [1.35, 1.55, 2.0, 3.0]) {
      final controller = await pump(
        tester,
        [
          paragraph([tinted('ABCD EFGH ' * 10)]),
        ],
        width: 240,
        appearance: DiaryTextAppearance(
          typography: DiaryTypography(lineHeight: lineHeight),
        ),
      );
      final shot = await capture(tester);
      final runs = shot.allRunsInColumn(40);
      expect(
        runs.length,
        greaterThanOrEqualTo(3),
        reason: 'lh=$lineHeight should wrap into 3+ lines',
      );
      final expectedHeight = runs.first.height;
      expect(expectedHeight, 16, reason: 'lh=$lineHeight');
      for (var i = 0; i < runs.length; i++) {
        expect(
          runs[i].height,
          expectedHeight,
          reason: 'lh=$lineHeight line $i',
        );
        if (i > 0) {
          expect(
            runs[i].top - runs[i - 1].bottom,
            greaterThan(2),
            reason: 'lh=$lineHeight should keep clean gap between lines',
          );
        }
      }
      final baseColor = shot.color(40, runs.first.centerY);
      for (final run in runs) {
        for (var y = run.top; y <= run.bottom; y++) {
          expect(shot.color(40, y), baseColor, reason: 'lh=$lineHeight y=$y');
        }
      }
      await tearDownEditor(tester, controller);
    }
  });

  testWidgets('the indented first character highlights as tall as the rest '
      'of the first line of a multi-line paragraph', (tester) async {
    final controller = await pump(tester, [
      paragraph([highlighted('ABCD EFGH'), plain(' IJKL' * 30)]),
    ]);
    final shot = await capture(tester);
    final glyph = firstGlyphRect(tester, 'A');
    final (first, second) = firstTwoColumns(shot, glyph);
    expect(first, second);
    // 统一按字框绘制，不再向下拖出半个行距（8px）。
    expect(first.top, glyph.top.round());
    expect(first.bottom, glyph.bottom.round() - 1);
    await tearDownEditor(tester, controller);
  });

  testWidgets('a single-line paragraph highlights its indented first '
      'character as tall as the characters beside it', (tester) async {
    final controller = await pump(tester, [
      paragraph([highlighted('ABCD'), plain(' EF')]),
    ]);
    final shot = await capture(tester);
    final glyph = firstGlyphRect(tester, 'A');
    final (first, second) = firstTwoColumns(shot, glyph);
    expect(first, second);
    expect(first.top, glyph.top.round());
    expect(first.bottom, glyph.bottom.round() - 1);
    await tearDownEditor(tester, controller);
  });

  testWidgets('soft line breaks and empty lines paint only lines with text', (
    tester,
  ) async {
    final controller = await pump(tester, [
      paragraph([tinted('ABCD\n\nEFGH\n')]),
    ], appearance: flush);
    final shot = await capture(tester);
    final runs = shot.allRunsInColumn(20);
    expect(runs, hasLength(2));
    expect(runs[0].height, runs[1].height);
    await tearDownEditor(tester, controller);
  });

  testWidgets('the highlight matches its line under a larger text scale', (
    tester,
  ) async {
    final controller = await pump(tester, [
      paragraph([highlighted('ABCD EFGH'), plain(' IJKL' * 30)]),
      paragraph([highlighted('ABCD'), plain(' EF')]),
    ], textScale: 1.5);
    final shot = await capture(tester);
    for (final index in [0, 1]) {
      final (first, second) = firstTwoColumns(
        shot,
        firstGlyphRect(tester, 'A', index: index),
      );
      expect(first, second, reason: 'paragraph $index');
    }
    await tearDownEditor(tester, controller);
  });

  testWidgets('the indent before a highlighted first character stays '
      'unpainted (including multi-code-unit emoji)', (tester) async {
    final controller = await pump(tester, [
      paragraph([tinted('ABCD EFGH', bg: '#FFFF0000'), plain(' IJKL' * 30)]),
      paragraph([tinted('😀BCD EFGH', bg: '#FFFF0000')]),
    ]);
    final shot = await capture(tester);
    for (final g in ['A', '😀']) {
      final glyph = firstGlyphRect(tester, g);
      final x = (glyph.left - 16).round();
      for (var y = shot.clampY(glyph.top - 8); y < glyph.bottom + 8; y++) {
        expect(shot.isHighlight(x, y), isFalse, reason: '$g y = $y');
      }
      expect(
        shot.isHighlight(glyph.center.dx.round(), glyph.center.dy.round()),
        isTrue,
        reason: '$g should be highlighted',
      );
    }
    await tearDownEditor(tester, controller);
  });

  testWidgets('a first character without a background paints none', (
    tester,
  ) async {
    final controller = await pump(tester, [
      paragraph([plain('AB'), highlighted('CD'), plain(' IJKL' * 30)]),
    ]);
    final shot = await capture(tester);
    final glyph = firstGlyphRect(tester, 'A');
    for (var y = shot.clampY(glyph.top - 8); y < glyph.bottom + 8; y++) {
      expect(
        shot.isHighlight(glyph.center.dx.round(), y),
        isFalse,
        reason: 'y = $y',
      );
    }
    await tearDownEditor(tester, controller);
  });

  testWidgets('adjacent different colors meet cleanly without gap or overlap', (
    tester,
  ) async {
    const blueTint = '#800000FF';
    final controller = await pump(tester, [
      paragraph([tinted('AB', bg: tint), tinted('CD', bg: blueTint)]),
    ], appearance: flush);
    final shot = await capture(tester);
    const y = 10;
    final redColor = shot.color(8, y);
    final blueColor = shot.color(40, y);
    expect(redColor, isNot(shot.page));
    expect(blueColor, isNot(shot.page));
    expect(redColor, isNot(blueColor));
    // Ahem 每字 16px，AB 占 0..32、CD 占 32..64：逐像素无白缝无混紫。
    for (var x = 0; x < 64; x++) {
      final c = shot.color(x, y);
      expect(c == redColor || c == blueColor, isTrue, reason: 'x=$x color=$c');
    }
    await tearDownEditor(tester, controller);
  });

  testWidgets(
    'mixed font sizes in one highlight run form a single level band',
    (tester) async {
      final controller = await pump(tester, [
        paragraph([
          tinted('AA', size: 'small'),
          tinted('BB'),
          tinted('CC', size: 'huge'),
        ]),
      ], appearance: flush);
      final shot = await capture(tester);
      final smallCol = shot.allRunsInColumn(10).single;
      final normalCol = shot.allRunsInColumn(38).single;
      final hugeCol = shot.allRunsInColumn(75).single;
      expect(smallCol, normalCol);
      expect(normalCol, hugeCol);
      await tearDownEditor(tester, controller);
    },
  );

  ({_Run glyph, _Run beside, int glyphColor, int besideColor}) scriptColumns(
    WidgetTester tester,
    _Shot shot,
    int index, {
    double besideOffset = -8,
  }) {
    final rect = tester.getRect(find.byType(DiaryScriptGlyph).at(index));
    final y = rect.center.dy.round();
    final x = rect.center.dx.round();
    final besideX = (besideOffset < 0 ? rect.left : rect.right) + besideOffset;
    final bx = besideX.round();
    return (
      glyph: shot.inkRun(x, y),
      beside: shot.inkRun(bx, y),
      glyphColor: shot.color(x, y),
      besideColor: shot.color(bx, y),
    );
  }

  for (final script in ['super', 'sub']) {
    testWidgets('$script highlights match the text beside them on the first, '
        'middle and last lines', (tester) async {
      final controller = await pump(tester, [
        paragraph([
          for (var line = 0; line < 3; line++) ...[
            if (line > 0) hidden('\n${'Q' * (line * 6)}'),
            tinted('AB'),
            tinted('cd', script: script),
            tinted('EF'),
          ],
        ]),
      ], appearance: flush);
      final shot = await capture(tester);
      for (final index in [0, 2, 4]) {
        final columns = scriptColumns(tester, shot, index);
        expect(columns.glyph, columns.beside, reason: 'line ${index ~/ 2}');
        expect(
          columns.glyphColor,
          columns.besideColor,
          reason: 'line ${index ~/ 2}',
        );
        expect(columns.glyphColor, isNot(shot.page));
      }
      await tearDownEditor(tester, controller);
    });

    testWidgets('$script highlights match a single-line paragraph', (
      tester,
    ) async {
      final controller = await pump(tester, [
        paragraph([tinted('AB'), tinted('cd', script: script), tinted('EF')]),
      ], appearance: flush);
      final shot = await capture(tester);
      final columns = scriptColumns(tester, shot, 0);
      expect(columns.glyph, columns.beside);
      expect(columns.glyphColor, columns.besideColor);
      await tearDownEditor(tester, controller);
    });
  }

  testWidgets('an indented paragraph that starts with a superscript '
      'highlights it like the text after it', (tester) async {
    final controller = await pump(tester, [
      paragraph([
        tinted('ab', script: 'super'),
        tinted('CD'),
        hidden(' IJKL' * 30),
      ]),
      paragraph([tinted('ab', script: 'super'), tinted('CD')]),
    ]);
    final shot = await capture(tester);
    for (final index in [1, 3]) {
      final columns = scriptColumns(tester, shot, index, besideOffset: 8);
      expect(columns.glyph, columns.beside, reason: 'paragraph ${index ~/ 2}');
      expect(
        columns.glyphColor,
        columns.besideColor,
        reason: 'paragraph ${index ~/ 2}',
      );
    }
    await tearDownEditor(tester, controller);
  });

  testWidgets('dynamic bg_color edit, clear, and viewport resize repaint '
      'immediately', (tester) async {
    final controller = await pump(tester, [
      paragraph([hidden('ABCD EFGH IJKL')]),
    ], appearance: flush);
    var shot = await capture(tester);
    expect(shot.allRunsInColumn(20), isEmpty);

    // 仅给文字加背景色（文字本身未变）：背景层立刻重绘。
    final node = controller.document.nodeAtPath([0])!;
    final addTx = controller.state.transaction
      ..formatText(node, 0, 14, {'bg_color': tint});
    controller.apply(addTx);
    await tester.pumpAndSettle();
    shot = await capture(tester);
    expect(shot.allRunsInColumn(20), hasLength(1));

    // 缩小视口宽度使单行折成两行：背景随之同步拆成两行等高条带。
    await pump(
      tester,
      const [],
      existing: controller,
      width: 120,
      appearance: flush,
    );
    shot = await capture(tester);
    final wrapped = shot.allRunsInColumn(20);
    expect(wrapped.length, greaterThanOrEqualTo(2));
    expect(wrapped[0].height, wrapped[1].height);

    // 清除背景色：背景立刻消失。
    final clearTx = controller.state.transaction
      ..formatText(controller.document.nodeAtPath([0])!, 0, 14, {
        'bg_color': null,
      });
    controller.apply(clearTx);
    await tester.pumpAndSettle();
    shot = await capture(tester);
    expect(shot.allRunsInColumn(20), isEmpty);
    await tearDownEditor(tester, controller);
  });

  for (final brightness in Brightness.values) {
    testWidgets('all text block types render unified backgrounds cleanly in '
        '${brightness.name}', (tester) async {
      final controller = await pump(
        tester,
        [
          {
            'type': 'heading',
            'data': {
              'level': 2,
              'delta': [tinted('HEADING')],
            },
          },
          {
            'type': 'bulleted_list',
            'data': {
              'delta': [tinted('BULLET')],
            },
          },
          {
            'type': 'numbered_list',
            'data': {
              'delta': [tinted('NUMBER')],
            },
          },
          {
            'type': 'todo_list',
            'data': {
              'checked': false,
              'delta': [tinted('TODO')],
            },
          },
          {
            'type': 'quote',
            'data': {
              'delta': [tinted('QUOTE')],
            },
          },
          {
            'type': 'callout',
            'data': {
              'icon': '!',
              'tone': 'info',
              'delta': [tinted('CALLOUT')],
            },
          },
          {
            'type': 'toggle_list',
            'data': {
              'delta': [tinted('TOGGLE')],
            },
          },
          {
            'type': 'table',
            'data': {'rowsLen': 1, 'colsLen': 2, 'headerRow': true},
            'children': [
              {
                'type': 'table/cell',
                'data': {'rowPosition': 0, 'colPosition': 0},
                'children': [
                  paragraph([tinted('CELL')]),
                ],
              },
              {
                'type': 'table/cell',
                'data': {'rowPosition': 0, 'colPosition': 1},
                'children': [
                  paragraph([plain('OK')]),
                ],
              },
            ],
          },
        ],
        brightness: brightness,
        appearance: flush,
      );

      final layers = tester
          .widgetList<DiaryTextBackgroundLayer>(
            find.byType(DiaryTextBackgroundLayer),
          )
          .where((layer) => layer.runs.isNotEmpty)
          .toList();
      expect(layers, hasLength(8));
      expect(tester.takeException(), isNull);
      await tearDownEditor(tester, controller);
    });
  }

  group('HarmonyOSSansSC real-font rendering', () {
    testWidgets('single-line no-space paragraph matches height with or without '
        'first-line indent (no Skia fast-path shrinkage)', (tester) async {
      await ensureHarmonyFont(tester);
      final controller = await pump(
        tester,
        [
          paragraph([tinted('单行无空格全背景测试')], data: {'firstLineIndent': false}),
          paragraph([tinted('单行无空格全背景测试')], data: {'firstLineIndent': true}),
        ],
        appearance: const DiaryTextAppearance(
          fontFamily: 'HarmonyOSSansSC',
          typography: DiaryTypography(lineHeight: 2.0),
        ),
      );
      final shot = await capture(tester);
      final runs = shot.allRunsInColumn(60);
      expect(runs, hasLength(2));
      // 两段单行（无缩进 vs 有缩进）的高亮带高度一致，不再因 Skia 单行快速路径
      // 而在加缩进后突然收紧。
      expect((runs[0].height - runs[1].height).abs(), lessThanOrEqualTo(1));
      // 且首段不向上溢出到段落顶部留白。
      expect(runs[0].top, greaterThanOrEqualTo(2));
      // 缩进区不被涂色。
      expect(shot.allRunsInColumn(8).length, 1);
      await tearDownEditor(tester, controller);
    });

    testWidgets('multi-line HarmonyOSSansSC paragraphs stay vertically '
        'balanced and consistent on first, middle and last lines', (
      tester,
    ) async {
      await ensureHarmonyFont(tester);
      const text = '这是一段用于验证中文多行文字背景排版的长段落，用来确保第一行、中间行与最后一行的背景高度完全一致。';
      for (final indent in [0.0, 2.0]) {
        final controller = await pump(
          tester,
          [
            paragraph([tinted(text)]),
          ],
          width: 280,
          appearance: DiaryTextAppearance(
            fontFamily: 'HarmonyOSSansSC',
            typography: DiaryTypography(
              lineHeight: 2.0,
              firstLineIndent: indent,
            ),
          ),
        );
        final shot = await capture(tester);
        final runs = shot.allRunsInColumn(60);
        expect(runs.length, greaterThanOrEqualTo(3), reason: 'indent=$indent');
        for (var i = 1; i < runs.length; i++) {
          expect(
            (runs[i].height - runs[0].height).abs(),
            lessThanOrEqualTo(1),
            reason:
                'indent=$indent line $i (${runs[i]}) vs line 0 (${runs[0]})',
          );
        }
        await tearDownEditor(tester, controller);
      }
    });

    testWidgets('extreme tight lineHeight=1.0 clamps adjacent lines with zero '
        'semi-transparent overlap darkening', (tester) async {
      await ensureHarmonyFont(tester);
      const text = '这是一段在最小行距下折成多行的中文段落，用来验证相邻两行的半透明背景绝不会重叠变深出横条。';
      final controller = await pump(
        tester,
        [
          paragraph([tinted(text)]),
        ],
        width: 260,
        appearance: const DiaryTextAppearance(
          fontFamily: 'HarmonyOSSansSC',
          typography: DiaryTypography(lineHeight: 1.0),
        ),
      );
      final shot = await capture(tester);
      final paintedColors = <int>{};
      for (var y = 0; y < 120; y++) {
        final c = shot.color(60, y);
        if (c != shot.page) paintedColors.add(c);
      }
      // 全列只出现唯一一种半透明合成后的红色，绝无叠深产生的第二种深红。
      expect(paintedColors, hasLength(1));
      await tearDownEditor(tester, controller);
    });

    testWidgets(
      'soft newlines with blank line between highlighted lines leave blank '
      'line unpainted and keep both text lines identical height',
      (tester) async {
        await ensureHarmonyFont(tester);
        final controller = await pump(
          tester,
          [
            paragraph([tinted('第一行内容\n\n第三行内容')]),
          ],
          width: 260,
          appearance: const DiaryTextAppearance(
            fontFamily: 'HarmonyOSSansSC',
            typography: DiaryTypography(lineHeight: 1.55),
          ),
        );
        final shot = await capture(tester);
        final runs = shot.allRunsInColumn(30);
        // 中间空行不应画出多余色条，只有第一行与第三行两条等高背景带。
        expect(runs, hasLength(2));
        expect((runs[0].height - runs[1].height).abs(), lessThanOrEqualTo(1));
        await tearDownEditor(tester, controller);
      },
    );

    testWidgets(
      'single-line paragraph background updates immediately when alignment or '
      'indent changes without changing container size',
      (tester) async {
        await ensureHarmonyFont(tester);
        final controller = await pump(
          tester,
          [
            paragraph([tinted('单行居中测试')]),
          ],
          width: 260,
          appearance: const DiaryTextAppearance(
            fontFamily: 'HarmonyOSSansSC',
            typography: DiaryTypography(lineHeight: 1.55, firstLineIndent: 2.0),
          ),
        );

        final indentedShot = await capture(tester);
        // 开启两字缩进时，左起 12px 处落在 32px 缩进空白里，不应着色；
        // 50px 处落在文字上，已着色。
        expect(indentedShot.allRunsInColumn(12), isEmpty);
        expect(indentedShot.allRunsInColumn(50), hasLength(1));

        // 切到居中对齐（单行容器宽高不变），缩进失效且文字移到中间。
        final node = controller.document.nodeAtPath([0])!;
        final tx = controller.state.transaction
          ..updateNode(node, {'align': 'center'});
        controller.apply(tx);
        await tester.pumpAndSettle();

        final centeredShot = await capture(tester);
        expect(centeredShot.allRunsInColumn(50), isEmpty);
        expect(centeredShot.allRunsInColumn(130), hasLength(1));

        await tearDownEditor(tester, controller);
      },
    );
  });
}

/// 一列里连续着色（与页面底色不同）的区段，[x] 为所在列。
@immutable
class _Run {
  const _Run(this.x, this.top, this.bottom);

  final int x;
  final int top;
  final int bottom;

  int get height => bottom - top + 1;
  int get centerY => (top + bottom) ~/ 2;

  @override
  bool operator ==(Object other) =>
      other is _Run && other.top == top && other.bottom == bottom;

  @override
  int get hashCode => Object.hash(top, bottom);

  @override
  String toString() => '_Run(x: $x, $top–$bottom, h=$height)';
}

class _Shot {
  _Shot(this.width, this.height, this.data);

  final int width;
  final int height;
  final ByteData data;

  int _pixel(int x, int y) => data.getUint32((y * width + x) * 4);

  /// 页面底色：取左下角（编辑区下方的空白）。
  late final int page = _pixel(1, height - 2);

  int clampY(double y) => y.round().clamp(0, height - 1);

  int color(int x, int y) => _pixel(x, y);

  bool isHighlight(int x, int y) {
    final i = (y * width + x) * 4;
    return data.getUint8(i) > 200 &&
        data.getUint8(i + 1) < 60 &&
        data.getUint8(i + 2) < 60;
  }

  _Run inkRun(int x, int y) {
    var top = y;
    while (top > 0 && _pixel(x, top - 1) != page) {
      top--;
    }
    var bottom = y;
    while (bottom < height - 1 && _pixel(x, bottom + 1) != page) {
      bottom++;
    }
    return _Run(x, top, bottom);
  }

  List<_Run> allRunsInColumn(int x) {
    final runs = <_Run>[];
    int? start;
    for (var y = 0; y < height; y++) {
      final painted = _pixel(x, y) != page;
      if (painted && start == null) {
        start = y;
      } else if (!painted && start != null) {
        runs.add(_Run(x, start, y - 1));
        start = null;
      }
    }
    if (start != null) runs.add(_Run(x, start, height - 1));
    return runs;
  }
}

class _CodeStyle extends DiaryCodeBlockStyleNotifier {
  @override
  DiaryCodeBlockStyle build() => DiaryCodeBlockStyle.defaults;
}
