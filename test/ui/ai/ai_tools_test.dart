import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/ai/agent/ai_tool_schema.dart';
import 'package:node_diary/core/services/app_features.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/http_cancel_token.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/ai/models/ai_agent_options.dart';
import 'package:node_diary/ui/ai/models/ai_preferences.dart';
import 'package:node_diary/ui/ai/models/ai_privacy_options.dart';
import 'package:node_diary/ui/ai/tools/ai_destinations.dart';
import 'package:node_diary/ui/ai/tools/ai_setting_specs.dart';
import 'package:node_diary/ui/ai/tools/ai_tool.dart';
import 'package:node_diary/ui/ai/tools/ai_tool_registry.dart';
import 'package:node_diary/ui/ai/tools/ai_tool_todo_parts.dart';
import 'package:node_diary/ui/ai/viewmodels/ai_prompt_builder.dart';
import 'package:node_diary/ui/ai/viewmodels/ai_task_prompts.dart';
import 'package:node_diary/ui/todos/models/todo_settings.dart';
import 'package:node_diary/ui/todos/providers/todo_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// AI 助手的工具：清单的一致性（名称、schema、标题、前往目标），以及几个
/// 只读工具对真实数据库的行为（私密排除、字数预算、统计、功能开关）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late SettingsService settings;
  late ProviderContainer container;

  setUpAll(() async {
    await initializeDateFormatting('zh');
    await initializeDateFormatting('en');
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    settings = await SettingsService.create();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        settingsServiceProvider.overrideWith((ref) async => settings),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  final zh = lookupAppLocalizations(const Locale('zh'));
  final en = lookupAppLocalizations(const Locale('en'));

  AiToolContext context({
    AppFeatures features = AppFeatures.defaults,
    AiPreferences prefs = AiPreferences.defaults,
    int budget = 100000,
  }) => AiToolContext(
    container: container,
    l10n: zh,
    kit: AiPromptKit.resolve(prefs: prefs, appLocale: const Locale('zh')),
    env: AiToolEnv(features: features, prefs: prefs),
    citations: AiCitationBook(),
    allowance: AiWordAllowance(budget),
    token: HttpCancelToken(),
    now: DateTime(2026, 11, 8, 10),
  );

  Future<AiToolOutcome> run(
    String name,
    Map<String, Object?> args, {
    AiToolContext? with_,
  }) {
    final tool = aiToolByName(name)!;
    return tool.run(with_ ?? context(), tool.schema.validate(args));
  }

  Future<String> diary(
    String title,
    String text, {
    DateTime? at,
    List<int> tagIds = const <int>[],
  }) => db.createDiary(
    title: title,
    contentDocJson: '',
    contentText: text,
    metadataJson: '{}',
    tagIds: tagIds,
    createdAtOverride: at ?? DateTime(2026, 11, 1, 9),
  );

  /// 收进一本隐藏（私密）日记本，让这篇变成私密日记。
  Future<void> makePrivate(String diaryId) async {
    final notebook = await db.createNotebook(
      name: '私密',
      visibility: NotebookVisibility.hidden,
    );
    await db.addDiariesToNotebook(notebook, [diaryId]);
  }

  group('registry', () {
    test('names, schemas and labels are consistent', () {
      final names = <String>{};
      for (final tool in aiTools) {
        expect(names.add(tool.name), isTrue, reason: 'duplicate ${tool.name}');
        expect(RegExp(r'^[a-z][a-z0-9_]{2,63}$').hasMatch(tool.name), isTrue);
        expect(tool.description.trim(), isNotEmpty);
        final schema = tool.spec.parameters;
        expect(schema['type'], 'object', reason: tool.name);
        expect(schema['properties'], isA<Map>(), reason: tool.name);
        // 只用四家都认的子集。
        final text = jsonEncode(schema);
        for (final banned in ['additionalProperties', 'oneOf', 'anyOf']) {
          expect(text, isNot(contains(banned)), reason: tool.name);
        }
        for (final l10n in [zh, en]) {
          expect(tool.label(l10n, const {}).trim(), isNotEmpty);
        }
      }
    });

    test('every tool that takes diary ids declares them for ref lookup', () {
      // 漏登记的工具收到 `D3` 会原样查库，每篇都“找不到”。
      const expected = <String, Set<String>>{
        'read_diaries': {'ids'},
        'get_diary_links': {'diary_id'},
        'list_comments': {'diary_id'},
        'view_images': {'diary_id'},
        'open_page': {'diary_id'},
        'edit_diary': {'id'},
        'update_diary': {'id'},
        'tag_diaries': {'ids'},
        'pin_diaries': {'ids'},
        'archive_diaries': {'ids'},
        'trash_diaries': {'ids'},
        'add_to_notebook': {'ids'},
        'remove_from_notebook': {'ids'},
        'move_to_notebook_chapter': {'ids'},
        'add_comment': {'id'},
        'create_todo': {'diary_id'},
        'update_todos': {'diary_id'},
        'create_template': {'from_diary_id'},
      };
      for (final tool in aiTools) {
        final keys = tool.schema.properties.keys.toSet();
        expect(keys.containsAll(tool.diaryIdArgs), isTrue, reason: tool.name);
        if (keys.contains('diary_id')) {
          expect(tool.diaryIdArgs, contains('diary_id'), reason: tool.name);
        }
        expect(
          tool.diaryIdArgs,
          expected[tool.name] ?? const <String>{},
          reason: tool.name,
        );
      }
    });

    test('every destination is reachable from open_page', () {
      final ids = [for (final d in aiDestinations) d.id];
      expect(ids.toSet(), hasLength(ids.length));
      final destination =
          (aiToolByName('open_page')!.spec.parameters['properties']!
                  as Map)['destination']
              as Map;
      expect(destination['enum'], ids);
      for (final d in aiDestinations) {
        expect(d.title(zh).trim(), isNotEmpty, reason: d.id);
        expect(d.title(en).trim(), isNotEmpty, reason: d.id);
      }
    });

    test('tools follow the feature switches', () {
      List<String> available(AppFeatures features) => [
        for (final tool in aiAvailableTools(
          AiToolEnv(features: features, prefs: AiPreferences.defaults),
        ))
          tool.name,
      ];
      final defaults = available(AppFeatures.defaults);
      expect(defaults, isNot(contains('list_todos')));
      expect(defaults, isNot(contains('list_anniversaries')));
      expect(defaults, contains('list_notebooks'));
      expect(
        defaults,
        containsAll([
          'edit_notebook_chapters',
          'delete_notebook_chapters',
          'move_to_notebook_chapter',
        ]),
      );
      final more = available(
        AppFeatures.defaults.copyWith(
          todos: true,
          anniversaries: true,
          notebooks: false,
        ),
      );
      expect(defaults, isNot(contains('list_todo_lists')));
      expect(defaults, isNot(contains('create_todo_list')));
      expect(defaults, containsAll(['get_settings', 'change_settings']));
      expect(
        more,
        containsAll([
          'list_todos',
          'list_todo_lists',
          'list_anniversaries',
          'reopen_todos',
          'edit_todo_steps',
          'delete_todo_list',
        ]),
      );
      expect(more, isNot(contains('list_notebooks')));
      expect(more, isNot(contains('edit_notebook_chapters')));
      expect(more, isNot(contains('delete_notebook_chapters')));
      expect(more, isNot(contains('move_to_notebook_chapter')));
    });

    test(
      'the repeat schema lists exactly the frequencies the parser knows',
      () {
        final properties = aiTodoRepeatSchema.properties;
        expect((properties['frequency']! as AiStringSchema).enumValues, [
          'none',
          ...aiTodoRepeatFrequencyKeys,
        ]);
        expect(
          (properties['monthly_on']! as AiStringSchema).enumValues,
          aiTodoMonthlyModeKeys,
        );
      },
    );

    test('every adjustable setting has a unique key, a name and a schema '
        'entry on its platforms', () {
      final keys = <String>{};
      for (final spec in aiSettingSpecs) {
        expect(keys.add(spec.key), isTrue, reason: 'duplicate ${spec.key}');
        expect(RegExp(r'^[a-z][a-z0-9_]+$').hasMatch(spec.key), isTrue);
        for (final l10n in [zh, en]) {
          expect(spec.name(l10n).trim(), isNotEmpty, reason: spec.key);
        }
      }
      final schema = aiToolByName('change_settings')!.schema.properties;
      expect(schema.keys.toSet(), {
        for (final spec in aiSettingSpecs)
          if (spec.onThisPlatform) spec.key,
      });
      // 卡片详情里的参数名就是设置名，不显示参数名本身。
      final tool = aiToolByName('change_settings')!;
      for (final key in schema.keys) {
        expect(tool.argLabel(zh, key), isNot(key));
      }
    });

    test(
      'a feature turned on earlier in the turn is usable right away',
      () async {
        final ctx = context();
        expect(ctx.env.features.todos, isFalse);
        final enable = await run('set_feature_enabled', {
          'feature': 'todos',
          'enabled': true,
        }, with_: ctx);
        expect(enable.data, isNotNull);
        // 同一轮里接着打开待办页：环境取最新的开关，不再报“功能已关闭”。
        expect(ctx.env.features.todos, isTrue);
        final open = await run('open_page', {
          'destination': 'tab_todos',
        }, with_: ctx);
        expect(open.navigation?.destination, 'tab_todos');
      },
    );

    test('turning changes off leaves only lookups and open_page', () {
      final readOnly = aiAvailableTools(
        AiToolEnv(
          features: AppFeatures.defaults,
          prefs: AiPreferences.defaults.copyWith(
            agent: const AiAgentOptions(allowChanges: false),
          ),
        ),
      );
      expect(readOnly.any(aiToolChangesData), isFalse);
      expect(readOnly.map((t) => t.name), contains('open_page'));
      final all = aiAvailableTools(
        AiToolEnv(
          features: AppFeatures.defaults,
          prefs: AiPreferences.defaults,
        ),
      );
      expect(all.map((t) => t.name), contains('create_diary'));
    });
  });

  group('search_diaries', () {
    test('finds matching entries but never private ones', () async {
      final beach = await diary('周末', '傍晚去海边散步，风很大');
      final secret = await diary('秘密', '一个人去海边哭了一场');
      await diary('上班', '开了一整天的会');
      await makePrivate(secret);

      final ctx = context();
      final outcome = await run('search_diaries', {'query': '海边'}, with_: ctx);
      final data = outcome.data! as Map<String, Object?>;
      final diaries = (data['diaries']! as List).cast<Map>();
      expect(diaries.map((d) => d['id']), [beach]);
      expect(diaries.single['ref'], 'D1');
      expect(diaries.single['excerpt'], contains('海边'));
      expect(outcome.summary, zh.aiToolFoundEntries(1));
      expect(ctx.citations.all.single.diaryId, beach);
    });

    test('an unknown tag is reported so the model can fix it', () async {
      await diary('周末', '海边');
      expect(
        () => run('search_diaries', {
          'tags': ['不存在'],
        }),
        throwsA(isA<AiToolFailure>()),
      );
    });

    test('the date range is inclusive', () async {
      await diary('一号', 'a', at: DateTime(2026, 10, 1, 23));
      await diary('二号', 'b', at: DateTime(2026, 10, 2, 8));
      await diary('三号', 'c', at: DateTime(2026, 10, 3, 8));
      final outcome = await run('search_diaries', {
        'from': '2026-10-01',
        'to': '2026-10-02',
        'sort': 'oldest',
      });
      final diaries = ((outcome.data! as Map)['diaries'] as List).cast<Map>();
      expect(diaries.map((d) => d['title']), ['一号', '二号']);
    });

    test('filters and reports chapters inside a manual notebook', () async {
      final prep = NotebookChapter(id: 'ch000001', title: '行前');
      final trip = NotebookChapter(id: 'ch000002', title: '行程');
      final nb = await db.createNotebook(
        name: '旅行手记',
        payload: NotebookPayload(chapters: [prep, trip]),
      );
      final smart = await db.createNotebook(
        name: '智能本',
        kind: NotebookKind.smart,
      );
      final d1 = await diary('准备行李', '一二三', at: DateTime(2026, 10, 1, 9));
      final d2 = await diary('到东京', '四五', at: DateTime(2026, 10, 2, 9));
      final d3 = await diary('随记', '六', at: DateTime(2026, 10, 3, 9));
      await db.addDiariesToNotebook(nb, [d1], chapterId: prep.id);
      await db.addDiariesToNotebook(nb, [d2], chapterId: trip.id);
      await db.addDiariesToNotebook(nb, [d3]);

      // list_notebooks 列出手动本的有序章节，无章节或智能本不带 chapters。
      final listed = await run('list_notebooks', {});
      final notebooks = ((listed.data! as Map)['notebooks'] as List)
          .cast<Map>();
      final listedNb = notebooks.firstWhere((n) => n['id'] == nb);
      expect(listedNb['chapters'], [
        {'id': prep.id, 'title': '行前'},
        {'id': trip.id, 'title': '行程'},
      ]);
      final listedSmart = notebooks.firstWhere((n) => n['id'] == smart);
      expect(listedSmart.containsKey('chapters'), isFalse);

      // search_diaries 按本子查询时带上每篇所属章节。
      final all = await run('search_diaries', {
        'notebook_id': nb,
        'sort': 'oldest',
      });
      final allDiaries = ((all.data! as Map)['diaries'] as List).cast<Map>();
      expect(allDiaries[0]['chapter_id'], prep.id);
      expect(allDiaries[0]['chapter'], '行前');
      expect(allDiaries[1]['chapter_id'], trip.id);
      expect(allDiaries[1]['chapter'], '行程');
      expect(allDiaries[2].containsKey('chapter_id'), isFalse);

      // 按章节标题筛选、按空串筛选未分章，以及统计同样支持章节筛选。
      final inTrip = await run('search_diaries', {
        'notebook_id': nb,
        'chapter_id': '行程',
      });
      expect(
        (((inTrip.data! as Map)['diaries']) as List).cast<Map>().map(
          (d) => d['id'],
        ),
        [d2],
      );
      final unassigned = await run('search_diaries', {
        'notebook_id': nb,
        'chapter_id': '',
      });
      expect(
        (((unassigned.data! as Map)['diaries']) as List).cast<Map>().map(
          (d) => d['id'],
        ),
        [d3],
      );
      final stats = await run('diary_stats', {
        'notebook_id': nb,
        'chapter_id': prep.id,
      });
      expect((stats.data! as Map)['entries'], 1);
      expect((stats.data! as Map)['words'], 3);

      // 异常路径：缺少 notebook_id、对智能本用 chapter_id、章节不存在。
      expect(
        () => run('search_diaries', {'chapter_id': prep.id}),
        throwsA(isA<AiToolFailure>()),
      );
      expect(
        () => run('search_diaries', {'notebook_id': smart, 'chapter_id': ''}),
        throwsA(isA<AiToolFailure>()),
      );
      expect(
        () => run('search_diaries', {'notebook_id': nb, 'chapter_id': '不存在'}),
        throwsA(isA<AiToolFailure>()),
      );
    });
  });

  group('read_diaries', () {
    test(
      'reads full text, refuses private entries and keeps the budget',
      () async {
        final open = await diary('周末', '一二三四五六七八九十');
        final secret = await diary('秘密', '不能给 AI 看');
        await makePrivate(secret);

        final outcome = await run('read_diaries', {
          'ids': [open, secret, 'missing'],
        }, with_: context(budget: 6));
        final results = ((outcome.data! as Map)['diaries'] as List).cast<Map>();
        expect(results[0]['text'], contains('一二三'));
        // 预算只剩 6 字：正文被截断并注明。
        expect(results[0]['text'], contains(zh.aiPromptTruncated));
        expect(results[1]['error'], contains('private'));
        expect(results[1].containsKey('text'), isFalse);
        // 找不到时先让模型核对 id，而不是断言日记进了回收站。
        expect(results[2]['error'], contains('search_diaries'));
        expect(outcome.summary, zh.aiToolReadEntries(1));
      },
    );

    test('a reference like D1 resolves to the entry it was given to', () async {
      final first = await diary('周末', '傍晚去海边散步', at: DateTime(2026, 11, 1, 9));
      final second = await diary('上班', '开了一整天的会', at: DateTime(2026, 11, 2, 9));
      final ctx = context();
      await run('search_diaries', {'sort': 'oldest'}, with_: ctx);
      final args = ctx.citations.resolveDiaryArgs(
        {
          'ids': ['D1', '[D2]', 'd1', 'D9', second],
          'query': 'D1',
        },
        const {'ids'},
      );
      // 认得的编号换成 id，认不出的（D9）与真 id 原样留下，别的参数不动。
      expect(args['ids'], [first, second, first, 'D9', second]);
      expect(args['query'], 'D1');

      final outcome = await run('read_diaries', {
        'ids': args['ids'],
      }, with_: ctx);
      final results = ((outcome.data! as Map)['diaries'] as List).cast<Map>();
      expect(results[0]['text'], contains('海边'));
      expect(results[0]['ref'], 'D1');
      expect(results[1]['text'], contains('一整天的会'));
      expect(results[2]['error'], contains('search_diaries'));
      expect(outcome.summary, zh.aiToolReadEntries(2));
    });

    test('references from earlier turns still resolve', () {
      final book = AiCitationBook([
        AiCitation(
          ref: 'D4',
          diaryId: 'old-id',
          title: '旧',
          date: DateTime(2026, 10, 1),
        ),
      ]);
      expect(book.diaryIdOf('D4'), 'old-id');
      expect(book.diaryIdOf(' [d4] '), 'old-id');
      expect(book.diaryIdOf('D5'), isNull);
      expect(book.diaryIdOf('old-id'), isNull);
      expect(
        book.refFor('new-id', title: '新', date: DateTime(2026, 11, 1)),
        'D5',
      );
      expect(book.diaryIdOf('D5'), 'new-id');
    });

    test('with the budget used up only the header is sent', () async {
      final id = await diary('周末', '正文内容');
      final ctx = context(budget: 1)..allowance.take(1);
      final outcome = await run('read_diaries', {
        'ids': [id],
      }, with_: ctx);
      final result = ((outcome.data! as Map)['diaries'] as List).single as Map;
      expect(result['title'], '周末');
      expect(result['error'], contains('budget'));
      expect(result.containsKey('text'), isFalse);
    });
  });

  test('diary_stats counts entries, words, days and groups', () async {
    await diary('a', '一二三', at: DateTime(2026, 10, 30, 9));
    await diary('b', '四五', at: DateTime(2026, 10, 31, 9));
    await diary('c', '六', at: DateTime(2026, 11, 2, 9));
    final secret = await diary('d', '私密不算', at: DateTime(2026, 11, 2, 10));
    await makePrivate(secret);
    final outcome = await run('diary_stats', {'group_by': 'month'});
    final data = outcome.data! as Map<String, Object?>;
    expect(data['entries'], 3);
    expect(data['words'], 6);
    expect(data['days_written'], 3);
    expect(data['longest_streak_days'], 2);
    expect(data['groups'], [
      {'period': '2026-10', 'entries': 2, 'words': 5},
      {'period': '2026-11', 'entries': 1, 'words': 1},
    ]);
  });

  test('list_tags hides tags excluded from AI', () async {
    final travel = await db.createTag(name: '旅行', color: 0xFF000000);
    final health = await db.createTag(name: '健康', color: 0xFF000000);
    await diary('a', 'x', tagIds: [travel, health]);
    await diary('b', 'y', tagIds: [travel]);
    const prefs = AiPreferences(
      privacy: AiPrivacyOptions(excludedTagNames: {'健康'}),
    );
    final outcome = await run('list_tags', {}, with_: context(prefs: prefs));
    expect((outcome.data! as Map)['tags'], [
      {'name': '旅行', 'entries': 2},
    ]);
  });

  group('open_page', () {
    test('returns a navigation for an available page', () async {
      final outcome = await run('open_page', {
        'destination': 'settings_tags',
        'now': true,
      });
      expect(outcome.navigation?.destination, 'settings_tags');
      expect(outcome.navigation?.now, isTrue);
    });

    test('refuses pages of features that are off', () async {
      expect(
        () => run('open_page', {'destination': 'tab_todos'}),
        throwsA(isA<AiToolFailure>()),
      );
    });

    test('accepts a reference like D1 instead of the diary id', () async {
      final id = await diary('周末', '海边');
      final ctx = context();
      await run('search_diaries', {}, with_: ctx);
      final tool = aiToolByName('open_page')!;
      final outcome = await tool.run(
        ctx,
        ctx.citations.resolveDiaryArgs(
          tool.schema.validate({'destination': 'diary', 'diary_id': 'D1'}),
          tool.diaryIdArgs,
        ),
      );
      expect(outcome.navigation!.params['diary_id'], id);
      expect(outcome.subjects.single.id, id);
    });

    test('names the diary and notebook it opens', () async {
      final id = await diary('海边', '去看海');
      final outcome = await run('open_page', {
        'destination': 'diary',
        'diary_id': id,
      });
      expect(outcome.subjects.single.title, '海边');
      expect(
        aiToolByName(
          'open_page',
        )!.labelWith(zh, {'destination': 'diary'}, outcome.subjects),
        zh.aiToolOpenPage('海边'),
      );
      // 回传模型的数据里不带标题。
      expect('${outcome.data}', isNot(contains('海边')));

      final notebook = await db.createNotebook(name: '旅行手记');
      final opened = await run('open_page', {
        'destination': 'notebook',
        'notebook_id': notebook,
      });
      expect(opened.subjects.single.title, '旅行手记');
    });

    test('refuses ids that do not exist or are private', () async {
      expect(
        () => run('open_page', {'destination': 'diary', 'diary_id': 'nope'}),
        throwsA(isA<AiToolFailure>()),
      );
      final hidden = await db.createNotebook(
        name: '秘密',
        visibility: NotebookVisibility.hidden,
      );
      expect(
        () => run('open_page', {
          'destination': 'notebook',
          'notebook_id': hidden,
        }),
        throwsA(isA<AiToolFailure>()),
      );
    });

    test('the label never shows null while the target is unknown', () {
      expect(
        aiToolByName('open_page')!.label(zh, const {}),
        zh.aiToolOpenPageAny,
      );
    });

    test('asks for the id a page needs', () async {
      expect(
        () => run('open_page', {'destination': 'diary'}),
        throwsA(
          isA<AiToolFailure>().having(
            (f) => f.message,
            'message',
            contains('diary_id'),
          ),
        ),
      );
      expect(
        () => aiToolByName(
          'open_page',
        )!.schema.validate({'destination': 'nowhere'}),
        throwsA(isA<AiToolArgumentError>()),
      );
    });
  });

  group('to-dos', () {
    const todosOn = AppFeatures(todos: true, ai: true);

    test('list_todos filters by list, priority and keywords within dates, '
        'and returns steps, reminders and repeat', () async {
      final work = await db.createTodoList(name: '工作');
      final report = await db.createTodo(
        TodoInput(
          title: '写周报',
          listId: work,
          priority: TodoPriority.high,
          dueDate: DateTime(2026, 11, 9),
          dueMinute: 17 * 60,
          reminders: const [TodoReminder.beforeDue(30)],
          repeat: TodoRepeatRule(
            frequency: TodoRepeatFrequency.weekly,
            weekdays: const [1],
            anchor: DateTime(2026, 11, 9),
          ),
          steps: const [TodoStep(id: 's0', title: '汇总数据')],
        ),
      );
      await db.createTodo(
        TodoInput(title: '周报模板', dueDate: DateTime(2026, 12, 1)),
      );
      await db.createTodo(const TodoInput(title: '买菜'));

      Future<List<Map>> list(Map<String, Object?> args) async {
        final outcome = await run(
          'list_todos',
          args,
          with_: context(features: todosOn),
        );
        return ((outcome.data! as Map)['todos'] as List).cast<Map>();
      }

      final byList = await list({'list': '工作'});
      expect(byList.map((t) => t['id']), [report]);
      final item = byList.single;
      expect(item['list'], '工作');
      expect(item['due_time'], '17:00');
      expect(item['steps'], [
        {'id': 's0', 'title': '汇总数据', 'done': false},
      ]);
      expect(item['reminders'], [
        {'minutes_before': 30},
      ]);
      expect(item['repeat'], {
        'frequency': 'weekly',
        'weekdays': [1],
      });

      expect((await list({'list': ''})).map((t) => t['title']).toSet(), {
        '周报模板',
        '买菜',
      });
      expect((await list({'priority': 'high'})).single['id'], report);
      // 关键词与日期范围一起生效。
      expect(
        (await list({
          'query': '周报',
          'due_from': '2026-11-01',
          'due_to': '2026-11-30',
        })).map((t) => t['title']),
        ['写周报'],
      );
      expect(
        () => run('list_todos', {
          'list': '不存在',
        }, with_: context(features: todosOn)),
        throwsA(isA<AiToolFailure>()),
      );
    });

    test(
      'list_todo_lists counts each list, the inbox and the default',
      () async {
        final work = await db.createTodoList(name: '工作');
        await db.createTodoList(name: '生活');
        final done = await db.createTodo(TodoInput(title: 'a', listId: work));
        await db.createTodo(TodoInput(title: 'b', listId: work));
        await db.createTodo(const TodoInput(title: 'c'));
        await db.completeTodo(done);
        await saveTodoSettings(
          settings,
          TodoSettings.defaults.copyWith(defaultListId: work),
        );
        final outcome = await run(
          'list_todo_lists',
          {},
          with_: context(features: todosOn),
        );
        final life = (await db.getTodoLists())
            .firstWhere((l) => l.name == '生活')
            .listId;
        expect(outcome.data, {
          'lists': [
            {'id': work, 'name': '工作', 'open': 1, 'done': 1},
            {'id': life, 'name': '生活', 'open': 0, 'done': 0},
          ],
          'inbox': {'open': 1, 'done': 0},
          'default_list': '工作',
        });
        expect(outcome.summary, zh.aiToolTodoListCount(2));
      },
    );

    test(
      'open_page supports habit and anniversary, and rejects habits as todo',
      () async {
        final habitId = await db.createTodoHabit(
          TodoHabitInput(
            title: '喝水',
            habit: TodoHabit(kind: TodoHabitKind.check, goal: 1),
          ),
        );
        final openedHabit = await run('open_page', {
          'destination': 'habit',
          'habit_id': habitId,
        }, with_: context(features: todosOn));
        expect(openedHabit.navigation?.destination, 'habit');
        expect(openedHabit.subjects.single.title, '喝水');

        // 打卡不能经 todo 目标打开。
        await expectLater(
          () => run('open_page', {
            'destination': 'todo',
            'todo_id': habitId,
          }, with_: context(features: todosOn)),
          throwsA(isA<AiToolFailure>()),
        );

        final annId = await db.createAnniversary(
          title: '结婚纪念日',
          baseDate: DateTime(2020, 5, 20),
          recurrence: AnniversaryRecurrence.solarYearly,
        );
        final openedAnn = await run(
          'open_page',
          {'destination': 'anniversary', 'anniversary_id': annId},
          with_: context(
            features: const AppFeatures(anniversaries: true, ai: true),
          ),
        );
        expect(openedAnn.navigation?.destination, 'anniversary');
        expect(openedAnn.subjects.single.title, '结婚纪念日');
      },
    );

    test('list_habits, todo_stats, list_focus_sessions, list_todo_tags and '
        'get_calendar_day report integrated data safely', () async {
      final work = await db.createTodoList(name: '工作');
      final sec = await db.addTodoSection(work, '设计');
      final linkedPublic = await diary('公开日记', '正文');
      final linkedPrivate = await diary('私密日记', '秘密');
      await makePrivate(linkedPrivate);

      await db.createTodo(
        TodoInput(
          title: '公开待办',
          listId: work,
          sectionId: sec,
          dueDate: DateTime(2026, 11, 8),
          tags: const ['前端'],
          linkedDiaryId: linkedPublic,
        ),
      );
      await db.createTodo(
        TodoInput(
          title: '关联私密待办',
          listId: work,
          dueDate: DateTime(2026, 11, 8),
          linkedDiaryId: linkedPrivate,
        ),
      );

      // list_todos 过滤分区并隐藏私密关联日记 id。
      final listed = await run('list_todos', {
        'list': '工作',
        'section': '设计',
      }, with_: context(features: todosOn));
      final items = ((listed.data! as Map)['todos'] as List).cast<Map>();
      expect(items, hasLength(1));
      expect(items.single['section'], '设计');
      expect(items.single['linked_diary_id'], linkedPublic);

      final allWork = await run('list_todos', {
        'list': '工作',
      }, with_: context(features: todosOn));
      final privateItem = ((allWork.data! as Map)['todos'] as List)
          .cast<Map>()
          .firstWhere((t) => t['title'] == '关联私密待办');
      expect(privateItem.containsKey('linked_diary_id'), isFalse);

      // list_todo_tags 列出待办标签。
      final tagsOut = await run(
        'list_todo_tags',
        {},
        with_: context(features: todosOn),
      );
      expect((tagsOut.data! as Map)['tags'], [
        {'name': '前端', 'open': 1, 'total': 1},
      ]);

      // 打卡与专注记录。
      final habitId = await db.createTodoHabit(
        TodoHabitInput(
          title: '冥想',
          habit: TodoHabit(kind: TodoHabitKind.duration, goal: 15),
        ),
      );
      await db.addTodoCheckin(
        TodoCheckinInput(
          todoId: habitId,
          day: DateTime(2026, 11, 8),
          value: 15,
          at: DateTime(2026, 11, 8, 9),
        ),
      );
      await db.addTodoFocusSession(
        TodoFocusInput(
          todoId: habitId,
          startedAt: DateTime(2026, 11, 8, 8, 45),
          endedAt: DateTime(2026, 11, 8, 9),
          plannedSeconds: 1500,
          focusedSeconds: 900,
          outcome: TodoFocusOutcome.stopped,
        ),
      );

      final habitsOut = await run(
        'list_habits',
        {},
        with_: context(features: todosOn),
      );
      final habitsData = habitsOut.data! as Map<String, Object?>;
      expect(habitsData['today_done'], 1);
      final habits = (habitsData['habits']! as List).cast<Map>();
      expect(habits.single['title'], '冥想');
      expect(habits.single['current_reached'], isTrue);
      expect(habits.single['settled_today'], isTrue);

      final focusOut = await run('list_focus_sessions', {
        'from': '2026-11-08',
        'to': '2026-11-08',
      }, with_: context(features: todosOn));
      expect((focusOut.data! as Map)['total_minutes'], 15);
      expect(((focusOut.data! as Map)['sessions'] as List), hasLength(1));

      // todo_stats 随 todoFocus 开关显隐专注字段。
      final statsWithFocus = await run('todo_stats', {
        'range': 'all',
      }, with_: context(features: todosOn));
      expect(
        ((statsWithFocus.data! as Map)['totals']! as Map).containsKey(
          'focus_minutes',
        ),
        isTrue,
      );

      final statsNoFocus = await run(
        'todo_stats',
        {'range': 'all'},
        with_: context(
          features: const AppFeatures(todos: true, todoFocus: false, ai: true),
        ),
      );
      expect(
        ((statsNoFocus.data! as Map)['totals']! as Map).containsKey(
          'focus_minutes',
        ),
        isFalse,
      );

      // get_calendar_day 带出打卡达成与专注摘要。
      final dayOut = await run('get_calendar_day', {
        'date': '2026-11-08',
      }, with_: context(features: todosOn));
      final dayData = dayOut.data! as Map<String, Object?>;
      expect((dayData['habits_achieved'] as List), isNotEmpty);
      expect((dayData['focus'] as Map)['minutes'], 15);
    });
  });

  group('diary links and comments read tools', () {
    test(
      'get_diary_links filters private and excluded entries/notebooks',
      () async {
        final target = await diary('目标', '正文');
        final open = await diary('公开引用', '提到了目标');
        final secret = await diary('私密引用', '私密提到目标');
        await makePrivate(secret);
        final openNb = await db.createNotebook(name: '公开本');
        final secretNb = await db.createNotebook(
          name: '隐藏本',
          visibility: NotebookVisibility.hidden,
        );

        // 给 target 写入行内链接 + link_card，给 open 与 secret 写入反链。
        final targetBodyJson = jsonEncode({
          'document': {
            'type': 'page',
            'children': [
              {
                'type': 'paragraph',
                'data': {
                  'delta': [
                    {
                      'insert': '公开',
                      'attributes': {'href': 'jotsy://diary/$open'},
                    },
                    {
                      'insert': '私密',
                      'attributes': {'href': 'jotsy://diary/$secret'},
                    },
                    {
                      'insert': '隐藏本',
                      'attributes': {'href': 'jotsy://notebook/$secretNb'},
                    },
                  ],
                },
              },
              {
                'type': 'link_card',
                'data': {'target': 'jotsy://notebook/$openNb', 'title': '公开本'},
              },
            ],
          },
        });
        await db.updateDiaryContent(
          diaryId: target,
          contentDocJson: targetBodyJson,
          contentText: '公开私密隐藏本',
        );
        String backlinkDoc() => jsonEncode({
          'document': {
            'type': 'page',
            'children': [
              {
                'type': 'paragraph',
                'data': {
                  'delta': [
                    {
                      'insert': '目标',
                      'attributes': {'href': 'jotsy://diary/$target'},
                    },
                  ],
                },
              },
            ],
          },
        });
        await db.updateDiaryContent(
          diaryId: open,
          contentDocJson: backlinkDoc(),
          contentText: '目标',
        );
        await db.updateDiaryContent(
          diaryId: secret,
          contentDocJson: backlinkDoc(),
          contentText: '目标',
        );

        final outcome = await run('get_diary_links', {'diary_id': target});
        final data = outcome.data! as Map<String, Object?>;
        expect(
          (data['outgoing_diaries'] as List).cast<Map>().map((e) => e['id']),
          [open],
        );
        expect(
          (data['outgoing_notebooks'] as List).cast<Map>().map((e) => e['id']),
          [openNb],
        );
        expect((data['backlinks'] as List).cast<Map>().map((e) => e['id']), [
          open,
        ]);

        // 拒绝私密目标日记。
        await expectLater(
          () => run('get_diary_links', {'diary_id': secret}),
          throwsA(isA<AiToolFailure>()),
        );
      },
    );

    test(
      'list_comments respects privacy for single and recent queries',
      () async {
        const commentsOn = AppFeatures(comments: true, ai: true);
        final open = await diary('公开', '正文');
        final secret = await diary('私密', '秘密');
        await makePrivate(secret);
        await db.addDiaryComment(diaryId: open, content: '公开留言', mood: '😊');
        await db.addDiaryComment(diaryId: secret, content: '私密留言');

        final single = await run('list_comments', {
          'diary_id': open,
        }, with_: context(features: commentsOn));
        expect(
          ((single.data! as Map)['comments'] as List).single['text'],
          '公开留言',
        );

        final recent = await run(
          'list_comments',
          {},
          with_: context(features: commentsOn),
        );
        final list = ((recent.data! as Map)['comments'] as List).cast<Map>();
        expect(list.map((c) => c['text']), ['公开留言']);

        await expectLater(
          () => run('list_comments', {
            'diary_id': secret,
          }, with_: context(features: commentsOn)),
          throwsA(isA<AiToolFailure>()),
        );
      },
    );
  });

  test('get_settings reports values in the same shape change_settings takes, '
      'leaving out features that are off', () async {
    await saveTodoSettings(
      settings,
      TodoSettings.defaults.copyWith(allDayReminderMinute: 8 * 60 + 30),
    );
    final off = await run('get_settings', {});
    final offValues = (off.data! as Map)['settings'] as Map;
    expect(offValues.keys, isNot(contains('todo_show_completed')));
    expect(offValues['calendar_week_start'], 'language');
    expect(offValues['open_diary_in_editor'], isFalse);
    expect((off.data! as Map)['appearance'], containsPair('text_size', 1.0));

    final on = await run(
      'get_settings',
      {},
      with_: context(features: const AppFeatures(todos: true, ai: true)),
    );
    final values = (on.data! as Map)['settings'] as Map;
    expect(values['todo_all_day_reminder_time'], '08:30');
    expect(values['todo_default_list'], 'Inbox');
    expect(values['todo_sort'], 'priority');
  });

  test('get_app_context reports features and mood options', () async {
    final outcome = await run('get_app_context', {});
    final data = outcome.data! as Map<String, Object?>;
    expect(data['now'], '2026-11-08 10:00');
    expect(data['weekday'], 'Sunday');
    expect((data['features']! as Map)['todos'], isFalse);
    expect(data['mood_options'], isNotEmpty);
  });
}
