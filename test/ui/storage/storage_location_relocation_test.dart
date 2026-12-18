import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show LazyDatabase, Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/app/app_root_shell.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_codec.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/services/app_data_location.dart';
import 'package:node_diary/core/services/app_data_location_bootstrapper.dart';
import 'package:node_diary/core/services/app_data_location_migrator.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/cloud_backup_service.dart';
import 'package:node_diary/core/services/data_archive_service.dart';
import 'package:node_diary/core/services/editing_session_registry.dart';
import 'package:node_diary/core/services/lan_sync/lan_sync_service.dart';
import 'package:node_diary/core/services/managed_media_write_gate.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/lan_sync/controllers/engine_lan_sync_ui_controller.dart';
import 'package:node_diary/ui/lan_sync/controllers/inert_lan_sync_ui_controller.dart';
import 'package:node_diary/ui/lan_sync/models/lan_sync_platform.dart';
import 'package:node_diary/ui/lan_sync/models/lan_sync_view_state.dart';
import 'package:node_diary/ui/lan_sync/providers/lan_sync_providers.dart';
import 'package:node_diary/ui/settings/controllers/cloud_backup_auto_scheduler.dart';
import 'package:node_diary/ui/storage/pages/storage_page.dart';
import 'package:node_diary/ui/storage/providers/storage_providers.dart';
import 'package:node_diary/ui/storage/sections/storage_location_card.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/services/lan_sync/lan_sync_e2e_harness.dart';
import '../../core/services/lan_sync/lan_sync_fake_timers.dart';
import '../../support/expressive_test_theme.dart';
import '../../support/storage_test_fixtures.dart';

final AppLocalizations _l10n = lookupAppLocalizations(const Locale('zh'));

/// 模拟底层首页监听 Drift `StreamProvider`（用于验证进入上层 `StoragePage` 后
/// Riverpod 3 按 `TickerMode` 暂停流订阅时，真实 `AppRootShell` 迁移不再死锁）。
final _pausedDiaryStreamProvider = StreamProvider<List<Diary>>((Ref ref) {
  ref.onCancel(() => _diaryStreamPauseEvents.value++);
  final db = ref.watch(appDatabaseProvider);
  return db.select(db.diaries).watch();
});

final ValueNotifier<int> _diaryStreamPauseEvents = ValueNotifier<int>(0);

class _UnderneathHomePage extends ConsumerWidget {
  const _UnderneathHomePage({required this.epoch, required this.notice});

  final int epoch;
  final String? notice;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final diaries = ref.watch(_pausedDiaryStreamProvider).value ?? const [];
    final tags = ref.watch(tagListProvider).value ?? const [];
    final lanSync = ref.watch(lanSyncControllerProvider);
    return Scaffold(
      body: Column(
        children: <Widget>[
          Text('epoch:$epoch'),
          Text('diaries:${diaries.length}'),
          Text('tags:${tags.length}'),
          if (notice != null) Text('notice:$notice'),
          ValueListenableBuilder<LanSyncViewState>(
            valueListenable: lanSync.state,
            builder: (BuildContext context, LanSyncViewState state, _) =>
                Text('lan:${state.local.name}'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (BuildContext context) => const StoragePage(),
                ),
              );
            },
            child: const Text('open_storage'),
          ),
        ],
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  late Directory tempRoot;
  late Directory supportDir;
  late Directory exeDir;
  late AppDataLocationStore store;
  late List<AppDatabase> openedDatabases;
  late List<EngineLanSyncUiController> openedLanSyncs;

  setUp(() {
    tempRoot = Directory.systemTemp.createTempSync('jotsy_relocation_e2e_');
    supportDir = Directory(p.join(tempRoot.path, 'support'))..createSync();
    exeDir = Directory(p.join(tempRoot.path, 'app'))..createSync();
    store = AppDataLocationStore(
      supportDirectoryProvider: () async => supportDir,
      executableDirectoryProvider: () => exeDir,
    );
    openedDatabases = <AppDatabase>[];
    openedLanSyncs = <EngineLanSyncUiController>[];
    _diaryStreamPauseEvents.value = 0;
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    if (tempRoot.existsSync()) {
      try {
        tempRoot.deleteSync(recursive: true);
      } on FileSystemException {
        // 清理临时目录尽力而为。
      }
    }
  });

