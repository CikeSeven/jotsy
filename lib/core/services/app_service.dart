import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../utils/provider_retention.dart';
import '../database/app_database.dart';
import 'amap_config_channel.dart';
import 'app_features_legacy.dart';
import 'app_memory_manager.dart';
import 'app_platform.dart';
import 'app_update_service.dart';
import 'cloud_backup_service.dart';
import 'cloud_backup_settings_service.dart';
import 'local_backup_folder_gateway.dart';
import 'local_backup_service.dart';
import 'local_backup_settings_service.dart';
import 'diary_draft_legacy.dart';
import 'diary_font_storage_service.dart';
import 'diary_media_cleanup_service.dart';
import 'heif_media_repair_service.dart';
import 'location_resolver_service.dart';
import 'qweather_weather_service.dart';
import 'settings_service.dart';
import 'tag_order_codec.dart';

/// 全局数据库 provider。
///
/// 生命周期与 ProviderContainer 绑定，在 dispose 时关闭数据库连接，
/// 避免页面销毁后遗留文件句柄。
final appDatabaseProvider = Provider<AppDatabase>((Ref ref) {
  final database = AppDatabase();
  final unregister = AppMemoryManager.instance.registerTrimmer(
    (_) => database.shrinkMemory(),
  );
  ref.onDispose(() {
    unregister();
    unawaited(database.closeFromProviderDispose());
  });
  return database;
});

/// 全局设置服务 provider。
///
/// 采用 FutureProvider 异步初始化 SharedPreferences，并在 UI 层通过
/// `AsyncValue` 处理加载/错误态。
final settingsServiceProvider = FutureProvider<SettingsService>((
  Ref ref,
) async {
  return SettingsService.create();
});

/// 把旧版本的单份新建草稿迁进草稿箱；冷启动时触发，读草稿的入口（新建
/// 面板、草稿箱）先等它完成，保证升级后第一次打开就能看到那份草稿。迁移
/// 失败只记录日志，不阻断新建与草稿箱（旧键保留，下次启动再试）。
final diaryDraftLegacyMigrationProvider = FutureProvider<void>((Ref ref) async {
  try {
    await migrateLegacyCreateDraft(
      database: ref.watch(appDatabaseProvider),
      settings: await ref.watch(settingsServiceProvider.future),
    );
  } catch (error, stackTrace) {
    debugPrint('Legacy create draft migration skipped: $error\n$stackTrace');
  }
});

/// 纪念日改为默认关闭之前就建过纪念日的老用户，升级后保持纪念日开启（见
/// [keepLegacyAnniversariesVisible]）；冷启动时触发一次。失败只记录日志，
/// 不阻断启动，下次启动再试。
final appFeaturesLegacyMigrationProvider = FutureProvider<void>((
  Ref ref,
) async {
  try {
    await keepLegacyAnniversariesVisible(
      database: ref.watch(appDatabaseProvider),
      settings: await ref.watch(settingsServiceProvider.future),
    );
  } catch (error, stackTrace) {
    debugPrint('Legacy anniversaries toggle skipped: $error\n$stackTrace');
  }
});

/// 导入的正文字体存储服务；单例保证导入与删除串行写清单。
final diaryFontStorageServiceProvider = Provider<DiaryFontStorageService>(
  (Ref ref) => DiaryFontStorageService(),
);

/// 日记媒体回收服务；随容器销毁取消尚未触发的启动回收。
final diaryMediaCleanupServiceProvider = Provider<DiaryMediaCleanupService>((
  Ref ref,
) {
  final service = DiaryMediaCleanupService(
    database: ref.watch(appDatabaseProvider),
    settings: () => ref.read(settingsServiceProvider.future),
  );
  ref.onDispose(service.dispose);
  return service;
});

/// 已存的 HEIC / HEIF / AVIF 图片转 JPEG 的修复服务（见
/// [HeifMediaRepairService]）；只在能转码的平台（Android）安排启动修复，随
/// 容器销毁取消尚未触发的修复。
final heifMediaRepairServiceProvider = Provider<HeifMediaRepairService>((
  Ref ref,
) {
  final service = HeifMediaRepairService(
    database: ref.watch(appDatabaseProvider),
    settings: () => ref.read(settingsServiceProvider.future),
  );
  ref.onDispose(service.dispose);
  return service;
});

