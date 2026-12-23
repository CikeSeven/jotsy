import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/core/services/system_share.dart';

void main() {
  const channel = MethodChannel('dev.fluttercommunity.plus/share');
  final ios = TargetPlatformVariant.only(TargetPlatform.iOS);
  final calls = <MethodCall>[];
  late String result;

  setUp(() {
    calls.clear();
    result = 'success';
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return result;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  });

  Rect origin(MethodCall call) {
    final args = call.arguments as Map;
    return Rect.fromLTWH(
      args['originX'],
      args['originY'],
      args['originWidth'],
      args['originHeight'],
    );
  }

  Future<ShareAnchor?> capture(WidgetTester tester, Rect rect) async {
    const key = ValueKey('share');
    await tester.pumpWidget(
      Stack(
        textDirection: TextDirection.ltr,
        children: [
          Positioned.fromRect(
            rect: rect,
            child: const SizedBox(key: key),
          ),
        ],
      ),
    );
    return ShareAnchor.capture(tester.element(find.byKey(key)));
  }

  testWidgets(
    'iOS keeps the visible part of the tapped button after the sheet closes',
    (tester) async {
      final anchor = await capture(tester, const Rect.fromLTWH(-8, 40, 64, 48));
      await tester.pumpWidget(const SizedBox.shrink());
      expect(await SystemShare.send(anchor: anchor, text: '  选中文字  '), isTrue);
      expect(calls.single.method, 'share');
      expect(calls.single.arguments['text'], '  选中文字  ');
      expect(origin(calls.single), const Rect.fromLTWH(0, 40, 56, 48));
    },
    variant: ios,
  );

  testWidgets(
    'iOS file share uses the resized window in logical points after export',
    (tester) async {
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(2048, 1536);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final anchor = await capture(
        tester,
        const Rect.fromLTWH(940, 700, 44, 44),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.physicalSize = const Size(640, 1440);
      await tester.pump();
      await SystemShare.send(
        anchor: anchor,
        files: [
          XFile('/tmp/a.png', mimeType: 'image/png'),
          XFile('/tmp/b.jpg'),
        ],
        text: '图文',
      );
      final call = calls.single;
      expect(call.method, 'shareFiles');
      expect(call.arguments['paths'], ['/tmp/a.png', '/tmp/b.jpg']);
      expect(call.arguments['mimeTypes'], ['image/png', 'image/jpeg']);
      expect(call.arguments['text'], '图文');
      expect(origin(call), const Rect.fromLTWH(159.5, 359.5, 1, 1));
    },
    variant: ios,
  );

  testWidgets(
    'iOS falls back inside the window for empty, offscreen or full-screen sources',
    (tester) async {
      for (final rect in [
        Rect.zero,
        const Rect.fromLTWH(900, 10, 20, 20),
        const Rect.fromLTWH(0, 0, 800, 600),
      ]) {
        final anchor = await capture(tester, rect);
        await SystemShare.send(anchor: anchor, text: '文字');
        expect(origin(calls.last), const Rect.fromLTWH(399.5, 299.5, 1, 1));
      }
    },
    variant: ios,
  );

  testWidgets('iOS never opens a popover without a valid window', (
    tester,
  ) async {
    final anchor = await capture(tester, const Rect.fromLTWH(20, 40, 44, 44));
    tester.view.physicalSize = Size.zero;
    addTearDown(tester.view.resetPhysicalSize);
    expect(await SystemShare.send(anchor: anchor, text: '文字'), isFalse);
    expect(await SystemShare.send(anchor: null, text: '文字'), isFalse);
    expect(calls, isEmpty);
  }, variant: ios);

  testWidgets('iOS dismissal does not prevent the next share', (tester) async {
    final anchor = await capture(tester, const Rect.fromLTWH(20, 40, 44, 44));
    result = '';
    expect(await SystemShare.send(anchor: anchor, text: '第一次'), isFalse);
    result = 'success';
    expect(await SystemShare.send(anchor: anchor, text: '第二次'), isTrue);
    expect(calls, hasLength(2));
  }, variant: ios);

  testWidgets(
    'other platforms keep the existing text and file calls without an origin',
    (tester) async {
      final anchor = await capture(tester, const Rect.fromLTWH(20, 40, 44, 44));
      result = '';
      expect(await SystemShare.send(anchor: anchor, text: '文字'), isTrue);
      expect(
        await SystemShare.send(anchor: anchor, files: [XFile('/tmp/test.pdf')]),
        isTrue,
      );
      expect(calls.map((c) => c.method), ['share', 'shareFiles']);
      for (final call in calls) {
        expect(
          (call.arguments as Map).keys.where(
            (k) => k.toString().startsWith('origin'),
          ),
          isEmpty,
        );
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
