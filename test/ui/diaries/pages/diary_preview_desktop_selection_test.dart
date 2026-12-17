import 'dart:convert';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/pages/diaries_page.dart';
import 'package:node_diary/ui/diaries/sections/diary_head_section.dart';
import 'package:node_diary/ui/diaries/widgets/diary_card/diary_card.dart';
import 'package:node_diary/ui/diaries/widgets/diary_detail_pane/diary_detail_pane.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_paragraph_block.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_pager.dart';
import 'package:node_diary/ui/notebooks/pages/notebook_contents_page.dart';
import 'package:node_diary/ui/notebooks/widgets/notebook_switcher_chip.dart';
import 'package:node_diary/ui/widgets/text_selection_menu/app_text_context_menu_panel.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/expressive_test_theme.dart';

class _DesktopMouse {
  _DesktopMouse(this.tester);

  final WidgetTester tester;
  int _pointerId = 1;
  bool _added = false;

  void _ensureAdded(Offset at) {
    if (_added) return;
    _added = true;
    final p = TestPointer(_pointerId++, PointerDeviceKind.mouse, null, 0);
    tester.binding.handlePointerEvent(p.addPointer(location: at));
  }

  void dispose() {
    if (!_added) return;
    _added = false;
    final p = TestPointer(_pointerId++, PointerDeviceKind.mouse, null, 0);
    tester.binding.handlePointerEvent(p.removePointer());
  }

  Future<void> hover(Offset to) async {
    _ensureAdded(to);
    final p = TestPointer(_pointerId++, PointerDeviceKind.mouse, null, 0);
    tester.binding.handlePointerEvent(p.hover(to));
    await tester.pumpAndSettle();
  }

  Future<void> click(Offset at) async {
    _ensureAdded(at);
    final p = TestPointer(_pointerId++, PointerDeviceKind.mouse, null, 0);
    tester.binding.handlePointerEvent(p.hover(at));
    await tester.pump(const Duration(milliseconds: 16));
    tester.binding.handlePointerEvent(p.down(at, buttons: kPrimaryMouseButton));
    await tester.pump(const Duration(milliseconds: 16));
    tester.binding.handlePointerEvent(p.up());
    await tester.pumpAndSettle();
  }

  Future<void> rightClick(Offset at) async {
    _ensureAdded(at);
    final p = TestPointer(_pointerId++, PointerDeviceKind.mouse, null, 0);
    tester.binding.handlePointerEvent(p.hover(at));
    await tester.pump(const Duration(milliseconds: 16));
    tester.binding.handlePointerEvent(
      p.down(at, buttons: kSecondaryMouseButton),
    );
    await tester.pump(const Duration(milliseconds: 16));
    tester.binding.handlePointerEvent(p.up());
    await tester.pumpAndSettle();
  }

