import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_memory_manager.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/sections/diaries_list_section.dart';
import 'package:node_diary/ui/diaries/sections/diary_head_section.dart';
import 'package:node_diary/ui/diaries/viewmodels/diary_card_view_data.dart';
import 'package:node_diary/ui/diaries/widgets/diary_card/diary_card.dart';
import 'package:node_diary/ui/notebooks/widgets/notebook_cover/notebook_cover_image.dart';
import 'package:node_diary/ui/widgets/container_transform/container_transform_route.dart';
import 'package:node_diary/ui/widgets/container_transform/container_transform_source.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_cover_alignment.dart';
import 'package:node_diary/ui/widgets/long_image/long_image_policy.dart';

import '../../../support/expressive_test_theme.dart';

Future<Uint8List> _png(int width, int height) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(const Color(0xFF3366CC), BlendMode.src);
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  picture.dispose();
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return bytes!.buffer.asUint8List();
}

/// 统计解码次数的测试图片源；键按实例身份比较。
class _CountingImageProvider extends ImageProvider<_CountingImageProvider> {
  _CountingImageProvider(this.bytes);

  final Uint8List bytes;
  int loadCount = 0;

  @override
  Future<_CountingImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_CountingImageProvider>(this);

  @override
  ImageStreamCompleter loadImage(
    _CountingImageProvider key,
    ImageDecoderCallback decode,
  ) {
    loadCount++;
    return MultiFrameImageStreamCompleter(
      codec: ui.ImmutableBuffer.fromUint8List(
        bytes,
      ).then((buffer) => decode(buffer)),
      scale: 1,
    );
  }
}

