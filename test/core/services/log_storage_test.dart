import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/app_data_directory.dart';
import 'package:node_diary/core/services/app_data_location.dart';
import 'package:node_diary/core/services/app_data_location_migrator.dart';
import 'package:node_diary/core/services/log_recorder.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  const ios = MethodChannel('com.jotsy.diary/diagnostic_logs');
  late Directory root;
  late Directory support;
  late LogRecorder recorder;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('jotsy-log-storage');
    support = await Directory(p.join(root.path, 'support')).create();
    messenger.setMockMethodCallHandler(
      paths,
      (call) async => switch (call.method) {
        'getApplicationSupportDirectory' => support.path,
        'getApplicationDocumentsDirectory' => p.join(root.path, 'app_flutter'),
        _ => throw MissingPluginException(),
      },
    );
    PackageInfo.setMockInitialValues(
      appName: 'Jotsy',
      packageName: 'test',
      version: '1',
      buildNumber: '1',
      buildSignature: '',
    );
    recorder = LogRecorder();
  });

  tearDown(() async {
    await recorder.stop();
    messenger.setMockMethodCallHandler(paths, null);
    messenger.setMockMethodCallHandler(ios, null);
    debugDefaultTargetPlatformOverride = null;
    invalidateAppDataRootCache();
    await root.delete(recursive: true);
  });

  test(
    'Android backup and transfer rules exclude only the actual log folder',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await recorder.start();
      await recorder.stop();
      final folder = (await recorder.history()).single.file.parent;
      final relative = p.relative(folder.path, from: root.path);
      const main = 'android/app/src/main';
      final manifest = XmlDocument.parse(
        File('$main/AndroidManifest.xml').readAsStringSync(),
      );
      final application = manifest.findAllElements('application').single;
      XmlElement rules(String attr) {
        final resource = application.getAttribute('android:$attr')!;
        return XmlDocument.parse(
          File('$main/res/${resource.substring(1)}.xml').readAsStringSync(),
        ).rootElement;
      }

      final extraction = rules('dataExtractionRules');
      for (final scope in [
        rules('fullBackupContent'),
        extraction.findElements('cloud-backup').single,
        extraction.findElements('device-transfer').single,
      ]) {
        final exclude = scope.childElements.single;
        expect(exclude.name.local, 'exclude');
        expect(exclude.getAttribute('domain'), 'root');
        expect(exclude.getAttribute('path'), p.split(relative).join('/'));
      }
    },
  );

  test(
    'iOS refuses to record until native backup exclusion succeeds',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final dir = Directory(
        p.join(root.path, 'Documents', diagnosticLogsDirectoryName),
      );
      var allow = false;
      messenger.setMockMethodCallHandler(ios, (call) async {
        expect(call.method, 'prepareDirectory');
        if (!allow) throw PlatformException(code: 'log_directory');
        return (await dir.create(recursive: true)).path;
      });
      await recorder.start();
      expect(recorder.phase, LogPhase.failed);
      expect(
        await root.list(recursive: true).where((f) => f is File).isEmpty,
        isTrue,
      );
      allow = true;
      await recorder.start();
      await recorder.stop();
      expect((await recorder.history()).single.file.parent.path, dir.path);
    },
  );

  test(
    'desktop retains history and active recording across migration in both directions',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final custom = Directory(p.join(root.path, 'custom'));
      final migrator = AppDataLocationMigrator(
        store: AppDataLocationStore.instance,
      );
      await recorder.start();
      await recorder.stop();
      final first = (await recorder.history()).single.file;
      await recorder.start();
      await migrator.migrateData(
        sourceRoot: support,
        targetRoot: custom,
        supportDir: support,
      );
      invalidateAppDataRootCache();
      expect((await appDataRootDirectory()).path, custom.path);
      expect((await recorder.history()).single.file.path, first.path);
      recorder.editorResync();
      await recorder.stop();
      final saved = await LogRecorder().history();
      expect(saved, hasLength(2));
      expect(await saved.first.file.readAsString(), contains('ime resync'));
      expect(
        await Directory(
          p.join(custom.path, diagnosticLogsDirectoryName),
        ).exists(),
        isFalse,
      );

      await migrator.migrateData(
        sourceRoot: custom,
        targetRoot: support,
        supportDir: support,
      );
      invalidateAppDataRootCache();
      expect((await appDataRootDirectory()).path, support.path);
      expect(await recorder.history(), hasLength(2));
      await first.delete();
      expect(await recorder.history(), hasLength(1));
    },
  );
}
