import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/todos/widgets/todo_habit_editor_preview.dart';
import 'package:node_diary/ui/todos/widgets/todo_habit_editor_sheet.dart';
import 'package:node_diary/ui/todos/widgets/todo_habit_motion.dart';

import '../../support/expressive_test_theme.dart';

/// 打卡编辑面板：模板起手、实时预览、保存的结果、不完整时不能保存（明暗双主题）。

Future<Future<TodoHabitEditResult?>> _open(
  WidgetTester tester, {
  String? title,
  TodoHabit? initial,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = const Size(420, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late BuildContext host;
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('zh'),
      theme: expressiveTestTheme(brightness),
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

HabitPressable _saveButton(WidgetTester tester) =>
    tester.widget<HabitPressable>(find.widgetWithText(HabitPressable, '保存'));

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('点“喝水”模板后实时预览更新并保存为 2000 ml（${brightness.name}）', (
      tester,
    ) async {
      final result = await _open(tester, brightness: brightness);
      expect(_saveButton(tester).onTap, isNull, reason: '名字还空着');
      expect(find.byType(TodoHabitEditorPreview), findsOneWidget);
      // 空白新建默认只展开首行 8 个图标与首行 7 个颜色，输入框不带全局 OutlineInputBorder。
      final nameField = tester.widget<TextField>(find.byType(TextField).first);
      expect(nameField.decoration?.enabledBorder, InputBorder.none);
      expect(nameField.decoration?.focusedBorder, InputBorder.none);
      expect(find.text('更多图标'), findsOneWidget);
      expect(find.text('更多颜色'), findsOneWidget);
      expect(find.bySemanticsLabel('code'), findsNothing);
      expect(find.bySemanticsLabel('灰'), findsNothing);

      await tester.tap(find.text('喝水 2000 ml'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(TodoHabitEditorPreview),
          matching: find.text('/ 2000 ml'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.widgetWithText(HabitPressable, '保存'));
      await tester.pumpAndSettle();
      final saved = await result;
      expect(saved!.title, '喝水');
      expect(saved.habit.kind, TodoHabitKind.amount);
      expect(saved.habit.goal, 2000);
      expect(saved.habit.unit, 'ml');
      expect(saved.habit.presets, <double>[250, 500]);
    });
  }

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
    expect(_saveButton(tester).onTap, isNull);

    await tester.enterText(find.widgetWithText(TextField, '数值'), '8');
    await tester.pump();
    expect(_saveButton(tester).onTap, isNotNull);
    await tester.tap(find.widgetWithText(HabitPressable, '保存'));
    await tester.pumpAndSettle();
    expect((await result)!.habit.goal, 8);
  });
}
