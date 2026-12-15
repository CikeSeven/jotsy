import 'package:appflowy_editor/appflowy_editor.dart' show TextTransaction;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/ui/diaries/models/diary_find_query.dart';
import 'package:node_diary/ui/diaries/widgets/diary_ai/diary_ai_writing_panel.dart';
import 'package:node_diary/ui/diaries/widgets/diary_recording_panel.dart';

import '../../../support/publish_panel_driver.dart';
import 'edit_diary_ios_back_test_support.dart';

/// 从真实入口打开已有日记，拖动屏幕左缘。不能用 handlePopRoute 代替：
/// iOS 不会在 canPop 为 false 时把侧滑转交给退出回调。
void main() {
  final ios = TargetPlatformVariant.only(TargetPlatform.iOS);
  final page = DiaryBackHarness.page;

  testWidgets(
    'a clean diary supports cancelling and completing an edge swipe',
    (tester) async {
      final h = await DiaryBackHarness.open(tester);
      final before = await h.stored();
      final drag = await tester.startGesture(const Offset(6, 400));
      await drag.moveBy(const Offset(38, 0));
      await tester.pump();
      expect(h.route.popGestureInProgress, isTrue);
      await drag.cancel();
      await tester.pumpAndSettle();
      expect(page, findsOneWidget);
      await h.swipe(exits: true);
      expect((await h.stored()).updatedAt, before.updatedAt);
      await h.unmount();
    },
    variant: ios,
  );

  testWidgets(
    'debouncing, a write in flight and a failed retry all block a swipe',
    (tester) async {
      final db = WriteGateDatabase();
      final h = await DiaryBackHarness.open(tester, database: db);
      await tester.enterText(
        find.widgetWithText(TextField, 'Original'),
        'First',
      );
      await tester.pump();
      await h.swipe(exits: false);
      await tester.pump(const Duration(milliseconds: 500));
      expect(db.writes, ['First']);
      await h.collapseSelection(canExit: false);
      // 旧写入还可能覆盖基线：即使此刻又改回原文，也不能直接退场。
      final title = tester
          .widget<TextField>(find.widgetWithText(TextField, 'First'))
          .controller!;
      title.text = 'Original';
      await tester.pump();
      await h.swipe(exits: false);
      expect(title.text, 'Original');
      db.gate.complete();
      await h.settle();
      expect(db.writes, ['First', 'Original']);
      expect((await h.stored()).title, 'First');
      // 写失败后即使收起选区，也不能绕过重试。
      await h.collapseSelection(canExit: false);
      await h.swipe(exits: false);
      title.text = 'Latest';
      await tester.pump(const Duration(milliseconds: 500));
      await h.settle();
      expect((await h.stored()).title, 'Latest');
      await h.collapseSelection(canExit: true);
      await h.swipe(exits: true);
      await h.unmount();
    },
    variant: ios,
  );

  testWidgets(
    'manual changes block even before the button updates, then allow a saved exit',
    (tester) async {
      final h = await DiaryBackHarness.open(tester, manual: true);
      final content = h.content;
      final first = content.document.root.children.first;
      await content.state.apply(
        content.state.transaction..insertText(first, 4, '!'),
      );
      await tester.pump();
      await h.swipe(exits: false);
      await tester.pump(const Duration(milliseconds: 300));
      expect((await h.stored()).contentText, 'Body');
      await tester.tap(find.byTooltip(h.l10n.commonBack));
      await tester.pumpAndSettle();
      expect(find.text(h.l10n.autoT0131), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, h.l10n.commonCancel));
      await tester.pumpAndSettle();
      await h.swipe(exits: false);
      await tester.tap(find.byTooltip(h.l10n.commonSave));
      await h.settle();
      expect((await h.stored()).contentText, 'Body!');
      await h.collapseSelection(canExit: true);
      await h.swipe(exits: true);
      await h.unmount();
    },
    variant: ios,
  );

  testWidgets(
    'input arriving during a drag cannot bypass manual confirmation',
    (tester) async {
      final h = await DiaryBackHarness.open(tester, manual: true);
      final field = tester.widget<TextField>(
        find.widgetWithText(TextField, 'Original'),
      );
      final gesture = await h.dragEdge();
      expect(h.route.popGestureInProgress, isTrue);
      field.controller!.text = 'Late edit';
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(page, findsOneWidget);
      expect(field.controller!.text, 'Late edit');
      expect((await h.stored()).title, 'Original');
      await tester.tap(find.byTooltip(h.l10n.commonBack));
      await tester.pumpAndSettle();
      expect(find.text(h.l10n.autoT0131), findsOneWidget);
      await h.unmount();
    },
    variant: ios,
  );

  testWidgets(
    'a cancelled swipe with a late IME edit lets the saved editor swipe again',
    (tester) async {
      final h = await DiaryBackHarness.open(tester);
      final field = find.widgetWithText(TextField, 'Original');
      await tester.showKeyboard(field);
      await tester.pump();
      final route = h.route;
      final drag = await tester.startGesture(const Offset(6, 24));
      await drag.moveBy(const Offset(45, 0));
      expect(route.popGestureInProgress, isTrue);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'Late input',
          selection: TextSelection.collapsed(offset: 10),
        ),
      );
      await tester.pump();
      expect(find.widgetWithText(TextField, 'Late input'), findsOneWidget);
      expect(route.willHandlePopInternally, isTrue);
      await drag.cancel();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await h.settle();
      expect((await h.stored()).title, 'Late input');
      expect(route.willHandlePopInternally, isFalse);
      expect(route.popGestureEnabled, isTrue);
      await h.swipe(exits: true);
      await h.unmount();
    },
    variant: ios,
  );

  testWidgets(
    'source selection alone blocks and collapsing it immediately restores the swipe',
    (tester) async {
      final h = await DiaryBackHarness.open(tester, manual: true);
      final before = await h.stored();
      await tester.tap(find.byTooltip(h.l10n.diaryEditorSourceMode));
      await tester.pumpAndSettle();
      final source = tester
          .widget<TextField>(
            find.byKey(const ValueKey<String>('diary-markdown-source-field')),
          )
          .controller!;
      source.selection = const TextSelection(baseOffset: 0, extentOffset: 2);
      await tester.pump();
      await h.swipe(exits: false);
      await tester.pump(const Duration(milliseconds: 300));
      await h.swipe(exits: false);
      source.selection = const TextSelection.collapsed(offset: 2);
      await tester.pump();
      expect(h.route.popGestureEnabled, isTrue);
      // 还在组字时，光标即使已折叠也不应退场。
      source.value = source.value.copyWith(
        composing: const TextRange(start: 0, end: 2),
      );
      await tester.pump();
      expect(h.route.popGestureEnabled, isFalse);
      source.clearComposing();
      await tester.pump();
      await h.swipe(exits: true);
      expect((await h.stored()).updatedAt, before.updatedAt);
      await h.unmount();
    },
    variant: ios,
  );

  testWidgets('find and paragraph selection keep their back handling', (
    tester,
  ) async {
    final h = await DiaryBackHarness.open(
      tester,
      query: const DiaryFindQuery(text: 'Body'),
    );
    final content = h.content;
    await h.swipe(exits: false);
    expect(content.find.isOpen, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(content.find.isOpen, isFalse);
    expect(content.state.selection?.isCollapsed, isFalse);
    await h.swipe(exits: false);
    content.blockSelection.enter([
      content.document.root.children.first,
    ], keyboardVisible: false);
    await tester.pumpAndSettle();
    await h.swipe(exits: false);
    expect(content.blockSelection.isActive, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(content.blockSelection.isActive, isFalse);
    expect(page, findsOneWidget);
    await h.unmount();
  }, variant: ios);

  testWidgets('the AI panel handles back before the editor', (tester) async {
    final h = await DiaryBackHarness.open(tester, toolbar: true, ai: true);
    await tester.tap(find.byTooltip(h.l10n.aiToolbarLabel));
    await tester.pumpAndSettle();
    await h.swipe(exits: false);
    expect(find.byType(DiaryAiWritingPanel), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(DiaryAiWritingPanel), findsNothing);
    expect(page, findsOneWidget);
    await h.unmount();
  }, variant: ios);

  testWidgets('the expanded toolbar prevents an edge pop', (tester) async {
    final h = await DiaryBackHarness.open(tester, toolbar: true);
    await tester.tap(find.byTooltip(h.l10n.diaryToolbarMoreTools));
    await tester.pumpAndSettle();
    await h.swipe(exits: false);
    await tester.tap(find.byTooltip(h.l10n.diaryToolbarHideMoreTools));
    await tester.pumpAndSettle();
    await h.unmount();
  }, variant: ios);

  testWidgets(
    'recording and metadata panels retain precedence over page exit',
    (tester) async {
      final h = await DiaryBackHarness.open(tester, toolbar: true);
      await tester.tap(find.byTooltip(h.l10n.diaryToolbarRecording));
      await tester.pumpAndSettle();
      await h.swipe(exits: false);
      expect(find.byType(DiaryRecordingPanel), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(DiaryRecordingPanel), findsNothing);
      final panel = PublishPanelDriver(tester);
      await panel.open();
      await h.swipe(exits: false);
      expect(panel.panelFinder, findsOneWidget);
      await panel.close();
      await h.swipe(exits: true);
      await h.unmount();
    },
    variant: ios,
  );
}
