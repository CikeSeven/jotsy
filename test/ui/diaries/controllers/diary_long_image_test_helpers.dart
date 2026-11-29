import 'dart:convert';
import 'dart:io';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:node_diary/app/theme/theme.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/database/diary_blocks/diary_blocks_schema.dart';
import 'package:node_diary/core/database/diary_blocks/diary_link_target.dart';
import 'package:node_diary/core/services/app_service.dart';
import 'package:node_diary/core/services/image_export_service.dart';
import 'package:node_diary/core/services/settings_service.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/app_surface/models/app_surface_settings.dart';
import 'package:node_diary/ui/app_surface/widgets/app_page_background.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

const Color testLongImageAppSeed = Color(
  SettingsService.defaultThemeSeedColorValue,
);

/// 驱动离屏异步导出：每轮既推进真实 I/O / 编解码事件循环，也泵动 widget 帧。
Future<T> driveLongImageFuture<T>(WidgetTester tester, Future<T> future) async {
  var done = false;
  future.whenComplete(() => done = true).ignore();
  for (var i = 0; i < 800 && !done; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(done, isTrue, reason: 'async long image export did not finish');
  return future;
}

File writeSolidTestPng(
  Directory dir,
  String name,
  int w,
  int h,
  int r,
  int g,
  int b,
) {
  final image = img.Image(width: w, height: h);
  img.fill(image, color: img.ColorRgb8(r, g, b));
  final file = File(p.join(dir.path, name));
  file.writeAsBytesSync(img.encodePng(image));
  return file;
}

/// 生成竖向长图（高 ≥ 宽×3）：上半紫红、下半青绿，便于校验折叠与完整展开。
File writeTallTwoToneTestPng(Directory dir, String name, int w, int h) {
  final image = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    final top = y < h ~/ 2;
    for (var x = 0; x < w; x++) {
      image.setPixelRgb(x, y, top ? 210 : 20, top ? 35 : 210, top ? 180 : 120);
    }
  }
  final file = File(p.join(dir.path, name));
  file.writeAsBytesSync(img.encodePng(image));
  return file;
}

/// 生成三段式竖向长图（高 ≥ 宽×3）：上段深红、中段翠绿、下段宝蓝。
File writeTallThreeZoneTestPng(Directory dir, String name, int w, int h) {
  final image = img.Image(width: w, height: h);
  final oneThird = h ~/ 3;
  final twoThirds = (h * 2) ~/ 3;
  for (var y = 0; y < h; y++) {
    final (r, g, b) = y < oneThird
        ? (225, 30, 40)
        : y < twoThirds
        ? (30, 200, 65)
        : (35, 90, 230);
    for (var x = 0; x < w; x++) {
      image.setPixelRgb(x, y, r, g, b);
    }
  }
  final file = File(p.join(dir.path, name));
  file.writeAsBytesSync(img.encodePng(image));
  return file;
}

/// 生成“IHDR 文件头合法（ImageDimensions 可读出 w × h），但 IDAT 像素流损坏截断
/// 导致真正像素解码必失败”的测试 PNG 文件。
File writeTruncatedPixelTestPng(Directory dir, String name, int w, int h) {
  final valid = img.encodePng(img.Image(width: w, height: h));
  // 仅保留 PNG 签名（8B）+ IHDR 块（25B）+ 损坏的半截 IDAT，确保头探测成功而像素解码失败。
  final headerPlusCorrupt = Uint8List.fromList(<int>[
    ...valid.sublist(0, 33),
    0x00, 0x00, 0x00, 0x10, // IDAT length = 16
    0x49, 0x44, 0x41, 0x54, // 'IDAT'
    0x78, 0x9C, 0xFF, 0xFF, // truncated / invalid zlib payload
  ]);
  final file = File(p.join(dir.path, name));
  file.writeAsBytesSync(headerPlusCorrupt);
  return file;
}

