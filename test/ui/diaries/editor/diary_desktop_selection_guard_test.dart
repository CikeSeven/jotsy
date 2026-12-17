import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/diary_typography.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_clipboard.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:node_diary/ui/diaries/controllers/diary_quote_annotation_controller.dart';
import 'package:node_diary/ui/diaries/models/diary_code_block/diary_code_block_style.dart';
import 'package:node_diary/ui/diaries/models/diary_mood_palette.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_style.dart';
import 'package:node_diary/ui/diaries/providers/diary_code_block_style_provider.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_preview_resolved_style.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_text_appearance.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_quote_tap_layer.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_sliver_page.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_body.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_header.dart';
import 'package:node_diary/ui/widgets/text_selection_menu/app_selection_area.dart';
import 'package:node_diary/ui/widgets/text_selection_menu/app_text_context_menu_panel.dart';

import '../../../support/expressive_test_theme.dart';

class _CodeStyle extends DiaryCodeBlockStyleNotifier {
  @override
  DiaryCodeBlockStyle build() => DiaryCodeBlockStyle.defaults;
}

Rect _cursorRect(DiaryEditorController controller, af.Position position) {
  final selectable = controller.document.nodeAtPath(position.path)!.selectable!;
  return selectable.transformRectToGlobal(
    selectable.getCursorRectInPosition(position)!,
  );
}

Offset _charCenter(DiaryEditorController controller, int block, int offset) {
  final a = _cursorRect(controller, af.Position(path: [block], offset: offset));
  final b = _cursorRect(
    controller,
    af.Position(path: [block], offset: offset + 1),
  );
  return Offset((a.left + b.left) / 2, a.center.dy);
}

void _mouseClick(
  WidgetTester tester,
  int pointerId,
  Offset position, {
  PointerDeviceKind kind = PointerDeviceKind.mouse,
}) {
  final pointer = TestPointer(pointerId, kind);
  tester.binding.handlePointerEvent(pointer.down(position));
  tester.binding.handlePointerEvent(pointer.up());
}

Future<void> _mouseDoubleClick(
  WidgetTester tester,
  int firstPointerId,
  Offset position,
) async {
  _mouseClick(tester, firstPointerId, position);
  await tester.pump(const Duration(milliseconds: 40));
  _mouseClick(tester, firstPointerId + 1, position);
  await tester.pumpAndSettle();
}

Future<void> _mouseDrag(
  WidgetTester tester,
  int pointerId,
  Offset start,
  Offset end, {
  int steps = 4,
  PointerDeviceKind kind = PointerDeviceKind.mouse,
}) async {
  final pointer = TestPointer(pointerId, kind);
  tester.binding.handlePointerEvent(pointer.down(start));
  for (var i = 1; i <= steps; i++) {
    final t = i / steps;
    tester.binding.handlePointerEvent(
      pointer.move(Offset.lerp(start, end, t)!),
    );
  }
  tester.binding.handlePointerEvent(pointer.up());
  await tester.pumpAndSettle();
}

