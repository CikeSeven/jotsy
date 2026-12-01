import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'local_backup_models.dart';

/// 本地备份位置的持久化服务。
///
/// 职责边界：
/// - 所有本地备份位置存于单个 JSON 偏好键 `app.local_backup.targets`，经
///   [targetsNotifier] 通知界面；
/// - 与 `SettingsService` 隔离：本地路径、SAF 授权 URI、安全作用域书签与
///   记住的加密密码绝不进入备份 ZIP，也不参与局域网同步；
/// - 写入串行执行：自动备份更新链状态与用户在界面修改选项不会互相覆盖。
class LocalBackupSettingsService {
  LocalBackupSettingsService._(this._prefs, List<LocalBackupTarget> targets)
    : _targets = List<LocalBackupTarget>.unmodifiable(targets),
      targetsNotifier = ValueNotifier<List<LocalBackupTarget>>(
        List<LocalBackupTarget>.unmodifiable(targets),
      );

  static const String keyTargets = 'app.local_backup.targets';

  final SharedPreferences _prefs;
  final ValueNotifier<List<LocalBackupTarget>> targetsNotifier;
  final Map<String, int> _destinationVersions = <String, int>{};
  List<LocalBackupTarget> _targets;
  bool _disposed = false;
  Future<void> _pending = Future<void>.value();

  static Future<LocalBackupSettingsService> create() async {
    final prefs = await SharedPreferences.getInstance();
    return LocalBackupSettingsService._(
      prefs,
      LocalBackupTarget.decodeList(prefs.getString(keyTargets)),
    );
  }

  List<LocalBackupTarget> get targets => _targets;

  LocalBackupTarget? targetById(String id) {
    for (final target in _targets) {
      if (target.id == id) return target;
    }
    return null;
  }

  /// 查找已配置在同一物理目录的目标（用于新增与更换目录去重，防止两套配置
  /// 对同一文件夹执行互相冲突的保留与清理策略）。
  LocalBackupTarget? findTargetAtLocation({
    required LocalBackupStorageKind storageKind,
    required String location,
    String? canonicalPath,
    String? excludingId,
  }) {
    for (final target in _targets) {
      if (excludingId != null && target.id == excludingId) continue;
      if (sameLocalBackupDestination(
        storageKindA: target.storageKind,
        locationA: target.location,
        canonicalPathA: target.canonicalPath,
        storageKindB: storageKind,
        locationB: location,
        canonicalPathB: canonicalPath,
      )) {
        return target;
      }
    }
    return null;
  }

  /// 同一个底层位置（路径 / SAF URI / 书签）被多少个已保存目标引用，供移除
  /// 目标时决定是否释放 Android SAF 持久化权限。
  int countTargetsAtLocation(
    LocalBackupStorageKind kind,
    String location, {
    String? excludingId,
  }) {
    var count = 0;
    for (final target in _targets) {
      if (excludingId != null && target.id == excludingId) continue;
      if (target.storageKind == kind && target.location == location) {
        count++;
      }
    }
    return count;
  }

  /// 当前进程内该位置更换目录或被移除的次数。
  int destinationVersionOf(String id) => _destinationVersions[id] ?? 0;

  /// 新增或按 id 替换一个本地备份位置，保持原有顺序。
  ///
  /// 更换底层目录时忘记原有增量链并关闭自动备份，防止将旧链错误续写到新目录。
  Future<void> saveTarget(LocalBackupTarget target) {
    return _serialized(() async {
      final next = <LocalBackupTarget>[];
      var replaced = false;
      var nextVersion = destinationVersionOf(target.id);
      var destinationChanged = false;
      for (final existing in _targets) {
        if (existing.id == target.id) {
          final sameDestination = existing.sameDestinationAs(target);
          final options = sameDestination
              ? existing.options
              : existing.options.withoutChain().copyWith(autoBackup: false);
          destinationChanged = !sameDestination;
          if (destinationChanged) nextVersion++;
          next.add(
            target.copyWith(options: options, destinationVersion: nextVersion),
          );
          replaced = true;
        } else {
          next.add(existing);
        }
      }
      if (!replaced) {
        next.add(target.copyWith(destinationVersion: nextVersion));
      }
      await _write(next);
      if (destinationChanged) {
        _destinationVersions[target.id] = nextVersion;
      }
    });
  }

