import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/ui/widgets/date_auto_format_formatter.dart';

TextEditingValue _typeChar(
  DateAutoFormatFormatter formatter,
  TextEditingValue current,
  String char,
) {
  final start = current.selection.isValid
      ? current.selection.start
      : current.text.length;
  final end = current.selection.isValid
      ? current.selection.end
      : current.text.length;
  final nextText = current.text.replaceRange(start, end, char);
  final next = TextEditingValue(
    text: nextText,
    selection: TextSelection.collapsed(offset: start + char.length),
  );
  return formatter.formatEditUpdate(current, next);
}

TextEditingValue _backspace(
  DateAutoFormatFormatter formatter,
  TextEditingValue current,
) {
  final offset = current.selection.extentOffset;
  if (offset <= 0) return current;
  final nextText =
      current.text.substring(0, offset - 1) + current.text.substring(offset);
  final next = TextEditingValue(
    text: nextText,
    selection: TextSelection.collapsed(offset: offset - 1),
  );
  return formatter.formatEditUpdate(current, next);
}

void main() {
  group('DateAutoFormatFormatter (ymd /)', () {
    const formatter = DateAutoFormatFormatter(DateInputFormatSpec.ymdSlash);

    test('auto-inserts slashes after year and month and caps at 8 digits', () {
      var value = TextEditingValue.empty;
      final expected = <(String, String, int)>[
        ('2', '2', 1),
        ('0', '20', 2),
        ('2', '202', 3),
        ('6', '2026/', 5),
        ('0', '2026/0', 6),
        ('3', '2026/03/', 8),
        ('1', '2026/03/1', 9),
        ('5', '2026/03/15', 10),
        ('9', '2026/03/15', 10),
      ];
      for (final (ch, text, offset) in expected) {
        value = _typeChar(formatter, value, ch);
        expect(value.text, text);
        expect(value.selection, TextSelection.collapsed(offset: offset));
      }
    });

    test(
      'pads single-digit month on manual separator and ignores duplicate',
      () {
        var value = TextEditingValue.empty;
        for (final ch in <String>['2', '0', '2', '6']) {
          value = _typeChar(formatter, value, ch);
        }
        expect(value.text, '2026/');

        // 紧跟自动斜杠再敲斜杠不会产生双斜杠。
        value = _typeChar(formatter, value, '/');
        expect(value.text, '2026/');
        expect(value.selection, const TextSelection.collapsed(offset: 5));

        // 输入 1 位月份后手敲分隔符（含全角/短横线）自动补零并进入日输入。
        value = _typeChar(formatter, value, '3');
        expect(value.text, '2026/3');
        value = _typeChar(formatter, value, '/');
        expect(value.text, '2026/03/');
        expect(value.selection, const TextSelection.collapsed(offset: 8));

        // 输入单日不补零也能被解析器识别。
        value = _typeChar(formatter, value, '5');
        expect(value.text, '2026/03/5');
        expect(
          DateInputFormatSpec.ymdSlash.parse(value.text),
          DateTime(2026, 3, 5),
        );
      },
    );

    test('backspacing across auto-inserted slashes never gets stuck', () {
      var value = const TextEditingValue(
        text: '2026/03/15',
        selection: TextSelection.collapsed(offset: 10),
      );
      final steps = <(String, int)>[
        ('2026/03/1', 9),
        ('2026/03/', 8),
        ('2026/0', 6),
        ('2026/', 5),
        ('202', 3),
        ('20', 2),
        ('2', 1),
        ('', 0),
      ];
      for (final (text, offset) in steps) {
        value = _backspace(formatter, value);
        expect(value.text, text);
        expect(value.selection, TextSelection.collapsed(offset: offset));
      }
    });

    test(
      'normalizes pasted dates with dashes, dots, or full-selection replace',
      () {
        final pasted = formatter.formatEditUpdate(
          TextEditingValue.empty,
          const TextEditingValue(
            text: '2026-3-5',
            selection: TextSelection.collapsed(offset: 8),
          ),
        );
        expect(pasted.text, '2026/03/05');
        expect(pasted.selection, const TextSelection.collapsed(offset: 10));

        // 全选旧日期后粘贴较短的带分隔符日期也能正确规整。
        final replaced = formatter.formatEditUpdate(
          const TextEditingValue(
            text: '2026/10/28',
            selection: TextSelection(baseOffset: 0, extentOffset: 10),
          ),
          const TextEditingValue(
            text: '2025-3-5',
            selection: TextSelection.collapsed(offset: 8),
          ),
        );
        expect(replaced.text, '2025/03/05');

        // 纯 8 位数字粘贴同样自动分段。
        final digitsPaste = formatter.formatEditUpdate(
          TextEditingValue.empty,
          const TextEditingValue(
            text: '20260315',
            selection: TextSelection.collapsed(offset: 8),
          ),
        );
        expect(digitsPaste.text, '2026/03/15');
      },
    );
  });

  group('DateAutoFormatFormatter (mdy / and dmy .)', () {
    test('supports en mm/dd/yyyy auto-splitting and ISO paste', () {
      const spec = DateInputFormatSpec(
        order: DateFieldOrder.mdy,
        separator: '/',
        hintText: 'mm/dd/yyyy',
      );
      const formatter = DateAutoFormatFormatter(spec);
      var value = TextEditingValue.empty;
      for (final ch in <String>['0', '3']) {
        value = _typeChar(formatter, value, ch);
      }
      expect(value.text, '03/');
      for (final ch in <String>['1', '5']) {
        value = _typeChar(formatter, value, ch);
      }
      expect(value.text, '03/15/');
      for (final ch in <String>['2', '0', '2', '6']) {
        value = _typeChar(formatter, value, ch);
      }
      expect(value.text, '03/15/2026');
      expect(spec.parse(value.text), DateTime(2026, 3, 15));

      final isoPaste = formatter.formatEditUpdate(
        TextEditingValue.empty,
        const TextEditingValue(
          text: '2026-03-15',
          selection: TextSelection.collapsed(offset: 10),
        ),
      );
      expect(isoPaste.text, '03/15/2026');
    });

    test('supports ru dd.mm.yyyy auto-splitting with dot separator', () {
      const spec = DateInputFormatSpec(
        order: DateFieldOrder.dmy,
        separator: '.',
        hintText: 'дд.мм.гггг',
      );
      const formatter = DateAutoFormatFormatter(spec);
      var value = TextEditingValue.empty;
      for (final ch in <String>['1', '5']) {
        value = _typeChar(formatter, value, ch);
      }
      expect(value.text, '15.');
      value = _backspace(formatter, value);
      expect(value.text, '1');
      value = _typeChar(formatter, value, '5');
      expect(value.text, '15.');
      for (final ch in <String>['0', '3', '2', '0', '2', '6']) {
        value = _typeChar(formatter, value, ch);
      }
      expect(value.text, '15.03.2026');
      expect(spec.parse(value.text), DateTime(2026, 3, 15));
    });
  });

  group('DateInputFormatSpec', () {
    test('rejects invalid calendar dates and short years', () {
      expect(
        DateInputFormatSpec.ymdSlash.parse('2024/02/29'),
        DateTime(2024, 2, 29),
      );
      expect(DateInputFormatSpec.ymdSlash.parse('2026/02/29'), isNull);
      expect(DateInputFormatSpec.ymdSlash.parse('2026/02/30'), isNull);
      expect(DateInputFormatSpec.ymdSlash.parse('2026/13/01'), isNull);
      expect(DateInputFormatSpec.ymdSlash.parse('26/03/15'), isNull);
    });

    testWidgets('derives order and separator for zh, ja, en and ru locales', (
      tester,
    ) async {
      final cases = <(Locale, DateFieldOrder, String)>[
        (const Locale('zh'), DateFieldOrder.ymd, '/'),
        (const Locale('ja'), DateFieldOrder.ymd, '/'),
        (const Locale('en'), DateFieldOrder.mdy, '/'),
        (const Locale('ru'), DateFieldOrder.dmy, '.'),
      ];
      for (final (locale, order, sep) in cases) {
        late DateInputFormatSpec derived;
        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            supportedLocales: const <Locale>[
              Locale('en'),
              Locale('zh'),
              Locale('ja'),
              Locale('ru'),
            ],
            home: Builder(
              builder: (BuildContext context) {
                derived = DateInputFormatSpec.of(
                  MaterialLocalizations.of(context),
                );
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        expect(derived.order, order, reason: locale.languageCode);
        expect(derived.separator, sep, reason: locale.languageCode);
      }
    });
  });
}
