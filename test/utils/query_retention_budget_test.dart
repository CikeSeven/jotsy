import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/utils/provider_retention.dart';
import 'package:node_diary/utils/query_retention_budget.dart';

void main() {
  testWidgets(
    'idle byte budget evicts oldest queries and never an active query',
    (tester) async {
      final budget = QueryRetentionBudget(maxEntries: 10, maxBytes: 100);
      final query = Provider.autoDispose.family<int, int>((ref, id) {
        retainQueryWhileRecentlyUsed(ref, estimatedBytes: () => 60);
        return id;
      });
      final container = ProviderContainer(
        overrides: [queryRetentionBudgetProvider.overrideWithValue(budget)],
      );
      addTearDown(container.dispose);
      final active = container.listen(query(0), (_, _) {});
      addTearDown(active.close);
      container.listen(query(1), (_, _) {}).close();
      container.listen(query(2), (_, _) {}).close();
      await tester.pump(const Duration(milliseconds: 20));
      expect(container.exists(query(0)), isTrue);
      expect(container.exists(query(1)), isFalse);
      expect(container.exists(query(2)), isTrue);
      expect(budget.retainedBytes, 60);
      await tester.pump(queryIdleRetention);
      expect(container.exists(query(0)), isTrue);
      expect(container.exists(query(2)), isFalse);
      expect(budget.idleEntries, 0);
    },
  );

  test('an idle result growing past budget is released on update', () {
    final budget = QueryRetentionBudget(maxBytes: 100);
    var bytes = 20;
    var releases = 0;
    budget.retain(Object(), bytes: () => bytes, release: () => releases++);
    bytes = 120;
    budget.trim();
    expect(releases, 1);
    expect(budget.retainedBytes, 0);
  });

  test('groupKey supersedes previous idle window and clear evicts all', () {
    final budget = QueryRetentionBudget(maxEntries: 8, maxBytes: 1024);
    final released = <String>[];

    budget.retain(
      'page-20',
      groupKey: 'home-filter',
      bytes: () => 100,
      release: () => released.add('page-20'),
    );
    budget.retain(
      'other-query',
      groupKey: 'calendar',
      bytes: () => 50,
      release: () => released.add('other-query'),
    );
    // Expanding the same paginated group immediately releases the superseded window.
    budget.retain(
      'page-40',
      groupKey: 'home-filter',
      bytes: () => 200,
      release: () => released.add('page-40'),
    );

    expect(released, <String>['page-20']);
    expect(budget.idleEntries, 2);
    expect(budget.retainedBytes, 250);

    budget.clear();
    expect(released, <String>['page-20', 'other-query', 'page-40']);
    expect(budget.idleEntries, 0);
    expect(budget.retainedBytes, 0);
  });
}