  Future<void> runWithPlatform(
    TargetPlatform platform,
    Future<void> Function() body,
  ) async {
    debugDefaultTargetPlatformOverride = platform;
    try {
      await body();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  }

  Future<void> waitUntil(
    WidgetTester tester,
    bool Function() condition, {
    String Function()? describeFailure,
    int maxSteps = 240,
  }) async {
    for (var i = 0; i < maxSteps && !condition(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump(const Duration(milliseconds: 25));
    }
    if (!condition()) {
      fail('Timed out waiting for condition: ${describeFailure?.call() ?? ''}');
    }
  }

  Future<void> cleanupOpenHandles(WidgetTester tester) async {
    // 卸载根组件后交替推进真实异步与 FakeAsync，让所有后台 isolate 与控制器关闭完毕。
    await tester.pumpWidget(const SizedBox.shrink());
    var done = false;
    final closing = Future.wait<void>(<Future<void>>[
      for (final controller in openedLanSyncs.reversed) controller.dispose(),
      for (final db in openedDatabases.reversed) db.close(),
    ]).whenComplete(() => done = true);
    await waitUntil(
      tester,
      () => done,
      describeFailure: () => 'open handles did not finish closing',
    );
    await closing;
    openedLanSyncs.clear();
    openedDatabases.clear();
  }

  Future<void> seedDatabaseAt(
    Directory root, {
    required String diaryId,
    required String title,
    required String tagName,
    String? imageRelativePath,
  }) async {
    String? imagePath;
    if (imageRelativePath != null) {
      final imgFile = File(
        p.joinAll(<String>[root.path, ...imageRelativePath.split('/')]),
      );
      imgFile.parent.createSync(recursive: true);
      imgFile.writeAsBytesSync(<int>[1, 2, 3, 4]);
      imagePath = imgFile.path;
    }
    final content = encodeDiaryBlocks(<String, Object?>{
      kDiaryBlocksDocumentKey: <String, Object?>{
        'type': kDiaryBlockPage,
        'children': <Object?>[
          if (imagePath != null)
            <String, Object?>{
              'type': kDiaryBlockImage,
              'data': <String, Object?>{'url': imagePath},
            },
        ],
      },
    });
    final db = AppDatabase.openFile(
      File(p.join(root.path, appDatabaseFileName)),
    );
    try {
      await db.customStatement('PRAGMA journal_mode = WAL');
      await db
          .into(db.diaries)
          .insert(
            DiariesCompanion.insert(
              diaryId: diaryId,
              title: Value<String>(title),
              content: content,
              contentText: title,
              createdAt: DateTime(2026, 5, 1, 9, 0),
              updatedAt: DateTime(2026, 5, 1, 9, 0),
            ),
          );
      await db
          .into(db.tags)
          .insert(TagsCompanion.insert(name: tagName, color: 0xFF6750A4));
    } finally {
      await db.close();
    }
  }

  EngineLanSyncUiController createRealLanSyncController({
    required AppDatabase database,
    required Future<Directory> Function() resolveRoot,
    required FakeTimers timers,
    Future<void> Function()? beforeBoot,
  }) {
    final controller = EngineLanSyncUiController(
      createService: () async {
        await beforeBoot?.call();
        final root = await resolveRoot();
        return LanSyncService(
          database: database,
          dataRoot: root,
          stateDir: Directory(p.join(root.path, 'lan_sync')),
          conflictTitleSuffix: (String name) => ' ($name)',
          hooks: LanSyncServiceHooks(
            clock: timers.now,
            preferredPort: 0,
            bindServer: (int port) =>
                ServerSocket.bind(InternetAddress.loopbackIPv4, port),
            discovery: FakeLanSyncDiscovery.new,
            localAddresses: () async => const <String>['127.0.0.1'],
            defaultDeviceName: () async => 'Desk',
            platformId: () => 'linux',
            timer: timers.create,
          ),
        );
      },
      platform: LanSyncPlatform.linux,
    );
    openedLanSyncs.add(controller);
    return controller;
  }

  Future<void> pumpAppRootShell(
    WidgetTester tester, {
    required String? Function() pickPath,
    required SettingsService settings,
    required bool withRealLanSync,
    required FakeTimers timers,
    Future<void> Function(int epoch)? beforeLanSyncBoot,
    List<Override> Function(int epoch)? extraOverridesBuilder,
    void Function(int epoch, String? notice)? onEpochBuilt,
  }) async {
    tester.view.physicalSize = const Size(640, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final migrator = AppDataLocationMigrator(store: store);
    final bootstrapper = AppDataLocationBootstrapper(
      store: store,
      migrator: migrator,
      settingsFactory: () async => settings,
    );
    final fakeStorage = FakeStorageMediaService(
      sampleStorageReport(withReclaimable: false),
      supportsCompression: false,
    );

    await tester.pumpWidget(
      AppRootShell(
        bootstrapper: bootstrapper,
        providerOverridesBuilder: (int epoch) {
          return <Override>[
            settingsServiceProvider.overrideWith((Ref ref) async => settings),
            storageLocationStoreProvider.overrideWithValue(store),
            storageLocationMigratorProvider.overrideWithValue(migrator),
            storageMediaServiceProvider.overrideWithValue(fakeStorage),
            storageDirectoryPickerProvider.overrideWithValue(
              ({required String dialogTitle}) async => pickPath(),
            ),
            storageFolderOpenerProvider.overrideWithValue((_) async => true),
            appDatabaseProvider.overrideWith((Ref ref) {
              // 按当前活动目录延迟打开真实 SQLite 后台 isolate，与生产一致。
              late final AppDatabase db;
              final rootDir = store.resolve().then((r) => r.activeRoot);
              db = AppDatabase.forTesting(
                LazyDatabase(() async {
                  final root = await rootDir;
                  final file = File(p.join(root.path, appDatabaseFileName));
                  return NativeDatabase.createInBackground(file);
                }),
              );
              openedDatabases.add(db);
              ref.onDispose(() {
                unawaited(db.closeFromProviderDispose());
              });
              return db;
            }),
            lanSyncControllerProvider.overrideWith((Ref ref) {
              if (!withRealLanSync) {
                final inert = InertLanSyncUiController();
                ref.onDispose(inert.dispose);
                return inert;
              }
              final db = ref.watch(appDatabaseProvider);
              final controller = createRealLanSyncController(
                database: db,
                resolveRoot: () async => (await store.resolve()).activeRoot,
                timers: timers,
                beforeBoot: beforeLanSyncBoot == null
                    ? null
                    : () => beforeLanSyncBoot(epoch),
              );
              ref.onDispose(() {
                unawaited(controller.dispose());
              });
              return controller;
            }),
            ...?extraOverridesBuilder?.call(epoch),
          ];
        },
        appBuilder:
            (
              BuildContext context,
              int epoch,
              String Function(AppLocalizations l10n)? noticeBuilder,
            ) {
              final notice = noticeBuilder?.call(_l10n);
              onEpochBuilt?.call(epoch, notice);
              return MaterialApp(
                theme: expressiveTestTheme(Brightness.light),
                locale: const Locale('zh'),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: _UnderneathHomePage(epoch: epoch, notice: notice),
              );
            },
      ),
    );
  }

  testWidgets(
    'relocates cleanly through real AppRootShell when underlying route has '
    'Riverpod-paused Drift StreamProviders and real EngineLanSyncUiController',
    (WidgetTester tester) async {
      await runWithPlatform(TargetPlatform.linux, () async {
        final timers = FakeTimers();
        final settings = await tester.runAsync(SettingsService.create);
        await tester.runAsync(
          () => seedDatabaseAt(
            supportDir,
            diaryId: 'd-416',
            title: '迁移前的日记',
            tagName: '测试标签',
            imageRelativePath: 'diary_images/d-416/photo.jpg',
          ),
        );
        final targetDir = Directory(p.join(tempRoot.path, 'moved_target'))
          ..createSync();

        var latestEpoch = -1;
        String? latestNotice;
        await pumpAppRootShell(
          tester,
          pickPath: () => targetDir.path,
          settings: settings!,
          withRealLanSync: true,
          timers: timers,
          onEpochBuilt: (int epoch, String? notice) {
            latestEpoch = epoch;
            latestNotice = notice;
          },
        );

        try {
          // 等底层首页完成真实 SQLite 流查询与局域网同步控制器启动。
          await waitUntil(
            tester,
            () =>
                find.text('epoch:0').evaluate().isNotEmpty &&
                find.text('diaries:1').evaluate().isNotEmpty &&
                find.text('tags:1').evaluate().isNotEmpty &&
                find.text('lan:Desk').evaluate().isNotEmpty,
            describeFailure: () =>
                'underneath home did not finish initial load',
          );

          // 推入 StoragePage 遮挡底层首页，等转场动画结束以触发 Riverpod 3 TickerMode 自动暂停。
          await tester.tap(find.text('open_storage'));
          await waitUntil(
            tester,
            () =>
                find.byType(StorageLocationCard).evaluate().isNotEmpty &&
                _diaryStreamPauseEvents.value > 0,
            describeFailure: () =>
                'StorageLocationCard did not appear or underlying stream did not pause '
                '(pauses=${_diaryStreamPauseEvents.value})',
          );
          expect(_diaryStreamPauseEvents.value, greaterThan(0));

          // 点击更改位置并确认开始迁移。
          await tester.tap(find.text(_l10n.storageLocationChangeButton));
          await waitUntil(
            tester,
            () => find
                .text(_l10n.storageLocationConfirmMigrateAction)
                .evaluate()
                .isNotEmpty,
          );
          await tester.tap(
            find.text(_l10n.storageLocationConfirmMigrateAction),
          );

          // 回归核心断言：不能卡死在“正在准备迁移数据…”，应顺利卸载旧容器、完成迁移并重建 epoch 1。
          await waitUntil(
            tester,
            () =>
                latestEpoch == 1 &&
                find.text('epoch:1').evaluate().isNotEmpty &&
                find.text('diaries:1').evaluate().isNotEmpty &&
                find.text('tags:1').evaluate().isNotEmpty &&
                find.text('lan:Desk').evaluate().isNotEmpty,
            describeFailure: () =>
                'relocation did not finish (epoch=$latestEpoch, notice=$latestNotice)',
          );

          expect(tester.takeException(), isNull);
          expect(
            latestNotice,
            _l10n.storageLocationMigratedNotice(p.normalize(targetDir.path)),
          );
          // 源目录数据库与媒体已释放句柄并被清理，目标目录完整落盘且路径已重绑。
          expect(
            File(p.join(supportDir.path, appDatabaseFileName)).existsSync(),
            isFalse,
          );
          expect(
            File(p.join(targetDir.path, appDatabaseFileName)).existsSync(),
            isTrue,
          );
          expect(
            File(
              p.join(targetDir.path, 'diary_images', 'd-416', 'photo.jpg'),
            ).existsSync(),
            isTrue,
          );

          final verifyDb = AppDatabase.openFile(
            File(p.join(targetDir.path, appDatabaseFileName)),
          );
          try {
            final rows = await tester.runAsync(
              () => verifyDb.select(verifyDb.diaries).get(),
            );
            expect(rows, hasLength(1));
            expect(
              rows!.single.content,
              contains(p.normalize(targetDir.path).replaceAll('\\', '\\\\')),
            );
          } finally {
            await tester.runAsync(verifyDb.close);
          }

          // 二次往返：在 epoch 1 再次进入存储页触发暂停流并执行“恢复默认”迁回原目录。
          final pausesBeforeReset = _diaryStreamPauseEvents.value;
          await tester.tap(find.text('open_storage'));
          await waitUntil(
            tester,
            () =>
                find
                    .text(_l10n.storageLocationResetDefault)
                    .evaluate()
                    .isNotEmpty &&
                _diaryStreamPauseEvents.value > pausesBeforeReset,
          );
          await tester.tap(find.text(_l10n.storageLocationResetDefault));
          await waitUntil(
            tester,
            () => find
                .text(_l10n.storageLocationConfirmResetTitle)
                .evaluate()
                .isNotEmpty,
          );
          await tester.tap(
            find.text(_l10n.storageLocationConfirmMigrateAction),
          );
          await waitUntil(
            tester,
            () =>
                latestEpoch == 2 &&
                find.text('epoch:2').evaluate().isNotEmpty &&
                find.text('diaries:1').evaluate().isNotEmpty &&
                find.text('tags:1').evaluate().isNotEmpty &&
                find.text('lan:Desk').evaluate().isNotEmpty,
          );
          expect(tester.takeException(), isNull);
          expect(
            File(p.join(supportDir.path, appDatabaseFileName)).existsSync(),
            isTrue,
          );
          expect(
            File(
              p.join(supportDir.path, 'diary_images', 'd-416', 'photo.jpg'),
            ).existsSync(),
            isTrue,
          );
          expect(
            File(p.join(targetDir.path, appDatabaseFileName)).existsSync(),
            isFalse,
          );
        } finally {
          await cleanupOpenHandles(tester);
        }
      });
    },
  );

  testWidgets(
    'waits for in-flight EngineLanSyncUiController boot teardown before migrating',
    (WidgetTester tester) async {
      await runWithPlatform(TargetPlatform.linux, () async {
        final timers = FakeTimers();
        final settings = (await tester.runAsync(SettingsService.create))!;
        await tester.runAsync(() => settings.setAppLocaleCode('zh'));
        await tester.runAsync(
          () => seedDatabaseAt(
            supportDir,
            diaryId: 'd-boot',
            title: '启动中迁移日记',
            tagName: '标签',
          ),
        );
        final targetDir = Directory(p.join(tempRoot.path, 'boot_target'))
          ..createSync();
        final releaseBoot = Completer<void>();

        var latestEpoch = -1;
        await pumpAppRootShell(
          tester,
          pickPath: () => targetDir.path,
          settings: settings,
          withRealLanSync: true,
          timers: timers,
          beforeLanSyncBoot: (int epoch) async {
            if (epoch == 0) await releaseBoot.future;
          },
          onEpochBuilt: (int epoch, _) => latestEpoch = epoch,
        );

        try {
          await waitUntil(
            tester,
            () =>
                find.text('epoch:0').evaluate().isNotEmpty &&
                find.text('diaries:1').evaluate().isNotEmpty,
          );
          await tester.tap(find.text('open_storage'));
          await waitUntil(
            tester,
            () =>
                find.byType(StorageLocationCard).evaluate().isNotEmpty &&
                _diaryStreamPauseEvents.value > 0,
          );

          await tester.tap(find.text(_l10n.storageLocationChangeButton));
          await waitUntil(
            tester,
            () => find
                .text(_l10n.storageLocationConfirmMigrateAction)
                .evaluate()
                .isNotEmpty,
          );
          await tester.tap(
            find.text(_l10n.storageLocationConfirmMigrateAction),
          );

          // 容器已切到迁移壳，但 epoch 0 的局域网同步仍在启动中，迁移须等它收尾。
          await waitUntil(
            tester,
            () => find
                .text(_l10n.storageLocationMigratingTitle)
                .evaluate()
                .isNotEmpty,
          );
          expect(latestEpoch, 0);
          expect(
            File(p.join(targetDir.path, appDatabaseFileName)).existsSync(),
            isFalse,
          );

          // 放行启动后，dispose 自动关闭刚建好的引擎，迁移顺利完成。
          releaseBoot.complete();
          await waitUntil(
            tester,
            () =>
                latestEpoch == 1 &&
                find.text('epoch:1').evaluate().isNotEmpty &&
                find.text('diaries:1').evaluate().isNotEmpty &&
                find.text('lan:Desk').evaluate().isNotEmpty,
          );
          expect(tester.takeException(), isNull);
          expect(
            File(p.join(targetDir.path, appDatabaseFileName)).existsSync(),
            isTrue,
          );
        } finally {
          if (!releaseBoot.isCompleted) releaseBoot.complete();
          await cleanupOpenHandles(tester);
        }
      });
    },
  );

  testWidgets(
    'switches to existing data directory under real AppRootShell with paused streams',
    (WidgetTester tester) async {
      await runWithPlatform(TargetPlatform.linux, () async {
        final timers = FakeTimers();
        final settings = await tester.runAsync(SettingsService.create);
        await tester.runAsync(
          () => seedDatabaseAt(
            supportDir,
            diaryId: 'd-old',
            title: '原目录日记',
            tagName: '旧标签',
          ),
        );
        final existingTarget = Directory(p.join(tempRoot.path, 'existing_data'))
          ..createSync();
        await tester.runAsync(
          () => seedDatabaseAt(
            existingTarget,
            diaryId: 'd-existing-1',
            title: '目标目录日记',
            tagName: '新标签',
          ),
        );

        var latestEpoch = -1;
        String? latestNotice;
        await pumpAppRootShell(
          tester,
          pickPath: () => existingTarget.path,
          settings: settings!,
          withRealLanSync: false,
          timers: timers,
          onEpochBuilt: (int epoch, String? notice) {
            latestEpoch = epoch;
            latestNotice = notice;
          },
        );

        try {
          await waitUntil(
            tester,
            () =>
                find.text('epoch:0').evaluate().isNotEmpty &&
                find.text('diaries:1').evaluate().isNotEmpty,
          );

          await tester.tap(find.text('open_storage'));
          await waitUntil(
            tester,
            () =>
                find.byType(StorageLocationCard).evaluate().isNotEmpty &&
                _diaryStreamPauseEvents.value > 0,
          );
          expect(_diaryStreamPauseEvents.value, greaterThan(0));

          await tester.tap(find.text(_l10n.storageLocationChangeButton));
          await waitUntil(
            tester,
            () => find
                .text(_l10n.storageLocationConfirmSwitchAction)
                .evaluate()
                .isNotEmpty,
          );
          await tester.tap(find.text(_l10n.storageLocationConfirmSwitchAction));

          await waitUntil(
            tester,
            () =>
                latestEpoch == 1 &&
                find.text('epoch:1').evaluate().isNotEmpty &&
                find.text('diaries:1').evaluate().isNotEmpty,
          );

          expect(tester.takeException(), isNull);
          expect(
            latestNotice,
            _l10n.storageLocationSwitchedNotice(
              p.normalize(existingTarget.path),
            ),
          );
          // 切换已有数据不删源目录。
          expect(
            File(p.join(supportDir.path, appDatabaseFileName)).existsSync(),
            isTrue,
          );
        } finally {
          await cleanupOpenHandles(tester);
        }
      });
    },
  );

  testWidgets(
    'aborts relocation before unmounting when media writer starts before confirm',
    (WidgetTester tester) async {
      await runWithPlatform(TargetPlatform.linux, () async {
        final timers = FakeTimers();
        final settings = await tester.runAsync(SettingsService.create);
        await tester.runAsync(
          () => seedDatabaseAt(
            supportDir,
            diaryId: 'd-busy',
            title: '忙碌日记',
            tagName: '标签',
          ),
        );
        final targetDir = Directory(p.join(tempRoot.path, 'busy_target'))
          ..createSync();

        var latestEpoch = -1;
        await pumpAppRootShell(
          tester,
          pickPath: () => targetDir.path,
          settings: settings!,
          withRealLanSync: true,
          timers: timers,
          onEpochBuilt: (int epoch, _) => latestEpoch = epoch,
        );

        final releaseWriter = Completer<void>();
        Future<void>? writerDone;
        try {
          await waitUntil(
            tester,
            () =>
                find.text('epoch:0').evaluate().isNotEmpty &&
                find.text('lan:Desk').evaluate().isNotEmpty,
          );
          await tester.tap(find.text('open_storage'));
          // 等 StoragePage 推入转场结束后再点击卡片内按钮，避免滑入途中按钮仍在视口外。
          await waitUntil(
            tester,
            () =>
                find.byType(StorageLocationCard).evaluate().isNotEmpty &&
                (ModalRoute.of(
                      tester.element(find.byType(StorageLocationCard)),
                    )?.animation?.status ==
                    AnimationStatus.completed),
          );

          await tester.tap(find.text(_l10n.storageLocationChangeButton));
          await waitUntil(
            tester,
            () => find
                .text(_l10n.storageLocationConfirmMigrateAction)
                .evaluate()
                .isNotEmpty,
          );

          // 确认前突然进入托管媒体写入：应在卸载容器前拒绝并提示，不破坏当前页面。
          writerDone = ManagedMediaWriteGate.write(() => releaseWriter.future);

          await tester.tap(
            find.text(_l10n.storageLocationConfirmMigrateAction),
          );
          await waitUntil(
            tester,
            () => find
                .text(_l10n.storageMgmtBusyMediaWrites)
                .evaluate()
                .isNotEmpty,
          );

          expect(latestEpoch, 0);
          expect(find.byType(StoragePage), findsOneWidget);
          expect(tester.takeException(), isNull);
        } finally {
          if (!releaseWriter.isCompleted) releaseWriter.complete();
          if (writerDone != null) {
            await tester.runAsync(() => writerDone!);
          }
          await cleanupOpenHandles(tester);
        }
      });
    },
  );

  testWidgets(
    'recovers to original location cleanly when migration fails after unmount',
    (WidgetTester tester) async {
      await runWithPlatform(TargetPlatform.linux, () async {
        final timers = FakeTimers();
        final settings = await tester.runAsync(SettingsService.create);
        await tester.runAsync(
          () => seedDatabaseAt(
            supportDir,
            diaryId: 'd-fail',
            title: '保留的原日记',
            tagName: '原标签',
          ),
        );
        final targetDir = Directory(p.join(tempRoot.path, 'fail_target'))
          ..createSync();

        var latestEpoch = -1;
        String? latestNotice;
        await pumpAppRootShell(
          tester,
          pickPath: () => targetDir.path,
          settings: settings!,
          withRealLanSync: true,
          timers: timers,
          onEpochBuilt: (int epoch, String? notice) {
            latestEpoch = epoch;
            latestNotice = notice;
          },
        );

        try {
          await waitUntil(
            tester,
            () =>
                find.text('epoch:0').evaluate().isNotEmpty &&
                find.text('diaries:1').evaluate().isNotEmpty &&
                find.text('lan:Desk').evaluate().isNotEmpty,
          );
          await tester.tap(find.text('open_storage'));
          await waitUntil(
            tester,
            () =>
                find.byType(StorageLocationCard).evaluate().isNotEmpty &&
                _diaryStreamPauseEvents.value > 0,
          );

          await tester.tap(find.text(_l10n.storageLocationChangeButton));
          await waitUntil(
            tester,
            () => find
                .text(_l10n.storageLocationConfirmMigrateAction)
                .evaluate()
                .isNotEmpty,
          );

          // 弹窗校验通过后向目标目录写入无关文件，使卸载后的 migrateData 校验失败并触发回滚。
          File(
            p.join(targetDir.path, 'stranger.txt'),
          ).writeAsStringSync('block');

          await tester.tap(
            find.text(_l10n.storageLocationConfirmMigrateAction),
          );
          await waitUntil(
            tester,
            () =>
                latestEpoch == 1 &&
                find.text('epoch:1').evaluate().isNotEmpty &&
                find.text('diaries:1').evaluate().isNotEmpty &&
                find.text('lan:Desk').evaluate().isNotEmpty,
          );

          expect(tester.takeException(), isNull);
          expect(latestNotice, contains('invalidNonEmptyOther'));
          expect(
            File(p.join(supportDir.path, appDatabaseFileName)).existsSync(),
            isTrue,
          );
          final resolved = await tester.runAsync(store.resolve);
          expect(
            p.normalize(resolved!.activeRoot.path),
            p.normalize(supportDir.path),
          );
        } finally {
          await cleanupOpenHandles(tester);
        }
      });
    },
  );

  test(
    'AppDatabase.deferProviderDisposeClose keeps DB open until explicit close',
    () async {
      final dbFile = File(p.join(supportDir.path, appDatabaseFileName));
      final db = AppDatabase.openFile(dbFile);
      await db.customSelect('SELECT 1').get();

      db.deferProviderDisposeClose();
      await db.closeFromProviderDispose();
      // 交出关库权后，容器销毁触发的 closeFromProviderDispose 不应关闭连接。
      final rows = await db.customSelect('SELECT 42 AS v').get();
      expect(rows.single.read<int>('v'), 42);

      // 撤销移交或显式 close 后正常关闭并释放文件。
      db.restoreProviderDisposeClose();
      await db.closeFromProviderDispose();
      dbFile.deleteSync();
      expect(dbFile.existsSync(), isFalse);
    },
  );

  testWidgets(
    'keeps old AppDatabase open across ProviderScope unmount until queued '
    'archive job finishes reading SQLite',
    (WidgetTester tester) async {
      await runWithPlatform(TargetPlatform.linux, () async {
        final timers = FakeTimers();
        final settings = (await tester.runAsync(SettingsService.create))!;
        await tester.runAsync(() => settings.setAppLocaleCode('zh'));
        await tester.runAsync(
          () => seedDatabaseAt(
            supportDir,
            diaryId: 'd-p1',
            title: '归档队列里的日记',
            tagName: '标签',
          ),
        );
        final targetDir = Directory(p.join(tempRoot.path, 'p1_target'))
          ..createSync();

        var latestEpoch = -1;
        await pumpAppRootShell(
          tester,
          pickPath: () => targetDir.path,
          settings: settings,
          withRealLanSync: false,
          timers: timers,
          onEpochBuilt: (int epoch, _) => latestEpoch = epoch,
        );

        final allowBackupToReadDb = Completer<void>();
        Future<void>? queuedBackup;
        int? backupReadCount;
        Object? backupError;
        try {
          await waitUntil(
            tester,
            () =>
                find.text('epoch:0').evaluate().isNotEmpty &&
                find.text('diaries:1').evaluate().isNotEmpty,
          );
          final oldDb = openedDatabases.single;

          await tester.tap(find.text('open_storage'));
          await waitUntil(
            tester,
            () =>
                find.byType(StorageLocationCard).evaluate().isNotEmpty &&
                _diaryStreamPauseEvents.value > 0,
          );

          await tester.tap(find.text(_l10n.storageLocationChangeButton));
          await waitUntil(
            tester,
            () => find
                .text(_l10n.storageLocationConfirmMigrateAction)
                .evaluate()
                .isNotEmpty,
          );

          // 模拟已在归档串行队列中排队、尚未读取 SQLite 的网盘备份任务。
          queuedBackup = DataArchiveService.runSerialized(() async {
            await allowBackupToReadDb.future;
            try {
              final rows = await oldDb.select(oldDb.diaries).get();
              backupReadCount = rows.length;
            } catch (error) {
              backupError = error;
            }
          });

          await tester.tap(
            find.text(_l10n.storageLocationConfirmMigrateAction),
          );
          // 等旧 ProviderScope 卸载、切换到全屏迁移页（此时 onDispose 已触发）。
          await waitUntil(
            tester,
            () => find
                .text(_l10n.storageLocationMigratingTitle)
                .evaluate()
                .isNotEmpty,
          );
          expect(latestEpoch, 0);
          expect(
            File(p.join(targetDir.path, appDatabaseFileName)).existsSync(),
            isFalse,
          );

          // 旧容器已卸载，此时放行队列里的备份读取旧库：必须仍可读、不能因提前关库报错。
          allowBackupToReadDb.complete();
          await waitUntil(
            tester,
            () =>
                latestEpoch == 1 &&
                find.text('epoch:1').evaluate().isNotEmpty &&
                find.text('diaries:1').evaluate().isNotEmpty,
          );

          expect(backupError, isNull);
          expect(backupReadCount, 1);
          expect(tester.takeException(), isNull);
          expect(
            File(p.join(targetDir.path, appDatabaseFileName)).existsSync(),
            isTrue,
          );
          expect(
            File(p.join(supportDir.path, appDatabaseFileName)).existsSync(),
            isFalse,
          );
        } finally {
          if (!allowBackupToReadDb.isCompleted) allowBackupToReadDb.complete();
          if (queuedBackup != null) {
            await tester.runAsync(() => queuedBackup!);
          }
          await cleanupOpenHandles(tester);
        }
      });
    },
  );

  testWidgets(
    'stops auto-backup scheduling and waits for an in-flight multi-target '
    'auto-backup round before closing DB and migrating',
    (WidgetTester tester) async {
      await runWithPlatform(TargetPlatform.linux, () async {
        final timers = FakeTimers();
        final settings = (await tester.runAsync(SettingsService.create))!;
        await tester.runAsync(() => settings.setAppLocaleCode('zh'));
        await tester.runAsync(
          () => seedDatabaseAt(
            supportDir,
            diaryId: 'd-p2',
            title: '自动备份中的日记',
            tagName: '标签',
          ),
        );
        final targetDir = Directory(p.join(tempRoot.path, 'p2_target'))
          ..createSync();

        final releaseServiceInit = Completer<void>();
        final releaseTargetA = Completer<void>();
        final targetAStarted = Completer<void>();
        var targetACompleted = false;
        var targetBStarted = false;
        var backupReadOk = false;
        var serviceWaitCalled = false;

        late final CloudBackupAutoScheduler scheduler;
        final fakeCloudService = _FakeCloudBackupService(
          onWait: () async {
            serviceWaitCalled = true;
          },
        );

        var latestEpoch = -1;
        await pumpAppRootShell(
          tester,
          pickPath: () => targetDir.path,
          settings: settings,
          withRealLanSync: false,
          timers: timers,
          extraOverridesBuilder: (int epoch) => <Override>[
            if (epoch == 0)
              cloudBackupServiceProvider.overrideWith((Ref ref) async {
                await releaseServiceInit.future;
                return fakeCloudService;
              }),
          ],
          onEpochBuilt: (int epoch, _) => latestEpoch = epoch,
        );

        try {
          await waitUntil(
            tester,
            () =>
                find.text('epoch:0').evaluate().isNotEmpty &&
                find.text('diaries:1').evaluate().isNotEmpty,
          );
          final oldDb = openedDatabases.single;
          final container = ProviderScope.containerOf(
            tester.element(find.byType(_UnderneathHomePage)),
          );

          // 模拟首页自动备份调度器：服务尚在初始化时启动整轮自动备份。
          scheduler = CloudBackupAutoScheduler(() async {
            await container.read(cloudBackupServiceProvider.future);
            if (!targetAStarted.isCompleted) targetAStarted.complete();
            await releaseTargetA.future;
            final rows = await oldDb.select(oldDb.diaries).get();
            backupReadOk = rows.length == 1;
            final marker = File(
              p.join(supportDir.path, 'cloud_backup_state', 'round_a.json'),
            );
            marker.parent.createSync(recursive: true);
            marker.writeAsStringSync('{"ok":true}');
            targetACompleted = true;
            if (!scheduler.isDisposed) {
              targetBStarted = true;
            }
          })..start();
          addTearDown(scheduler.dispose);

          // 启动第一轮（此时 cloudBackupServiceProvider 仍在 AsyncLoading）。
          scheduler.triggerNow();

          await tester.tap(find.text('open_storage'));
          await waitUntil(
            tester,
            () =>
                find.byType(StorageLocationCard).evaluate().isNotEmpty &&
                _diaryStreamPauseEvents.value > 0,
          );

          await tester.tap(find.text(_l10n.storageLocationChangeButton));
          await waitUntil(
            tester,
            () => find
                .text(_l10n.storageLocationConfirmMigrateAction)
                .evaluate()
                .isNotEmpty,
          );

          // 挂一个撤销窗口：确认迁移时 cloudBackupServiceProvider 仍在 AsyncLoading；
          // 在等待撤销窗口期间完成服务初始化并启动 Target A，验证不会漏等。
          final undoLease = EditingSessionRegistry.instance.beginUndoWindow();
          addTearDown(undoLease.end);

          await tester.tap(
            find.text(_l10n.storageLocationConfirmMigrateAction),
          );
          await tester.pump();

          releaseServiceInit.complete();
          await waitUntil(tester, () => targetAStarted.isCompleted);
          undoLease.end();

          // 迁移进入全屏壳后应已停掉调度器，但在 Target A 完成前不得关库或拷贝。
          await waitUntil(
            tester,
            () => find
                .text(_l10n.storageLocationMigratingTitle)
                .evaluate()
                .isNotEmpty,
          );
          expect(scheduler.isDisposed, isTrue);
          expect(targetACompleted, isFalse);
          expect(
            File(p.join(targetDir.path, appDatabaseFileName)).existsSync(),
            isFalse,
          );

          // 放行 Target A：读旧库成功、写入旧目录 cloud_backup_state 后再随迁移一起搬走；
          // 且调度器已停止，Target B 不会在迁移期间启动。
          releaseTargetA.complete();
          await waitUntil(
            tester,
            () =>
                latestEpoch == 1 &&
                find.text('epoch:1').evaluate().isNotEmpty &&
                find.text('diaries:1').evaluate().isNotEmpty,
          );

          expect(serviceWaitCalled, isTrue);
          expect(backupReadOk, isTrue);
          expect(targetACompleted, isTrue);
          expect(targetBStarted, isFalse);
          expect(
            File(
              p.join(targetDir.path, 'cloud_backup_state', 'round_a.json'),
            ).existsSync(),
            isTrue,
          );
          expect(
            File(
              p.join(supportDir.path, 'cloud_backup_state', 'round_a.json'),
            ).existsSync(),
            isFalse,
          );
          expect(tester.takeException(), isNull);
        } finally {
          if (!releaseServiceInit.isCompleted) releaseServiceInit.complete();
          if (!releaseTargetA.isCompleted) releaseTargetA.complete();
          await cleanupOpenHandles(tester);
        }
      });
    },
  );

  test(
    'AppDatabase.close is idempotent and concurrent awaits wait for release',
    () async {
      final dbFile = File(p.join(supportDir.path, appDatabaseFileName));
      final db = AppDatabase.openFile(dbFile);
      await db.customSelect('SELECT 1').get();

      final c1 = db.close();
      final c2 = db.close();
      expect(identical(c1, c2), isTrue);
      await Future.wait<void>(<Future<void>>[c1, c2]);

      expect(dbFile.existsSync(), isTrue);
      dbFile.deleteSync();
      expect(dbFile.existsSync(), isFalse);
    },
  );

  test(
    'createRealLanSyncController smoke check disposes cleanly after boot',
    () async {
      final timers = FakeTimers();
      final db = AppDatabase.openFile(
        File(p.join(supportDir.path, appDatabaseFileName)),
      );
      openedDatabases.add(db);
      final controller = createRealLanSyncController(
        database: db,
        resolveRoot: () async => supportDir,
        timers: timers,
      );
      try {
        expect(await controller.ready, isTrue);
        final d1 = controller.dispose();
        final d2 = controller.dispose();
        expect(identical(d1, d2), isTrue);
        await Future.wait<void>(<Future<void>>[d1, d2]);
      } finally {
        await db.close();
      }
    },
  );
}

class _FakeCloudBackupService extends Fake implements CloudBackupService {
  _FakeCloudBackupService({required this.onWait});

  final Future<void> Function() onWait;

  @override
  Future<void> waitForIdle() => onWait();
}
