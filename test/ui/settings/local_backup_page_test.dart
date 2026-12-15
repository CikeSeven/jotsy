import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/cloud_backup_incremental_state.dart';
import 'package:node_diary/core/services/cloud_backup_models.dart';
import 'package:node_diary/core/services/ios_liquid_glass_platform.dart';
import 'package:node_diary/core/services/local_backup_folder_gateway.dart';
import 'package:node_diary/core/services/local_backup_models.dart';
import 'package:node_diary/core/services/local_backup_service.dart';
import 'package:node_diary/core/services/local_backup_settings_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/settings/controllers/local_backup_controller.dart';
import 'package:node_diary/ui/settings/pages/local_backup_page.dart';
import 'package:node_diary/ui/settings/pages/local_backup_target_page.dart';
import 'package:node_diary/ui/settings/widgets/local_backup_dialogs.dart';
import 'package:node_diary/ui/widgets/app_top_bar.dart';
import 'package:node_diary/ui/widgets/expressive_menu/expressive_menu_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/ios_liquid_glass_harness.dart';

class _FakeLocalFolderGateway implements LocalBackupFolderGateway {
  _FakeLocalFolderGateway({
    this.healthByLocation = const <String, LocalBackupFolderHealth>{},
    this.filesByLocation = const <String, List<CloudBackupEntry>>{},
    this.nextPickedFolder,
    this.listCompleterByLocation =
        const <String, Completer<List<CloudBackupEntry>>>{},
    this.listErrorByLocation = const <String, Object>{},
  });

  final Map<String, LocalBackupFolderHealth> healthByLocation;
  final Map<String, List<CloudBackupEntry>> filesByLocation;
  final PickedLocalBackupFolder? nextPickedFolder;
  final Map<String, Completer<List<CloudBackupEntry>>> listCompleterByLocation;
  final Map<String, Object> listErrorByLocation;

  @override
  Future<PickedLocalBackupFolder?> pickFolder({String? dialogTitle}) async =>
      nextPickedFolder;

  @override
  Future<LocalBackupFolderHealth> checkHealth(
    LocalBackupTarget target, {
    required Future<Directory> Function() dataRoot,
  }) async =>
      healthByLocation[target.location] ??
      LocalBackupFolderHealth(
        accessible: true,
        writable: true,
        availableBytes: 4 * 1024 * 1024 * 1024,
        displayPath: target.displayPath,
      );

  @override
  Future<(int, int)> cleanStaleTempFiles(
    LocalBackupTarget target, {
    required DateTime now,
  }) async => (0, 0);

  @override
  Future<void> releaseFolder(LocalBackupTarget target) async {}

  @override
  Future<bool> openInFileManager(LocalBackupTarget target) async => true;

  @override
  Future<int?> queryPathFreeSpace(String directoryPath) async =>
      4 * 1024 * 1024 * 1024;

  @override
  CloudBackupRemote openRemote(
    LocalBackupTarget target, {
    required Future<Directory> Function() dataRoot,
  }) => _FakeLocalRemote(
    filesByLocation[target.location] ?? const <CloudBackupEntry>[],
    listCompleter: listCompleterByLocation[target.location],
    listError: listErrorByLocation[target.location],
  );
}

class _FakeLocalRemote implements CloudBackupRemote {
  _FakeLocalRemote(this.files, {this.listCompleter, this.listError});

  final List<CloudBackupEntry> files;
  final Completer<List<CloudBackupEntry>>? listCompleter;
  final Object? listError;

  @override
  Future<void> prepare() async {}

  @override
  Future<List<CloudBackupEntry>> list() async =>
      cloudZipBackupsOf(await listFiles());

  @override
  Future<List<CloudBackupEntry>> listFiles() async {
    if (listCompleter != null) return listCompleter!.future;
    if (listError != null) throw listError!;
    return files;
  }

  @override
  Future<CloudBackupEntry> upload({
    required File file,
    required String fileName,
    CloudBackupProgress? onProgress,
  }) => throw UnimplementedError();

  @override
  Future<void> download({
    required CloudBackupEntry entry,
    required File target,
    CloudBackupProgress? onProgress,
  }) => throw UnimplementedError();

  @override
  Future<void> delete(CloudBackupEntry entry) async {}

  @override
  void close() {}
}

class _MemoryLocalState extends CloudBackupLocalState {
  _MemoryLocalState()
    : super(root: Directory.systemTemp, dataRoot: Directory.systemTemp);

  @override
  Future<void> removeTarget(String targetId) async {}
}

