import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/device_auth_service.dart';
import 'package:node_diary/ui/diaries/pages/diaries_page.dart';
import 'package:node_diary/ui/notebooks/pages/notebook_editor_page.dart';
import 'package:node_diary/ui/notebooks/providers/home_notebook_scope_provider.dart';
import 'package:node_diary/ui/notebooks/widgets/notebook_switcher/notebook_deck.dart';
import 'package:node_diary/ui/notebooks/widgets/notebook_breadcrumb.dart';
import 'package:node_diary/ui/notebooks/widgets/notebook_children_grid.dart';
import 'package:node_diary/ui/notebooks/widgets/notebook_header_actions.dart';
import 'package:node_diary/ui/notebooks/widgets/notebook_header_card.dart';
import 'package:node_diary/ui/notebooks/widgets/notebook_switcher_chip.dart';

import '../../support/diary_drafts_harness.dart';
import 'notebook_test_support.dart';

/// 首页里的嵌套：父本汇总子本、头部的子本网格与面包屑、子本里返回先回到
/// 上级、同一上锁范围里切换不重复验证、删除所在的子本后回到上级。
void main() {
  Future<DiaryDraftsHarness> pumpHome(
    WidgetTester tester, {
    required Future<void> Function(DiaryDraftsHarness h) seed,
    FakeDeviceAuth? auth,
    Size? surfaceSize,
    Brightness brightness = Brightness.light,
  }) async {
    final h = await DiaryDraftsHarness.create(tester);
    if (surfaceSize != null) {
      tester.view.physicalSize = surfaceSize;
      tester.view.devicePixelRatio = 1;
    }
    await seed(h);
    await h.pump(
      const DiariesPage(),
      brightness: brightness,
      overrides: [
        deviceAuthServiceProvider.overrideWithValue(auth ?? FakeDeviceAuth()),
      ],
    );
    await h.settleAll();
    return h;
  }

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(DiariesPage)));

  String? scopeId(WidgetTester tester) =>
      containerOf(tester).read(homeNotebookScopeProvider).notebookId;

  Finder inGrid(Finder finder) =>
      find.descendant(of: find.byType(NotebookChildrenGrid), matching: finder);

  Finder inActions(Finder finder) =>
      find.descendant(of: find.byType(NotebookHeaderActions), matching: finder);

  Finder headerTitle(String name) => find.descendant(
    of: find.byType(NotebookHeaderCard),
    matching: find.text(name),
  );

  late String travel;
  late String year;
  late String tokyo;

  Future<void> seedTravel(DiaryDraftsHarness h) async {
    travel = await h.notebook('旅行');
    year = await h.notebook('2025', parentId: travel);
    tokyo = await h.notebook('东京', parentId: year);
    await h.diary('出发', notebookIds: <String>[travel]);
    await h.diary('浅草寺', notebookIds: <String>[tokyo]);
    await h.diary('上班路上');
  }

  testWidgets('the deck folds sub-notebooks under their parent', (
    tester,
  ) async {
    final h = await pumpHome(tester, seed: seedTravel);
    await tester.tap(find.byType(NotebookSwitcherChip));
    await h.settleAll();
    final shelf = find.byType(NotebookDeck);
    expect(find.descendant(of: shelf, matching: find.text('旅行')), findsOne);
    expect(
      find.descendant(of: shelf, matching: find.text('2025')),
      findsNothing,
    );
    expect(find.descendant(of: shelf, matching: find.text('东京')), findsNothing);
    await tester.tapAt(const Offset(5, 5));
    await h.settleAll();
    await h.unmount();
  });

  testWidgets('a parent aggregates its children and lists them in the header', (
    tester,
  ) async {
    final h = await pumpHome(tester, seed: seedTravel);
    await pickFromDeck(h, '旅行');

    // 列表汇总子孙里的日记；头部的子本网格只列直接子本。
    expect(find.text('出发'), findsOneWidget);
    expect(find.text('浅草寺'), findsOneWidget);
    expect(find.text('上班路上'), findsNothing);
    expect(inGrid(find.text('2025')), findsOneWidget);
    expect(inGrid(find.text('东京')), findsNothing);
    expect(inGrid(find.text('新建子本')), findsOneWidget);
    expect(find.byType(NotebookBreadcrumb), findsNothing);

    // 点子本进入：面包屑显示上级，列表只剩它的范围。
    await tester.tap(inGrid(find.text('2025')));
    await h.settleAll();
    expect(scopeId(tester), year);
    expect(headerTitle('2025'), findsOneWidget);
    expect(find.text('出发'), findsNothing);
    expect(find.text('浅草寺'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(NotebookBreadcrumb),
        matching: find.text('旅行'),
      ),
      findsOneWidget,
    );

    // 再进一层，面包屑为“旅行 › 2025”；第 3 层手动本仍可在动作行“新建子本”。
    await tester.tap(inGrid(find.text('东京')));
    await h.settleAll();
    expect(scopeId(tester), tokyo);
    expect(find.byType(NotebookChildrenGrid), findsNothing);
    expect(inActions(find.text('新建子本')), findsOneWidget);
    final crumbs = find.byType(NotebookBreadcrumb);
    expect(find.descendant(of: crumbs, matching: find.text('旅行')), findsOne);
    expect(find.descendant(of: crumbs, matching: find.text('2025')), findsOne);

    // 点面包屑里的“旅行”直接回到顶层的父本。
    await tester.tap(find.descendant(of: crumbs, matching: find.text('旅行')));
    await h.settleAll();
    expect(scopeId(tester), travel);
    expect(find.text('出发'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await h.unmount();
  });

  testWidgets('system back climbs to the parent, then leaves the app', (
    tester,
  ) async {
    final h = await pumpHome(tester, seed: seedTravel);
    await pickFromDeck(h, '旅行');
    await tester.tap(inGrid(find.text('2025')));
    await h.settleAll();
    await tester.tap(inGrid(find.text('东京')));
    await h.settleAll();
    expect(scopeId(tester), tokyo);

    await tester.binding.handlePopRoute();
    await h.settleAll();
    expect(scopeId(tester), year);
    await tester.binding.handlePopRoute();
    await h.settleAll();
    expect(scopeId(tester), travel);
    // 子本里的返回都留在应用里；到了顶层的本子，返回才离开应用，范围不变。
    expect(await systemBackLeavesApp(tester), isTrue);
    await h.settleAll();
    expect(scopeId(tester), travel);
    expect(find.text('上班路上'), findsNothing);
    await h.unmount();
  });

  testWidgets(
    'the grid create button opens the editor with the parent filled in',
    (tester) async {
      final h = await pumpHome(tester, seed: seedTravel);
      await pickFromDeck(h, '旅行');
      await tester.tap(inGrid(find.text('新建子本')));
      await h.settleAll();
      final editor = tester.widget<NotebookEditorPage>(
        find.byType(NotebookEditorPage),
      );
      expect(editor.initialParentId, travel);
      await h.unmount();
    },
  );

  testWidgets('a notebook without children offers the first one in its '
      'action row', (tester) async {
    late String reading;
    final h = await pumpHome(
      tester,
      seed: (h) async {
        await seedTravel(h);
        reading = await h.notebook('读书');
      },
    );
    await pickFromDeck(h, '读书');
    expect(find.byType(NotebookChildrenGrid), findsNothing);
    await tester.tap(inActions(find.text('新建子本')));
    await h.settleAll();
    expect(
      tester
          .widget<NotebookEditorPage>(find.byType(NotebookEditorPage))
          .initialParentId,
      reading,
    );
    await h.unmount();
  });

  testWidgets('once children exist only the grid offers a new one, and smart '
      'notebooks never offer one', (tester) async {
    final h = await pumpHome(
      tester,
      seed: (h) async {
        await seedTravel(h);
        await h.notebook('智能子本', parentId: year, kind: NotebookKind.smart);
      },
    );
    // 有子本的父本：入口只在子本网格的标题行；第 3 层手动叶子本在动作行仍可建子本；
    // 智能日记本两处都没有。
    await pickFromDeck(h, '旅行');
    expect(inActions(find.text('新建子本')), findsNothing);
    expect(inGrid(find.text('新建子本')), findsOneWidget);
    await tester.tap(inGrid(find.text('2025')));
    await h.settleAll();
    await tester.tap(inGrid(find.text('东京')));
    await h.settleAll();
    expect(inActions(find.text('新建子本')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await h.settleAll();
    await tester.tap(inGrid(find.text('智能子本')));
    await h.settleAll();
    expect(find.text('新建子本'), findsNothing);
    await h.unmount();
  });

  testWidgets(
    'deeply nested breadcrumb scrolls horizontally without overflow on 360dp screens',
    (tester) async {
      final ids = <String>[];
      const names = <String>[
        '一级旅行总览',
        '二级亚洲地区',
        '三级日本行程',
        '四级关东地区',
        '五级东京都内',
        '六级浅草寺游记',
      ];
      final h = await pumpHome(
        tester,
        surfaceSize: const Size(360, 800),
        seed: (h) async {
          String? parentId;
          for (final name in names) {
            parentId = await h.notebook(name, parentId: parentId);
            ids.add(parentId);
          }
          await h.diary('浅草晴天', notebookIds: <String>[ids.last]);
        },
      );
      expect(
        MediaQuery.sizeOf(tester.element(find.byType(DiariesPage))).width,
        360,
      );
      await pickFromDeck(h, names.first);
      for (final name in names.skip(1)) {
        await tester.tap(inGrid(find.text(name)));
        await h.settleAll();
      }
      expect(scopeId(tester), ids.last);
      expect(find.text('浅草晴天'), findsOneWidget);
      expect(inActions(find.text('新建子本')), findsOneWidget);

      final crumbs = find.byType(NotebookBreadcrumb);
      expect(
        find.descendant(
          of: crumbs,
          matching: find.byType(SingleChildScrollView),
        ),
        findsOneWidget,
      );
      // 自动停在末端，直接上级立即可见并可点按返回。
      await tester.tap(
        find.descendant(of: crumbs, matching: find.text(names[4])),
      );
      await h.settleAll();
      expect(scopeId(tester), ids[4]);
      expect(tester.takeException(), isNull);
      await h.unmount();
    },
  );

  for (final brightness in Brightness.values) {
    testWidgets(
      'breadcrumb keeps pinned end on resize to 320dp and preserves user scroll '
      '(${brightness.name})',
      (tester) async {
        final ids = <String>[];
        const names = <String>[
          '一级旅行总览',
          '二级亚洲地区',
          '三级日本行程',
          '四级关东地区',
          '五级东京都内',
          '六级浅草寺游记',
        ];
        final h = await pumpHome(
          tester,
          surfaceSize: const Size(580, 800),
          brightness: brightness,
          seed: (h) async {
            String? parentId;
            for (final name in names) {
              parentId = await h.notebook(name, parentId: parentId);
              ids.add(parentId);
            }
          },
        );
        await pickFromDeck(h, names.first);
        for (final name in names.skip(1)) {
          await tester.tap(inGrid(find.text(name)));
          await h.settleAll();
        }
        expect(scopeId(tester), ids.last);

        final crumbs = find.byType(NotebookBreadcrumb);
        final scrollFinder = find.descendant(
          of: crumbs,
          matching: find.byType(Scrollable),
        );
        ScrollPosition position() =>
            tester.state<ScrollableState>(scrollFinder).position;

        expect(position().pixels, closeTo(position().maxScrollExtent, 1.0));

        // 窗口从 580dp 缩窄至 320dp：停在末端的面包屑继续跟到新末端，直接
        // 上级留在可视区域内。
        final beforeMax = position().maxScrollExtent;
        tester.view.physicalSize = const Size(320, 800);
        await tester.pumpAndSettle();
        expect(position().maxScrollExtent, greaterThan(beforeMax));
        expect(position().pixels, closeTo(position().maxScrollExtent, 1.0));
        final crumbRect = tester.getRect(crumbs);
        final directParentRect = tester.getRect(
          find.descendant(of: crumbs, matching: find.text(names[4])),
        );
        expect(directParentRect.right, lessThanOrEqualTo(crumbRect.right + 1));
        expect(directParentRect.left, greaterThanOrEqualTo(crumbRect.left - 1));

        // 用户主动往左滚到起点附近：之后再改窗口宽度时保留用户位置，不强行拉回。
        position().jumpTo(0);
        await tester.pumpAndSettle();
        expect(position().pixels, 0);
        tester.view.physicalSize = const Size(360, 800);
        await tester.pumpAndSettle();
        expect(position().pixels, 0);
        expect(tester.takeException(), isNull);
        await h.unmount();
      },
    );

    for (final width in <double>[320, 360]) {
      testWidgets(
        'deep deck at ${width.toInt()}dp renders normal and inherited-hidden '
        '5th-level cards with readable titles and no overflow (${brightness.name})',
        (tester) async {
          const normalNames = <String>[
            '普通1',
            '普通2',
            '普通3',
            '普通4',
            '普通5',
            '普通6',
          ];
          const hiddenNames = <String>[
            '隐藏1',
            '隐藏2',
            '隐藏3',
            '隐藏4',
            '隐藏5',
            '隐藏6',
          ];
          final normalIds = <String>[];
          final hiddenIds = <String>[];
          final h = await pumpHome(
            tester,
            surfaceSize: Size(width, 800),
            brightness: brightness,
            seed: (h) async {
              String? parentId;
              for (final name in normalNames) {
                parentId = await h.notebook(name, parentId: parentId);
                normalIds.add(parentId);
              }
              parentId = null;
              for (var i = 0; i < hiddenNames.length; i++) {
                parentId = await h.notebook(
                  hiddenNames[i],
                  parentId: parentId,
                  visibility: i == 0
                      ? NotebookVisibility.hidden
                      : NotebookVisibility.normal,
                );
                hiddenIds.add(parentId);
              }
            },
          );
          expect(
            MediaQuery.sizeOf(tester.element(find.byType(DiariesPage))).width,
            width,
          );

          Future<void> verifyDeckCard(
            String targetId,
            String targetName,
          ) async {
            containerOf(
              tester,
            ).read(homeNotebookScopeProvider.notifier).enter(targetId);
            await h.settleAll();
            await tester.tap(find.byType(NotebookSwitcherChip));
            await h.settleAll();
            final titleFinder = find.descendant(
              of: find.byType(NotebookDeck),
              matching: find.text(targetName),
            );
            expect(titleFinder, findsOneWidget);
            expect(
              tester.getSize(titleFinder).width,
              greaterThanOrEqualTo(32),
              reason: '$targetName at $width dp (${brightness.name})',
            );
            expect(tester.takeException(), isNull);
            await tester.tapAt(Offset(width - 5, 5));
            await h.settleAll();
          }

          await verifyDeckCard(normalIds[4], normalNames[4]);
          await verifyDeckCard(hiddenIds[4], hiddenNames[4]);
          await h.unmount();
        },
      );
    }
  }

  testWidgets('many children fold into two rows and expand in place', (
    tester,
  ) async {
    const names = <String>['一月', '二月', '三月', '四月', '五月', '六月'];
    late List<String> months;
    final h = await pumpHome(
      tester,
      seed: (h) async {
        travel = await h.notebook('旅行');
        months = <String>[
          for (final name in names) await h.notebook(name, parentId: travel),
        ];
      },
    );
    await pickFromDeck(h, '旅行');

    // 手机宽度两列：收起时列出前三本，第四格为“还有 3 本”。
    expect(inGrid(find.text('6')), findsOneWidget);
    for (final name in names.take(3)) {
      expect(inGrid(find.text(name)), findsOneWidget);
    }
    for (final name in names.skip(3)) {
      expect(inGrid(find.text(name)), findsNothing);
    }
    expect(inGrid(find.text('还有 3 本')), findsOneWidget);
    expect(inGrid(find.text('收起')), findsNothing);
    final firstTop = tester.getTopLeft(inGrid(find.text('一月'))).dy;
    expect(tester.getTopLeft(inGrid(find.text('二月'))).dy, firstTop);
    expect(
      tester.getTopLeft(inGrid(find.text('三月'))).dy,
      greaterThan(firstTop),
    );

    await tester.tap(inGrid(find.text('还有 3 本')));
    await h.settleAll();
    for (final name in names) {
      expect(inGrid(find.text(name)), findsOneWidget);
    }
    expect(inGrid(find.text('还有 3 本')), findsNothing);
    expect(inGrid(find.text('收起')), findsOneWidget);

    // 进了子本再回来仍是展开的。
    await tester.tap(inGrid(find.text('六月')));
    await h.settleAll();
    expect(scopeId(tester), months.last);
    await tester.binding.handlePopRoute();
    await h.settleAll();
    expect(scopeId(tester), travel);
    expect(inGrid(find.text('六月')), findsOneWidget);

    await tester.tap(inGrid(find.text('收起')));
    await h.settleAll();
    expect(inGrid(find.text('六月')), findsNothing);
    expect(inGrid(find.text('还有 3 本')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await h.unmount();
  });

  testWidgets('children that fit in two rows show without a fold cell', (
    tester,
  ) async {
    const names = <String>['春', '夏', '秋', '冬'];
    final h = await pumpHome(
      tester,
      seed: (h) async {
        travel = await h.notebook('旅行');
        for (final name in names) {
          await h.notebook(name, parentId: travel);
        }
      },
    );
    await pickFromDeck(h, '旅行');
    for (final name in names) {
      expect(inGrid(find.text(name)), findsOneWidget);
    }
    expect(inGrid(find.textContaining('还有')), findsNothing);
    expect(inGrid(find.text('收起')), findsNothing);
    await h.unmount();
  });

  testWidgets('deleting the child you are in goes back to its parent', (
    tester,
  ) async {
    final h = await pumpHome(tester, seed: seedTravel);
    await pickFromDeck(h, '旅行');
    await tester.tap(inGrid(find.text('2025')));
    await h.settleAll();
    expect(scopeId(tester), year);

    await tester.tap(
      find.descendant(
        of: find.byType(NotebookHeaderCard),
        matching: find.byTooltip('更多操作'),
      ),
    );
    await h.settleAll();
    await tester.tap(find.text('删除').last);
    await h.settleAll();
    // 有子本时确认框说明子本会移到上一层。
    expect(find.text('1 本子日记本会移到上一层，不会删除'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '删除'));
    await h.settleAll();

    expect(scopeId(tester), travel);
    expect(find.text('日记本已删除'), findsNothing);
    // “东京”提到了“旅行”下面。
    expect(inGrid(find.text('东京')), findsOneWidget);
    expect((await h.notebookRow(tokyo))!.parentId, travel);
    await h.unmount();
  });

  testWidgets('a child deleted elsewhere falls back to its parent', (
    tester,
  ) async {
    final h = await pumpHome(tester, seed: seedTravel);
    await pickFromDeck(h, '旅行');
    await tester.tap(inGrid(find.text('2025')));
    await h.settleAll();

    await tester.runAsync(() => h.database.deleteNotebook(year));
    await h.settleAll();
    expect(scopeId(tester), travel);
    expect(find.text('日记本已删除'), findsOneWidget);
    await h.unmount();
  });

  group('lock scopes', () {
    late String vault;
    late String daily;
    late String diaryBook;

    Future<void> seedLocks(DiaryDraftsHarness h) async {
      vault = await h.notebook('保险箱', visibility: NotebookVisibility.locked);
      daily = await h.notebook('日常', parentId: vault);
      travel = await h.notebook('旅行');
      diaryBook = await h.notebook(
        '心事',
        parentId: travel,
        visibility: NotebookVisibility.locked,
      );
      await h.diary('秘密', notebookIds: <String>[daily]);
      await h.diary('心里话', notebookIds: <String>[diaryBook]);
      await h.diary('出发', notebookIds: <String>[travel]);
    }

    testWidgets('moving within one locked tree asks only once', (tester) async {
      final auth = FakeDeviceAuth(results: <bool>[true]);
      final h = await pumpHome(tester, seed: seedLocks, auth: auth);
      await pickFromDeck(h, '保险箱');
      expect(auth.reasons, hasLength(1));
      expect(scopeId(tester), vault);

      await tester.tap(inGrid(find.text('日常')));
      await h.settleAll();
      expect(scopeId(tester), daily);
      await tester.binding.handlePopRoute();
      await h.settleAll();
      expect(scopeId(tester), vault);
      expect(auth.reasons, hasLength(1));
      await h.unmount();
    });

    testWidgets('a locked child of a plain parent still asks', (tester) async {
      final auth = FakeDeviceAuth(results: <bool>[false, true]);
      final h = await pumpHome(tester, seed: seedLocks, auth: auth);
      await pickFromDeck(h, '旅行');
      expect(auth.reasons, isEmpty);
      // 比父本更私密的子本不汇总进父本的列表。
      expect(find.text('出发'), findsOneWidget);
      expect(find.text('心里话'), findsNothing);

      await tester.tap(inGrid(find.text('心事')));
      await h.settleAll();
      expect(auth.reasons, <String>['解锁「心事」']);
      expect(scopeId(tester), travel);

      await tester.tap(inGrid(find.text('心事')));
      await h.settleAll();
      expect(scopeId(tester), diaryBook);
      expect(find.text('心里话'), findsOneWidget);
      // 回到普通的父本不用验证。
      await tester.binding.handlePopRoute();
      await h.settleAll();
      expect(scopeId(tester), travel);
      expect(auth.reasons, hasLength(2));
      await h.unmount();
    });
  });
}
