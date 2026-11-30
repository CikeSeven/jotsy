import 'package:flutter_test/flutter_test.dart';
import 'package:node_diary/ui/mind_maps/controllers/mind_map_viewport_gesture_tracker.dart';

void main() {
  test(
    'continuous gesture triggers once when pan or scale crosses threshold',
    () {
      final tracker = MindMapViewportGestureTracker();
      tracker.startGesture();

      expect(
        tracker.recordGestureUpdate(panDelta: const Offset(40, 0)),
        isFalse,
      );
      expect(
        tracker.recordGestureUpdate(panDelta: const Offset(32, 0)),
        isTrue,
      );
      // 同一手势已上报后不再重复触发，松手叠加惯性也不重复触发。
      expect(
        tracker.recordGestureUpdate(panDelta: const Offset(100, 0)),
        isFalse,
      );
      expect(
        tracker.finishGesture(inertialPanDelta: const Offset(100, 0)),
        isFalse,
      );

      // 新一次手势缩小超过 10% 同样触发。
      tracker.startGesture();
      expect(
        tracker.recordGestureUpdate(panDelta: Offset.zero, zoomFactor: 0.95),
        isFalse,
      );
      expect(
        tracker.recordGestureUpdate(panDelta: Offset.zero, zoomFactor: 0.94),
        isTrue,
      );
      expect(tracker.finishGesture(), isFalse);
    },
  );

  test(
    'finishGesture triggers when drag plus inertial pan crosses threshold',
    () {
      final tracker = MindMapViewportGestureTracker();
      tracker.startGesture();
      expect(
        tracker.recordGestureUpdate(panDelta: const Offset(30, 0)),
        isFalse,
      );
      expect(
        tracker.finishGesture(inertialPanDelta: const Offset(50, 0)),
        isTrue,
      );
      // 结束后状态已清空，下一次直接 finish 不再携带上次累计。
      expect(
        tracker.finishGesture(inertialPanDelta: const Offset(50, 0)),
        isFalse,
      );
    },
  );

  test(
    'wheel accumulation resets after idle window or backwards timestamp',
    () {
      final tracker = MindMapViewportGestureTracker();

      expect(
        tracker.recordWheelPan(
          const Offset(0, 40),
          const Duration(milliseconds: 100),
        ),
        isFalse,
      );
      // 超过 400ms 空闲窗口后重置。
      expect(
        tracker.recordWheelPan(
          const Offset(0, 40),
          const Duration(milliseconds: 600),
        ),
        isFalse,
      );
      // 时间戳回退也应重置，不与旧值叠加。
      expect(
        tracker.recordWheelPan(
          const Offset(0, 40),
          const Duration(milliseconds: 200),
        ),
        isFalse,
      );
      // 窗口内连续滚轮达到阈值后触发并清零。
      expect(
        tracker.recordWheelPan(
          const Offset(0, 40),
          const Duration(milliseconds: 300),
        ),
        isTrue,
      );
      expect(
        tracker.recordWheelPan(
          const Offset(0, 40),
          const Duration(milliseconds: 350),
        ),
        isFalse,
      );
    },
  );

  test(
    'wheel zoom ignores non-positive factors and triggers past scale threshold',
    () {
      final tracker = MindMapViewportGestureTracker();
      expect(
        tracker.recordWheelZoom(0, const Duration(milliseconds: 100)),
        isFalse,
      );
      expect(
        tracker.recordWheelZoom(1.05, const Duration(milliseconds: 200)),
        isFalse,
      );
      expect(
        tracker.recordWheelZoom(1.06, const Duration(milliseconds: 250)),
        isTrue,
      );
    },
  );
}
