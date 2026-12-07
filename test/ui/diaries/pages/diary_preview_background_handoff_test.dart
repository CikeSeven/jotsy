import 'dart:async';
import 'dart:convert';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/database/content_codec.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_codec.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/pages/diary_preview_page.dart';
import 'package:node_diary/ui/diaries/providers/diary_detail_provider.dart';
import 'package:node_diary/ui/diaries/widgets/diary_editor/diary_block_markers.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_content.dart';
import 'package:node_diary/ui/diaries/widgets/diary_preview/diary_preview_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/expressive_test_theme.dart';

String _shortDocWithTodoAndImage({
  required String todoText,
  String? imagePath,
}) => jsonEncode(<String, Object?>{
  'document': <String, Object?>{
    'type': 'page',
    'children': <Map<String, Object?>>[
      if (imagePath != null)
        <String, Object?>{
          'type': kDiaryBlockImage,
          'data': <String, Object?>{'url': imagePath},
        },
      <String, Object?>{
        'type': kDiaryBlockTodoList,
        'data': <String, Object?>{
          'checked': false,
          'delta': <Map<String, Object?>>[
            <String, Object?>{'insert': todoText},
          ],
        },
      },
      <String, Object?>{
        'type': kDiaryBlockParagraph,
        'data': <String, Object?>{
          'delta': <Map<String, Object?>>[
            <String, Object?>{'insert': '旧版短文内容'},
          ],
        },
      },
    ],
  },
});

/// 构造超过后台解码阈值（kBackgroundDecodeContentBytes）的新版长文，带指定首图与待办。
({String json, String plainText}) _longNewVersionDoc({
  required String firstImagePath,
  required String todoText,
  int blocks = 2800,
}) {
  final children = <Map<String, Object?>>[
    <String, Object?>{
      'type': kDiaryBlockImage,
      'data': <String, Object?>{'url': firstImagePath},
    },
    <String, Object?>{
      'type': kDiaryBlockTodoList,
      'data': <String, Object?>{
        'checked': false,
        'delta': <Map<String, Object?>>[
          <String, Object?>{'insert': todoText},
        ],
      },
    },
  ];
  final lines = <String>[todoText];
  for (var i = 0; i < blocks; i++) {
    final text = '新版超长正文第 $i 段：这是一段用于触发后台 Isolate 解码阈值的长篇内容记录。';
    lines.add(text);
    children.add(<String, Object?>{
      'type': kDiaryBlockParagraph,
      'data': <String, Object?>{
        'delta': <Map<String, Object?>>[
          <String, Object?>{'insert': text},
        ],
      },
    });
  }
  final json = jsonEncode(<String, Object?>{
    'document': <String, Object?>{'type': 'page', 'children': children},
  });
  expect(json.length, greaterThan(kBackgroundDecodeContentBytes));
  return (json: json, plainText: lines.join('\n'));
}

