import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/app_data_directory.dart';
import 'package:node_diary/core/services/app_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() => debugDefaultTargetPlatformOverride = null);

  group('AppPlatform', () {
    test('widget tests default to Android with every mobile capability', () {
      expect(AppPlatform.isAndroid, isTrue);
      expect(AppPlatform.isMobile, isTrue);
      expect(AppPlatform.isDesktop, isFalse);
      expect(AppPlatform.supportsDeviceAuth, isTrue);
      expect(AppPlatform.supportsBiometricOnly, isTrue);
      expect(AppPlatform.supportsShareTargets, isTrue);
      expect(AppPlatform.supportsSystemFileShare, isTrue);
      expect(AppPlatform.savesImagesToGallery, isTrue);
      expect(AppPlatform.supportsInlineVideo, isTrue);
      expect(AppPlatform.supportsCloudNotesLogin, isTrue);
      expect(AppPlatform.supportsInAppInstall, isTrue);
      expect(AppPlatform.supportsAutoLocation, isTrue);
      expect(AppPlatform.supportsAudioRecording, isTrue);
      expect(AppPlatform.supportsBackgroundRecording, isTrue);
    });

    test('Linux lacks device auth, file share, inline video and recording', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      expect(AppPlatform.isLinux, isTrue);
      expect(AppPlatform.isDesktop, isTrue);
      expect(AppPlatform.isMobile, isFalse);
      expect(AppPlatform.supportsDeviceAuth, isFalse);
      expect(AppPlatform.supportsBiometricOnly, isFalse);
      expect(AppPlatform.supportsShareTargets, isFalse);
      expect(AppPlatform.supportsSystemFileShare, isFalse);
      expect(AppPlatform.savesImagesToGallery, isFalse);
      expect(AppPlatform.supportsInlineVideo, isFalse);
      expect(AppPlatform.supportsCloudNotesLogin, isFalse);
      expect(AppPlatform.supportsInAppInstall, isFalse);
      expect(AppPlatform.supportsAutoLocation, isFalse);
      expect(AppPlatform.supportsAudioRecording, isFalse);
      expect(AppPlatform.supportsBackgroundRecording, isFalse);
    });

    test('Windows keeps device auth, system share and recording', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(AppPlatform.isWindows, isTrue);
      expect(AppPlatform.isDesktop, isTrue);
      expect(AppPlatform.supportsDeviceAuth, isTrue);
      // Windows Hello 不支持只认生物识别：应用密码的指纹快捷解锁不出现。
      expect(AppPlatform.supportsBiometricOnly, isFalse);
      expect(AppPlatform.supportsSystemFileShare, isTrue);
      expect(AppPlatform.supportsAudioRecording, isTrue);
      expect(AppPlatform.supportsBackgroundRecording, isTrue);
      expect(AppPlatform.supportsShareTargets, isFalse);
      expect(AppPlatform.savesImagesToGallery, isFalse);
      expect(AppPlatform.supportsInlineVideo, isFalse);
    });

    test(
      'only Android and iOS expose capture, conversion, compression and location',
      () {
        for (final platform in TargetPlatform.values) {
          debugDefaultTargetPlatformOverride = platform;
          final mobile =
              platform == TargetPlatform.android ||
              platform == TargetPlatform.iOS;
          expect(
            AppPlatform.supportsCameraCapture,
            mobile,
            reason: platform.name,
          );
          expect(AppPlatform.supportsHeifToJpeg, mobile, reason: platform.name);
          expect(
            AppPlatform.supportsMediaCompression,
            mobile,
            reason: platform.name,
          );
          expect(
            AppPlatform.supportsAutoLocation,
            mobile,
            reason: platform.name,
          );
        }
      },
    );

    test('iOS shares via the system and can continue recording', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(AppPlatform.isIOS, isTrue);
      expect(AppPlatform.isMobile, isTrue);
      expect(AppPlatform.supportsSystemFileShare, isTrue);
      expect(AppPlatform.supportsShareTargets, isFalse);
      expect(AppPlatform.supportsInAppInstall, isFalse);
      expect(AppPlatform.savesImagesToGallery, isTrue);
      expect(AppPlatform.supportsAudioRecording, isTrue);
      expect(AppPlatform.supportsBackgroundRecording, isTrue);
    });

    test('macOS uses desktop save and hides unavailable capture tools', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      expect(AppPlatform.isMacOS, isTrue);
      expect(AppPlatform.isDesktop, isTrue);
      expect(AppPlatform.isMobile, isFalse);
      expect(AppPlatform.supportsSystemFileShare, isTrue);
      expect(AppPlatform.savesImagesToGallery, isFalse);
      expect(AppPlatform.supportsInlineVideo, isTrue);
      expect(AppPlatform.supportsAudioRecording, isFalse);
      expect(AppPlatform.supportsBackgroundRecording, isFalse);
    });

    for (final platform in [TargetPlatform.iOS, TargetPlatform.macOS]) {
      test('${platform.name} exposes EventKit, MCP and system auth', () {
        debugDefaultTargetPlatformOverride = platform;
        expect(AppPlatform.supportsSystemCalendarSync, isTrue);
        expect(AppPlatform.supportsCalendarIcsExport, isFalse);
        expect(AppPlatform.supportsMcp, isTrue);
        expect(AppPlatform.supportsDeviceAuth, isTrue);
        expect(AppPlatform.supportsBiometricOnly, isTrue);
        expect(AppPlatform.supportsScreenOffLock, isFalse);
        expect(AppPlatform.supportsSecureScreen, isFalse);
        expect(AppPlatform.supportsIdleLock, platform == TargetPlatform.macOS);
      });
    }

    test(
      'only Android publishes data, only iOS exposes WidgetKit shortcuts',
      () {
        for (final platform in TargetPlatform.values) {
          debugDefaultTargetPlatformOverride = platform;
          expect(
            AppPlatform.supportsHomeWidgets,
            platform == TargetPlatform.android,
            reason: platform.name,
          );
          expect(
            AppPlatform.supportsWidgetKitShortcuts,
            platform == TargetPlatform.iOS,
          );
        }
      },
    );
  });

  group('AppPlatform LAN sync', () {
    test('Android supports LAN sync and QR scanning', () {
      expect(AppPlatform.supportsLanSync, isTrue);
      expect(AppPlatform.supportsQrScan, isTrue);
    });

    test('desktops support LAN sync but only display the QR code', () {
      for (final platform in [
        TargetPlatform.linux,
        TargetPlatform.windows,
        TargetPlatform.macOS,
      ]) {
        debugDefaultTargetPlatformOverride = platform;
        expect(AppPlatform.supportsLanSync, isTrue, reason: '$platform');
        expect(AppPlatform.supportsQrScan, isFalse, reason: '$platform');
      }
    });

    test('iOS allows foreground LAN sync without discovery or scanning', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(AppPlatform.supportsLanSync, isTrue);
      expect(AppPlatform.supportsLanSyncDiscovery, isFalse);
      expect(AppPlatform.supportsLanSyncBackground, isFalse);
      expect(AppPlatform.supportsQrScan, isFalse);
    });
  });

  group('AppPlatform text selection menu', () {
    test('only phones share selected text', () {
      for (final platform in TargetPlatform.values) {
        debugDefaultTargetPlatformOverride = platform;
        expect(
          AppPlatform.supportsTextShare,
          platform == TargetPlatform.android || platform == TargetPlatform.iOS,
          reason: '$platform',
        );
      }
    });

    test('only Android offers process text actions', () {
      for (final platform in TargetPlatform.values) {
        debugDefaultTargetPlatformOverride = platform;
        expect(
          AppPlatform.supportsProcessText,
          platform == TargetPlatform.android,
          reason: '$platform',
        );
      }
    });
  });

  group('appDataRootDirectory', () {
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    late Directory sandbox;
    late String documents;
    late String support;

    setUp(() async {
      sandbox = await Directory.systemTemp.createTemp('app_data_root_test_');
      documents = '${sandbox.path}/documents';
      support = '${sandbox.path}/support/app';
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
            return switch (call.method) {
              'getApplicationDocumentsDirectory' => documents,
              'getApplicationSupportDirectory' => support,
              _ => null,
            };
          });
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      await sandbox.delete(recursive: true);
    });

    test(
      'mobile keeps the documents directory existing users rely on',
      () async {
        expect((await appDataRootDirectory()).path, documents);
      },
    );

    test('desktop uses the support directory and creates it', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      final root = await appDataRootDirectory();
      expect(root.path, support);
      expect(await root.exists(), isTrue);
    });
  });
}
