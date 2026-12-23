// 真路由与业务返回值；仅模拟平台视图通道，不把选中一行当作用户已确认。
import 'package:flutter/cupertino.dart'
    show CupertinoDatePicker, CupertinoDatePickerMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/day_start_settings.dart';
import 'package:node_diary/core/services/ios_liquid_glass_platform.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/widgets/publish_time_picker.dart';
import 'package:node_diary/ui/todos/widgets/todo_time_picker.dart';
import 'package:node_diary/ui/widgets/app_modal/app_date_time_picker.dart';

import '../../../support/expressive_test_theme.dart';
import '../../../support/ios_liquid_glass_harness.dart';

final _ios = TargetPlatformVariant.only(TargetPlatform.iOS);
final _wheel = find.byType(CupertinoDatePicker);

Future<BuildContext> _pump(
  WidgetTester tester, {
  Brightness brightness = Brightness.light,
  bool highContrast = false,
  bool enabled = true,
  String lang = 'en',
  double textScale = 1,
  Size size = const Size(402, 844),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        locale: Locale(lang),
        theme: expressiveTestTheme(brightness),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            highContrast: highContrast,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: const Scaffold(body: SizedBox.shrink()),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final context = tester.element(find.byType(Scaffold));
  final settings = await ProviderScope.containerOf(
    context,
    listen: false,
  ).read(settingsServiceProvider.future);
  await settings.setIosLiquidGlassEnabled(enabled);
  await tester.pumpAndSettle();
  return context;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  late GlassIslandHarness harness;
  setUp(() {
    harness = GlassIslandHarness()..install();
    // 模拟引擎只支持玻璃视图、不能呈现系统控制器，专测 Flutter 回退。
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.jotsy.diary/ios_liquid_glass'),
          (_) async => null,
        );
  });
  tearDown(IosLiquidGlassPlatform.debugReset);

  for (final brightness in Brightness.values) {
    testWidgets('$brightness 早年发表日期和 24 小时时刻依次确认，同分钟保留原秒数', (tester) async {
      final context = await _pump(tester, brightness: brightness);
      final before = DateTime(1895, 5, 25, 21, 34, 45, 123);
      final result = showPublishTimePicker(context, current: before);
      await tester.pumpAndSettle();
      final date = tester.widget<CupertinoDatePicker>(_wheel);
      expect(date.mode, CupertinoDatePickerMode.date);
      expect(date.minimumDate, DateTime(1895, 5, 25));
      expect(date.minimumYear, 1895);
      expect(date.maximumDate, DateUtils.dateOnly(DateTime.now()));
      expect(harness.backgrounds.single['dark'], brightness == Brightness.dark);
      expect(harness.backgrounds.single['topCornersOnly'], true);
      expect(tester.getSize(find.byType(UiKitView)).width, 402);
      expect(tester.getSize(_wheel).width, 400);
      await _tap(tester, find.text('Confirm'));
      final clock = tester.widget<CupertinoDatePicker>(_wheel);
      expect(clock.mode, CupertinoDatePickerMode.time);
      expect(clock.use24hFormat, isTrue);
      expect(clock.initialDateTime.hour, 21);
      await _tap(tester, find.text('Confirm'));
      expect(await result, same(before));
      expect(_wheel, findsNothing);
    }, variant: _ios);
  }

  testWidgets('滚轮暂选跨日时间不提前提交，确认后仍按原始墙钟写入并提示逻辑日', (tester) async {
    final context = await _pump(tester, lang: 'zh');
    final values = <DateTime?>[];
    showPublishTimePicker(
      context,
      current: DateTime(2025, 5, 25, 21, 34),
      boundary: const DayBoundary(startHour: 4),
    ).then(values.add);
    await tester.pumpAndSettle();
    await _tap(tester, find.text('确认'));
    tester
        .widget<CupertinoDatePicker>(_wheel)
        .onDateTimeChanged(DateTime(2000, 1, 1, 1, 30));
    await tester.pump();
    expect(values, isEmpty);
    await _tap(tester, find.text('确认'));
    expect(values, [DateTime(2025, 5, 25, 1, 30)]);
    expect(find.textContaining('04:00'), findsOneWidget);
    expect(find.textContaining('5月24日'), findsOneWidget);
  }, variant: _ios);

  testWidgets('修改日期后取消第二步，不向发布页返回半个结果', (tester) async {
    final context = await _pump(tester);
    final result = showPublishTimePicker(
      context,
      current: DateTime(2024, 1, 1),
    );
    await tester.pumpAndSettle();
    tester
        .widget<CupertinoDatePicker>(_wheel)
        .onDateTimeChanged(DateTime(2024, 2, 29));
    await _tap(tester, find.text('Confirm'));
    await _tap(tester, find.text('Cancel'));
    expect(await result, isNull);
  }, variant: _ios);

  testWidgets('切到日历时沿用暂选日期、去掉时分且保持日期上下限', (tester) async {
    final context = await _pump(tester);
    final result = showAppDatePicker(
      context: context,
      initialDate: DateTime(2024, 2, 28, 7),
      firstDate: DateTime(2024, 2, 28, 11),
      lastDate: DateTime(2024, 2, 29, 15),
    );
    await tester.pumpAndSettle();
    final wheel = tester.widget<CupertinoDatePicker>(_wheel);
    expect(wheel.minimumDate, DateTime(2024, 2, 28));
    expect(wheel.maximumDate, DateTime(2024, 2, 29));
    wheel.onDateTimeChanged(DateTime(2024, 2, 29));
    await _tap(
      tester,
      find.byTooltip(MaterialLocalizations.of(context).calendarModeButtonLabel),
    );
    expect(_wheel, findsNothing);
    final dialog = tester.widget<DatePickerDialog>(
      find.byType(DatePickerDialog),
    );
    expect(dialog.initialDate, DateTime(2024, 2, 29));
    expect(dialog.firstDate, DateTime(2024, 2, 28));
    expect(dialog.lastDate, DateTime(2024, 2, 29));
    await _tap(tester, find.text('OK'));
    expect(await result, DateTime(2024, 2, 29));
  }, variant: _ios);

  testWidgets('切到手输时保留暂选时分和强制 24 小时制，取消返回空', (tester) async {
    final context = await _pump(tester);
    final result = showAppTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 8, minute: 12),
      force24Hour: true,
    );
    await tester.pumpAndSettle();
    tester
        .widget<CupertinoDatePicker>(_wheel)
        .onDateTimeChanged(DateTime(2000, 1, 1, 23, 59));
    await _tap(
      tester,
      find.byTooltip(
        MaterialLocalizations.of(context).inputTimeModeButtonLabel,
      ),
    );
    final finder = find.byType(TimePickerDialog);
    final dialog = tester.widget<TimePickerDialog>(finder);
    expect(dialog.initialTime, const TimeOfDay(hour: 23, minute: 59));
    expect(dialog.initialEntryMode, TimePickerEntryMode.input);
    expect(MediaQuery.alwaysUse24HourFormatOf(tester.element(finder)), isTrue);
    await _tap(tester, find.text('Cancel'));
    expect(await result, isNull);
  }, variant: _ios);

  testWidgets('待办按地区显示 12 小时制，实际滚动分钟列并确认返回整数分钟', (tester) async {
    final context = await _pump(tester);
    final result = pickTodoTime(context, 20 * 60 + 15);
    await tester.pumpAndSettle();
    expect(tester.widget<CupertinoDatePicker>(_wheel).use24hFormat, isFalse);
    // 冒号本身也是一列，按当前显示的分钟文本定位可滚动列。
    await tester.drag(find.text('15'), const Offset(0, -64));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Confirm'));
    expect(await result, inInclusiveRange(20 * 60 + 16, 20 * 60 + 19));
  }, variant: _ios);

  testWidgets('窄屏、俄语大字下标题可换行且确认可滚动触达', (tester) async {
    final context = await _pump(
      tester,
      lang: 'ru',
      textScale: 1.7,
      size: const Size(320, 390),
    );
    final result = showPublishTimePicker(
      context,
      current: DateTime(2025, 1, 1),
    );
    await tester.pumpAndSettle();
    await _tap(tester, find.text(context.l10n.commonConfirm));
    await _tap(tester, find.text(context.l10n.commonCancel));
    expect(await result, isNull);
    expect(tester.takeException(), isNull);
  }, variant: _ios);

  for (final contrast in [true, false]) {
    testWidgets('${contrast ? '高对比度' : '关闭开关'}不创建滚轮或平台视图，保留原时钟', (
      tester,
    ) async {
      final context = await _pump(
        tester,
        highContrast: contrast,
        enabled: contrast,
      );
      final result = pickTodoTime(context, 530);
      await tester.pumpAndSettle();
      expect(_wheel, findsNothing);
      expect(harness.backgrounds, isEmpty);
      expect(find.byType(TimePickerDialog), findsOneWidget);
      await _tap(tester, find.text('OK'));
      expect(await result, 530);
    }, variant: _ios);
  }
}