Future<void> _waitForDecoded(
  WidgetTester tester, {
  required int expectedCount,
}) async {
  for (var i = 0; i < 60; i++) {
    await tester.pump();
    final rawImages = find
        .byType(RawImage, skipOffstage: false)
        .evaluate()
        .toList();
    if (rawImages.length == expectedCount &&
        rawImages.every(
          (element) => (element.renderObject! as RenderImage).image != null,
        )) {
      break;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  await tester.pumpAndSettle();
}

void _expectAllCoversVisibleWithoutFadeOut(
  WidgetTester tester, {
  required int expectedCount,
  required String phase,
}) {
  final rawImages = find
      .byType(RawImage, skipOffstage: false)
      .evaluate()
      .toList();
  expect(
    rawImages,
    hasLength(expectedCount),
    reason: 'Expected $expectedCount list covers ($phase)',
  );
  for (final element in rawImages) {
    final render = element.renderObject! as RenderImage;
    expect(
      render.image,
      isNotNull,
      reason: 'Cover image turned blank/null during $phase',
    );
  }
  for (final element
      in find.byType(AnimatedOpacity, skipOffstage: false).evaluate()) {
    final widget = element.widget as AnimatedOpacity;
    expect(
      widget.opacity,
      1.0,
      reason: 'Cover AnimatedOpacity dropped to 0 during $phase',
    );
  }
}

DiaryWithTags _diaryWithCover({
  required int rowId,
  required String diaryId,
  required String title,
  required String coverPath,
}) {
  return DiaryWithTags(
    diary: Diary(
      id: rowId,
      diaryId: diaryId,
      title: title,
      cover: coverPath,
      content: '[{"insert":"正文\\n"}]',
      contentText: '正文',
      metadata: '{}',
      createdAt: DateTime(2026, 3, 2, 9, 30),
      updatedAt: DateTime(2026, 3, 2, 9, 30),
      isArchived: false,
      isPinned: false,
      isDeleted: false,
    ),
    tags: const <Tag>[],
  );
}

void main() {
  setUp(() {
    AppMemoryManager.instance.debugReset(clearTrimmers: true);
    DiaryCardViewData.clearCache();
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  tearDown(() {
    AppMemoryManager.instance.debugReset(clearTrimmers: true);
    DiaryCardViewData.clearCache();
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  Future<void> pumpCoverListHost(
    WidgetTester tester, {
    required _CountingImageProvider cardAProvider,
    required _CountingImageProvider cardBProvider,
  }) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Widget buildCard(String tag, _CountingImageProvider source) {
      return SizedBox(
        width: 360,
        height: 140,
        child: ContainerTransformSource(
          tag: tag,
          borderRadius: 16,
          child: Builder(
            builder: (BuildContext tapContext) => GestureDetector(
              key: ValueKey<String>('card_$tag'),
              onTap: () {
                final origin = ContainerTransformSource.capture(tapContext);
                if (origin == null) return;
                unawaited(
                  Navigator.of(tapContext).push<void>(
                    ContainerTransformPageRoute<void>(
                      origin: origin,
                      builder: (_) => Scaffold(
                        body: Center(
                          child: TextButton(
                            onPressed: () => Navigator.of(tapContext).pop(),
                            child: const Text('close'),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
              child: CoverCroppedImage(
                image: boundedImageProvider(
                  source,
                  width: 360,
                  height: 140,
                  cover: true,
                ),
                width: 360,
                height: 140,
              ),
            ),
          ),
        ),
      );
    }

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: <Widget>[
              SliverList.list(
                children: <Widget>[
                  buildCard('diary_a', cardAProvider),
                  const SizedBox(height: 16),
                  buildCard('diary_b', cardBProvider),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await _waitForDecoded(tester, expectedCount: 2);
  }

  testWidgets(
    'opening a diary after background memory trim does not flash list covers white',
    (tester) async {
      final bytesA = (await tester.runAsync(() => _png(120, 80)))!;
      final bytesB = (await tester.runAsync(() => _png(100, 100)))!;
      final providerA = _CountingImageProvider(bytesA);
      final providerB = _CountingImageProvider(bytesB);

      await pumpCoverListHost(
        tester,
        cardAProvider: providerA,
        cardBProvider: providerB,
      );
      expect(providerA.loadCount, 1);
      expect(providerB.loadCount, 1);

      // 模拟 Android 退到后台：paused 触发 background 回收，同时系统
      // onTrimMemory(TRIM_MEMORY_UI_HIDDEN / BACKGROUND) 触发 pressure 回收。
      await AppMemoryManager.instance.trim(
        AppMemoryTrimLevel.background,
        notifyNative: false,
      );
      await AppMemoryManager.instance.trim(
        AppMemoryTrimLevel.pressure,
        notifyNative: false,
      );

      // 切回前台后点开日记，ContainerTransformPageRoute 会对下层列表切换 TickerMode。
      await tester.tap(find.byKey(const ValueKey<String>('card_diary_a')));
      for (var frame = 1; frame <= 6; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        _expectAllCoversVisibleWithoutFadeOut(
          tester,
          expectedCount: 2,
          phase: 'open transition frame $frame',
        );
      }
      await tester.pumpAndSettle();

      expect(providerA.loadCount, 1);
      expect(providerB.loadCount, 1);
    },
  );

  testWidgets(
    'closing a diary after background memory trim does not flash list covers white',
    (tester) async {
      final bytesA = (await tester.runAsync(() => _png(120, 80)))!;
      final bytesB = (await tester.runAsync(() => _png(100, 100)))!;
      final providerA = _CountingImageProvider(bytesA);
      final providerB = _CountingImageProvider(bytesB);

      await pumpCoverListHost(
        tester,
        cardAProvider: providerA,
        cardBProvider: providerB,
      );
      expect(providerA.loadCount, 1);
      expect(providerB.loadCount, 1);

      // 先打开日记并落定（下层列表此时处于 offstage + TickerMode(enabled: false)）。
      await tester.tap(find.byKey(const ValueKey<String>('card_diary_a')));
      await tester.pumpAndSettle();

      // 日记打开期间切到后台，触发 background 与 pressure 回收。
      await AppMemoryManager.instance.trim(
        AppMemoryTrimLevel.background,
        notifyNative: false,
      );
      await AppMemoryManager.instance.trim(
        AppMemoryTrimLevel.pressure,
        notifyNative: false,
      );

      // 切回前台后关闭日记，逐帧检查返回途中及落定恢复 TickerMode 瞬间不能闪白。
      await tester.tap(find.text('close'));
      for (var frame = 1; frame <= 40; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        _expectAllCoversVisibleWithoutFadeOut(
          tester,
          expectedCount: 2,
          phase: 'close transition frame $frame',
        );
      }
      await tester.pumpAndSettle();
      _expectAllCoversVisibleWithoutFadeOut(
        tester,
        expectedCount: 2,
        phase: 'after close',
      );

      expect(providerA.loadCount, 1);
      expect(providerB.loadCount, 1);
    },
  );

  for (final scenario in <(DiaryLayoutMode, Brightness)>[
    (DiaryLayoutMode.waterfall, Brightness.light),
    (DiaryLayoutMode.list, Brightness.dark),
  ]) {
    final (layoutMode, brightness) = scenario;
    testWidgets(
      'DiariesListSection (${layoutMode.name}, ${brightness.name}) keeps covers intact across background open and close',
      (tester) async {
        final dir = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('jotsy_cover_flash_'),
        ))!;
        addTearDown(() async {
          if (dir.existsSync()) {
            dir.deleteSync(recursive: true);
          }
        });
        final coverA = File('${dir.path}/cover_a.png');
        final coverB = File('${dir.path}/cover_b.png');
        final bytesA = (await tester.runAsync(() => _png(240, 180)))!;
        final bytesB = (await tester.runAsync(() => _png(180, 240)))!;
        await tester.runAsync(() async {
          await coverA.writeAsBytes(bytesA, flush: true);
          await coverB.writeAsBytes(bytesB, flush: true);
        });

        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final diaries = <DiaryWithTags>[
          _diaryWithCover(
            rowId: 1,
            diaryId: 'd_${layoutMode.name}_1',
            title: '第一篇日记',
            coverPath: coverA.path,
          ),
          _diaryWithCover(
            rowId: 2,
            diaryId: 'd_${layoutMode.name}_2',
            title: '第二篇日记',
            coverPath: coverB.path,
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            theme: expressiveTestTheme(brightness),
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (BuildContext hostContext) => Scaffold(
                body: CustomScrollView(
                  slivers: <Widget>[
                    DiariesListSection(
                      diaries: diaries,
                      layoutMode: layoutMode,
                      selectedDiaryIds: const <String>{},
                      isSelectionMode: false,
                      maxVisibleTags: 3,
                      onOpenEditor: (_, coverHero, origin) {
                        coverHero?.dispose();
                        if (origin == null) return;
                        unawaited(
                          Navigator.of(hostContext).push<void>(
                            ContainerTransformPageRoute<void>(
                              origin: origin,
                              builder: (BuildContext pageContext) => Scaffold(
                                body: Center(
                                  child: TextButton(
                                    onPressed: () =>
                                        Navigator.of(pageContext).pop(),
                                    child: const Text('返回列表'),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                      onToggleSelection: (_, _) {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await _waitForDecoded(tester, expectedCount: 2);

        // 1. 列表页退后台 -> 切回 -> 打开日记：每帧封面都不能置空闪白。
        await AppMemoryManager.instance.trim(
          AppMemoryTrimLevel.background,
          notifyNative: false,
        );
        await AppMemoryManager.instance.trim(
          AppMemoryTrimLevel.pressure,
          notifyNative: false,
        );
        await tester.tap(find.byType(DiaryCard).first);
        for (var frame = 1; frame <= 6; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          _expectAllCoversVisibleWithoutFadeOut(
            tester,
            expectedCount: 2,
            phase: '${layoutMode.name} open frame $frame',
          );
        }
        await tester.pumpAndSettle();

        // 2. 日记打开时退后台 -> 切回 -> 关闭日记：返回及落定后都不能闪白。
        await AppMemoryManager.instance.trim(
          AppMemoryTrimLevel.background,
          notifyNative: false,
        );
        await AppMemoryManager.instance.trim(
          AppMemoryTrimLevel.pressure,
          notifyNative: false,
        );
        await tester.tap(find.text('返回列表'));
        for (var frame = 1; frame <= 40; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          _expectAllCoversVisibleWithoutFadeOut(
            tester,
            expectedCount: 2,
            phase: '${layoutMode.name} close frame $frame',
          );
        }
        await tester.pumpAndSettle();
        _expectAllCoversVisibleWithoutFadeOut(
          tester,
          expectedCount: 2,
          phase: '${layoutMode.name} after close',
        );
      },
    );
  }

  for (final useMaterialRoute in <bool>[false, true]) {
    final routeLabel = useMaterialRoute
        ? 'MaterialPageRoute'
        : 'ContainerTransformPageRoute';
    testWidgets(
      'custom-cropped NotebookCoverImage stays visible across background open and close ($routeLabel)',
      (tester) async {
        final dir = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('jotsy_nb_header_flash_'),
        ))!;
        addTearDown(() {
          if (dir.existsSync()) {
            dir.deleteSync(recursive: true);
          }
        });
        final headerCover = File('${dir.path}/notebook_header.png');
        final diaryCover = File('${dir.path}/diary_cover.png');
        final bytesHeader = (await tester.runAsync(() => _png(320, 180)))!;
        final bytesDiary = (await tester.runAsync(() => _png(200, 200)))!;
        await tester.runAsync(() async {
          await headerCover.writeAsBytes(bytesHeader, flush: true);
          await diaryCover.writeAsBytes(bytesDiary, flush: true);
        });

        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final customStyle = NotebookCoverStyle(
          zoom: 1.8,
          focusX: 0.3,
          focusY: -0.25,
        );
        final diaries = <DiaryWithTags>[
          _diaryWithCover(
            rowId: 10,
            diaryId: 'nb_header_diary_$routeLabel',
            title: '日记本中的日记',
            coverPath: diaryCover.path,
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            theme: expressiveTestTheme(
              Brightness.light,
            ).copyWith(platform: TargetPlatform.android),
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (BuildContext hostContext) => Scaffold(
                body: CustomScrollView(
                  slivers: <Widget>[
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: 140,
                        child: NotebookCoverImage(
                          path: headerCover.path,
                          width: 400,
                          style: customStyle,
                        ),
                      ),
                    ),
                    DiariesListSection(
                      diaries: diaries,
                      layoutMode: DiaryLayoutMode.list,
                      selectedDiaryIds: const <String>{},
                      isSelectionMode: false,
                      maxVisibleTags: 3,
                      onOpenEditor: (_, coverHero, origin) {
                        coverHero?.dispose();
                        Widget buildDetail(BuildContext pageContext) =>
                            Scaffold(
                              body: Center(
                                child: TextButton(
                                  onPressed: () =>
                                      Navigator.of(pageContext).pop(),
                                  child: const Text('返回日记本'),
                                ),
                              ),
                            );
                        unawaited(
                          Navigator.of(hostContext).push<void>(
                            useMaterialRoute || origin == null
                                ? MaterialPageRoute<void>(builder: buildDetail)
                                : ContainerTransformPageRoute<void>(
                                    origin: origin,
                                    builder: buildDetail,
                                  ),
                          ),
                        );
                      },
                      onToggleSelection: (_, _) {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await _waitForDecoded(tester, expectedCount: 2);

        // 1. 切后台后打开日记：头图与卡片封面均不闪白。
        await AppMemoryManager.instance.trim(
          AppMemoryTrimLevel.background,
          notifyNative: false,
        );
        await AppMemoryManager.instance.trim(
          AppMemoryTrimLevel.pressure,
          notifyNative: false,
        );
        await tester.tap(find.byType(DiaryCard).first);
        for (var frame = 1; frame <= 6; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          _expectAllCoversVisibleWithoutFadeOut(
            tester,
            expectedCount: 2,
            phase: '$routeLabel open frame $frame',
          );
        }
        await tester.pumpAndSettle();

        // 2. 日记打开期间切后台，返回关闭日记：自定义取景头图与卡片封面均不闪白。
        await AppMemoryManager.instance.trim(
          AppMemoryTrimLevel.background,
          notifyNative: false,
        );
        await AppMemoryManager.instance.trim(
          AppMemoryTrimLevel.pressure,
          notifyNative: false,
        );
        await tester.tap(find.text('返回日记本'));
        for (var frame = 1; frame <= 40; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          _expectAllCoversVisibleWithoutFadeOut(
            tester,
            expectedCount: 2,
            phase: '$routeLabel close frame $frame',
          );
        }
        await tester.pumpAndSettle();
        _expectAllCoversVisibleWithoutFadeOut(
          tester,
          expectedCount: 2,
          phase: '$routeLabel after close',
        );
      },
    );
  }
}
