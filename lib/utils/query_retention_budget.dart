import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/services/app_memory_manager.dart';

/// 一个 ProviderContainer 内所有闲置查询共用的预算。活动查询不登记，不能
/// 因预算而释放当前页面；恢复监听时移出，下一次闲置重新排到 LRU 末尾。
/// 文本字节是保守估计，不包含数据库、图片与活动页面的资源。
class QueryRetentionBudget {
  QueryRetentionBudget({this.maxEntries = 8, this.maxBytes = 12 * 1024 * 1024});

  final int maxEntries;
  final int maxBytes;
  final _idle =
      <
        Object,
        ({Object? groupKey, int Function() bytes, void Function() release})
      >{};

  int get idleEntries => _idle.length;
  int get retainedBytes =>
      _idle.values.fold(0, (total, entry) => total + entry.bytes());

  void retain(
    Object key, {
    Object? groupKey,
    required int Function() bytes,
    required void Function() release,
  }) {
    _idle.remove(key);
    // 同组分页查询（例如同一筛选条件从 limit=20 扩窗到 40/60/80）进入闲置时，
    // 立即释放被替代的旧窗口，避免最多 12 条重叠的 Drift `.watch()` 流同时活跃。
    if (groupKey != null) {
      final superseded = <Object>[
        for (final entry in _idle.entries)
          if (entry.value.groupKey == groupKey) entry.key,
      ];
      for (final oldKey in superseded) {
        this.release(oldKey);
      }
    }
    _idle[key] = (groupKey: groupKey, bytes: bytes, release: release);
    trim();
  }

  void forget(Object key) => _idle.remove(key);

  void release(Object key) => _idle.remove(key)?.release();

  /// 立即释放全部闲置查询（切后台或内存压力时调用，不影响活动中的页面）。
  void clear() {
    while (_idle.isNotEmpty) {
      release(_idle.keys.first);
    }
  }

  /// 闲置中的流仍可能推送新结果；大小变化后也检查，不能只在离开页面时限额。
  void trim() {
    while (_idle.isNotEmpty &&
        (_idle.length > maxEntries || retainedBytes > maxBytes)) {
      release(_idle.keys.first);
    }
  }
}

final queryRetentionBudgetProvider = Provider<QueryRetentionBudget>((ref) {
  final budget = QueryRetentionBudget();
  final unregister = AppMemoryManager.instance.registerTrimmer((_) {
    budget.clear();
  });
  ref.onDispose(() {
    unregister();
    budget.clear();
  });
  return budget;
});
