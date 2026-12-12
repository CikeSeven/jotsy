import 'package:flutter/widgets.dart';

/// 标识换篇宿主（`DiaryEditSequencePage`）中哪一篇 `EditDiaryPage` 是当前页。
///
/// 换篇滑动动画期间，滑出的旧页与滑入的新页短暂共处同一个路由，两页的
/// `PopScope` 都会收到系统返回；旧页经本作用域获知自己已离场，不再拦截
/// 返回、不再弹出未保存确认框，也不再处理后台 / 路由覆盖补存。单独打开
/// `EditDiaryPage`（无外层作用域）时默认为 true。
class DiaryEditActiveScope extends InheritedWidget {
  const DiaryEditActiveScope({
    super.key,
    required this.active,
    required super.child,
  });

  final bool active;

  /// 订阅当前页是否处于活跃状态（用于 `build` 内联动 `PopScope`）。
  static bool isActiveOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<DiaryEditActiveScope>()
          ?.active ??
      true;

  /// 只读当前页是否处于活跃状态（不建立依赖，用于异步流程与事件回调）。
  static bool readIsActiveOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<DiaryEditActiveScope>()?.active ??
      true;

  @override
  bool updateShouldNotify(DiaryEditActiveScope oldWidget) =>
      oldWidget.active != active;
}
