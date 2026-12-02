import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/backup_import_models.dart';
import 'package:node_diary/core/services/data_archive_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/settings/controllers/data_management_controller.dart';
import 'package:node_diary/ui/settings/controllers/journal_import_controller.dart';
import 'package:path/path.dart' as p;

import '../../support/backup_test_fixture.dart';
import '../../support/expressive_test_theme.dart';
import '../../support/tianyue_backup_fixture.dart';

/// 覆盖选大文件拷贝缓存期间（FilePickerStatus.picking）的忙碌遮罩、多阶段进度更新，
/// 以及取消与读取失败（存储空间不足 / unknown_path）时的状态清理与提示。
void main() {
  late FilePicker originalPicker;

  setUpAll(() {
    try {
      originalPicker = FilePicker.platform;
    } catch (_) {
      originalPicker = _ControllablePicker((_) async => null);
    }
  });
  tearDown(() => FilePicker.platform = originalPicker);

  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 250 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(done(), isTrue);
  }

  Future<_HostState> pumpHost(
    WidgetTester tester,
    BackupTestFixture fixture,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(fixture.database),
          settingsServiceProvider.overrideWith((ref) async => fixture.settings),
        ],
        child: MaterialApp(
          theme: expressiveTestTheme(Brightness.light),
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const _Host(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return tester.state<_HostState>(find.byType(_Host));
  }

  // 所有涉及 DataArchiveService 静态串行队列的流程放在单个测试里顺序执行，
  // 避免测试区间的假时钟隔离导致静态队列残留。
  testWidgets(
    'shows busy immediately on FilePicker loading, streams Tianyue & backup progress, and handles failures cleanly',
    (tester) async {
      final l10n = lookupAppLocalizations(const Locale('zh'));

      // 1. 天悦日记大文件：选完返回后原生仍在拷缓存（picking），随后无缝衔接
      //    解压、解密、解析、预览与写入进度。
      final fixture1 = (await tester.runAsync(BackupTestFixture.create))!;
      final zip1 = (await tester.runAsync(() async {
        final work = Directory(p.join(fixture1.temporary.path, 'tianyue_ui'))
          ..createSync(recursive: true);
        final tianyue = TianyueBackupFixture(work);
        final ts = DateTime(2026, 4, 2, 10, 0).millisecondsSinceEpoch ~/ 1000;
        tianyue.diary(
          1,
          title: 'Tianyue Note',
          content: jsonEncode(<Object?>[
            <String, Object?>{'insert': 'Hello progress\n'},
          ]),
          plainContent: 'Hello progress',
          diaryAt: ts,
        );
        return tianyue.pack(encrypted: true).path;
      }))!;

      final pickerCompleter = Completer<FilePickerResult?>();
      FilePicker.platform = _ControllablePicker((onFileLoading) {
        onFileLoading?.call(FilePickerStatus.picking);
        return pickerCompleter.future;
      });
      final host1 = await pumpHost(tester, fixture1);

      await tester.tap(find.text('import_journal'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(l10n.journalImportTianyueDiary));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.journalImportTianyueDiary));
      await tester.pump();
      await tester.pump();

      // 文件仍在缓存拷贝阶段，pickFiles 尚未返回：必须已经进入忙碌态并显示提示。
      expect(host1.busy, isTrue);
      expect(host1.lastText, l10n.backupBusyPrepareFile);
      expect(host1.lastProgressKey, BackupImportStage.preparingFile);

      // 拷贝完成返回路径后，不能先置 busy = false 再重新开启（防止遮罩闪烁）。
      final busyTransitionsBeforePrepare = host1.events.length;
      pickerCompleter.complete(
        FilePickerResult(<PlatformFile>[
          PlatformFile(name: p.basename(zip1), size: 0, path: zip1),
        ]),
      );
      await waitFor(
        tester,
        () => find.text(l10n.dataMgmtImportAction).evaluate().isNotEmpty,
      );

      final prepareRecords = host1.events.sublist(busyTransitionsBeforePrepare);
      // 直到预检结束才解除忙碌态，且期间上报了解压/解密/解析进度。
      expect(
        prepareRecords.take(prepareRecords.length - 1).every((e) => e.busy),
        isTrue,
      );
      expect(prepareRecords.last.busy, isFalse);
      expect(
        prepareRecords.map((e) => e.progressKey),
        containsAll(<Object>[
          BackupImportStage.extracting,
          BackupImportStage.decrypting,
          BackupImportStage.parsing,
        ]),
      );
      expect(
        prepareRecords.any(
          (e) =>
              e.progressKey == BackupImportStage.extracting &&
              e.progress != null &&
              e.detail != null,
        ),
        isTrue,
      );

      final beforeApply = host1.events.length;
      await tester.tap(find.text(l10n.dataMgmtImportAction));
      await waitFor(tester, () => host1.snacks.isNotEmpty);

      final applyRecords = host1.events.sublist(beforeApply);
      expect(
        applyRecords.any(
          (e) =>
              e.progressKey == BackupImportStage.importing &&
              e.progress == 1.0 &&
              e.detail == l10n.backupProgressDiaries(1, 1),
        ),
        isTrue,
      );
      expect(host1.busy, isFalse);

      // 2. 边界：Android 拷贝 4GB 文件失败抛 PlatformException(unknown_path)
      //    必须解除忙碌态并提示无法读取所选文件（不误报“已取消”）。
      host1.snacks.clear();
      FilePicker.platform = _ControllablePicker((onFileLoading) async {
        onFileLoading?.call(FilePickerStatus.picking);
        throw PlatformException(
          code: 'unknown_path',
          message: 'Failed to retrieve path.',
        );
      });
      await tester.tap(find.text('import_journal'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(l10n.journalImportTianyueDiary));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.journalImportTianyueDiary));
      await waitFor(tester, () => host1.snacks.isNotEmpty);

      expect(host1.busy, isFalse);
      expect(host1.snacks.single, l10n.backupImportFileReadFailed);

      // 3. 边界：触发了 picking 但返回空文件列表 → 同样退出忙碌并提示读取失败。
      host1.snacks.clear();
      FilePicker.platform = _ControllablePicker((onFileLoading) async {
        onFileLoading?.call(FilePickerStatus.picking);
        return const FilePickerResult(<PlatformFile>[]);
      });
      await tester.tap(find.text('import_backup'));
      await waitFor(tester, () => host1.snacks.isNotEmpty);

      expect(host1.busy, isFalse);
      expect(host1.snacks.single, l10n.backupImportFileReadFailed);

      // 4. 边界：用户直接取消（未进入 picking，返回 null）→ 提示已取消导入。
      host1.snacks.clear();
      FilePicker.platform = _ControllablePicker((_) async => null);
      await tester.tap(find.text('import_backup'));
      await waitFor(tester, () => host1.snacks.isNotEmpty);

      expect(host1.busy, isFalse);
      expect(host1.snacks.single, l10n.dataMgmtImportCanceled);

      // 5. 本应用备份导入：选文件期间显示忙碌态，导入时上报解压与写入进度。
      final backupZip = (await tester.runAsync(() async {
        final file = await DataArchiveService.exportToZip(
          database: fixture1.database,
          settingsService: fixture1.settings,
        );
        return file.path;
      }))!;
      // 先卸载旧 ProviderScope 再切换新数据库，避免 Riverpod 沿用 fixture1；
      // backupZip 位于 fixture1.temporary 中，fixture1 留到末尾统一释放。
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);

      final fixture2 = (await tester.runAsync(BackupTestFixture.create))!;
      final host2 = await pumpHost(tester, fixture2);
      final backupPickerCompleter = Completer<FilePickerResult?>();
      FilePicker.platform = _ControllablePicker((onFileLoading) {
        onFileLoading?.call(FilePickerStatus.picking);
        return backupPickerCompleter.future;
      });
      await tester.tap(find.text('import_backup'));
      await tester.pump();
      await tester.pump();
      expect(host2.busy, isTrue);
      expect(host2.lastText, l10n.backupBusyPrepareFile);

      backupPickerCompleter.complete(
        FilePickerResult(<PlatformFile>[
          PlatformFile(name: p.basename(backupZip), size: 0, path: backupZip),
        ]),
      );
      await waitFor(
        tester,
        () => find.text(l10n.dataMgmtImportAction).evaluate().isNotEmpty,
      );
      final beforeBackupApply = host2.events.length;
      await tester.tap(find.text(l10n.dataMgmtImportAction));
      await waitFor(tester, () => host2.snacks.isNotEmpty);

      final backupApplyRecords = host2.events.sublist(beforeBackupApply);
      expect(
        backupApplyRecords.any(
          (e) =>
              e.progressKey == BackupImportStage.extracting &&
              e.progress != null,
        ),
        isTrue,
      );
      expect(
        backupApplyRecords.any(
          (e) =>
              e.progressKey == BackupImportStage.importing && e.progress == 1.0,
        ),
        isTrue,
      );
      expect(host2.busy, isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
      await tester.runAsync(fixture1.dispose);
      await tester.runAsync(fixture2.dispose);
    },
  );
}