File writeFakeHeicTestFile(Directory dir, String name) {
  final file = File(p.join(dir.path, name));
  file.writeAsBytesSync(<int>[
    0x00, 0x00, 0x00, 0x18, // box size
    0x66, 0x74, 0x79, 0x70, // 'ftyp'
    0x68, 0x65, 0x69, 0x63, // 'heic'
    0x00, 0x00, 0x00, 0x00,
    0x6d, 0x69, 0x66, 0x31,
    0x68, 0x65, 0x69, 0x63,
  ]);
  return file;
}

DiaryWithTags buildTestDiaryDetail({
  required String id,
  required String title,
  required Map<String, Object?> docJson,
  String? cover,
  String metadata = '{}',
}) {
  final created = DateTime(2026, 11, 29, 10, 0);
  final raw = jsonEncode(docJson);
  return DiaryWithTags(
    diary: Diary(
      id: 1,
      diaryId: id,
      title: title,
      content: raw,
      contentText: title,
      cover: cover,
      metadata: metadata,
      createdAt: created,
      updatedAt: created,
      isArchived: false,
      isPinned: false,
      isDeleted: false,
    ),
    tags: const <Tag>[Tag(id: 1, name: '旅行', color: 0xFF2E7D32)],
  );
}

Map<String, Object?> buildDocWithChildren(
  List<Map<String, Object?>> children,
) => <String, Object?>{
  'document': <String, Object?>{'type': 'page', 'children': children},
};

Map<String, Object?> buildParagraphBlock(String text) => <String, Object?>{
  'type': 'paragraph',
  'data': <String, Object?>{
    'delta': <Map<String, Object?>>[
      <String, Object?>{'insert': text},
    ],
  },
};

Map<String, Object?> buildImageBlock(String path, {bool thumbnail = false}) =>
    <String, Object?>{
      'type': kDiaryBlockImage,
      'data': <String, Object?>{'url': path, if (thumbnail) 'thumbnail': true},
    };

Map<String, Object?> buildLinkCardBlock(DiaryLinkTarget target, String title) =>
    <String, Object?>{
      'type': kDiaryBlockLinkCard,
      'data': diaryLinkCardData(target, title),
    };

/// 统计图片中贴近目标 RGB 的像素数量（容差 [tol]）。
int countMatchingRgbPixels(
  img.Image decoded, {
  required int r,
  required int g,
  required int b,
  int tol = 22,
  int? yStart,
  int? yEnd,
}) {
  final minY = (yStart ?? 0).clamp(0, decoded.height);
  final maxY = (yEnd ?? decoded.height).clamp(0, decoded.height);
  var count = 0;
  for (var y = minY; y < maxY; y++) {
    for (var x = 0; x < decoded.width; x++) {
      final px = decoded.getPixel(x, y);
      if ((px.r.toInt() - r).abs() <= tol &&
          (px.g.toInt() - g).abs() <= tol &&
          (px.b.toInt() - b).abs() <= tol) {
        count++;
      }
    }
  }
  return count;
}

Future<({BuildContext context, SettingsService settings})>
pumpLongImageTestHost(
  WidgetTester tester, {
  required Brightness brightness,
  AppBackground? previewBackground,
  List<dynamic> extraOverrides = const <dynamic>[],
  Size logicalSize = const Size(380, 760),
}) async {
  tester.view.physicalSize = logicalSize;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final settings = await SettingsService.create();
  final theme = buildSeededAppTheme(testLongImageAppSeed, brightness);
  late BuildContext hostContext;

  Widget body = Builder(
    builder: (BuildContext context) {
      hostContext = context;
      return const SizedBox.expand();
    },
  );
  if (previewBackground != null) {
    body = AppPageBackground.preview(
      area: AppBackgroundArea.preview,
      background: previewBackground,
      child: body,
    );
  }

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsServiceProvider.overrideWith((ref) async => settings),
        ...extraOverrides.cast(),
      ],
      child: MaterialApp(
        theme: theme,
        locale: const Locale('zh'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          ...AppLocalizations.localizationsDelegates,
          af.AppFlowyEditorLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: body),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (context: hostContext, settings: settings);
}

class FakeImageGallery extends ImageExportService {
  final List<Uint8List> saved = <Uint8List>[];

  @override
  Future<void> saveBytesToGallery(
    Uint8List bytes, {
    required String name,
  }) async {
    saved.add(bytes);
  }
}
