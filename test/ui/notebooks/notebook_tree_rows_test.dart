import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/ui/notebooks/controllers/notebook_lock_flow.dart';
import 'package:node_diary/ui/notebooks/viewmodels/notebook_tree.dart';
import 'package:node_diary/ui/notebooks/viewmodels/notebook_tree_rows.dart';
import 'package:node_diary/ui/notebooks/viewmodels/notebook_view.dart';

/// 嵌套的界面口径：树形行与缩进、兄弟间拖动换算、私密继承的提示来源，以及
/// 同一上锁范围里切换不再验证。
NotebookRow _row(
  String id, {
  String? parent,
  int order = 0,
  NotebookKind kind = NotebookKind.manual,
  NotebookVisibility visibility = NotebookVisibility.normal,
  bool closed = false,
}) {
  final now = DateTime(2026, 10, 1);
  return NotebookRow(
    id: id.hashCode,
    notebookId: id,
    name: id,
    kind: kind.name,
    visibility: visibility.name,
    payload: NotebookPayload.defaults.encode(),
    sortOrder: order,
    isPinned: false,
    isClosed: closed,
    createdAt: now,
    updatedAt: now,
    parentId: parent,
  );
}

List<(String, int)> _flat(List<NotebookTreeRow> rows) => <(String, int)>[
  for (final row in rows) (row.notebook.id, row.indent),
];

