// 日记滚动位置记忆的全局本机存储（预览页与阅读式编辑页共用）。
//
// 输入：来自预览页 / 编辑页的锚点写入（带 writer 令牌以区分来源）与
// `SettingsService` 的本地偏好键 `app.settings.diary_scroll_positions`。
// 输出：按日记 id 同步查询最新锚点与修订号（供返回预览页时判断另一端是否滚过）。
// 副作用：内存映射实时更新，落盘防抖 400ms，切后台、离开页面或关闭开关时立即
// 刷盘或清空；覆盖恢复全量数据时由 DataArchiveService 直接清理磁盘缓存，并经
// `DataArchiveService.replacedAllListeners` 同步清空已存活的内存实例。

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/app_service.dart';
import '../../../core/services/data_archive_service.dart';
import '../../../core/services/settings_service.dart';
import '../models/diary_scroll_position.dart';
import 'diary_preview_style_provider.dart';

/// 单篇日记的滚动位置读取快照。
typedef DiaryScrollMemoryEntry = ({
  DiaryScrollPosition? position,
  int revision,
  Object? lastWriter,
});

/// 本机滚动位置记忆存储。不走 autoDispose，跨页面切换保持内存最新值与修订号。
///
/// 不直接 `ref.watch(settingsServiceProvider)` 重建实例，避免设置服务从
/// `AsyncLoading` 变为 `AsyncData` 时中途销毁旧实例导致页面持有的引用失效；
/// 改为经 `ref.listen` 在设置就绪后热挂载。
final diaryScrollMemoryProvider = Provider<DiaryScrollMemoryStore>((Ref ref) {
  final store = DiaryScrollMemoryStore(
    settings: ref.read(settingsServiceProvider).asData?.value,
  );
  ref.listen<AsyncValue<SettingsService>>(settingsServiceProvider, (_, next) {
    final settings = next.asData?.value;
    if (settings != null) {
      store.attachSettings(settings);
    }
  });
  // 任一入口（预览页样式、编辑器设置或备份恢复）把“记住滚动位置”关掉时立即
  // 清空旧记录，避免以后重新打开时跳到很久以前的停留处。
  ref.listen<bool>(
    diaryPreviewBehaviorProvider.select((b) => b.rememberScrollPosition),
    (bool? previous, bool next) {
      if (previous == true && !next) {
        unawaited(store.clearAll());
      }
    },
  );
  ref.onDispose(store.dispose);
  return store;
});

class DiaryScrollMemoryStore {
  DiaryScrollMemoryStore({
    required SettingsService? settings,
    this.persistDebounce = const Duration(milliseconds: 400),
    bool observeLifecycle = true,
  }) : _settings = settings,
       _positions = DiaryScrollPositions.decode(
         settings?.diaryScrollPositionsRaw,
       ) {
    DataArchiveService.replacedAllListeners.add(_onReplacedAll);
    if (observeLifecycle) {
      try {
        _lifecycle = AppLifecycleListener(
          onInactive: flushPending,
          onPause: flushPending,
          onHide: flushPending,
        );
      } catch (_) {
        // 纯 Dart 单测未初始化 WidgetsBinding 时静默跳过生命周期监听。
      }
    }
  }

  SettingsService? _settings;
  final Duration persistDebounce;
  DiaryScrollPositions _positions;
  final Map<String, int> _revisions = <String, int>{};
  final Map<String, Object?> _lastWriters = <String, Object?>{};
  Timer? _persistTimer;
  AppLifecycleListener? _lifecycle;
  bool _dirty = false;
  bool _disposed = false;

  /// 设置服务异步就绪后挂载：合入磁盘中已有的旧记录（不覆盖本轮会话已写入的
  /// 更新值），并将就绪前的脏数据立刻刷盘。
  void attachSettings(SettingsService settings) {
    if (_disposed || identical(_settings, settings)) return;
    _settings = settings;
    final stored = DiaryScrollPositions.decode(
      settings.diaryScrollPositionsRaw,
    );
    if (!stored.isEmpty) {
      var merged = stored;
      for (final id in _positions.diaryIds) {
        final inMemory = _positions[id];
        if (inMemory != null) {
          merged = merged.put(id, inMemory);
        }
      }
      _positions = merged;
    }
    if (_dirty) {
      flushPending();
    }
  }

  /// 读取 [diaryId] 最近记录的位置（含修订号与上次写入方令牌）。
  DiaryScrollMemoryEntry entryOf(String diaryId) => (
    position: _positions[diaryId],
    revision: _revisions[diaryId] ?? 0,
    lastWriter: _lastWriters[diaryId],
  );

  DiaryScrollPosition? positionOf(String diaryId) => _positions[diaryId];

  int revisionOf(String diaryId) => _revisions[diaryId] ?? 0;

  /// 记录 [diaryId] 的最新滚动锚点；[position] 为 null（或停在顶端）表示回到顶部。
  ///
  /// 内存同步更新，确保阅读页与编辑页切换瞬间即可拿到最新位置；写盘默认防抖
  /// 400ms，传 [flush] 为 true 时立即落盘（离开页面、切后台、销毁时）。
  void record(
    String diaryId,
    DiaryScrollPosition? position, {
    required Object writer,
    bool flush = false,
  }) {
    if (_disposed || diaryId.isEmpty) return;
    final normalized = position != null && position.isAtTop ? null : position;
    final previous = _positions[diaryId];
    final changed = switch ((previous, normalized)) {
      (null, null) => false,
      (final DiaryScrollPosition a, final DiaryScrollPosition b) =>
        !a.isEquivalentTo(b),
      _ => true,
    };
    if (changed) {
      _positions = normalized == null
          ? _positions.remove(diaryId)
          : _positions.put(diaryId, normalized);
      _revisions[diaryId] = (_revisions[diaryId] ?? 0) + 1;
      _lastWriters[diaryId] = writer;
      _dirty = true;
    }
    if (flush) {
      flushPending();
    } else if (changed) {
      _schedulePersist();
    }
  }

  void _schedulePersist() {
    _persistTimer?.cancel();
    _persistTimer = Timer(persistDebounce, flushPending);
  }

  /// 立即把未落盘的内存变化写入本地偏好。
  void flushPending() {
    _persistTimer?.cancel();
    _persistTimer = null;
    if (!_dirty) return;
    _dirty = false;
    final settings = _settings;
    if (settings == null) return;
    unawaited(settings.setDiaryScrollPositionsRaw(_positions.encode()));
  }

  /// 清空全部已记住的滚动位置（关闭开关或覆盖恢复备份时调用）。
  Future<void> clearAll() async {
    _persistTimer?.cancel();
    _persistTimer = null;
    _dirty = false;
    _positions = DiaryScrollPositions.empty;
    _revisions.clear();
    _lastWriters.clear();
    final settings = _settings;
    if (settings != null) {
      await settings.setDiaryScrollPositionsRaw(null);
    }
  }

  Future<void> _onReplacedAll() => clearAll();

  void dispose() {
    if (_disposed) return;
    flushPending();
    _disposed = true;
    _lifecycle?.dispose();
    _lifecycle = null;
    DataArchiveService.replacedAllListeners.remove(_onReplacedAll);
  }
}
