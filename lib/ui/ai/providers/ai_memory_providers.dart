// AI 记忆系统的 Riverpod Providers：实时流、整理任务状态与生命周期维护。

import 'dart:async';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/ai/ai_provider_config.dart';
import '../../../core/services/app_service.dart';
import '../../../core/services/http_cancel_token.dart';
import '../controllers/ai_memory_consolidation_flow.dart';
import '../controllers/ai_memory_migration.dart';
import '../models/ai_preference_parts.dart';
import '../providers/ai_providers.dart';

/// 记忆模块是否可用（AI 总开关开 + 有可用模型 + 记忆模块已开启）。
final aiMemoryAvailableProvider = Provider<bool>(
  (Ref ref) => ref.watch(aiModuleAvailableProvider(AiModule.memory)),
);

/// 全部非删除记忆条目实时流（离开记忆页自动释放 SQLite 监听与行缓存）。
final aiMemoriesProvider = StreamProvider.autoDispose<List<AiMemoryRow>>(
  (Ref ref) => ref.watch(appDatabaseProvider).watchAiMemories(),
);

/// 指定状态的记忆条目实时流（如 pending / deleted / active）。
final aiMemoriesByStatusProvider = StreamProvider.autoDispose
    .family<List<AiMemoryRow>, String>(
      (Ref ref, String status) =>
          ref.watch(appDatabaseProvider).watchAiMemories(status: status),
    );

/// 关联到某个实体的记忆条目实时流。
final aiMemoriesForEntityProvider = StreamProvider.autoDispose
    .family<List<AiMemoryRow>, String>(
      (Ref ref, String entityId) =>
          ref.watch(appDatabaseProvider).watchAiMemories(entityId: entityId),
    );

/// 单条记忆实时流。
final aiMemoryProvider = StreamProvider.autoDispose
    .family<AiMemoryRow?, String>(
      (Ref ref, String memoryId) =>
          ref.watch(appDatabaseProvider).watchAiMemory(memoryId),
    );

/// 单条记忆 / 实体的来源实时流。
final aiMemorySourcesProvider = StreamProvider.autoDispose
    .family<List<AiMemorySourceRow>, String>(
      (Ref ref, String memoryId) =>
          ref.watch(appDatabaseProvider).watchAiMemorySources(memoryId),
    );

/// 待确认条数。
final aiPendingMemoryCountProvider = StreamProvider.autoDispose<int>(
  (Ref ref) => ref.watch(appDatabaseProvider).watchPendingAiMemoryCount(),
);

/// 活跃记忆条数。
final aiActiveMemoryCountProvider = StreamProvider.autoDispose<int>(
  (Ref ref) => ref.watch(appDatabaseProvider).watchActiveAiMemoryCount(),
);

/// 全部非删除实体（人物 / 地点 / 宠物 / 组织）实时流。
final aiMemoryEntitiesProvider =
    StreamProvider.autoDispose<List<AiMemoryEntityRow>>(
      (Ref ref) => ref.watch(appDatabaseProvider).watchAiMemoryEntities(),
    );

/// 单个实体实时流。
final aiMemoryEntityProvider = StreamProvider.autoDispose
    .family<AiMemoryEntityRow?, String>(
      (Ref ref, String entityId) =>
          ref.watch(appDatabaseProvider).watchAiMemoryEntity(entityId),
    );

/// 记忆修改日志（空字符串为全局最近日志）。
final aiMemoryLogsProvider = StreamProvider.autoDispose
    .family<List<AiMemoryLogRow>, String>(
      (Ref ref, String targetId) => ref
          .watch(appDatabaseProvider)
          .watchAiMemoryLogs(targetId: targetId.isEmpty ? null : targetId),
    );

/// 最近的整理运行记录。
final aiMemoryRunsProvider = StreamProvider.autoDispose<List<AiMemoryRunRow>>(
  (Ref ref) => ref.watch(appDatabaseProvider).watchAiMemoryRuns(),
);

/// 整理记忆进行中的状态（常驻于应用级 Provider，离开记忆页不中断）。
@immutable
class AiMemoryConsolidationState {
  const AiMemoryConsolidationState({
    this.running = false,
    this.currentChunk = 0,
    this.totalChunks = 0,
    this.startedAt,
    this.lastOutcome,
  });

