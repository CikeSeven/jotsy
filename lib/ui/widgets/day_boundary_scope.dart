// 将日记生态当前生效的 [DayBoundary] 沿 Widget 树向下传递。
//
// 由 `NodeDiaryApp` 挂在应用根上（监听 `diaryDayBoundaryProvider`），让卡片、
// 预览页、时间线节点、评论时间戳等非 Consumer 组件无需层层透传参数即可读取
// 当前分界配置并在变化时自动重建。未包裹时默认返回 [DayBoundary.midnight]，
// 保持独立组件测试零侵入。

import 'package:flutter/widgets.dart';

import '../../core/services/day_start_settings.dart';

class DiaryDayBoundaryScope extends InheritedWidget {
  const DiaryDayBoundaryScope({
    super.key,
    required this.boundary,
    required super.child,
  });

  final DayBoundary boundary;

  static DayBoundary of(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<DiaryDayBoundaryScope>()
            ?.boundary ??
        DayBoundary.midnight;
  }

  static DayBoundary read(BuildContext context) {
    return context
            .getInheritedWidgetOfExactType<DiaryDayBoundaryScope>()
            ?.boundary ??
        DayBoundary.midnight;
  }

  @override
  bool updateShouldNotify(covariant DiaryDayBoundaryScope oldWidget) =>
      oldWidget.boundary != boundary;
}
