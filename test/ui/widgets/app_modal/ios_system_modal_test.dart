// 用真实 Flutter 路由验证原生请求、动作和取消；通道刻意延迟回包，模拟系统面板停留。
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/ios_liquid_glass_platform.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/sections/diary_head_section.dart';
import 'package:node_diary/ui/diaries/sections/diary_view_options_menu.dart';
import 'package:node_diary/ui/diaries/widgets/publish_time_picker.dart';
import 'package:node_diary/ui/todos/widgets/todo_due_sheet.dart';
import 'package:node_diary/ui/widgets/app_modal/app_date_time_picker.dart';
import 'package:node_diary/ui/widgets/app_modal/app_dialog.dart';
import 'package:node_diary/ui/widgets/expressive_menu/expressive_menu.dart';

import '../../../support/ios_liquid_glass_harness.dart';

final _ios = TargetPlatformVariant.only(TargetPlatform.iOS);
const _channel = MethodChannel('com.jotsy.diary/ios_liquid_glass');

void main() {
  late GlassIslandHarness harness;
  late List<Map> requests;
  late List<int> dismissals;
  late Completer<Map?> result;
  setUp(() {
    harness = GlassIslandHarness()..install();
    requests = [];
    dismissals = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          final payload = call.arguments as Map;
          if (call.method == 'dismissModal') {
            dismissals.add(payload['id'] as int);
            return null;
          }
          expect(call.method, 'presentModal');
          requests.add(payload);
          result = Completer<Map?>();
          return result.future;
        });
  });
  tearDown(IosLiquidGlassPlatform.debugReset);

  Future<BuildContext> host(
    WidgetTester tester, {
    Brightness brightness = Brightness.light,
  }) async {
    await pumpGlassIsland(tester, const Text('home'), brightness: brightness);
    final context = tester.element(find.text('home'));
    await ProviderScope.containerOf(
      context,
      listen: false,
    ).read(settingsServiceProvider.future);
    await tester.pumpAndSettle();
    return context;
  }

  Future<bool?> confirm(BuildContext context) => showAppDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(c.l10n.autoT0070),
      content: Text(c.l10n.autoT0084('1')),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: Text(c.l10n.commonCancel),
        ),
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(c).colorScheme.error,
          ),
          onPressed: () => Navigator.pop(c, true),
          child: Text(c.l10n.commonDelete),
        ),
      ],
    ),
  );

  for (final brightness in Brightness.values) {
    testWidgets('系统删除框没有 Flutter 按钮或二次压暗，取消和确认各返回一次 $brightness', (
      tester,
    ) async {
      final context = await host(tester, brightness: brightness);
      for (final index in [0, 1]) {
        final future = confirm(context);
        await tester.pumpAndSettle();
        final request = requests.last;
        expect(request['kind'], 'alert');
        expect(request['dark'], brightness == Brightness.dark);
        final actions = request['actions'] as List;
        expect(actions.first['cancel'], true);
        expect(actions.last['destructive'], true);
        expect(find.byType(TextButton), findsNothing);
        expect(find.byType(UiKitView), findsNothing);
        expect(
          tester
                  .widgetList<ModalBarrier>(find.byType(ModalBarrier))
                  .last
                  .color
                  ?.a ??
              0,
          0,
        );
        result.complete({'value': index});
        await tester.pumpAndSettle();
        expect(await future, index == 1);
      }
      expect(dismissals, isEmpty);
    }, variant: _ios);
  }

  testWidgets('关闭路由后迟到的原生删除不能关闭下一页', (tester) async {
    final context = await host(tester);
    final first = confirm(context);
    await tester.pumpAndSettle();
    final stale = result;
    Navigator.pop(context);
    await tester.pumpAndSettle();
    expect(await first, isNull);
    expect(dismissals, [requests.single['id']]);
    final next = confirm(context);
    await tester.pumpAndSettle();
    stale.complete({'value': 1});
    await tester.pumpAndSettle();
    expect(Navigator.canPop(context), isTrue);
    result.complete({});
    await tester.pumpAndSettle();
    expect(await next, isNull);
  }, variant: _ios);

  testWidgets('原生不可用仅回退一次且不再继承 MD3 按压变形', (tester) async {
    final context = await host(tester);
    final future = confirm(context);
    await tester.pumpAndSettle();
    result.complete(null);
    await tester.pumpAndSettle();
    final cancel = find.text(context.l10n.commonCancel);
    final style = TextButtonTheme.of(tester.element(cancel)).style!;
    expect(
      style.shape!.resolve({WidgetState.pressed}),
      style.shape!.resolve({}),
    );
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(await future, isFalse);
    expect(requests, hasLength(1));
  }, variant: _ios);

  testWidgets('带自定义读屏标签的确认保留 Flutter 语义', (tester) async {
    final context = await host(tester);
    final semantics = tester.ensureSemantics();
    final future = showAppDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove?', semanticsLabel: 'Remove diary?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(requests, isEmpty);
    expect(find.bySemanticsLabel('Remove diary?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await future, false);
    semantics.dispose();
  }, variant: _ios);

  testWidgets('选择器被另一页覆盖后取消且不处理迟到结果', (tester) async {
    final context = await host(tester);
    final future = showAppTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 8, minute: 30),
    );
    await tester.pumpAndSettle();
    final pending = result;
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => const Scaffold(body: Text('next'))),
      ),
    );
    await tester.pumpAndSettle();
    expect(await future, isNull);
    expect(dismissals, [requests.single['id']]);

    pending.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('next'), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
  }, variant: _ios);

  testWidgets('发表时间按公历和 24 小时墙钟依次呈现；取消第二步不提交日期', (tester) async {
    final context = await host(tester);
    final before = DateTime(1895, 5, 25, 21, 34, 45);
    for (final cancel in [true, false]) {
      final future = showPublishTimePicker(context, current: before);
      await tester.pumpAndSettle();
      expect(requests.last['kind'], 'date');
      expect(requests.last['first'], [1895, 5, 25]);
      expect(find.byType(BottomSheet), findsNothing);
      result.complete({
        'value': [1895, 5, cancel ? 26 : 25],
      });
      await tester.pumpAndSettle();
      expect(requests.last['kind'], 'time');
      expect(requests.last['initial'], [21, 34]);
      expect(requests.last['use24Hour'], true);
      result.complete(
        cancel
            ? {}
            : {
                'value': [21, 34],
              },
      );
      await tester.pumpAndSettle();
      expect(await future, cancel ? isNull : same(before));
    }
    expect(harness.backgrounds, isEmpty);
  }, variant: _ios);

  testWidgets('拒绝越界与无效日历回包，下拉取消不转入另一套选择器', (tester) async {
    final context = await host(tester);
    for (final raw in [
      null,
      [2025, 2, 29],
      [2024, 12, 31],
      [2026, 1, 1],
    ]) {
      final future = showAppDatePicker(
        context: context,
        initialDate: DateTime(2025),
        firstDate: DateTime(2025),
        lastDate: DateTime(2025, 12, 31),
      );
      await tester.pumpAndSettle();
      result.complete({'value': ?raw});
      await tester.pumpAndSettle();
      expect(await future, isNull);
      expect(Navigator.canPop(context), false);
    }
  }, variant: _ios);

  testWidgets('待办改期为原生列表，二级日期保留分钟，时间保留日期，移除与取消可区分', (tester) async {
    final context = await host(tester);
    final today = DateTime(2026, 1, 15);
    Future<TodoDueChoice?> select(int index, [List<int>? selection]) async {
      final future = showTodoDueSheet(
        context,
        date: today,
        minute: 525,
        today: today,
      );
      await tester.pumpAndSettle();
      final request = requests.last;
      expect(request['kind'], 'choices');
      final rows = request['rows'] as List;
      expect(rows.first['selected'], true);
      expect(rows[5]['picker']['kind'], 'date');
      expect(rows[6]['picker']['kind'], 'time');
      expect(rows.last['destructive'], true);
      result.complete({
        'value': {'index': index, 'selection': ?selection},
      });
      await tester.pumpAndSettle();
      return future;
    }

    final day = await select(5, [2026, 2, 3]);
    expect(day!.minute, 525);
    expect(day.date, DateTime(2026, 2, 3));
    final time = await select(6, [23, 59]);
    expect(time!.date, today);
    expect(time.minute, 1439);
    expect(await select(6, [24, 0]), isNull);
    expect(await select(8), isNotNull);
    expect(await select(30), isNull);
  }, variant: _ios);

  testWidgets('首页排序与布局用同一个系统菜单，连续选择后不复用过期回调', (tester) async {
    var mode = DiarySortMode.updatedDesc;
    var layout = DiaryLayoutMode.list;
    await pumpGlassIsland(
      tester,
      StatefulBuilder(
        builder: (context, setState) => DiaryViewOptionsMenuButton(
          options: DiaryViewMenuOptions(
            onOpenArchived: () {},
            sortMode: mode,
            layoutMode: layout,
            onSortModeChanged: (v) => setState(() => mode = v),
            onLayoutModeChanged: (v) => setState(() => layout = v),
            onOpenCardStyle: () {},
          ),
        ),
      ),
    );
    final view = harness.buttons.single;
    List children(int index) =>
        view.items.single['menu'][index]['children'] as List;
    expect(find.byType(ExpressiveMenuButton), findsNothing);
    expect(children(2).first['selected'], true);
    final old = children(2).first['id'];
    await view.send('onMenuAction', children(2)[1]['id']);
    await tester.pumpAndSettle();
    expect(mode, DiarySortMode.createdDesc);
    expect(children(2)[1]['selected'], true);
    await view.send('onMenuAction', old);
    await view.send('onMenuAction', children(3)[2]['id']);
    await tester.pumpAndSettle();
    expect(mode, DiarySortMode.createdDesc);
    expect(layout, DiaryLayoutMode.timeline);
    expect(harness.buttons, hasLength(1));
    expect(harness.backgrounds, isEmpty);
  }, variant: _ios);
}
