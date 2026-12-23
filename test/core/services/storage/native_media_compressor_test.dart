import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/storage/media_compressor.dart';
import 'package:node_diary/core/services/storage/storage_compress_plan.dart';
import 'package:node_diary/core/services/storage/storage_usage_models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const video = MethodChannel('com.jotsy.diary/video_tools');
  const image = MethodChannel('com.jotsy.diary/image_transcode');
  late NativeMediaCompressor compressor;
  setUp(() => compressor = NativeMediaCompressor());
  tearDown(() {
    messenger.setMockMethodCallHandler(video, null);
    messenger.setMockMethodCallHandler(image, null);
    video.setMethodCallHandler(null);
  });

  Future<void> emit(int job, num value) => messenger.handlePlatformMessage(
    video.name,
    video.codec.encodeMethodCall(
      MethodCall('progress', {'id': job, 'value': value}),
    ),
    null,
  );

  test(
    'volume capacity supports 64-bit bytes and does not invent app usage',
    () async {
      const total = 512 * 1024 * 1024 * 1024;
      for (final free in [0, total ~/ 2, total]) {
        messenger.setMockMethodCallHandler(video, (call) async {
          expect(call.method, 'deviceSpace');
          return {'total': total, 'free': free};
        });
        final space = await compressor.deviceSpace();
        expect(space!.usedBytes, total - free);
        expect(space.freeBytes, free);
        expect(space.appTotalBytes, isNull);
      }
    },
  );

  test(
    'missing or contradictory capacity hides the card rather than showing zero',
    () async {
      for (final result in [
        null,
        {'total': 0, 'free': 0},
        {'total': 12},
        {'total': 12, 'free': -1},
        {'total': 12, 'free': 13},
      ]) {
        messenger.setMockMethodCallHandler(video, (_) async => result);
        expect(await compressor.deviceSpace(), isNull);
      }
      messenger.setMockMethodCallHandler(
        video,
        (_) async => throw PlatformException(code: 'offline'),
      );
      expect(await compressor.deviceSpace(), isNull);
    },
  );

  test('invalid app counters do not replace local storage totals', () async {
    for (final (code, data) in [(-1, 40), (10, -1), (80, 30), (10, null)]) {
      messenger.setMockMethodCallHandler(
        video,
        (_) async => {
          'total': 100,
          'free': 20,
          'appBytes': code,
          'dataBytes': data,
        },
      );
      final space = await compressor.deviceSpace();
      expect(space!.usedBytes, 80);
      expect(space.appTotalBytes, isNull);
      expect(storageAppTotal(30, space), 30);
    }
  });

  test('wrong reply types and missing channels fail closed', () async {
    for (final malformed in [true, false]) {
      messenger.setMockMethodCallHandler(
        video,
        malformed ? (_) async => 'bad' : null,
      );
      expect(await compressor.deviceSpace(), isNull);
      expect(await compressor.probeVideos(['in.mov']), isEmpty);
      expect(
        await compressor.videoThumbnail('in.mov', target: 'a.jpg'),
        isFalse,
      );
      expect(
        await compressor.compressVideo(
          'in.mov',
          'a.mp4',
          StorageVideoPreset.p720,
        ),
        isFalse,
      );
    }
  });

  test(
    'a JPEG requires valid output dimensions and the requested preset',
    () async {
      for (final size in [1920, 0]) {
        messenger.setMockMethodCallHandler(image, (call) async {
          expect(call.method, 'compress');
          expect(call.arguments, {
            'source': 'in.heic',
            'target': 'out.jpg',
            'maxSide': 1920,
            'quality': 80,
          });
          return {'width': size, 'height': 1280};
        });
        expect(
          await compressor.compressImage(
            'in.heic',
            'out.jpg',
            StorageImagePreset.balanced,
          ),
          size > 0,
        );
      }
    },
  );

  test('video metadata and thumbnail use the original local path', () async {
    const source = '/private/一段 #1.mov';
    messenger.setMockMethodCallHandler(video, (call) async {
      if (call.method == 'probe') {
        expect(call.arguments, {
          'paths': [source, 'broken'],
        });
        return {
          source: {
            'width': 1080,
            'height': 1920,
            'durationMs': 1234,
            'bitrate': 2500000,
          },
        };
      }
      expect(call.method, 'thumbnail');
      expect(call.arguments, {
        'source': source,
        'target': '/tmp/poster.jpg',
        'maxSide': 320,
      });
      return true;
    });
    final result = await compressor.probeVideos([source, 'broken']);
    expect(result.keys, [source]);
    expect(result[source]!.shortSide, 1080);
    expect(result[source]!.durationMs, 1234);
    expect(
      await compressor.videoThumbnail(source, target: '/tmp/poster.jpg'),
      isTrue,
    );
  });

  test(
    'video cancellation addresses the active job; stale progress is ignored',
    () async {
      final cancel = StorageCancelToken();
      final progress = <double>[];
      final started = Completer<int>();
      final done = Completer<bool>();
      messenger.setMockMethodCallHandler(video, (call) async {
        final args = call.arguments as Map;
        if (call.method == 'cancel') {
          expect(args['id'], await started.future);
          done.complete(false);
          return null;
        }
        expect(call.method, 'transcode');
        expect(args['shortSide'], 720);
        expect(args['videoBitrate'], 2500000);
        expect(args['audioBitrate'], StorageVideoPreset.audioBitrate);
        started.complete(args['id'] as int);
        return done.future;
      });
      final result = compressor.compressVideo(
        'in.mov',
        'out.mp4',
        StorageVideoPreset.p720,
        cancel: cancel,
        onProgress: progress.add,
      );
      final id = await started.future;
      await emit(id + 1, 0.5);
      await emit(id, double.nan);
      await emit(id, double.infinity);
      await emit(id, -0.1);
      await emit(id, 1.1);
      await emit(id, 0.5);
      cancel.cancel();
      expect(await result, isFalse);
      await emit(id, 0.75);
      expect(progress, [0.5]);
      expect(
        await compressor.compressVideo(
          'in.mov',
          'out.mp4',
          StorageVideoPreset.p720,
          cancel: cancel,
        ),
        isFalse,
      );
    },
  );

  test(
    'shared cancellation only reaches unfinished jobs, even without progress',
    () async {
      final cancel = StorageCancelToken();
      final active = Completer<int>();
      final finish = Completer<bool>();
      final cancelled = <int>[];
      messenger.setMockMethodCallHandler(video, (call) async {
        final args = call.arguments as Map;
        final id = args['id'] as int;
        if (call.method == 'cancel') {
          cancelled.add(id);
          return null;
        }
        if (args['source'] == 'first') return true;
        if (args['source'] == 'bad') {
          throw PlatformException(code: 'transcode_failed');
        }
        active.complete(id);
        return finish.future;
      });
      Future<bool> run(String name) => compressor.compressVideo(
        name,
        '$name.mp4',
        StorageVideoPreset.p720,
        cancel: cancel,
      );
      expect(await run('first'), isTrue);
      expect(await run('bad'), isFalse);
      final last = run('last');
      final id = await active.future;
      cancel.cancel();
      cancel.cancel();
      finish.complete(false);
      expect(await last, isFalse);
      expect(cancelled, [id]);
    },
  );
}
