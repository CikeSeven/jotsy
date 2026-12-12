part of 'ios_native_home_bottom_bar.dart';

/// 两个岛的可见尺寸以胶囊为准。UITabBar 自身还留有系统内边距，由 Swift 补回。
class _NativeBarLayout {
  _NativeBarLayout(
    double width,
    int count, {
    required this.actionVisible,
    required this.rtl,
  }) : width = width,
       tabWidth = math.max(
         0,
         math.min(
           count * 72.0,
           width -
               2 * HomeBarMetrics.minSideMargin -
               (actionVisible ? _inlineExtent : 0),
         ),
       );

  static const _diameter = IosNativeHomeBottomBar.nativeBarHeight;
  static const _top = IosNativeHomeBottomBar._topBleed;
  static const _inlineExtent = _diameter + HomeBarMetrics.inlineGap;
  final double width;
  final double tabWidth;
  final bool actionVisible;
  final bool rtl;

  double get _groupLeft =>
      (width - tabWidth - (actionVisible ? _inlineExtent : 0)) / 2;

  Rect get tab => Rect.fromLTWH(
    rtl && actionVisible ? _groupLeft + _inlineExtent : _groupLeft,
    _top,
    tabWidth,
    _diameter,
  );

  Rect get action => Rect.fromLTWH(
    rtl
        ? (width - _inlineGroupWidth) / 2
        : (width + _inlineGroupWidth) / 2 - _diameter,
    _top,
    _diameter,
    _diameter,
  );

  // 这里传按钮展开后的落点，收拢时的轨迹由 UIKit 按胶囊外缘计算。
  double get _inlineGroupWidth => math.max(
    _inlineExtent,
    math.min(
      tabWidth + _inlineExtent,
      width - 2 * HomeBarMetrics.minSideMargin,
    ),
  );

  List<double> toMessage() => [
    tab.left,
    tab.top,
    tab.width,
    tab.height,
    action.left,
  ];

  bool contains(
    Offset point, {
    required Rect tab,
    required bool actionInteractive,
  }) {
    return RRect.fromRectAndRadius(
          tab,
          const Radius.circular(_diameter / 2),
        ).contains(point) ||
        (actionVisible &&
            actionInteractive &&
            (action.center - point).distanceSquared <
                _diameter * _diameter / 4);
  }
}