  /// 模拟真实桌面鼠标按帧小步距拖选（每步约 4–6dp 并 pump 刷新微任务）。
  Future<void> slowDrag(Offset from, Offset to, {int steps = 20}) async {
    _ensureAdded(from);
    final p = TestPointer(_pointerId++, PointerDeviceKind.mouse, null, 0);
    tester.binding.handlePointerEvent(p.hover(from));
    await tester.pump(const Duration(milliseconds: 16));
    tester.binding.handlePointerEvent(
      p.down(from, buttons: kPrimaryMouseButton),
    );
    await tester.pump(const Duration(milliseconds: 16));
    for (var i = 1; i <= steps; i++) {
      tester.binding.handlePointerEvent(
        p.move(Offset.lerp(from, to, i / steps)!),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    tester.binding.handlePointerEvent(p.up());
    await tester.pumpAndSettle();
  }
}

String _paragraphDoc(String text) => jsonEncode(<String, Object?>{
  'document': <String, Object?>{
    'type': 'page',
    'children': <Object?>[
      <String, Object?>{
        'type': 'paragraph',
        'data': <String, Object?>{
          'delta': <Object?>[
            <String, Object?>{'insert': text},
          ],
        },
      },
    ],
  },
});

Rect _firstVisibleParagraphRect(WidgetTester tester, {required Finder within}) {
  final finder = find.descendant(
    of: within,
    matching: find.byType(DiaryParagraphBlock),
  );
  for (final element in finder.evaluate()) {
    final box = element.renderObject as RenderBox;
    if (!box.hasSize) continue;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    if (rect.left >= 0 &&
        rect.right <= 1280 &&
        rect.top >= 60 &&
        rect.bottom <= 780) {
      return rect;
    }
  }
  throw StateError('No visible DiaryParagraphBlock found in $within');
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  String? copied;

  setUp(() {
    copied = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
            return null;
          }
          if (call.method == 'Clipboard.getData') {
            return <String, dynamic>{'text': copied};
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  testWidgets(
    'after picking a notebook on Windows two-pane preview, both first and second diaries support realistic mouse drag selection and right-click copy in light and dark themes (#567)',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      for (final brightness in Brightness.values) {
        copied = null;
        SharedPreferences.setMockInitialValues(<String, Object>{
          'app.settings.diary_layout_mode': DiaryLayoutMode.list.name,
        });
        final settings = await SettingsService.create();
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        final mouse = _DesktopMouse(tester);
        try {
          final nbId = await db.createNotebook(name: '工作笔记');
          final d2 = await db.createDiary(
            title: '第二篇日记标题',
            contentDocJson: _paragraphDoc('第二篇正文内容验证桌面选择复制'),
            contentText: '第二篇正文内容验证桌面选择复制',
            metadataJson: '{}',
          );
          final d1 = await db.createDiary(
            title: '第一篇日记标题',
            contentDocJson: _paragraphDoc('第一篇正文内容验证桌面选择复制'),
            contentText: '第一篇正文内容验证桌面选择复制',
            metadataJson: '{}',
          );
          await db.addDiariesToNotebook(nbId, <String>[d1, d2]);

          final theme = expressiveTestTheme(brightness);
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                appDatabaseProvider.overrideWithValue(db),
                settingsServiceProvider.overrideWith((ref) async => settings),
              ],
              child: MaterialApp(
                theme: theme,
                locale: const Locale('zh'),
                localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                  ...AppLocalizations.localizationsDelegates,
                  af.AppFlowyEditorLocalizations.delegate,
                ],
                supportedLocales: AppLocalizations.supportedLocales,
                home: DiariesPage(
                  pageBackgroundColor: theme.colorScheme.surface,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // 1. 选择日记本。
          await mouse.click(
            tester.getCenter(find.byType(NotebookSwitcherChip)),
          );
          await mouse.click(tester.getCenter(find.text('工作笔记').last));

          // 2. 点击第一篇日记，慢速逐帧拖选并右键复制。
          await mouse.click(
            tester.getCenter(
              find
                  .ancestor(
                    of: find.text('第一篇日记标题'),
                    matching: find.byType(DiaryCard),
                  )
                  .first,
            ),
          );
          final p1 = _firstVisibleParagraphRect(
            tester,
            within: find.byType(DiaryDetailPane),
          );
          await mouse.slowDrag(
            Offset(p1.left + 4, p1.center.dy),
            Offset(p1.left + 120, p1.center.dy),
          );
          await mouse.rightClick(Offset(p1.left + 48, p1.center.dy));
          expect(find.byType(AppTextContextMenuPanel), findsOneWidget);
          await mouse.click(
            tester.getCenter(
              find.descendant(
                of: find.byType(AppTextContextMenuPanel),
                matching: find.text('复制'),
              ),
            ),
          );
          expect(copied, contains('第一篇'));

          // 3. 点击第二篇日记，慢速逐帧拖选并右键复制。
          await mouse.click(
            tester.getCenter(
              find
                  .ancestor(
                    of: find.text('第二篇日记标题'),
                    matching: find.byType(DiaryCard),
                  )
                  .first,
            ),
          );
          final p2 = _firstVisibleParagraphRect(
            tester,
            within: find.byType(DiaryDetailPane),
          );
          await mouse.slowDrag(
            Offset(p2.left + 4, p2.center.dy),
            Offset(p2.left + 120, p2.center.dy),
          );
          final editor2 = tester.widget<DiaryEditor>(
            find.descendant(
              of: find.byType(DiaryDetailPane),
              matching: find.byType(DiaryEditor),
            ),
          );
          expect(editor2.controller.selection, isNotNull);
          expect(editor2.controller.selection!.isCollapsed, isFalse);

          copied = null;
          await mouse.rightClick(Offset(p2.left + 48, p2.center.dy));
          expect(find.byType(AppTextContextMenuPanel), findsOneWidget);
          await mouse.click(
            tester.getCenter(
              find.descendant(
                of: find.byType(AppTextContextMenuPanel),
                matching: find.text('复制'),
              ),
            ),
          );
          expect(copied, contains('第二篇'));

          // 4. 在第二篇未选字时直接右键 -> 全选 -> 右键复制同样可用。
          await mouse.click(Offset(p2.left + 4, p2.bottom + 40));
          expect(editor2.controller.selection, isNull);
          await mouse.rightClick(Offset(p2.left + 48, p2.center.dy));
          expect(find.byType(AppTextContextMenuPanel), findsOneWidget);
          await mouse.click(
            tester.getCenter(
              find.descendant(
                of: find.byType(AppTextContextMenuPanel),
                matching: find.text('全选'),
              ),
            ),
          );
          copied = null;
          await mouse.rightClick(Offset(p2.left + 48, p2.center.dy));
          expect(find.byType(AppTextContextMenuPanel), findsOneWidget);
          await mouse.click(
            tester.getCenter(
              find.descendant(
                of: find.byType(AppTextContextMenuPanel),
                matching: find.text('复制'),
              ),
            ),
          );
          expect(copied, '第二篇正文内容验证桌面选择复制');
          expect(tester.takeException(), isNull);
        } finally {
          mouse.dispose();
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(Duration.zero);
          await db.close();
          await tester.pump(Duration.zero);
        }
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    'notebook contents pager supports realistic slow mouse drag selection and right-click copy after paging to the second diary (#567)',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final settings = await SettingsService.create();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final mouse = _DesktopMouse(tester);
      try {
        final nbId = await db.createNotebook(name: '旅行随笔');
        final d1 = await db.createDiary(
          title: '第一站',
          contentDocJson: _paragraphDoc('第一站正文测试文字'),
          contentText: '第一站正文测试文字',
          metadataJson: '{}',
        );
        final d2 = await db.createDiary(
          title: '第二站',
          contentDocJson: _paragraphDoc('第二站正文测试文字'),
          contentText: '第二站正文测试文字',
          metadataJson: '{}',
        );
        await db.addDiariesToNotebook(nbId, <String>[d1, d2]);

        final theme = expressiveTestTheme(Brightness.light);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              settingsServiceProvider.overrideWith((ref) async => settings),
            ],
            child: MaterialApp(
              theme: theme,
              locale: const Locale('zh'),
              localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                ...AppLocalizations.localizationsDelegates,
                af.AppFlowyEditorLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: NotebookContentsPage(notebookId: nbId),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await mouse.click(tester.getCenter(find.text('第一站')));
        expect(find.byType(DiaryPreviewPager), findsOneWidget);

        final page1 = find.byKey(
          PageStorageKey<String>('diary_preview_page_$d1'),
        );
        final p1 = _firstVisibleParagraphRect(tester, within: page1);
        await mouse.slowDrag(
          Offset(p1.left + 4, p1.center.dy),
          Offset(p1.left + 100, p1.center.dy),
        );
        await mouse.rightClick(Offset(p1.left + 40, p1.center.dy));
        expect(find.byType(AppTextContextMenuPanel), findsOneWidget);
        await mouse.click(
          tester.getCenter(
            find.descendant(
              of: find.byType(AppTextContextMenuPanel),
              matching: find.text('复制'),
            ),
          ),
        );
        expect(copied, contains('第一站'));

        // 经桌面悬停翻页按钮切到第二篇。
        await mouse.hover(const Offset(640, 400));
        final nextBtn = find.descendant(
          of: find.byKey(const ValueKey<String>('desktop-page-next')),
          matching: find.byType(IconButton),
        );
        await mouse.click(tester.getCenter(nextBtn));

        final page2 = find.byKey(
          PageStorageKey<String>('diary_preview_page_$d2'),
        );
        final p2 = _firstVisibleParagraphRect(tester, within: page2);
        await mouse.slowDrag(
          Offset(p2.left + 4, p2.center.dy),
          Offset(p2.left + 100, p2.center.dy),
        );
        copied = null;
        await mouse.rightClick(Offset(p2.left + 40, p2.center.dy));
        expect(find.byType(AppTextContextMenuPanel), findsOneWidget);
        await mouse.click(
          tester.getCenter(
            find.descendant(
              of: find.byType(AppTextContextMenuPanel),
              matching: find.text('复制'),
            ),
          ),
        );
        expect(copied, contains('第二站'));
        expect(tester.takeException(), isNull);
      } finally {
        mouse.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
        await db.close();
        await tester.pump(Duration.zero);
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