  final bool running;
  final int currentChunk;
  final int totalChunks;
  final DateTime? startedAt;
  final AiMemoryConsolidationOutcome? lastOutcome;
}

class AiMemoryConsolidationNotifier
    extends Notifier<AiMemoryConsolidationState> {
  HttpCancelToken? _token;

  @override
  AiMemoryConsolidationState build() {
    ref.onDispose(() => _token?.cancel());
    return const AiMemoryConsolidationState();
  }

  /// 停止当前正在执行的整理（已完成的块会保留）。
  void stop() {
    _token?.cancel();
  }

  /// 启动一次整理并返回结果报告。
  Future<AiMemoryConsolidationOutcome?> run({
    required Locale locale,
    required AiMemoryPendingWorkload workload,
    bool updateWatermark = true,
    AiResolvedModel? reconcileModel,
  }) async {
    if (state.running) return null;
    final token = _token = HttpCancelToken();
    final prefs = ref.read(aiPreferencesProvider);
    final database = ref.read(appDatabaseProvider);
    final startedAt = DateTime.now();
    state = AiMemoryConsolidationState(
      running: true,
      currentChunk: 0,
      totalChunks: workload.estimatedRequests,
      startedAt: startedAt,
      lastOutcome: state.lastOutcome,
    );
    try {
      final service = await ref.read(aiServiceProvider.future);
      final outcome = await executeAiMemoryConsolidation(
        database: database,
        service: service,
        prefs: prefs,
        locale: locale,
        workload: workload,
        cancelToken: token,
        updateWatermark: updateWatermark,
        reconcileModel: reconcileModel,
        onProgress: (current, total) {
          state = AiMemoryConsolidationState(
            running: true,
            currentChunk: current,
            totalChunks: total,
            startedAt: startedAt,
            lastOutcome: state.lastOutcome,
          );
        },
      );
      state = AiMemoryConsolidationState(
        running: false,
        currentChunk: 0,
        totalChunks: 0,
        lastOutcome: outcome,
      );
      return outcome;
    } finally {
      if (identical(_token, token)) _token = null;
      if (state.running) {
        state = AiMemoryConsolidationState(
          running: false,
          lastOutcome: state.lastOutcome,
        );
      }
    }
  }
}

final aiMemoryConsolidationProvider =
    NotifierProvider<AiMemoryConsolidationNotifier, AiMemoryConsolidationState>(
      AiMemoryConsolidationNotifier.new,
    );

/// 应用级记忆生命周期维护（挂在应用根部）：
/// 1. 启动与偏好变动时自动幂等迁移旧版 `aboutMe` 至 `user_written` 记忆（D6）；
/// 2. 隐私排除设置变化时重新校验记忆来源可用性（`suspended` ↔ `active`）；
/// 3. 启动时清理超过 30 天的最近删除记忆与超期变更日志；
/// 4. 开启 D3 自动整理开关时按周期静默检查一次。
final aiMemoryLifecycleProvider = Provider<void>((Ref ref) {
  final db = ref.watch(appDatabaseProvider);

  // 启动清理过期删除与超期日志
  unawaited(db.purgeExpiredAiMemoriesAndLogs());

  // 监听偏好变化：触发 `aboutMe` 迁移与隐私排除重算
  ref.listen(aiPreferencesProvider, (previous, next) {
    if (next.aboutMe.trim().isNotEmpty) {
      unawaited(
        ref
            .read(settingsServiceProvider.future)
            .then(
              (settings) => migrateLegacyAboutMeToMemories(
                database: db,
                settings: settings,
              ),
            ),
      );
    }
    if (previous != null &&
        (!setEquals(
              previous.privacy.excludedNotebookIds,
              next.privacy.excludedNotebookIds,
            ) ||
            !setEquals(
              previous.privacy.excludedTagNames,
              next.privacy.excludedTagNames,
            ))) {
      unawaited(
        db.revalidateAiMemorySources(
          excludedNotebookIds: next.privacy.excludedNotebookIds,
          excludedTagNames: next.privacy.excludedTagNames,
        ),
      );
    }
  }, fireImmediately: true);
});
