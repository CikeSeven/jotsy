import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/diary_typography.dart';
import 'package:node_diary/core/services/log_recorder.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart';
import 'package:node_diary/ui/diaries/models/diary_code_block/diary_code_block_style.dart';
import 'package:node_diary/ui/diaries/providers/diary_code_block_style_provider.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_text_appearance.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../support/expressive_test_theme.dart';

class _CodeStyle extends DiaryCodeBlockStyleNotifier {
  @override
  DiaryCodeBlockStyle build() => DiaryCodeBlockStyle.defaults;
}

DiaryEditorController _document(String text) {
  final controller = DiaryEditorController.fromContent(
    jsonEncode({
      'document': {
        'type': 'page',
        'children': [
          {
            'type': 'paragraph',
            'data': {
              'delta': [
                if (text.isNotEmpty) {'insert': text},
              ],
            },
          },
        ],
      },
    }),
  );
  addTearDown(controller.dispose);
  return controller;
}

Future<void> _mountEditor(
  WidgetTester tester,
  DiaryEditorController controller,
  af.Selection selection,
) async {
  final focus = FocusNode();
  addTearDown(focus.dispose);
  controller.select(selection);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [diaryCodeBlockStyleProvider.overrideWith(() => _CodeStyle())],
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
            focusNode: focus,
            padding: const EdgeInsets.symmetric(horizontal: 16),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  focus.requestFocus();
  await tester.pumpAndSettle();
}

Future<void> _waitForIo(WidgetTester tester, Future<void> io) async {
  var done = false;
  unawaited(io.whenComplete(() => done = true));
  for (var i = 0; i < 100 && !done; i++) {
    await tester.pump(const Duration(milliseconds: 10));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  expect(done, isTrue);
}

void main() {
  testWidgets(
    'records editor transactions, selections, keys, undo and resync without text',
    (tester) async {
      final controller = _document('私密日记');
      await _mountEditor(
        tester,
        controller,
        af.Selection.single(path: [0], startOffset: 4),
      );

      final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('jotsy-editor-diag-'),
      ))!;
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        paths,
        (_) async => dir.path,
      );
      PackageInfo.setMockInitialValues(
        appName: 'Jotsy',
        packageName: 'test',
        version: '1',
        buildNumber: '1',
        buildSignature: '',
      );
      final recorder = LogRecorder.instance;
      addTearDown(() async {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          paths,
          null,
        );
        await _waitForIo(tester, recorder.stop());
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      await _waitForIo(tester, recorder.start());
      expect(recorder.recording, isTrue);

      // 1. 正常通过 IME 插入两个字符。
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: ' 私密日记甲乙',
          selection: TextSelection.collapsed(offset: 7),
        ),
      );
      await tester.pump(const Duration(milliseconds: 30));
      await tester.pumpAndSettle();
      expect(controller.plainText, '私密日记甲乙');

      // 2. 方向键前移光标、退格键删除（均走 KeyEvent，不走 onDelete）并撤销。
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();
      controller.undo();
      await tester.pumpAndSettle();

      // 3. 段落被非选区事务改写后，输入法发来旧文本差异，触发带原因的 resync。
      final node = controller.state.getNodeAtPath([0])!;
      await controller.state.apply(
        controller.state.transaction..replaceText(node, 0, 2, '改写'),
        withUpdateSelection: false,
      );
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: ' 私密日记甲乙。',
          selection: TextSelection.collapsed(offset: 8),
        ),
      );
      await tester.pump(const Duration(milliseconds: 30));
      await tester.pumpAndSettle();

      await _waitForIo(tester, recorder.stop());
      final log = await tester.runAsync(() async {
        final entries = await recorder.history();
        return entries.first.file.readAsString();
      });

      expect(log, isNotNull);
      expect(
        log,
        contains(
          'ime insert +2 at=4 caret=4 next=6:6 oldLen=4 docLen=4 comp=-',
        ),
      );
      expect(
        log,
        contains('editor tx [0] type=paragraph +2@4 src=userEdit docLen=6'),
      );
      expect(
        log,
        contains('editor sel [0]@4->[0]@6 reason=transaction docLen=6'),
      );
      expect(log, contains('ime accepted=true caret=6 docLen=6'));
      expect(log, contains('key down arrowLeft'));
      expect(log, contains('editor sel [0]@6->[0]@5 reason=uiEvent docLen=6'));
      expect(log, contains('key down backspace'));
      expect(
        log,
        contains('editor tx [0] type=paragraph -1@4 src=userEdit docLen=5'),
      );
      expect(
        log,
        contains('editor tx [0] type=paragraph +1@4 src=undo docLen=6'),
      );
      expect(log, contains('ime resync reason=textMismatch'));
      expect(log, isNot(contains('私密')));
      expect(log, isNot(contains('甲乙')));
      expect(log, isNot(contains('改写')));
    },
  );
}
