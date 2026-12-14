// 小组件工作室的编辑状态。
//
// 两种用法：
// - 编辑桌面上已有的实例（[widgetId] 不为空）：每次改动立即更新预览，并在
//   [_saveDelay] 防抖后写回设置——同步控制器随即重建快照，桌面上的小组件
//   跟着变（滑杆拖动期间只改预览，松手才写，见 [commit]）；
// - 设计一个新的（[widgetId] 为空）：只改草稿，点“添加到桌面”时暂存为
//   待领取的配置并请求系统固定（[requestPin]）。
//
// 预览的尺寸与明暗只是看的方式，不写进配置。

import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../core/services/home_widgets/home_widget_content.dart';
import '../../../core/services/home_widgets/home_widget_gateway.dart';
import '../../../core/services/home_widgets/home_widget_kind.dart';
import '../../../core/services/home_widgets/home_widget_settings.dart';
import '../../../core/services/home_widgets/home_widget_style.dart';
import '../../../core/services/settings_service.dart';
import '../models/home_widget_cell_size.dart';
import '../providers/home_widget_providers.dart';

/// 写回设置的防抖（非动画计时）：连续点几个选项只写一次。
const Duration _saveDelay = Duration(milliseconds: 350);

/// 请求固定的结果。
enum HomeWidgetPinResult {
  /// 系统桌面弹出了确认框（或无法进一步探测时按已发起处理）。
  requested,

  /// 桌面无弹窗静默直接添加了新实例。
  pinned,

  /// 检测到「桌面快捷方式」等系统权限被拒。
  permissionDenied,

  /// 系统接受了请求，但在观察窗口内既未弹出确认框也没有新增实例（国产桌面常见静默拦截）。
  noResponse,

  /// 桌面不支持或明确拒绝了应用内固定。
  unsupported,

  /// 调用异常失败。
  failed,
}

class HomeWidgetStudioController extends ChangeNotifier {
  HomeWidgetStudioController({
    required this.settingsService,
    required this.readSettings,
    required HomeWidgetInstance initial,
    this.widgetId,
    HomeWidgetCellSize? initialSize,
    this.now = DateTime.now,
  }) : _instance = initial,
       _size =
           initialSize != null &&
               HomeWidgetCellSize.sizesOf(initial.kind).contains(initialSize)
           ? initialSize
           : HomeWidgetCellSize.defaultSizeOf(initial.kind);

  final SettingsService settingsService;

  /// 读最新的整份设置（写回时只替换自己这一项，不覆盖别处的改动）。
  final HomeWidgetSettings Function() readSettings;

  /// 桌面上的实例 id；为 null 时是在设计一个新的。
  final int? widgetId;

  /// 只供测试注入的时钟。
  final DateTime Function() now;

  HomeWidgetInstance _instance;
  HomeWidgetCellSize _size;
  bool? _previewDark;
  Timer? _save;
  bool _disposed = false;

  HomeWidgetInstance get instance => _instance;
  HomeWidgetStyle get style => _instance.style;
  HomeWidgetContent get content => _instance.content;
  HomeWidgetCellSize get size => _size;
  bool get isNew => widgetId == null;

  /// 预览明暗：null 跟随应用当前的明暗。
  bool? get previewDark => _previewDark;

  bool get isDefault =>
      _instance == HomeWidgetInstance.defaultsFor(_instance.kind);

  set size(HomeWidgetCellSize value) {
    if (value == _size) return;
    _size = value;
    notifyListeners();
  }

  set previewDark(bool? value) {
    if (value == _previewDark) return;
    _previewDark = value;
    notifyListeners();
  }

  /// 改外观。[commit] 为 false 时只改预览（滑杆拖动中）。
  void updateStyle(HomeWidgetStyle style, {bool commit = true}) =>
      _apply(_instance.copyWith(style: style), commit: commit);

  /// 改内容。[commit] 为 false 时只改预览（滑杆拖动中）。
  void updateContent(HomeWidgetContent content, {bool commit = true}) =>
      _apply(_instance.copyWith(content: content), commit: commit);

  /// 把草稿的当前值写回（滑杆松手时调用）。
  void commit() => _scheduleSave();

  /// 应用退到后台前如果有待防抖的改动，立刻落盘同步到桌面。
  void flushNow() {
    if (_save != null) unawaited(_flush());
  }

  /// 回到该种类的默认配置；返回之前的配置，供撤销。
  HomeWidgetInstance reset() {
    final previous = _instance;
    _apply(HomeWidgetInstance.defaultsFor(_instance.kind), commit: true);
    return previous;
  }

  void restore(HomeWidgetInstance instance) => _apply(instance, commit: true);

  void _apply(HomeWidgetInstance next, {required bool commit}) {
    if (next == _instance) {
      if (commit) _scheduleSave();
      return;
    }
    _instance = next;
    notifyListeners();
    if (commit) _scheduleSave();
  }

