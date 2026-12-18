import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/app_service.dart';

/// AI 记录的读取（实时查询）。对话与消息不参与局域网同步；AI 回顾
/// （`ai_results` 中 `kind = 'recap'`）与读后回应（`kind = 'reply'`）参与同步，
/// 基于 Drift `.watch()` 写库后自动刷新，无需加入 `syncedDataRefreshProvider`
/// 的失效清单。

/// 对话与结果的总条数（隐私页“清除全部 AI 记录”）。
final aiRecordCountProvider = StreamProvider.autoDispose<int>((Ref ref) {
  return ref.watch(appDatabaseProvider).watchAiRecordCount();
});

/// 对话列表；参数为检索词（空串为全部）。离开抽屉或改搜索词即释放旧 Drift 流。
final aiConversationsProvider = StreamProvider.autoDispose
    .family<List<AiConversationRow>, String>((Ref ref, String query) {
      return ref.watch(appDatabaseProvider).watchAiConversations(query: query);
    });

/// 一次对话。
final aiConversationProvider = StreamProvider.autoDispose
    .family<AiConversationRow?, String>((Ref ref, String conversationId) {
      return ref.watch(appDatabaseProvider).watchAiConversation(conversationId);
    });

/// 一次对话的消息（导出页等一次性展示，离开即释放全量消息与 SQLite 监听）。
final aiMessagesProvider = StreamProvider.autoDispose
    .family<List<AiMessageRow>, String>((Ref ref, String conversationId) {
      return ref.watch(appDatabaseProvider).watchAiMessages(conversationId);
    });

/// 一次对话末尾窗口查询参数。
typedef AiMessagesWindowQuery = ({String conversationId, int limit});

/// 一次对话末尾若干条消息（按时间新 → 旧），超长对话页按需扩大窗口；
/// 扩窗或切换对话后自动销毁旧窗口的 Drift 流订阅，避免内存与 SQLite 监听泄漏。
final aiMessagesWindowProvider = StreamProvider.autoDispose
    .family<AiMessageWindow, AiMessagesWindowQuery>((
      Ref ref,
      AiMessagesWindowQuery query,
    ) {
      return ref
          .watch(appDatabaseProvider)
          .watchAiMessagesTail(query.conversationId, limit: query.limit);
    });

/// 每段对话最近一条非空消息的单行摘要（历史抽屉用，自动销毁）。
final aiConversationSnippetsProvider =
    StreamProvider.autoDispose<Map<String, String>>((Ref ref) {
      return ref.watch(appDatabaseProvider).watchAiConversationSnippets();
    });

/// 某篇日记的读后回应（翻走或退出预览即自动释放 SQLite 监听）。
final aiRepliesProvider = StreamProvider.autoDispose
    .family<List<AiResultRow>, String>((Ref ref, String diaryId) {
      return ref.watch(appDatabaseProvider).watchAiRepliesForDiary(diaryId);
    });

/// 最近的回顾（新 → 旧）。
final aiRecapsProvider = StreamProvider.autoDispose<List<AiResultRow>>((
  Ref ref,
) {
  return ref.watch(appDatabaseProvider).watchAiRecaps();
});

/// 一份结果（回顾详情页）。
final aiResultProvider = StreamProvider.autoDispose
    .family<AiResultRow?, String>((Ref ref, String resultId) {
      return ref.watch(appDatabaseProvider).watchAiResult(resultId);
    });

/// 私密日记的业务 id（实时）：决定预览页的单篇 AI 入口是否出现（私密日记
/// 只在用户允许时可用）。随日记本可见性、收录变化与局域网同步写入刷新。
final aiPrivateDiaryIdsProvider = StreamProvider.autoDispose<Set<String>>((
  Ref ref,
) {
  return ref.watch(appDatabaseProvider).watchPrivateDiaryIds();
});