class _TestLocalBackupService extends LocalBackupService {
  _TestLocalBackupService({
    required super.database,
    required super.settingsService,
    required super.targets,
    required super.gateway,
    required super.dataRoot,
  });

  final CloudBackupLocalState _state = _MemoryLocalState();
  LocalBackupTargetStatusSnapshot snapshot =
      const LocalBackupTargetStatusSnapshot.empty();

  @override
  Future<CloudBackupLocalState> localState() async => _state;

  @override
  Future<LocalBackupTargetStatusSnapshot> readTargetStatus(
    String targetId,
  ) async => snapshot;
}

/// 本地备份界面交互测试：总览空态与列表状态、文件夹健康与权限失效警示、
/// 策略模式与定时频率展开、混合备份列表、校验报告弹窗，以及明暗主题渲染回归。
void main() {
  late LocalBackupSettingsService targets;
  late AppDatabase database;
  late _TestLocalBackupService service;

  Future<void> createServices({
    Map<String, LocalBackupFolderHealth> healthByLocation =
        const <String, LocalBackupFolderHealth>{},
    Map<String, List<CloudBackupEntry>> filesByLocation =
        const <String, List<CloudBackupEntry>>{},
    PickedLocalBackupFolder? nextPickedFolder,
    Map<String, Completer<List<CloudBackupEntry>>> listCompleterByLocation =
        const <String, Completer<List<CloudBackupEntry>>>{},
    Map<String, Object> listErrorByLocation = const <String, Object>{},
  }) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    targets = await LocalBackupSettingsService.create();
    database = AppDatabase.forTesting(NativeDatabase.memory());
    final settings = await SettingsService.create();
    service = _TestLocalBackupService(
      database: database,
      settingsService: settings,
      targets: targets,
      gateway: _FakeLocalFolderGateway(
        healthByLocation: healthByLocation,
        filesByLocation: filesByLocation,
        nextPickedFolder: nextPickedFolder,
        listCompleterByLocation: listCompleterByLocation,
        listErrorByLocation: listErrorByLocation,
      ),
      dataRoot: () async => Directory.systemTemp,
    );
    addTearDown(() async {
      targets.dispose();
      await database.close();
    });
  }

  Future<void> pumpPage(
    WidgetTester tester,
    Widget home, {
    List<LocalBackupTarget> saved = const <LocalBackupTarget>[],
    Brightness brightness = Brightness.light,
    Map<String, LocalBackupFolderHealth> healthByLocation =
        const <String, LocalBackupFolderHealth>{},
    Map<String, List<CloudBackupEntry>> filesByLocation =
        const <String, List<CloudBackupEntry>>{},
    PickedLocalBackupFolder? nextPickedFolder,
    Map<String, Completer<List<CloudBackupEntry>>> listCompleterByLocation =
        const <String, Completer<List<CloudBackupEntry>>>{},
    Map<String, Object> listErrorByLocation = const <String, Object>{},
  }) async {
    await createServices(
      healthByLocation: healthByLocation,
      filesByLocation: filesByLocation,
      nextPickedFolder: nextPickedFolder,
      listCompleterByLocation: listCompleterByLocation,
      listErrorByLocation: listErrorByLocation,
    );
    for (final target in saved) {
      await targets.saveTarget(target);
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localBackupSettingsServiceProvider.overrideWith((_) async => targets),
          localBackupServiceProvider.overrideWith((_) async => service),
        ],
        child: MaterialApp(
          theme: ThemeData(brightness: brightness, useMaterial3: true),
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: home,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'iOS native back ignores taps while the backup host is busy and recovers',
    (tester) async {
      final glass = GlassIslandHarness()..install();
      addTearDown(IosLiquidGlassPlatform.debugReset);
      await pumpPage(tester, const Scaffold());
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        navigator.push<void>(
          MaterialPageRoute(builder: (_) => const LocalBackupPage()),
        ),
      );
      await tester.pumpAndSettle();
      final page = find.byType(LocalBackupPage);
      final host = tester.state(page) as LocalBackupHost;
      final back = glass.buttons.single;
      expect(back.item('back')['enabled'], isTrue);

      // 直接经控制器使用的 busy 出口切换状态，不打开系统目录选择器。
      host.setBusy(true);
      await tester.pump();
      expect(back.item('back')['enabled'], isFalse);
      await back.send('onAction', 'back');
      await tester.pump();
      expect(page, findsOneWidget);

      host.setBusy(false);
      await tester.pumpAndSettle();
      expect(back.item('back')['enabled'], isTrue);
      await back.send('onAction', 'back');
      await tester.pumpAndSettle();
      expect(page, findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets('LocalBackupPage renders empty state and populates target list', (
    tester,
  ) async {
    await pumpPage(tester, const LocalBackupPage());

    expect(find.text('本地备份'), findsOneWidget);
    expect(find.text('本地定时备份'), findsOneWidget);
    expect(find.text('选择备份文件夹'), findsOneWidget);

    await targets.saveTarget(
      LocalBackupTarget.create(
        name: '移动硬盘',
        storageKind: LocalBackupStorageKind.directoryPath,
        location: '/mnt/ssd/Jotsy',
        displayPath: '/mnt/ssd/Jotsy',
        options: const LocalBackupOptions(
          mode: LocalBackupMode.fullZip,
          autoBackup: true,
          autoInterval: LocalAutoBackupInterval.daily,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('移动硬盘'), findsOneWidget);
    expect(find.text('完整 ZIP · 自动（每天）'), findsOneWidget);
  });

  testWidgets('LocalBackupPage renders cleanly in dark mode', (tester) async {
    await pumpPage(
      tester,
      const LocalBackupPage(),
      brightness: Brightness.dark,
    );
    expect(find.text('本地定时备份'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'LocalBackupTargetPage renders health, mixed list, switches mode and reveals schedule',
    (tester) async {
      final target = LocalBackupTarget.create(
        name: '我的备份',
        storageKind: LocalBackupStorageKind.directoryPath,
        location: '/mnt/backups/jotsy',
        displayPath: '/mnt/backups/jotsy',
      );
      await pumpPage(
        tester,
        LocalBackupTargetPage(target: target),
        saved: <LocalBackupTarget>[target],
        filesByLocation: <String, List<CloudBackupEntry>>{
          '/mnt/backups/jotsy': <CloudBackupEntry>[
            CloudBackupEntry(
              fileName: 'jotsy_backup_20260701_090000.zip',
              remoteId: 'zip1',
              size: 4096,
              createdAt: DateTime(2026, 7, 1, 9, 0),
            ),
            CloudBackupEntry(
              fileName:
                  'jotsy_inc_20260702_100000000000Z_deadbeef_0123456789abcdef.idx',
              remoteId: 'idx1',
              size: 256,
              updatedAt: DateTime.utc(2026, 7, 2, 10, 0),
            ),
            CloudBackupEntry(
              fileName:
                  'jotsy_inc_20260702_100000000000Z_deadbeef_0123456789abcdef.snap',
              remoteId: 'snap1',
              size: 1024,
              updatedAt: DateTime.utc(2026, 7, 2, 10, 0),
            ),
          ],
        },
      );

      expect(find.text('我的备份'), findsOneWidget);
      expect(find.text('可读写'), findsOneWidget);
      expect(find.text('请先手动执行一次增量备份'), findsOneWidget);

      // 切换到完整 ZIP 模式后，可直接开启定时自动备份并展开 4 档频率
      final fullZipSegment = find.text('完整 ZIP').last;
      await tester.ensureVisible(fullZipSegment);
      await tester.tap(fullZipSegment);
      await tester.pumpAndSettle();
      expect(
        targets.targetById(target.id)!.options.mode,
        LocalBackupMode.fullZip,
      );

      final autoSwitch = find.byType(Switch);
      await tester.ensureVisible(autoSwitch);
      await tester.tap(autoSwitch);
      await tester.pumpAndSettle();
      expect(targets.targetById(target.id)!.options.autoBackup, isTrue);
      expect(find.text('变动时'), findsOneWidget);
      expect(find.text('每天'), findsOneWidget);
      expect(find.text('每周'), findsOneWidget);
      expect(find.text('每月'), findsOneWidget);

      // 滚动到备份历史区块，验证完整 ZIP 与增量快照同时列出
      final zipRow = find.text('jotsy_backup_20260701_090000.zip');
      await tester.scrollUntilVisible(zipRow, 200);
      expect(zipRow, findsOneWidget);
      expect(find.text('增量备份'), findsWidgets);
    },
  );

  testWidgets(
    'LocalBackupTargetPage shows permission warning banner in dark mode',
    (tester) async {
      final revokedTarget = LocalBackupTarget.create(
        name: '已撤销授权目录',
        storageKind: LocalBackupStorageKind.androidSafTree,
        location: 'content://tree/revoked',
        displayPath: 'Documents/Jotsy',
      );
      await pumpPage(
        tester,
        LocalBackupTargetPage(target: revokedTarget),
        saved: <LocalBackupTarget>[revokedTarget],
        brightness: Brightness.dark,
        healthByLocation: const <String, LocalBackupFolderHealth>{
          'content://tree/revoked': LocalBackupFolderHealth(
            accessible: false,
            writable: false,
            failure: LocalBackupFailure.permissionDenied,
          ),
        },
      );

      expect(find.text('权限已失效'), findsOneWidget);
      expect(find.text('重新选择文件夹'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'showLocalBackupVerificationDialog displays passed and failed reports',
    (tester) async {
      late BuildContext captured;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) {
              captured = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final passedFuture = showLocalBackupVerificationDialog(
        captured,
        const LocalBackupVerificationResult(
          passed: true,
          isIncremental: true,
          fileName: 'jotsy_inc_test.idx',
          encrypted: true,
          totalBytes: 2048,
          diaryCount: 12,
          tagCount: 3,
          notebookCount: 2,
          todoCount: 5,
          anniversaryCount: 1,
          mediaCount: 4,
          verifiedMediaCount: 4,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('完整性校验通过'), findsOneWidget);
      expect(find.text('媒体校验通过：4 / 4'), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      await passedFuture;

      final failedFuture = showLocalBackupVerificationDialog(
        captured,
        const LocalBackupVerificationResult(
          passed: false,
          isIncremental: true,
          fileName: 'jotsy_inc_broken.idx',
          encrypted: false,
          totalBytes: 512,
          mediaCount: 4,
          verifiedMediaCount: 2,
          missingMediaCount: 1,
          corruptedMediaCount: 1,
          missingPackNames: <String>['jotsy_pack_missing.pack'],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('完整性校验发现异常'), findsOneWidget);
      expect(find.text('缺失媒体：1 · 损坏媒体：1'), findsOneWidget);
      expect(find.text('缺失媒体包：jotsy_pack_missing.pack'), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      await failedFuture;

      expect(CloudAutoBackupOutcome.uploaded.name, 'uploaded');
    },
  );

  testWidgets(
    'LocalBackupTargetPage clears previous folder entries immediately on folder switch and keeps them cleared on load error',
    (tester) async {
      final target = LocalBackupTarget.create(
        name: '我的备份',
        storageKind: LocalBackupStorageKind.directoryPath,
        location: '/mnt/backups/folder_a',
        displayPath: '/mnt/backups/folder_a',
      );
      final newDirCompleter = Completer<List<CloudBackupEntry>>();
      await pumpPage(
        tester,
        LocalBackupTargetPage(target: target),
        saved: <LocalBackupTarget>[target],
        nextPickedFolder: const PickedLocalBackupFolder(
          storageKind: LocalBackupStorageKind.directoryPath,
          location: '/mnt/backups/folder_b',
          displayPath: '/mnt/backups/folder_b',
          name: 'folder_b',
        ),
        filesByLocation: <String, List<CloudBackupEntry>>{
          '/mnt/backups/folder_a': <CloudBackupEntry>[
            CloudBackupEntry(
              fileName: 'jotsy_backup_20260701_090000.zip',
              remoteId: 'zip_a',
              size: 4096,
              createdAt: DateTime(2026, 7, 1, 9, 0),
            ),
          ],
        },
        listCompleterByLocation: <String, Completer<List<CloudBackupEntry>>>{
          '/mnt/backups/folder_b': newDirCompleter,
        },
      );

      // 初始目录 A 的备份条目已渲染。
      final oldZip = find.text('jotsy_backup_20260701_090000.zip');
      await tester.scrollUntilVisible(oldZip, 200);
      expect(oldZip, findsOneWidget);

      // 从顶部更多菜单切换到目录 B（目录 B 列表请求挂起中）。
      final topMenu = find.descendant(
        of: find.byType(AppTopBar),
        matching: find.byType(ExpressiveMenuButton),
      );
      await tester.tap(topMenu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('更换文件夹'));
      await tester.pump();
      await tester.pump();

      // 目录 B 列表尚未返回时，目录 A 的旧备份行必须立即消失，绝不可操作。
      expect(find.text('jotsy_backup_20260701_090000.zip'), findsNothing);

      // 模拟目录 B 列表加载失败：旧条目仍保持清空并展示错误提示。
      newDirCompleter.completeError(
        const LocalBackupException(LocalBackupFailure.ioError),
      );
      await tester.pumpAndSettle();
      expect(find.text('jotsy_backup_20260701_090000.zip'), findsNothing);
    },
  );
}
