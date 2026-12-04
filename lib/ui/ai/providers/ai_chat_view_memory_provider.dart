import 'dart:collection';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/app_memory_manager.dart';

/// 对话页的界面状态（滚动位置、是否贴底、展开过的思考过程与工具详情）：
/// 每段对话一个 `PageStorageBucket`，以有界 LRU 保留最近访问的对话。
///
/// 对话页离开后（去了首页的某个 Tab 或日记本）再“回到对话”，新建的页面
/// 从这里取回离开前的样子；消息列表懒加载、滚出屏幕的项会被回收，展开状态
/// 也靠它保留。不落库：重启应用后从底部、全部收起开始。
final aiChatViewMemoryProvider = Provider<AiChatViewMemory>((Ref ref) {
  final memory = AiChatViewMemory();
  final unregister = AppMemoryManager.instance.registerTrimmer((level) {
    if (level != AppMemoryTrimLevel.background) {
      memory.clear();
    }
  });
  ref.onDispose(() {
    unregister();
    memory.clear();
  });
  return memory;
});

class AiChatViewMemory {
  static const int _maxBuckets = 24;
  final LinkedHashMap<String, PageStorageBucket> _buckets =
      LinkedHashMap<String, PageStorageBucket>();

  /// [conversationId] 的存储桶；还没有对话（空白新对话）时用共用的一个。
  PageStorageBucket bucketFor(String? conversationId) {
    final key = conversationId ?? '';
    final existing = _buckets.remove(key);
    if (existing != null) {
      _buckets[key] = existing;
      return existing;
    }
    final bucket = PageStorageBucket();
    _buckets[key] = bucket;
    while (_buckets.length > _maxBuckets) {
      _buckets.remove(_buckets.keys.first);
    }
    return bucket;
  }

  /// 对话删掉了：它的界面状态一并丢掉。
  void forget(String conversationId) => _buckets.remove(conversationId);

  /// 清空全部会话界面状态（内存压力或容器迁移时调用）。
  void clear() => _buckets.clear();
}