Future<ScrollController> _pumpInlineReader(
  WidgetTester tester,
  DiaryEditorController controller, {
  Brightness brightness = Brightness.light,
}) async {
  final scroll = ScrollController();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [diaryCodeBlockStyleProvider.overrideWith(_CodeStyle.new)],
      child: MaterialApp(
        theme: expressiveTestTheme(brightness),
        locale: const Locale('zh'),
        localizationsDelegates: const [
          ...AppLocalizations.localizationsDelegates,
          af.AppFlowyEditorLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            controller: scroll,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 60),
                DiaryPreviewBody(
                  controller: controller,
                  appearance: const DiaryTextAppearance(
                    typography: DiaryTypography(),
                  ),
                  textSelection: true,
                  onOpenImage: (_, _) {},
                ),
                const SizedBox(height: 900),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return scroll;
}

Future<ScrollController> _pumpSliverReader(
  WidgetTester tester,
  DiaryEditorController controller, {
  Brightness brightness = Brightness.light,
  double? bodyMaxWidth,
  DiaryTypography typography = const DiaryTypography(),
  String title = '预览页标题文字',
  String footerText = '页尾留言区域文字',
}) async {
  final scroll = ScrollController();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [diaryCodeBlockStyleProvider.overrideWith(_CodeStyle.new)],
      child: MaterialApp(
        theme: expressiveTestTheme(brightness),
        locale: const Locale('zh'),
        localizationsDelegates: const [
          ...AppLocalizations.localizationsDelegates,
          af.AppFlowyEditorLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DiaryPreviewBody(
            controller: controller,
            appearance: DiaryTextAppearance(typography: typography),
            textSelection: true,
            onOpenImage: (_, _) {},
            scrollController: scroll,
            sliverPage: DiarySliverPageConfig(
              bodyHorizontalPadding: 24,
              bodyMaxWidth: bodyMaxWidth,
              bodyTopPadding: 20,
              bodyBottomPadding: 20,
              headerSlivers: <Widget>[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 32, 24, 16),
                    child: AppSelectionArea(
                      child: Text(
                        title,
                        key: const ValueKey<String>('preview_header_title'),
                      ),
                    ),
                  ),
                ),
              ],
              footerSlivers: <Widget>[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 120),
                    child: Text(
                      footerText,
                      key: const ValueKey<String>('preview_footer_text'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return scroll;
}

Future<void> _pumpEditableEditor(
  WidgetTester tester,
  DiaryEditorController controller,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [diaryCodeBlockStyleProvider.overrideWith(_CodeStyle.new)],
      child: MaterialApp(
        theme: expressiveTestTheme(Brightness.light),
        locale: const Locale('zh'),
        localizationsDelegates: const [
          ...AppLocalizations.localizationsDelegates,
          af.AppFlowyEditorLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: DiaryEditor(
            controller: controller,
            appearance: const DiaryTextAppearance(
              typography: DiaryTypography(),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _unmount(
  WidgetTester tester,
  DiaryEditorController controller, [
  ScrollController? scroll,
]) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
  controller.dispose();
  scroll?.dispose();
}

void main() {
  testWidgets(
    'shrinkWrap inline reader allows vertical and diagonal mouse drag selection without scrolling, while touch drag still scrolls',
    (tester) async {
      final controller = DiaryEditorController.fromContent(
        'alpha bravo charlie delta\necho foxtrot golf hotel\nindia juliet kilo lima',
        readOnly: true,
      );
      final scroll = await _pumpInlineReader(tester, controller);

      // 桌面鼠标垂直跨行拖选（首步即带显著纵向位移）：不得被 _InlineScrollProxy 劫持滚动。
      final start = _charCenter(controller, 0, 2);
      final end = _charCenter(controller, 2, 8);
      await _mouseDrag(tester, 1, start, end, steps: 6);

      expect(scroll.offset, 0);
      expect(controller.selection, isNotNull);
      expect(controller.selection!.isCollapsed, isFalse);
      final selected = DiaryEditorClipboard.selectedPlainText(controller);
      expect(selected, isNotNull);
      expect(selected, contains('echo foxtrot'));
      expect(selected, contains('india'));

      // 触屏竖向拖动仍照常滚动外层页面。
      await tester.dragFrom(end, const Offset(0, -140));
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(0));
      expect(tester.takeException(), isNull);
      await _unmount(tester, controller, scroll);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'single-packet quick mouse drag selects text on the first movement frame',
    (tester) async {
      final controller = DiaryEditorController.fromContent(
        'alpha bravo charlie delta echo',
        readOnly: true,
      );
      final scroll = await _pumpSliverReader(tester, controller);

      final start = _cursorRect(
        controller,
        af.Position(path: [0], offset: 0),
      ).centerLeft;
      final end = _cursorRect(
        controller,
        af.Position(path: [0], offset: 11),
      ).centerLeft;

      // 仅派发单次 move 即松手：验证 _DesktopSelectionDrag 修正首包 pendingDelta。
      final pointer = TestPointer(10, PointerDeviceKind.mouse);
      tester.binding.handlePointerEvent(pointer.down(start));
      tester.binding.handlePointerEvent(pointer.move(end));
      tester.binding.handlePointerEvent(pointer.up());
      await tester.pumpAndSettle();

      expect(controller.selection, isNotNull);
      expect(controller.selection!.isCollapsed, isFalse);
      expect(DiaryEditorClipboard.selectedPlainText(controller), 'alpha bravo');
      expect(tester.takeException(), isNull);
      await _unmount(tester, controller, scroll);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    'releasing a double-click clears stale word-drag anchor so a nearby drag selects characters cleanly (readonly & editable)',
    (tester) async {
      for (final readOnly in <bool>[true, false]) {
        final controller = DiaryEditorController.fromContent(
          'alpha bravo charlie\ndelta echo foxtrot',
          readOnly: readOnly,
        );
        ScrollController? scroll;
        if (readOnly) {
          scroll = await _pumpSliverReader(tester, controller);
        } else {
          await _pumpEditableEditor(tester, controller);
        }

        // 1. 双击第一行的 "alpha" 并松手。
        final alphaPoint = _charCenter(controller, 0, 2);
        await _mouseDoubleClick(tester, 20, alphaPoint);
        expect(DiaryEditorClipboard.selectedPlainText(controller), 'alpha');

        // 2. 在距上次双击点仅约 24dp（远小于上游 100dp kDoubleTapSlop）的下一行
        //    "delta" 中间起手逐字拖选 3 个字符。
        final dragStart = _cursorRect(
          controller,
          af.Position(path: [1], offset: 1),
        ).centerLeft;
        final dragEnd = _cursorRect(
          controller,
          af.Position(path: [1], offset: 4),
        ).centerLeft;
        expect((dragStart - alphaPoint).distance, lessThan(kDoubleTapSlop));

        await _mouseDrag(tester, 25, dragStart, dragEnd, steps: 4);

        final selected = DiaryEditorClipboard.selectedPlainText(controller);
        expect(
          selected,
          'elt',
          reason:
              'Nearby drag after double-click release must start at the new '
              'drag origin (readOnly=$readOnly), not latch onto old word "alpha"',
        );
        expect(tester.takeException(), isNull);
        await _unmount(tester, controller, scroll);
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'rapid clicks at distant positions do not trigger unintended double-click or triple-click selection',
    (tester) async {
      final controller = DiaryEditorController.fromContent(
        'alpha bravo charlie delta echo foxtrot',
        readOnly: true,
      );
      final scroll = await _pumpSliverReader(tester, controller);

      final first = _charCenter(controller, 0, 2); // inside "alpha"
      final distant = _charCenter(controller, 0, 22); // inside "delta"
      expect((distant - first).distance, greaterThan(40));

      // 在两处相距 > 18dp 的位置快速先后单击：不得触发双击选词。
      _mouseClick(tester, 30, first);
      await tester.pump(const Duration(milliseconds: 50));
      _mouseClick(tester, 31, distant);
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        controller.selection == null || controller.selection!.isCollapsed,
        isTrue,
        reason: 'Distant second click must be treated as a single click',
      );

      // 紧接着在 distant 原地再点一下：应正常触发双击选中 "delta"。
      _mouseClick(tester, 32, distant);
      await tester.pumpAndSettle();
      expect(DiaryEditorClipboard.selectedPlainText(controller), 'delta');

      // 在 distant 双击后 50ms 内点击远处的 first：不得误触发三击选整段。
      await tester.pump(const Duration(milliseconds: 50));
      _mouseClick(tester, 33, first);
      await tester.pumpAndSettle();
      expect(
        controller.selection == null || controller.selection!.isCollapsed,
        isTrue,
        reason:
            'Distant third click must not trigger triple-click paragraph selection',
      );
      expect(tester.takeException(), isNull);
      await _unmount(tester, controller, scroll);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets(
    'sliver preview isolates header and footer from body selection and clears body selection on outside click in light and dark themes',
    (tester) async {
      for (final brightness in Brightness.values) {
        final controller = DiaryEditorController.fromContent(
          'alpha bravo charlie\ndelta echo foxtrot',
          readOnly: true,
        );
        final scroll = await _pumpSliverReader(
          tester,
          controller,
          brightness: brightness,
        );

        final titleRect = tester.getRect(
          find.byKey(const ValueKey<String>('preview_header_title')),
        );
        final footerRect = tester.getRect(
          find.byKey(const ValueKey<String>('preview_footer_text')),
        );

        // 在页头标题上双击与拖选：绝不误选正文首段。
        await _mouseDoubleClick(tester, 40, titleRect.center);
        expect(controller.selection, isNull);
        await _mouseDrag(
          tester,
          45,
          titleRect.centerLeft + const Offset(4, 0),
          titleRect.centerRight - const Offset(4, 0),
        );
        expect(controller.selection, isNull);

        // 在页尾留言区双击与拖选：绝不误选正文末段。
        await _mouseDoubleClick(tester, 50, footerRect.center);
        expect(controller.selection, isNull);
        await _mouseDrag(
          tester,
          55,
          footerRect.centerLeft + const Offset(4, 0),
          footerRect.centerRight - const Offset(4, 0),
        );
        expect(controller.selection, isNull);

        // 先正常选中正文文字，再点击页头或页尾：应立即清空正文选区。
        await _mouseDoubleClick(tester, 60, _charCenter(controller, 0, 2));
        expect(DiaryEditorClipboard.selectedPlainText(controller), 'alpha');
        _mouseClick(tester, 65, footerRect.center);
        await tester.pumpAndSettle();
        expect(controller.selection, isNull);

        expect(tester.takeException(), isNull);
        await _unmount(tester, controller, scroll);
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'readonly double-click ignores distant trailing whitespace and wide-screen outer gutters but still selects actual words',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final controller = DiaryEditorController.fromContent(
        'short\nanother line here',
        readOnly: true,
      );
      final scroll = await _pumpSliverReader(
        tester,
        controller,
        bodyMaxWidth: 600,
      );

      final shortWordCenter = _charCenter(controller, 0, 2);
      final shortWordEnd = _cursorRect(
        controller,
        af.Position(path: [0], offset: 5),
      ).centerLeft;

      // 1. 短行右侧 220dp 空白处双击：不得误选行尾词 "short"。
      await _mouseDoubleClick(
        tester,
        70,
        Offset(shortWordEnd.dx + 220, shortWordCenter.dy),
      );
      expect(controller.selection, isNull);

      // 2. 宽屏限宽列外左侧大留白处双击与三击：不得误选正文。
      final leftGutter = Offset(40, shortWordCenter.dy);
      await _mouseDoubleClick(tester, 75, leftGutter);
      expect(controller.selection, isNull);
      _mouseClick(tester, 78, leftGutter);
      await tester.pump(const Duration(milliseconds: 40));
      _mouseClick(tester, 79, leftGutter);
      await tester.pump(const Duration(milliseconds: 40));
      _mouseClick(tester, 80, leftGutter);
      await tester.pumpAndSettle();
      expect(controller.selection, isNull);

      // 3. 在文字本体 "short" 上双击：正常精准选中 "short"。
      await _mouseDoubleClick(tester, 85, shortWordCenter);
      expect(DiaryEditorClipboard.selectedPlainText(controller), 'short');

      // 4. 在文字本体同一位置三击：正常选中整段。
      await tester.pump(const Duration(milliseconds: 400));
      final secondLinePoint = _charCenter(controller, 1, 2);
      _mouseClick(tester, 90, secondLinePoint);
      await tester.pump(const Duration(milliseconds: 40));
      _mouseClick(tester, 91, secondLinePoint);
      await tester.pump(const Duration(milliseconds: 40));
      _mouseClick(tester, 92, secondLinePoint);
      await tester.pumpAndSettle();
      expect(
        DiaryEditorClipboard.selectedPlainText(controller),
        'another line here',
      );

      expect(tester.takeException(), isNull);
      await _unmount(tester, controller, scroll);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    'readonly sliver preview accepts stylus drag selection while excluding touch drag',
    (tester) async {
      final controller = DiaryEditorController.fromContent(
        'alpha bravo charlie delta',
        readOnly: true,
      );
      final scroll = await _pumpSliverReader(tester, controller);

      final start = _cursorRect(
        controller,
        af.Position(path: [0], offset: 0),
      ).centerLeft;
      final end = _cursorRect(
        controller,
        af.Position(path: [0], offset: 11),
      ).centerLeft;

      // 触控笔拖选应能直接选中正文。
      await _mouseDrag(
        tester,
        100,
        start,
        end,
        steps: 4,
        kind: PointerDeviceKind.stylus,
      );
      expect(DiaryEditorClipboard.selectedPlainText(controller), 'alpha bravo');

      // 清空后，触屏手指水平拖动不得由桌面 ImmediateMultiDragGestureRecognizer 抢选。
      controller.select(null);
      await tester.pump();
      await _mouseDrag(
        tester,
        105,
        start,
        end,
        steps: 4,
        kind: PointerDeviceKind.touch,
      );
      expect(controller.selection, isNull);

      expect(tester.takeException(), isNull);
      await _unmount(tester, controller, scroll);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'preview title wraps AppSelectionArea only when selectable is enabled',
    (tester) async {
      for (final brightness in Brightness.values) {
        final theme = expressiveTestTheme(brightness);
        final resolved = DiaryPreviewResolvedStyle.resolve(
          style: DiaryPreviewStyle.defaults,
          appTheme: theme,
          appSeed: theme.colorScheme.primary,
          screenSize: const Size(1280, 800),
          reduceMotion: false,
          moodPalette: DiaryMoodPalette.defaults,
        );
        const appearance = DiaryTextAppearance(typography: DiaryTypography());

        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: Column(
                children: <Widget>[
                  DiaryPreviewTitleBox(
                    key: const ValueKey<String>('selectable_title'),
                    title: '可选中标题',
                    appearance: appearance,
                    resolved: resolved,
                    selectable: true,
                  ),
                  DiaryPreviewTitleBox(
                    key: const ValueKey<String>('static_title'),
                    title: '长图静态标题',
                    appearance: appearance,
                    resolved: resolved,
                    selectable: false,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('selectable_title')),
            matching: find.byType(AppSelectionArea),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('static_title')),
            matching: find.byType(AppSelectionArea),
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'cancelling a readonly selection clears controller.selection and selectedPlainText',
    (tester) async {
      final controller = DiaryEditorController.fromContent(
        'alpha bravo charlie',
        readOnly: true,
      );
      final scroll = await _pumpSliverReader(tester, controller);

      await _mouseDoubleClick(tester, 110, _charCenter(controller, 0, 2));
      expect(DiaryEditorClipboard.selectedPlainText(controller), 'alpha');

      final footerRect = tester.getRect(
        find.byKey(const ValueKey<String>('preview_footer_text')),
      );
      _mouseClick(tester, 115, footerRect.center);
      await tester.pumpAndSettle();

      expect(controller.selection, isNull);
      expect(DiaryEditorClipboard.selectedPlainText(controller), isNull);
      expect(tester.takeException(), isNull);
      await _unmount(tester, controller, scroll);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'slow frame-by-frame mouse drag across Chinese text, indent, and direction reversal stays alive while tiny release clears caret (#567)',
    (tester) async {
      final controller = DiaryEditorController.fromContent(
        '这是用于验证桌面只读逐帧慢速拖选的中文段落内容',
        readOnly: true,
      );
      final scroll = await _pumpSliverReader(
        tester,
        controller,
        typography: const DiaryTypography(firstLineIndent: 2),
      );

      // 1. 从首行缩进边缘起手，按下后停顿一帧，再以 3dp 步长逐帧慢速拖选
      //    （每步间 pump 触发微任务），验证不会被只读光标清理中途打断。
      final start = _cursorRect(
        controller,
        af.Position(path: [0], offset: 0),
      ).centerLeft;
      final dragEnd = _cursorRect(
        controller,
        af.Position(path: [0], offset: 8),
      ).centerLeft;
      final pointer = TestPointer(120, PointerDeviceKind.mouse);
      tester.binding.handlePointerEvent(pointer.down(start));
      await tester.pump(const Duration(milliseconds: 32));
      for (var step = 1; step <= 24; step++) {
        tester.binding.handlePointerEvent(
          pointer.move(Offset.lerp(start, dragEnd, step / 24)!),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      tester.binding.handlePointerEvent(pointer.up());
      await tester.pumpAndSettle();

      expect(controller.selection, isNotNull);
      expect(controller.selection!.isCollapsed, isFalse);
      expect(DiaryEditorClipboard.selectedPlainText(controller), '这是用于验证桌面');

      // 2. 拖选途中反向穿过起点（经过折叠选区），继续向左拖仍能正常选出左侧文字。
      final mid = _cursorRect(
        controller,
        af.Position(path: [0], offset: 6),
      ).centerLeft;
      final rightTarget = _cursorRect(
        controller,
        af.Position(path: [0], offset: 10),
      ).centerLeft;
      final leftTarget = _cursorRect(
        controller,
        af.Position(path: [0], offset: 2),
      ).centerLeft;
      final rev = TestPointer(121, PointerDeviceKind.mouse);
      tester.binding.handlePointerEvent(rev.down(mid));
      await tester.pump(const Duration(milliseconds: 16));
      tester.binding.handlePointerEvent(rev.move(rightTarget));
      await tester.pump(const Duration(milliseconds: 16));
      // 回到起点（折叠）并让微任务执行。
      tester.binding.handlePointerEvent(rev.move(mid));
      await tester.pump(const Duration(milliseconds: 16));
      // 继续反向拖至起点左侧。
      tester.binding.handlePointerEvent(rev.move(leftTarget));
      await tester.pump(const Duration(milliseconds: 16));
      tester.binding.handlePointerEvent(rev.up());
      await tester.pumpAndSettle();

      expect(controller.selection, isNotNull);
      expect(controller.selection!.isCollapsed, isFalse);
      expect(DiaryEditorClipboard.selectedPlainText(controller), '用于验证');

      // 3. 在同一字符内轻微拖动 2dp 即松手：仍须清掉折叠选区，不留只读光标。
      final tiny = TestPointer(122, PointerDeviceKind.mouse);
      tester.binding.handlePointerEvent(tiny.down(mid));
      await tester.pump(const Duration(milliseconds: 16));
      tester.binding.handlePointerEvent(tiny.move(mid + const Offset(2, 0)));
      await tester.pump(const Duration(milliseconds: 16));
      tester.binding.handlePointerEvent(tiny.up());
      await tester.pumpAndSettle();

      expect(controller.selection, isNull);
      expect(tester.takeException(), isNull);
      await _unmount(tester, controller, scroll);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    'readonly right-click on unselected text opens context menu for select-all and clears temporary caret on dismiss in light and dark themes (#567)',
    (tester) async {
      for (final brightness in Brightness.values) {
        final controller = DiaryEditorController.fromContent(
          '只读右键菜单测试段落',
          readOnly: true,
        );
        final scroll = await _pumpSliverReader(
          tester,
          controller,
          brightness: brightness,
        );

        final point = _charCenter(controller, 0, 3);

        // 1. 未选字时直接右键：菜单正常弹出（只含全选、不含复制），不被微任务秒关。
        final r1 = TestPointer(130, PointerDeviceKind.mouse);
        tester.binding.handlePointerEvent(
          r1.down(point, buttons: kSecondaryMouseButton),
        );
        tester.binding.handlePointerEvent(r1.up());
        await tester.pumpAndSettle();

        expect(find.byType(AppTextContextMenuPanel), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(AppTextContextMenuPanel),
            matching: find.text('全选'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(AppTextContextMenuPanel),
            matching: find.text('复制'),
          ),
          findsNothing,
        );

        // 2. 按 Esc 收起菜单后，临时的折叠选区应立即清理为 null。
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(AppTextContextMenuPanel), findsNothing);
        expect(controller.selection, isNull);

        // 3. 再次右键并点击外部遮罩收起，同样清掉折叠选区。
        final r2 = TestPointer(131, PointerDeviceKind.mouse);
        tester.binding.handlePointerEvent(
          r2.down(point, buttons: kSecondaryMouseButton),
        );
        tester.binding.handlePointerEvent(r2.up());
        await tester.pumpAndSettle();
        expect(find.byType(AppTextContextMenuPanel), findsOneWidget);

        _mouseClick(tester, 132, const Offset(8, 8));
        await tester.pumpAndSettle();
        expect(find.byType(AppTextContextMenuPanel), findsNothing);
        expect(controller.selection, isNull);

        // 4. 再次右键并点击“全选”：全篇被选中，不再留下空选区。
        final r3 = TestPointer(133, PointerDeviceKind.mouse);
        tester.binding.handlePointerEvent(
          r3.down(point, buttons: kSecondaryMouseButton),
        );
        tester.binding.handlePointerEvent(r3.up());
        await tester.pumpAndSettle();
        expect(find.byType(AppTextContextMenuPanel), findsOneWidget);

        _mouseClick(
          tester,
          134,
          tester.getCenter(
            find.descendant(
              of: find.byType(AppTextContextMenuPanel),
              matching: find.text('全选'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AppTextContextMenuPanel), findsNothing);
        expect(
          DiaryEditorClipboard.selectedPlainText(controller),
          '只读右键菜单测试段落',
        );

        expect(tester.takeException(), isNull);
        await _unmount(tester, controller, scroll);
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    'DiaryQuoteTapLayer keeps AppFlowyEditor mounted on desktop when quote annotations activate asynchronously',
    (tester) async {
      final controller = DiaryEditorController.fromContent(
        '测试评论异步加载不重挂编辑器',
        readOnly: true,
      );
      final quotes = DiaryQuoteAnnotationController()..attachEditor(controller);
      final active = ValueNotifier<bool>(false);
      addTearDown(() {
        active.dispose();
        quotes.dispose();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [diaryCodeBlockStyleProvider.overrideWith(_CodeStyle.new)],
          child: MaterialApp(
            theme: expressiveTestTheme(Brightness.light),
            locale: const Locale('zh'),
            localizationsDelegates: const [
              ...AppLocalizations.localizationsDelegates,
              af.AppFlowyEditorLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: ValueListenableBuilder<bool>(
                valueListenable: active,
                builder: (BuildContext context, bool isActive, _) {
                  return DiaryQuoteTapLayer(
                    editorController: controller,
                    quoteAnnotations: isActive ? quotes : null,
                    onTapQuote: isActive ? (_) {} : null,
                    child: DiaryEditor(
                      controller: controller,
                      appearance: const DiaryTextAppearance(
                        typography: DiaryTypography(),
                      ),
                      shrinkWrap: true,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final beforeState = tester.state(find.byType(af.AppFlowyEditor));
      active.value = true;
      await tester.pumpAndSettle();
      final afterState = tester.state(find.byType(af.AppFlowyEditor));

      expect(
        identical(beforeState, afterState),
        isTrue,
        reason:
            'Activating desktop quote annotations must not unmount and remount AppFlowyEditor',
      );
      expect(tester.takeException(), isNull);
      await _unmount(tester, controller);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    'replacing gesture recognizers mid-drag on theme or text scale change releases drag caret holds so context menu keeps working after scrolling away (#567)',
    (tester) async {
      final longText = <String>[
        for (var i = 0; i < 60; i++) '第$i段用于验证拖选中途重建识别器后不泄漏折叠选区保留句柄的正文内容',
      ].join('\n');
      final controller = DiaryEditorController.fromContent(
        longText,
        readOnly: true,
      );
      final scroll = ScrollController();
      final brightness = ValueNotifier<Brightness>(Brightness.light);
      final textScale = ValueNotifier<double>(1.0);
      addTearDown(() {
        brightness.dispose();
        textScale.dispose();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [diaryCodeBlockStyleProvider.overrideWith(_CodeStyle.new)],
          child: ValueListenableBuilder<Brightness>(
            valueListenable: brightness,
            builder: (BuildContext context, Brightness mode, _) {
              return ValueListenableBuilder<double>(
                valueListenable: textScale,
                builder: (BuildContext context, double scale, _) {
                  final mq = MediaQuery.of(context);
                  return MediaQuery(
                    data: mq.copyWith(textScaler: TextScaler.linear(scale)),
                    child: MaterialApp(
                      theme: expressiveTestTheme(mode),
                      locale: const Locale('zh'),
                      localizationsDelegates: const [
                        ...AppLocalizations.localizationsDelegates,
                        af.AppFlowyEditorLocalizations.delegate,
                      ],
                      supportedLocales: AppLocalizations.supportedLocales,
                      home: Scaffold(
                        body: DiaryPreviewBody(
                          controller: controller,
                          appearance: const DiaryTextAppearance(
                            typography: DiaryTypography(),
                          ),
                          textSelection: true,
                          onOpenImage: (_, _) {},
                          scrollController: scroll,
                          sliverPage: const DiarySliverPageConfig(
                            bodyHorizontalPadding: 24,
                            bodyTopPadding: 20,
                            bodyBottomPadding: 20,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      Map<Type, GestureRecognizerFactory> selectionGestures() {
        for (final element
            in find
                .descendant(
                  of: find.byType(af.AppFlowyEditor),
                  matching: find.byType(RawGestureDetector),
                )
                .evaluate()) {
          final gestures = (element.widget as RawGestureDetector).gestures;
          if (gestures.containsKey(ImmediateMultiDragGestureRecognizer)) {
            return gestures;
          }
        }
        fail(
          'Expected desktop RawGestureDetector with ImmediateMultiDragGestureRecognizer',
        );
      }

      // 1. 在首段按下鼠标并微移 4dp（仍在首字符内，启动 _DesktopSelectionDrag 且选区折叠）。
      final beforeGestures = selectionGestures();
      final start = _cursorRect(
        controller,
        af.Position(path: [0], offset: 0),
      ).centerLeft;
      final pointer = TestPointer(140, PointerDeviceKind.mouse);
      tester.binding.handlePointerEvent(pointer.down(start));
      await tester.pump(const Duration(milliseconds: 16));
      tester.binding.handlePointerEvent(
        pointer.move(start + const Offset(4, 0)),
      );
      await tester.pump(const Duration(milliseconds: 16));
      expect(controller.selection, isNotNull);
      expect(controller.selection!.isCollapsed, isTrue);

      // 2. 保持按住期间切换明暗主题并改变文字缩放，触发 RawGestureDetector 替换并销毁旧识别器。
      brightness.value = Brightness.dark;
      textScale.value = 1.2;
      await tester.pumpAndSettle();
      expect(identical(beforeGestures, selectionGestures()), isFalse);

      // 3. 松开鼠标：所有只读折叠选区保留句柄必须归零，旧折叠选区立即清理。
      tester.binding.handlePointerEvent(pointer.up());
      await tester.pumpAndSettle();
      expect(controller.selection, isNull);

      // 4. 滚到文末使原第 0 段离开缓存区，在当前可见段落右键应正常弹出菜单。
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      final visiblePoint = _charCenter(controller, 59, 4);
      final rightClick = TestPointer(141, PointerDeviceKind.mouse);
      tester.binding.handlePointerEvent(
        rightClick.down(visiblePoint, buttons: kSecondaryMouseButton),
      );
      tester.binding.handlePointerEvent(rightClick.up());
      await tester.pumpAndSettle();

      expect(find.byType(AppTextContextMenuPanel), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AppTextContextMenuPanel),
          matching: find.text('全选'),
        ),
        findsOneWidget,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(controller.selection, isNull);
      expect(tester.takeException(), isNull);
      await _unmount(tester, controller, scroll);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    'Android readonly preview does not engage desktop pointer caret holds for external mouse or stylus (#567)',
    (tester) async {
      final controller = DiaryEditorController.fromContent(
        '移动端只读正文不启用桌面保留句柄',
        readOnly: true,
      );
      final scroll = await _pumpSliverReader(tester, controller);

      final point = _charCenter(controller, 0, 3);
      for (final (id, kind) in <(int, PointerDeviceKind)>[
        (150, PointerDeviceKind.mouse),
        (151, PointerDeviceKind.stylus),
      ]) {
        final pointer = TestPointer(id, kind);
        tester.binding.handlePointerEvent(
          pointer.down(point, buttons: kPrimaryMouseButton),
        );
        // 模拟按下期间落入折叠选区：非桌面端不进入保留句柄，微任务仍立即清掉。
        controller.select(
          af.Selection.collapsed(af.Position(path: [0], offset: 3)),
        );
        await tester.pump(const Duration(milliseconds: 16));
        expect(
          controller.selection,
          isNull,
          reason:
              'Android must not hold readonly collapsed selections while $kind is down',
        );
        tester.binding.handlePointerEvent(pointer.up());
        await tester.pumpAndSettle();
      }

      expect(tester.takeException(), isNull);
      await _unmount(tester, controller, scroll);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