void main() {
  // 旅行 > 2025 > 东京；旅行 > 2024；读书（顶层）；照片（智能，旅行的子本）。
  final tree = NotebookTree(<NotebookRow>[
    _row('旅行', order: 0),
    _row('2025', parent: '旅行', order: 1),
    _row('东京', parent: '2025', order: 2),
    _row('2024', parent: '旅行', order: 3, closed: true),
    _row('读书', order: 4),
    _row('照片', parent: '旅行', order: 5, kind: NotebookKind.smart),
  ]);

  test('tree rows follow depth-first order with indents per level', () {
    expect(_flat(notebookTreeRows(tree)), <(String, int)>[
      ('旅行', 0),
      ('2025', 1),
      ('东京', 2),
      ('2024', 1),
      ('照片', 1),
      ('读书', 0),
    ]);
  });

  test('a filtered-out parent lifts its children one level', () {
    final rows = notebookTreeRows(
      tree,
      include: (notebook) => notebook.id != '2025',
    );
    expect(_flat(rows), contains(('东京', 1)));
  });

  test('subtree rows list every descendant under its root', () {
    expect(
      _flat(notebookSubtreeRows(tree, <NotebookView>[tree['旅行']!])),
      <(String, int)>[
        ('旅行', 0),
        ('2025', 1),
        ('东京', 2),
        ('2024', 1),
        ('照片', 1),
      ],
    );
  });

  test('collapsing hides every descendant but not the collapsed book', () {
    expect(notebookFoldedIds(tree, const <String>{}), isEmpty);
    expect(notebookFoldedIds(tree, <String>{'旅行'}), <String>{
      '2025',
      '东京',
      '2024',
      '照片',
    });
    // 只收起中间一层：上级照常，孙本藏起。
    expect(notebookFoldedIds(tree, <String>{'2025'}), <String>{'东京'});
    // 没有子本的、不存在的 id 不藏任何行。
    expect(notebookFoldedIds(tree, <String>{'读书', '已删除'}), isEmpty);
  });

  group('foldable picker rows', () {
    test('only rows with listed children are parents; collapsing hides '
        'their listed descendants', () {
      final rows = notebookTreeRows(tree);
      final open = notebookRowsFold(rows, const <String>{});
      expect(open.parents, <String>{'旅行', '2025'});
      expect(open.folded, isEmpty);

      final travel = notebookRowsFold(rows, <String>{'旅行'});
      expect(travel.folded, <String>{'2025', '东京', '2024', '照片'});
      // 只收起中间一层：兄弟与上级照常。
      expect(notebookRowsFold(rows, <String>{'2025'}).folded, <String>{'东京'});
      // 没有列出来的子本的行收起了也不藏任何行。
      expect(notebookRowsFold(rows, <String>{'读书', '已删除'}).folded, isEmpty);
    });

    test('children lifted past an excluded parent follow the listed one', () {
      // 2025 不列出：东京提到旅行下面一层，跟着旅行收起。
      final rows = notebookTreeRows(
        tree,
        include: (notebook) => notebook.id != '2025',
      );
      final fold = notebookRowsFold(rows, <String>{'旅行', '2025'});
      expect(fold.parents, <String>{'旅行'});
      expect(fold.folded, <String>{'东京', '2024', '照片'});
      expect(notebookRowAncestors(rows, '东京'), <String>['旅行']);
    });

    test('a parent whose children are all excluded has no toggle', () {
      // 选本面板只列普通、没合上的：旅行下面剩 2025 > 东京，读书没有子本。
      final rows = notebookTreeRows(
        tree,
        include: (notebook) =>
            notebook.isManual && !notebook.isClosed && notebook.id != '2025',
      );
      expect(_flat(rows), <(String, int)>[('旅行', 0), ('东京', 1), ('读书', 0)]);
      expect(notebookRowsFold(rows, const <String>{}).parents, <String>{'旅行'});
      final onlyTravel = notebookTreeRows(
        tree,
        include: (notebook) => notebook.id == '旅行' || notebook.id == '读书',
      );
      expect(notebookRowsFold(onlyTravel, const <String>{}).parents, isEmpty);
    });

    test('row ancestors list the listed chain from the top', () {
      final rows = notebookTreeRows(tree);
      expect(notebookRowAncestors(rows, '东京'), <String>['旅行', '2025']);
      expect(notebookRowAncestors(rows, '2024'), <String>['旅行']);
      expect(notebookRowAncestors(rows, '读书'), isEmpty);
      expect(notebookRowAncestors(rows, '不存在'), isEmpty);
    });
  });

  group('sibling order after a drag', () {
    final ids = <String>['旅行', '2025', '东京', '2024', '照片', '读书'];
    String? parentOf(String id) => tree[id]!.parentId;

    test('moving a child up reorders it among its siblings', () {
      // 把“照片”拖到“2025”前面。
      expect(notebookSiblingOrderAfterDrag(ids, 4, 1, parentOf), <String>[
        '照片',
        '2025',
        '2024',
      ]);
    });

    test('dropping into another subtree keeps the parent', () {
      // 把“读书”拖进“旅行”的子本中间：仍是顶层，排在“旅行”之后（原位）。
      expect(notebookSiblingOrderAfterDrag(ids, 5, 2, parentOf), <String>[
        '旅行',
        '读书',
      ]);
      // 把“2025”拖到最底下：只是排到兄弟最后。
      expect(notebookSiblingOrderAfterDrag(ids, 1, 5, parentOf), <String>[
        '2024',
        '照片',
        '2025',
      ]);
    });
  });

  test('inherited privacy names the nearest parent that set it', () {
    final private = NotebookTree(<NotebookRow>[
      _row('保险箱', visibility: NotebookVisibility.locked),
      _row('日常', parent: '保险箱', order: 1),
      _row('隐藏', visibility: NotebookVisibility.hidden, order: 2),
    ]);
    final locked = notebookInheritedPrivacy(
      private,
      private['日常'],
      NotebookVisibility.normal,
    );
    expect(locked?.source.id, '保险箱');
    expect(locked?.visibility, NotebookVisibility.locked);
    // 自己已经同样严格时不提示。
    expect(
      notebookInheritedPrivacy(
        private,
        private['保险箱'],
        NotebookVisibility.locked,
      ),
      isNull,
    );
    expect(
      notebookInheritedPrivacy(
        private,
        private['隐藏'],
        NotebookVisibility.normal,
      )?.visibility,
      NotebookVisibility.hidden,
    );
    expect(
      notebookInheritedPrivacy(private, null, NotebookVisibility.normal),
      isNull,
    );
  });

  test('switching inside one lock scope needs no new authentication', () {
    final locks = NotebookTree(<NotebookRow>[
      _row('保险箱', visibility: NotebookVisibility.locked),
      _row('日常', parent: '保险箱', order: 1),
      _row('旅行', order: 2),
      _row('日记', parent: '旅行', order: 3, visibility: NotebookVisibility.locked),
    ]);
    // 从全部日记进入：要验证。
    expect(notebookSwitchRequiresAuth(locks, locks['日常']!), isTrue);
    // 上锁的父本与随之上锁的子本之间：不再验证。
    expect(
      notebookSwitchRequiresAuth(locks, locks['日常']!, fromId: '保险箱'),
      isFalse,
    );
    expect(
      notebookSwitchRequiresAuth(locks, locks['保险箱']!, fromId: '日常'),
      isFalse,
    );
    // 普通父本里进入自己上了锁的子本：仍要验证；回到父本不用。
    expect(
      notebookSwitchRequiresAuth(locks, locks['日记']!, fromId: '旅行'),
      isTrue,
    );
    expect(
      notebookSwitchRequiresAuth(locks, locks['旅行']!, fromId: '日记'),
      isFalse,
    );
    // 不同的上锁范围之间：要验证。
    expect(
      notebookSwitchRequiresAuth(locks, locks['日记']!, fromId: '保险箱'),
      isTrue,
    );
  });

  group('deep nesting rows and visual indent clamping', () {
    test(
      'keeps exact logical indents for folding while capping visual width',
      () {
        final deepTree = NotebookTree(<NotebookRow>[
          _row('L1', order: 0),
          _row('L2', parent: 'L1', order: 1),
          _row('L3', parent: 'L2', order: 2),
          _row('L4', parent: 'L3', order: 3),
          _row('L5', parent: 'L4', order: 4),
          _row('L6', parent: 'L5', order: 5),
          _row('L7', parent: 'L6', order: 6),
        ]);
        final rows = notebookTreeRows(deepTree);
        expect(_flat(rows), <(String, int)>[
          ('L1', 0),
          ('L2', 1),
          ('L3', 2),
          ('L4', 3),
          ('L5', 4),
          ('L6', 5),
          ('L7', 6),
        ]);
        // 超过视觉上限的层级仍按真实逻辑缩进折叠，L5 收起时会藏起 L6 与 L7。
        final foldAtL5 = notebookRowsFold(rows, <String>{'L5'});
        expect(foldAtL5.parents, <String>{'L1', 'L2', 'L3', 'L4', 'L5', 'L6'});
        expect(foldAtL5.folded, <String>{'L6', 'L7'});
        expect(notebookRowAncestors(rows, 'L7'), <String>[
          'L1',
          'L2',
          'L3',
          'L4',
          'L5',
          'L6',
        ]);

        expect(notebookTreeIndentWidth(0), 0);
        expect(notebookTreeIndentWidth(1), notebookTreeIndentStep);
        expect(
          notebookTreeIndentWidth(notebookTreeMaxVisualIndent),
          notebookTreeMaxVisualIndent * notebookTreeIndentStep,
        );
        expect(
          notebookTreeIndentWidth(notebookTreeMaxVisualIndent + 3),
          notebookTreeMaxVisualIndent * notebookTreeIndentStep,
        );
        expect(notebookTreeIndentWidth(10, step: 16), 4 * 16);
        expect(notebookMaxRowIndent(rows), 6);

        // 320dp 窄屏（可用 288dp，预留 268dp 给固定件与最小标题宽）：缩进总预算
        // 收紧到 20dp，按 1..4 级等比缩放，超过 4 级仍封顶在 20dp。
        expect(
          notebookTreeIndentWidth(
            1,
            availableWidth: 288,
            reservedWidth: 268,
            maxIndentInList: 6,
          ),
          closeTo(5, 1e-9),
        );
        expect(
          notebookTreeIndentWidth(
            4,
            availableWidth: 288,
            reservedWidth: 268,
            maxIndentInList: 6,
          ),
          closeTo(20, 1e-9),
        );
        expect(
          notebookTreeIndentWidth(
            6,
            availableWidth: 288,
            reservedWidth: 268,
            maxIndentInList: 6,
          ),
          closeTo(20, 1e-9),
        );
        // 400dp 常规宽度（预算 100dp >= 80dp）：保持完整 20dp/层。
        expect(
          notebookTreeIndentWidth(
            4,
            availableWidth: 368,
            reservedWidth: 268,
            maxIndentInList: 6,
          ),
          80,
        );
      },
    );
  });
}