  void _scheduleSave() {
    if (widgetId == null || _disposed) return;
    _save?.cancel();
    _save = Timer(_saveDelay, () => unawaited(_flush()));
  }

  Future<void> _flush() async {
    _save?.cancel();
    _save = null;
    final id = widgetId;
    if (id == null) return;
    final settings = readSettings();
    if (settings.instances[id] == _instance) return;
    await saveHomeWidgetSettings(
      settingsService,
      settings.withInstance(id, _instance),
    );
  }

  /// 暂存当前设计并请求系统把小组件添加到桌面。启动器不支持时同样暂存：
  /// 用户照提示手动添加的同类小组件在有效期内领走这份设计。
  Future<HomeWidgetPinResult> requestPin(HomeWidgetGateway gateway) =>
      requestPinInstance(
        settingsService: settingsService,
        readSettings: readSettings,
        gateway: gateway,
        instance: _instance,
        now: now,
      );

  /// 暂存一份小组件配置并请求系统固定到桌面（工作室与组件库单键快捷共用）。
  static Future<HomeWidgetPinResult> requestPinInstance({
    required SettingsService settingsService,
    required HomeWidgetSettings Function() readSettings,
    required HomeWidgetGateway gateway,
    required HomeWidgetInstance instance,
    DateTime Function() now = DateTime.now,
  }) async {
    final existingIds = <int>{};
    try {
      final before = await gateway.installed();
      for (final widget in before) {
        if (widget.kind == instance.kind) existingIds.add(widget.widgetId);
      }
    } catch (error) {
      debugPrint('home widgets: reading installed before pin failed: $error');
    }
    await saveHomeWidgetSettings(
      settingsService,
      readSettings().withPending(instance, now(), existingIds: existingIds),
    );
    try {
      if (!await gateway.canRequestPin()) {
        return HomeWidgetPinResult.unsupported;
      }
      final outcome = await gateway.requestPin(instance.kind);
      switch (outcome) {
        case HomeWidgetPinCallOutcome.unsupported:
          return HomeWidgetPinResult.unsupported;
        case HomeWidgetPinCallOutcome.permissionDenied:
          return HomeWidgetPinResult.permissionDenied;
        case HomeWidgetPinCallOutcome.failed:
          return HomeWidgetPinResult.failed;
        case HomeWidgetPinCallOutcome.requested:
          return await _observePinOutcome(
            gateway: gateway,
            kind: instance.kind,
            existingIds: existingIds,
            window: gateway.pinObserveWindow,
          );
      }
    } catch (error) {
      debugPrint('home widgets: pin request failed: $error');
      return HomeWidgetPinResult.failed;
    }
  }

  /// 观察系统固定请求的实际效果：弹窗抢占焦点 → [HomeWidgetPinResult.requested]，
  /// 静默新增实例 → [HomeWidgetPinResult.pinned]，既无弹窗也无新增 → [HomeWidgetPinResult.noResponse]。
  static Future<HomeWidgetPinResult> _observePinOutcome({
    required HomeWidgetGateway gateway,
    required HomeWidgetKind kind,
    required Set<int> existingIds,
    required Duration window,
  }) async {
    if (window <= Duration.zero) return HomeWidgetPinResult.requested;
    final completer = Completer<HomeWidgetPinResult>();
    AppLifecycleListener? lifecycle;
    void complete(HomeWidgetPinResult value) {
      if (!completer.isCompleted) completer.complete(value);
    }

    try {
      lifecycle = AppLifecycleListener(
        onInactive: () => complete(HomeWidgetPinResult.requested),
        onPause: () => complete(HomeWidgetPinResult.requested),
      );
    } catch (_) {
      // 纯 Dart 单测环境无 WidgetsBinding 时忽略生命周期监听。
    }

    Future<bool> hasNewWidget() async {
      try {
        final after = await gateway.installed();
        return after.any(
          (InstalledHomeWidget item) =>
              item.kind == kind && !existingIds.contains(item.widgetId),
        );
      } catch (_) {
        return false;
      }
    }

    final firstDelay = Duration(
      milliseconds: (window.inMilliseconds * 4) ~/ 10,
    );
    final firstTimer = Timer(firstDelay, () async {
      if (completer.isCompleted) return;
      if (await hasNewWidget()) complete(HomeWidgetPinResult.pinned);
    });
    final finalTimer = Timer(window, () async {
      if (completer.isCompleted) return;
      complete(
        await hasNewWidget()
            ? HomeWidgetPinResult.pinned
            : HomeWidgetPinResult.noResponse,
      );
    });
    try {
      return await completer.future;
    } finally {
      firstTimer.cancel();
      finalTimer.cancel();
      lifecycle?.dispose();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    // 离开页面时把还在防抖中的改动写掉，不丢最后一下。
    if (_save != null) unawaited(_flush());
    super.dispose();
  }
}
