import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:node_diary/ui/diaries/models/diary_text_style_options.dart';

import 'diary_export_pdf_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (var level = 1; level <= 6; level++) {
    test(
      'PDF keeps text color and translucent background in H$level',
      () async {
        final bytes = await exportPdfOps(<dynamic>[
          <String, dynamic>{
            'insert': '彩色标题',
            'attributes': <String, dynamic>{
              'color': '#FF0000FF',
              'background': '#80FF0000',
              'bold': true,
              'underline': true,
              'strike': true,
            },
          },
          <String, dynamic>{
            'insert': '\n',
            'attributes': <String, dynamic>{'header': level},
          },
          <String, dynamic>{'insert': '普通正文\n'},
        ]);

        // 核对实际 PDF 绘制流：仅检查预处理后的 Delta 无法发现插件随后
        // 又用标题默认样式覆盖行内样式的回归。半透明红底已叠到白纸上。
        final commands = pdfPageCommands(bytes);
        expect(commands, contains('0 0 1 rg'));
        expect(commands, contains('1 0.49804 0.49804 rg'));
      },
    );
  }

  test('PDF keeps mixed heading runs separate and does not style the next '
      'paragraph', () async {
    final bytes = await exportPdfOps(
      <dynamic>[
        <String, dynamic>{'insert': 'Plain '},
        <String, dynamic>{
          'insert': 'Styled',
          'attributes': <String, dynamic>{
            'color': '#FF0000FF',
            'background': '#80FF0000',
            'bold': true,
            'underline': true,
            'strike': true,
          },
        },
        <String, dynamic>{
          'insert': ' Link',
          'attributes': <String, dynamic>{
            'link': 'https://example.com/heading',
            'color': '#FF008000',
          },
        },
        <String, dynamic>{
          'insert': '\n',
          'attributes': <String, dynamic>{'header': 2, 'align': 'center'},
        },
        <String, dynamic>{'insert': 'Body\n'},
      ],
      // PDF 的标准字体让正文直接用 ASCII 写入，便于把每个片段的字重与
      // 字号对应到实际的字体资源；上面的六级测试另覆盖内置中文字体。
      fonts: await pdfAsciiFonts(),
    );
    final commands = pdfPageCommands(bytes);
    final pdf = latin1.decode(bytes);
    final plain = pdfTextRun(commands, 'Plain');
    final styled = pdfTextRun(commands, 'Styled');
    final link = pdfTextRun(commands, 'Link');
    final body = pdfTextRun(commands, 'Body');
    // 二级标题为正文字号乘与编辑器同一组倍数，整行加粗。
    expect(plain.size, closeTo(12 * kDiaryHeadingScales[1], 0.001));
    expect(styled.size, plain.size);
    expect(link.size, plain.size);
    expect(body.size, 12);
    expect(body.font, isNot(plain.font));
    expect(pdfFontName(pdf, plain.font), 'Helvetica-Bold');
    expect(pdfFontName(pdf, styled.font), 'Helvetica-Bold');
    expect(pdfFontName(pdf, body.font), 'Helvetica');
    expect(commands, contains('0 0 1 rg'));
    expect(commands, contains('0 0.50196 0 rg'));
    // 两条样式装饰线 + 链接的下划线；未格式化片段和下一段不多画线。
    expect(RegExp(r'\bl\s*S\b').allMatches(commands), hasLength(3));
    expect(pdf, contains('https://example.com/heading'));
  });

  test('PDF exports empty and consecutive headings without dropping body '
      'text', () async {
    final bytes = await exportPdfOps(<dynamic>[
      <String, dynamic>{
        'insert': '\n',
        'attributes': <String, dynamic>{'header': 1},
      },
      <String, dynamic>{'insert': 'First\nSecond'},
      <String, dynamic>{
        'insert': '\n',
        'attributes': <String, dynamic>{'header': 3, 'indent': 1},
      },
      <String, dynamic>{'insert': 'Body\n'},
    ], fonts: await pdfAsciiFonts());
    final commands = pdfPageCommands(bytes);
    expect(pdfTextRun(commands, 'First').size, 12);
    expect(
      pdfTextRun(commands, 'Second').size,
      closeTo(12 * kDiaryHeadingScales[2], 0.001),
    );
    expect(pdfTextRun(commands, 'Body').size, 12);
  });

  test('PDF preserves different formats on repeated heading text', () async {
    final bytes = await exportPdfOps(<dynamic>[
      for (final color in <String>['#FFFF0000', '#FF0000FF']) ...<dynamic>[
        <String, dynamic>{
          'insert': 'Repeated',
          'attributes': <String, dynamic>{'color': color},
        },
        <String, dynamic>{
          'insert': '\n',
          'attributes': <String, dynamic>{'header': 1},
        },
      ],
    ], fonts: await pdfAsciiFonts());
    final commands = pdfPageCommands(bytes);
    expect(RegExp(r'\(Repeated\)').allMatches(commands), hasLength(2));
    expect(commands, contains('1 0 0 rg'));
    expect(commands, contains('0 0 1 rg'));
  });

  test('PDF headings are bold and shrink level by level like the editor, '
      'down to below the body size at H6', () async {
    final bytes = await exportPdfOps(<dynamic>[
      for (var level = 1; level <= 6; level++) ...<dynamic>[
        <String, dynamic>{'insert': 'Level$level'},
        <String, dynamic>{
          'insert': '\n',
          'attributes': <String, dynamic>{'header': level},
        },
      ],
    ], fonts: await pdfAsciiFonts());
    final commands = pdfPageCommands(bytes);
    final pdf = latin1.decode(bytes);
    final runs = <({String font, double size})>[
      for (var level = 1; level <= 6; level++)
        pdfTextRun(commands, 'Level$level'),
    ];
    expect(
      <double>[for (final run in runs) run.size],
      <Matcher>[
        for (final scale in kDiaryHeadingScales) closeTo(12 * scale, 0.001),
      ],
    );
    for (final run in runs) {
      expect(pdfFontName(pdf, run.font), 'Helvetica-Bold');
    }
  });

  test('PDF sizes text by the size levels and keeps unknown numeric sizes '
      'at the size of their block, like the editor', () async {
    final bytes = await exportPdfOps(<dynamic>[
      <String, dynamic>{
        'insert': 'Huge',
        'attributes': <String, dynamic>{'size': 'huge'},
      },
      <String, dynamic>{
        'insert': ' Numeric',
        'attributes': <String, dynamic>{'size': '30'},
      },
      <String, dynamic>{'insert': '\n'},
    ], fonts: await pdfAsciiFonts());
    final commands = pdfPageCommands(bytes);
    expect(pdfTextRun(commands, 'Huge').size, closeTo(18, 0.001));
    expect(pdfTextRun(commands, 'Numeric').size, 12);
  });
}
