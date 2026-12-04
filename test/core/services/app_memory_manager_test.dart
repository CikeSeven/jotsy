import 'dart:async';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/database/app_database.dart';
import 'package:node_diary/core/services/app_memory_manager.dart';
import 'package:node_diary/core/services/app_platform.dart';
import 'package:node_diary/core/services/diary_media_references.dart';

Future<Uint8List> _solidPngBytes() async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(const Color(0xFF3366CC), BlendMode.src);
  final picture = recorder.endRecording();
  final image = await picture.toImage(8, 8);
  picture.dispose();
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return bytes!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final recordedNativeCalls = <MethodCall>[];
  const channel = MethodChannel(AppMemoryManager.channelName);

  setUp(() {
    recordedNativeCalls.clear();
    AppMemoryManager.instance.debugReset(clearTrimmers: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          recordedNativeCalls.add(call);
          return null;
        });
  });

  tearDown(() {
    AppMemoryManager.instance.debugReset(clearTrimmers: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('configureImageCache tightens Flutter ImageCache by platform', () {
    final cache = PaintingBinding.instance.imageCache;
    cache.maximumSize = 1000;
    cache.maximumSizeBytes = 100 << 20;

    AppMemoryManager.instance.configureImageCache();

    if (AppPlatform.isDesktop) {
      expect(cache.maximumSize, AppMemoryManager.desktopImageCacheMaxCount);
      expect(
        cache.maximumSizeBytes,
        AppMemoryManager.desktopImageCacheMaxBytes,
      );
    } else {
      expect(cache.maximumSize, AppMemoryManager.mobileImageCacheMaxCount);
      expect(cache.maximumSizeBytes, AppMemoryManager.mobileImageCacheMaxBytes);
    }
    expect(cache.maximumSizeBytes, lessThan(100 << 20));
  });

  test(
    'trim runs sync trimmers before async ones and isolates errors',
    () async {
      final events = <String>[];
      final asyncGate = Completer<void>();

      final u1 = AppMemoryManager.instance.registerTrimmer((level) {
        events.add('sync-1:${level.name}');
      });
      final u2 = AppMemoryManager.instance.registerTrimmer((level) async {
        events.add('async-start:${level.name}');
        await asyncGate.future;
        events.add('async-done:${level.name}');
      });
      final u3 = AppMemoryManager.instance.registerTrimmer((_) {
        throw StateError('sync failure');
      });
      final u4 = AppMemoryManager.instance.registerTrimmer((_) async {
        throw StateError('async failure');
      });
      final u5 = AppMemoryManager.instance.registerTrimmer((level) {
        events.add('sync-2:${level.name}');
      });
      addTearDown(() {
        u1();
        u2();
        u3();
        u4();
        u5();
      });

      final trimFuture = AppMemoryManager.instance.trim(
        AppMemoryTrimLevel.pressure,
      );

      // Sync trimmers run immediately before async trimmers complete.
      expect(events, <String>[
        'sync-1:pressure',
        'async-start:pressure',
        'sync-2:pressure',
      ]);
      expect(recordedNativeCalls, isEmpty);

      asyncGate.complete();
      await trimFuture;

      expect(events, <String>[
        'sync-1:pressure',
        'async-start:pressure',
        'sync-2:pressure',
        'async-done:pressure',
      ]);
      expect(recordedNativeCalls, hasLength(1));
      expect(recordedNativeCalls.single.method, 'trimMemory');
      expect(recordedNativeCalls.single.arguments, <String, Object>{
        'level': 'pressure',
      });
    },
  );

  test('unregister is idempotent and stops further callbacks', () async {
    var calls = 0;
    final unregister = AppMemoryManager.instance.registerTrimmer((_) {
      calls++;
    });

    await AppMemoryManager.instance.trim(
      AppMemoryTrimLevel.background,
      notifyNative: false,
    );
    expect(calls, 1);
    expect(recordedNativeCalls, isEmpty);

    unregister();
    unregister();

    await AppMemoryManager.instance.trim(
      AppMemoryTrimLevel.pressure,
      notifyNative: false,
    );
    expect(calls, 1);
  });

  test('inbound onMemoryPressure from native trims and replies once', () async {
    AppMemoryManager.instance.attachChannel();
    final levels = <AppMemoryTrimLevel>[];
    final unregister = AppMemoryManager.instance.registerTrimmer(levels.add);
    addTearDown(unregister);

    final codec = const StandardMethodCodec();
    final encoded = codec.encodeMethodCall(
      const MethodCall('onMemoryPressure', <String, Object>{
        'level': 'pressure',
      }),
    );
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(AppMemoryManager.channelName, encoded, (_) {});

    expect(levels, <AppMemoryTrimLevel>[AppMemoryTrimLevel.pressure]);
    expect(recordedNativeCalls, hasLength(1));
    expect(recordedNativeCalls.single.method, 'trimMemory');
    expect(recordedNativeCalls.single.arguments, <String, Object>{
      'level': 'pressure',
    });
  });

  test(
    'requestNativeTrimAfterHeavyWork throttles rapid repeated calls',
    () async {
      await AppMemoryManager.instance.requestNativeTrimAfterHeavyWork();
      await AppMemoryManager.instance.requestNativeTrimAfterHeavyWork();

      expect(recordedNativeCalls, hasLength(1));
      expect(recordedNativeCalls.single.method, 'trimMemory');
      expect(recordedNativeCalls.single.arguments, <String, Object>{
        'level': 'postWork',
      });
    },
  );

  testWidgets(
    'desktop lifecycle background trim debounces and cancels on resume',
    (tester) async {
      if (!AppPlatform.isDesktop) return;
      var trims = 0;
      final unregister = AppMemoryManager.instance.registerTrimmer((_) {
        trims++;
      });
      addTearDown(unregister);

      AppMemoryManager.instance.handleAppLifecycleState(
        AppLifecycleState.hidden,
      );
      await tester.pump(const Duration(seconds: 2));
      expect(trims, 0);

      // Resuming before the 3s debounce cancels the pending trim.
      AppMemoryManager.instance.handleAppLifecycleState(
        AppLifecycleState.resumed,
      );
      await tester.pump(const Duration(seconds: 4));
      expect(trims, 0);

      // Staying hidden past 3s executes the background trim once.
      AppMemoryManager.instance.handleAppLifecycleState(
        AppLifecycleState.hidden,
      );
      await tester.pump(AppMemoryManager.desktopBackgroundDebounce);
      await tester.pump();
      expect(trims, 1);
    },
  );

  test(
    'AppDatabase shrinkMemory and lightweight export candidates work cleanly',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      final workTag = await db.createTag(name: 'work', color: 0xFF336699);
      final id1 = await db.createDiary(
        title: 'First',
        contentDocJson: '{"document":{"type":"page","children":[]}}',
        contentText: 'first body',
        metadataJson: '{}',
        tagIds: <int>[workTag],
      );
      final id2 = await db.createDiary(
        title: 'Second',
        contentDocJson: '{"document":{"type":"page","children":[]}}',
        contentText: 'second body',
        metadataJson: '{}',
      );

      final candidates = await db.watchActiveDiaryExportCandidates().first;
      expect(candidates.map((c) => c.diaryId), containsAll(<String>[id1, id2]));
      expect(candidates.firstWhere((c) => c.diaryId == id1).tagIds, <int>[
        workTag,
      ]);

      final loaded = await db.getActiveDiariesByIds(<String>[id1]);
      expect(loaded, hasLength(1));
      expect(loaded.single.diary.diaryId, id1);
      expect(loaded.single.diary.title, 'First');

      await expectLater(db.shrinkMemory(), completes);
    },
  );

  test(
    'pressure arriving during an async background trim is queued and runs next',
    () async {
      final seen = <AppMemoryTrimLevel>[];
      final bgGate = Completer<void>();
      final unregister = AppMemoryManager.instance.registerTrimmer((level) {
        seen.add(level);
        if (level == AppMemoryTrimLevel.background) {
          return bgGate.future;
        }
        return null;
      });
      addTearDown(unregister);

      final bgFuture = AppMemoryManager.instance.trim(
        AppMemoryTrimLevel.background,
      );
      // While background trim is waiting on async cleanup, pressure arrives.
      final pressureFuture = AppMemoryManager.instance.trim(
        AppMemoryTrimLevel.pressure,
      );

      expect(seen, <AppMemoryTrimLevel>[AppMemoryTrimLevel.background]);
      bgGate.complete();
      await Future.wait<void>(<Future<void>>[bgFuture, pressureFuture]);

      expect(seen, <AppMemoryTrimLevel>[
        AppMemoryTrimLevel.background,
        AppMemoryTrimLevel.pressure,
      ]);
      expect(
        recordedNativeCalls.map((c) => (c.arguments as Map)['level']).toList(),
        <Object?>['background', 'pressure'],
      );
    },
  );

  test(
    'DiaryMediaReferences deduplicates clean paths and keeps conservative fallback',
    () {
      final refs = DiaryMediaReferences(const <String>[
        '/data/app/diary_images/1700000_a.jpg',
        '/data/app/diary_covers/cover_1.webp',
      ]);
      expect(refs.contains('diary_images/1700000_a.jpg'), isTrue);
      expect(refs.contains('diary_covers/cover_1.webp'), isTrue);
      expect(refs.debugMentionCount, 0);

      final annotated = DiaryMediaReferences(const <String>[
        'see /data/app/diary_images/note.jpg for details',
        '/data/app/diary_images/a.jpg,/data/app/diary_covers/b.jpg',
        'diary_images/batch/photo.jpg#preview',
        'diary_images/batch/query.jpg?v=1',
        '[img](diary_images/batch/wrapped.jpg)',
      ]);
      expect(annotated.contains('diary_images/note.jpg'), isTrue);
      expect(annotated.contains('diary_images/a.jpg'), isTrue);
      expect(annotated.contains('diary_covers/b.jpg'), isTrue);
      expect(annotated.contains('diary_images/batch/photo.jpg'), isTrue);
      expect(annotated.contains('diary_images/batch/query.jpg'), isTrue);
      expect(annotated.contains('diary_images/batch/wrapped.jpg'), isTrue);
      expect(annotated.debugMentionCount, 5);
    },
  );

  testWidgets(
    'background and pressure trims keep live ImageCache entries while relocation clears them',
    (tester) async {
      final cache = PaintingBinding.instance.imageCache;
      cache
        ..clear()
        ..clearLiveImages();
      addTearDown(() {
        cache
          ..clear()
          ..clearLiveImages();
      });

      final liveBytes = (await tester.runAsync(_solidPngBytes))!;
      final idleBytes = (await tester.runAsync(_solidPngBytes))!;
      final liveProvider = MemoryImage(liveBytes);
      final idleProvider = MemoryImage(idleBytes);

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Image(image: liveProvider),
        ),
      );
      await tester.runAsync(() async {
        final context = tester.element(find.byType(Image));
        await precacheImage(liveProvider, context);
        await precacheImage(idleProvider, context);
      });
      await tester.pump();

      expect(cache.currentSize, 2);
      expect(cache.liveImageCount, 1);

      await AppMemoryManager.instance.trim(
        AppMemoryTrimLevel.background,
        notifyNative: false,
      );
      expect(cache.currentSize, 0);
      expect(cache.liveImageCount, 1);

      await AppMemoryManager.instance.trim(
        AppMemoryTrimLevel.pressure,
        notifyNative: false,
      );
      expect(cache.currentSize, 0);
      expect(cache.liveImageCount, 1);

      await AppMemoryManager.instance.trim(
        AppMemoryTrimLevel.relocation,
        notifyNative: false,
      );
      expect(cache.currentSize, 0);
      expect(cache.liveImageCount, 0);
    },
  );
}
