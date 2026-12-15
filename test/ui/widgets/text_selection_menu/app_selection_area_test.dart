import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/app_platform.dart';
import 'package:node_diary/ui/widgets/text_selection_menu/app_text_context_menu.dart';

import 'text_selection_menu_test_app.dart';

/// 只读文字的选区（AI 回答等）：长按选字后出现应用统一的选区菜单，与输入框
/// 同一套（手机为玻璃胶囊，带复制与分享）；空/折叠选区按复制不清空剪贴板。
void main() {
  testWidgets('long press selects and opens the app capsule menu', (
    tester,
  ) async {
    setTextMenuScreen(tester);
    await tester.pumpWidget(
      textMenuTestApp(
        const Scaffold(
          body: Center(
            child: AppSelectionArea(child: Text('hello selectable world')),
          ),
        ),
      ),
    );
    await tester.longPress(find.text('hello selectable world'));
    await tester.pumpAndSettle();
    expect(find.byType(AppTextSelectionToolbar), findsOneWidget);
    expect(find.text('复制'), findsOneWidget);
    // 手机上补的「分享」在“更多”里。
    await tester.tap(
      find.ancestor(of: find.text('更多'), matching: find.byType(TextButton)),
    );
    await tester.pumpAndSettle();
    expect(find.text('分享'), findsOneWidget);
  });

  testWidgets(
    'copy shortcut on collapsed selection does not overwrite the clipboard',
    (tester) async {
      String? copied = 'keep me';
      var writes = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              writes += 1;
              copied = (call.arguments as Map)['text'] as String?;
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      await tester.pumpWidget(
        textMenuTestApp(
          const Scaffold(
            body: Center(
              child: AppSelectionArea(child: Text('hello selectable world')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> shortcut(LogicalKeyboardKey key) async {
        final modifier = AppPlatform.isMacOS
            ? LogicalKeyboardKey.metaLeft
            : LogicalKeyboardKey.controlLeft;
        await tester.sendKeyDownEvent(modifier);
        await tester.sendKeyEvent(key);
        await tester.sendKeyUpEvent(modifier);
        await tester.pump();
      }

      final rect = tester.getRect(find.text('hello selectable world'));
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      tester.binding.handlePointerEvent(pointer.down(rect.center));
      tester.binding.handlePointerEvent(pointer.up());
      await tester.pumpAndSettle();

      await shortcut(LogicalKeyboardKey.keyC);
      expect(writes, 0);
      expect(copied, 'keep me');

      await shortcut(LogicalKeyboardKey.keyA);
      await shortcut(LogicalKeyboardKey.keyC);
      expect(writes, 1);
      expect(copied, 'hello selectable world');
    },
    variant: TargetPlatformVariant({
      TargetPlatform.linux,
      TargetPlatform.windows,
      TargetPlatform.macOS,
    }),
  );
}
