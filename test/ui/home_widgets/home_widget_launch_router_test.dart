import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/home_widgets/home_widget_launch.dart';
import 'package:node_diary/ui/diaries/models/diary_create_initial_action.dart';
import 'package:node_diary/ui/diaries/pages/diary_preview_page.dart';
import 'package:node_diary/ui/diaries/pages/edit_diary_page.dart';
import 'package:node_diary/ui/home/models/home_tab.dart';
import 'package:node_diary/ui/home_widgets/controllers/home_widget_launch_router.dart';
import 'package:node_diary/ui/notebooks/providers/home_notebook_scope_provider.dart';
import 'package:node_diary/ui/notebooks/providers/notebook_providers.dart';
import 'package:node_diary/ui/settings/providers/app_features_provider.dart';
import 'package:node_diary/ui/todos/models/todo_view.dart';
import 'package:node_diary/ui/todos/pages/todo_focus_page.dart';
import 'package:node_diary/ui/todos/providers/todo_reminder_providers.dart';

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

      // 浏览日记切回日记标签；打卡切到待办标签的打卡视图。
      switched.clear();
      await dispatch(const HomeWidgetBrowseDiariesLaunch());
      expect(switched, <HomeTab>[HomeTab.diaries]);

      switched.clear();
      await dispatch(const HomeWidgetHabitsLaunch());
      expect(switched, <HomeTab>[HomeTab.todos]);
      expect(
        ref.read(todoViewRequestProvider),
        const TodoView.smart(TodoSmartView.habits),
      );

      // 关闭待办后打卡链接不切标签。
      switched.clear();
      await h.settings.setAppFeaturesRaw('{"todos":false}');
      await h.settle();
      await dispatch(const HomeWidgetHabitsLaunch());
      expect(switched, isEmpty);
      await h.unmount();
    },
  );

  testWidgets(
    'write link presets notebook and valid chapter and degrades stale or private targets',
    (tester) async {
      final h = await DiaryDraftsHarness.create(tester);
      late String notebookId;
      late String privateNotebookId;
      final chapter = NotebookChapter(id: 'ch-1', title: 'Kyoto');
      await tester.runAsync(() async {
        notebookId = await h.database.createNotebook(
          name: 'Travel',
          payload: NotebookPayload(chapters: <NotebookChapter>[chapter]),
        );
        privateNotebookId = await h.database.createNotebook(
          name: 'Secret',
          visibility: NotebookVisibility.hidden,
          payload: NotebookPayload(chapters: <NotebookChapter>[chapter]),
        );
      });
      await h.settings.setAppFeaturesRaw('{"notebooks":true}');
      late BuildContext context;
      late WidgetRef ref;
      // 故意不提前 watch notebookTreeProvider，覆盖冷启动走数据库兜底的路径。
      await h.pump(
        Consumer(
          builder: (BuildContext innerContext, WidgetRef innerRef, _) {
            context = innerContext;
            ref = innerRef;
            innerRef.watch(appFeaturesProvider);
            return const Scaffold();
          },
        ),
      );
      await h.settle();

      Future<EditDiaryPage> openWrite(HomeWidgetWriteLaunch launch) async {
        unawaited(
          openHomeWidgetLaunch(
            context,
            ref,
            launch,
            switchToTab: (_) async => true,
          ),
        );
        await h.settle();
        final page = tester.widget<EditDiaryPage>(find.byType(EditDiaryPage));
        Navigator.of(context).pop();
        await h.settle();
        return page;
      }

      // 有效日记本与有效章节：同时带入编辑页。
      final valid = await openWrite(
        HomeWidgetWriteLaunch(notebookId: notebookId, chapterId: chapter.id),
      );
      expect(valid.createNotebookId, notebookId);
      expect(valid.createNotebookChapterId, chapter.id);

      // 新思维导图快捷动作带入 mindMap 初始动作。
      final mindMap = await openWrite(
        HomeWidgetWriteLaunch(
          notebookId: notebookId,
          capture: HomeWidgetCapture.mindMap,
        ),
      );
      expect(mindMap.createInitialAction, DiaryCreateInitialAction.mindMap);
      expect(mindMap.createNotebookId, notebookId);

      // 章节不存在时保留日记本、章节回落为未分章。
      final staleChapter = await openWrite(
        HomeWidgetWriteLaunch(notebookId: notebookId, chapterId: 'deleted-ch'),
      );
      expect(staleChapter.createNotebookId, notebookId);
      expect(staleChapter.createNotebookChapterId, isNull);

      // 私密日记本不能通过桌面写日记链接预选，连带丢弃章节。
      final privateTarget = await openWrite(
        HomeWidgetWriteLaunch(
          notebookId: privateNotebookId,
          chapterId: chapter.id,
        ),
      );
      expect(privateTarget.createNotebookId, isNull);
      expect(privateTarget.createNotebookChapterId, isNull);

      // 关闭日记本功能后同样不带入任何目标。
      await h.settings.setAppFeaturesRaw('{"notebooks":false}');
      await h.settle();
      final featureOff = await openWrite(
        HomeWidgetWriteLaunch(notebookId: notebookId, chapterId: chapter.id),
      );
      expect(featureOff.createNotebookId, isNull);
      expect(featureOff.createNotebookChapterId, isNull);

      await h.unmount();
    },
  );
}
