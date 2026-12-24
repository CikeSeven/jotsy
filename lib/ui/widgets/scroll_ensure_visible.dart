/// 单轴滚动可见性对齐工具：仅滚动目标轴向上的常规滚动容器。
///
/// 职责边界：
/// - 输入：目标控件的 [BuildContext]、目标轴向 [Axis]（默认纵向）以及与
///   [ScrollPosition.ensureVisible] 同口径的对齐与动画参数；
/// - 输出：对应滚动动画（或同步跳转）的 [Future]；
/// - 副作用：仅驱动同轴且非分页器（非 [PageMetrics]）的祖先 [ScrollPosition]，
///   不触碰外层异轴滚动容器或 `PageView` / `TabBarView`。
library;

import 'package:flutter/widgets.dart';

/// 仅沿单个 [axis]（默认纵向）将 [context] 对应的控件滚进祖先同轴常规
/// [Scrollable] 的可见范围，避免连带拉动外层异轴容器或分页器。
///
/// 为什么禁止直接使用 `Scrollable.ensureVisible`：
/// Flutter 的 `Scrollable.ensureVisible` 会自底向上遍历整条祖先链上的全部
/// `Scrollable` 并逐一调用 `position.ensureVisible`（不区分横纵轴，也不
/// 跳过 `PageView` / `TabBarView`）。当默认 `alignmentPolicy: explicit`
/// 遇到外层横向 `PageView`（例如宽窗口首页双栏的 Tab `PageView`、独立
/// 预览翻页器 `DiaryPagerView` 或设置页 `TabBarView`）时，即便该分页器
/// 配置了 `NeverScrollableScrollPhysics`，程序化 `animateTo` 仍会把当前页
/// 横向拉偏露出相邻页面，动画结束后再被 `PageScrollPhysics` 弹回，表现为
/// 明显的横向抖动（#633）。
Future<void> ensureVisibleAlongAxis(
  BuildContext context, {
  Axis axis = Axis.vertical,
  double alignment = 0.0,
  Duration duration = Duration.zero,
  Curve curve = Curves.ease,
  ScrollPositionAlignmentPolicy alignmentPolicy =
      ScrollPositionAlignmentPolicy.explicit,
}) {
  if (!context.mounted) return Future<void>.value();
  final initialRenderObject = context.findRenderObject();
  if (initialRenderObject == null || !initialRenderObject.attached) {
    return Future<void>.value();
  }

  final futures = <Future<void>>[];
  // 沿祖先链逐层上溯，跨过内层异轴 Scrollable（例如纵向页里的横向条带）
  // 或分页容器时，同样把 object 提升到该 Scrollable 自身并用
  // targetRenderObject 传递原始目标，确保外层 ScrollPosition.ensureVisible
  // 经 RenderAbstractViewport.maybeOf(object) 拿到外层自己的 viewport。
  RenderObject? targetRenderObject;
  BuildContext currentContext = context;
  ScrollableState? scrollable = Scrollable.maybeOf(currentContext);
  while (scrollable != null) {
    final object = currentContext.findRenderObject();
    if (object == null || !object.attached) break;
    final position = scrollable.position;
    // 双重隔离：只滚动目标轴向，且绝不驱动 PageView / TabBarView（PageMetrics）
    // 做非整页偏移——翻页只能由 PageController / TabController 显式发起。
    if (axisDirectionToAxis(scrollable.axisDirection) == axis &&
        position is! PageMetrics &&
        position.hasPixels &&
        position.hasContentDimensions) {
      futures.add(
        position.ensureVisible(
          object,
          alignment: alignment,
          duration: duration,
          curve: curve,
          alignmentPolicy: alignmentPolicy,
          targetRenderObject: targetRenderObject,
        ),
      );
    }
    targetRenderObject ??= object;
    currentContext = scrollable.context;
    scrollable = Scrollable.maybeOf(currentContext);
  }

  if (futures.isEmpty || duration == Duration.zero) {
    return Future<void>.value();
  }
  if (futures.length == 1) {
    return futures.single;
  }
  return Future.wait<void>(futures).then<void>((List<void> _) {});
}
