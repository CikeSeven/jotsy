import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/todos/widgets/todo_habit_editor_sheet.dart';

import '../../support/expressive_test_theme.dart';

/// 打卡编辑面板：模板起手、保存的结果、不完整时不能保存。

Future<Future<TodoHabitEditResult?>> _open(
  WidgetTester tester, {
  String? title,
  TodoHabit? initial,
}) async {
  tester.view.physicalSize = const Size(420, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late BuildContext host;
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('zh'),
      theme: expressiveTestTheme(Brightness.light),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (BuildContext context) {
            host = context;
            return const SizedBox.expand();
          },
        ),
      ),
    ),
  );
  final result = showTodoHabitEditorSheet(
    host,
    initialTitle: title,
    initial: initial,
  );
  await tester.pumpAndSettle();
  return result;
}

TextButton _saveButton(WidgetTester tester) =>
    tester.widget<TextButton>(find.widgetWithText(TextButton, '保存'));

void main() {
  testWidgets('点“喝水”模板后保存，得到计量 2000 ml 的打卡', (tester) async {
    final result = await _open(tester);
    expect(_saveButton(tester).onPressed, isNull, reason: '名字还空着');

    await tester.tap(find.widgetWithText(ActionChip, '喝水'));
    await tester.pumpAndSettle();
    expect(find.text('每天 · 至少 2000 ml'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, '保存'));
    await tester.pumpAndSettle();
    final saved = await result;
    expect(saved!.title, '喝水');
    expect(saved.habit.kind, TodoHabitKind.amount);
    expect(saved.habit.goal, 2000);
    expect(saved.habit.unit, 'ml');
    expect(saved.habit.presets, <double>[250, 500]);
  });

  testWidgets('计量的目标清空后不能保存，填回正数后可以', (tester) async {
    final result = await _open(
      tester,
      title: '跑步',
      initial: TodoHabit(kind: TodoHabitKind.amount, goal: 5, unit: 'km'),
    );
    expect(find.text('编辑打卡'), findsOneWidget);
    final goalField = find.widgetWithText(TextField, '5');
    await tester.enterText(goalField, '');
    await tester.pump();
    expect(_saveButton(tester).onPressed, isNull);

    await tester.enterText(find.widgetWithText(TextField, '数值'), '8');
    await tester.pump();
    expect(_saveButton(tester).onPressed, isNotNull);
    await tester.tap(find.widgetWithText(TextButton, '保存'));
    await tester.pumpAndSettle();
    expect((await result)!.habit.goal, 8);
  });
}