  /// 只更新某个位置的选项；位置已被移除时静默忽略。
  Future<void> updateOptions(
    String id,
    LocalBackupOptions Function(LocalBackupOptions options) update,
  ) {
    return _serialized(() async {
      var found = false;
      final next = <LocalBackupTarget>[
        for (final target in _targets)
          if (target.id == id) ...[
            () {
              found = true;
              return target.copyWith(options: update(target.options));
            }(),
          ] else
            target,
      ];
      if (!found) return;
      await _write(next);
    });
  }

  /// 只重命名某个位置；保留其目录、选项与目的地版本。
  Future<void> renameTarget(String id, String newName) {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return Future<void>.value();
    return _serialized(() async {
      var found = false;
      final next = <LocalBackupTarget>[
        for (final target in _targets)
          if (target.id == id) ...[
            () {
              found = true;
              return target.copyWith(name: trimmed);
            }(),
          ] else
            target,
      ];
      if (!found) return;
      await _write(next);
    });
  }

  /// 刷新展示路径（例如系统更新了卷标或显示名），不视作更换目的地。
  Future<void> updateDisplayPath(String id, String displayPath) =>
      updateFolderMetadata(id, displayPath: displayPath);

  /// 原地刷新同一目录的元数据（如安全作用域书签过期重签、卷标/展示路径变化、
  /// 解析出的规范物理路径），不视作更换目的地、不重置增量链与自动备份开关。
  Future<void> updateFolderMetadata(
    String id, {
    String? location,
    String? displayPath,
    String? canonicalPath,
  }) {
    final trimmedLoc = location?.trim();
    final trimmedDisplay = displayPath?.trim();
    final trimmedCanonical = canonicalPath?.trim();
    return _serialized(() async {
      var changed = false;
      final next = <LocalBackupTarget>[
        for (final target in _targets)
          if (target.id == id) ...[
            () {
              final nextLoc = (trimmedLoc != null && trimmedLoc.isNotEmpty)
                  ? trimmedLoc
                  : target.location;
              final nextDisplay =
                  (trimmedDisplay != null && trimmedDisplay.isNotEmpty)
                  ? trimmedDisplay
                  : target.displayPath;
              final nextCanonical =
                  (trimmedCanonical != null && trimmedCanonical.isNotEmpty)
                  ? trimmedCanonical
                  : target.canonicalPath;
              if (nextLoc == target.location &&
                  nextDisplay == target.displayPath &&
                  nextCanonical == target.canonicalPath) {
                return target;
              }
              changed = true;
              return target.copyWith(
                location: nextLoc,
                displayPath: nextDisplay,
                canonicalPath: nextCanonical,
              );
            }(),
          ] else
            target,
      ];
      if (!changed) return;
      await _write(next);
    });
  }

  Future<void> removeTarget(String id) {
    return _serialized(() async {
      await _write([
        for (final target in _targets)
          if (target.id != id) target,
      ]);
      _destinationVersions[id] = destinationVersionOf(id) + 1;
    });
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    targetsNotifier.dispose();
  }

  Future<void> _serialized(Future<void> Function() action) {
    final run = _pending.then((_) => action());
    _pending = run.catchError((Object _) {});
    return run;
  }

  Future<void> _write(List<LocalBackupTarget> next) async {
    final ok = await _prefs.setString(
      keyTargets,
      LocalBackupTarget.encodeList(next),
    );
    if (!ok) {
      throw StateError('failed to persist local backup targets');
    }
    _targets = List<LocalBackupTarget>.unmodifiable(next);
    if (!_disposed) {
      targetsNotifier.value = _targets;
    }
  }
}
