import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/file_embed_codec.dart';
import 'package:node_diary/core/services/storage/storage_usage_models.dart';
import 'package:node_diary/core/services/video_poster_cache.dart';
import 'package:node_diary/l10n/app_localizations.dart';
import 'package:node_diary/ui/diaries/controllers/diary_video_player_controller.dart';
import 'package:node_diary/ui/diaries/widgets/diary_media_viewport_gate.dart';
import 'package:node_diary/ui/diaries/widgets/diary_video_player.dart';
import 'package:node_diary/ui/diaries/widgets/diary_video_thumbnail.dart';
import 'package:path/path.dart' as p;

import '../../../support/expressive_test_theme.dart';
import '../../../support/fake_media_compressor.dart';
import '../../../support/fake_video_player.dart';

/// 1×1 合法 JPEG：Flutter 引擎可正常解码并触发 frameBuilder。
final Uint8List _validTinyJpeg = Uint8List.fromList(const <int>[
  0xFF,
  0xD8,
  0xFF,
  0xE0,
  0x00,
  0x10,
  0x4A,
  0x46,
  0x49,
  0x46,
  0x00,
  0x01,
  0x01,
  0x00,
  0x00,
  0x01,
  0x00,
  0x01,
  0x00,
  0x00,
  0xFF,
  0xDB,
  0x00,
  0x43,
  0x00,
  0x03,
  0x02,
  0x02,
  0x03,
  0x02,
  0x02,
  0x03,
  0x03,
  0x03,
  0x03,
  0x04,
  0x03,
  0x03,
  0x04,
  0x05,
  0x08,
  0x05,
  0x05,
  0x04,
  0x04,
  0x05,
  0x0A,
  0x07,
  0x07,
  0x06,
  0x08,
  0x0C,
  0x0A,
  0x0C,
  0x0C,
  0x0B,
  0x0A,
  0x0B,
  0x0B,
  0x0D,
  0x0E,
  0x12,
  0x10,
  0x0D,
  0x0E,
  0x11,
  0x0E,
  0x0B,
  0x0B,
  0x10,
  0x16,
  0x10,
  0x11,
  0x13,
  0x14,
  0x15,
  0x15,
  0x15,
  0x0C,
  0x0F,
  0x17,
  0x18,
  0x16,
  0x14,
  0x18,
  0x12,
  0x14,
  0x15,
  0x14,
  0xFF,
  0xC0,
  0x00,
  0x0B,
  0x08,
  0x00,
  0x01,
  0x00,
  0x01,
  0x01,
  0x01,
  0x11,
  0x00,
  0xFF,
  0xC4,
  0x00,
  0x14,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x09,
  0xFF,
  0xC4,
  0x00,
  0x14,
  0x10,
  0x01,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0xFF,
  0xDA,
  0x00,
  0x08,
  0x01,
  0x01,
  0x00,
  0x00,
  0x3F,
  0x00,
  0xD2,
  0xCF,
  0x20,
  0xFF,
  0xD9,
]);

class _ScriptedPosterCompressor extends FakeMediaCompressor {
  _ScriptedPosterCompressor({this.script, this.probeGate});

  /// 返回 null 表示取帧失败；返回字节数组则写入目标文件。
  Uint8List? Function(String source, int attempt)? script;
  final Completer<void>? probeGate;
  final Map<String, int> attempts = <String, int>{};
  final Map<String, String> lastTargetBySource = <String, String>{};

  @override
  Future<Map<String, StorageVideoInfo>> probeVideos(List<String> paths) async {
    final gate = probeGate;
    if (gate != null && !gate.isCompleted) {
      await gate.future;
    }
    return <String, StorageVideoInfo>{
      for (final path in paths)
        path: const StorageVideoInfo(
          width: 720,
          height: 1280,
          durationMs: 14000,
          bitrate: 1000000,
        ),
    };
  }

  @override
  Future<bool> videoThumbnail(
    String source, {
    required String target,
    int maxSide = 320,
  }) async {
    final attempt = (attempts[source] ?? 0) + 1;
    attempts[source] = attempt;
    lastTargetBySource[source] = target;
    final bytes = script != null ? script!(source, attempt) : _validTinyJpeg;
    if (bytes == null) return false;
    await File(target).create(recursive: true);
    await File(target).writeAsBytes(bytes);
    return true;
  }
}