/// iOS 通过系统逆地理编码，不依赖高德或和风配置。这里只装配服务，
/// 不在启动或进入页面时弹出位置权限框。
final locationResolverServiceProvider =
    FutureProvider<LocationResolverService?>((Ref ref) async {
      if (!AppPlatform.supportsAutoLocation) return null;
      if (AppPlatform.isIOS) return const LocationResolverService();
      final apiKey = await AMapConfigChannel.getAmapWebApiKey();
      if (apiKey == null) return null;
      return LocationResolverService(webApiKey: apiKey);
    });

/// 构建配置在进程内只读一次。缺少凭据或服务地址时不创建网络服务。
final weatherServiceProvider = FutureProvider<QWeatherWeatherService?>((
  Ref ref,
) async {
  if (!AppPlatform.supportsAutoLocation) return null;
  final apiKey = await AMapConfigChannel.getQWeatherApiKey();
  if (apiKey == null) return null;
  final config = QWeatherConfig(
    apiKey: apiKey,
    credentialId: await AMapConfigChannel.getQWeatherCredentialId(),
    apiHost: await AMapConfigChannel.getQWeatherApiHost(),
  );
  // iOS 只向构建时明确指定的和风 Host 发坐标；不从凭据 ID 推测地址。
  if (!config.isValid || (AppPlatform.isIOS && config.apiHost == null)) {
    return null;
  }
  return QWeatherWeatherService(config: config);
});

/// 当前心情符号配置 provider。
///
/// SettingsService 通过 ValueNotifier 暴露局部设置变化，这里桥接成 Riverpod
/// StreamProvider，让发布/编辑面板、日历和探索页能在用户保存配置后即时刷新。
final moodOptionsProvider = StreamProvider<List<String>>((Ref ref) async* {
  final settings = await ref.watch(settingsServiceProvider.future);
  yield settings.moodOptions;

  final controller = StreamController<List<String>>();
  void listener() {
    controller.add(settings.moodOptions);
  }

  settings.moodOptionsRawNotifier.addListener(listener);
  ref.onDispose(() {
    settings.moodOptionsRawNotifier.removeListener(listener);
    unawaited(controller.close());
  });

  yield* controller.stream;
});

/// 日记卡片展示的标签数量上限 provider。
///
/// 同步 Notifier 而不是 `async*` StreamProvider：设置服务在启动门控里就已加载，
/// 这里首帧即同步返回真实上限，卡片不会先按默认值 2 排版一帧再跳变高度。设置
/// 变化时同步更新 state，监听随销毁移除。
final diaryCardTagLimitProvider =
    NotifierProvider<DiaryCardTagLimitNotifier, int>(
      DiaryCardTagLimitNotifier.new,
    );

class DiaryCardTagLimitNotifier extends Notifier<int> {
  @override
  int build() {
    final settings = ref.watch(settingsServiceProvider).asData?.value;
    if (settings == null) {
      return SettingsService.defaultDiaryCardTagLimit;
    }
    final notifier = settings.diaryCardTagLimitNotifier;
    void listener() {
      final next = notifier.value;
      if (next != state) {
        state = next;
      }
    }

    notifier.addListener(listener);
    ref.onDispose(() => notifier.removeListener(listener));
    return notifier.value;
  }
}

/// 网盘备份位置的配置服务 provider。
///
/// 与常规 SettingsService 分离，避免地址、密码与授权令牌进入 ZIP 备份 payload。
final cloudBackupSettingsServiceProvider =
    FutureProvider<CloudBackupSettingsService>((Ref ref) async {
      final service = await CloudBackupSettingsService.create();
      ref.onDispose(service.dispose);
      return service;
    });

