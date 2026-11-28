import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_launch.dart';
import 'package:node_diary/ui/diaries/pages/diary_preview_page.dart';
import 'package:node_diary/ui/home/models/home_tab.dart';
import 'package:node_diary/ui/home_widgets/controllers/home_widget_launch_router.dart';
import 'package:node_diary/ui/notebooks/providers/home_notebook_scope_provider.dart';
import 'package:node_diary/ui/notebooks/providers/notebook_providers.dart';
import 'package:node_diary/ui/settings/providers/app_features_provider.dart';
import 'package:node_diary/ui/todos/pages/todo_focus_page.dart';

import '../../support/diary_drafts_harness.dart';

Future<void> _insertDiary(AppDatabase database, String diaryId) async {
  final at = DateTime(2023, 11, 15, 20);
  await database
      .into(database.diaries)
      .insert(
        DiariesCompanion.insert(
          diaryId: diaryId,
          title: Value<String>(diaryId),
          content: '[{"insert":"body\\n"}]',
          contentText: 'body',
          createdAt: at,
          updatedAt: at,
        ),
      );
}

void main() {
  testWidgets('a diary link opens the entry unless it has become private', (
    tester,
  ) async {
    final h = await DiaryDraftsHarness.create(tester);
    await tester.runAsync(() async {
      await _insertDiary(h.database, 'open-me');
      await _insertDiary(h.database, 'secret');
      // 小组件上次刷新后，这篇被收进了隐藏的日记本：桌面上还留着它的链接。
      final hidden = await h.database.createNotebook(
        name: 'Hidden',
        visibility: NotebookVisibility.hidden,
      );
      await h.database.addDiariesToNotebook(hidden, <String>['secret']);
    });
    late BuildContext context;
    late WidgetRef ref;
    await h.pump(
      Consumer(
        builder: (BuildContext innerContext, WidgetRef innerRef, _) {
          context = innerContext;
          ref = innerRef;
          return const Scaffold();
        },
      ),
    );
    Future<void> open(String diaryId) async {
      unawaited(
        openHomeWidgetLaunch(
          context,
          ref,
          HomeWidgetDiaryLaunch(diaryId: diaryId),
          switchToTab: (_) async => true,
        ),
      );
      await h.settle();
    }

    await open('secret');
    expect(find.byType(DiaryPreviewPage), findsNothing);

    await open('open-me');
    expect(find.byType(DiaryPreviewPage), findsOneWidget);
    await h.unmount();
  });

  testWidgets(
    'todos, focus and notebook links honor feature and privacy guards',
    (tester) async {
      final h = await DiaryDraftsHarness.create(tester);
      late String publicNotebookId;
      late String privateNotebookId;
      await tester.runAsync(() async {
        publicNotebookId = await h.database.createNotebook(name: 'Travel');
        privateNotebookId = await h.database.createNotebook(
          name: 'Secret',
          visibility: NotebookVisibility.hidden,
        );
      });
      await h.settings.setAppFeaturesRaw(
        '{"todos":true,"todoFocus":true,"notebooks":true}',
      );
      late BuildContext context;
      late WidgetRef ref;
      final switched = <HomeTab>[];
      await h.pump(
        Consumer(
          builder: (BuildContext innerContext, WidgetRef innerRef, _) {
            context = innerContext;
            ref = innerRef;
            // 模拟首页持续监听功能开关与书架树。
            innerRef.watch(appFeaturesProvider);
            innerRef.watch(notebookTreeProvider);
            return const Scaffold();
          },
        ),
      );
      await h.settle();

      Future<void> dispatch(HomeWidgetLaunch launch) async {
        unawaited(
          openHomeWidgetLaunch(
            context,
            ref,
            launch,
            switchToTab: (HomeTab tab) async {
              switched.add(tab);
              return true;
            },
          ),
        );
        await h.settle();
      }

      await dispatch(const HomeWidgetTodosLaunch());
      expect(switched, <HomeTab>[HomeTab.todos]);

      // 私密日记本不能由桌面链接打开。
      await dispatch(HomeWidgetNotebookLaunch(notebookId: privateNotebookId));
      expect(ref.read(homeNotebookScopeProvider).notebookId, isNull);

      await dispatch(HomeWidgetNotebookLaunch(notebookId: publicNotebookId));
      expect(ref.read(homeNotebookScopeProvider).notebookId, publicNotebookId);

      await dispatch(const HomeWidgetFocusLaunch(start: false));
      expect(find.byType(TodoFocusPage), findsOneWidget);
      Navigator.of(context).pop();
      await h.settle();

      // 关闭专注开关后不再响应桌面专注链接。
      await h.settings.setAppFeaturesRaw(
        '{"todos":true,"todoFocus":false,"notebooks":true}',
      );
      await h.settle();
      await dispatch(const HomeWidgetFocusLaunch(start: false));
      expect(find.byType(TodoFocusPage), findsNothing);
      await h.unmount();
    },
  );
}
