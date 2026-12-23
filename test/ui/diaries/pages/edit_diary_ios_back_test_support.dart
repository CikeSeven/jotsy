import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/ai/models/ai_preference_parts.dart';
import 'package:node_diary/ui/ai/providers/ai_providers.dart';
import 'package:node_diary/ui/diaries/controllers/diary_editor_controller.dart'
    show DiaryEditorController;
import 'package:node_diary/ui/diaries/controllers/diary_open_flow.dart';
import 'package:node_diary/ui/diaries/models/diary_find_query.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_behavior.dart';
import 'package:node_diary/ui/diaries/models/diary_preview_style/diary_preview_settings.dart';
import 'package:node_diary/ui/diaries/pages/edit_diary_page.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_editor.dart';

import '../../../support/diary_drafts_harness.dart';

/// 通过真实入口打开已有日记并从左缘发起手势。使用真实的内存库，
/// [settle] 等待异步写入但不推进 Widget 测试的防抖时钟。
class DiaryBackHarness {
  DiaryBackHarness._(this._h, this._id);

  final DiaryDraftsHarness _h;
  final String _id;
  WidgetTester get tester => _h.tester;
  AppLocalizations get l10n => _h.l10n;
  static final page = find.byType(EditDiaryPage);
  ModalRoute<Object?> get route => ModalRoute.of(tester.element(page))!;
  DiaryEditorController get content =>
      tester.widget<DiaryEditor>(find.byType(DiaryEditor)).controller;

  Future<void> settle() => _h.settle();
  Future<void> unmount() => _h.unmount();
  Future<Diary> stored() async => (await tester.runAsync(
    () => _h.database.getDiaryWithTagsByDiaryId(_id),
  ))!.diary;

  static Future<DiaryBackHarness> open(
    WidgetTester tester, {
    bool manual = false,
    bool toolbar = false,
    bool ai = false,
    DiaryFindQuery? query,
    AppDatabase? database,
  }) async {
    final h = await DiaryDraftsHarness.create(tester, database: database);
    await h.settings.setDiaryPreviewStyleRaw(
      const DiaryPreviewSettings(
        behavior: DiaryPreviewBehavior(openInEditor: true),
      ).encode(),
    );
    if (manual) await h.settings.setDiaryEditPrefsRaw('{"save":"manual"}');
    if (toolbar) {
      await h.settings.setDiaryToolbarAlwaysVisible(true);
      await h.settings.setDiaryToolbarOrderRaw(
        ai ? 'ai,bold' : 'recording,bold',
      );
    }
    final id = (await tester.runAsync(
      () => h.database.createDiary(
        title: 'Original',
        contentDocJson: '[{"insert":"Body\\n"}]',
        contentText: 'Body',
        metadataJson: '{}',
      ),
    ))!;
    await h.pump(
      Consumer(
        builder: (context, ref, _) {
          ref.watch(settingsServiceProvider);
          return Scaffold(
            body: TextButton(
              onPressed: () =>
                  openDiaryPage(context, ref, diaryId: id, findQuery: query),
              child: const Text('Open'),
            ),
          );
        },
      ),
      overrides: [
        if (ai)
          aiModuleAvailableProvider(AiModule.writing).overrideWithValue(true),
      ],
    );
    await tester.tap(find.text('Open'));
    await h.settle();
    await tester.pumpAndSettle();
    expect(page, findsOneWidget);
    return DiaryBackHarness._(h, id);
  }

  // 保留正文中的起点：路由不接手时，横拖可能被编辑器识别为文字选区。
  Future<TestGesture> dragEdge() async {
    final gesture = await tester.startGesture(const Offset(6, 400));
    for (var i = 0; i < 12; i++) {
      await gesture.moveBy(const Offset(25, 0));
      await tester.pump(const Duration(milliseconds: 8));
    }
    return gesture;
  }

  Future<void> swipe({required bool exits}) async {
    final gesture = await dragEdge();
    expect(route.popGestureInProgress, exits);
    await gesture.up();
    await tester.pump();
    if (exits) await tester.pumpAndSettle();
    expect(page, exits ? findsNothing : findsOneWidget);
    if (exits) expect(find.text('Open'), findsOneWidget);
  }

  // 先断言拦截手势留下的真实正文选区；只折叠它并刷新一帧，不推进时钟。
  Future<void> collapseSelection({required bool canExit}) async {
    final selection = content.state.selection;
    expect(selection?.isCollapsed, isFalse);
    expect(route.popGestureEnabled, isFalse);
    content.select(af.Selection.collapsed(selection!.end));
    await tester.pump();
    expect(content.state.selection?.isCollapsed, isTrue);
    expect(route.popGestureEnabled, canExit);
  }
}

/// 第一次写入暂停，第二次失败，其余照常落库，模拟写入期间又有输入。
class WriteGateDatabase extends AppDatabase {
  WriteGateDatabase() : super.forTesting(NativeDatabase.memory());
  final gate = Completer<void>();
  final writes = <String>[];

  @override
  Future<DateTime> updateDiary({
    required String diaryId,
    required String title,
    required String contentDocJson,
    required String contentText,
    required String metadataJson,
    String? cover,
    List<int> tagIds = const [],
    DateTime? createdAt,
    List<String>? notebookIds,
    Map<String, String> notebookChapterIds = const {},
    bool updateExistingNotebookChapters = false,
    DiaryCapsuleColumns? capsule,
  }) async {
    writes.add(title);
    if (writes.length == 1) await gate.future;
    if (writes.length == 2) throw StateError('test write failed');
    return super.updateDiary(
      diaryId: diaryId,
      title: title,
      contentDocJson: contentDocJson,
      contentText: contentText,
      metadataJson: metadataJson,
      cover: cover,
      tagIds: tagIds,
      createdAt: createdAt,
      notebookIds: notebookIds,
      notebookChapterIds: notebookChapterIds,
      updateExistingNotebookChapters: updateExistingNotebookChapters,
      capsule: capsule,
    );
  }
}