/// 网盘备份编排服务 provider。
final cloudBackupServiceProvider = FutureProvider<CloudBackupService>((
  Ref ref,
) async {
  final database = ref.watch(appDatabaseProvider);
  final settings = await ref.watch(settingsServiceProvider.future);
  final targets = await ref.watch(cloudBackupSettingsServiceProvider.future);
  return CloudBackupService(
    database: database,
    settingsService: settings,
    targets: targets,
  );
});

/// 本地备份位置的配置服务 provider。
///
/// 与常规 SettingsService 分离，避免本机目录路径、SAF 授权与记住的密码
/// 进入备份 ZIP 或局域网同步。
final localBackupSettingsServiceProvider =
    FutureProvider<LocalBackupSettingsService>((Ref ref) async {
      final service = await LocalBackupSettingsService.create();
      ref.onDispose(service.dispose);
      return service;
    });

/// 本地备份跨平台目录网关 provider（测试可覆盖注入假实现）。
final localBackupFolderGatewayProvider = Provider<LocalBackupFolderGateway>(
  (Ref ref) => DefaultLocalBackupFolderGateway(),
);

/// 本地备份编排服务 provider。
final localBackupServiceProvider = FutureProvider<LocalBackupService>((
  Ref ref,
) async {
  final database = ref.watch(appDatabaseProvider);
  final settings = await ref.watch(settingsServiceProvider.future);
  final targets = await ref.watch(localBackupSettingsServiceProvider.future);
  final gateway = ref.watch(localBackupFolderGatewayProvider);
  return LocalBackupService(
    database: database,
    settingsService: settings,
    targets: targets,
    gateway: gateway,
  );
});

/// 应用更新检查服务 provider。
final appUpdateServiceProvider = Provider<AppUpdateService>((Ref ref) {
  return AppUpdateService();
});

/// 标签流 provider，供列表页/编辑页/设置页复用。
///
/// 保持单一数据源，避免多页面分别拉取导致状态不一致。
final tagListProvider = StreamProvider<List<Tag>>((Ref ref) {
  final db = ref.watch(appDatabaseProvider);
  return ref.watch(settingsServiceProvider.future).asStream().asyncExpand((
    settings,
  ) {
    return db.watchAllTags().map((tags) {
      final order = decodeTagOrder(settings.tagOrderRaw);
      return sortTagsByCustomOrder(tags, order);
    });
  });
});

/// 估算一组 [DiaryWithTags] 在内存中占用的文本与对象字节数（供闲置查询预算扣减）。
int estimateDiaryWithTagsListBytes(List<DiaryWithTags> items) {
  return items.fold<int>(0, (total, item) {
    final diary = item.diary;
    return total +
        256 +
        2 *
            (diary.title.length +
                diary.content.length +
                diary.contentText.length +
                diary.metadata.length +
                (diary.cover?.length ?? 0) +
                item.tags.fold<int>(
                  0,
                  (units, tag) => units + tag.name.length + 32,
                ));
  });
}

/// 归档日记只在最近使用时保留，避免离开页面后整份正文永久驻留内存。
final archivedDiariesProvider = StreamProvider.autoDispose<List<DiaryWithTags>>(
  (Ref ref) {
    var retainedBytes = 0;
    final checkBudget = retainQueryWhileRecentlyUsed(
      ref,
      estimatedBytes: () => retainedBytes,
    );
    return ref.watch(appDatabaseProvider).watchArchivedDiaries().map((items) {
      retainedBytes = estimateDiaryWithTagsListBytes(items);
      checkBudget();
      return items;
    });
  },
);

/// 回收站同样限时保留，短时间返回仍复用已加载的结果。
final deletedDiariesProvider = StreamProvider.autoDispose<List<DiaryWithTags>>((
  Ref ref,
) {
  var retainedBytes = 0;
  final checkBudget = retainQueryWhileRecentlyUsed(
    ref,
    estimatedBytes: () => retainedBytes,
  );
  return ref.watch(appDatabaseProvider).watchDeletedDiaries().map((items) {
    retainedBytes = estimateDiaryWithTagsListBytes(items);
    checkBudget();
    return items;
  });
});