Widget _app(Brightness brightness, Widget child) => MaterialApp(
  theme: expressiveTestTheme(brightness),
  locale: const Locale('zh'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: child),
);

Future<void> _waitFor(
  WidgetTester tester,
  bool Function() condition, {
  int maxAttempts = 60,
}) async {
  for (var i = 0; i < maxAttempts && !condition(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('jotsy_video_recovery_');
    await DiaryVideoPlayerController.releaseInlineLease();
  });

  tearDown(() async {
    await DiaryVideoPlayerController.releaseInlineLease();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      '$brightness DiaryVideoPlayer heals a corrupted cached poster once and stops on persistent failure',
      (tester) async {
        final video = File(p.join(tempDir.path, 'heal.mp4'))
          ..writeAsBytesSync(const <int>[1, 2, 3]);
        final compressor = _ScriptedPosterCompressor(
          script: (_, attempt) => attempt == 1
              ? Uint8List.fromList(const <int>[0x00, 0x01, 0x02, 0x03])
              : _validTinyJpeg,
        );
        final posters = VideoPosterCache(
          compressor: compressor,
          temporaryDirectory: () async => tempDir,
        );

        await tester.pumpWidget(
          _app(
            brightness,
            Center(
              child: SizedBox(
                width: 320,
                child: DiaryVideoPlayer(
                  video: DiaryFileAttachment(path: video.path),
                  posters: posters,
                ),
              ),
            ),
          ),
        );

        await _waitFor(
          tester,
          () =>
              (compressor.attempts[video.path] ?? 0) >= 2 &&
              find.byType(Image).evaluate().isNotEmpty,
        );
        await tester.pumpAndSettle();

        expect(compressor.attempts[video.path], 2);
        expect(find.byType(Image), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'DiaryVideoPlayer stops retrying after one decode failure on permanently broken output',
    (tester) async {
      final video = File(p.join(tempDir.path, 'broken.mp4'))
        ..writeAsBytesSync(const <int>[1, 2, 3]);
      final compressor = _ScriptedPosterCompressor(
        script: (_, _) => Uint8List.fromList(const <int>[0x00, 0x01, 0x02]),
      );
      final posters = VideoPosterCache(
        compressor: compressor,
        temporaryDirectory: () async => tempDir,
      );

      await tester.pumpWidget(
        _app(
          Brightness.light,
          Center(
            child: SizedBox(
              width: 320,
              child: DiaryVideoPlayer(
                video: DiaryFileAttachment(path: video.path),
                posters: posters,
              ),
            ),
          ),
        ),
      );

      await _waitFor(tester, () => (compressor.attempts[video.path] ?? 0) >= 2);
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      // 首次 + 1 次自愈重试后即停止，绝不死循环。
      expect(compressor.attempts[video.path], 2);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'DiaryVideoPlayer retries a transient null poster on viewport re-entry and reloads when video path changes while active',
    (tester) async {
      final videoA = File(p.join(tempDir.path, 'a.mp4'))
        ..writeAsBytesSync(const <int>[1, 2, 3]);
      final videoB = File(p.join(tempDir.path, 'b.mp4'))
        ..writeAsBytesSync(const <int>[4, 5, 6]);
      final compressor = _ScriptedPosterCompressor(
        script: (source, attempt) {
          if (source == videoA.path && attempt == 1) return null;
          return _validTinyJpeg;
        },
      );
      final posters = VideoPosterCache(
        compressor: compressor,
        temporaryDirectory: () async => tempDir,
      );
      final ticker = ValueNotifier<bool>(true);
      final currentPath = ValueNotifier<String>(videoA.path);
      addTearDown(ticker.dispose);
      addTearDown(currentPath.dispose);

      await tester.pumpWidget(
        ValueListenableBuilder<bool>(
          valueListenable: ticker,
          builder: (_, enabled, _) => ValueListenableBuilder<String>(
            valueListenable: currentPath,
            builder: (_, path, _) => _app(
              Brightness.light,
              TickerMode(
                enabled: enabled,
                child: Center(
                  child: SizedBox(
                    width: 320,
                    child: DiaryVideoPlayer(
                      video: DiaryFileAttachment(path: path),
                      posters: posters,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await _waitFor(
        tester,
        () => (compressor.attempts[videoA.path] ?? 0) == 1,
      );
      await tester.pump();
      expect(find.byType(Image), findsNothing);

      // 失活后再回到前台：不能被旧的 _posterRequested 永久锁死，必须重试并恢复封面。
      ticker.value = false;
      await tester.pumpAndSettle();
      ticker.value = true;
      await _waitFor(tester, () => find.byType(Image).evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(compressor.attempts[videoA.path], 2);
      expect(find.byType(Image), findsOneWidget);

      // 仍处于视口激活态时更换视频来源：立刻拉取新视频封面。
      currentPath.value = videoB.path;
      await _waitFor(
        tester,
        () =>
            (compressor.attempts[videoB.path] ?? 0) == 1 &&
            find.byType(Image).evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();
      expect(compressor.attempts[videoB.path], 1);
      expect(find.byType(Image), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'tapping play keeps the poster rendered while native video player is initializing',
    (tester) async {
      final video = File(p.join(tempDir.path, 'play.mp4'))
        ..writeAsBytesSync(const <int>[1, 2, 3]);
      final compressor = _ScriptedPosterCompressor();
      final posters = VideoPosterCache(
        compressor: compressor,
        temporaryDirectory: () async => tempDir,
      );
      final initGate = Completer<void>();

      await tester.pumpWidget(
        _app(
          Brightness.light,
          Center(
            child: SizedBox(
              width: 320,
              child: DiaryVideoPlayer(
                video: DiaryFileAttachment(path: video.path),
                posters: posters,
                playerFactory: (_) =>
                    FakeVideoPlayer()..initializationGate = initGate,
              ),
            ),
          ),
        ),
      );
      await _waitFor(tester, () => find.byType(Image).evaluate().isNotEmpty);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('播放视频').last);
      await tester.pump();
      // 播放器初始化期间（首 300ms 延迟指示尚未显示时），封面图仍在画面下方，绝不闪白。
      expect(find.byType(Image), findsOneWidget);

      initGate.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('DiaryVideoThumbnail heals a corrupted cached poster once', (
    tester,
  ) async {
    final video = File(p.join(tempDir.path, 'thumb.mp4'))
      ..writeAsBytesSync(const <int>[7, 8, 9]);
    final compressor = _ScriptedPosterCompressor(
      script: (_, attempt) => attempt == 1
          ? Uint8List.fromList(const <int>[0x00, 0x01, 0x02])
          : _validTinyJpeg,
    );
    final posters = VideoPosterCache(
      compressor: compressor,
      temporaryDirectory: () async => tempDir,
    );

    await tester.pumpWidget(
      _app(
        Brightness.dark,
        Center(
          child: SizedBox(
            width: 320,
            child: DiaryVideoThumbnail(
              video: DiaryFileAttachment(path: video.path),
              posters: posters,
            ),
          ),
        ),
      ),
    );

    await _waitFor(
      tester,
      () =>
          (compressor.attempts[video.path] ?? 0) >= 2 &&
          find.byType(Image).evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    expect(compressor.attempts[video.path], 2);
    expect(find.byType(Image), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'DiaryMediaViewportGate activates newly revealed media when viewport expands without changing scroll offset',
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var active = false;
      final viewportHeight = ValueNotifier<double>(300);
      addTearDown(viewportHeight.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<double>(
              valueListenable: viewportHeight,
              builder: (_, height, _) => SizedBox(
                width: 400,
                height: height,
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      const SizedBox(height: 600),
                      SizedBox(
                        height: 150,
                        child: DiaryMediaViewportGate(
                          activateMargin: 0.2,
                          deactivateMargin: 0.5,
                          onActiveChanged: (value) => active = value,
                          builder: (_, isActive) => Text('active:$isActive'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // 视口 300dp + 0.2 屏余量 = 360dp，位于 600dp 处的卡片暂未激活。
      expect(active, isFalse);

      // 模拟键盘收起 / 窗口变高：滚动偏移 pixels 仍为 0，但视口高度扩到 700dp。
      viewportHeight.value = 700;
      tester.view.physicalSize = const Size(400, 820);
      await tester.pumpAndSettle();
      expect(active, isTrue);
    },
  );

  testWidgets(
    'DiaryVideoPlayer poster retry does not drop in-flight portrait info probe',
    (tester) async {
      final video = File(p.join(tempDir.path, 'portrait_retry.mp4'))
        ..writeAsBytesSync(const <int>[1, 2, 3]);
      final probeGate = Completer<void>();
      final compressor = _ScriptedPosterCompressor(
        probeGate: probeGate,
        script: (_, attempt) => attempt == 1
            ? Uint8List.fromList(const <int>[0x00, 0x01, 0x02, 0x03])
            : _validTinyJpeg,
      );
      final posters = VideoPosterCache(
        compressor: compressor,
        temporaryDirectory: () async => tempDir,
      );

      await tester.pumpWidget(
        _app(
          Brightness.light,
          Center(
            child: SizedBox(
              width: 320,
              child: DiaryVideoPlayer(
                video: DiaryFileAttachment(path: video.path),
                posters: posters,
              ),
            ),
          ),
        ),
      );

      // 等到坏封面触发重试并完成第 2 次取帧，此时 infoOf 仍在 probeGate 上未返回。
      await _waitFor(
        tester,
        () =>
            (compressor.attempts[video.path] ?? 0) >= 2 &&
            find.byType(Image).evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();
      expect(compressor.attempts[video.path], 2);

      // 放行竖屏元信息（720×1280，卡片按 clamp(0.6, 3) 夹紧到 0.6）：即便前面发生过
      // 封面重试，仍应正常应用竖屏比例而非卡在默认 16:9。
      probeGate.complete();
      await _waitFor(tester, () {
        final ratios = tester.widgetList<AspectRatio>(find.byType(AspectRatio));
        return ratios.any((w) => (w.aspectRatio - 0.6).abs() < 0.01);
      });
      await tester.pumpAndSettle();
      final ratios = tester.widgetList<AspectRatio>(find.byType(AspectRatio));
      expect(ratios.any((w) => (w.aspectRatio - 0.6).abs() < 0.01), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'DiaryVideoThumbnail resets retry quota after a successful decode so a later cache loss still heals',
    (tester) async {
      tester.view.physicalSize = const Size(400, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final video = File(p.join(tempDir.path, 'thumb_reheal.mp4'))
        ..writeAsBytesSync(const <int>[7, 8, 9]);
      final compressor = _ScriptedPosterCompressor(
        script: (_, attempt) => attempt == 1
            ? Uint8List.fromList(const <int>[0x00, 0x01, 0x02])
            : _validTinyJpeg,
      );
      final posters = VideoPosterCache(
        compressor: compressor,
        temporaryDirectory: () async => tempDir,
      );
      final scroll = ScrollController();
      addTearDown(scroll.dispose);

      await tester.pumpWidget(
        _app(
          Brightness.light,
          SingleChildScrollView(
            controller: scroll,
            child: Column(
              children: [
                DiaryVideoThumbnail(
                  video: DiaryFileAttachment(path: video.path),
                  posters: posters,
                ),
                const SizedBox(height: 3000),
              ],
            ),
          ),
        ),
      );

      // 第 1 次坏封面自动修复为第 2 次合法 JPEG，并等待真正解码出首帧（RawImage.image
      // 非空，即 frameBuilder 已触发并将重试额度归零）。
      bool hasDecodedImage() => tester
          .widgetList<RawImage>(find.byType(RawImage))
          .any((w) => w.image != null);

      await _waitFor(
        tester,
        () => (compressor.attempts[video.path] ?? 0) >= 2 && hasDecodedImage(),
      );
      await tester.pumpAndSettle();
      expect(compressor.attempts[video.path], 2);
      expect(hasDecodedImage(), isTrue);

      // 滚出视口、模拟系统清掉临时缓存文件与内存图像缓存，再滚回视口。
      scroll.jumpTo(2000);
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsNothing);
      final cachedTarget = compressor.lastTargetBySource[video.path]!;
      File(cachedTarget).writeAsBytesSync(const <int>[0x00, 0x01, 0x02]);
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();

      scroll.jumpTo(0);
      await tester.pump();
      await _waitFor(
        tester,
        () => (compressor.attempts[video.path] ?? 0) >= 3 && hasDecodedImage(),
      );
      await tester.pumpAndSettle();

      expect(compressor.attempts[video.path], 3);
      expect(hasDecodedImage(), isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'DiaryVideoPlayer and DiaryVideoThumbnail revalidate memory-cached poster after same-path replacement or deletion',
    (tester) async {
      final video = File(p.join(tempDir.path, 'overwrite_target.mp4'))
        ..writeAsBytesSync(const <int>[1, 2, 3]);
      final compressor = _ScriptedPosterCompressor(
        script: (_, _) => _validTinyJpeg,
      );
      final posters = VideoPosterCache(
        compressor: compressor,
        temporaryDirectory: () async => tempDir,
      );

      // 预热旧版本视频，使 peekPoster 命中内存缓存。
      final posterV1 = await tester.runAsync(
        () => posters.posterOf(video.path, maxSide: kDiaryVideoPosterMaxSide),
      );
      expect(posterV1, isNotNull);
      expect(
        posters.peekPoster(video.path, maxSide: kDiaryVideoPosterMaxSide),
        posterV1,
      );
      expect(compressor.attempts[video.path], 1);

      // 模拟覆盖恢复在同路径写入新视频（文件大小与修改时间均改变）。
      video.writeAsBytesSync(const <int>[1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);

      await tester.pumpWidget(
        _app(
          Brightness.light,
          Center(
            child: SizedBox(
              width: 320,
              child: DiaryVideoPlayer(
                video: DiaryFileAttachment(path: video.path),
                posters: posters,
              ),
            ),
          ),
        ),
      );

      await _waitFor(
        tester,
        () =>
            (compressor.attempts[video.path] ?? 0) >= 2 &&
            posters.peekPoster(video.path, maxSide: kDiaryVideoPosterMaxSide) !=
                posterV1,
      );
      await tester.pumpAndSettle();

      final posterV2 = posters.peekPoster(
        video.path,
        maxSide: kDiaryVideoPosterMaxSide,
      );
      expect(posterV2, isNotNull);
      expect(posterV2, isNot(posterV1));
      expect(compressor.attempts[video.path], 2);

      // 再替换一次并用 DiaryVideoThumbnail 验证小图也会刷新而非停留旧内存封面。
      video.writeAsBytesSync(List<int>.filled(32, 42));
      await tester.pumpWidget(
        _app(
          Brightness.light,
          Center(
            child: SizedBox(
              width: 320,
              child: DiaryVideoThumbnail(
                video: DiaryFileAttachment(path: video.path),
                posters: posters,
              ),
            ),
          ),
        ),
      );
      await _waitFor(
        tester,
        () =>
            (compressor.attempts[video.path] ?? 0) >= 3 &&
            posters.peekPoster(video.path, maxSide: kDiaryVideoPosterMaxSide) !=
                posterV2,
      );
      await tester.pumpAndSettle();
      final posterV3 = posters.peekPoster(
        video.path,
        maxSide: kDiaryVideoPosterMaxSide,
      );
      expect(posterV3, isNotNull);
      expect(posterV3, isNot(posterV2));

      // 若源文件已被删除，重新挂载后应清空旧内存封面而不再展示失效画面。
      video.deleteSync();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        _app(
          Brightness.light,
          Center(
            child: SizedBox(
              width: 320,
              child: DiaryVideoPlayer(
                video: DiaryFileAttachment(path: video.path),
                posters: posters,
              ),
            ),
          ),
        ),
      );
      await _waitFor(
        tester,
        () =>
            posters.peekPoster(video.path, maxSide: kDiaryVideoPosterMaxSide) ==
                null &&
            find.byType(Image).evaluate().isEmpty,
      );
      await tester.pumpAndSettle();
      expect(
        posters.peekPoster(video.path, maxSide: kDiaryVideoPosterMaxSide),
        isNull,
      );
      expect(find.byType(Image), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