void main() {
  late AppDatabase database;
  late SettingsService settings;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    database = AppDatabase.forTesting(NativeDatabase.memory());
    settings = await SettingsService.create();
  });

  tearDown(() async {
    DiaryPreviewView.debugForceBackgroundDecode = null;
    DiaryPreviewView.debugBackgroundDecoder = null;
    await database.close();
  });

  Future<ProviderContainer> pumpPreview(
    WidgetTester tester, {
    required String diaryId,
  }) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        settingsServiceProvider.overrideWith((_) async => settings),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          locale: const Locale('zh'),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            ...AppLocalizations.localizationsDelegates,
            af.AppFlowyEditorLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: DiaryPreviewPage(diaryId: diaryId),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets(
    'blocks old todo toggle and dispose write-back while newer long body is decoding in background',
    (WidgetTester tester) async {
      final oldJson = _shortDocWithTodoAndImage(todoText: '旧版待办项');
      final diaryId = await database.createDiary(
        title: '版本交接测试',
        contentDocJson: oldJson,
        contentText: '旧版待办项\n旧版短文内容',
        metadataJson: '{}',
      );

      final container = await pumpPreview(tester, diaryId: diaryId);
      expect(find.textContaining('旧版待办项', findRichText: true), findsOneWidget);

      // 将数据库更新为超过后台解码阈值的新版长文，并用 Completer 冻住后台解码窗口。
      final newDoc = _longNewVersionDoc(
        firstImagePath: '/nonexistent/new_cover.png',
        todoText: '新版待办项',
      );
      final decodeGate = Completer<Map<String, dynamic>>();
      DiaryPreviewView.debugForceBackgroundDecode = true;
      DiaryPreviewView.debugBackgroundDecoder = (String raw) =>
          decodeGate.future;

      await tester.runAsync(
        () => database.updateDiaryContent(
          diaryId: diaryId,
          contentDocJson: newDoc.json,
          contentText: newDoc.plainText,
        ),
      );
      container.invalidate(diaryDetailProvider(diaryId));
      await tester.pump();
      await tester.pump();

      // 交接窗口内：UI 禁用旧待办勾选，即使直接对旧控制器发事务并立即退出，也不能覆写数据库。
      final checkbox = tester.widget<DiaryTodoCheckbox>(
        find.byType(DiaryTodoCheckbox),
      );
      expect(checkbox.onToggle, isNull);

      final contentBeforeHandoff = tester.widget<DiaryPreviewContent>(
        find.byType(DiaryPreviewContent),
      );
      final oldController = contentBeforeHandoff.controller!;
      final todoNode = oldController.document.root.children.first;
      final tx = oldController.state.transaction
        ..updateNode(todoNode, <String, Object?>{'checked': true});
      oldController.apply(tx, allowReadOnly: true);
      await tester.pump();

      // 立刻退出页面触发 dispose() 补存路径。
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);

      final stored = await tester.runAsync(
        () => database.getDiaryWithTagsByDiaryId(diaryId),
      );
      expect(stored!.diary.content, newDoc.json);
      expect(stored.diary.contentText, newDoc.plainText);
    },
  );

  testWidgets(
    'discards pending old todo debounce when external newer long body arrives',
    (WidgetTester tester) async {
      final oldJson = _shortDocWithTodoAndImage(todoText: '旧版待办项');
      final diaryId = await database.createDiary(
        title: '待办防抖竞态测试',
        contentDocJson: oldJson,
        contentText: '旧版待办项\n旧版短文内容',
        metadataJson: '{}',
      );

      final container = await pumpPreview(tester, diaryId: diaryId);

      // 先在旧版正常勾选待办（进入 260ms 防抖窗口，尚未落盘）。
      await tester.tap(find.byType(DiaryTodoCheckbox));
      await tester.pump(const Duration(milliseconds: 50));

      // 防抖到期前，数据库外部写入了新版长文并触发刷新。
      final newDoc = _longNewVersionDoc(
        firstImagePath: '/nonexistent/new_cover.png',
        todoText: '新版待办项',
      );
      final decodeGate = Completer<Map<String, dynamic>>();
      DiaryPreviewView.debugForceBackgroundDecode = true;
      DiaryPreviewView.debugBackgroundDecoder = (String raw) =>
          decodeGate.future;

      await tester.runAsync(
        () => database.updateDiaryContent(
          diaryId: diaryId,
          contentDocJson: newDoc.json,
          contentText: newDoc.plainText,
        ),
      );
      container.invalidate(diaryDetailProvider(diaryId));
      await tester.runAsync(
        () => container.read(diaryDetailProvider(diaryId).future),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // 立即退出：先前防抖中的旧待办已被丢弃，数据库保留新版长文。
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);

      final stored = await tester.runAsync(
        () => database.getDiaryWithTagsByDiaryId(diaryId),
      );
      expect(stored!.diary.content, newDoc.json);
    },
  );

  testWidgets(
    'hands off viewData images and todos atomically when background decode finishes so cover uses new first body image',
    (WidgetTester tester) async {
      final oldJson = _shortDocWithTodoAndImage(
        todoText: '旧版待办项',
        imagePath: '/nonexistent/old_first.png',
      );
      final diaryId = await database.createDiary(
        title: '派生数据原子交接测试',
        contentDocJson: oldJson,
        contentText: '旧版待办项\n旧版短文内容',
        metadataJson: '{}',
      );

      final container = await pumpPreview(tester, diaryId: diaryId);
      final initialContent = tester.widget<DiaryPreviewContent>(
        find.byType(DiaryPreviewContent),
      );
      expect(initialContent.viewData.coverSource, '/nonexistent/old_first.png');
      expect(
        initialContent.viewData.todoItems.map((e) => e.text).toList(),
        <String>['旧版待办项'],
      );

      // 刷新为无显式封面的新版长文（正文首图换成 new_first.png、待办换成新版待办项）。
      final newDoc = _longNewVersionDoc(
        firstImagePath: '/nonexistent/new_first.png',
        todoText: '新版待办项',
      );
      final decodeGate = Completer<Map<String, dynamic>>();
      DiaryPreviewView.debugForceBackgroundDecode = true;
      DiaryPreviewView.debugBackgroundDecoder = (String raw) =>
          decodeGate.future;

      await tester.runAsync(
        () => database.updateDiaryContent(
          diaryId: diaryId,
          contentDocJson: newDoc.json,
          contentText: newDoc.plainText,
        ),
      );
      container.invalidate(diaryDetailProvider(diaryId));
      await tester.pump();
      await tester.pump();

      // 解码窗口内仍与旧版保持一致，不会把旧图缓存成新版派生数据。
      final midContent = tester.widget<DiaryPreviewContent>(
        find.byType(DiaryPreviewContent),
      );
      expect(midContent.detail.diary.content, oldJson);
      expect(midContent.viewData.coverSource, '/nonexistent/old_first.png');

      // 放行后台解码完成。
      decodeGate.complete(decodeStoredDiaryBlocks(newDoc.json));
      await tester.pumpAndSettle();

      // 交接完成后：详情、控制器、无封面时的正文首图与待办列表一并切到新版。
      final afterContent = tester.widget<DiaryPreviewContent>(
        find.byType(DiaryPreviewContent),
      );
      expect(afterContent.detail.diary.content, newDoc.json);
      expect(afterContent.viewData.coverSource, '/nonexistent/new_first.png');
      expect(afterContent.viewData.images, <String>[
        '/nonexistent/new_first.png',
      ]);
      expect(
        afterContent.viewData.todoItems.map((e) => e.text).toList(),
        <String>['新版待办项'],
      );
      // 交接完成后待办勾选恢复可用。
      expect(afterContent.behavior.todoToggle, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    },
  );
}
