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
    double devicePixelRatio = 1,
    Brightness brightness = Brightness.light,
    DiaryTextAppearance appearance = indented,
    DiaryEditorController? existing,
    bool settle = true,
  }) async {
    final controller =
        existing ??
        DiaryEditorController.fromContent(
          jsonEncode({
            'document': {'type': 'page', 'children': blocks},
          }),
        );
    tester.view.physicalSize = Size(
      width * devicePixelRatio,
      height * devicePixelRatio,
    );
    tester.view.devicePixelRatio = devicePixelRatio;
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
    if (settle) {
      await tester.pumpAndSettle();
    }
    return controller;
  }

  Future<void> tearDownEditor(
    WidgetTester tester,
    DiaryEditorController controller,
  ) async {
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  }

  Future<_Shot> capture(WidgetTester tester, {double pixelRatio = 1.0}) async {
    final boundary =
        boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = (await tester.runAsync(
      () => boundary.toImage(pixelRatio: pixelRatio),
    ))!;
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
      'immediately on the next single frame', (tester) async {
    final controller = await pump(
      tester,
      [
        paragraph([hidden('ABCD EFGH IJKL')]),
      ],
      appearance: flush,
      settle: false,
    );
    var shot = await capture(tester);
    expect(shot.allRunsInColumn(20), isEmpty);

    // 仅给文字加背景色（文字本身未变）：单帧立刻重绘，不等 pumpAndSettle。
    final node = controller.document.nodeAtPath([0])!;
    final addTx = controller.state.transaction
      ..formatText(node, 0, 14, {'bg_color': tint});
    controller.apply(addTx);
    await tester.pump();
    shot = await capture(tester);
    expect(shot.allRunsInColumn(20), hasLength(1));

    // 缩小视口宽度使单行折成两行：单帧同步拆成两行等高条带。
    await pump(
      tester,
      const [],
      existing: controller,
      width: 120,
      appearance: flush,
      settle: false,
    );
    shot = await capture(tester);
    final wrapped = shot.allRunsInColumn(20);
    expect(wrapped.length, greaterThanOrEqualTo(2));
    expect(wrapped[0].height, wrapped[1].height);

    // 清除背景色：单帧立刻消失。
    final clearTx = controller.state.transaction
      ..formatText(controller.document.nodeAtPath([0])!, 0, 14, {
        'bg_color': null,
      });
    controller.apply(clearTx);
    await tester.pump();
    shot = await capture(tester);
    expect(shot.allRunsInColumn(20), isEmpty);
    await tearDownEditor(tester, controller);
  });

  for (final brightness in Brightness.values) {
    testWidgets('all text block types including code find highlight render '
        'real background pixels in ${brightness.name}', (tester) async {
      final controller = await pump(
        tester,
        [
          {
            'type': 'heading',
            'data': {
              'level': 2,
              'delta': [tinted('HEADING', bg: '#FFFF0000')],
            },
          },
          {
            'type': 'bulleted_list',
            'data': {
              'delta': [tinted('BULLET', bg: '#FFFF0000')],
            },
          },
          {
            'type': 'numbered_list',
            'data': {
              'delta': [tinted('NUMBER', bg: '#FFFF0000')],
            },
          },
          {
            'type': 'todo_list',
            'data': {
              'checked': false,
              'delta': [tinted('TODO', bg: '#FFFF0000')],
            },
          },
          {
            'type': 'quote',
            'data': {
              'delta': [tinted('QUOTE', bg: '#FFFF0000')],
            },
          },
          {
            'type': 'callout',
            'data': {
              'icon': '!',
              'tone': 'info',
              'delta': [tinted('CALLOUT', bg: '#FFFF0000')],
            },
          },
          {
            'type': 'toggle_list',
            'data': {
              'delta': [tinted('TOGGLE', bg: '#FFFF0000')],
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
                  paragraph([tinted('CELL', bg: '#FFFF0000')]),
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
          {
            'type': 'code',
            'data': {
              'language': 'plain',
              'delta': [plain('FINDME')],
            },
          },
        ],
        brightness: brightness,
        appearance: flush,
      );

      // 打开查找并命中代码块，验证代码块上的查找高亮同样落盘为可见像素。
      controller.find.open(text: 'FINDME');
      await tester.pump();

      final layerElements = find
          .byType(DiaryTextBackgroundLayer)
          .evaluate()
          .where((e) => (e.widget as DiaryTextBackgroundLayer).runs.isNotEmpty)
          .toList();
      expect(layerElements, hasLength(9));

      final shot = await capture(tester);
      // 验证前 8 个带红底的文字块（含标题、列表、待办、引用、提示块、折叠块、
      // 表格单元格）在其屏幕区域内均实测存在纯红背景像素。
      for (var i = 0; i < 8; i++) {
        final rect = tester.getRect(
          find.byElementPredicate((e) => e == layerElements[i]),
        );
        var foundRed = false;
        for (
          var y = rect.top.ceil();
          y < rect.bottom.floor() && !foundRed;
          y += 2
        ) {
          for (var x = rect.left.ceil(); x < rect.right.floor(); x += 2) {
            if (shot.isHighlight(x, y)) {
              foundRed = true;
              break;
            }
          }
        }
        expect(
          foundRed,
          isTrue,
          reason: 'block #$i should paint red background',
        );
      }

      // 第 9 个为代码块查找高亮：验证其区域内出现了与代码底色不同的查找高亮色。
      final codeRect = tester.getRect(
        find.byElementPredicate((e) => e == layerElements[8]),
      );
      final codeColors = <int>{};
      for (var y = codeRect.top.ceil(); y < codeRect.bottom.floor(); y += 2) {
        for (var x = codeRect.left.ceil(); x < codeRect.right.floor(); x += 2) {
          codeColors.add(shot.color(x, y));
        }
      }
      // 至少包含代码块底色、文字色与查找高亮色（不等于单调纯背景）。
      expect(codeColors.length, greaterThanOrEqualTo(2));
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

        // 切到居中对齐（单行容器宽高不变），缩进失效且文字移到中间（单帧同步）。
        final node = controller.document.nodeAtPath([0])!;
        final tx = controller.state.transaction
          ..updateNode(node, {'align': 'center'});
        controller.apply(tx);
        await tester.pump();

        final centeredShot = await capture(tester);
        expect(centeredShot.allRunsInColumn(50), isEmpty);
        expect(centeredShot.allRunsInColumn(130), hasLength(1));

        await tearDownEditor(tester, controller);
      },
    );

    testWidgets(
      'first frame paints text backgrounds immediately without one-frame delay',
      (tester) async {
        await ensureHarmonyFont(tester);
        // 仅做单次 pumpWidget（settle: false，绝不补第二帧）。
        final controller = await pump(
          tester,
          [
            paragraph([tinted('首帧可见无缩进', bg: '#FFFF0000')]),
            paragraph(
              [tinted('首帧可见带缩进', bg: '#FFFF0000')],
              data: {'firstLineIndent': true},
            ),
            {
              'type': 'callout',
              'data': {
                'icon': '!',
                'tone': 'info',
                'delta': [tinted('首帧提示块', bg: '#FFFF0000')],
              },
            },
          ],
          width: 260,
          appearance: const DiaryTextAppearance(
            fontFamily: 'HarmonyOSSansSC',
            typography: DiaryTypography(lineHeight: 1.55),
          ),
          settle: false,
        );

        final shot = await capture(tester);
        // 首帧三块背景均已立即渲染在画布上，不再延迟到第二帧闪现。
        final redRuns = shot.allHighlightRunsInColumn(60);
        expect(redRuns, hasLength(3));
        await tearDownEditor(tester, controller);
      },
    );

    testWidgets(
      'table cell trailing spaces and justified lines never bleed background '
      'past cell border or paragraph right edge',
      (tester) async {
        await ensureHarmonyFont(tester);
        final controller = await pump(
          tester,
          [
            {
              'type': 'table',
              'data': {'rowsLen': 1, 'colsLen': 2, 'headerRow': false},
              'children': [
                {
                  'type': 'table/cell',
                  'data': {'rowPosition': 0, 'colPosition': 0},
                  'children': [
                    paragraph([tinted('abc${' ' * 30}xyz', bg: '#FFFF0000')]),
                  ],
                },
                {
                  'type': 'table/cell',
                  'data': {'rowPosition': 0, 'colPosition': 1},
                  'children': [
                    paragraph([plain('邻格')]),
                  ],
                },
              ],
            },
            paragraph(
              [
                tinted(
                  '这是一段两端对齐排版下的长中文段落用来验证右缘绝不溢出到页面右侧留白外侧。',
                  bg: '#FFFF0000',
                ),
              ],
              data: {'align': 'justify'},
            ),
          ],
          width: 200,
          appearance: const DiaryTextAppearance(
            fontFamily: 'HarmonyOSSansSC',
            typography: DiaryTypography(lineHeight: 1.55),
          ),
        );

        final shot = await capture(tester);
        // 表格右格（x = 110..195）顶部行区域不得出现任何左格溢出的红色像素。
        for (var x = 110; x < 195; x += 5) {
          for (var y = 0; y < 80; y++) {
            expect(
              shot.isHighlight(x, y),
              isFalse,
              reason:
                  'table right cell ($x, $y) must not bleed red from left cell',
            );
          }
        }
        await tearDownEditor(tester, controller);

        // 两端对齐段落：放到 200dp 内容宽度 + 24dp 右留白里，右边界外侧（x = 202..220）
        // 不得出现字框溢出染红。
        final justified = DiaryEditorController.fromContent(
          jsonEncode({
            'document': {
              'type': 'page',
              'children': [
                paragraph(
                  [
                    tinted(
                      '这是一段两端对齐排版下的长中文段落用来验证右缘绝不溢出到页面右侧留白外侧。',
                      bg: '#FFFF0000',
                    ),
                  ],
                  data: {'align': 'justify'},
                ),
              ],
            },
          }),
        );
        tester.view.physicalSize = const Size(224, 240);
        tester.view.devicePixelRatio = 1;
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
              home: RepaintBoundary(
                key: boundaryKey,
                child: Scaffold(
                  body: Padding(
                    padding: const EdgeInsets.only(right: 24),
                    child: DiaryEditor(
                      controller: justified,
                      appearance: const DiaryTextAppearance(
                        fontFamily: 'HarmonyOSSansSC',
                        typography: DiaryTypography(lineHeight: 1.55),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final justifiedShot = await capture(tester);
        for (var x = 202; x < 222; x += 4) {
          for (var y = 0; y < 200; y++) {
            expect(
              justifiedShot.isHighlight(x, y),
              isFalse,
              reason: 'justified text must not bleed past right edge at x=$x',
            );
          }
        }
        await tearDownEditor(tester, justified);
      },
    );

    testWidgets(
      'indented ZWJ emoji split across format spans keeps all remaining '
      'glyphs highlighted',
      (tester) async {
        await ensureHarmonyFont(tester);
        final controller = await pump(
          tester,
          [
            paragraph(
              [
                tinted('👩', bg: '#FFFF0000'),
                {
                  'insert': '\u200D💻X',
                  'attributes': {
                    'bold': true,
                    'font_color': clear,
                    'bg_color': '#FFFF0000',
                  },
                },
              ],
              data: {'firstLineIndent': true},
            ),
          ],
          width: 260,
          appearance: const DiaryTextAppearance(
            fontFamily: 'HarmonyOSSansSC',
            typography: DiaryTypography(lineHeight: 1.55, firstLineIndent: 2.0),
          ),
        );

        final shot = await capture(tester);
        // 缩进空白区（x = 10）无红底。
        expect(shot.allHighlightRunsInColumn(10), isEmpty);
        // 从缩进结束到整行内容末尾应是连续一整片红底，无中间丢失（💻 未漏色）。
        final probeY = shot.allHighlightRunsInColumn(44).single.centerY;
        var transitions = 0;
        var inRed = false;
        var redWidth = 0;
        for (var x = 0; x < 140; x++) {
          final isRed = shot.isHighlight(x, probeY);
          if (isRed) redWidth++;
          if (isRed != inRed) {
            transitions++;
            inRed = isRed;
          }
        }
        // 只有进入与离开一次（1 段连续红底），且宽度覆盖 👩 + 💻 + X（> 36px）。
        expect(transitions, 2);
        expect(redWidth, greaterThan(36));
        await tearDownEditor(tester, controller);
      },
    );

    testWidgets(
      'combining character split across different background colors keeps '
      'full glyph cluster colored',
      (tester) async {
        await ensureHarmonyFont(tester);
        final controller = await pump(
          tester,
          [
            paragraph([
              tinted('e', bg: '#FFFF0000'),
              tinted('\u0301x', bg: '#FF0000FF'),
            ]),
          ],
          width: 260,
          appearance: const DiaryTextAppearance(
            fontFamily: 'HarmonyOSSansSC',
            typography: DiaryTypography(lineHeight: 1.55),
          ),
        );

        final shot = await capture(tester);
        // é 应完整着红（绝不丢底色），紧接的 x 着蓝。
        final redRuns = shot.allHighlightRunsInColumn(4);
        expect(redRuns, hasLength(1));
        final probeY = redRuns.single.centerY;
        var sawBlue = false;
        for (var x = 6; x < 30; x++) {
          final c = shot.color(x, probeY);
          final r = (c >> 24) & 0xFF;
          final b = (c >> 8) & 0xFF;
          if (b > 200 && r < 60) {
            sawBlue = true;
            break;
          }
        }
        expect(sawBlue, isTrue);
        await tearDownEditor(tester, controller);
      },
    );

    testWidgets(
      'tight line height clamps overlapping left bands without cropping '
      'independent right band on the same line',
      (tester) async {
        await ensureHarmonyFont(tester);
        final controller = await pump(
          tester,
          [
            paragraph([
              tinted('中中', size: 'huge', bg: '#FFFF0000'),
              plain('   '),
              tinted('中中', size: 'huge', bg: '#FF00AA00'),
              plain('\n'),
              tinted('世界', size: 'huge', bg: '#FF0000FF'),
            ]),
          ],
          width: 360,
          appearance: const DiaryTextAppearance(
            fontFamily: 'HarmonyOSSansSC',
            typography: DiaryTypography(fontSize: 32, lineHeight: 1.0),
          ),
        );

        final shot = await capture(tester);
        // 左侧红底（x = 20）被第二行蓝底在中线截断；右侧独立绿底（x = 160）
        // 不与第二行相交，应保留更完整的自然高度（下沿显著低于左侧红底）。
        final leftRed = shot.allHighlightRunsInColumn(20).single;
        final rightGreenRuns = <_Run>[];
        int? gStart;
        for (var y = 0; y < 160; y++) {
          final c = shot.color(160, y);
          final r = (c >> 24) & 0xFF;
          final g = (c >> 16) & 0xFF;
          final b = (c >> 8) & 0xFF;
          final isGreen = g > 130 && r < 40 && b < 40;
          if (isGreen && gStart == null) {
            gStart = y;
          } else if (!isGreen && gStart != null) {
            rightGreenRuns.add(_Run(160, gStart, y - 1));
            gStart = null;
          }
        }
        expect(rightGreenRuns, hasLength(1));
        expect(rightGreenRuns.single.bottom, greaterThan(leftRed.bottom + 2));
        await tearDownEditor(tester, controller);
      },
    );

    testWidgets(
      'leading soft newline preserves blank first line under first-line indent',
      (tester) async {
        await ensureHarmonyFont(tester);
        for (final prefix in ['\n', '\r\n']) {
          final controller = await pump(
            tester,
            [
              paragraph(
                [tinted('$prefix中中', bg: '#FFFF0000')],
                data: {'firstLineIndent': true},
              ),
            ],
            width: 260,
            appearance: const DiaryTextAppearance(
              fontFamily: 'HarmonyOSSansSC',
              typography: DiaryTypography(
                lineHeight: 1.55,
                firstLineIndent: 2.0,
              ),
            ),
          );

          final shot = await capture(tester);
          // 空白首行完整保留且不画换行符尾巴：中文与红底应落在第二行（top > 18）。
          final runs = shot.allHighlightRunsInColumn(12);
          expect(runs, hasLength(1));
          expect(runs.single.top, greaterThan(18));
          await tearDownEditor(tester, controller);
        }
      },
    );

    testWidgets(
      'inline code adjacent to semi-transparent highlight has no light seam '
      'at fractional pixel boundary across DPRs',
      (tester) async {
        await ensureHarmonyFont(tester);
        for (final dpr in [1.0, 1.5, 2.0]) {
          final controller = await pump(
            tester,
            [
              paragraph([
                {
                  'insert': 'abc',
                  'attributes': {'code': true, 'font_color': clear},
                },
                tinted('abc', bg: '#66FF0000'),
              ]),
            ],
            width: 260,
            devicePixelRatio: dpr,
            appearance: const DiaryTextAppearance(
              fontFamily: 'HarmonyOSSansSC',
              // 15.3dp 字号确保行内代码与紧邻红底交界落在非整数逻辑像素。
              typography: DiaryTypography(fontSize: 15.3, lineHeight: 1.55),
            ),
          );

          final shot = await capture(tester, pixelRatio: dpr);
          final probeY = (12 * dpr).round();
          // 扫描整行中段（避开最左端 3dp 的自由圆角外边缘）：只允许纯代码底色
          // 直接过渡到纯红底色，交界处绝不得出现第三种淡化浅色竖线或白缝。
          final startX = (4 * dpr).round();
          final painted = <int>[];
          for (var x = startX; x < shot.width; x++) {
            final c = shot.color(x, probeY);
            if (c == shot.page) {
              if (painted.isNotEmpty) break;
              continue;
            }
            painted.add(c);
          }
          expect(painted.length, greaterThan((20 * dpr).round()));
          final codeColor = painted.first;
          final redColor = painted.last;
          expect(codeColor, isNot(redColor));
          expect(painted.toSet(), {
            codeColor,
            redColor,
          }, reason: 'DPR=$dpr should have crisp boundary with zero seam tint');
          await tearDownEditor(tester, controller);
        }
      },
    );

    testWidgets(
      'BiDi visually adjacent same-color runs render as one continuous band',
      (tester) async {
        await ensureHarmonyFont(tester);
        final controller = await pump(
          tester,
          [
            paragraph([
              tinted('A', bg: '#66FF0000'),
              plain('א'),
              tinted('ב', bg: '#66FF0000'),
            ]),
          ],
          width: 260,
          appearance: const DiaryTextAppearance(
            fontFamily: 'HarmonyOSSansSC',
            typography: DiaryTypography(lineHeight: 1.55),
          ),
        );

        final shot = await capture(tester);
        // 视觉顺序为 A ב א：A 与 ב 视觉紧邻同色，合并后应呈单一连续色带、无接缝或叠深。
        final runAtA = shot.allRunsInColumn(4).single;
        final probeY = runAtA.centerY;
        final bandColors = <int>{};
        var transitions = 0;
        var inBand = false;
        for (var x = 0; x < 40; x++) {
          final c = shot.color(x, probeY);
          final painted = c != shot.page;
          if (painted) bandColors.add(c);
          if (painted != inBand) {
            transitions++;
            inBand = painted;
          }
        }
        // 只有唯一一种半透明红底（无叠深），且 A 与 ב 之间没有白缝（仅一进一出）。
        expect(bandColors, hasLength(1));
        expect(transitions, 2);
        await tearDownEditor(tester, controller);
      },
    );

    testWidgets(
      'long paragraph inside virtual list slices to real viewport and repaints '
      'when scrolled past prefetch margin',
      (tester) async {
        await ensureHarmonyFont(tester);
        // 2000 行软换行长段落放在 260×220 虚拟列表 RepaintBoundary 中。
        final text = List<String>.filled(2000, 'abcdef').join('\n');
        final controller = await pump(
          tester,
          [
            paragraph([tinted(text, bg: '#FFFF0000')]),
          ],
          width: 260,
          height: 220,
          appearance: const DiaryTextAppearance(
            fontFamily: 'HarmonyOSSansSC',
            typography: DiaryTypography(lineHeight: 1.55),
          ),
        );

        final renderBg = tester.renderObject<RenderDiaryTextBackground>(
          find.byType(DiaryTextBackgroundLayer).first,
        );
        // 真实视口切片生效：只缓存视口与上下预取缓冲的几十行，绝非全部 2000 行。
        expect(renderBg.debugCachedRectCount, greaterThan(5));
        expect(renderBg.debugCachedRectCount, lessThan(200));

        // 改色为纯蓝：单帧更新，同样只切片当前视口并立刻显示蓝底。
        final node = controller.document.nodeAtPath([0])!;
        final tx = controller.state.transaction
          ..formatText(node, 0, text.length, {'bg_color': '#FF0000FF'});
        controller.apply(tx);
        await tester.pump();
        expect(renderBg.debugCachedRectCount, lessThan(200));

        var shot = await capture(tester);
        bool hasBlueInView(_Shot s) {
          for (var y = 10; y < 200; y += 8) {
            final c = s.color(20, y);
            final r = (c >> 24) & 0xFF;
            final b = (c >> 8) & 0xFF;
            if (b > 200 && r < 60) return true;
          }
          return false;
        }

        expect(hasBlueInView(shot), isTrue);

        // 向下滚动远超预取缓冲（2000dp），滚动监听应自动重绘新视口内的蓝底。
        final scrollable = tester.state<ScrollableState>(
          find.byType(Scrollable).first,
        );
        scrollable.position.jumpTo(2000);
        await tester.pump();
        expect(renderBg.debugCachedRectCount, lessThan(200));
        shot = await capture(tester);
        expect(hasBlueInView(shot), isTrue);

        await tearDownEditor(tester, controller);
      },
    );

    testWidgets(
      'block-level opaque bgColor never hides inline text highlight and '
      'clearing fallback highlight leaves zero stale pixels',
      (tester) async {
        await ensureHarmonyFont(tester);
        final controller = await pump(
          tester,
          [
            paragraph(
              [tinted('无缩进块底', bg: '#FFFF0000')],
              data: {'bgColor': '#FF00FF00'},
            ),
            {
              'type': 'bulleted_list',
              'data': {
                'bgColor': '#FF00FF00',
                'delta': [tinted('列表块底', bg: '#FFFF0000')],
              },
            },
          ],
          width: 260,
          appearance: const DiaryTextAppearance(
            fontFamily: 'HarmonyOSSansSC',
            typography: DiaryTypography(lineHeight: 1.55),
          ),
        );

        var shot = await capture(tester);
        // 两块行内红底均绘制在不透明绿块底之上。
        final redRuns = shot.allHighlightRunsInColumn(44);
        expect(redRuns, hasLength(2));

        // 清除列表块（走兜底模式）的行内红底，验证画布立即清干净无红底残留。
        final listNode = controller.document.nodeAtPath([1])!;
        final clearTx = controller.state.transaction
          ..formatText(listNode, 0, 4, {'bg_color': null});
        controller.apply(clearTx);
        await tester.pump();
        shot = await capture(tester);
        expect(shot.allHighlightRunsInColumn(44), hasLength(1));

        await tearDownEditor(tester, controller);
      },
    );

    testWidgets(
      'custom blockComponentOverrides paints on first frame and clears cleanly',
      (tester) async {
        await ensureHarmonyFont(tester);
        final controller = DiaryEditorController.fromContent(
          jsonEncode({
            'document': {
              'type': 'page',
              'children': [
                paragraph([tinted('abcd', bg: '#FFFF0000')]),
              ],
            },
          }),
        );
        tester.view.physicalSize = const Size(260, 200);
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
              home: RepaintBoundary(
                key: boundaryKey,
                child: Scaffold(
                  body: DiaryEditor(
                    controller: controller,
                    appearance: const DiaryTextAppearance(
                      fontFamily: 'HarmonyOSSansSC',
                      typography: DiaryTypography(lineHeight: 1.55),
                    ),
                    blockComponentOverrides: {
                      'paragraph': af.ParagraphBlockComponentBuilder(),
                    },
                  ),
                ),
              ),
            ),
          ),
        );

        // 单次 pumpWidget 首帧即已渲染红底，无需等第二帧。
        var shot = await capture(tester);
        expect(shot.allHighlightRunsInColumn(12), hasLength(1));

        // 清除最后一个背景色：单帧彻底消失，无旧红底残留。
        final node = controller.document.nodeAtPath([0])!;
        final clearTx = controller.state.transaction
          ..formatText(node, 0, 4, {'bg_color': null});
        controller.apply(clearTx);
        await tester.pump();
        shot = await capture(tester);
        expect(shot.allHighlightRunsInColumn(12), isEmpty);

        await tearDownEditor(tester, controller);
      },
    );

    testWidgets(
      'indented paragraph with mark-only background on leading combining '
      'cluster colors the full leading glyph',
      (tester) async {
        await ensureHarmonyFont(tester);
        final controller = await pump(
          tester,
          [
            paragraph(
              [hidden('e'), tinted('\u0301x', bg: '#FFFF0000')],
              data: {'firstLineIndent': true},
            ),
          ],
          width: 260,
          appearance: const DiaryTextAppearance(
            fontFamily: 'HarmonyOSSansSC',
            typography: DiaryTypography(lineHeight: 1.55, firstLineIndent: 2.0),
          ),
        );

        final shot = await capture(tester);
        // 缩进区（x = 10）无红底；首字 é（紧接 32px 缩进后的 x = 35）与 x 均着红。
        expect(shot.allHighlightRunsInColumn(10), isEmpty);
        expect(shot.allHighlightRunsInColumn(35), hasLength(1));
        expect(shot.allHighlightRunsInColumn(44), hasLength(1));
        await tearDownEditor(tester, controller);
      },
    );

    testWidgets(
      'tight line height does not crop non-overlapping left band chained '
      'through a non-overlapping middle band',
      (tester) async {
        await ensureHarmonyFont(tester);
        final controller = await pump(
          tester,
          [
            paragraph([
              tinted('WW', size: 'small', bg: '#FFFF0000'),
              tinted('WWWW', size: 'small', bg: '#FF0000FF'),
              plain('\n'),
              tinted('WWWW', size: 'small', bg: '#FF00AA00'),
              tinted('WW', size: 'large', bg: '#FFFF00FF'),
            ]),
          ],
          width: 360,
          appearance: const DiaryTextAppearance(
            fontFamily: 'HarmonyOSSansSC',
            typography: DiaryTypography(fontSize: 32, lineHeight: 1.0),
          ),
        );

        final shot = await capture(tester);
        // 左侧红带（x = 12）与下方绿带并不重叠，其下沿应显著低于被品红截断的蓝带（x = 90）。
        final redRun = shot.allHighlightRunsInColumn(12).single;
        final blueRuns = <_Run>[];
        int? bStart;
        for (var y = 0; y < 80; y++) {
          final c = shot.color(90, y);
          final r = (c >> 24) & 0xFF;
          final g = (c >> 16) & 0xFF;
          final b = (c >> 8) & 0xFF;
          final isBlue = b > 200 && r < 40 && g < 40;
          if (isBlue && bStart == null) {
            bStart = y;
          } else if (!isBlue && bStart != null) {
            blueRuns.add(_Run(90, bStart, y - 1));
            bStart = null;
          }
        }
        expect(blueRuns, hasLength(1));
        expect(redRun.bottom, greaterThan(blueRuns.single.bottom + 1));
        await tearDownEditor(tester, controller);
      },
    );

    testWidgets(
      'inline code adjacent to semi-transparent highlight stays seam-free '
      'under outer compositor fractional translation',
      (tester) async {
        await ensureHarmonyFont(tester);
        final controller = DiaryEditorController.fromContent(
          jsonEncode({
            'document': {
              'type': 'page',
              'children': [
                paragraph([
                  {
                    'insert': 'abc',
                    'attributes': {'code': true, 'font_color': clear},
                  },
                  tinted('abc', bg: '#66FF0000'),
                ]),
              ],
            },
          }),
        );
        tester.view.physicalSize = const Size(260, 200);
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
              home: RepaintBoundary(
                key: boundaryKey,
                child: Scaffold(
                  body: Transform.translate(
                    offset: const Offset(0.5, 0),
                    child: RepaintBoundary(
                      child: DiaryEditor(
                        controller: controller,
                        appearance: const DiaryTextAppearance(
                          fontFamily: 'HarmonyOSSansSC',
                          typography: DiaryTypography(
                            fontSize: 15.3,
                            lineHeight: 1.55,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final shot = await capture(tester);
        final painted = <int>[];
        for (var x = 5; x < 120; x++) {
          final c = shot.color(x, 12);
          if (c == shot.page) {
            if (painted.isNotEmpty) break;
            continue;
          }
          painted.add(c);
        }
        expect(painted.length, greaterThan(20));
        final codeColor = painted.first;
        final redColor = painted.last;
        expect(codeColor, isNot(redColor));
        // 外层合成平移 0.5px 下，交界依然只有纯代码色与纯红底两种颜色，无第三种浅竖线。
        expect(painted.toSet(), {codeColor, redColor});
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

  List<_Run> allHighlightRunsInColumn(int x) {
    final runs = <_Run>[];
    int? start;
    for (var y = 0; y < height; y++) {
      final painted = isHighlight(x, y);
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
