// 与系统桌面小组件打交道的网关：Dart 侧只经它读写，测试换成假实现
// （`test/support/fake_home_widget_gateway.dart`）。
//
// 插件实现见 `home_widget_gateway_plugin.dart`（home_widget，只在 Android
// 上有意义，见 `AppPlatform.supportsHomeWidgets`）。

import 'dart:async';

import 'home_widget_kind.dart';

/// 桌面上的一个实例。
class InstalledHomeWidget {
  const InstalledHomeWidget({
    required this.widgetId,
    required this.kind,
    this.widthDp,
    this.heightDp,
  });

  /// 启动器分配的 appWidgetId，在这台设备上唯一。
  final int widgetId;
  final HomeWidgetKind kind;

  /// 桌面上该实例当前的实际宽高（dp）；启动器尚未上报时为 null。
  final double? widthDp;
  final double? heightDp;

  @override
  bool operator ==(Object other) =>
      other is InstalledHomeWidget &&
      other.widgetId == widgetId &&
      other.kind == kind &&
      other.widthDp?.round() == widthDp?.round() &&
      other.heightDp?.round() == heightDp?.round();

  @override
  int get hashCode =>
      Object.hash(widgetId, kind, widthDp?.round(), heightDp?.round());
}

abstract class HomeWidgetGateway {
  /// 桌面上现有的实例；认不出种类的实例（旧版本留下的接收器）不在其中。
  Future<List<InstalledHomeWidget>> installed();

  /// 写入快照（JSON 原文）。原生每次绘制时读最新的一份。
  Future<void> saveSnapshot(String json);

  /// 让某个种类的全部实例按最新快照重画。
  Future<void> refresh(HomeWidgetKind kind);

  /// 在这些时刻（通常是之后几天的零点）让某个种类重画一次：应用没在运行时
  /// 日期也照样翻页。传空列表取消。
  Future<void> scheduleRefreshes(HomeWidgetKind kind, List<DateTime> times);

  /// 启动器是否支持从应用里“添加到桌面”（Android 8+，且取决于启动器）。
  Future<bool> canRequestPin();

  /// 请求把一个种类的小组件添加到桌面；返回原生实际结果（避免忽略拒绝或权限受限）。
  Future<HomeWidgetPinCallOutcome> requestPin(HomeWidgetKind kind);

  /// 请求固定后观察系统弹窗或静默添加结果的等待时长（真机 Android 非零，测试默认 0）。
  Duration get pinObserveWindow => Duration.zero;

  /// 打开系统权限页或应用详情页，便于国产系统开启「桌面快捷方式」权限。
  Future<bool> openPinSettings() async => false;

  /// 冷启动时点的是哪个小组件链接（没有则为 null）；只在首次调用时有值。
  Future<Uri?> initialLaunch();

  /// 应用已在运行时点小组件带来的链接。
  Stream<Uri> get launches;

  /// 登记桌面上的操作（不打开应用就完成的点按）交给哪个 Dart 函数处理。
  /// [callback] 必须是顶层函数并标 `vm:entry-point`：应用没在运行时由后台
  /// 引擎调用。
  Future<void> registerBackgroundCallback(
    FutureOr<void> Function(Uri? uri) callback,
  );

  /// 把示例快照（[sample]，JSON）交给原生，发布启动器小组件列表里的生成预览
  /// （Android 15+）。[key] 为这份示例的口径（语言、主题色、格式版本），原生据此跳过
  /// 已按同一口径发布过的种类。
  Future<HomeWidgetPreviewPublish> publishPreviews(String sample, String key);
}

/// 原生 `requestPinAppWidget` 调用的即时结果。
enum HomeWidgetPinCallOutcome {
  /// 系统接受了请求（可能弹确认框、静默直接添加，或被部分桌面静默忽略）。
  requested,

  /// 系统 / 桌面明确不支持或拒绝了本次固定请求。
  unsupported,

  /// 明确检测到「桌面快捷方式」权限被拒（如小米 / HyperOS）。
  permissionDenied,

  /// 调用异常失败。
  failed,
}

/// 发布生成预览的结果。
enum HomeWidgetPreviewPublish {
  /// 全部种类都已按这个口径发布。
  done,

  /// 被系统限流，还有种类没发布：过一阵再试。
  pending,

  /// 系统不支持生成预览（Android 15 以下，用静态预览图）。
  unsupported,
}
