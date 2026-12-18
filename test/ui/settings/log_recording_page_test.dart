import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/log_recorder.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/settings/pages/log_recording_page.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../support/expressive_test_theme.dart';

class _LogPicker extends FilePicker {
  String? target;
  int calls = 0;

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    calls++;
    expect(allowedExtensions, ['txt']);
    expect(fileName, endsWith('.txt'));
    return target;
  }
}

// 录制与导出使用真实临时文件，交替推进文件 I/O 和测试框架的虚拟时钟。
Future<void> _until(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 100; i++) {
    await tester.pump(const Duration(milliseconds: 20));
    if (ready()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  fail('Timed out waiting for log file I/O');
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
      'record across navigation, export and delete in ${brightness.name} mode',
      (tester) async {
        PackageInfo.setMockInitialValues(
          appName: 'Jotsy',
          packageName: 'test',
          version: '1.8.0',
          buildNumber: '38',
          buildSignature: '',
        );
        final root = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('jotsy-logs'),
        ))!;
        FilePicker? originalPicker;
        try {
          originalPicker = FilePicker.platform;
        } catch (_) {
          // 无原生插件注册的测试环境里 FilePicker 尚未初始化。
        }
        final picker = _LogPicker();
        FilePicker.platform = picker;
        final recorder = LogRecorder(root: () async => root);
        addTearDown(() async {
          FilePicker.platform = originalPicker ?? _LogPicker();
          await recorder.stop();
          await root.delete(recursive: true);
        });
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(360, 800);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final l10n = lookupAppLocalizations(const Locale('zh'));
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              locale: const Locale('zh'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              theme: expressiveTestTheme(brightness),
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => LogRecordingPage(recorder: recorder),
                      ),
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await _until(
          tester,
          () => find.text(l10n.logRecordingEmpty).evaluate().isNotEmpty,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.logRecordingStart));
        await _until(tester, () => recorder.recording);
        await tester.pumpAndSettle();
        expect(find.textContaining('/ 30:00'), findsOneWidget);
        await tester.tap(find.byTooltip(l10n.commonBack));
        await tester.pumpAndSettle();
        expect(recorder.recording, isTrue);
        await tester.tap(find.text('open'));
        await _until(
          tester,
          () => find.text(l10n.logRecordingEmpty).evaluate().isNotEmpty,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.logRecordingStop));
        final save = find.byTooltip(l10n.desktopSaveAs);
        await _until(tester, () => save.evaluate().isNotEmpty);
        expect(recorder.phase, LogPhase.saved);
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(picker.calls, 1);
        expect(find.text(l10n.logRecordingExported), findsNothing);
        final output = File('${root.path}/copy.txt');
        picker.target = output.path;
        await tester.tap(save);
        await _until(
          tester,
          () => find.text(l10n.logRecordingExported).evaluate().isNotEmpty,
        );
        expect(output.readAsStringSync(), contains('stop manual'));
        await tester.tap(find.byTooltip(l10n.commonDelete));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.commonCancel));
        await tester.pumpAndSettle();
        expect(save, findsOneWidget);
        await tester.tap(find.byTooltip(l10n.commonDelete));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.commonDelete));
        await _until(
          tester,
          () => find.text(l10n.logRecordingEmpty).evaluate().isNotEmpty,
        );
        expect(output.existsSync(), isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