class _ControllablePicker extends FilePicker {
  _ControllablePicker(this._handler);

  final Future<FilePickerResult?> Function(
    void Function(FilePickerStatus)? onFileLoading,
  )
  _handler;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) => _handler(onFileLoading);
}

typedef _BusyEvent = ({
  bool busy,
  String text,
  double? progress,
  String? detail,
  Object? progressKey,
});

class _Host extends ConsumerStatefulWidget {
  const _Host();

  @override
  ConsumerState<_Host> createState() => _HostState();
}

class _HostState extends ConsumerState<_Host> implements DataManagementHost {
  final List<String> snacks = <String>[];
  final List<_BusyEvent> events = <_BusyEvent>[];
  bool _busy = false;
  String lastText = '';
  Object? lastProgressKey;

  @override
  bool get busy => _busy;

  @override
  void setBusy(
    bool busy, {
    String text = '',
    double? progress,
    String? detail,
    Object? progressKey,
  }) {
    _busy = busy;
    if (busy) {
      lastText = text;
      lastProgressKey = progressKey;
    }
    events.add((
      busy: busy,
      text: text,
      progress: progress,
      detail: detail,
      progressKey: progressKey,
    ));
  }

  @override
  void showSnack(String message) => snacks.add(message);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: <Widget>[
          TextButton(
            onPressed: () => JournalImportController(this).importFromApp(),
            child: const Text('import_journal'),
          ),
          TextButton(
            onPressed: () => DataManagementController(this).importData(),
            child: const Text('import_backup'),
          ),
        ],
      ),
    );
  }
}
